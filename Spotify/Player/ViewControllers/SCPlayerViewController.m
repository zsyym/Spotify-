#import "SCPlayerViewController.h"
#import "SCLyricsModel.h"
#import "SCLyricsProvider.h"
#import "SCLyricsTimeline.h"
#import "SCLyricsViewController.h"
#import "SCMusicStyle.h"
#import "SCPlaybackManager.h"
#import "SCPlaybackQueueViewController.h"
#import "SCPlayerView.h"

@interface SCPlayerViewController () <UIGestureRecognizerDelegate>

@property (nonatomic, strong) SCPlayerView *playerView;
@property (nonatomic, strong) SCLyricsModel *lyrics;
@property (nonatomic, copy) NSString *lyricsTrackID;
@property (nonatomic, assign) NSUInteger lyricsGeneration;
@property (nonatomic, assign) NSInteger lastLyricIndex;

@end

@implementation SCPlayerViewController

#pragma mark - Lifecycle

- (void)loadView {
    self.playerView = [SCPlayerView new];
    self.view = self.playerView;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.lastLyricIndex = NSNotFound;
    SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
    SCPlayerControlsView *controls = self.playerView.controlsView;

    [controls.playButton addTarget:self action:@selector(togglePlayback) forControlEvents:UIControlEventTouchUpInside];
    [controls.shuffleButton addTarget:self
                               action:@selector(toggleShuffle)
                     forControlEvents:UIControlEventTouchUpInside];
    [controls.repeatButton addTarget:self action:@selector(cycleRepeat) forControlEvents:UIControlEventTouchUpInside];
    [controls.nextButton addTarget:self action:@selector(nextTrack) forControlEvents:UIControlEventTouchUpInside];
    [controls.previousButton addTarget:self
                                action:@selector(previousTrack)
                      forControlEvents:UIControlEventTouchUpInside];
    [self.playerView.favoriteButton addTarget:self
                                       action:@selector(toggleFavorite)
                             forControlEvents:UIControlEventTouchUpInside];
    [self.playerView.lyricPreviewButton addTarget:self
                                           action:@selector(openLyrics)
                                 forControlEvents:UIControlEventTouchUpInside];
    [self.playerView.progressView.slider addTarget:self
                                            action:@selector(seek:)
                                  forControlEvents:UIControlEventValueChanged];
    [self.playerView.progressView.qualityButton addTarget:self
                                                   action:@selector(showQualityOptions)
                                         forControlEvents:UIControlEventTouchUpInside];
    [self.playerView.closeButton addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.playerView.moreButton addTarget:self
                                   action:@selector(showOptions)
                         forControlEvents:UIControlEventTouchUpInside];
    [self.playerView.queueButton addTarget:self
                                    action:@selector(openQueue)
                          forControlEvents:UIControlEventTouchUpInside];
    [self.playerView.deviceButton addTarget:self
                                     action:@selector(showDevices)
                           forControlEvents:UIControlEventTouchUpInside];
    [self.playerView.shareButton addTarget:self
                                    action:@selector(shareTrack)
                          forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *dismissPan = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                                                 action:@selector(handleDismissPan:)];
    dismissPan.delegate = self;
    [self.playerView addGestureRecognizer:dismissPan];

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(playbackChanged:) name:SCPlaybackDidChangeNotification object:manager];
    [center addObserver:self selector:@selector(progressChanged:) name:SCPlaybackProgressDidChange object:manager];

    [self syncAllFromManager];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

#pragma mark - Actions

- (void)togglePlayback {
    [SCAnimation impactMedium];
    [SCPlaybackManager.sharedManager togglePlayback];
}

- (void)toggleShuffle {
    [SCAnimation selectionChanged];
    [SCPlaybackManager.sharedManager toggleShuffle];
}

- (void)cycleRepeat {
    [SCAnimation selectionChanged];
    [SCPlaybackManager.sharedManager cycleRepeatMode];
}

- (void)toggleFavorite {
    [SCAnimation impactLight];
    [SCAnimation animatePopOnView:self.playerView.favoriteButton];
    [SCPlaybackManager.sharedManager toggleFavorite];
}

- (void)nextTrack {
    [SCAnimation impactLight];
    [SCPlaybackManager.sharedManager skipBy:1];
}

- (void)previousTrack {
    [SCAnimation impactLight];
    [SCPlaybackManager.sharedManager skipBy:-1];
}

- (void)close {
    [self dismissViewControllerAnimated:![SCAnimation reduceMotionEnabled] completion:nil];
}

- (void)seek:(SCScrubberView *)slider {
    [SCPlaybackManager.sharedManager seekTo:slider.value];
}

- (void)playbackChanged:(NSNotification *)notification {
    [self syncAllFromManager];
}

- (void)progressChanged:(NSNotification *)notification {
    SCPlaybackSnapshot *snapshot = SCPlaybackManager.sharedManager.snapshot;
    [self.playerView.progressView render:snapshot];
    BOOL canPrevious = snapshot.track && (snapshot.queueSnapshot.canGoBack || snapshot.progress > 3);
    if (self.playerView.controlsView.previousButton.enabled != canPrevious)
        [self.playerView.controlsView render:snapshot];
    [self syncInlineLyricForSnapshot:snapshot];
}

- (void)openLyrics {
    if (self.presentedViewController) {
        return;
    }
    [SCAnimation impactLight];
    SCLyricsViewController *page = [SCLyricsViewController new];
    page.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:page animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

- (void)openQueue {
    if (self.presentedViewController) {
        return;
    }
    [SCAnimation impactLight];
    SCPlaybackQueueViewController *queue = [SCPlaybackQueueViewController new];
    queue.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *sheet = queue.sheetPresentationController;
    sheet.detents =
        @[ [UISheetPresentationControllerDetent mediumDetent], [UISheetPresentationControllerDetent largeDetent] ];
    sheet.prefersGrabberVisible = YES;
    sheet.preferredCornerRadius = 22;
    [self presentViewController:queue animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

- (void)shareTrack {
    if (self.presentedViewController) {
        return;
    }
    SCPlaybackTrack *track = SCPlaybackManager.sharedManager.snapshot.track;
    NSString *text = [NSString stringWithFormat:@"%@ — %@", track.title, track.artistName ?: track.subtitle];
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[ text ]
                                                                        applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.playerView.shareButton;
    share.popoverPresentationController.sourceRect = self.playerView.shareButton.bounds;
    [self presentViewController:share animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

- (void)showDevices {
    [self showNotice:@"Audio output" message:@"Device selection is unavailable for local preview tracks."];
}

- (void)showQualityOptions {
    SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
    if (self.presentedViewController || !manager.snapshot.hasResource) {
        return;
    }
    [SCAnimation impactLight];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Playback Resource Quality"
                                                                   message:@"Select preferred remote audio resource."
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Standard"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
                                                [manager resolveCurrentResourceWithQuality:SCAudioQualityStandard];
                                            }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Higher"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
                                                [manager resolveCurrentResourceWithQuality:SCAudioQualityHigher];
                                            }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.playerView.progressView.qualityButton;
    sheet.popoverPresentationController.sourceRect = self.playerView.progressView.qualityButton.bounds;
    [self presentViewController:sheet animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

- (void)showOptions {
    if (self.presentedViewController) {
        return;
    }
    UIAlertController *options =
        [UIAlertController alertControllerWithTitle:SCPlaybackManager.sharedManager.snapshot.track.title
                                            message:nil
                                     preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [options addAction:[UIAlertAction actionWithTitle:@"Lyrics"
                                                style:UIAlertActionStyleDefault
                                              handler:^(UIAlertAction *action) {
                                                  [weakSelf openLyrics];
                                              }]];
    [options addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    options.popoverPresentationController.sourceView = self.playerView.moreButton;
    options.popoverPresentationController.sourceRect = self.playerView.moreButton.bounds;
    [self presentViewController:options animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

- (void)handleDismissPan:(UIPanGestureRecognizer *)pan {
    CGFloat translationY = MAX(0.0, [pan translationInView:self.view].y);
    if (pan.state == UIGestureRecognizerStateChanged) {
        if (![SCAnimation reduceMotionEnabled]) {
            self.view.transform = CGAffineTransformMakeTranslation(0, translationY);
        }
    } else if (pan.state == UIGestureRecognizerStateEnded) {
        CGFloat velocityY = [pan velocityInView:self.view].y;
        if (translationY > 120.0 || velocityY > 800.0) {
            [self dismissViewControllerAnimated:![SCAnimation reduceMotionEnabled]
                                     completion:^{
                                         self.view.transform = CGAffineTransformIdentity;
                                     }];
        } else {
            [UIView animateWithDuration:SCAnimationDurationStandard
                                  delay:0
                 usingSpringWithDamping:0.86
                  initialSpringVelocity:0.3
                                options:UIViewAnimationOptionAllowUserInteraction
                             animations:^{
                                 self.view.transform = CGAffineTransformIdentity;
                             }
                             completion:nil];
        }
    } else if (pan.state == UIGestureRecognizerStateCancelled || pan.state == UIGestureRecognizerStateFailed) {
        self.view.transform = CGAffineTransformIdentity;
    }
}

#pragma mark - Delegate / DataSource

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (![gestureRecognizer isKindOfClass:UIPanGestureRecognizer.class]) {
        return YES;
    }
    UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)gestureRecognizer;
    CGPoint location = [pan locationInView:self.playerView];
    if (CGRectContainsPoint(self.playerView.progressView.frame,
                            [self.playerView convertPoint:location toView:self.playerView.progressView.superview])) {
        return NO;
    }
    CGPoint velocity = [pan velocityInView:self.view];
    return velocity.y > fabs(velocity.x) && velocity.y > 0;
}

#pragma mark - Private Methods

- (void)syncAllFromManager {
    SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
    SCPlaybackSnapshot *snapshot = manager.snapshot;
    [self.playerView render:snapshot];
    [self.playerView renderAudioQuality:snapshot];
    [self loadLyricsIfNeededForTrack:snapshot.track snapshot:snapshot];
}

- (void)loadLyricsIfNeededForTrack:(SCPlaybackTrack *)track snapshot:(SCPlaybackSnapshot *)snapshot {
    if ([self.lyricsTrackID isEqualToString:track.identifier]) {
        [self syncInlineLyricForSnapshot:snapshot];
        return;
    }
    self.lyricsTrackID = track.identifier;
    self.lyrics = nil;
    self.lastLyricIndex = NSNotFound;
    NSUInteger token = ++self.lyricsGeneration;
    if (!track) {
        [self.playerView renderLyricPreview:@"Lyrics unavailable" active:NO];
        return;
    }
    [self.playerView renderLyricPreview:@"Loading lyrics…" active:NO];
    __weak typeof(self) weakSelf = self;
    [SCLyricsProvider loadTrack:track
                     completion:^(SCLyricsModel *model) {
                         __strong typeof(weakSelf) self = weakSelf;
                         if (!self || self.lyricsGeneration != token) {
                             return;
                         }
                         self.lyrics = model;
                         self.lastLyricIndex = NSNotFound;
                         [self syncInlineLyricForSnapshot:SCPlaybackManager.sharedManager.snapshot];
                     }];
}

- (void)syncInlineLyricForSnapshot:(SCPlaybackSnapshot *)snapshot {
    if (!self.lyrics) {
        return;
    }
    if (self.lyrics.kind == SCLyricsTimed && self.lyrics.lines.count > 0) {
        NSInteger index = [SCLyricsTimeline indexInLines:self.lyrics.lines atTime:snapshot.progress];
        if (index == self.lastLyricIndex) {
            return;
        }
        self.lastLyricIndex = index;
        if (index != NSNotFound && index >= 0 && index < (NSInteger)self.lyrics.lines.count) {
            [self.playerView renderLyricPreview:self.lyrics.lines[index].text active:YES];
        } else {
            [self.playerView renderLyricPreview:self.lyrics.lines.firstObject.text active:NO];
        }
    } else if (self.lyrics.kind == SCLyricsPlain && self.lyrics.lines.count > 0) {
        [self.playerView renderLyricPreview:self.lyrics.lines.firstObject.text active:YES];
    } else {
        [self.playerView renderLyricPreview:@"Lyrics unavailable" active:NO];
    }
}

- (void)showNotice:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

@end
