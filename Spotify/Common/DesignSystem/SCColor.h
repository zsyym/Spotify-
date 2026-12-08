#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCColor : NSObject

+ (UIColor *)colorWithHex:(uint32_t)hex;
+ (UIColor *)colorWithHex:(uint32_t)hex alpha:(CGFloat)alpha;

@property (class, nonatomic, readonly) UIColor *primaryGreen;
@property (class, nonatomic, readonly) UIColor *primaryGreenHighlight;
@property (class, nonatomic, readonly) UIColor *deepBackground;
@property (class, nonatomic, readonly) UIColor *background;
@property (class, nonatomic, readonly) UIColor *surface;
@property (class, nonatomic, readonly) UIColor *surfaceElevated;
@property (class, nonatomic, readonly) UIColor *surfaceHighlight;
@property (class, nonatomic, readonly) UIColor *hairline;
@property (class, nonatomic, readonly) UIColor *glassBorder;
@property (class, nonatomic, readonly) UIColor *textPrimary;
@property (class, nonatomic, readonly) UIColor *textSecondary;
@property (class, nonatomic, readonly) UIColor *textTertiary;
@property (class, nonatomic, readonly) UIColor *textMuted;
@property (class, nonatomic, readonly) UIColor *destructive;
@property (class, nonatomic, readonly) UIColor *warmAccent;

@end

NS_ASSUME_NONNULL_END
