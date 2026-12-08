#import "SCLibraryStore.h"
#import "SCMusicResponseMapper.h"

NSNotificationName const SCLibraryDidChange = @"SCLibraryDidChange";
static NSString *const SCLibraryRecordsKey = @"SCLibraryRealRecords.v2";

static NSString *SCKind(id item) {
    if ([item isKindOfClass:SCPlaylist.class])
        return @"playlist";
    if ([item isKindOfClass:SCAlbum.class])
        return @"album";
    if ([item isKindOfClass:SCArtist.class])
        return @"artist";
    if ([item isKindOfClass:SCTrack.class])
        return @"track";
    return @"";
}
static NSDictionary *SCArchiveItem(id<SCMusicItem> item) {
    NSString *kind = SCKind(item);
    if (!kind.length || !SCValidIdentifier(item.identifier))
        return nil;
    NSMutableDictionary *row = [@{
        @"kind" : kind,
        @"id" : item.identifier,
        @"title" : item.title ?: @"",
        @"subtitle" : item.subtitle ?: @"",
        @"artwork" : item.artworkURL.absoluteString ?: @""
    } mutableCopy];
    if ([item isKindOfClass:SCTrack.class]) {
        SCTrack *track = (SCTrack *)item;
        row[@"duration"] = @(isfinite(track.duration) ? MAX(0, track.duration) : 0);
        if (track.artist && SCValidIdentifier(track.artist.identifier))
            row[@"artist"] = SCArchiveItem(track.artist);
        if (track.albumIdentifier.length)
            row[@"albumID"] = track.albumIdentifier;
        row[@"albumTitle"] = track.album.title ?: @"";
    } else if ([item isKindOfClass:SCAlbum.class]) {
        SCAlbum *album = (SCAlbum *)item;
        if (album.artist && SCValidIdentifier(album.artist.identifier))
            row[@"artist"] = SCArchiveItem(album.artist);
        row[@"releaseType"] = album.releaseType ?: @"";
        row[@"releaseYear"] = @(album.releaseYear);
    }
    return row.copy;
}
static id<SCMusicItem> SCUnarchiveItem(id raw) {
    if (![raw isKindOfClass:NSDictionary.class])
        return nil;
    NSDictionary *row = raw;
    for (NSString *key in @[ @"id", @"kind", @"title", @"subtitle", @"artwork" ])
        if (![row[key] isKindOfClass:NSString.class])
            return nil;
    if (!SCValidIdentifier(row[@"id"]))
        return nil;
    NSDictionary *base = @{
        @"id" : [NSDecimalNumber decimalNumberWithString:row[@"id"]],
        @"name" : row[@"title"],
        @"picUrl" : row[@"artwork"]
    };
    if ([row[@"kind"] isEqual:@"playlist"]) {
        SCPlaylist *item = SCMapPlaylist(base);
        item.subtitle = row[@"subtitle"];
        return item;
    }
    if ([row[@"kind"] isEqual:@"artist"])
        return SCMapArtist(base);
    if ([row[@"kind"] isEqual:@"album"]) {
        SCAlbum *item = SCMapAlbum(base);
        if (!item)
            return nil;
        item.subtitle = row[@"subtitle"];
        id artist = SCUnarchiveItem(row[@"artist"]);
        if ([artist isKindOfClass:SCArtist.class])
            item.artist = artist;
        item.releaseType = [row[@"releaseType"] isKindOfClass:NSString.class] ? row[@"releaseType"] : @"";
        item.releaseYear = [row[@"releaseYear"] isKindOfClass:NSNumber.class] ? [row[@"releaseYear"] integerValue] : 0;
        return item;
    }
    if ([row[@"kind"] isEqual:@"track"]) {
        SCTrack *item = [SCTrack new];
        item.identifier = row[@"id"];
        item.title = row[@"title"];
        item.subtitle = row[@"subtitle"];
        item.artworkURL = SCArtworkURL(row[@"artwork"]);
        NSNumber *duration = row[@"duration"];
        if ([duration isKindOfClass:NSNumber.class] && isfinite(duration.doubleValue))
            item.duration = MAX(0, duration.doubleValue);
        id artist = SCUnarchiveItem(row[@"artist"]);
        if ([artist isKindOfClass:SCArtist.class])
            item.artist = artist;
        if ([row[@"albumID"] isKindOfClass:NSString.class] && SCValidIdentifier(row[@"albumID"])) {
            item.albumIdentifier = row[@"albumID"];
            SCAlbum *album = [SCAlbum new];
            album.identifier = item.albumIdentifier;
            album.title = [row[@"albumTitle"] isKindOfClass:NSString.class] ? row[@"albumTitle"] : @"";
            item.album = album;
        }
        return item;
    }
    return nil;
}

@interface SCLibraryStore ()
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *records;
@end
@implementation SCLibraryStore

#pragma mark - Lifecycle

+ (instancetype)sharedStore {
    static SCLibraryStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        store = [self new];
    });
    return store;
}

- (instancetype)init {
    return [self initWithDefaults:NSUserDefaults.standardUserDefaults];
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults {
    if ((self = [super init])) {
        _defaults = defaults;
        _records = [NSMutableDictionary new];
        NSDictionary *saved = [defaults dictionaryForKey:SCLibraryRecordsKey];
        for (NSString *key in saved) {
            NSDictionary *record = saved[key];
            if (![record isKindOfClass:NSDictionary.class] || !SCUnarchiveItem(record[@"item"]))
                continue;
            NSString *expected = [NSString stringWithFormat:@"%@:%@", record[@"item"][@"kind"], record[@"item"][@"id"]];
            if (![key isEqual:expected])
                continue;
            if (record[@"saved"] && ![record[@"saved"] isKindOfClass:NSNumber.class])
                continue;
            if (record[@"played"] && ![record[@"played"] isKindOfClass:NSNumber.class])
                continue;
            _records[key] = record;
        }
        // v1 未区分实体类型，且包含自动填充的本地目录。保留原文件，不将它们猜测为真实收藏。
    }
    return self;
}

#pragma mark - Public Methods

- (BOOL)containsKind:(NSString *)kind identifier:(NSString *)identifier {
    return [self.records[[NSString stringWithFormat:@"%@:%@", kind, identifier]][@"saved"] doubleValue] > 0;
}

- (BOOL)containsItem:(id<SCMusicItem>)item {
    return [self containsKind:SCKind(item) identifier:item.identifier];
}

- (void)setSaved:(BOOL)saved item:(id<SCMusicItem>)item {
    NSDictionary *archive = SCArchiveItem(item);
    if (!archive)
        return;
    NSString *key = [NSString stringWithFormat:@"%@:%@", archive[@"kind"], item.identifier];
    NSMutableDictionary *record = [self.records[key] mutableCopy] ?: [NSMutableDictionary new];
    record[@"item"] = [self mergeArchive:archive previous:record[@"item"]];
    if (saved)
        record[@"saved"] = @(NSDate.date.timeIntervalSince1970);
    else
        [record removeObjectForKey:@"saved"];
    if (record[@"saved"] || record[@"played"])
        self.records[key] = record.copy;
    else
        [self.records removeObjectForKey:key];
    [self persistIdentifier:item.identifier];
}

- (void)recordPlayedItem:(id<SCMusicItem>)item {
    NSDictionary *archive = SCArchiveItem(item);
    if (!archive)
        return;
    NSString *key = [NSString stringWithFormat:@"%@:%@", archive[@"kind"], item.identifier];
    NSMutableDictionary *record = [self.records[key] mutableCopy] ?: [NSMutableDictionary new];
    record[@"item"] = [self mergeArchive:archive previous:record[@"item"]];
    record[@"played"] = @(NSDate.date.timeIntervalSince1970);
    self.records[key] = record.copy;
    // 最近记录最多 200 个实体；已收藏的实体不随历史淘汰。
    NSArray *keys = [self.records.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [self.records[b][@"played"] ?: @0 compare:self.records[a][@"played"] ?: @0];
    }];
    for (NSUInteger i = 200; i < keys.count; i++) {
        NSMutableDictionary *older = [self.records[keys[i]] mutableCopy];
        [older removeObjectForKey:@"played"];
        if (older[@"saved"])
            self.records[keys[i]] = older.copy;
        else
            [self.records removeObjectForKey:keys[i]];
    }
    [self persistIdentifier:nil];
}

- (NSArray *)recentItemsForKind:(NSString *)kind {
    NSArray *records =
        [self.records.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [b[@"played"] ?: @0 compare:a[@"played"] ?: @0];
        }];
    NSMutableArray *items = [NSMutableArray new];
    for (NSDictionary *record in records)
        if ([record[@"played"] doubleValue] > 0 && [record[@"item"][@"kind"] isEqual:kind]) {
            id item = SCUnarchiveItem(record[@"item"]);
            if (item)
                [items addObject:item];
        }
    return items.copy;
}

- (NSArray<SCLibraryItemModel *> *)itemsForFilter:(NSString *)filter query:(NSString *)query sort:(NSString *)sort {
    if ([filter isEqual:@"Downloaded"])
        return @[];
    NSDictionary *kinds =
        @{@"Songs" : @"track", @"Playlists" : @"playlist", @"Artists" : @"artist", @"Albums" : @"album"};
    NSMutableArray *items = [NSMutableArray new];
    for (NSDictionary *record in self.records.allValues) {
        if ([record[@"saved"] doubleValue] <= 0 ||
            (kinds[filter ?: @""] && ![record[@"item"][@"kind"] isEqual:kinds[filter]]))
            continue;
        id<SCMusicItem> item = SCUnarchiveItem(record[@"item"]);
        if (!item)
            continue;
        if (query.length && ![item.title localizedCaseInsensitiveContainsString:query] &&
            ![item.subtitle localizedCaseInsensitiveContainsString:query])
            continue;
        SCLibraryItemModel *row = [SCLibraryItemModel new];
        row.item = item;
        row.added = [record[@"saved"] doubleValue];
        row.played = [record[@"played"] doubleValue];
        [items addObject:row];
    }
    [items sortUsingComparator:^NSComparisonResult(SCLibraryItemModel *a, SCLibraryItemModel *b) {
        if (![sort isEqual:@"Alphabetical"]) {
            double x = [sort isEqual:@"Recently Played"] ? a.played : a.added;
            double y = [sort isEqual:@"Recently Played"] ? b.played : b.added;
            if (x != y)
                return x > y ? NSOrderedAscending : NSOrderedDescending;
        }
        return [a.item.title localizedCaseInsensitiveCompare:b.item.title];
    }];
    return items.copy;
}

- (BOOL)containsID:(NSString *)identifier {
    for (NSString *kind in @[ @"track", @"playlist", @"album", @"artist" ])
        if ([self containsKind:kind identifier:identifier])
            return YES;
    return NO;
}

- (void)setSaved:(BOOL)saved identifier:(NSString *)identifier {
    for (NSDictionary *record in self.records.allValues)
        if ([record[@"item"][@"id"] isEqual:identifier]) {
            [self setSaved:saved item:SCUnarchiveItem(record[@"item"])];
            return;
        }
}

- (void)recordPlayedIDs:(NSArray<NSString *> *)identifiers {
    for (NSDictionary *record in self.records.allValues)
        if ([identifiers containsObject:record[@"item"][@"id"]])
            [self recordPlayedItem:SCUnarchiveItem(record[@"item"])];
}

#pragma mark - Private Methods

- (NSDictionary *)mergeArchive:(NSDictionary *)archive previous:(NSDictionary *)previous {
    NSMutableDictionary *merged = [previous mutableCopy] ?: [NSMutableDictionary new];
    for (NSString *key in archive) {
        id value = archive[key];
        if ([value isKindOfClass:NSString.class] && ![value length] && [merged[key] isKindOfClass:NSString.class] &&
            [merged[key] length])
            continue;
        if ([key isEqual:@"artist"] && [value isKindOfClass:NSDictionary.class] &&
            [merged[key] isKindOfClass:NSDictionary.class] && [merged[key][@"id"] isEqual:value[@"id"]] &&
            [merged[key][@"kind"] isEqual:value[@"kind"]])
            merged[key] = [self mergeArchive:value previous:merged[key]];
        else
            merged[key] = value;
    }
    return merged.copy;
}

- (void)persistIdentifier:(NSString *)identifier {
    [self.defaults setObject:self.records.copy forKey:SCLibraryRecordsKey];
    [NSNotificationCenter.defaultCenter postNotificationName:SCLibraryDidChange
                                                      object:self
                                                    userInfo:identifier ? @{@"savedIdentifier" : identifier} : nil];
}
@end
