#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// 根容器持有协调器；协调器不持有播放器或播放引擎。
@interface SCPlayerPresentationCoordinator : NSObject <UIViewControllerTransitioningDelegate>
- (void)presentFrom:(UIViewController *)presenter sourceView:(UIView *)source;
- (void)handleDismissPan:(UIPanGestureRecognizer *)pan from:(UIViewController *)controller;
@end

NS_ASSUME_NONNULL_END
