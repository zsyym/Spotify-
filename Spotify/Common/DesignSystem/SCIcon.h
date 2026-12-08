#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCIcon : NSObject

+ (nullable UIImage *)symbolNamed:(NSString *)name pointSize:(CGFloat)pointSize weight:(UIImageSymbolWeight)weight;

+ (UIButton *)iconButtonWithSymbol:(NSString *)symbol
                         pointSize:(CGFloat)pointSize
                            weight:(UIImageSymbolWeight)weight
                         tintColor:(UIColor *)tintColor
                accessibilityLabel:(NSString *)label;

+ (UIButton *)glassCircleButtonWithSymbol:(NSString *)symbol
                                pointSize:(CGFloat)pointSize
                       accessibilityLabel:(NSString *)label;

+ (void)setSymbol:(NSString *)symbol
              onButton:(UIButton *)button
    accessibilityLabel:(NSString *)label
              animated:(BOOL)animated;

@end

NS_ASSUME_NONNULL_END
