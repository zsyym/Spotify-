#import "SCHomeDataProvider.h"

@protocol SCRecommendedPlaylistProviding;

NS_ASSUME_NONNULL_BEGIN

/// Call load and cancel on the main thread. Completion is asynchronous on the main queue.
/// 同一加载会多次交付分区快照，全部 loading 为 NO 表示本轮结算。旧代次或取消后不再交付。
@interface SCRemoteHomeProvider : NSObject <SCHomeDataProviding>

- (instancetype)initWithService:(id<SCRecommendedPlaylistProviding>)service NS_DESIGNATED_INITIALIZER;
- (void)cancelLoading;

@end

NS_ASSUME_NONNULL_END
