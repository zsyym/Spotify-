#import "SCTheme.h"

@implementation SCTheme

#pragma mark - Public Methods

+ (void)applyToTabBar:(UITabBar *)tabBar {
    UITabBarAppearance *appearance = [UITabBarAppearance new];
    if (@available(iOS 26.0, *)) {
        [appearance configureWithDefaultBackground];
    } else {
        [appearance configureWithDefaultBackground];
        appearance.backgroundEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
        appearance.backgroundColor = [SCColor.background colorWithAlphaComponent:0.78];
        appearance.shadowColor = SCColor.hairline;
    }
    for (UITabBarItemAppearance *item in @[
             appearance.stackedLayoutAppearance,
             appearance.inlineLayoutAppearance,
             appearance.compactInlineLayoutAppearance
         ]) {
        item.normal.iconColor = SCColor.textSecondary;
        item.normal.titleTextAttributes = @{
            NSForegroundColorAttributeName : SCColor.textSecondary,
            NSFontAttributeName : [UIFont systemFontOfSize:10 weight:UIFontWeightMedium]
        };
        item.selected.iconColor = SCColor.textPrimary;
        item.selected.titleTextAttributes = @{
            NSForegroundColorAttributeName : SCColor.textPrimary,
            NSFontAttributeName : [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold]
        };
    }
    tabBar.standardAppearance = appearance;
    tabBar.scrollEdgeAppearance = appearance;
    tabBar.tintColor = SCColor.textPrimary;
    tabBar.unselectedItemTintColor = SCColor.textSecondary;
}

+ (void)applyToNavigationBar:(UINavigationBar *)navigationBar {
    UINavigationBarAppearance *appearance = [UINavigationBarAppearance new];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = SCColor.background;
    appearance.shadowColor = UIColor.clearColor;
    appearance.titleTextAttributes = @{
        NSForegroundColorAttributeName : SCColor.textPrimary,
        NSFontAttributeName : [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]
    };
    navigationBar.standardAppearance = appearance;
    navigationBar.scrollEdgeAppearance = appearance;
    navigationBar.tintColor = SCColor.textPrimary;
}

@end
