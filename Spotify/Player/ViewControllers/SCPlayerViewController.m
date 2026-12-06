#import "SCPlayerViewController.h"
#import "SCPlayerPresentationCoordinator.h"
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
@property (nonatomic, strong) SCPlaybackObservation *playbackObservation;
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
        self.anchorProgress = SCPlaybackManager.sharedManager.snapshot.progress;
        self.anchorTimestamp = CACurrentMediaTime();
        [SCPlaybackManager.sharedManager seekTo:startTime];
        [self stopDisplayLink];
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
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(applicationChanged:)
                                               name:UIApplicationWillResignActiveNotification
                                             object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(applicationChanged:)
                                               name:UIApplicationDidBecomeActiveNotification
                                             object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self syncAllFromManager];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.viewVisible = YES;
    __weak typeof(self) weakSelf = self;
    self.playbackObservation = [[SCPlaybackObservation alloc]
        initWithManager:SCPlaybackManager.sharedManager
                handler:^(SCPlaybackSnapshot *state, SCPlaybackChanges changes) {
                    __strong typeof(weakSelf) self = weakSelf;
                    if (!self)
                        return;
                    self.anchorProgress = state.progress;
                    self.anchorTimestamp = CACurrentMediaTime();
                    [self.playerView render:state changes:changes];
                    if (changes & (SCPlaybackChangeQueue | SCPlaybackChangeControls))
                        [self updateModeMenu];
                    if (changes & (SCPlaybackChangeTrack | SCPlaybackChangeQuality))
                        [self.playerView renderAudioQuality:state];
                    if (changes & SCPlaybackChangeTrack)
                        [self loadLyricsIfNeededForTrack:state.track snapshot:state];
                    else
                        [self syncInlineLyricAtTime:state.progress duration:state.duration force:NO];
                    [self updateDisplayLinkState];
                }];
    [self updateDisplayLinkState];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.viewVisible = NO;
    [self.playbackObservation invalidate];
    self.playbackObservation = nil;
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

- (void)applicationChanged:(NSNotification *)note {
    if ([note.name isEqual:UIApplicationWillResignActiveNotification])
        [self stopDisplayLink];
    else if (self.viewVisible)
        [self syncAllFromManager];
}

- (void)togglePlayback {
    [SCAnimation impactMedium];
    [SCPlaybackManager.sharedManager togglePlayback];
}

- (void)updateModeMenu {
    SCPlaybackQueueSnapshot *queue = SCPlaybackManager.sharedManager.queueSnapshot;
    NSMutableArray *actions = [NSMutableArray new];
    UIAction *shuffle = [UIAction actionWithTitle:@"随机播放"
                                            image:[UIImage systemImageNamed:@"shuffle"]
                                       identifier:nil
                                          handler:^(UIAction *action) {
                                              [SCPlaybackManager.sharedManager toggleShuffle];
                                          }];
    shuffle.state = queue.shuffleEnabled ? UIMenuElementStateOn : UIMenuElementStateOff;
    [actions addObject:shuffle];
    NSArray *titles = @[ @"不循环", @"列表循环", @"单曲循环" ];
    for (NSUInteger mode = 0; mode < titles.count; mode++) {
        UIAction *action = [UIAction
            actionWithTitle:titles[mode]
                      image:nil
                 identifier:nil
                    handler:^(UIAction *action) {
                        SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
                        for (NSUInteger step = 0; step < 3 && manager.queueSnapshot.repeatMode != mode; step++)
                            [manager cycleRepeatMode];
                    }];
        action.state = queue.repeatMode == mode ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:action];
    }
    self.playerView.controlsView.modeButton.menu = [UIMenu menuWithTitle:@"播放模式" children:actions];
    self.playerView.controlsView.modeButton.showsMenuAsPrimaryAction = YES;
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
    self.anchorProgress = SCPlaybackManager.sharedManager.snapshot.progress;
    self.anchorTimestamp = CACurrentMediaTime();
    [SCPlaybackManager.sharedManager seekTo:slider.value];
    [self stopDisplayLink];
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
    if ([self.transitioningDelegate isKindOfClass:SCPlayerPresentationCoordinator.class])
        [(SCPlayerPresentationCoordinator *)self.transitioningDelegate handleDismissPan:pan from:self];
}

#pragma mark - Delegate / DataSource

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (![gestureRecognizer isKindOfClass:UIPanGestureRecognizer.class]) {
        return YES;
    }
    UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)gestureRecognizer;
    CGPoint location = [pan locationInView:self.playerView];
    if (![self.playerView canBeginDismissAtPoint:location] || self.presentedViewController || self.isBeingPresented ||
        self.isBeingDismissed)
        return NO;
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
    [self updateModeMenu];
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
    BOOL shouldRun = self.viewVisible && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
                     !snapshot.seeking && snapshot.playing && self.lyrics.kind == SCLyricsTimed &&
                     self.lyrics.lines.count > 0;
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
    if (!self.viewVisible || snapshot.seeking || !snapshot.playing || self.lyrics.kind != SCLyricsTimed) {
        [self stopDisplayLink];
        return;
    }
    NSTimeInterval elapsed = MIN(0.25, MAX(0.0, CACurrentMediaTime() - self.anchorTimestamp));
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
