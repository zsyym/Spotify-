#import "SCPlaybackSnapshot.h"
#import "SCPlaybackResource.h"
#import "SCAudioEngine.h"
#import "SCPlaybackQueueManager.h"

@class SCPlaybackQueueStore;

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const SCPlaybackDidChangeNotification;

FOUNDATION_EXPORT NSNotificationName const SCPlaybackProgressDidChange;

// Access on the main thread. Each change publishes one coherent snapshot.
@interface SCPlaybackManager : NSObject
@property (class, nonatomic, readonly) SCPlaybackManager *sharedManager;
@property (nonatomic, strong, readonly) SCPlaybackSnapshot *snapshot;
- (void)playQueue:(NSArray<SCTrack *> *)queue atIndex:(NSUInteger)index source:(NSString *)source;
// 播放来源上下文（如 album:18905）；资源请求仍使用歌曲的真实数字 ID。
@property (nonatomic, copy, readonly, nullable) NSString *sourceIdentifier;
- (void)playQueue:(NSArray<SCTrack *> *)queue
          atIndex:(NSUInteger)index
           source:(NSString *)source
       identifier:(nullable NSString *)identifier;
@property (nonatomic, strong, readonly) SCPlaybackQueueSnapshot *queueSnapshot;
- (void)selectQueueItemID:(NSString *)identifier;
- (void)addTrack:(SCTrack *)track playNext:(BOOL)playNext;
- (void)removeQueueItemID:(NSString *)identifier;
- (void)moveQueueItemID:(NSString *)identifier beforeItemID:(nullable NSString *)target;
- (void)clearUpcomingQueue;
- (void)selectQueueIndex:(NSUInteger)index;
@property (nonatomic, strong, readonly, nullable) SCPlaybackResource *currentResource;
@property (nonatomic, strong, readonly, nullable) NSError *resourceError;
- (instancetype)initWithResourceProvider:(id<SCResourceProviding>)provider;
- (instancetype)initWithResourceProvider:(id<SCResourceProviding>)provider engine:(id<SCAudioEngine>)engine;
- (instancetype)initWithResourceProvider:(id<SCResourceProviding>)provider
                                  engine:(id<SCAudioEngine>)engine
                              queueStore:(nullable SCPlaybackQueueStore *)queueStore;
- (void)resolveCurrentResourceWithQuality:(SCAudioQuality)quality;
- (void)play;
- (void)pause;
- (void)stop;
- (void)switchQueueToAccount:(nullable NSString *)identifier;
- (void)retry;
- (void)replay;
- (void)togglePlayback;
- (void)skipBy:(NSInteger)direction;
- (void)seekTo:(NSTimeInterval)seconds;
- (void)toggleShuffle;
- (void)cycleRepeatMode;
- (void)toggleFavorite;
- (void)beginSystemInterruption;
- (void)endSystemInterruptionShouldResume:(BOOL)resume;
- (void)resetSystemMediaServices;
- (void)setSystemShuffleEnabled:(BOOL)enabled;
- (void)setSystemRepeatMode:(NSUInteger)mode;
@end

// 只在主线程创建/取消；先注册再立即交付当前快照。调用方持有 token，回调弱引用页面。
@interface SCPlaybackObservation : NSObject
@property (nonatomic) BOOL deliversInBackground;
- (instancetype)initWithManager:(SCPlaybackManager *)manager
                        handler:(void (^)(SCPlaybackSnapshot *state, SCPlaybackChanges changes))handler;
- (void)invalidate;
@end

NS_ASSUME_NONNULL_END
