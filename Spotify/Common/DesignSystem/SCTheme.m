#import "SCTheme.h"

@implementation SCTheme

#pragma mark - Public Methods

+ (void)applyToTabBar:(UITabBar *)tabBar {
    UITabBarAppearance *appearance = [UITabBarAppearance new];
    [appearance configureWithTransparentBackground];
    appearance.backgroundEffect = nil;
    appearance.backgroundColor = UIColor.clearColor;
    appearance.shadowColor = UIColor.clearColor;
    appearance.shadowImage = [UIImage new];
    UIColor *normalColor = [SCColor.textPrimary colorWithAlphaComponent:0.65];
    for (UITabBarItemAppearance *item in @[
             appearance.stackedLayoutAppearance,
             appearance.inlineLayoutAppearance,
             appearance.compactInlineLayoutAppearance
         ]) {
        item.normal.iconColor = normalColor;
        item.normal.titleTextAttributes = @{
            NSForegroundColorAttributeName : normalColor,
            NSFontAttributeName : [UIFont systemFontOfSize:10 weight:UIFontWeightMedium]
        };
        item.selected.iconColor = SCColor.textPrimary;
        item.selected.titleTextAttributes = @{
            NSForegroundColorAttributeName : SCColor.textPrimary,
            NSFontAttributeName : [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold]
        };
    }
    tabBar.translucent = YES;
    tabBar.backgroundColor = UIColor.clearColor;
    tabBar.barTintColor = UIColor.clearColor;
    tabBar.backgroundImage = [UIImage new];
    tabBar.shadowImage = [UIImage new];
    tabBar.standardAppearance = appearance;
    tabBar.scrollEdgeAppearance = appearance;
    tabBar.tintColor = SCColor.textPrimary;
    tabBar.unselectedItemTintColor = normalColor;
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
