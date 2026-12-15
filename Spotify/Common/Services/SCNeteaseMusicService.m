//
//  SCNeteaseMusicService.m
//  Spotify
//
//  Created by MacBook Air on 2026/11/25.
//

#import "SCNeteaseMusicService.h"

#import "SCNetworkClient.h"
#import "SCPlaylist.h"
#import "SCAlbum.h"
#import "SCMusicResponseMapper.h"
#import <CoreFoundation/CoreFoundation.h>
#import <YYModel/YYModel.h>

NS_ASSUME_NONNULL_BEGIN

static NSString *const SCMusicServiceErrorDomain = @"SCNeteaseMusicServiceErrorDomain";
static NSString *const SCAPIResponseCodeKey = @"SCAPIResponseCode";

typedef NS_ENUM(NSInteger, SCMusicServiceErrorCode) {
    SCMusicServiceErrorInvalidResponse = 1,
    SCMusicServiceErrorAPIRejected,
};

static NSError *SCInvalidResponseError(NSString *description) {
    return [NSError errorWithDomain:SCMusicServiceErrorDomain
                               code:SCMusicServiceErrorInvalidResponse
                           userInfo:@{NSLocalizedDescriptionKey : description}];
}

// 仅业务层接触原始 JSON；YYModel 将接口嵌套字段映射成稳定的歌词载荷。
@interface SCLyricsPayloadDTO : NSObject
@property (nonatomic, copy) NSString *lrc, *tlyric, *romalrc, *yrc, *ytlrc, *yromalrc;
@end
@implementation SCLyricsPayloadDTO

+ (NSDictionary *)modelCustomPropertyMapper {
    return @{
        @"lrc" : @"lrc.lyric",
        @"tlyric" : @"tlyric.lyric",
        @"romalrc" : @"romalrc.lyric",
        @"yrc" : @"yrc.lyric",
        @"ytlrc" : @"ytlrc.lyric",
        @"yromalrc" : @"yromalrc.lyric"
    };
}

@end

@implementation SCNeteaseMusicService

#pragma mark - Public Methods

- (nullable NSURLSessionTask *)fetchRecommendedPlaylistWithLimit:(NSUInteger)limit
                                                         success:(SCRecommendPlaylistSuccessBlock)success
                                                         failure:(SCMusicServiceFailureBlock)failure {
    return [self getPath:@"personalized"
              parameters:@{@"limit" : @(limit)}
                 success:^(NSDictionary *json) {
                     id result = json[@"result"];
                     if (![result isKindOfClass:NSArray.class]) {
                         failure(SCInvalidResponseError(@"Expected a playlist array in result."));
                         return;
                     }
                     NSArray *rows = result;
                     NSMutableArray<SCPlaylist *> *playlists = [NSMutableArray arrayWithCapacity:rows.count];
                     for (id row in rows) {
                         SCPlaylist *playlist = SCMapPlaylist(row);
                         if (!playlist) {
                             failure(SCInvalidResponseError(@"Invalid recommended playlist."));
                             return;
                         }
                         [playlists addObject:playlist];
                     }
                     success([playlists copy]);
                 }
                 failure:failure];
}

- (nullable NSURLSessionTask *)fetchPlaylist:(NSString *)identifier
                                     success:(void (^)(SCPlaylist *))success
                                     failure:(SCMusicServiceFailureBlock)failure {
    if (!SCValidIdentifier(identifier)) {
        failure(SCInvalidResponseError(@"Invalid playlist ID."));
        return nil;
    }
    return [self getPath:@"playlist/detail"
              parameters:@{@"id" : identifier}
                 success:^(NSDictionary *json) {
                     NSDictionary *row = json[@"playlist"];
                     SCPlaylist *playlist = SCMapPlaylist(row);
                     if (!playlist || ![playlist.identifier isEqual:identifier]) {
                         failure(SCInvalidResponseError(@"Unexpected playlist metadata."));
                         return;
                     }
                     NSArray *tracks = SCMapTracks(row[@"tracks"]);
                     NSArray *ids = row[@"trackIds"];
                     // An incomplete preview may omit unavailable entries. Only reuse a verified ordered prefix.
                     if ([ids isKindOfClass:NSArray.class] && tracks.count <= ids.count) {
                         NSUInteger prefix = 0;
                         for (SCTrack *track in tracks) {
                             id entry = ids[prefix];
                             id sourceID = [entry isKindOfClass:NSDictionary.class] ? entry[@"id"] : nil;
                             if (!SCValidID(sourceID) || ![[sourceID stringValue] isEqual:track.identifier])
                                 break;
                             prefix++;
                         }
                         playlist.tracks = [tracks subarrayWithRange:NSMakeRange(0, prefix)] ?: @[];
                     }
                     success(playlist);
                 }
                 failure:failure];
}

- (nullable NSURLSessionTask *)fetchTracksForPlaylist:(NSString *)identifier
                                                limit:(NSUInteger)limit
                                               offset:(NSUInteger)offset
                                              success:(void (^)(NSArray<SCTrack *> *))success
                                              failure:(SCMusicServiceFailureBlock)failure {
    if (!SCValidIdentifier(identifier) || !limit) {
        failure(SCInvalidResponseError(@"Invalid playlist page."));
        return nil;
    }
    return [self getPath:@"playlist/track/all"
              parameters:@{@"id" : identifier, @"limit" : @(limit), @"offset" : @(offset)}
                 success:^(NSDictionary *json) {
                     NSArray *tracks = SCMapTracks(json[@"songs"]);
                     if (!tracks || tracks.count > limit) {
                         failure(SCInvalidResponseError(@"Invalid songs page."));
                         return;
                     }
                     success(tracks);
                 }
                 failure:failure];
}

- (nullable NSURLSessionTask *)
    searchKeyword:(NSString *)keyword
             type:(NSInteger)type
           offset:(NSUInteger)offset
            limit:(NSUInteger)limit
       completion:(void (^)(NSArray<id<SCMusicItem>> *items, NSUInteger total, NSError *_Nullable error))completion {
    NSDictionary *keys = @{@1 : @"song", @10 : @"album", @100 : @"artist", @1000 : @"playlist"};
    NSString *key = keys[@(type)];
    return [self getPath:@"cloudsearch"
        parameters:@{@"keywords" : keyword, @"type" : @(type), @"limit" : @(limit), @"offset" : @(offset)}
        success:^(NSDictionary *json) {
            NSDictionary *result = json[@"result"];
            if (![result isKindOfClass:NSDictionary.class] || !key) {
                completion(@[], 0, SCInvalidResponseError(@"Invalid search result"));
                return;
            }
            NSNumber *count = result[[key stringByAppendingString:@"Count"]];
            NSArray *rows = result[[key stringByAppendingString:@"s"]];
            if (!rows && ([count isEqual:@0] || result.count == 0))
                rows = @[];
            if (![rows isKindOfClass:NSArray.class] ||
                (count &&
                 (![count isKindOfClass:NSNumber.class] ||
                  CFGetTypeID((__bridge CFTypeRef)count) == CFBooleanGetTypeID() || [count doubleValue] < 0))) {
                completion(@[], 0, SCInvalidResponseError(@"Invalid search page"));
                return;
            }
            NSMutableArray *items = [NSMutableArray array];
            if (type == 1) {
                NSArray *tracks = SCMapTracks(rows);
                if (tracks)
                    [items addObjectsFromArray:tracks];
            } else
                for (NSDictionary *row in rows) {
                    if (![row isKindOfClass:NSDictionary.class])
                        break;
                    id item = type == 1000 ? (id)SCMapPlaylist(row)
                              : type == 10 ? (id)SCMapAlbum(row)
                                           : (id)SCMapArtist(row);
                    if (!item)
                        break;
                    [items addObject:item];
                }
            if (items.count != rows.count) {
                completion(@[], 0, SCInvalidResponseError(@"Invalid search item"));
                return;
            }
            completion(items.copy, count ? count.unsignedIntegerValue : NSUIntegerMax, nil);
        }
        failure:^(NSError *error) {
            completion(@[], 0, error);
        }];
}

- (nullable NSURLSessionTask *)resourceForTrack:(NSString *)trackID
                                        quality:(SCAudioQuality)quality
                                     completion:(SCResourceCompletion)completion {
    NSString *level = SCQualityParameter(quality);
    if (!SCValidIdentifier(trackID) || !level) {
        NSError *error = [NSError
            errorWithDomain:SCResourceErrorDomain
                       code:level ? SCResourceInvalidResponse : SCResourceQualityUnavailable
                   userInfo:@{NSLocalizedDescriptionKey : level ? @"Invalid song ID." : @"Unsupported audio quality."}];
        completion(nil, error);
        return nil;
    }
    return [SCNetworkClient GET:@"song/url/v1"
        parameters:@{@"id" : trackID, @"level" : level}
        success:^(NSHTTPURLResponse *response, id json) {
            NSDate *now = [NSDate date];
            NSDate *deadline = nil;
            NSString *control = [[response valueForHTTPHeaderField:@"Cache-Control"] lowercaseString];
            if (control && ![control containsString:@"no-store"] && ![control containsString:@"no-cache"]) {
                for (NSString *part in [control componentsSeparatedByString:@","]) {
                    NSString *directive = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                    if ([directive hasPrefix:@"max-age="]) {
                        NSTimeInterval seconds = [[directive substringFromIndex:8] integerValue] -
                                                 [[response valueForHTTPHeaderField:@"Age"] integerValue];
                        if (seconds > 0)
                            deadline = [now dateByAddingTimeInterval:MIN(seconds, 60)];
                    }
                }
            }
            NSError *error = nil;
            SCPlaybackResource *resource = [SCPlaybackResource resourceFromResponse:json
                                                                            trackID:trackID
                                                                            quality:quality
                                                                           obtained:now
                                                                         reuseUntil:deadline
                                                                              error:&error];
            completion(resource, error);
        }
        failure:^(NSHTTPURLResponse *response, NSError *error) {
            completion(nil, error);
        }];
}

- (nullable NSURLSessionTask *)fetchHomeKind:(NSString *)kind
                                  completion:(void (^)(NSArray<id<SCMusicItem>> *, NSError *_Nullable))completion {
    NSDictionary *routes = @{
        @"songs" : @"personalized/newsong",
        @"albums" : @"album/newest",
        @"artists" : @"top/artists",
        @"charts" : @"toplist"
    };
    NSString *path = routes[kind];
    if (!path) {
        completion(@[], SCInvalidResponseError(@"Unknown home section"));
        return nil;
    }
    NSDictionary *parameters = [kind isEqual:@"songs"]     ? @{@"limit" : @6}
                               : [kind isEqual:@"artists"] ? @{@"limit" : @6, @"offset" : @0}
                                                           : @{};
    return [self getPath:path
        parameters:parameters
        success:^(NSDictionary *json) {
            NSString *key = [kind isEqual:@"songs"] ? @"result" : [kind isEqual:@"charts"] ? @"list" : kind;
            NSArray *rows = json[key];
            if (![rows isKindOfClass:NSArray.class]) {
                completion(@[], SCInvalidResponseError(@"Missing home collection"));
                return;
            }
            NSMutableArray *items = [NSMutableArray new];
            for (id row in rows) {
                if (![row isKindOfClass:NSDictionary.class]) {
                    completion(@[], SCInvalidResponseError(@"Invalid home item"));
                    return;
                }
                id item;
                if ([kind isEqual:@"songs"])
                    item = SCMapTracks(@[ row[@"song"] ?: @{} ]).firstObject;
                else if ([kind isEqual:@"albums"])
                    item = SCMapAlbum(row);
                else if ([kind isEqual:@"artists"])
                    item = SCMapArtist(row);
                else
                    item = SCMapPlaylist(row);
                if (!item) {
                    completion(@[], SCInvalidResponseError(@"Invalid home model"));
                    return;
                }
                [items addObject:item];
                if (items.count == 6)
                    break;
            }
            completion(items.copy, nil);
        }
        failure:^(NSError *error) {
            completion(@[], error);
        }];
}

- (nullable NSURLSessionTask *)fetchAlbum:(NSString *)identifier
                               completion:(void (^)(SCAlbum *_Nullable, NSError *_Nullable))completion {
    if (!SCValidIdentifier(identifier)) {
        completion(nil, SCInvalidResponseError(@"Invalid album ID"));
        return nil;
    }
    return [self getPath:@"album"
        parameters:@{@"id" : identifier}
        success:^(NSDictionary *json) {
            SCAlbum *album = SCMapAlbum(json[@"album"]);
            NSArray *tracks = SCMapTracks(json[@"songs"]);
            if (!album || !tracks || ![album.identifier isEqual:identifier]) {
                completion(nil, SCInvalidResponseError(@"Unexpected album contents"));
                return;
            }
            album.tracks = tracks;
            for (SCTrack *track in tracks) {
                if (track.albumIdentifier.length && ![track.albumIdentifier isEqual:identifier]) {
                    completion(nil, SCInvalidResponseError(@"Album track identity mismatch"));
                    return;
                }
                track.albumIdentifier = identifier;
                // 歌曲接口没有图片时只复用同一真实专辑的封面，不使用任意本地封面。
                if (!track.artworkURL)
                    track.artworkURL = album.artworkURL;
                if (!track.album) {
                    SCAlbum *summary = [SCAlbum new];
                    summary.identifier = identifier;
                    summary.title = album.title;
                    track.album = summary;
                }
            }
            completion(album, nil);
        }
        failure:^(NSError *error) {
            completion(nil, error);
        }];
}

- (nullable NSURLSessionTask *)fetchArtist:(NSString *)identifier
                                completion:(void (^)(SCArtist *_Nullable, NSError *_Nullable))completion {
    if (!SCValidIdentifier(identifier)) {
        completion(nil, SCInvalidResponseError(@"Invalid artist ID"));
        return nil;
    }
    return [self getPath:@"artist/detail"
        parameters:@{@"id" : identifier}
        success:^(NSDictionary *json) {
            NSDictionary *data = json[@"data"];
            SCArtist *artist = [data isKindOfClass:NSDictionary.class] ? SCMapArtist(data[@"artist"]) : nil;
            if (!artist || ![artist.identifier isEqual:identifier]) {
                completion(nil, SCInvalidResponseError(@"Unexpected artist"));
                return;
            }
            completion(artist, nil);
        }
        failure:^(NSError *error) {
            completion(nil, error);
        }];
}

- (nullable NSURLSessionTask *)fetchArtistTracks:(NSString *)identifier
                                      completion:(void (^)(NSArray<SCTrack *> *, NSError *_Nullable))completion {
    if (!SCValidIdentifier(identifier)) {
        completion(@[], SCInvalidResponseError(@"Invalid artist ID"));
        return nil;
    }
    return [self getPath:@"artist/top/song"
        parameters:@{@"id" : identifier}
        success:^(NSDictionary *json) {
            NSArray *tracks = SCMapTracks(json[@"songs"]);
            completion(tracks ?: @[], tracks ? nil : SCInvalidResponseError(@"Invalid artist tracks"));
        }
        failure:^(NSError *error) {
            completion(@[], error);
        }];
}

- (nullable NSURLSessionTask *)fetchArtistAlbums:(NSString *)identifier
                                          offset:(NSUInteger)offset
                                      completion:(void (^)(NSArray<SCAlbum *> *, BOOL, NSError *_Nullable))completion {
    if (!SCValidIdentifier(identifier)) {
        completion(@[], NO, SCInvalidResponseError(@"Invalid artist ID"));
        return nil;
    }
    return [self getPath:@"artist/album"
        parameters:@{@"id" : identifier, @"limit" : @20, @"offset" : @(offset)}
        success:^(NSDictionary *json) {
            NSArray *rows = json[@"hotAlbums"];
            NSMutableArray *albums = [NSMutableArray new];
            if (![rows isKindOfClass:NSArray.class]) {
                completion(@[], NO, SCInvalidResponseError(@"Missing artist albums"));
                return;
            }
            for (id row in rows) {
                SCAlbum *album = SCMapAlbum(row);
                if (!album) {
                    completion(@[], NO, SCInvalidResponseError(@"Invalid artist album"));
                    return;
                }
                [albums addObject:album];
            }
            id more = json[@"more"];
            if (rows.count > 20 || (more && more != NSNull.null && ![more isKindOfClass:NSNumber.class])) {
                completion(@[], NO, SCInvalidResponseError(@"Invalid artist album page"));
                return;
            }
            completion(albums.copy, [more isKindOfClass:NSNumber.class] && [more boolValue] && rows.count > 0, nil);
        }
        failure:^(NSError *error) {
            completion(@[], NO, error);
        }];
}

- (nullable NSURLSessionTask *)fetchSearchWords:(nullable NSString *)query
                                     completion:(void (^)(NSArray<NSString *> *, NSError *_Nullable))completion {
    BOOL suggestions = query.length > 0;
    return [self getPath:suggestions ? @"search/suggest" : @"search/hot/detail"
        parameters:suggestions ? @{@"keywords" : query, @"type" : @"mobile"} : @{}
        success:^(NSDictionary *json) {
            id root = json[@"result"];
            id rows = suggestions ? ([root isKindOfClass:NSDictionary.class] ? root[@"allMatch"] : nil) : json[@"data"];
            if (suggestions && !rows && [root isKindOfClass:NSDictionary.class])
                rows = @[];
            if (![rows isKindOfClass:NSArray.class]) {
                completion(@[], SCInvalidResponseError(@"Invalid search suggestions"));
                return;
            }
            NSMutableOrderedSet *words = [NSMutableOrderedSet new];
            for (id row in rows) {
                id word = [row isKindOfClass:NSDictionary.class] ? row[suggestions ? @"keyword" : @"searchWord"] : nil;
                if (![word isKindOfClass:NSString.class]) {
                    completion(@[], SCInvalidResponseError(@"Invalid search word"));
                    return;
                }
                if ([word length])
                    [words addObject:word];
            }
            completion(words.array, nil);
        }
        failure:^(NSError *error) {
            completion(@[], error);
        }];
}

- (nullable NSURLSessionTask *)fetchLyricPayload:(NSString *)identifier
                                          legacy:(BOOL)legacy
                                      completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion {
    if (!SCValidIdentifier(identifier)) {
        completion(nil, SCInvalidResponseError(@"Invalid lyric song ID"));
        return nil;
    }
    return [self getPath:legacy ? @"lyric" : @"lyric/new"
        parameters:@{@"id" : identifier}
        success:^(NSDictionary *json) {
            SCLyricsPayloadDTO *dto = [SCLyricsPayloadDTO yy_modelWithDictionary:json];
            NSMutableDictionary *payload = [NSMutableDictionary new];
            for (NSString *key in @[ @"lrc", @"tlyric", @"romalrc", @"yrc", @"ytlrc", @"yromalrc" ]) {
                NSDictionary *node = [json[key] isKindOfClass:NSDictionary.class] ? json[key] : nil;
                NSString *value = [dto valueForKey:key];
                if ([node[@"lyric"] isKindOfClass:NSString.class] && value)
                    payload[key] = value;
            }
            for (NSString *flag in @[ @"nolyric", @"uncollected" ])
                if ([json[flag] isKindOfClass:NSNumber.class])
                    payload[flag] = @([json[flag] boolValue]);
            completion(payload.copy, nil);
        }
        failure:^(NSError *error) {
            completion(nil, error);
        }];
}

- (nullable NSURLSessionTask *)fetchLyrics:(NSString *)identifier
                                completion:
                                    (void (^)(NSString *_Nullable, NSString *_Nullable, NSError *_Nullable))completion {
    if (!SCValidIdentifier(identifier)) {
        completion(nil, nil, SCInvalidResponseError(@"Invalid lyric song ID"));
        return nil;
    }
    return [self getPath:@"lyric"
        parameters:@{@"id" : identifier}
        success:^(NSDictionary *json) {
            NSDictionary *lrc = [json[@"lrc"] isKindOfClass:NSDictionary.class] ? json[@"lrc"] : @{};
            NSDictionary *translated = [json[@"tlyric"] isKindOfClass:NSDictionary.class] ? json[@"tlyric"] : @{};
            NSString *lyrics = [lrc[@"lyric"] isKindOfClass:NSString.class] ? lrc[@"lyric"] : nil;
            NSString *translation = [translated[@"lyric"] isKindOfClass:NSString.class] ? translated[@"lyric"] : nil;
            completion(lyrics, translation, nil);
        }
        failure:^(NSError *error) {
            completion(nil, nil, error);
        }];
}

#pragma mark - Private Methods

- (nullable NSURLSessionTask *)getPath:(NSString *)path
                            parameters:(NSDictionary *)parameters
                               success:(void (^)(NSDictionary *))success
                               failure:(SCMusicServiceFailureBlock)failure {
    return [SCNetworkClient GET:path
        parameters:parameters
        success:^(NSHTTPURLResponse *_Nullable response, id _Nullable responseObject) {
            if (![responseObject isKindOfClass:NSDictionary.class]) {
                failure(SCInvalidResponseError(@"Expected a JSON object from music service."));
                return;
            }
            NSDictionary *json = responseObject;
            id code = json[@"code"];
            if (![code isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)code) == CFBooleanGetTypeID()) {
                failure(SCInvalidResponseError(@"Expected a numeric API code."));
                return;
            }
            if (![code isEqualToNumber:@200]) {
                NSString *description = [NSString stringWithFormat:@"Music request returned API code %@", code];
                NSError *error =
                    [NSError errorWithDomain:SCMusicServiceErrorDomain
                                        code:SCMusicServiceErrorAPIRejected
                                    userInfo:@{NSLocalizedDescriptionKey : description, SCAPIResponseCodeKey : code}];
                failure(error);
                return;
            }
            success(json);
        }
        failure:^(NSHTTPURLResponse *_Nullable response, NSError *error) {
            failure(error);
        }];
}

@end
NS_ASSUME_NONNULL_END
