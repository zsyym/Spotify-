#import "SCMainTabBarController.h"
#import "SCHomeViewController.h"
#import "SCLibraryViewController.h"
#import "SCMiniPlayerView.h"
#import "SCMusicStyle.h"
#import "SCPlaybackManager.h"
#import "SCPlayerViewController.h"
#import "SCRemoteHomeProvider.h"
#import "SCSearchDataProvider.h"
#import "SCSearchViewController.h"

@interface SCMainTabBarController ()

@property (nonatomic, strong) SCMiniPlayerView *miniPlayer;
@property (nonatomic, strong) SCPlayerViewController *playerController;

@end

@implementation SCMainTabBarController

#pragma mark - Lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    NSArray<UIViewController *> *roots = @[
        [[SCHomeViewController alloc] initWithDataProvider:[SCRemoteHomeProvider new]],
        [[SCSearchViewController alloc] initWithDataProvider:[SCRemoteSearchProvider new]],
        [SCLibraryViewController new]
    ];
    NSArray<NSString *> *titles = @[ @"Home", @"Search", @"Your Library" ];
    NSArray<NSString *> *symbols = @[ @"house", @"magnifyingglass", @"square.stack" ];
    NSArray<NSString *> *selectedSymbols = @[ @"house.fill", @"magnifyingglass", @"square.stack.fill" ];
    NSMutableArray *controllers = [NSMutableArray new];
    for (NSUInteger index = 0; index < roots.count; index++) {
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:roots[index]];
        navigation.navigationBarHidden = YES;
        navigation.tabBarItem = [[UITabBarItem alloc] initWithTitle:titles[index]
                                                              image:[UIImage systemImageNamed:symbols[index]]
                                                      selectedImage:[UIImage systemImageNamed:selectedSymbols[index]]];
        [controllers addObject:navigation];
    }
    self.viewControllers = controllers;
    [SCTheme applyToTabBar:self.tabBar];
    [self setupMiniPlayer];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - UI Setup

- (void)setupMiniPlayer {
    self.miniPlayer = [SCMiniPlayerView new];
    SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
    [self.miniPlayer.openButton addTarget:self
                                   action:@selector(openPlayer)
                         forControlEvents:UIControlEventTouchUpInside];
    [self.miniPlayer.playButton addTarget:self
                                   action:@selector(togglePlayback)
                         forControlEvents:UIControlEventTouchUpInside];
    [self.miniPlayer.nextButton addTarget:self
                                   action:@selector(nextTrack)
                         forControlEvents:UIControlEventTouchUpInside];

    if (@available(iOS 26.0, *)) {
        self.tabBarMinimizeBehavior = UITabBarMinimizeBehaviorNever;
    } else {
        [self.view addSubview:self.miniPlayer];
        [self.miniPlayer mas_makeConstraints:^(MASConstraintMaker *make) {
            make.bottom.equalTo(self.tabBar.mas_top).offset(-6);
            make.left.equalTo(self.view.mas_safeAreaLayoutGuideLeft).offset(SCSpacingXS);
            make.right.equalTo(self.view.mas_safeAreaLayoutGuideRight).offset(-SCSpacingXS);
            make.height.mas_equalTo(58);
        }];
    }
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(playbackChanged:) name:SCPlaybackDidChangeNotification object:manager];
    [center addObserver:self selector:@selector(progressChanged:) name:SCPlaybackProgressDidChange object:manager];
    [self updateMiniPlayer];
}

#pragma mark - Actions

- (void)openPlayer {
    if (self.presentedViewController || !SCPlaybackManager.sharedManager.snapshot.track) {
        return;
    }
    [SCAnimation impactLight];
    if (!self.playerController) {
        self.playerController = [SCPlayerViewController new];
        self.playerController.modalPresentationStyle = UIModalPresentationFullScreen;
        self.playerController.modalTransitionStyle = UIModalTransitionStyleCoverVertical;
    }
    [self presentViewController:self.playerController animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

- (void)togglePlayback {
    [SCAnimation impactLight];
    [SCPlaybackManager.sharedManager togglePlayback];
}

- (void)nextTrack {
    [SCAnimation impactLight];
    [SCPlaybackManager.sharedManager skipBy:1];
}

- (void)playbackChanged:(NSNotification *)notification {
    [self updateMiniPlayer];
}

- (void)progressChanged:(NSNotification *)notification {
    [self.miniPlayer updateProgress:SCPlaybackManager.sharedManager.snapshot];
}

#pragma mark - Private Methods

- (void)updateMiniPlayer {
    SCPlaybackSnapshot *state = SCPlaybackManager.sharedManager.snapshot;
    BOOL visible = state.track != nil;
    if (visible) {
        [self.miniPlayer render:state];
    }
    if (@available(iOS 26.0, *)) {
        if (visible != (self.bottomAccessory != nil)) {
            self.bottomAccessory = visible ? [[UITabAccessory alloc] initWithContentView:self.miniPlayer] : nil;
        }
    } else {
        self.miniPlayer.hidden = !visible;
        for (UIViewController *child in self.viewControllers) {
            UIEdgeInsets insets = child.additionalSafeAreaInsets;
            insets.bottom = visible ? 68 : 0;
            if (!UIEdgeInsetsEqualToEdgeInsets(child.additionalSafeAreaInsets, insets)) {
                child.additionalSafeAreaInsets = insets;
            }
        }
    }
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

@end
