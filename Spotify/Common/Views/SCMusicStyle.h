#import <UIKit/UIKit.h>
#import <Masonry/Masonry.h>
#import "SCTheme.h"

typedef NS_ENUM(unsigned int, SCPaletteColor) {
    SCColorBackground = 0x121212,
    SCColorSurface = 0x1C1C1E,
    SCColorCard = 0x262629,
    SCColorText = 0xFFFFFF,
    SCColorSecondaryText = 0xB3B3B3,
    SCColorBrand = 0x1DB954
};
static const CGFloat SCMusicArtworkRadius = SCCornerRadiusSM;
static const CGFloat SCMusicCardRadius = SCCornerRadiusLG;

NS_INLINE UIColor *SCMusicColor(unsigned int hex) {
    return [SCColor colorWithHex:hex];
}
NS_INLINE UIFont *SCMusicFont(CGFloat size, UIFontWeight weight) {
    return [SCTypography scaledFontOfSize:size weight:weight];
}
NS_INLINE UILabel *SCMusicLabel(CGFloat size, UIFontWeight weight) {
    return [SCTypography labelWithFont:SCMusicFont(size, weight) color:SCColor.textPrimary lines:2];
}
