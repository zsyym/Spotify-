#import "SCPlaybackManager.h"
#import "SCLibraryStore.h"
#import "SCAVPlayerAudioEngine.h"
#import "SCNeteaseMusicService.h"

NSNotificationName const SCPlaybackDidChangeNotification = @"SCPlaybackDidChangeNotification";

NSNotificationName const SCPlaybackProgressDidChange = @"SCPlaybackProgressDidChange";

@interface SCPlaybackManager () <SCAudioEngineDelegate>
@property (nonatomic, strong) id<SCResourceProviding> resourceProvider;
@property (nonatomic, strong) NSURLSessionTask *resourceTask;
@property (nonatomic) NSUInteger resourceGeneration;
@property (nonatomic) SCAudioQuality requestedQuality;
@property (nonatomic, strong, readwrite) SCPlaybackResource *currentResource;
@property (nonatomic, strong, readwrite) NSError *resourceError;
@property (nonatomic, copy) NSArray<SCPlaybackTrack *> *queue;
@property (nonatomic, copy) NSString *source;
@property (nonatomic, assign) NSUInteger index;
@property (nonatomic) BOOL wantsPlayback, refreshedResource;
@property (nonatomic) SCPlaybackState state;
@property (nonatomic) SCPlaybackIssue issue;
@property (nonatomic) NSUInteger sessionID, version, seekVersion, intentVersion;
@property (nonatomic) BOOL seeking, seekFailed, draining;
@property (nonatomic, strong) NSMutableArray<dispatch_block_t> *events;
@property (nonatomic) NSTimeInterval mediaDuration;
@property (nonatomic, strong) id<SCAudioEngine> engine;
@property (nonatomic, assign) SCPlaybackMode mode;
@property (nonatomic, copy) NSArray<SCPlaybackTrack *> *originalQueue;
@property (nonatomic, copy) NSArray<NSNumber *> *shuffleOrder;
@property (nonatomic, assign) NSTimeInterval progress;
@end

@implementation SCPlaybackManager

#pragma mark - Lifecycle

+ (instancetype)sharedManager {
    static SCPlaybackManager *manager;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        manager = [self new];
    });
    return manager;
}

- (instancetype)init {
    return [self
        initWithResourceProvider:[[SCPlaybackResourceProvider alloc] initWithService:[SCNeteaseMusicService new]]];
}

- (instancetype)initWithResourceProvider:(id<SCResourceProviding>)provider {
    return [self initWithResourceProvider:provider engine:[SCAVPlayerAudioEngine new]];
}

- (instancetype)initWithResourceProvider:(id<SCResourceProviding>)provider engine:(id<SCAudioEngine>)engine {
    if ((self = [super init])) {
        _resourceProvider = provider;
        _events = [NSMutableArray new];
        _engine = engine;
        _engine.delegate = self;
        _queue = @[];
        _source = @"";
        _index = NSNotFound;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(libraryChanged:)
                                                     name:SCLibraryDidChange
                                                   object:SCLibraryStore.sharedStore];
        [self refreshSnapshot];
    }
    return self;
}

#pragma mark - Public Methods

- (void)playQueue:(NSArray<SCTrack *> *)queue atIndex:(NSUInteger)index source:(NSString *)source {
    [self playQueue:queue atIndex:index source:source identifier:nil];
}

- (void)playQueue:(NSArray<SCTrack *> *)queue
          atIndex:(NSUInteger)index
           source:(NSString *)source
       identifier:(NSString *)identifier {
    if (index >= queue.count)
        return;
    NSMutableArray *tracks = [NSMutableArray arrayWithCapacity:queue.count];
    for (SCTrack *track in queue)
        [tracks addObject:[[SCPlaybackTrack alloc] initWithTrack:track]];
    NSString *name = source.copy, *sourceID = identifier.copy;
    [self enqueue:^{
        self->_sourceIdentifier = sourceID;
        self.originalQueue = tracks;
        self.queue = self.originalQueue;
        self.source = name;
        self.index = index;
        if (self.mode == SCPlaybackModeShuffle)
            [self shuffleKeepingCurrentTrack];
        [self beginTrack:self.index];
    }];
}

- (void)beginTrack:(NSUInteger)index {
    if (index >= self.queue.count)
        return;
    self.index = index;
    self.progress = 0;
    self.requestedQuality = SCAudioQualityStandard;
    [self apply:SCSelectTrack];
    [self recordCurrentTrack];
}

- (void)selectQueueIndex:(NSUInteger)index {
    [self enqueue:^{
        [self beginTrack:index];
    }];
}

- (void)resolveCurrentResourceWithQuality:(SCAudioQuality)quality {
    [self enqueue:^{
        if (self.index >= self.queue.count || (self.requestedQuality == quality && self.state == SCPlaybackResolving))
            return;
        self.requestedQuality = quality;
        [self apply:SCResolveAgain];
    }];
}

- (void)play {
    [self enqueue:^{
        [self apply:SCRequestPlay];
    }];
}
- (void)pause {
    [self enqueue:^{
        [self apply:SCRequestPause];
    }];
}
- (void)stop {
    [self enqueue:^{
        [self apply:SCRequestStop];
    }];
}
- (void)replay {
    [self enqueue:^{
        [self beginTrack:self.index];
    }];
}
- (void)retry {
    [self enqueue:^{
        if (self.state == SCPlaybackFailed)
            [self apply:SCRequestPlay];
    }];
}
- (void)togglePlayback {
    [self enqueue:^{
        [self apply:self.wantsPlayback ? SCRequestPause : SCRequestPlay];
    }];
}

- (void)skipBy:(NSInteger)direction {
    [self enqueue:^{
        [self moveBy:direction];
    }];
}

- (void)moveBy:(NSInteger)direction {
    if (!self.queue.count || (direction != 1 && direction != -1))
        return;
    NSInteger next = (NSInteger)self.index + direction, count = self.queue.count;
    if (self.mode == SCPlaybackModeRepeatAll)
        next = (next + count) % count;
    if (next < 0 || next >= count)
        return;
    self.progress = 0;
    self.index = next;
    self.requestedQuality = SCAudioQualityStandard;
    if (self.wantsPlayback || self.state == SCPlaybackEnded)
        [self apply:SCSelectTrack];
    else {
        self.sessionID++;
        [self apply:SCResolveAgain];
    }
    [self recordCurrentTrack];
}

- (void)seekTo:(NSTimeInterval)seconds {
    [self enqueue:^{
        if (!isfinite(seconds) || self.mediaDuration <= 0 ||
            !SCPlaybackReduce(self.state, self.wantsPlayback, SCRequestSeek).accepted)
            return;
        NSUInteger version = ++self.seekVersion;
        NSUInteger attempt = self.resourceGeneration;
        self.seekFailed = NO;
        self.seeking = YES;
        [self publish];
        __weak typeof(self) weakSelf = self;
        [self.engine seekTo:seconds
                 completion:^(BOOL finished) {
                     typeof(self) self = weakSelf;
                     [self enqueue:^{
                         if (attempt != self.resourceGeneration || version != self.seekVersion || !self.seeking)
                             return;
                         self.seeking = NO;
                         self.seekFailed = !finished;
                         [self publish];
                     }];
                 }];
    }];
}

- (void)dealloc {
    [_resourceTask cancel];
    _engine.delegate = nil;
    [_engine stop];
}

- (void)toggleShuffle {
    [self enqueue:^{
        [self changeMode:self.mode == SCPlaybackModeShuffle ? SCPlaybackModeSequential : SCPlaybackModeShuffle];
    }];
}

- (void)cycleRepeatMode {
    [self enqueue:^{
        switch (self.mode) {
            case SCPlaybackModeSequential:
            case SCPlaybackModeShuffle:
                [self changeMode:SCPlaybackModeRepeatAll];
                break;
            case SCPlaybackModeRepeatAll:
                [self changeMode:SCPlaybackModeRepeatOne];
                break;
            case SCPlaybackModeRepeatOne:
                [self changeMode:SCPlaybackModeSequential];
                break;
        }
    }];
}

- (void)toggleFavorite {
    [self enqueue:^{
        NSString *identifier = self.snapshot.track.identifier;
        if (!identifier.length)
            return;
        SCLibraryStore *store = SCLibraryStore.sharedStore;
        [store setSaved:![store containsID:identifier] identifier:identifier];
    }];
}

#pragma mark - Private Methods

- (void)changeMode:(SCPlaybackMode)mode {
    if (self.queue.count && self.mode == SCPlaybackModeShuffle) {
        self.index = self.shuffleOrder[self.index].unsignedIntegerValue;
        self.queue = self.originalQueue;
        self.shuffleOrder = nil;
    }
    self.mode = mode;
    if (self.queue.count && mode == SCPlaybackModeShuffle)
        [self shuffleKeepingCurrentTrack];
    [self publish];
}

- (void)shuffleKeepingCurrentTrack {
    // Keep source indexes so duplicate tracks return to the correct position.
    NSMutableArray<NSNumber *> *order = [NSMutableArray arrayWithObject:@(self.index)];
    for (NSUInteger i = 0; i < self.originalQueue.count; i++) {
        if (i != self.index)
            [order addObject:@(i)];
    }
    for (NSUInteger end = order.count - 1; end > 1; end--) {
        NSUInteger other = 1 + arc4random_uniform((uint32_t)end);
        [order exchangeObjectAtIndex:end withObjectAtIndex:other];
    }
    NSMutableArray *tracks = [NSMutableArray arrayWithCapacity:order.count];
    for (NSNumber *position in order)
        [tracks addObject:self.originalQueue[position.unsignedIntegerValue]];
    self.queue = tracks;
    self.shuffleOrder = order;
    self.index = 0;
}

- (void)libraryChanged:(NSNotification *)notification {
    [self enqueue:^{
        if (self.snapshot.track &&
            self.snapshot.favorite != [SCLibraryStore.sharedStore containsID:self.snapshot.track.identifier])
            [self publish];
    }];
}

- (void)recordCurrentTrack {
    SCPlaybackTrack *track = self.queue[self.index];
    NSMutableArray *ids = [NSMutableArray new];
    if (track.artistIdentifier)
        [ids addObject:track.artistIdentifier];
    if (track.albumIdentifier)
        [ids addObject:track.albumIdentifier];
    else {
        for (SCAlbum *album in SCLocalMusicCatalog.sharedCatalog.albums) {
            BOOL found = NO;
            for (SCTrack *candidate in album.tracks) {
                if ([candidate.identifier isEqual:track.identifier]) {
                    found = YES;
                    break;
                }
            }
            if (found) {
                [ids addObject:album.identifier];
                break;
            }
        }
    }
    [SCLibraryStore.sharedStore recordPlayedIDs:ids];
}

- (void)refreshSnapshot {
    BOOL favorite = self.index < self.queue.count && [SCLibraryStore.sharedStore
                                                         containsID:self.queue[self.index].identifier];
    _snapshot = [[SCPlaybackSnapshot alloc] initWithQueue:self.queue
                                                    index:self.index
                                                   source:self.source
                                                    state:self.state
                                                  session:self.sessionID
                                                  version:++self->_version
                                                    issue:self.seekFailed ? SCPlaybackIssueSeek : self.issue
                                                  seeking:self.seeking
                                                 resource:self.currentResource
                                         sourceIdentifier:self.sourceIdentifier
                                            wantsPlayback:self.wantsPlayback
                                                 duration:self.mediaDuration
                                            statusMessage:[self statusMessage]
                                                 progress:self.progress
                                                     mode:self.mode
                                                 favorite:favorite];
}

- (NSString *)statusMessage {
    if ((self.state == SCPlaybackPreparing || self.state == SCPlaybackResolving) && self.wantsPlayback)
        return @"Preparing audio…";
    if (self.state == SCPlaybackBuffering && self.wantsPlayback)
        return @"Buffering…";
    if (self.seekFailed)
        return @"Could not change playback position";
    switch (self.issue) {
        case SCPlaybackIssueNone:
            return nil;
        case SCPlaybackIssueNetwork:
            return @"Audio connection failed";
        case SCPlaybackIssueTimeout:
            return @"Audio request timed out";
        case SCPlaybackIssueResource:
            return @"Music service could not provide audio";
        case SCPlaybackIssueUnavailable:
            return @"No playable resource for this track";
        case SCPlaybackIssuePermission:
            return @"Playback is not authorized";
        case SCPlaybackIssueAddress:
            return @"Invalid audio address";
        case SCPlaybackIssuePreparing:
            return @"Audio preparation failed";
        case SCPlaybackIssuePlayback:
            return @"Audio playback failed";
        case SCPlaybackIssueAudioSession:
            return @"Audio output could not start";
        case SCPlaybackIssueSeek:
            return @"Could not change playback position";
        case SCPlaybackIssueUnknown:
            return @"Audio unavailable · Tap play to retry";
    }
}

- (SCPlaybackIssue)issueForFailure:(SCPlaybackEvent)event previous:(SCPlaybackState)state {
    for (NSError *error = self.resourceError; error; error = error.userInfo[NSUnderlyingErrorKey]) {
        if ([error.domain isEqual:@"SCAudioSession"])
            return SCPlaybackIssueAudioSession;
        NSInteger status = [error.userInfo[SCResourceServiceStatusKey] integerValue];
        if (status == 401 || status == 403 || [error.userInfo[@"SCPlaybackAccessDenied"] boolValue])
            return SCPlaybackIssuePermission;
        if ([error.domain isEqual:NSURLErrorDomain]) {
            if (error.code == NSURLErrorBadURL || error.code == NSURLErrorUnsupportedURL)
                return SCPlaybackIssueAddress;
            return error.code == NSURLErrorTimedOut ? SCPlaybackIssueTimeout : SCPlaybackIssueNetwork;
        }
        if ([error.domain isEqual:SCResourceErrorDomain]) {
            if (error.code == SCResourceUnavailable)
                return SCPlaybackIssueUnavailable;
            if (error.code == SCResourceInvalidURL)
                return SCPlaybackIssueAddress;
            return SCPlaybackIssueResource;
        }
    }
    if (!self.resourceError)
        return SCPlaybackIssueUnknown;
    if (event == SCResourceFailed)
        return SCPlaybackIssueResource;
    return state == SCPlaybackPreparing ? SCPlaybackIssuePreparing : SCPlaybackIssuePlayback;
}

#pragma mark - Audio Engine Delegate

- (void)session:(NSUInteger)attempt updatedTime:(NSTimeInterval)time duration:(NSTimeInterval)duration {
    [self enqueue:^{
        if (attempt != self.resourceGeneration || self.state < SCPlaybackPreparing ||
            self.state > SCPlaybackBuffering || !isfinite(time) || !isfinite(duration) || time < 0 || duration < 0)
            return;
        double position = duration > 0 ? MIN(time, duration) : time;
        if (self.progress == position && self.mediaDuration == duration)
            return;
        self.progress = position;
        self.mediaDuration = duration;
        [self refreshSnapshot];
        [NSNotificationCenter.defaultCenter postNotificationName:SCPlaybackProgressDidChange object:self];
    }];
}

- (void)session:(NSUInteger)attempt changedState:(SCAudioEngineState)state error:(NSError *)error {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self session:attempt changedState:state error:error];
        });
        return;
    }
    NSUInteger intentVersion = self.intentVersion;
    [self enqueue:^{
        if (attempt != self.resourceGeneration) {
#if DEBUG
            NSLog(@"[Playback] stale engine attempt=%lu current=%lu",
                  (unsigned long)attempt,
                  (unsigned long)self.resourceGeneration);
#endif
            return;
        }
        // 同步通知中排队的用户命令可能已经改变了意图。
        if (state == SCAudioEnginePaused && intentVersion != self.intentVersion)
            return;
        switch (state) {
            case SCAudioEngineIdle:
            case SCAudioEnginePreparing:
                return;
            case SCAudioEngineReady:
                [self apply:SCItemReady];
                break;
            case SCAudioEnginePlaying:
                [self apply:SCItemPlaying];
                break;
            case SCAudioEnginePaused:
                [self apply:SCItemPaused];
                break;
            case SCAudioEngineBuffering:
                [self apply:SCItemWaiting];
                break;
            case SCAudioEngineEnded:
                [self apply:SCItemEnded];
                break;
            case SCAudioEngineFailed: {
                BOOL expired = self.currentResource.reportedExpiry.doubleValue > 0 &&
                               -self.currentResource.obtainedAt.timeIntervalSinceNow >=
                                   self.currentResource.reportedExpiry.doubleValue;
                if (expired && ![error.userInfo[@"SCPlaybackAccessDenied"] boolValue] && !self.refreshedResource &&
                    self.wantsPlayback &&
                    [self.resourceProvider respondsToSelector:@selector(invalidateTrack:quality:)]) {
                    [self apply:SCResourceExpired];
                } else if (SCPlaybackReduce(self.state, self.wantsPlayback, SCItemFailed).accepted) {
                    self.resourceError = error;
                    [self apply:SCItemFailed];
                }
                break;
            }
        }
    }];
}

#pragma mark - Event Processing

- (void)enqueue:(dispatch_block_t)event {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self enqueue:event];
        });
        return;
    }
    [self.events addObject:event];
    if (self.draining)
        return;
    self.draining = YES;
    while (self.events.count) {
        dispatch_block_t next = self.events.firstObject;
        [self.events removeObjectAtIndex:0];
        next();
    }
    self.draining = NO;
}

- (void)apply:(SCPlaybackEvent)event {
    SCPlaybackState before = self.state;
    SCPlaybackTransition result = SCPlaybackReduce(before, self.wantsPlayback, event);
#if DEBUG
    NSLog(@"[Playback] session=%lu attempt=%lu track=%@ event=%lu %lu->%lu intent=%d effect=%lu %@ error=%ld",
          (unsigned long)self.sessionID,
          (unsigned long)self.resourceGeneration,
          self.queue.count ? self.queue[self.index].identifier : @"–",
          (unsigned long)event,
          (unsigned long)before,
          (unsigned long)result.state,
          result.wantsPlayback,
          (unsigned long)result.effect,
          result.accepted ? @"accepted" : @"duplicate or invalid",
          (long)self.resourceError.code);
#endif
    if (!result.accepted)
        return;
    self.issue = result.state == SCPlaybackFailed ? [self issueForFailure:event previous:before] : SCPlaybackIssueNone;
    if (result.state == SCPlaybackEnded)
        self.seeking = NO;
    self.state = result.state;
    if (self.wantsPlayback != result.wantsPlayback)
        self.intentVersion++;
    self.wantsPlayback = result.wantsPlayback;
    switch (result.effect) {
        case SCFetchResource:
        case SCRefreshResource: {
            if (event == SCSelectTrack || event == SCRequestPlay)
                self.sessionID++;
            if (before == SCPlaybackEnded)
                self.progress = 0;
            self.refreshedResource = result.effect == SCRefreshResource;
            ++self.resourceGeneration;
            self.seeking = NO;
            self.seekFailed = NO;
            self.mediaDuration = 0;
            self.resourceError = nil;
            if (self.refreshedResource)
                [self.resourceProvider invalidateTrack:self.currentResource.trackID quality:self.requestedQuality];
            self.currentResource = nil;
            [self.resourceTask cancel];
            self.resourceTask = nil;
            [self.engine stop];
            [self publish];
            [self fetchResource];
            return;
        }
        case SCPrepareItem:
            [self.engine
                   prepareURL:self.currentResource.audioURL
                   trialStart:self.currentResource.trialStart.doubleValue
                durationLimit:self.currentResource.trialEnd.doubleValue - self.currentResource.trialStart.doubleValue
                    startTime:self.progress
                      session:self.resourceGeneration];
            if (self.wantsPlayback)
                [self.engine play];
            break;
        case SCPlayItem:
            [self.engine play];
            break;
        case SCPauseItem:
            [self.engine pause];
            break;
        case SCStopItem:
            self.seeking = NO;
            self.seekFailed = NO;
            [self.resourceTask cancel];
            self.resourceTask = nil;
            [self.engine stop];
            self.currentResource = nil;
            if (event == SCRequestStop) {
                self.resourceGeneration++;
                self.originalQueue = self.queue = @[];
                self.shuffleOrder = nil;
                self.index = NSNotFound;
                self.source = @"";
                self->_sourceIdentifier = nil;
                self.progress = self.mediaDuration = 0;
                self.resourceError = nil;
            }
            break;
        case SCAdvanceQueue:
            self.seeking = NO;
            [self publish];
            if (self.mode == SCPlaybackModeRepeatOne)
                [self beginTrack:self.index];
            else
                [self moveBy:1];
            return;
        case SCNoEffect:
        case SCSeekItem:
            break;
    }
    [self publish];
}

- (void)fetchResource {
    NSUInteger attempt = self.resourceGeneration;
    NSString *trackID = self.queue[self.index].identifier;
    SCAudioQuality quality = self.requestedQuality;
    if (!trackID.length || [trackID hasPrefix:@"local-"]) {
        self.resourceError = [NSError errorWithDomain:SCResourceErrorDomain code:SCResourceUnavailable userInfo:nil];
        [self apply:SCResourceFailed];
        return;
    }
    __weak typeof(self) weakSelf = self;
    self.resourceTask = [self.resourceProvider
        resourceForTrack:trackID
                 quality:quality
              completion:^(SCPlaybackResource *resource, NSError *error) {
                  typeof(self) self = weakSelf;
                  [self enqueue:^{
                      if (attempt != self.resourceGeneration || self.state != SCPlaybackResolving)
                          return;
                      self.resourceTask = nil;
                      if ([error.domain isEqual:NSURLErrorDomain] && error.code == NSURLErrorCancelled) {
                          [self apply:SCRequestStop];
                          return;
                      }
                      if (error || !resource || ![resource.trackID isEqual:trackID] ||
                          quality != resource.requestedQuality) {
                          self.resourceError = error
                                                   ?: [NSError errorWithDomain:SCResourceErrorDomain
                                                                          code:SCResourceUnavailable
                                                                      userInfo:nil];
                          [self apply:SCResourceFailed];
                          return;
                      }
                      self.currentResource = resource;
                      [self apply:SCResourceLoaded];
                  }];
              }];
}

- (void)publish {
    [self refreshSnapshot];
    [[NSNotificationCenter defaultCenter] postNotificationName:SCPlaybackDidChangeNotification object:self];
}

@end
