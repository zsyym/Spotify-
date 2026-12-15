//
//  AppDelegate.m
//  Spotify
//
//  Created by MacBook Air on 2026/11/16.
//

#import "AppDelegate.h"
#import "SCSystemPlaybackCoordinator.h"

@interface AppDelegate ()
@property (nonatomic, strong) SCSystemPlaybackCoordinator *systemPlayback;

@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.systemPlayback = [[SCSystemPlaybackCoordinator alloc] initWithManager:SCPlaybackManager.sharedManager];
    [self.systemPlayback start];
    return YES;
}

#pragma mark - UISceneSession lifecycle

- (UISceneConfiguration *)application:(UIApplication *)application
    configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession
                                   options:(UISceneConnectionOptions *)options {
    // 窗口配置不负责音频生命周期。
    return [[UISceneConfiguration alloc] initWithName:@"Default Configuration" sessionRole:connectingSceneSession.role];
}

- (void)application:(UIApplication *)application didDiscardSceneSessions:(NSSet<UISceneSession *> *)sceneSessions {
    // 丢弃窗口不停止全局音频播放。
}

@end
