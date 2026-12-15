#import "SCLyricsCoordinator.h"
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
@interface SCLyricsFrameProxy : NSObject
@property (nonatomic, weak) SCLyricsCoordinator *owner;
- (void)tick:(CADisplayLink *)link;
@end
#endif
@interface SCLyricsCoordinator ()
@property (nonatomic, strong) SCPlaybackManager *manager;
@property (nonatomic, strong) id<SCLyricsProviding> provider;
@property (nonatomic, strong) SCPlaybackObservation *observation;
@property (nonatomic, strong) SCLyricsRequest *request;
@property (nonatomic, strong, readwrite) SCLyricsModel *document;
@property (nonatomic, strong) SCLyricsTimeline *timeline;
@property (nonatomic, strong) SCPlaybackSnapshot *state;
@property (nonatomic, copy) NSString *trackID;
@property (nonatomic) NSUInteger session, generation;
@property (nonatomic) BOOL active;
@property (nonatomic, readwrite) BOOL loading, mappingAvailable;
@property (nonatomic, readwrite) NSInteger currentIndex;
@property (nonatomic, readwrite) int64_t currentTimeMs;
#if TARGET_OS_IOS
@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic) CFTimeInterval anchor;
- (void)frameTick;
#endif
@end
#if TARGET_OS_IOS
@implementation SCLyricsFrameProxy

- (void)tick:(CADisplayLink *)link {
    if (self.owner)
        [self.owner frameTick];
    else
        [link invalidate];
}

@end
#endif
@implementation SCLyricsCoordinator

#pragma mark - Lifecycle

- (instancetype)initWithManager:(SCPlaybackManager *)manager provider:(id<SCLyricsProviding>)provider {
    if ((self = [super init])) {
        _manager = manager;
        _provider = provider;
        _currentIndex = NSNotFound;
#if TARGET_OS_IOS
        [NSNotificationCenter.defaultCenter addObserver:self
                                               selector:@selector(applicationChanged:)
                                                   name:UIApplicationWillResignActiveNotification
                                                 object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self
                                               selector:@selector(applicationChanged:)
                                                   name:UIApplicationDidBecomeActiveNotification
                                                 object:nil];
#endif
    }
    return self;
}

- (void)dealloc {
    [_request cancel];
    [_observation invalidate];
    [self stopFrames];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

#pragma mark - Public Methods

- (void)start {
    NSAssert(NSThread.isMainThread, @"主线程启动歌词同步");
    if (self.active)
        return;
    self.active = YES;
    __weak typeof(self) weakSelf = self;
    self.observation =
        [[SCPlaybackObservation alloc] initWithManager:self.manager
                                               handler:^(SCPlaybackSnapshot *state, SCPlaybackChanges changes) {
                                                   [weakSelf consume:state];
                                               }];
}

- (void)stop {
    NSAssert(NSThread.isMainThread, @"主线程停止歌词同步");
    self.active = NO;
    self.generation++;
    [self.request cancel];
    self.request = nil;
    [self.observation invalidate];
    self.observation = nil;
    [self stopFrames];
    if (self.loading) {
        self.loading = NO;
        self.trackID = nil;
    }
}

- (void)retry {
    self.trackID = nil;
    [self consume:self.manager.snapshot];
}

- (void)setUserOffsetMs:(int64_t)value {
    _userOffsetMs = MAX(-60000, MIN(60000, value));
    [self.timeline reset];
    if (self.active)
        [self consume:self.manager.snapshot];
}

- (BOOL)seekToLineTimeMs:(int64_t)time {
    SCPlaybackSnapshot *state = self.manager.snapshot;
    if (!self.active || !self.document || !self.mappingAvailable || state.sessionID != self.session ||
        ![state.track.identifier isEqual:self.document.trackID] || !state.hasResource || state.duration <= 0 ||
        state.state == SCPlaybackFailed)
        return NO;
    double target = (double)time / 1000.0 + self.userOffsetMs / 1000.0 - state.lyricsTimeOffset;
    if (!isfinite(target) || target < 0 || target > state.duration)
        return NO;
    [self.manager seekTo:target];
    return YES;
}

#pragma mark - Private Methods

- (void)consume:(SCPlaybackSnapshot *)state {
    if (!self.active)
        return;
    BOOL changedSong = ![self.trackID isEqual:state.track.identifier];
    BOOL changedSession = self.session != state.sessionID;
    self.state = state;
    self.session = state.sessionID;
#if TARGET_OS_IOS
    self.anchor = CACurrentMediaTime();
#endif
    if (changedSong) {
        self.generation++;
        [self.request cancel];
        self.request = nil;
        self.trackID = state.track.identifier;
        self.document = nil;
        self.timeline = nil;
        self.currentIndex = NSNotFound;
        self.currentTimeMs = 0;
        self.loading = state.track != nil;
        [self notifyChanged];
        if (state.track)
            [self requestDocument:state.track];
    } else if (changedSession) {
        [self.timeline reset];
        if (self.loading) {
            self.generation++;
            [self.request cancel];
            [self requestDocument:state.track];
        }
    }
    [self synchronize:state.progress];
    [self updateFrames];
}

- (void)requestDocument:(SCPlaybackTrack *)track {
    NSUInteger generation = self.generation, session = self.session;
    NSString *identifier = track.identifier;
    __weak typeof(self) weakSelf = self;
    self.request =
        [self.provider loadTrack:track
                      completion:^(SCLyricsModel *document) {
                          typeof(self) self = weakSelf;
                          if (!self || !self.active || self.generation != generation || self.session != session ||
                              ![self.trackID isEqual:identifier] || ![document.trackID isEqual:identifier])
                              return;
                          self.document = document;
                          self.loading = NO;
                          self.request = nil;
                          self.timeline = [[SCLyricsTimeline alloc] initWithLines:document.lines];
                          [self synchronize:self.manager.snapshot.progress];
                          [self updateFrames];
                      }];
}

- (void)synchronize:(NSTimeInterval)time {
    int64_t media = 0, offset = 0, duration = SCLyricsUnknownEnd;
    self.mappingAvailable = self.state.lyricsMappingKnown && SCLyricsMilliseconds(time, &media) &&
                            SCLyricsMilliseconds(self.state.lyricsTimeOffset, &offset);
    if (self.state.duration > 0 && SCLyricsMilliseconds(self.state.duration + self.state.lyricsTimeOffset, &duration))
        duration -= self.userOffsetMs;
    long double mapped = (long double)media + offset - self.userOffsetMs;
    self.mappingAvailable = self.mappingAvailable && mapped >= 0 && mapped < INT64_MAX;
    self.currentTimeMs = self.mappingAvailable ? (int64_t)mapped : 0;
    self.currentIndex =
        self.mappingAvailable && self.document.kind == SCLyricsTimed && self.state.state != SCPlaybackEnded
            ? [self.timeline indexAtTimeMs:self.currentTimeMs durationMs:duration]
            : NSNotFound;
    [self notifyChanged];
}

- (void)notifyChanged {
#if TARGET_OS_IOS
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
        return;
#endif
    if (self.changed)
        self.changed(self);
}

- (void)updateFrames {
#if TARGET_OS_IOS
    BOOL run = self.active && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
               self.state.playing && !self.state.seeking && self.state.playbackRate > 0 && self.mappingAvailable &&
               self.document.hasWords && !UIAccessibilityIsReduceMotionEnabled();
    if (run && !self.displayLink) {
        SCLyricsFrameProxy *proxy = [SCLyricsFrameProxy new];
        proxy.owner = self;
        self.displayLink = [CADisplayLink displayLinkWithTarget:proxy selector:@selector(tick:)];
        self.displayLink.preferredFrameRateRange = CAFrameRateRangeMake(15, 30, 30);
        [self.displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else if (!run)
        [self stopFrames];
#endif
}

- (void)stopFrames {
#if TARGET_OS_IOS
    [self.displayLink invalidate];
    self.displayLink = nil;
#endif
}
#if TARGET_OS_IOS
- (void)applicationChanged:(NSNotification *)note {
    if ([note.name isEqual:UIApplicationWillResignActiveNotification])
        [self stopFrames];
    else if (self.active)
        [self consume:self.manager.snapshot];
}

- (void)frameTick {
    if (!self.active || !self.state.playing || self.state.seeking) {
        [self stopFrames];
        return;
    }
    double progress =
        self.state.progress + MIN(0.25, MAX(0, CACurrentMediaTime() - self.anchor)) * self.state.playbackRate;
    if (self.state.duration > 0)
        progress = MIN(progress, self.state.duration);
    [self synchronize:progress];
}
#endif
@end
