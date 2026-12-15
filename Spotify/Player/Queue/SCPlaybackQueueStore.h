#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface SCPlaybackQueueStore : NSObject
- (instancetype)initWithURL:(NSURL *)url;
- (void)loadWithCompletion:(void (^)(NSDictionary *_Nullable state))completion;
- (void)saveState:(NSDictionary *)state;
- (void)flushWithCompletion:(dispatch_block_t)completion;
@end
NS_ASSUME_NONNULL_END
