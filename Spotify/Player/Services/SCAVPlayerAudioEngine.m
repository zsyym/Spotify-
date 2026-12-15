#import "SCAVPlayerAudioEngine.h"
#import <AVFoundation/AVFoundation.h>
#import "SCAudioResourceLoader.h"
#import "SCPlaybackResource.h"

static char SCItemContext, SCPlayerContext;

static double SCSeconds(CMTime time) {
    double seconds = CMTIME_IS_NUMERIC(time) ? CMTimeGetSeconds(time) : 0;
    return isfinite(seconds) ? MAX(0, seconds) : 0;
}

@interface SCAVPlayerAudioEngine ()

@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, strong) SCAudioResourceLoader *audioLoader;
@property (nonatomic, copy) NSURL *directURL;
@property (nonatomic, copy) void (^pendingSeek)(BOOL);
@property (nonatomic, strong) AVPlayerItem *item;
@property (nonatomic, strong) id timeObserver;
@property (nonatomic, strong) NSError *lastSessionError;
@property (nonatomic) NSUInteger session, seekGeneration;
@property (nonatomic) SCAudioEngineState state;
@property (nonatomic) BOOL wantsPlayback, started, seeking, sessionActive;
@property (nonatomic) NSTimeInterval limit, trialStart, mediaOffset, startTime;
@end

@implementation SCAVPlayerAudioEngine

@synthesize delegate = _delegate;

#pragma mark - Lifecycle

- (instancetype)init {
    if ((self = [super init])) {
        _player = [AVPlayer new];
        _player.automaticallyWaitsToMinimizeStalling = YES;
        [_player addObserver:self forKeyPath:@"timeControlStatus" options:0 context:&SCPlayerContext];
    }
    return self;
}

- (void)dealloc {
    [_player removeObserver:self forKeyPath:@"timeControlStatus" context:&SCPlayerContext];
    [self stop];
}

#pragma mark - Public Methods

- (void)resetMediaServices {
    [self stop];
    [self.player removeObserver:self forKeyPath:@"timeControlStatus" context:&SCPlayerContext];
    self.player = [AVPlayer new];
    self.player.automaticallyWaitsToMinimizeStalling = YES;
    [self.player addObserver:self forKeyPath:@"timeControlStatus" options:0 context:&SCPlayerContext];
}

- (void)prepareResource:(SCPlaybackResource *)resource startTime:(NSTimeInterval)start session:(NSUInteger)session {
    NSTimeInterval trialStart = resource.trialStart.doubleValue;
    [self prepareURL:resource.audioURL
           trialStart:trialStart
        durationLimit:resource.trialEnd.doubleValue - trialStart
            startTime:start
              session:session
             resource:resource];
}

- (void)prepareURL:(NSURL *)url
        trialStart:(NSTimeInterval)trialStart
     durationLimit:(NSTimeInterval)limit
         startTime:(NSTimeInterval)start
           session:(NSUInteger)session {
    [self prepareURL:url trialStart:trialStart durationLimit:limit startTime:start session:session resource:nil];
}

- (void)play {
    self.wantsPlayback = YES;
    [self reconcile];
}

- (void)pause {
    self.wantsPlayback = NO;
    self.started = NO;
    [self.player pause];
    [self deactivateSession];
    [self reconcile];
}

- (void)seekTo:(NSTimeInterval)seconds {
    [self seekTo:seconds
        completion:^(__unused BOOL finished){
        }];
}

- (void)seekTo:(NSTimeInterval)seconds completion:(void (^)(BOOL))completion {
    double duration = [self duration];
    if (!isfinite(seconds) || duration <= 0 || self.item.status != AVPlayerItemStatusReadyToPlay) {
        completion(NO);
        return;
    }
    NSUInteger generation = ++self.seekGeneration;
    self.seeking = YES;
    self.pendingSeek = completion;
    // 分片加载时先冻结旧时间线，最新定位完成后由 reconcile 按当前意图恢复。
    if (self.audioLoader && self.started) {
        [self.player pause];
        self.started = NO;
    }
    [self.item cancelPendingSeeks];
    CMTime tolerance = CMTimeMake(1, 20);
    __weak typeof(self) weakSelf = self;
    [self.player seekToTime:CMTimeMakeWithSeconds(self.mediaOffset + MAX(0, MIN(seconds, duration)), 600)
            toleranceBefore:CMTimeMakeWithSeconds(MIN(0.05, MAX(0, seconds)), 600)
             toleranceAfter:tolerance
          completionHandler:^(BOOL finished) {
              dispatch_async(dispatch_get_main_queue(), ^{
                  typeof(self) self = weakSelf;
                  if (!self || generation != self.seekGeneration)
                      return;
                  self.seeking = NO;
                  self.pendingSeek = nil;
                  if (!finished && self.mediaOffset > 0 && SCSeconds(self.player.currentTime) < self.mediaOffset) {
                      [self fail:[NSError errorWithDomain:AVFoundationErrorDomain
                                                     code:AVErrorContentIsNotAuthorized
                                                 userInfo:nil]];
                      return;
                  }
                  if (finished)
                      [self reportTime];
                  completion(finished);
                  [self reconcile];
              });
          }];
}

- (void)stop {
    [self.audioLoader invalidate];
    self.audioLoader = nil;
    self.directURL = nil;
    self.pendingSeek = nil;
    self.seekGeneration++;
    self.session = 0;
    self.seeking = NO;
    self.started = NO;
    self.wantsPlayback = NO;
    if (self.timeObserver) {
        [self.player removeTimeObserver:self.timeObserver];
        self.timeObserver = nil;
    }
    if (self.item) {
        [NSNotificationCenter.defaultCenter removeObserver:self name:nil object:self.item];
        [self.item removeObserver:self forKeyPath:@"status" context:&SCItemContext];
        [self.item cancelPendingSeeks];
    }
    [self.player pause];
    [self.player replaceCurrentItemWithPlayerItem:nil];
    self.item = nil;
    self.state = SCAudioEngineIdle;
    [self deactivateSession];
}

#pragma mark - Private Methods

- (SCAudioResourceLoader *)loaderForURL:(NSURL *)url identity:(NSString *)identity {
    return [[SCAudioResourceLoader alloc] initWithURL:url
                                             identity:identity
                                                store:SCAudioCache.sharedStore
                                        configuration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
}

- (void)prepareURL:(NSURL *)url
        trialStart:(NSTimeInterval)trialStart
     durationLimit:(NSTimeInterval)limit
         startTime:(NSTimeInterval)start
           session:(NSUInteger)session
          resource:(SCPlaybackResource *)resource {
    [self stop];
    if (self.player.status == AVPlayerStatusFailed) {
        [self.player removeObserver:self forKeyPath:@"timeControlStatus" context:&SCPlayerContext];
        self.player = [AVPlayer new];
        [self.player addObserver:self forKeyPath:@"timeControlStatus" options:0 context:&SCPlayerContext];
    }
    self.session = session;
    self.limit = limit;
    self.trialStart = trialStart;
    self.mediaOffset = 0;
    self.startTime = start;
    // The public music endpoint may return HTTP CDN URLs. Require TLS for remote media.
    if ([url.scheme.lowercaseString isEqual:@"http"]) {
        NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        components.scheme = @"https";
        url = components.URL;
    }
    if (!(url.isFileURL || ([url.scheme.lowercaseString isEqual:@"https"] && url.host.length))) {
        [self fail:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadURL userInfo:nil]];
        return;
    }
    NSString *identity = [SCAudioCache identityForResource:resource url:url];
    if (identity) {
        self.directURL = url;
        self.audioLoader = [self loaderForURL:url identity:identity];
    }
    AVURLAsset *asset = self.audioLoader.asset ?: [AVURLAsset URLAssetWithURL:url options:nil];
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
    self.item = item;
    if (limit > 0 && trialStart == 0)
        item.forwardPlaybackEndTime = CMTimeMakeWithSeconds(limit, 600);
    [item addObserver:self forKeyPath:@"status" options:0 context:&SCItemContext];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[
             AVPlayerItemDidPlayToEndTimeNotification,
             AVPlayerItemFailedToPlayToEndTimeNotification,
             AVPlayerItemPlaybackStalledNotification
         ]) {
        [center addObserver:self selector:@selector(itemEvent:) name:name object:item];
    }
    [self.player replaceCurrentItemWithPlayerItem:item];
    __weak typeof(self) weakSelf = self;
    self.timeObserver =
        [self.player addPeriodicTimeObserverForInterval:CMTimeMake(1, 4)
                                                  queue:dispatch_get_main_queue()
                                             usingBlock:^(__unused CMTime time) {
                                                 typeof(self) self = weakSelf;
                                                 if (self.session == session && self.item && !self.seeking)
                                                     [self reportTime];
                                             }];
    [self transition:SCAudioEnginePreparing error:nil];
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context {
    if (context != &SCItemContext && context != &SCPlayerContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (object == self.item || object == self.player)
            [self reconcile];
    });
}

- (void)itemEvent:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (note.object != self.item || self.state == SCAudioEngineEnded || self.state == SCAudioEngineFailed)
            return;
        if ([note.name isEqual:AVPlayerItemFailedToPlayToEndTimeNotification]) {
            [self fail:note.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey] ?: self.item.error];
        } else if ([note.name isEqual:AVPlayerItemDidPlayToEndTimeNotification]) {
            [self reportTime];
            if (note.object != self.item)
                return;
            [self deactivateSession];
            [self transition:SCAudioEngineEnded error:nil];
        } else {
            [self reconcile];
        }
    });
}

- (NSTimeInterval)duration {
    double media = MAX(0, SCSeconds(self.item.duration) - self.mediaOffset);
    return self.limit > 0 && media > 0 ? MIN(media, self.limit) : media;
}

- (void)reportTime {
    double duration = [self duration];
    CMTime current = self.player.currentTime;
    if (!CMTIME_IS_NUMERIC(current) || !isfinite(CMTimeGetSeconds(current)))
        return;
    double position = MAX(0, CMTimeGetSeconds(current) - self.mediaOffset);
    if (self.item.status == AVPlayerItemStatusReadyToPlay && (self.trialStart <= 0 || self.limit > 0) &&
        [self.delegate respondsToSelector:@selector(session:updatedLyricsOffset:rate:)]) {
        // prepare 已验证完整文件/试听片段；统一局部媒体时间对应完整歌曲的起点。
        [self.delegate session:self.session
            updatedLyricsOffset:(self.limit > 0 ? self.trialStart : 0)
                           rate:self.player.rate];
    }

    if ([self.delegate respondsToSelector:@selector(session:updatedBuffer:)]) {
        double end = position;
        // 只合并与当前位置相接的已加载区间；试听偏移转换为播放器局部时间。
        for (NSValue *value in self.item.loadedTimeRanges) {
            CMTimeRange range = value.CMTimeRangeValue;
            double begin = SCSeconds(range.start) - self.mediaOffset;
            double finish = SCSeconds(CMTimeRangeGetEnd(range)) - self.mediaOffset;
            if (begin <= end + 0.1 && finish >= position)
                end = MAX(end, finish);
        }
        [self.delegate session:self.session updatedBuffer:MAX(0, duration > 0 ? MIN(end, duration) : end)];
    }
    [self.delegate session:self.session
               updatedTime:duration > 0 ? MIN(position, duration) : position
                  duration:duration];
}

- (void)transition:(SCAudioEngineState)state error:(NSError *)error {
    if (state == self.state)
        return;
    self.state = state;
    [self.delegate session:self.session changedState:state error:error];
}

- (void)fail:(NSError *)error {
    // 自定义加载失败时仅回退一次。直连不会重新安装加载器。
    if (self.audioLoader && ![error.domain isEqual:@"SCAudioSession"]) {
        NSError *loadingError = self.audioLoader.loadingError;
        if (loadingError.code == NSURLErrorUserAuthenticationRequired) {
            error = loadingError;
        } else if (!([error.domain isEqual:AVFoundationErrorDomain] && error.code == AVErrorContentIsNotAuthorized)) {
            BOOL playing = self.wantsPlayback;
            NSTimeInterval position = MAX(self.startTime, SCSeconds(self.player.currentTime));
            void (^seek)(BOOL) = self.pendingSeek;
            NSUInteger session = self.session;
            [self prepareURL:self.directURL trialStart:0 durationLimit:0 startTime:position session:session];
            if (playing && self.session == session)
                [self play];
            if (seek)
                seek(NO);
            return;
        }
        [self.audioLoader invalidate];
        self.audioLoader = nil;
    }
    [self.player pause];
    [self deactivateSession];
    NSError *cause = error ?: [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorUnknown userInfo:nil];
    NSString *message = @"Audio playback failed";
    if ([cause.domain isEqual:AVFoundationErrorDomain]) {
        switch (cause.code) {
            case AVErrorFileFormatNotRecognized:
            case AVErrorDecoderNotFound:
                message = @"Unsupported audio format";
                break;
            case AVErrorContentIsNotAuthorized:
                message = @"Playback is unavailable for this resource";
                break;
            default:
                break;
        }
    }
    [self transition:SCAudioEngineFailed
               error:[NSError errorWithDomain:@"SCAudioEngine"
                                         code:cause.code
                                     userInfo:@{
                                         NSLocalizedDescriptionKey : message,
                                         NSUnderlyingErrorKey : cause,
                                         @"SCPlaybackRefreshRequired" :
                                             @([cause.domain isEqual:NSURLErrorDomain] &&
                                               cause.code == NSURLErrorUserAuthenticationRequired),
                                         @"SCPlaybackAccessDenied" : @([cause.domain isEqual:AVFoundationErrorDomain] &&
                                                                       cause.code == AVErrorContentIsNotAuthorized)
                                     }]];
}

- (void)deactivateSession {
#if TARGET_OS_IOS
    if (self.sessionActive) {
        NSError *error = nil;
        [AVAudioSession.sharedInstance setActive:NO
                                     withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation
                                           error:&error];
        self.lastSessionError = error;
        if (error)
            NSLog(@"[AudioSession] 停用失败：%@", error.localizedDescription);
        self.sessionActive = NO;
    }
#endif
}

- (void)reconcile {
    if (!self.item || self.state == SCAudioEngineFailed || self.state == SCAudioEngineEnded)
        return;
    if (self.item.status == AVPlayerItemStatusFailed || self.player.status == AVPlayerStatusFailed) {
        [self fail:self.item.error ?: self.player.error];
        return;
    }
    if (self.item.status != AVPlayerItemStatusReadyToPlay)
        return;
    if (self.state == SCAudioEnginePreparing) {
        if (self.trialStart > 0) {
            double media = SCSeconds(self.item.duration);
            if (media >= self.trialStart + self.limit) {
                self.mediaOffset = self.trialStart;
            } else if (media <= 0 || media > self.limit) {
                [self fail:[NSError errorWithDomain:AVFoundationErrorDomain
                                               code:AVErrorContentIsNotAuthorized
                                           userInfo:nil]];
                return;
            }
            self.item.reversePlaybackEndTime = CMTimeMakeWithSeconds(self.mediaOffset, 600);
            self.item.forwardPlaybackEndTime = CMTimeMakeWithSeconds(self.mediaOffset + self.limit, 600);
        }
        AVPlayerItem *preparingItem = self.item;
        [self reportTime];
        if (preparingItem != self.item)
            return;
        [self transition:SCAudioEngineReady error:nil];
        if (preparingItem != self.item)
            return;
        if ((self.startTime > 0 || self.mediaOffset > 0) && [self duration] > 0) {
            double start = self.startTime;
            self.startTime = 0;
            [self seekTo:start];
            return;
        }
    }
    if (self.seeking)
        return;
    if (!self.wantsPlayback) {
        [self transition:SCAudioEnginePaused error:nil];
        return;
    }
    if (!self.started) {
#if TARGET_OS_IOS
        NSError *error = nil;
        AVAudioSession *audio = AVAudioSession.sharedInstance;
        if (!self.sessionActive && (![audio setCategory:AVAudioSessionCategoryPlayback
                                                   mode:AVAudioSessionModeDefault
                                                options:0
                                                  error:&error] ||
                                    ![audio setActive:YES error:&error])) {
            [self fail:[NSError errorWithDomain:@"SCAudioSession"
                                           code:error.code
                                       userInfo:error ? @{NSUnderlyingErrorKey : error} : nil]];
            return;
        }
        self.sessionActive = YES;
#endif
        self.started = YES;
        [self.player play];
    }
    switch (self.player.timeControlStatus) {
        case AVPlayerTimeControlStatusPlaying:
            [self transition:SCAudioEnginePlaying error:nil];
            break;
        case AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate:
            [self transition:SCAudioEngineBuffering error:nil];
            break;
        case AVPlayerTimeControlStatusPaused:
            if (self.state == SCAudioEnginePlaying &&
                [self duration] + self.mediaOffset > SCSeconds(self.player.currentTime) + 0.05) {
                self.started = NO;
                self.wantsPlayback = NO;
                [self transition:SCAudioEnginePaused error:nil];
            }
            break;
    }
}

@end
