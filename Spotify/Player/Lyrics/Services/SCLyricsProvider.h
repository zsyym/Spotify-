#import "SCLyricsModel.h"
#import "SCPlaybackSnapshot.h"
#import "SCNeteaseMusicService.h"

@class SCCacheStatistics;

NS_ASSUME_NONNULL_BEGIN
@interface SCLyricsRequest : NSObject
@property (atomic, readonly, getter=isCancelled) BOOL cancelled;
- (void)cancel;
@end
@protocol SCLyricsProviding <NSObject>
- (SCLyricsRequest *)loadTrack:(SCPlaybackTrack *)track completion:(void (^)(SCLyricsModel *model))completion;
@end
@interface SCLyricsProvider : NSObject <SCLyricsProviding>
@property (class, nonatomic, readonly) SCLyricsProvider *sharedProvider;
@property (nonatomic, readonly) NSUInteger cacheHits, parsedDocuments;
@property (nonatomic, readonly) SCCacheStatistics *cacheStatistics;
- (instancetype)initWithService:(id<SCMusicLyricsProviding>)service sourceIdentifier:(NSString *)source;
- (void)clearCache;
+ (SCLyricsRequest *)loadTrack:(SCPlaybackTrack *)track completion:(void (^)(SCLyricsModel *model))completion;
@end
NS_ASSUME_NONNULL_END
