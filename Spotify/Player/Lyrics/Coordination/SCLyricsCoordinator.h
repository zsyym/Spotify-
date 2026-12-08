#import "SCLyricsProvider.h"
#import "SCPlaybackManager.h"
#import "SCLyricsTimeline.h"
NS_ASSUME_NONNULL_BEGIN
@interface SCLyricsCoordinator : NSObject
@property (nonatomic, strong, readonly, nullable) SCLyricsModel *document;
@property (nonatomic, readonly) NSInteger currentIndex;
@property (nonatomic, readonly) int64_t currentTimeMs;
@property (nonatomic, readonly) BOOL loading, mappingAvailable;
@property (nonatomic, assign) int64_t userOffsetMs;
@property (nonatomic, copy, nullable) void (^changed)(SCLyricsCoordinator *coordinator);
- (instancetype)initWithManager:(SCPlaybackManager *)manager provider:(id<SCLyricsProviding>)provider;
- (void)start;
- (void)stop;
- (void)retry;
- (BOOL)seekToLineTimeMs:(int64_t)time;
@end
NS_ASSUME_NONNULL_END
