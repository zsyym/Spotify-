#import "SCMusicStyle.h"

NS_INLINE void SCSetPlayerSymbol(UIButton *button, NSString *symbol, NSString *label) {
    [SCIcon setSymbol:symbol onButton:button accessibilityLabel:label animated:YES];
}

NS_INLINE UIButton *SCPlayerButton(NSString *symbol, NSString *label, CGFloat size) {
    return [SCIcon iconButtonWithSymbol:symbol
                              pointSize:size
                                 weight:UIImageSymbolWeightMedium
                              tintColor:SCColor.textPrimary
                     accessibilityLabel:label];
}
