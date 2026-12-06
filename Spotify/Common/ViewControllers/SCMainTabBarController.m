#import "SCMainTabBarController.h"
#import "SCHomeViewController.h"
#import "SCLibraryViewController.h"
#import "SCMiniPlayerView.h"
#import "SCMusicStyle.h"
#import "SCPlaybackManager.h"
#import "SCPlayerViewController.h"
#import "SCPlayerPresentationCoordinator.h"
#import "SCRemoteHomeProvider.h"
#import "SCSearchDataProvider.h"
#import "SCSearchViewController.h"

@interface SCMainTabBarController ()

@property (nonatomic, strong) SCMiniPlayerView *miniPlayer;
@property (nonatomic, strong) SCPlayerPresentationCoordinator *playerPresentation;
@property (nonatomic, strong) SCPlaybackObservation *playbackObservation;
@property (nonatomic) CGFloat reservedBottom;
@property (nonatomic) BOOL lastTabBarHidden;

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

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (@available(iOS 26.0, *))
        return;
    if (self.lastTabBarHidden != self.tabBar.hidden) {
        self.lastTabBarHidden = self.tabBar.hidden;
        [self.miniPlayer mas_remakeConstraints:^(MASConstraintMaker *make) {
            make.bottom.equalTo(self.tabBar.hidden ? self.view.mas_safeAreaLayoutGuideBottom : self.tabBar.mas_top)
                .offset(-6);
            make.left.equalTo(self.view.mas_safeAreaLayoutGuideLeft).offset(SCSpacingXS);
            make.right.equalTo(self.view.mas_safeAreaLayoutGuideRight).offset(-SCSpacingXS);
            make.height.mas_equalTo(58);
        }];
    }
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
    self.playerPresentation = [SCPlayerPresentationCoordinator new];
    __weak typeof(self) weakSelf = self;
    self.playbackObservation =
        [[SCPlaybackObservation alloc] initWithManager:manager
                                               handler:^(SCPlaybackSnapshot *state, SCPlaybackChanges changes) {
                                                   if (changes & ~(SCPlaybackChangeProgress | SCPlaybackChangeBuffer))
                                                       [weakSelf updateMiniPlayer];
                                                   else if (weakSelf.view.window)
                                                       [weakSelf.miniPlayer updateProgress:state];
                                               }];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(keyboardChanged:)
                                               name:UIKeyboardWillChangeFrameNotification
                                             object:nil];
}

#pragma mark - Actions

- (void)openPlayer {
    if (self.presentedViewController || !SCPlaybackManager.sharedManager.snapshot.track) {
        return;
    }
    [SCAnimation impactLight];
    [self.playerPresentation presentFrom:self sourceView:self.miniPlayer.transitionArtworkView];
}

- (void)keyboardChanged:(NSNotification *)notification {
    CGRect screenFrame = [notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect frame = [self.view convertRect:screenFrame fromView:nil];
    BOOL covers = CGRectGetMinY(frame) < CGRectGetMaxY(self.view.bounds) - self.view.safeAreaInsets.bottom &&
                  frame.size.height > 0;
    self.miniPlayer.alpha = covers ? 0 : 1;
    self.miniPlayer.userInteractionEnabled = !covers;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self updateMiniPlayer];
}

- (void)togglePlayback {
    [SCAnimation impactLight];
    [SCPlaybackManager.sharedManager togglePlayback];
}

- (void)nextTrack {
    [SCAnimation impactLight];
    [SCPlaybackManager.sharedManager skipBy:1];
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
        CGFloat reserve = visible ? 58 + 12 : 0;
        for (UIViewController *child in self.viewControllers) {
            UIEdgeInsets insets = child.additionalSafeAreaInsets;
            insets.bottom += reserve - self.reservedBottom;
            if (!UIEdgeInsetsEqualToEdgeInsets(child.additionalSafeAreaInsets, insets)) {
                child.additionalSafeAreaInsets = insets;
            }
        }
        self.reservedBottom = reserve;
    }
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

@end
