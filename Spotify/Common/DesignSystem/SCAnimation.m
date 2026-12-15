#import "SCAnimation.h"

@implementation SCAnimation

#pragma mark - Public Methods

+ (BOOL)reduceMotionEnabled {
    return UIAccessibilityIsReduceMotionEnabled();
}

+ (void)animatePressOnView:(UIView *)view pressed:(BOOL)pressed {
    if ([self reduceMotionEnabled]) {
        view.alpha = pressed ? 0.72 : 1.0;
        return;
    }
    CGAffineTransform target = pressed ? CGAffineTransformMakeScale(0.97, 0.97) : CGAffineTransformIdentity;
    [UIView animateWithDuration:SCAnimationDurationFast
                          delay:0
         usingSpringWithDamping:0.85
          initialSpringVelocity:0.4
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
                         view.transform = target;
                         view.alpha = pressed ? 0.86 : 1.0;
                     }
                     completion:nil];
}

+ (void)animatePopOnView:(UIView *)view {
    if ([self reduceMotionEnabled]) {
        return;
    }
    view.transform = CGAffineTransformMakeScale(0.84, 0.84);
    [UIView animateWithDuration:0.34
                          delay:0
         usingSpringWithDamping:0.55
          initialSpringVelocity:0.8
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
                         view.transform = CGAffineTransformIdentity;
                     }
                     completion:nil];
}

+ (void)crossDissolveView:(UIView *)view duration:(NSTimeInterval)duration updates:(dispatch_block_t)updates {
    if (!updates) {
        return;
    }
    if (!view.window || [self reduceMotionEnabled]) {
        updates();
        return;
    }
    [UIView transitionWithView:view
                      duration:duration
                       options:UIViewAnimationOptionTransitionCrossDissolve |
                               UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                    animations:updates
                    completion:nil];
}

+ (void)impactLight {
    UIImpactFeedbackGenerator *generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [generator impactOccurred];
}

+ (void)impactMedium {
    UIImpactFeedbackGenerator *generator =
        [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [generator impactOccurred];
}

+ (void)selectionChanged {
    UISelectionFeedbackGenerator *generator = [UISelectionFeedbackGenerator new];
    [generator selectionChanged];
}

@end
