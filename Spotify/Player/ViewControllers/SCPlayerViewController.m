#import "SCPlayerViewController.h"
#import "SCAlbum.h"
#import "SCArtist.h"
#import "SCKaraokeLyricLabel.h"
#import "SCLyricsModel.h"
#import "SCLyricsProvider.h"
#import "SCLyricsTimeline.h"
#import "SCLyricsViewController.h"
#import "SCMusicStyle.h"
#import "SCPlaybackManager.h"
#import "SCPlaybackQueueViewController.h"
#import "SCPlayerView.h"
#import "SCTrackOptionsSheetViewController.h"

@interface SCPlayerDisplayLinkProxy : NSObject

@property (nonatomic, weak) id target;
@property (nonatomic, assign) SEL selector;

- (instancetype)initWithTarget:(id)target selector:(SEL)selector;

@end

@implementation SCPlayerDisplayLinkProxy

- (instancetype)initWithTarget:(id)target selector:(SEL)selector {
    if ((self = [super init])) {
        _target = target;
        _selector = selector;
    }
    return self;
}

- (void)tick:(CADisplayLink *)link {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    if ([self.target respondsToSelector:self.selector]) {
        [self.target performSelector:self.selector withObject:link];
    } else {
        [link invalidate];
    }
#pragma clang diagnostic pop
}

@end

@interface SCPlayerViewController () <UIGestureRecognizerDelegate>

@property (nonatomic, strong) SCPlayerView *playerView;
@property (nonatomic, strong) SCLyricsModel *lyrics;
@property (nonatomic, copy) NSString *lyricsTrackID;
@property (nonatomic, assign) NSUInteger lyricsGeneration;
@property (nonatomic, assign) NSInteger lastLyricIndex;
@property (nonatomic, assign) NSInteger cachedDurationLineIndex;
@property (nonatomic, assign) NSTimeInterval cachedLineDuration;
@property (nonatomic, strong, nullable) CADisplayLink *lyricDisplayLink;
@property (nonatomic, assign) NSTimeInterval anchorProgress;
@property (nonatomic, assign) CFTimeInterval anchorTimestamp;
@property (nonatomic, assign) BOOL viewVisible;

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
    self.cachedDurationLineIndex = NSNotFound;
    SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
    SCPlayerControlsView *controls = self.playerView.controlsView;

    [controls.playButton addTarget:self action:@selector(togglePlayback) forControlEvents:UIControlEventTouchUpInside];
    [controls.modeButton addTarget:self
                            action:@selector(cyclePlaybackMode)
                  forControlEvents:UIControlEventTouchUpInside];
    [controls.lyricsButton addTarget:self action:@selector(openLyrics) forControlEvents:UIControlEventTouchUpInside];
    [controls.nextButton addTarget:self action:@selector(nextTrack) forControlEvents:UIControlEventTouchUpInside];
    [controls.previousButton addTarget:self
                                action:@selector(previousTrack)
                      forControlEvents:UIControlEventTouchUpInside];
    [self.playerView.favoriteButton addTarget:self
                                       action:@selector(toggleFavorite)
                             forControlEvents:UIControlEventTouchUpInside];
    __weak typeof(self) weakSelf = self;
    self.playerView.openLyricsAction = ^{
        [weakSelf openLyrics];
    };
    self.playerView.seekLyricAction = ^(NSTimeInterval startTime) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) {
            return;
        }
        self.anchorProgress = startTime;
        self.anchorTimestamp = CACurrentMediaTime();
        [SCPlaybackManager.sharedManager seekTo:startTime];
        [self syncInlineLyricAtTime:startTime duration:SCPlaybackManager.sharedManager.snapshot.duration force:YES];
    };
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

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.viewVisible = YES;
    [self updateDisplayLinkState];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.viewVisible = NO;
    [self stopDisplayLink];
}

- (void)dealloc {
    [self stopDisplayLink];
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

- (void)cyclePlaybackMode {
    [SCAnimation selectionChanged];
    SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
    SCPlaybackQueueSnapshot *queue = manager.snapshot.queueSnapshot;
    if (queue.repeatMode == SCRepeatModeOne) {
        // 单曲循环 -> 顺序播放
        if (queue.shuffleEnabled) {
            [manager toggleShuffle];
        }
        [manager cycleRepeatMode];
    } else if (queue.shuffleEnabled) {
        // 随机播放 -> 单曲循环
        [manager toggleShuffle];
        if (queue.repeatMode == SCRepeatModeOff) {
            [manager cycleRepeatMode];
            [manager cycleRepeatMode];
        } else if (queue.repeatMode == SCRepeatModeAll) {
            [manager cycleRepeatMode];
        }
    } else {
        // 顺序播放 -> 随机播放
        [manager toggleShuffle];
    }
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
    self.anchorProgress = slider.value;
    self.anchorTimestamp = CACurrentMediaTime();
    [SCPlaybackManager.sharedManager seekTo:slider.value];
    [self syncInlineLyricAtTime:slider.value duration:SCPlaybackManager.sharedManager.snapshot.duration force:YES];
}

- (void)playbackChanged:(NSNotification *)notification {
    [self syncAllFromManager];
}

- (void)progressChanged:(NSNotification *)notification {
    SCPlaybackSnapshot *snapshot = SCPlaybackManager.sharedManager.snapshot;
    self.anchorProgress = snapshot.progress;
    self.anchorTimestamp = CACurrentMediaTime();
    [self.playerView.progressView render:snapshot];
    BOOL canPrevious = snapshot.track && (snapshot.queueSnapshot.canGoBack || snapshot.progress > 3);
    if (self.playerView.controlsView.previousButton.enabled != canPrevious) {
        [self.playerView.controlsView render:snapshot];
    }
    [self syncInlineLyricAtTime:snapshot.progress duration:snapshot.duration force:NO];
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
    SCTrack *track = [self trackFromSnapshot:SCPlaybackManager.sharedManager.snapshot];
    if (!track) {
        return;
    }
    [SCAnimation impactLight];
    [SCTrackOptionsSheetViewController presentForTrack:track from:self];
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
    self.anchorProgress = snapshot.progress;
    self.anchorTimestamp = CACurrentMediaTime();
    [self.playerView render:snapshot];
    [self.playerView renderAudioQuality:snapshot];
    [self loadLyricsIfNeededForTrack:snapshot.track snapshot:snapshot];
    [self updateDisplayLinkState];
}

- (void)loadLyricsIfNeededForTrack:(SCPlaybackTrack *)track snapshot:(SCPlaybackSnapshot *)snapshot {
    if ([self.lyricsTrackID isEqualToString:track.identifier]) {
        [self syncInlineLyricAtTime:snapshot.progress duration:snapshot.duration force:NO];
        return;
    }
    self.lyricsTrackID = track.identifier;
    self.lyrics = nil;
    self.lastLyricIndex = NSNotFound;
    self.cachedDurationLineIndex = NSNotFound;
    NSUInteger token = ++self.lyricsGeneration;
    if (!track) {
        [self.playerView renderLyricLines:@[] activeIndex:NSNotFound timed:NO progress:0.0 statusText:@"暂无歌词"];
        [self updateDisplayLinkState];
        return;
    }
    [self.playerView renderLyricLines:@[] activeIndex:NSNotFound timed:NO progress:0.0 statusText:@"正在加载歌词…"];
    __weak typeof(self) weakSelf = self;
    [SCLyricsProvider loadTrack:track
                     completion:^(SCLyricsModel *model) {
                         __strong typeof(weakSelf) self = weakSelf;
                         if (!self || self.lyricsGeneration != token) {
                             return;
                         }
                         self.lyrics = model;
                         self.lastLyricIndex = NSNotFound;
                         self.cachedDurationLineIndex = NSNotFound;
                         SCPlaybackSnapshot *latest = SCPlaybackManager.sharedManager.snapshot;
                         self.anchorProgress = latest.progress;
                         self.anchorTimestamp = CACurrentMediaTime();
                         [self syncInlineLyricAtTime:latest.progress duration:latest.duration force:YES];
                         [self updateDisplayLinkState];
                     }];
}

- (void)syncInlineLyricAtTime:(NSTimeInterval)time duration:(NSTimeInterval)duration force:(BOOL)force {
    if (!self.lyrics) {
        return;
    }
    if (self.lyrics.kind == SCLyricsTimed && self.lyrics.lines.count > 0) {
        NSInteger index = [SCLyricsTimeline indexInLines:self.lyrics.lines atTime:time];
        CGFloat lineProgress = 0.0;
        if (index != NSNotFound && index >= 0 && index < (NSInteger)self.lyrics.lines.count) {
            if (index != self.cachedDurationLineIndex || self.cachedLineDuration <= 0.0) {
                self.cachedDurationLineIndex = index;
                self.cachedLineDuration = [SCKaraokeLyricLabel effectiveDurationForLines:self.lyrics.lines
                                                                                 atIndex:index
                                                                                duration:duration];
            }
            lineProgress = [SCKaraokeLyricLabel progressForStartTime:self.lyrics.lines[index].startTime
                                                   effectiveDuration:self.cachedLineDuration
                                                              atTime:time];
        }
        if (!force && index == self.lastLyricIndex) {
            [self.playerView updateInlineLyricProgress:lineProgress];
            return;
        }
        self.lastLyricIndex = index;
        [self.playerView renderLyricLines:self.lyrics.lines
                              activeIndex:index
                                    timed:YES
                                 progress:lineProgress
                               statusText:nil];
    } else if (self.lyrics.kind == SCLyricsPlain && self.lyrics.lines.count > 0) {
        if (force || self.lastLyricIndex != 0) {
            self.lastLyricIndex = 0;
            [self.playerView renderLyricLines:self.lyrics.lines
                                  activeIndex:NSNotFound
                                        timed:NO
                                     progress:0.0
                                   statusText:nil];
        }
    } else if (force || self.lastLyricIndex != -2) {
        self.lastLyricIndex = -2;
        [self.playerView renderLyricLines:@[] activeIndex:NSNotFound timed:NO progress:0.0 statusText:@"暂无歌词"];
    }
}

- (void)updateDisplayLinkState {
    SCPlaybackSnapshot *snapshot = SCPlaybackManager.sharedManager.snapshot;
    BOOL shouldRun =
        self.viewVisible && snapshot.playing && self.lyrics.kind == SCLyricsTimed && self.lyrics.lines.count > 0;
    if (shouldRun && !self.lyricDisplayLink) {
        SCPlayerDisplayLinkProxy *proxy = [[SCPlayerDisplayLinkProxy alloc] initWithTarget:self
                                                                                  selector:@selector(handleLyricTick:)];
        self.lyricDisplayLink = [CADisplayLink displayLinkWithTarget:proxy selector:@selector(tick:)];
        self.lyricDisplayLink.preferredFrameRateRange = CAFrameRateRangeMake(15, 30, 24);
        [self.lyricDisplayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSDefaultRunLoopMode];
    } else if (!shouldRun && self.lyricDisplayLink) {
        [self stopDisplayLink];
    }
}

- (void)stopDisplayLink {
    [self.lyricDisplayLink invalidate];
    self.lyricDisplayLink = nil;
}

- (void)handleLyricTick:(CADisplayLink *)link {
    SCPlaybackSnapshot *snapshot = SCPlaybackManager.sharedManager.snapshot;
    if (!snapshot.playing || self.lyrics.kind != SCLyricsTimed) {
        [self stopDisplayLink];
        return;
    }
    NSTimeInterval elapsed = MAX(0.0, CACurrentMediaTime() - self.anchorTimestamp);
    NSTimeInterval interpolated = self.anchorProgress + elapsed;
    if (snapshot.duration > 0) {
        interpolated = MIN(snapshot.duration, interpolated);
    }
    [self syncInlineLyricAtTime:interpolated duration:snapshot.duration force:NO];
}

- (nullable SCTrack *)trackFromSnapshot:(SCPlaybackSnapshot *)snapshot {
    SCPlaybackTrack *value = snapshot.track;
    if (!value) {
        return nil;
    }
    SCTrack *track = [SCTrack new];
    track.identifier = value.identifier;
    track.title = value.title;
    track.subtitle = value.subtitle;
    track.artworkName = value.artworkName;
    track.artworkURL = value.artworkURL;
    track.duration = value.duration > 0 ? value.duration : snapshot.duration;
    track.albumIdentifier = value.albumIdentifier;
    if (value.artistIdentifier.length) {
        SCArtist *artist = [SCArtist new];
        artist.identifier = value.artistIdentifier;
        artist.name = value.artistName ?: value.subtitle;
        track.artist = artist;
    }
    if (value.albumIdentifier.length) {
        SCAlbum *album = [SCAlbum new];
        album.identifier = value.albumIdentifier;
        album.title = value.albumTitle.length ? value.albumTitle : value.title;
        album.subtitle = value.artistName ?: value.subtitle;
        album.artworkName = value.artworkName;
        album.artworkURL = value.artworkURL;
        album.artist = track.artist;
        track.album = album;
    }
    return track;
}

- (void)showNotice:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:![SCAnimation reduceMotionEnabled] completion:nil];
}

@end
