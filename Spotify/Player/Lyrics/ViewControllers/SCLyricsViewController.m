#import "SCLyricsViewController.h"
#import "SCKaraokeLyricLabel.h"
#import "SCLyricsProvider.h"
#import "SCLyricsTimeline.h"
#import "SCLyricsView.h"
#import "SCMusicStyle.h"
#import "SCPlaybackManager.h"

@interface SCLyricsDisplayLinkProxy : NSObject

@property (nonatomic, weak) id target;
@property (nonatomic, assign) SEL selector;

- (instancetype)initWithTarget:(id)target selector:(SEL)selector;

@end

@implementation SCLyricsDisplayLinkProxy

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

@interface SCLyricsViewController ()

@property (nonatomic, strong) SCLyricsView *page;
@property (nonatomic, strong) SCLyricsModel *lyrics;
@property (nonatomic, copy) NSString *trackID;
@property (nonatomic, assign) NSUInteger generation;
@property (nonatomic, assign) NSInteger cachedDurationLineIndex;
@property (nonatomic, assign) NSTimeInterval cachedLineDuration;
@property (nonatomic, strong, nullable) CADisplayLink *displayLink;
@property (nonatomic, assign) NSTimeInterval anchorProgress;
@property (nonatomic, assign) CFTimeInterval anchorTimestamp;
@property (nonatomic, assign) BOOL viewVisible;

@end

@implementation SCLyricsViewController

#pragma mark - Lifecycle

- (void)loadView {
    self.page = [SCLyricsView new];
    self.view = self.page;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.cachedDurationLineIndex = NSNotFound;
    SCPlaybackManager *manager = SCPlaybackManager.sharedManager;
    [self.page.play addTarget:self action:@selector(togglePlayback) forControlEvents:UIControlEventTouchUpInside];
    [self.page.back addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.page.share addTarget:self action:@selector(share) forControlEvents:UIControlEventTouchUpInside];
    __weak typeof(self) weakSelf = self;
    self.page.seekLine = ^(NSTimeInterval time) {
        __strong typeof(weakSelf) self = weakSelf;
        if (self) {
            self.anchorProgress = manager.snapshot.progress;
            self.anchorTimestamp = CACurrentMediaTime();
        }
        [manager seekTo:time];
    };
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(updated:)
                                               name:SCPlaybackDidChangeNotification
                                             object:manager];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(advanced:)
                                               name:SCPlaybackProgressDidChange
                                             object:manager];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(applicationChanged:)
                                               name:UIApplicationWillResignActiveNotification
                                             object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(applicationChanged:)
                                               name:UIApplicationDidBecomeActiveNotification
                                             object:nil];
    [self updated:nil];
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
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

#pragma mark - Actions

- (void)togglePlayback {
    [SCAnimation impactMedium];
    [SCPlaybackManager.sharedManager togglePlayback];
}

- (void)applicationChanged:(NSNotification *)note {
    if ([note.name isEqual:UIApplicationWillResignActiveNotification])
        [self stopDisplayLink];
    else if (self.viewVisible)
        [self updated:nil];
}

- (void)close {
    [self dismissViewControllerAnimated:![SCAnimation reduceMotionEnabled] completion:nil];
}

- (void)share {
    SCPlaybackTrack *track = SCPlaybackManager.sharedManager.snapshot.track;
    if (!track || self.presentedViewController) {
        return;
    }
    UIActivityViewController *share = [[UIActivityViewController alloc]
        initWithActivityItems:@[ [NSString stringWithFormat:@"%@ — %@", track.title, track.subtitle] ]
        applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.page.share;
    share.popoverPresentationController.sourceRect = self.page.share.bounds;
    [self presentViewController:share animated:YES completion:nil];
}

- (void)updated:(NSNotification *)notification {
    SCPlaybackSnapshot *state = SCPlaybackManager.sharedManager.snapshot;
    self.anchorProgress = state.progress;
    self.anchorTimestamp = CACurrentMediaTime();
    [self.page renderPlayback:state];
    if (![self.trackID isEqual:state.track.identifier]) {
        self.trackID = state.track.identifier;
        self.lyrics = nil;
        self.cachedDurationLineIndex = NSNotFound;
        NSUInteger token = ++self.generation;
        [self.page beginTrack:state.track];
        [self updateDisplayLinkState];
        if (!state.track) {
            return;
        }
        __weak typeof(self) weakSelf = self;
        [SCLyricsProvider loadTrack:state.track
                         completion:^(SCLyricsModel *model) {
                             typeof(self) self = weakSelf;
                             if (!self || self.generation != token) {
                                 return;
                             }
                             self.lyrics = model;
                             self.cachedDurationLineIndex = NSNotFound;
                             [self.page display:model];
                             SCPlaybackSnapshot *latest = SCPlaybackManager.sharedManager.snapshot;
                             self.anchorProgress = latest.progress;
                             self.anchorTimestamp = CACurrentMediaTime();
                             [self syncAtTime:latest.progress duration:latest.duration];
                             [self updateDisplayLinkState];
                         }];
    } else {
        [self syncAtTime:state.progress duration:state.duration];
        [self updateDisplayLinkState];
    }
}

- (void)advanced:(NSNotification *)notification {
    SCPlaybackSnapshot *state = SCPlaybackManager.sharedManager.snapshot;
    self.anchorProgress = state.progress;
    self.anchorTimestamp = CACurrentMediaTime();
    if (!self.viewVisible)
        return;
    [self syncAtTime:state.progress duration:state.duration];
}

#pragma mark - Private Methods

- (void)syncAtTime:(NSTimeInterval)time duration:(NSTimeInterval)duration {
    if (self.lyrics.kind != SCLyricsTimed || self.lyrics.lines.count == 0) {
        return;
    }
    NSInteger index = [SCLyricsTimeline indexInLines:self.lyrics.lines atTime:time];
    CGFloat progress = 0.0;
    if (index != NSNotFound && index >= 0 && index < (NSInteger)self.lyrics.lines.count) {
        if (index != self.cachedDurationLineIndex || self.cachedLineDuration <= 0.0) {
            self.cachedDurationLineIndex = index;
            self.cachedLineDuration = [SCKaraokeLyricLabel effectiveDurationForLines:self.lyrics.lines
                                                                             atIndex:index
                                                                            duration:duration];
        }
        progress = [SCKaraokeLyricLabel progressForStartTime:self.lyrics.lines[index].startTime
                                           effectiveDuration:self.cachedLineDuration
                                                      atTime:time];
    }
    [self.page highlight:index progress:progress];
}

- (void)updateDisplayLinkState {
    SCPlaybackSnapshot *state = SCPlaybackManager.sharedManager.snapshot;
    BOOL shouldRun = self.viewVisible && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
                     !state.seeking && state.playing && self.lyrics.kind == SCLyricsTimed &&
                     self.lyrics.lines.count > 0;
    if (shouldRun && !self.displayLink) {
        SCLyricsDisplayLinkProxy *proxy = [[SCLyricsDisplayLinkProxy alloc] initWithTarget:self
                                                                                  selector:@selector(handleTick:)];
        self.displayLink = [CADisplayLink displayLinkWithTarget:proxy selector:@selector(tick:)];
        self.displayLink.preferredFrameRateRange = CAFrameRateRangeMake(15, 30, 24);
        [self.displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSDefaultRunLoopMode];
    } else if (!shouldRun && self.displayLink) {
        [self stopDisplayLink];
    }
}

- (void)stopDisplayLink {
    [self.displayLink invalidate];
    self.displayLink = nil;
}

- (void)handleTick:(CADisplayLink *)link {
    SCPlaybackSnapshot *state = SCPlaybackManager.sharedManager.snapshot;
    if (!self.viewVisible || state.seeking || !state.playing || self.lyrics.kind != SCLyricsTimed) {
        [self stopDisplayLink];
        return;
    }
    NSTimeInterval elapsed = MIN(0.25, MAX(0.0, CACurrentMediaTime() - self.anchorTimestamp));
    NSTimeInterval interpolated = self.anchorProgress + elapsed;
    if (state.duration > 0) {
        interpolated = MIN(state.duration, interpolated);
    }
    [self syncAtTime:interpolated duration:state.duration];
}

@end
