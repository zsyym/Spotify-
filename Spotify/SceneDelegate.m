//
//  SceneDelegate.m
//  Spotify
//
//  Created by MacBook Air on 2026/11/16.
//

#import "SceneDelegate.h"
#import "SCMusicStyle.h"
#import "SCWelcomeViewController.h"

@interface SceneDelegate ()

@end

@implementation SceneDelegate

#pragma mark - Lifecycle

- (void)scene:(UIScene *)scene
    willConnectToSession:(UISceneSession *)session
                 options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:UIWindowScene.class]) {
        return;
    }
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UINavigationController *navigation =
        [[UINavigationController alloc] initWithRootViewController:[SCWelcomeViewController new]];
    [SCTheme applyToNavigationBar:navigation.navigationBar];
    self.window.rootViewController = navigation;
    [self.window makeKeyAndVisible];
}

- (void)sceneDidDisconnect:(UIScene *)scene {
}

- (void)sceneDidBecomeActive:(UIScene *)scene {
}

- (void)sceneWillResignActive:(UIScene *)scene {
}

- (void)sceneWillEnterForeground:(UIScene *)scene {
}

- (void)sceneDidEnterBackground:(UIScene *)scene {
}

@end
