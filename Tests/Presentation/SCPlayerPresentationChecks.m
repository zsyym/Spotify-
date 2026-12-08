#import <UIKit/UIKit.h>
#import "SCPlayerPresentationCoordinator.h"
#import "SCPlayerViewController.h"
#import "SCPlayerView.h"
#import "SCMiniPlayerView.h"
#import "SCPlaybackManager.h"
#import "SCMainTabBarController.h"

@interface SCTransitionContext : NSObject <UIViewControllerContextTransitioning>
@property (nonatomic, strong) UIView *containerView;
@property (nonatomic, strong) UIViewController *from, *to;
@property (nonatomic) BOOL transitionWasCancelled, completed, succeeded;
@end
@implementation SCTransitionContext
- (BOOL)isAnimated {
    return YES;
}
- (BOOL)isInteractive {
    return YES;
}
- (UIModalPresentationStyle)presentationStyle {
    return UIModalPresentationCustom;
}
- (CGAffineTransform)targetTransform {
    return CGAffineTransformIdentity;
}
- (UIViewController *)viewControllerForKey:(UITransitionContextViewControllerKey)key {
    return [key isEqual:UITransitionContextFromViewControllerKey] ? self.from : self.to;
}
- (UIView *)viewForKey:(UITransitionContextViewKey)key {
    return [key isEqual:UITransitionContextFromViewKey] ? self.from.view : self.to.view;
}
- (CGRect)initialFrameForViewController:(UIViewController *)vc {
    return self.containerView.bounds;
}
- (CGRect)finalFrameForViewController:(UIViewController *)vc {
    return self.containerView.bounds;
}
- (void)updateInteractiveTransition:(CGFloat)percentComplete {
}
- (void)finishInteractiveTransition {
}
- (void)cancelInteractiveTransition {
}
- (void)pauseInteractiveTransition {
}
- (void)completeTransition:(BOOL)didComplete {
    self.completed = YES;
    self.succeeded = didComplete;
}
@end

static void SCCheckTransition(BOOL presenting, BOOL cancel, BOOL changeTrack) {
    @autoreleasepool {
        SCPlayerPresentationCoordinator *owner = [SCPlayerPresentationCoordinator new];
        UIViewController *root = [UIViewController new];
        [root loadViewIfNeeded];
        SCPlayerViewController *player = [SCPlayerViewController new];
        [player loadViewIfNeeded];
        SCTransitionContext *context = [SCTransitionContext new];
        context.containerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
        context.from = presenting ? root : player;
        context.to = presenting ? player : root;
        context.from.view.frame = context.containerView.bounds;
        [context.containerView addSubview:context.from.view];
        UIView *presentingParent = [[UIView alloc] initWithFrame:context.containerView.bounds];
        if (!presenting)
            [presentingParent addSubview:root.view];
        context.transitionWasCancelled = cancel;
        id<UIViewControllerAnimatedTransitioning> animator =
            presenting ? [owner animationControllerForPresentedController:player
                                                     presentingController:root
                                                         sourceController:root]
                       : [owner animationControllerForDismissedController:player];
        UIViewPropertyAnimator *property = (id)[animator interruptibleAnimatorForTransition:context];
        [property startAnimation];
        [property pauseAnimation];
        if (changeTrack)
            [NSNotificationCenter.defaultCenter postNotificationName:SCPlaybackDidChangeNotification
                                                              object:SCPlaybackManager.sharedManager];
        [property stopAnimation:NO];
        [property finishAnimationAtPosition:cancel ? UIViewAnimatingPositionStart : UIViewAnimatingPositionEnd];
        NSCAssert(context.completed && context.succeeded == !cancel, @"转场完成与取消结果");
        NSCAssert(CGAffineTransformIsIdentity(player.view.transform) && player.view.alpha == 1, @"转场恢复真实视图");
        NSCAssert(!((SCPlayerView *)player.view).transitionArtworkView.hidden, @"真实封面恢复");
        NSCAssert(context.containerView.subviews.count <= 2, @"无临时快照残留");
        if (!presenting)
            NSCAssert(root.view.superview == presentingParent, @"关闭不能搬走根视图造成黑屏");
    }
}

int main(void) {
    @autoreleasepool {
        SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
        SCTrack *a = [SCTrack new];
        a.identifier = @"347230";
        a.title = @"仅测试身份";
        SCPlaybackQueueManager *queue = [SCPlaybackQueueManager new];
        [queue replaceTracks:@[ [[SCPlaybackTrack alloc] initWithTrack:a] ] index:0];
        SCPlaybackSnapshot * (^state)(NSUInteger, double, double) =
            ^SCPlaybackSnapshot *(NSUInteger session, double progress, double duration) {
                return [[SCPlaybackSnapshot alloc] initWithQueue:@[ queue.snapshot.currentItem.track ]
                                                           index:0
                                                          source:@"测试"
                                                           state:SCPlaybackPaused
                                                         session:session
                                                         version:session
                                                           issue:SCPlaybackIssueNone
                                                         seeking:NO
                                                        resource:nil
                                                sourceIdentifier:nil
                                                   wantsPlayback:NO
                                                        duration:duration
                                                   statusMessage:nil
                                                        progress:progress
                                                            mode:SCPlaybackModeSequential
                                                        favorite:NO
                                                   queueSnapshot:queue.snapshot];
            };
        SCPlayerView *page = [SCPlayerView new];
        [page render:state(1, 5, 30)];
        NSCAssert([page.progressView valueForKey:@"elapsed"] != nil, @"时间标签可用");
        NSCAssert(page.progressView.slider.value == 5, @"真实进度");
        [page.progressView.slider setValue:20];  // KVC below emulates local drag without a synthetic UITouch.
        [page.progressView.slider setValue:@YES forKey:@"scrubbing"];
        [page render:state(1, 6, 30) changes:SCPlaybackChangeProgress];
        NSCAssert(page.progressView.slider.value == 20, @"拖动不被时间回调覆盖");
        [page render:state(2, 0, 30) changes:SCPlaybackChangeTrack];
        NSCAssert(!page.progressView.slider.isTracking && page.progressView.slider.value == 0, @"切歌取消旧拖动");
        [page render:state(3, 12, 0)];
        NSCAssert(!page.progressView.slider.enabled, @"未知时长不允许 seek");
        NSCAssert(page.progressView.slider.value == 0, @"未知时长不伪造满格进度");
        printf("Progress preview, session cancellation and unknown-duration checks passed.\n");
        for (NSUInteger i = 0; i < 8; i++)
            SCCheckTransition(i % 2, i % 3 == 0, i % 3 == 1);
        printf("Transition animator finish/cancel and cleanup checks passed (8 combinations).\n");
        __weak SCPlayerViewController *released;
        @autoreleasepool {
            SCPlayerViewController *controller = [SCPlayerViewController new];
            [controller loadViewIfNeeded];
            released = controller;
        }
        NSCAssert(!released, @"播放器页面释放不依赖全局播放器");
        NSCAssert(manager == SCPlaybackManager.sharedManager, @"全局播放管理器身份不变");
        printf("Player deallocation and manager identity checks passed.\n");
        SCMainTabBarController *tabs = [SCMainTabBarController new];
        [tabs loadViewIfNeeded];
        id mini = [tabs valueForKey:@"miniPlayer"];
        for (NSUInteger i = 0; i < 3; i++)
            tabs.selectedIndex = i;
        NSCAssert(mini == [tabs valueForKey:@"miniPlayer"], @"切标签不重建迷你播放器");
        printf("Single mini-player across tabs check passed.\n");
    }
    return 0;
}
