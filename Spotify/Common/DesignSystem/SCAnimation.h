#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

static const NSTimeInterval SCAnimationDurationFast = 0.16;
static const NSTimeInterval SCAnimationDurationStandard = 0.28;
static const NSTimeInterval SCAnimationDurationSmooth = 0.42;

@interface SCAnimation : NSObject

+ (BOOL)reduceMotionEnabled;
+ (void)animatePressOnView:(UIView *)view pressed:(BOOL)pressed;
+ (void)animatePopOnView:(UIView *)view;
+ (void)crossDissolveView:(UIView *)view duration:(NSTimeInterval)duration updates:(dispatch_block_t)updates;
+ (void)impactLight;
+ (void)impactMedium;
+ (void)selectionChanged;

@end

NS_ASSUME_NONNULL_END
