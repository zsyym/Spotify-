#import "SCIcon.h"
#import "SCColor.h"

@implementation SCIcon

#pragma mark - Public Methods

+ (nullable UIImage *)symbolNamed:(NSString *)name pointSize:(CGFloat)pointSize weight:(UIImageSymbolWeight)weight {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:pointSize
                                                                                         weight:weight];
    return [UIImage systemImageNamed:name withConfiguration:config];
}

+ (UIButton *)iconButtonWithSymbol:(NSString *)symbol
                         pointSize:(CGFloat)pointSize
                            weight:(UIImageSymbolWeight)weight
                         tintColor:(UIColor *)tintColor
                accessibilityLabel:(NSString *)label {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tintColor = tintColor;
    [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:pointSize
                                                                                            weight:weight]
                            forImageInState:UIControlStateNormal];
    [self setSymbol:symbol onButton:button accessibilityLabel:label animated:NO];
    return button;
}

+ (UIButton *)glassCircleButtonWithSymbol:(NSString *)symbol
                                pointSize:(CGFloat)pointSize
                       accessibilityLabel:(NSString *)label {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
    config.image = [self symbolNamed:symbol pointSize:pointSize weight:UIImageSymbolWeightSemibold];
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.baseForegroundColor = SCColor.textPrimary;
    config.background.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    config.background.strokeColor = SCColor.hairline;
    config.background.strokeWidth = 0.5;
    config.contentInsets = NSDirectionalEdgeInsetsZero;
    button.configuration = config;
    button.accessibilityLabel = label;
    return button;
}

+ (void)setSymbol:(NSString *)symbol
              onButton:(UIButton *)button
    accessibilityLabel:(NSString *)label
              animated:(BOOL)animated {
    UIImage *image = [UIImage systemImageNamed:symbol];
    if (![[button imageForState:UIControlStateNormal] isEqual:image]) {
        if (animated && button.window && !UIAccessibilityIsReduceMotionEnabled()) {
            [UIView transitionWithView:button
                              duration:0.16
                               options:UIViewAnimationOptionTransitionCrossDissolve |
                                       UIViewAnimationOptionAllowUserInteraction |
                                       UIViewAnimationOptionBeginFromCurrentState
                            animations:^{
                                [button setImage:image forState:UIControlStateNormal];
                            }
                            completion:nil];
        } else {
            [button setImage:image forState:UIControlStateNormal];
        }
    }
    button.accessibilityLabel = label;
}

@end
