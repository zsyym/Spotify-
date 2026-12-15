#import <UIKit/UIKit.h>
#import <Masonry/Masonry.h>
#import "SCAnimation.h"
#import "SCColor.h"
#import "SCCornerRadius.h"
#import "SCGradient.h"
#import "SCIcon.h"
#import "SCImagePlaceholder.h"
#import "SCSpacing.h"
#import "SCStateView.h"
#import "SCTypography.h"

NS_ASSUME_NONNULL_BEGIN

NS_INLINE MASViewAttribute *SCGuideAttribute(UILayoutGuide *guide, NSLayoutAttribute attribute) {
    return [[MASViewAttribute alloc] initWithView:guide.owningView item:guide layoutAttribute:attribute];
}

@interface SCTheme : NSObject

+ (void)applyToTabBar:(UITabBar *)tabBar;
+ (void)applyToNavigationBar:(UINavigationBar *)navigationBar;

@end

NS_ASSUME_NONNULL_END
