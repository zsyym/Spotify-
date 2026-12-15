#import "SCPlaybackManager.h"
#import "SCLibraryStore.h"
#import "SCAVPlayerAudioEngine.h"
#import "SCNeteaseMusicService.h"
#import "SCPlaybackQueueStore.h"
#import "SCMusicResponseMapper.h"
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#endif

NSNotificationName const SCPlaybackDidChangeNotification = @"SCPlaybackDidChangeNotification";

NSNotificationName const SCPlaybackProgressDidChange = @"SCPlaybackProgressDidChange";

@interface SCPlaybackSnapshot (SCBufferConstruction)
- (void)setBufferedTime:(NSTimeInterval)value;
- (void)setLyricsMappingKnown:(BOOL)value;
- (void)setLyricsTimeOffset:(NSTimeInterval)value;
- (void)setPlaybackRate:(double)value;
@end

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
@property (nonatomic) BOOL systemInterrupted, interruptionWanted;
@property (nonatomic) NSUInteger interruptionSession, interruptionIntent;
@property (nonatomic) BOOL seeking, seekFailed, draining;
@property (nonatomic, strong) NSMutableArray<dispatch_block_t> *events;
@property (nonatomic) NSTimeInterval mediaDuration, bufferedTime, lyricsTimeOffset;
@property (nonatomic) BOOL lyricsMappingKnown;
@property (nonatomic) double playbackRate;
@property (nonatomic, strong) id<SCAudioEngine> engine;
@property (nonatomic, assign) SCPlaybackMode mode;
@property (nonatomic, strong) SCPlaybackQueueManager *queueManager;
@property (nonatomic, strong) SCPlaybackQueueStore *queueStore;
@property (nonatomic) NSTimeInterval lastSavedProgress;
@property (nonatomic) BOOL restoredQueue;
@property (nonatomic) NSUInteger recordedSessionID;
@property (nonatomic, assign) NSTimeInterval listeningAnchor;
@property (nonatomic) NSUInteger persistedQueueVersion;
@property (nonatomic, copy) NSDictionary *cachedQueueState;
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
    self = [self
        initWithResourceProvider:[[SCPlaybackResourceProvider alloc] initWithService:[SCNeteaseMusicService new]]];
    if (self)
        [self configurePersistence];
    return self;
}

- (instancetype)initWithResourceProvider:(id<SCResourceProviding>)provider {
    return [self initWithResourceProvider:provider engine:[SCAVPlayerAudioEngine new]];
}

- (instancetype)initWithResourceProvider:(id<SCResourceProviding>)provider engine:(id<SCAudioEngine>)engine {
    return [self initWithResourceProvider:provider engine:engine queueStore:nil];
}

- (instancetype)initWithResourceProvider:(id<SCResourceProviding>)provider
                                  engine:(id<SCAudioEngine>)engine
                              queueStore:(SCPlaybackQueueStore *)queueStore {
    if ((self = [super init])) {
        _resourceProvider = provider;
        _requestedQuality = SCAudioQualityStandard;
        _events = [NSMutableArray new];
        _engine = engine;
        _engine.delegate = self;
        _queue = @[];
        _queueManager = [SCPlaybackQueueManager new];
        _source = @"";
        _index = NSNotFound;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(libraryChanged:)
                                                     name:SCLibraryDidChange
                                                   object:SCLibraryStore.sharedStore];
        [self refreshSnapshot];
        if (queueStore)
            [self restoreFromQueueStore:queueStore];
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
        [self.queueManager replaceTracks:tracks index:index];
        self.source = name;
        [self synchronizeQueue];
        [self beginTrack:self.index];
    }];
}

- (void)beginTrack:(NSUInteger)index {
    if (index >= self.queue.count)
        return;
    self.index = index;
    self.bufferedTime = 0;
    self.progress = 0;
    self.requestedQuality = SCAudioQualityStandard;
    [self apply:SCSelectTrack];
}

- (SCPlaybackQueueSnapshot *)queueSnapshot {
    return self.queueManager.snapshot;
}

- (void)selectQueueIndex:(NSUInteger)index {
    if (index < self.queueSnapshot.orderedItems.count)
        [self selectQueueItemID:self.queueSnapshot.orderedItems[index].queueItemID];
}

- (void)selectQueueItemID:(NSString *)identifier {
    [self enqueue:^{
        if (![self.queueManager selectItemID:identifier])
            return;
        [self synchronizeQueue];
        [self beginTrack:self.index];
    }];
}

- (void)addTrack:(SCTrack *)track playNext:(BOOL)playNext {
    SCPlaybackTrack *value = [[SCPlaybackTrack alloc] initWithTrack:track];
    [self enqueue:^{
        [self.queueManager appendTrack:value playNext:playNext];
        [self synchronizeQueue];
        if (self.state == SCPlaybackIdle && self.queueSnapshot.currentItem) {
            self.state = SCPlaybackPaused;
            self.restoredQueue = YES;
        }
        [self publish];
    }];
}

- (void)removeQueueItemID:(NSString *)identifier {
    [self enqueue:^{
        [self.queueManager removeItemID:identifier];
        [self synchronizeQueue];
        [self publish];
    }];
}

- (void)moveQueueItemID:(NSString *)identifier beforeItemID:(NSString *)target {
    [self enqueue:^{
        [self.queueManager moveUpcomingItemID:identifier beforeItemID:target];
        [self synchronizeQueue];
        [self publish];
    }];
}

- (void)clearUpcomingQueue {
    [self enqueue:^{
        [self.queueManager clearUpcoming];
        [self synchronizeQueue];
        [self publish];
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

- (void)switchQueueToAccount:(NSString *)identifier {
    [self enqueue:^{
        SCPlaybackQueueStore *previous = self.queueStore;
        [previous flushWithCompletion:^{
        }];
        self.queueStore = nil;
        [self apply:SCRequestStop];
        self.cachedQueueState = nil;
        self.queueManager = [SCPlaybackQueueManager new];
        [self synchronizeQueue];
        self.restoredQueue = NO;
        [self publish];
        NSString *name = identifier.length ? [NSString stringWithFormat:@"playback-queue-%@.json", identifier]
                                           : @"playback-queue.json";
        [self loadQueueFile:name];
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
    if (direction != 1 && direction != -1)
        return;
    if (direction == -1 && self.progress > 3 && self.currentResource) {
        [self seekTo:0];
        return;
    }
    SCPlaybackQueueItem *item =
        direction == 1 ? [self.queueManager advanceNaturally:NO] : [self.queueManager previousItem];
    if (!item)
        return;
    [self startQueueSelection];
}

- (void)startQueueSelection {
    [SCLibraryStore.sharedStore finishListening];
    [self synchronizeQueue];
    self.progress = 0;
    self.requestedQuality = SCAudioQualityStandard;
    if (self.wantsPlayback || self.state == SCPlaybackEnded)
        [self apply:SCSelectTrack];
    else {
        self.sessionID++;
        [self apply:SCResolveAgain];
    }
}

- (void)seekTo:(NSTimeInterval)seconds {
    [self enqueue:^{
        if (!isfinite(seconds) || self.mediaDuration <= 0 ||
            !SCPlaybackReduce(self.state, self.wantsPlayback, SCRequestSeek).accepted)
            return;
        self.listeningAnchor = 0;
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
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)beginSystemInterruption {
    [self enqueue:^{
        if (self.systemInterrupted)
            return;
        self.systemInterrupted = YES;
        self.interruptionWanted = self.wantsPlayback;
        self.interruptionSession = self.sessionID;
        [self apply:SCRequestPause];
        self.interruptionIntent = self.intentVersion;
    }];
}

- (void)endSystemInterruptionShouldResume:(BOOL)resume {
    [self enqueue:^{
        if (!self.systemInterrupted)
            return;
        BOOL allowed = resume && self.interruptionWanted && self.sessionID == self.interruptionSession &&
                       self.intentVersion == self.interruptionIntent;
        self.systemInterrupted = NO;
        if (allowed)
            [self apply:SCRequestPlay];
        else
            [self apply:SCRequestPause];
    }];
}

- (void)resetSystemMediaServices {
    [self enqueue:^{
        self.systemInterrupted = NO;
        [self apply:SCRequestPause];
        self.resourceGeneration++;
        self.seekVersion++;
        [self.resourceTask cancel];
        self.resourceTask = nil;
        [self.engine stop];
        if ([self.engine respondsToSelector:@selector(resetMediaServices)])
            [self.engine resetMediaServices];
        self.currentResource = nil;
        self.seeking = NO;
        self.lyricsMappingKnown = NO;
        self.playbackRate = 0;
        self.restoredQueue = self.queue.count > 0;
        self.state = self.restoredQueue ? SCPlaybackPaused : SCPlaybackIdle;
        self.resourceError =
            [NSError errorWithDomain:@"SCSystemMedia"
                                code:1
                            userInfo:@{NSLocalizedDescriptionKey : @"系统媒体服务已重置，请点击播放重试"}];
        [self publish];
    }];
}

- (void)setSystemShuffleEnabled:(BOOL)enabled {
    [self enqueue:^{
        [self.queueManager setShuffleEnabled:enabled];
        [self synchronizeQueue];
        [self publish];
    }];
}

- (void)setSystemRepeatMode:(NSUInteger)mode {
    if (mode > SCRepeatModeOne)
        return;
    [self enqueue:^{
        [self.queueManager setRepeatMode:mode];
        [self synchronizeQueue];
        [self publish];
    }];
}

- (void)toggleShuffle {
    [self enqueue:^{
        [self.queueManager setShuffleEnabled:!self.queueSnapshot.shuffleEnabled];
        [self synchronizeQueue];
        [self publish];
    }];
}

- (void)cycleRepeatMode {
    [self enqueue:^{
        [self.queueManager setRepeatMode:(self.queueSnapshot.repeatMode + 1) % 3];
        [self synchronizeQueue];
        [self publish];
    }];
}

- (void)toggleFavorite {
    [self enqueue:^{
        NSString *identifier = self.snapshot.track.identifier;
        if (!identifier.length)
            return;
        SCLibraryStore *store = SCLibraryStore.sharedStore;
        [store setSaved:![store containsKind:@"track" identifier:identifier] item:[self currentLibraryTrack]];
    }];
}

#pragma mark - Private Methods

- (void)synchronizeQueue {
    SCPlaybackQueueSnapshot *snapshot = self.queueSnapshot;
    NSMutableArray *tracks = [NSMutableArray new];
    NSUInteger index = NSNotFound;
    for (SCPlaybackQueueItem *item in snapshot.orderedItems) {
        if ([item.queueItemID isEqual:snapshot.currentItem.queueItemID])
            index = tracks.count;
        [tracks addObject:item.track];
    }
    // 优先条目不属于普通循环；兼容旧播放快照仍需包含当前歌曲。
    if (snapshot.currentItem && index == NSNotFound) {
        index = tracks.count;
        [tracks addObject:snapshot.currentItem.track];
    }
    self.queue = tracks.copy;
    self.index = index;
    self.mode = snapshot.repeatMode == SCRepeatModeOne   ? SCPlaybackModeRepeatOne
                : snapshot.repeatMode == SCRepeatModeAll ? SCPlaybackModeRepeatAll
                : snapshot.shuffleEnabled                ? SCPlaybackModeShuffle
                                                         : SCPlaybackModeSequential;
}

- (void)loadQueueFile:(NSString *)name {
    NSURL *directory = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                            inDomains:NSUserDomainMask]
                           .firstObject;
    self.queueStore = [[SCPlaybackQueueStore alloc]
        initWithURL:[[directory URLByAppendingPathComponent:@"Spotify"] URLByAppendingPathComponent:name]];
    [self restoreFromQueueStore:self.queueStore];
}

- (void)configurePersistence {
    [self loadQueueFile:@"playback-queue.json"];
#if TARGET_OS_IOS
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(saveQueueImmediately)
                                               name:UIApplicationDidEnterBackgroundNotification
                                             object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(saveQueueImmediately)
                                               name:UIApplicationWillTerminateNotification
                                             object:nil];
#endif
}

- (void)restoreFromQueueStore:(SCPlaybackQueueStore *)queueStore {
    self.queueStore = queueStore;
    NSUInteger version = self.queueSnapshot.version;
    __weak typeof(self) weakSelf = self;
    [self.queueStore loadWithCompletion:^(NSDictionary *saved) {
        [weakSelf enqueue:^{
            typeof(self) self = weakSelf;
            NSDictionary *queueState = saved[@"queue"];
            if (![queueState isKindOfClass:NSDictionary.class] || ![queueState[@"items"] isKindOfClass:NSArray.class])
                return;
            for (id row in queueState[@"items"]) {
                if (![row isKindOfClass:NSDictionary.class] || ![row[@"track"] isKindOfClass:NSDictionary.class] ||
                    ![row[@"track"][@"identifier"] isKindOfClass:NSString.class] ||
                    !SCValidIdentifier(row[@"track"][@"identifier"]))
                    return;
            }
            if (!self || self.queueStore != queueStore || self.queueSnapshot.version != version ||
                ![self.queueManager restoreState:queueState])
                return;
            [self synchronizeQueue];
            NSNumber *progress = saved[@"progress"];
            self.progress = [progress isKindOfClass:NSNumber.class] && isfinite(progress.doubleValue)
                                ? MAX(0, progress.doubleValue)
                                : 0;
            self.source = [saved[@"source"] isKindOfClass:NSString.class] ? saved[@"source"] : @"";
            self->_sourceIdentifier =
                [saved[@"sourceID"] isKindOfClass:NSString.class] ? [saved[@"sourceID"] copy] : nil;
            NSNumber *quality = saved[@"quality"];
            if ([quality isKindOfClass:NSNumber.class] && SCQualityParameter(quality.unsignedIntegerValue))
                self.requestedQuality = quality.unsignedIntegerValue;
            self.restoredQueue = self.queue.count > 0;
            self.state = self.restoredQueue ? SCPlaybackPaused : SCPlaybackIdle;
            [self publish];
        }];
    }];
}

- (void)saveQueueImmediately {
    [self saveQueue];
#if TARGET_OS_IOS
    __block UIBackgroundTaskIdentifier task =
        [UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:nil];
    [self.queueStore flushWithCompletion:^{
        if (task != UIBackgroundTaskInvalid)
            [UIApplication.sharedApplication endBackgroundTask:task];
    }];
#else
    [self.queueStore flushWithCompletion:^{
    }];
#endif
}

- (void)saveQueue {
    if (!self.queueStore)
        return;
    self.lastSavedProgress = self.progress;
    if (self.persistedQueueVersion != self.queueSnapshot.version || !self.cachedQueueState) {
        self.cachedQueueState = [self.queueManager persistentState];
        self.persistedQueueVersion = self.queueSnapshot.version;
    }
    [self.queueStore saveState:@{
        @"queue" : self.cachedQueueState,
        @"progress" : @(self.progress),
        @"source" : self.source ?: @"",
        @"sourceID" : self.sourceIdentifier ?: @"",
        @"quality" : @(self.requestedQuality),
        @"savedAt" : @(NSDate.date.timeIntervalSince1970)
    }];
}

- (void)libraryChanged:(NSNotification *)notification {
    [self enqueue:^{
        if (self.snapshot.track &&
            self.snapshot.favorite != [SCLibraryStore.sharedStore containsKind:@"track"
                                                                    identifier:self.snapshot.track.identifier])
            [self publish];
    }];
}

- (SCTrack *)currentLibraryTrack {
    if (self.index >= self.queue.count)
        return nil;
    SCPlaybackTrack *value = self.queue[self.index];
    SCTrack *track = [SCTrack new];
    track.identifier = value.identifier;
    track.title = value.title;
    track.subtitle = value.subtitle;
    track.artworkURL = value.artworkURL;
    track.duration = value.duration > 0 ? value.duration : self.mediaDuration;
    track.albumIdentifier = value.albumIdentifier;
    if (value.artistIdentifier.length) {
        SCArtist *artist = [SCArtist new];
        artist.identifier = value.artistIdentifier;
        artist.name = value.artistName ?: @"";
        track.artist = artist;
    }
    if (value.albumIdentifier.length) {
        SCAlbum *album = [SCAlbum new];
        album.identifier = value.albumIdentifier;
        album.title = value.albumTitle ?: @"";
        album.artworkURL = value.artworkURL;
        // 歌曲表演者不一定是专辑署名歌手；缺少专辑署名时保持缺失，不猜测。
        track.album = album;
    }
    return track;
}

- (void)recordCurrentTrack {
    SCTrack *track = [self currentLibraryTrack];
    if (!track)
        return;
    [SCLibraryStore.sharedStore beginListeningToTrack:track];
    if (track.artist.name.length)
        [SCLibraryStore.sharedStore recordPlayedItem:track.artist];
    if (track.album.title.length)
        [SCLibraryStore.sharedStore recordPlayedItem:track.album];
}

- (void)refreshSnapshot {
    BOOL favorite = self.index < self.queue.count && [SCLibraryStore.sharedStore
                                                         containsKind:@"track"
                                                           identifier:self.queue[self.index].identifier];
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
                                                 favorite:favorite
                                            queueSnapshot:self.queueSnapshot];
    [_snapshot setBufferedTime:self.bufferedTime];
    [_snapshot setLyricsMappingKnown:self.lyricsMappingKnown];
    [_snapshot setLyricsTimeOffset:self.lyricsTimeOffset];
    [_snapshot setPlaybackRate:self.playbackRate];
}

- (NSString *)statusMessage {
    if ([self.resourceError.domain isEqual:@"SCSystemMedia"])
        return self.resourceError.localizedDescription;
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

- (void)session:(NSUInteger)attempt updatedLyricsOffset:(NSTimeInterval)offset rate:(double)rate {
    [self enqueue:^{
        if (attempt != self.resourceGeneration || self.state < SCPlaybackPreparing ||
            self.state > SCPlaybackBuffering || !isfinite(offset) || offset < 0 || offset > 604800 || !isfinite(rate) ||
            rate < 0 || rate > 16)
            return;
        if (self.lyricsMappingKnown && self.lyricsTimeOffset == offset && self.playbackRate == rate)
            return;
        self.lyricsMappingKnown = YES;
        self.lyricsTimeOffset = offset;
        self.playbackRate = rate;
        [self refreshSnapshot];
        [NSNotificationCenter.defaultCenter postNotificationName:SCPlaybackProgressDidChange object:self];
    }];
}

- (void)session:(NSUInteger)attempt updatedBuffer:(NSTimeInterval)end {
    [self enqueue:^{
        if (attempt != self.resourceGeneration || !isfinite(end) || end < 0 || self.state < SCPlaybackPreparing ||
            self.state > SCPlaybackBuffering)
            return;
        NSTimeInterval value = self.mediaDuration > 0 ? MIN(end, self.mediaDuration) : end;
        if (self.bufferedTime == value)
            return;
        self.bufferedTime = value;
        [self refreshSnapshot];
        [NSNotificationCenter.defaultCenter postNotificationName:SCPlaybackProgressDidChange object:self];
    }];
}

- (void)session:(NSUInteger)attempt updatedTime:(NSTimeInterval)time duration:(NSTimeInterval)duration {
    [self enqueue:^{
        if (attempt != self.resourceGeneration || self.state < SCPlaybackPreparing ||
            self.state > SCPlaybackBuffering || !isfinite(time) || !isfinite(duration) || time < 0 || duration < 0)
            return;
        double position = duration > 0 ? MIN(time, duration) : time;
        if (self.state == SCPlaybackPlaying && self.wantsPlayback && !self.seeking) {
            NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
            if (self.listeningAnchor > 0)
                [SCLibraryStore.sharedStore
                    accumulateListeningTime:MIN(now - self.listeningAnchor, position - self.progress)];
            self.listeningAnchor = now;
        }
        if (self.progress == position && self.mediaDuration == duration)
            return;
        self.progress = position;
        self.mediaDuration = duration;
        if (fabs(self.progress - self.lastSavedProgress) >= 10)
            [self saveQueue];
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
                if ((expired || [error.userInfo[@"SCPlaybackRefreshRequired"] boolValue]) &&
                    ![error.userInfo[@"SCPlaybackAccessDenied"] boolValue] && !self.refreshedResource &&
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
    if (self.systemInterrupted && event == SCRequestPause)
        self.intentVersion++;
    if (self.systemInterrupted && event == SCRequestPlay)
        return;
    // 恢复时只有队列元数据，首次用户播放必须解析资源，不能直接 play 空引擎。
    if (self.restoredQueue && (event == SCRequestPlay || event == SCResolveAgain)) {
        if (event == SCRequestPlay)
            event = SCSelectTrack;
        self.restoredQueue = NO;
    }
    if (event == SCSelectTrack || event == SCRequestStop)
        self.restoredQueue = NO;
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
    if (event == SCSelectTrack || event == SCRequestStop || result.state == SCPlaybackEnded ||
        result.state == SCPlaybackFailed)
        [SCLibraryStore.sharedStore finishListening];
    if (result.state != SCPlaybackPlaying || !result.wantsPlayback)
        self.listeningAnchor = 0;
    else if (before != SCPlaybackPlaying || !self.wantsPlayback)
        self.listeningAnchor = NSProcessInfo.processInfo.systemUptime;
    self.issue = result.state == SCPlaybackFailed ? [self issueForFailure:event previous:before] : SCPlaybackIssueNone;
    if (result.state == SCPlaybackEnded)
        self.seeking = NO;
    self.state = result.state;
    if (self.wantsPlayback != result.wantsPlayback)
        self.intentVersion++;
    self.wantsPlayback = result.wantsPlayback;
    if (self.state == SCPlaybackPlaying && self.wantsPlayback && self.recordedSessionID != self.sessionID) {
        self.recordedSessionID = self.sessionID;
        [self recordCurrentTrack];
    }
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
            self.bufferedTime = 0;
            self.lyricsMappingKnown = NO;
            self.lyricsTimeOffset = self.playbackRate = 0;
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
            if ([self.engine respondsToSelector:@selector(prepareResource:startTime:session:)]) {
                [self.engine prepareResource:self.currentResource
                                   startTime:self.progress
                                     session:self.resourceGeneration];
            } else {
                [self.engine prepareURL:self.currentResource.audioURL
                             trialStart:self.currentResource.trialStart.doubleValue
                          durationLimit:self.currentResource.trialEnd.doubleValue -
                                        self.currentResource.trialStart.doubleValue
                              startTime:self.progress
                                session:self.resourceGeneration];
            }
            if (self.wantsPlayback && !self.systemInterrupted)
                [self.engine play];
            break;
        case SCPlayItem:
            if (!self.systemInterrupted)
                [self.engine play];
            break;
        case SCPauseItem:
            [self.engine pause];
            break;
        case SCStopItem:
            self.bufferedTime = 0;
            self.lyricsMappingKnown = NO;
            self.lyricsTimeOffset = self.playbackRate = 0;
            self.seeking = NO;
            self.seekFailed = NO;
            [self.resourceTask cancel];
            self.resourceTask = nil;
            [self.engine stop];
            self.currentResource = nil;
            if (event == SCRequestStop) {
                self.resourceGeneration++;
                [self.queueManager replaceTracks:@[] index:NSNotFound];
                [self synchronizeQueue];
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
            if ([self.queueManager advanceNaturally:YES])
                [self startQueueSelection];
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
    [self saveQueue];
    [self refreshSnapshot];
    [[NSNotificationCenter defaultCenter] postNotificationName:SCPlaybackDidChangeNotification object:self];
}

@end

@interface SCPlaybackObservation ()
@property (nonatomic, copy) void (^handler)(SCPlaybackSnapshot *, SCPlaybackChanges);
@property (nonatomic, strong) SCPlaybackSnapshot *previous;
@property (nonatomic, strong) NSMutableArray *tokens;
@end

@implementation SCPlaybackObservation

- (instancetype)initWithManager:(SCPlaybackManager *)manager
                        handler:(void (^)(SCPlaybackSnapshot *, SCPlaybackChanges))handler {
    NSAssert(NSThread.isMainThread, @"主线程订阅播放快照");
    if ((self = [super init])) {
        _handler = [handler copy];
        _tokens = [NSMutableArray new];
        __weak typeof(self) weakSelf = self;
        for (NSString *name in @[ SCPlaybackDidChangeNotification, SCPlaybackProgressDidChange ]) {
            id token = [NSNotificationCenter.defaultCenter
                addObserverForName:name
                            object:manager
                             queue:nil
                        usingBlock:^(NSNotification *note) {
                            [weakSelf deliver:[(SCPlaybackManager *)note.object snapshot]];
                        }];
            [_tokens addObject:token];
        }
#if TARGET_OS_IOS
        id foreground = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                                                                        object:nil
                                                                         queue:NSOperationQueue.mainQueue
                                                                    usingBlock:^(NSNotification *note) {
                                                                        weakSelf.previous = nil;
                                                                        [weakSelf deliver:manager.snapshot];
                                                                    }];
        [_tokens addObject:foreground];
#endif
        [self deliver:manager.snapshot];
    }
    return self;
}

- (void)deliver:(SCPlaybackSnapshot *)state {
    NSAssert(NSThread.isMainThread, @"主线程交付播放快照");
#if TARGET_OS_IOS
    if (!self.deliversInBackground && UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
        return;
#endif
    if (!self.handler || (self.previous && state.version <= self.previous.version))
        return;
    SCPlaybackChanges changes = SCPlaybackChangesBetween(self.previous, state);
    self.previous = state;  // 先提交版本，回调可以取消或重入播放器命令。
    if (changes)
        self.handler(state, changes);
}

- (void)invalidate {
    NSAssert(NSThread.isMainThread, @"主线程取消播放订阅");
    for (id token in self.tokens)
        [NSNotificationCenter.defaultCenter removeObserver:token];
    [self.tokens removeAllObjects];
    self.handler = nil;
}

- (void)dealloc {
    for (id token in _tokens)
        [NSNotificationCenter.defaultCenter removeObserver:token];
}

@end
