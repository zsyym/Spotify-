#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SCTypography : NSObject

+ (UIFont *)scaledFontOfSize:(CGFloat)size weight:(UIFontWeight)weight textStyle:(UIFontTextStyle)textStyle;
+ (UIFont *)scaledFontOfSize:(CGFloat)size weight:(UIFontWeight)weight;

@property (class, nonatomic, readonly) UIFont *displayTitle;
@property (class, nonatomic, readonly) UIFont *pageTitle;
@property (class, nonatomic, readonly) UIFont *detailTitle;
@property (class, nonatomic, readonly) UIFont *sectionTitle;
@property (class, nonatomic, readonly) UIFont *cardTitle;
@property (class, nonatomic, readonly) UIFont *rowTitle;
@property (class, nonatomic, readonly) UIFont *body;
@property (class, nonatomic, readonly) UIFont *caption;
@property (class, nonatomic, readonly) UIFont *micro;
@property (class, nonatomic, readonly) UIFont *tabularTime;
@property (class, nonatomic, readonly) UIFont *lyricActive;
@property (class, nonatomic, readonly) UIFont *lyricInactive;

+ (UILabel *)labelWithFont:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines;

@end

NS_ASSUME_NONNULL_END
