#import "SCMusicResponseMapper.h"
#import <CoreFoundation/CoreFoundation.h>
#import <YYModel/YYModel.h>

BOOL SCValidID(id value) {
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID() ||
        [value compare:@0] != NSOrderedDescending)
        return NO;
    if ([value isKindOfClass:NSDecimalNumber.class]) {
        return
            [[value stringValue]
                rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]]
                .location == NSNotFound;
    }
    return !CFNumberIsFloatType((__bridge CFNumberRef)value);
}

BOOL SCValidIdentifier(NSString *identifier) {
    return identifier.length && [identifier characterAtIndex:0] != '0' &&
           [identifier
               rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]]
                   .location == NSNotFound;
}

NSURL *_Nullable SCArtworkURL(id raw) {
    if (![raw isKindOfClass:NSString.class])
        return nil;
    NSURLComponents *parts = [NSURLComponents componentsWithString:raw];
    if (!parts.host.length)
        return nil;
    if ([parts.scheme.lowercaseString isEqual:@"http"] && [parts.host.lowercaseString hasSuffix:@".music.126.net"])
        parts.scheme = @"https";
    return [parts.scheme.lowercaseString isEqual:@"https"] ? parts.URL : nil;
}

@interface SCRecommendedPlaylistDTO : NSObject <YYModel>

@property (nonatomic, strong) NSNumber *playlistID;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSURL *artworkURL;

- (SCPlaylist *)playlist;

@end

@implementation SCRecommendedPlaylistDTO

#pragma mark - Public Methods

- (SCPlaylist *)playlist {
    SCPlaylist *playlist = [[SCPlaylist alloc] init];
    playlist.remote = YES;
    playlist.identifier = self.playlistID.stringValue;
    playlist.title = self.title;
    playlist.artworkURL = self.artworkURL;
    playlist.artworkName = @"";
    return playlist;
}

#pragma mark - YYModel

+ (nullable NSDictionary *)modelCustomPropertyMapper {
    return @{@"playlistID" : @"id", @"title" : @"name"};
}

- (BOOL)modelCustomTransformFromDictionary:(NSDictionary *)dictionary {
    id rawID = dictionary[@"id"];
    id rawName = dictionary[@"name"];
    if (!SCValidID(rawID) || ![rawName isKindOfClass:NSString.class])
        return NO;
    self.artworkURL = SCArtworkURL(dictionary[@"picUrl"]);
    self.title = [self.title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return self.title.length > 0;
}

@end

// Both artist credits and album summaries contain id/name pairs.
@interface SCNeteaseCreditDTO : NSObject <YYModel>
@property (nonatomic, strong) NSNumber *sourceID;
@property (nonatomic, copy) NSString *name;
@end
@implementation SCNeteaseCreditDTO
+ (nullable NSDictionary *)modelCustomPropertyMapper {
    return @{@"sourceID" : @"id"};
}

- (BOOL)modelCustomTransformFromDictionary:(NSDictionary *)row {
    return [row[@"name"] isKindOfClass:NSString.class] && self.name.length > 0;
}
@end

@interface SCNeteaseTrackDTO : NSObject <YYModel>
@property (nonatomic, strong) NSNumber *sourceID;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSArray<SCNeteaseCreditDTO *> *artists;
@property (nonatomic, strong) SCNeteaseCreditDTO *album;
@property (nonatomic, strong) NSNumber *milliseconds;
@property (nonatomic, copy) NSString *picture;
@end
@implementation SCNeteaseTrackDTO
+ (nullable NSDictionary *)modelCustomPropertyMapper {
    return @{
        @"sourceID" : @"id",
        @"artists" : @[ @"ar", @"artists" ],
        @"album" : @[ @"al", @"album" ],
        @"milliseconds" : @[ @"dt", @"duration" ],
        @"picture" : @[ @"al.picUrl", @"album.picUrl" ]
    };
}

+ (nullable NSDictionary *)modelContainerPropertyGenericClass {
    return @{@"artists" : SCNeteaseCreditDTO.class};
}

- (BOOL)modelCustomTransformFromDictionary:(NSDictionary *)row {
    if (!SCValidID(row[@"id"]) || ![row[@"name"] isKindOfClass:NSString.class] || !self.name.length)
        return NO;
    id duration = row[@"dt"] ?: row[@"duration"];
    if (duration && duration != NSNull.null &&
        (![duration isKindOfClass:NSNumber.class] ||
         CFGetTypeID((__bridge CFTypeRef)duration) == CFBooleanGetTypeID() ||
         (!isfinite([duration doubleValue]) || [duration doubleValue] < 0)))
        return NO;
    id credits = row[@"ar"] ?: row[@"artists"];
    if (credits && credits != NSNull.null &&
        (![credits isKindOfClass:NSArray.class] || [credits count] != self.artists.count))
        return NO;
    id album = row[@"al"] ?: row[@"album"];
    return !album || album == NSNull.null || [album isKindOfClass:NSDictionary.class];
}

- (SCTrack *)track {
    SCTrack *track = [SCTrack new];
    track.identifier = self.sourceID.stringValue;
    track.title = self.name;
    NSMutableArray *credits = [NSMutableArray array];
    for (SCNeteaseCreditDTO *dto in self.artists) {
        SCArtist *artist = [SCArtist new];
        artist.identifier = SCValidID(dto.sourceID) ? dto.sourceID.stringValue : @"";
        artist.name = dto.name;
        [credits addObject:artist];
    }
    track.artists = credits;
    track.artist = credits.firstObject;
    track.subtitle = [[credits valueForKey:@"name"] componentsJoinedByString:@", "];
    if (self.album.name.length) {
        SCAlbum *album = [SCAlbum new];
        album.title = self.album.name;
        album.identifier = SCValidID(self.album.sourceID) ? self.album.sourceID.stringValue : @"";
        track.album = album;
        track.albumIdentifier = album.identifier;
    }
    track.duration = self.milliseconds.doubleValue / 1000.0;
    track.artworkName = @"";
    track.artworkURL = SCArtworkURL(self.picture);
    track.album.artworkURL = track.artworkURL;
    return track;
}
@end

NSArray<SCTrack *> *_Nullable SCMapTracks(id rows) {
    if (![rows isKindOfClass:NSArray.class])
        return nil;
    NSArray *dtos = [NSArray yy_modelArrayWithClass:SCNeteaseTrackDTO.class json:rows];
    if (!dtos || dtos.count != [rows count])
        return nil;
    NSMutableArray *tracks = [NSMutableArray arrayWithCapacity:dtos.count];
    for (SCNeteaseTrackDTO *dto in dtos)
        [tracks addObject:[dto track]];
    return tracks.copy;
}

static NSNumber *SCCount(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() &&
                   isfinite([value doubleValue]) && [value doubleValue] >= 0
               ? value
               : nil;
}
SCPlaylist *SCMapPlaylist(id row) {
    if (![row isKindOfClass:NSDictionary.class])
        return nil;
    SCRecommendedPlaylistDTO *dto = [SCRecommendedPlaylistDTO yy_modelWithDictionary:row];
    if (!dto)
        return nil;
    SCPlaylist *playlist = dto.playlist;
    playlist.artworkURL = SCArtworkURL(row[@"coverImgUrl"]) ?: dto.artworkURL;
    playlist.subtitle = [row[@"description"] isKindOfClass:NSString.class] ? row[@"description"] : @"";
    NSDictionary *creator = [row[@"creator"] isKindOfClass:NSDictionary.class] ? row[@"creator"] : @{};
    playlist.creatorName = [creator[@"nickname"] isKindOfClass:NSString.class] ? creator[@"nickname"] : @"";
    playlist.creatorAvatarURL = SCArtworkURL(creator[@"avatarUrl"]);
    playlist.trackCount = SCCount(row[@"trackCount"]);
    playlist.playCount = SCCount(row[@"playCount"]);
    playlist.subscribedCount = SCCount(row[@"subscribedCount"]);
    return playlist;
}
SCArtist *SCMapArtist(id row) {
    if (![row isKindOfClass:NSDictionary.class])
        return nil;
    SCRecommendedPlaylistDTO *dto = [SCRecommendedPlaylistDTO yy_modelWithDictionary:row];
    if (!dto)
        return nil;
    SCArtist *artist = [SCArtist new];
    artist.identifier = dto.playlistID.stringValue;
    artist.name = dto.title;
    artist.artworkURL = SCArtworkURL(row[@"avatar"]) ?: SCArtworkURL(row[@"img1v1Url"]) ?: dto.artworkURL;
    artist.backgroundURL = SCArtworkURL(row[@"cover"]) ?: dto.artworkURL;
    artist.biography = [row[@"briefDesc"] isKindOfClass:NSString.class] ? row[@"briefDesc"] : @"";
    artist.musicCount = SCCount(row[@"musicSize"]);
    artist.albumCount = SCCount(row[@"albumSize"]);
    return artist;
}
SCAlbum *SCMapAlbum(id row) {
    if (![row isKindOfClass:NSDictionary.class])
        return nil;
    SCRecommendedPlaylistDTO *dto = [SCRecommendedPlaylistDTO yy_modelWithDictionary:row];
    if (!dto)
        return nil;
    SCAlbum *album = [SCAlbum new];
    album.identifier = dto.playlistID.stringValue;
    album.title = dto.title;
    album.artworkURL = dto.artworkURL;
    album.artist = SCMapArtist(row[@"artist"]);
    album.subtitle = album.artist.name ?: @"";
    album.albumDescription = [row[@"description"] isKindOfClass:NSString.class] ? row[@"description"] : @"";
    album.releaseType = [row[@"type"] isKindOfClass:NSString.class] ? row[@"type"] : @"";
    album.publishTime = SCCount(row[@"publishTime"]);
    album.trackCount = SCCount(row[@"size"]);
    if (album.publishTime.doubleValue > 0) {
        NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
        calendar.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        album.releaseYear =
            [calendar component:NSCalendarUnitYear
                       fromDate:[NSDate dateWithTimeIntervalSince1970:album.publishTime.doubleValue / 1000.0]];
    }
    return album;
}
