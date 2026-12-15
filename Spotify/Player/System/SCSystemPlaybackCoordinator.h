#import <Foundation/Foundation.h>
#import "SCPlaybackManager.h"
NS_ASSUME_NONNULL_BEGIN
// 进程级系统适配器；不拥有第二套音频引擎。
@interface SCSystemPlaybackCoordinator : NSObject
- (instancetype)initWithManager:(SCPlaybackManager *)manager;
- (void)start;
- (void)stop;
@end
NS_ASSUME_NONNULL_END
