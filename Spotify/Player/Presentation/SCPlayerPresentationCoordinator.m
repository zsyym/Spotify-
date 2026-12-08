#import "SCPlayerPresentationCoordinator.h"
#import "SCPlayerViewController.h"
#import "SCPlayerView.h"
#import "SCPlaybackManager.h"
#import "SCMusicStyle.h"

@interface SCPlayerPresentationCoordinator ()
@property (nonatomic, weak) UIView *sourceView;
@property (nonatomic, weak) SCPlayerViewController *player;
@property (nonatomic, strong) UIPercentDrivenInteractiveTransition *interaction;
@end

@interface SCPlayerTransitionAnimator : NSObject <UIViewControllerAnimatedTransitioning>
@property (nonatomic) BOOL presenting;
@property (nonatomic, weak) SCPlayerPresentationCoordinator *owner;
@property (nonatomic, strong) UIViewPropertyAnimator *animator;
@end

@implementation SCPlayerPresentationCoordinator

- (instancetype)init {
    if ((self = [super init]))
        [NSNotificationCenter.defaultCenter addObserver:self
                                               selector:@selector(backgrounded:)
                                                   name:UIApplicationWillResignActiveNotification
                                                 object:nil];
    return self;
}
- (void)backgrounded:(NSNotification *)note {
    [self.interaction cancelInteractiveTransition];
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)presentFrom:(UIViewController *)presenter sourceView:(UIView *)source {
    if (presenter.presentedViewController || self.player || !SCPlaybackManager.sharedManager.snapshot.track)
        return;
    self.sourceView = source;
    SCPlayerViewController *player = [SCPlayerViewController new];
    self.player = player;
    player.modalPresentationStyle = UIModalPresentationCustom;
    player.transitioningDelegate = self;
    [presenter presentViewController:player animated:YES completion:nil];
}

- (id<UIViewControllerAnimatedTransitioning>)animationControllerForPresentedController:(UIViewController *)presented
                                                                  presentingController:(UIViewController *)presenting
                                                                      sourceController:(UIViewController *)source {
    SCPlayerTransitionAnimator *animator = [SCPlayerTransitionAnimator new];
    animator.presenting = YES;
    animator.owner = self;
    return animator;
}

- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)dismissed {
    SCPlayerTransitionAnimator *animator = [SCPlayerTransitionAnimator new];
    animator.owner = self;
    return animator;
}

- (id<UIViewControllerInteractiveTransitioning>)interactionControllerForDismissal:
    (id<UIViewControllerAnimatedTransitioning>)animator {
    return self.interaction;
}

- (void)handleDismissPan:(UIPanGestureRecognizer *)pan from:(UIViewController *)controller {
    CGFloat height = MAX(1, controller.view.bounds.size.height);
    CGFloat fraction = MAX(0, MIN(1, [pan translationInView:controller.view].y / height));
    switch (pan.state) {
        case UIGestureRecognizerStateBegan:
            if (controller.presentedViewController || controller.isBeingDismissed || controller.isBeingPresented)
                return;
            self.interaction = [UIPercentDrivenInteractiveTransition new];
            self.interaction.completionCurve = UIViewAnimationCurveEaseOut;
            [controller dismissViewControllerAnimated:YES completion:nil];
            break;
        case UIGestureRecognizerStateChanged:
            [self.interaction updateInteractiveTransition:fraction];
            break;
        case UIGestureRecognizerStateEnded:
            if (fraction > 0.30 || ([pan velocityInView:controller.view].y > 900 && fraction > 0.03))
                [self.interaction finishInteractiveTransition];
            else
                [self.interaction cancelInteractiveTransition];
            break;
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed:
            [self.interaction cancelInteractiveTransition];
            break;
        default:
            break;
    }
}
@end

@implementation SCPlayerTransitionAnimator
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context {
    return [SCAnimation reduceMotionEnabled] ? 0.18 : 0.42;
}

- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    [[self interruptibleAnimatorForTransition:context] startAnimation];
}

- (id<UIViewImplicitlyAnimating>)interruptibleAnimatorForTransition:(id<UIViewControllerContextTransitioning>)context {
    if (self.animator)
        return self.animator;
    UIView *container = context.containerView;
    UIViewController *from = [context viewControllerForKey:UITransitionContextFromViewControllerKey];
    UIViewController *to = [context viewControllerForKey:UITransitionContextToViewControllerKey];
    UIView *fromView = [context viewForKey:UITransitionContextFromViewKey] ?: from.view;
    UIView *toView = [context viewForKey:UITransitionContextToViewKey] ?: to.view;
    // UIKit 转场容器与临时快照几何；不修改真实业务视图的 Masonry 约束。
    if (self.presenting) {
        toView.frame = [context finalFrameForViewController:to];
        [container addSubview:toView];
    } else if (!toView.superview) {
        // custom presentation 保留 presenting view；不能把它从根容器搬入临时容器。
        toView.frame = [context finalFrameForViewController:to];
        [container insertSubview:toView belowSubview:fromView];
    }
    [toView layoutIfNeeded];
    SCPlayerView *page = (SCPlayerView *)(self.presenting ? to.view : from.view);
    UIView *cover = page.transitionArtworkView;
    UIView *miniCover = self.owner.sourceView;
    UIView *snapshot = nil;
    BOOL shared = ![SCAnimation reduceMotionEnabled] && miniCover.window && cover.window;
    CGRect small = [miniCover convertRect:miniCover.bounds toView:container];
    CGRect large = [cover convertRect:cover.bounds toView:container];
    if (shared && !CGRectIsEmpty(small) && !CGRectIsEmpty(large)) {
        snapshot = [cover snapshotViewAfterScreenUpdates:YES];
        snapshot.frame = self.presenting ? small : large;
        snapshot.layer.cornerRadius = self.presenting ? 8 : 16;
        snapshot.clipsToBounds = YES;
        [container addSubview:snapshot];
        miniCover.hidden = snapshot != nil;
        cover.hidden = snapshot != nil;
    }
    UIView *moving = self.presenting ? toView : fromView;
    moving.alpha = self.presenting ? 0 : 1;
    CGAffineTransform offset =
        [SCAnimation reduceMotionEnabled] ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0, 50);
    moving.transform = self.presenting ? offset : CGAffineTransformIdentity;
    NSUInteger session = SCPlaybackManager.sharedManager.snapshot.sessionID;
    __weak UIView *weakSnapshot = snapshot;
    id token = [NSNotificationCenter.defaultCenter
        addObserverForName:SCPlaybackDidChangeNotification
                    object:SCPlaybackManager.sharedManager
                     queue:nil
                usingBlock:^(NSNotification *note) {
                    if (SCPlaybackManager.sharedManager.snapshot.sessionID != session) {
                        weakSnapshot.hidden = YES;
                        cover.hidden = NO;
                        miniCover.hidden = NO;
                    }
                }];
    UIViewPropertyAnimator *animator = [[UIViewPropertyAnimator alloc]
        initWithDuration:[self transitionDuration:context]
                   curve:UIViewAnimationCurveEaseInOut
              animations:^{
                  moving.alpha = self.presenting ? 1 : 0;
                  moving.transform = self.presenting ? CGAffineTransformIdentity : offset;
                  snapshot.frame = self.presenting ? large : small;
                  snapshot.layer.cornerRadius = self.presenting ? 16 : 8;
              }];
    __weak typeof(self) weakSelf = self;
    [animator addCompletion:^(UIViewAnimatingPosition position) {
        BOOL cancelled = context.transitionWasCancelled;
        [NSNotificationCenter.defaultCenter removeObserver:token];
        [snapshot removeFromSuperview];
        cover.hidden = NO;
        miniCover.hidden = NO;
        moving.alpha = 1;
        moving.transform = CGAffineTransformIdentity;
        weakSelf.owner.interaction = nil;
        if (!weakSelf.presenting && !cancelled)
            weakSelf.owner.player = nil;
        [context completeTransition:!cancelled];
        weakSelf.animator = nil;
    }];
    self.animator = animator;
    return animator;
}
@end
