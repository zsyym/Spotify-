#import "SCLyricsViewController.h"
#import "SCLyricsCoordinator.h"
#import "SCLyricsView.h"
#import "SCMusicStyle.h"

@interface SCLyricsViewController ()
@property (nonatomic, strong) SCLyricsView *page;
@property (nonatomic, strong) SCLyricsCoordinator *coordinator;
@property (nonatomic, strong) SCLyricsModel *displayedDocument;
@property (nonatomic, copy) NSString *trackID;
@property (nonatomic, assign) BOOL wasLoading;
@end
@implementation SCLyricsViewController

#pragma mark - Lifecycle

- (void)loadView {
    self.page = [SCLyricsView new];
    self.view = self.page;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.coordinator = [[SCLyricsCoordinator alloc] initWithManager:SCPlaybackManager.sharedManager
                                                           provider:SCLyricsProvider.sharedProvider];
    [self.page.play addTarget:self action:@selector(togglePlayback) forControlEvents:UIControlEventTouchUpInside];
    [self.page.back addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.page.share addTarget:self action:@selector(share) forControlEvents:UIControlEventTouchUpInside];
    __weak typeof(self) weakSelf = self;
    self.page.seekLine = ^BOOL(NSTimeInterval time) {
        int64_t milliseconds;
        return SCLyricsMilliseconds(time, &milliseconds) && [weakSelf.coordinator seekToLineTimeMs:milliseconds];
    };
    self.page.retry = ^{
        [weakSelf.coordinator retry];
    };
    self.coordinator.changed = ^(SCLyricsCoordinator *coordinator) {
        [weakSelf renderLyrics];
    };
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self.coordinator start];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.coordinator stop];
    [self.page suspendFollowing];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

#pragma mark - Actions

- (void)togglePlayback {
    [SCPlaybackManager.sharedManager togglePlayback];
}

- (void)close {
    [self dismissViewControllerAnimated:![SCAnimation reduceMotionEnabled] completion:nil];
}

- (void)share {
    SCPlaybackTrack *track = SCPlaybackManager.sharedManager.snapshot.track;
    if (!track || self.presentedViewController)
        return;
    UIActivityViewController *share = [[UIActivityViewController alloc]
        initWithActivityItems:@[ [NSString stringWithFormat:@"%@ — %@", track.title, track.subtitle] ]
        applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.page.share;
    share.popoverPresentationController.sourceRect = self.page.share.bounds;
    [self presentViewController:share animated:YES completion:nil];
}

#pragma mark - Private Methods

- (void)renderLyrics {
    SCPlaybackSnapshot *state = SCPlaybackManager.sharedManager.snapshot;
    if (![self.trackID isEqual:state.track.identifier] || (self.coordinator.loading && !self.wasLoading)) {
        self.trackID = state.track.identifier;
        [self.page beginTrack:state.track];
        self.displayedDocument = nil;
    }
    if (self.displayedDocument != self.coordinator.document) {
        self.displayedDocument = self.coordinator.document;
        [self.page display:self.displayedDocument];
    }
    self.wasLoading = self.coordinator.loading;
    [self.page renderPlayback:state];
    [self.page highlight:self.coordinator.currentIndex progress:1];
    [self.page updateTimeMs:self.coordinator.currentTimeMs];
}

@end
