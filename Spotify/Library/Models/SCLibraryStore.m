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
@property (nonatomic, copy) NSString *account;
@property (nonatomic, strong) NSMutableDictionary *activePlay;
@property (nonatomic, copy) NSArray<NSDictionary *> *pendingOperations;
@property (nonatomic, copy) NSString *cursor;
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
        [self selectAccount:nil];
    }
    return self;
}

#pragma mark - Public Methods

- (void)selectAccount:(NSString *)account {
    [self finishListening];
    self.account = account;
    _records = [NSMutableDictionary new];
    NSDictionary *state = account ? [self.defaults dictionaryForKey:account] : nil;
    self.pendingOperations = state[@"pending"] ?: @[];
    self.cursor = state[@"cursor"] ?: @"0";
    NSDictionary *saved = account ? state[@"records"] : [self.defaults dictionaryForKey:SCLibraryRecordsKey];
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
    // Recover the last checkpoint if playback was interrupted by process termination.
    self.activePlay = [state[@"activePlay"] mutableCopy];
    [self finishListening];
}

- (void)acknowledge:(NSArray *)batch {
    NSMutableArray *pending = self.pendingOperations.mutableCopy;
    [pending removeObjectsInArray:batch];
    self.pendingOperations = pending;
    [self persist];
}

- (void)applyChanges:(NSArray *)changes cursor:(NSString *)cursor {
    // Reapply local pending changes over the server log before advancing the cursor.
    for (NSDictionary *entry in changes)
        [self applyOperation:entry[@"operation"]];
    for (NSDictionary *op in self.pendingOperations)
        [self applyOperation:op];
    self.cursor = cursor;
    [self trimHistory];
    [self persistIdentifier:@"*"];
}

- (NSArray *)missingTrackIDs {
    NSMutableArray *ids = [NSMutableArray new];
    for (NSDictionary *row in self.records.allValues) {
        if ([row[@"item"][@"kind"] isEqual:@"track"] && [row[@"item"][@"placeholder"] boolValue])
            [ids addObject:row[@"item"][@"id"]];
    }
    return ids;
}

- (SCTrack *)trackWithID:(NSString *)identifier {
    return SCUnarchiveItem(self.records[[@"track:" stringByAppendingString:identifier]][@"item"]);
}

- (void)updateTracks:(NSArray *)tracks {
    for (SCTrack *track in tracks) {
        NSString *key = [@"track:" stringByAppendingString:track.identifier];
        NSMutableDictionary *record = [self.records[key] mutableCopy];
        if (!record || ![record[@"item"][@"placeholder"] boolValue])
            continue;
        record[@"item"] = SCArchiveItem(track);
        self.records[key] = record;
    }
    [self persistIdentifier:@"*"];
}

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
    [self enqueueOperation:@{
        @"action" : saved ? @"like" : @"unlike",
        @"kind" : archive[@"kind"],
        @"resource" : [@"netease:" stringByAppendingString:item.identifier]
    }];
    [self persistIdentifier:item.identifier];
}

- (void)beginListeningToTrack:(SCTrack *)track {
    [self finishListening];
    [self recordPlayedItem:track deferred:YES];
}

- (void)accumulateListeningTime:(NSTimeInterval)seconds {
    if (!self.activePlay || !isfinite(seconds) || seconds <= 0)
        return;
    long long previous = [self.activePlay[@"listened_ms"] longLongValue];
    long long total = MIN(86400000, previous + llround(MIN(seconds, 86400) * 1000));
    self.activePlay[@"listened_ms"] = @(total);
    if (total / 10000 != previous / 10000)
        [self persist];
}

- (void)checkpointListening {
    if (self.activePlay)
        [self persist];
}

- (void)finishListening {
    if (!self.activePlay)
        return;
    NSDictionary *play = self.activePlay.copy;
    self.activePlay = nil;
    [self enqueueOperation:play];
    [self persist];
}

- (void)recordPlayedItem:(id<SCMusicItem>)item {
    [self recordPlayedItem:item deferred:NO];
}

- (void)recordPlayedItem:(id<SCMusicItem>)item deferred:(BOOL)deferred {
    NSDictionary *archive = SCArchiveItem(item);
    if (!archive)
        return;
    NSString *key = [NSString stringWithFormat:@"%@:%@", archive[@"kind"], item.identifier];
    NSMutableDictionary *record = [self.records[key] mutableCopy] ?: [NSMutableDictionary new];
    record[@"item"] = [self mergeArchive:archive previous:record[@"item"]];
    record[@"played"] = @(NSDate.date.timeIntervalSince1970);
    if (self.account && [archive[@"kind"] isEqual:@"track"]) {
        NSString *event = NSUUID.UUID.UUIDString;
        record[@"event"] = event;
        NSDictionary *play = @{
            @"action" : @"play",
            @"event_id" : event,
            @"resource" : [@"netease:" stringByAppendingString:item.identifier],
            @"played_ms" : @((long long)([record[@"played"] doubleValue] * 1000))
        };
        if (deferred)
            self.activePlay = play.mutableCopy;
        else
            [self enqueueOperation:play];
    }
    self.records[key] = record.copy;
    [self trimHistory];
    [self persistIdentifier:nil];
}

- (void)trimHistory {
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
    if (!archive[@"placeholder"])
        [merged removeObjectForKey:@"placeholder"];
    return merged.copy;
}

- (void)enqueueOperation:(NSDictionary *)operation {
    if (!self.account)
        return;
    NSMutableDictionary *op = operation.mutableCopy;
    op[@"op_id"] = NSUUID.UUID.UUIDString;
    self.pendingOperations = [self.pendingOperations arrayByAddingObject:op.copy];
    if (self.syncRequested)
        self.syncRequested();
}

- (void)persist {
    if (!self.account)
        [self.defaults setObject:self.records.copy forKey:SCLibraryRecordsKey];
    else {
        NSMutableDictionary *state =
            [@{@"records" : self.records.copy, @"pending" : self.pendingOperations, @"cursor" : self.cursor}
                mutableCopy];
        state[@"activePlay"] = self.activePlay.copy;
        [self.defaults setObject:state forKey:self.account];
    }
}

- (void)applyOperation:(NSDictionary *)operation {
    NSString *action = operation[@"action"];
    if ([action isEqual:@"clear"] || [action isEqual:@"forget"]) {
        for (NSString *key in self.records.allKeys) {
            NSMutableDictionary *row = [self.records[key] mutableCopy];
            if ([action isEqual:@"forget"] && ![row[@"event"] isEqual:operation[@"event_id"]])
                continue;
            [row removeObjectsForKeys:@[ @"played", @"event" ]];
            if (row[@"saved"])
                self.records[key] = row;
            else
                [self.records removeObjectForKey:key];
        }
        return;
    }
    BOOL play = [action isEqual:@"play"];
    if (!play && ![action isEqual:@"like"] && ![action isEqual:@"unlike"])
        return;
    NSString *resource = operation[@"resource"];
    if (![resource hasPrefix:@"netease:"])
        return;
    NSString *identifier = [resource substringFromIndex:8];
    if (!SCValidIdentifier(identifier))
        return;
    NSString *kind = play ? @"track" : operation[@"kind"];
    NSString *key = [NSString stringWithFormat:@"%@:%@", kind, identifier];
    NSMutableDictionary *row = [self.records[key] mutableCopy] ?: [NSMutableDictionary new];
    if (!row[@"item"])
        row[@"item"] = @{
            @"kind" : kind,
            @"id" : identifier,
            @"title" : [NSString stringWithFormat:@"%@ · %@", kind.capitalizedString, identifier],
            @"subtitle" : @"NetEase",
            @"artwork" : @"",
            @"placeholder" : @YES
        };
    if (play) {
        double time = [operation[@"played_ms"] doubleValue] / 1000.0;
        if (time >= [row[@"played"] doubleValue] - 0.001) {
            row[@"played"] = @(time);
            row[@"event"] = operation[@"event_id"];
        }
    } else if ([action isEqual:@"like"]) {
        if (!row[@"saved"])
            row[@"saved"] = @(NSDate.date.timeIntervalSince1970);
    } else
        [row removeObjectForKey:@"saved"];
    if (row[@"saved"] || row[@"played"])
        self.records[key] = row;
    else
        [self.records removeObjectForKey:key];
}

- (void)persistIdentifier:(NSString *)identifier {
    [self persist];
    [NSNotificationCenter.defaultCenter postNotificationName:SCLibraryDidChange
                                                      object:self
                                                    userInfo:identifier ? @{@"savedIdentifier" : identifier} : nil];
}
@end
