#import "SCColor.h"

@implementation SCColor

#pragma mark - Public Methods

+ (UIColor *)colorWithHex:(uint32_t)hex {
    return [self colorWithHex:hex alpha:1.0];
}

+ (UIColor *)colorWithHex:(uint32_t)hex alpha:(CGFloat)alpha {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0
                           alpha:alpha];
}

#pragma mark - Getters

+ (UIColor *)primaryGreen {
    return [self colorWithHex:0x1DB954];
}

+ (UIColor *)primaryGreenHighlight {
    return [self colorWithHex:0x1ED760];
}

+ (UIColor *)deepBackground {
    return [self colorWithHex:0x080808];
}

+ (UIColor *)background {
    return [self colorWithHex:0x121212];
}

+ (UIColor *)surface {
    return [self colorWithHex:0x1C1C1E];
}

+ (UIColor *)surfaceElevated {
    return [self colorWithHex:0x262629];
}

+ (UIColor *)surfaceHighlight {
    return [self colorWithHex:0x2E2E32];
}

+ (UIColor *)hairline {
    return [UIColor colorWithWhite:1.0 alpha:0.08];
}

+ (UIColor *)glassBorder {
    return [UIColor colorWithWhite:1.0 alpha:0.12];
}

+ (UIColor *)textPrimary {
    return UIColor.whiteColor;
}

+ (UIColor *)textSecondary {
    return [self colorWithHex:0xB3B3B3];
}

+ (UIColor *)textTertiary {
    return [UIColor colorWithWhite:1.0 alpha:0.48];
}

+ (UIColor *)textMuted {
    return [UIColor colorWithWhite:1.0 alpha:0.30];
}

+ (UIColor *)destructive {
    return [self colorWithHex:0xF15E6C];
}

+ (UIColor *)warmAccent {
    return [self colorWithHex:0xE5A87E];
}

@end
