#import "SCPlaybackSnapshot.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, SCRepeatMode) { SCRepeatModeOff, SCRepeatModeAll, SCRepeatModeOne };
typedef NSUInteger (^SCQueueRandomSource)(NSUInteger upperBound);

@interface SCPlaybackQueueItem : NSObject
@property (nonatomic, copy, readonly) NSString *queueItemID;
@property (nonatomic, strong, readonly) SCPlaybackTrack *track;
@property (nonatomic, readonly) BOOL priority;
- (instancetype)initWithTrack:(SCPlaybackTrack *)track identifier:(NSString *)identifier priority:(BOOL)priority;
@end

@interface SCPlaybackQueueSnapshot : NSObject
@property (nonatomic, copy, readonly) NSArray<SCPlaybackQueueItem *> *originalItems, *orderedItems, *priorityItems;
@property (nonatomic, copy, readonly) NSArray<SCPlaybackQueueItem *> *upcomingItems;
@property (nonatomic, strong, readonly, nullable) SCPlaybackQueueItem *currentItem;
@property (nonatomic, readonly) BOOL shuffleEnabled, canGoBack;
@property (nonatomic, readonly) SCRepeatMode repeatMode;
@property (nonatomic, readonly) NSUInteger version, historyForwardCount;
@end

// 由调用方在同一串行环境访问；生产环境沿用 PlaybackManager 的主线程事件队列。
@interface SCPlaybackQueueManager : NSObject
@property (nonatomic, strong, readonly) SCPlaybackQueueSnapshot *snapshot;
- (instancetype)initWithRandomSource:(SCQueueRandomSource)randomSource;
- (void)replaceTracks:(NSArray<SCPlaybackTrack *> *)tracks index:(NSUInteger)index;
- (void)setShuffleEnabled:(BOOL)enabled;
- (void)setRepeatMode:(SCRepeatMode)mode;
- (nullable SCPlaybackQueueItem *)advanceNaturally:(BOOL)natural;
- (nullable SCPlaybackQueueItem *)previousItem;
- (nullable SCPlaybackQueueItem *)selectItemID:(NSString *)identifier;
- (void)appendTrack:(SCPlaybackTrack *)track playNext:(BOOL)playNext;
- (void)removeItemID:(NSString *)identifier;
- (void)moveUpcomingItemID:(NSString *)identifier beforeItemID:(nullable NSString *)target;
- (void)clearUpcoming;
- (NSDictionary *)persistentState;
- (BOOL)restoreState:(NSDictionary *)state;
@end

NS_ASSUME_NONNULL_END
