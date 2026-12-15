#import "SCTypography.h"

@implementation SCTypography

#pragma mark - Public Methods

+ (UIFont *)scaledFontOfSize:(CGFloat)size weight:(UIFontWeight)weight textStyle:(UIFontTextStyle)textStyle {
    UIFont *base = [UIFont systemFontOfSize:size weight:weight];
    return [[UIFontMetrics metricsForTextStyle:textStyle] scaledFontForFont:base];
}

+ (UIFont *)scaledFontOfSize:(CGFloat)size weight:(UIFontWeight)weight {
    return [self scaledFontOfSize:size weight:weight textStyle:UIFontTextStyleBody];
}

+ (UILabel *)labelWithFont:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *label = [UILabel new];
    label.font = font;
    label.textColor = color;
    label.numberOfLines = lines;
    label.adjustsFontForContentSizeCategory = YES;
    return label;
}

#pragma mark - Getters

+ (UIFont *)displayTitle {
    return [self scaledFontOfSize:34 weight:UIFontWeightHeavy textStyle:UIFontTextStyleLargeTitle];
}

+ (UIFont *)pageTitle {
    return [self scaledFontOfSize:28 weight:UIFontWeightBold textStyle:UIFontTextStyleTitle1];
}

+ (UIFont *)detailTitle {
    return [self scaledFontOfSize:26 weight:UIFontWeightBold textStyle:UIFontTextStyleTitle1];
}

+ (UIFont *)sectionTitle {
    return [self scaledFontOfSize:20 weight:UIFontWeightBold textStyle:UIFontTextStyleTitle2];
}

+ (UIFont *)cardTitle {
    return [self scaledFontOfSize:14 weight:UIFontWeightSemibold textStyle:UIFontTextStyleSubheadline];
}

+ (UIFont *)rowTitle {
    return [self scaledFontOfSize:15 weight:UIFontWeightMedium textStyle:UIFontTextStyleBody];
}

+ (UIFont *)body {
    return [self scaledFontOfSize:14 weight:UIFontWeightRegular textStyle:UIFontTextStyleBody];
}

+ (UIFont *)caption {
    return [self scaledFontOfSize:13 weight:UIFontWeightRegular textStyle:UIFontTextStyleFootnote];
}

+ (UIFont *)micro {
    return [self scaledFontOfSize:11 weight:UIFontWeightSemibold textStyle:UIFontTextStyleCaption2];
}

+ (UIFont *)tabularTime {
    UIFont *base = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption1] scaledFontForFont:base];
}

+ (UIFont *)lyricActive {
    return [self scaledFontOfSize:28 weight:UIFontWeightBold textStyle:UIFontTextStyleTitle1];
}

+ (UIFont *)lyricInactive {
    return [self scaledFontOfSize:24 weight:UIFontWeightSemibold textStyle:UIFontTextStyleTitle2];
}

@end
