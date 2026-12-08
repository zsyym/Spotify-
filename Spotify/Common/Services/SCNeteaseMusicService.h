//
//  SCNeteaseMusicService.h
//  Spotify
//
//  Created by MacBook Air on 2026/11/25.
//

#import <Foundation/Foundation.h>
#import "SCMusicItem.h"
#import "SCPlaybackResource.h"

@class SCPlaylist, SCTrack, SCAlbum, SCArtist;

NS_ASSUME_NONNULL_BEGIN

typedef void (^SCRecommendPlaylistSuccessBlock)(NSArray<SCPlaylist *> *playlists);
typedef void (^SCMusicServiceFailureBlock)(NSError *error);

@protocol SCRecommendedPlaylistProviding <NSObject>

- (nullable NSURLSessionTask *)fetchRecommendedPlaylistWithLimit:(NSUInteger)limit
                                                         success:(SCRecommendPlaylistSuccessBlock)success
                                                         failure:(SCMusicServiceFailureBlock)failure;

@end

@protocol SCPlaylistDetailProviding <NSObject>
- (nullable NSURLSessionTask *)fetchPlaylist:(NSString *)identifier
                                     success:(void (^)(SCPlaylist *playlist))success
                                     failure:(SCMusicServiceFailureBlock)failure;
- (nullable NSURLSessionTask *)fetchTracksForPlaylist:(NSString *)identifier
                                                limit:(NSUInteger)limit
                                               offset:(NSUInteger)offset
                                              success:(void (^)(NSArray<SCTrack *> *tracks))success
                                              failure:(SCMusicServiceFailureBlock)failure;
@end

@protocol SCMusicCatalogProviding <SCRecommendedPlaylistProviding>
- (nullable NSURLSessionTask *)fetchHomeKind:(NSString *)kind
                                  completion:
                                      (void (^)(NSArray<id<SCMusicItem>> *items, NSError *_Nullable error))completion;
- (nullable NSURLSessionTask *)fetchAlbum:(NSString *)identifier
                               completion:(void (^)(SCAlbum *_Nullable album, NSError *_Nullable error))completion;
- (nullable NSURLSessionTask *)fetchArtist:(NSString *)identifier
                                completion:(void (^)(SCArtist *_Nullable artist, NSError *_Nullable error))completion;
- (nullable NSURLSessionTask *)fetchArtistTracks:(NSString *)identifier
                                      completion:
                                          (void (^)(NSArray<SCTrack *> *tracks, NSError *_Nullable error))completion;
- (nullable NSURLSessionTask *)
    fetchArtistAlbums:(NSString *)identifier
               offset:(NSUInteger)offset
           completion:(void (^)(NSArray<SCAlbum *> *albums, BOOL hasMore, NSError *_Nullable error))completion;
- (nullable NSURLSessionTask *)fetchSearchWords:(nullable NSString *)query
                                     completion:
                                         (void (^)(NSArray<NSString *> *words, NSError *_Nullable error))completion;
- (nullable NSURLSessionTask *)fetchLyrics:(NSString *)identifier
                                completion:(void (^)(NSString *_Nullable lyrics,
                                                     NSString *_Nullable translation,
                                                     NSError *_Nullable error))completion;
@end

@protocol SCMusicLyricsProviding <NSObject>
- (nullable NSURLSessionTask *)fetchLyricPayload:(NSString *)identifier
                                          legacy:(BOOL)legacy
                                      completion:(void (^)(NSDictionary *_Nullable payload,
                                                           NSError *_Nullable error))completion;
@end

@interface SCNeteaseMusicService : NSObject <SCRecommendedPlaylistProviding,
                                             SCPlaylistDetailProviding,
                                             SCResourceProviding,
                                             SCMusicCatalogProviding,
                                             SCMusicLyricsProviding>
- (nullable NSURLSessionTask *)
    searchKeyword:(NSString *)keyword
             type:(NSInteger)type
           offset:(NSUInteger)offset
            limit:(NSUInteger)limit
       completion:(void (^)(NSArray<id<SCMusicItem>> *items, NSUInteger total, NSError *_Nullable error))completion;
@end

NS_ASSUME_NONNULL_END
