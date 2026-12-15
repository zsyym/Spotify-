//
//  SceneDelegate.m
//  Spotify
//
//  Created by MacBook Air on 2026/11/16.
//

#import "SceneDelegate.h"
#import "SCMusicStyle.h"
#import "SCWelcomeViewController.h"
#import "SCAccountClient.h"
#import "SCRootContainerViewController.h"
#import "SCUser.h"
#import "SCPlaybackManager.h"
#import "SCLibrarySync.h"
#import "SCLibraryStore.h"
#import "SCRealtimeClient.h"
#import "SCListeningSession.h"
#import <CommonCrypto/CommonDigest.h>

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
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(sessionStarted:)
                                               name:SCSessionStarted
                                             object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(sessionEnded:)
                                               name:SCSessionEnded
                                             object:nil];
    [self showWelcome];
    [self.window makeKeyAndVisible];
}

- (void)sceneDidDisconnect:(UIScene *)scene {
}

- (void)sceneDidBecomeActive:(UIScene *)scene {
    [SCRealtimeClient.shared start];
    [SCLibrarySync.shared refresh];
}

- (void)sceneWillResignActive:(UIScene *)scene {
}

- (void)sceneWillEnterForeground:(UIScene *)scene {
}

- (void)sceneDidEnterBackground:(UIScene *)scene {
    [SCLibraryStore.sharedStore checkpointListening];
    [SCRealtimeClient.shared stop];
}

#pragma mark - Private Methods

- (void)sessionStarted:(NSNotification *)notification {
    [SCUser.current applyAccount:SCAccountClient.shared.user];
    [SCAccountClient.shared loadAvatar:^(NSData *data) {
        UIImage *image = [UIImage imageWithData:data];
        if (image)
            [SCUser.current saveName:SCUser.current.nickname photo:image];
    }];
    NSString *scope = [NSString stringWithFormat:@"%@/%@",
                                                 [NSBundle.mainBundle objectForInfoDictionaryKey:@"SCServerBaseURL"],
                                                 SCAccountClient.shared.user[@"id"]];
    NSData *bytes = [scope dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes, (CC_LONG)bytes.length, digest);
    NSMutableString *key = [NSMutableString new];
    for (NSUInteger i = 0; i < sizeof(digest); i++)
        [key appendFormat:@"%02x", digest[i]];
    [SCPlaybackManager.sharedManager switchQueueToAccount:key];
    [SCLibrarySync.shared start];
    [SCListeningSession.shared startWithPlayer:SCPlaybackManager.sharedManager];
    [SCRealtimeClient.shared start];
    self.window.rootViewController = [SCRootContainerViewController new];
}

- (void)sessionEnded:(NSNotification *)notification {
    [SCRealtimeClient.shared stop];
    [SCListeningSession.shared stop];
    [SCPlaybackManager.sharedManager switchQueueToAccount:nil];
    [SCLibrarySync.shared stop];
    [SCUser.current applyAccount:nil];
    [self showWelcome];
}

- (void)showWelcome {
    UINavigationController *navigation =
        [[UINavigationController alloc] initWithRootViewController:[SCWelcomeViewController new]];
    [SCTheme applyToNavigationBar:navigation.navigationBar];
    self.window.rootViewController = navigation;
}

@end
