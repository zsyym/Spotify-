#import "SCPlaybackManager.h"
#import "SCNeteaseMusicService.h"

@interface SCMockAudioEngine : NSObject <SCAudioEngine>
@property (nonatomic) NSUInteger session;
@property (nonatomic) BOOL playing;
@property (nonatomic) double limit, start;
@property (nonatomic) NSUInteger plays, pauses, preparations;
@property (nonatomic, copy) void (^seekCompletion)(BOOL);
@property (nonatomic) BOOL synchronousReady;
@end

@implementation SCMockAudioEngine
@synthesize delegate = _delegate;
- (void)prepareURL:(NSURL *)url
        trialStart:(double)trialStart
     durationLimit:(double)limit
         startTime:(double)start
           session:(NSUInteger)session {
    self.session = session;
    self.preparations++;
    if (self.synchronousReady)
        [self.delegate session:session changedState:SCAudioEngineReady error:nil];
    self.limit = limit;
    self.start = start;
}

- (void)play {
    self.plays++;
    self.playing = YES;
}

- (void)pause {
    self.pauses++;
    self.playing = NO;
    if (self.session)
        [self.delegate session:self.session changedState:SCAudioEnginePaused error:nil];
}

- (void)seekTo:(double)seconds completion:(void (^)(BOOL))completion {
    self.seekCompletion = completion;
}

- (void)seekTo:(double)seconds {
}

- (void)stop {
    self.session = 0;
    self.playing = NO;
}
@end

@interface SCFixtureResourceService : NSObject <SCResourceProviding>
@property (nonatomic, copy) SCResourceCompletion reply;
@property (nonatomic) NSUInteger calls;
@property (nonatomic, strong) NSURLSessionTask *task;
@end
@implementation SCFixtureResourceService
- (void)invalidateTrack:(NSString *)trackID quality:(SCAudioQuality)quality {
}

- (NSURLSessionTask *)resourceForTrack:(NSString *)trackID
                               quality:(SCAudioQuality)quality
                            completion:(SCResourceCompletion)completion {
    self.reply = completion;
    self.calls++;
    self.task = [NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:@"https://example.invalid/"]];
    return self.task;
}
@end

static SCPlaybackResource *map(
    NSString *song, SCAudioQuality quality, NSDictionary *changes, NSInteger ttl, NSInteger expected) {
    NSMutableDictionary *row = [@{
        @"code" : @200,
        @"id" : @([song longLongValue]),
        @"level" : @"standard",
        @"url" : @"https://example.invalid/media",
        @"expi" : @1200,
        @"freeTrialInfo" : NSNull.null
    } mutableCopy];
    [row addEntriesFromDictionary:changes];
    NSError *error = nil;
    SCPlaybackResource *resource = [SCPlaybackResource resourceFromResponse:@{
        @"code" : @200,
        @"data" : @[ row ]
    }
                                                                    trackID:song
                                                                    quality:quality
                                                                   obtained:NSDate.date
                                                                 reuseUntil:[NSDate dateWithTimeIntervalSinceNow:ttl]
                                                                      error:&error];
    NSCAssert(error.code == expected && (resource != nil) == (expected == 0), @"Unexpected mapping result");
    return resource;
}
static void drain(void) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.03]];
}
static void runStateChecks(void) {
    SCMockAudioEngine *engine = [SCMockAudioEngine new];
    SCFixtureResourceService *provider = [SCFixtureResourceService new];
    SCPlaybackManager *m = [[SCPlaybackManager alloc] initWithResourceProvider:provider engine:engine];
    NSCAssert(m.snapshot.state == SCPlaybackIdle, @"初始空闲");
    SCTrack *track = [SCTrack new];
    track.identifier = @"1";
    track.title = @"first";
    NSMutableArray *input = [NSMutableArray arrayWithObject:track];
    [m playQueue:input atIndex:0 source:@"fixture"];
    SCPlaybackSnapshot *first = m.snapshot;
    track.title = @"later";
    [input removeAllObjects];
    NSCAssert(first.state == SCPlaybackResolving && [first.track.title isEqual:@"first"] && first.queue.count == 1,
              @"入队冻结");
    SCPlaybackResource *r = map(@"1", SCAudioQualityStandard, @{}, 20, 0);
    provider.reply(r, nil);
    NSCAssert(m.snapshot.state == SCPlaybackPreparing, @"资源成功仍在准备");
    [m pause];
    [m pause];
    NSUInteger attempt = engine.session;
    [engine.delegate session:attempt changedState:SCAudioEngineReady error:nil];
    NSCAssert(m.snapshot.state == SCPlaybackPaused && !m.snapshot.wantsPlayback && engine.pauses == 1, @"准备期间暂停");
    [m play];
    [m play];
    NSCAssert(engine.plays == 2 && provider.calls == 1 && engine.preparations == 1, @"重复播放无副作用");
    [engine.delegate session:attempt changedState:SCAudioEnginePlaying error:nil];
    [engine.delegate session:attempt changedState:SCAudioEngineBuffering error:nil];
    NSUInteger version = m.snapshot.version;
    [engine.delegate session:attempt changedState:SCAudioEngineBuffering error:nil];
    NSCAssert(m.snapshot.version == version, @"重复缓冲不发布");
    [m pause];
    [engine.delegate session:attempt changedState:SCAudioEnginePlaying error:nil];
    NSCAssert(!m.snapshot.playing && !m.snapshot.wantsPlayback, @"迟到恢复");
    [m play];
    [engine.delegate session:attempt changedState:SCAudioEnginePlaying error:nil];
    __block NSUInteger changes = 0;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id observer = [center addObserverForName:SCPlaybackDidChangeNotification
                                      object:m
                                       queue:nil
                                  usingBlock:^(NSNotification *n) {
                                      changes++;
                                  }];
    [engine.delegate session:attempt updatedTime:2 duration:30];
    NSCAssert(changes == 0 && first.progress == 0 && first.queue == m.snapshot.queue && m.snapshot.progress == 2,
              @"进度局部更新，结构共享");
    [m seekTo:8];
    void (^oldSeek)(BOOL) = engine.seekCompletion;
    [m seekTo:10];
    oldSeek(YES);
    NSCAssert(m.snapshot.seeking, @"旧 seek 不结束新 seek");
    [m pause];
    engine.seekCompletion(NO);
    NSCAssert(!m.snapshot.seeking && m.snapshot.state == SCPlaybackPaused && m.snapshot.statusMessage.length,
              @"seek 失败保持暂停");
    [m seekTo:4];
    oldSeek = engine.seekCompletion;
    [m replay];
    oldSeek(NO);
    [engine.delegate session:attempt changedState:SCAudioEngineFailed error:nil];
    [engine.delegate session:attempt changedState:SCAudioEngineReady error:nil];
    NSCAssert(m.snapshot.sessionID != first.sessionID && m.snapshot.state == SCPlaybackResolving && !m.snapshot.seeking,
              @"同曲新会话");
    engine.synchronousReady = YES;
    __block BOOL firstSawReady = NO, secondSawReady = NO;
    id one = [center addObserverForName:SCPlaybackDidChangeNotification
                                 object:m
                                  queue:nil
                             usingBlock:^(NSNotification *n) {
                                 if (m.snapshot.state == SCPlaybackReady) {
                                     [m pause];
                                     firstSawReady = m.snapshot.state == SCPlaybackReady;
                                 }
                             }];
    id two = [center addObserverForName:SCPlaybackDidChangeNotification
                                 object:m
                                  queue:nil
                             usingBlock:^(NSNotification *n) {
                                 if (m.snapshot.state == SCPlaybackReady)
                                     secondSawReady = YES;
                             }];
    provider.reply(r, nil);
    NSCAssert(firstSawReady && secondSawReady && m.snapshot.state == SCPlaybackPaused, @"同步回调及通知重入有序");
    [center removeObserver:one];
    [center removeObserver:two];
    [center removeObserver:observer];
    [m cycleRepeatMode];
    [m cycleRepeatMode];
    [m play];
    for (NSUInteger i = 0; i < 2; i++) {
        NSUInteger cycle = engine.session, calls = provider.calls;
        [engine.delegate session:cycle changedState:SCAudioEngineEnded error:nil];
        [engine.delegate session:cycle changedState:SCAudioEngineEnded error:nil];
        NSCAssert(provider.calls == calls + 1 && m.snapshot.state == SCPlaybackResolving, @"每轮仅推进一次");
        provider.reply(r, nil);
    }
    [m cycleRepeatMode];
    [engine.delegate session:engine.session changedState:SCAudioEngineEnded error:nil];
    NSCAssert(m.snapshot.state == SCPlaybackEnded && !m.snapshot.wantsPlayback, @"顺序队尾");
    [m stop];
    version = m.snapshot.version;
    [m stop];
    [m play];
    NSCAssert(m.snapshot.state == SCPlaybackIdle && !m.snapshot.track && m.snapshot.version == version, @"重复停止");
    [m playQueue:@[ track ] atIndex:0 source:@"fixture"];
    provider.reply(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]);
    NSCAssert(m.snapshot.state == SCPlaybackIdle && !m.resourceError, @"取消不报错");
    engine.synchronousReady = NO;
    [m playQueue:@[ track ] atIndex:0 source:@"fixture"];
    provider.reply(r, nil);
    [engine.delegate session:engine.session
                changedState:SCAudioEngineFailed
                       error:[NSError errorWithDomain:@"fixture" code:1 userInfo:nil]];
    NSCAssert(m.snapshot.state == SCPlaybackFailed, @"准备失败");
    [m retry];
    NSCAssert(m.snapshot.state == SCPlaybackResolving && !m.resourceError, @"重试清错");
    NSUInteger session = m.snapshot.sessionID;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        provider.reply(r, nil);
        [m pause];
    });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
    while ((m.snapshot.wantsPlayback || m.snapshot.state == SCPlaybackResolving) && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    NSCAssert(!m.snapshot.wantsPlayback && m.snapshot.hasResource && m.snapshot.sessionID == session,
              @"后台输入经主队列有序处理");
    [m playQueue:@[ track, track ] atIndex:1 source:@"duplicates"];
    NSUInteger beforeShuffle = provider.calls;
    [m toggleShuffle];
    NSCAssert(m.snapshot.index == 0 && m.snapshot.mode == SCPlaybackModeShuffle, @"乱序保留当前歌曲");
    [m toggleShuffle];
    NSCAssert(m.snapshot.index == 1 && provider.calls == beforeShuffle, @"还原重复歌曲的原始位置");
    [m skipBy:-1];
    NSCAssert(m.snapshot.index == 0, @"上一首");
    [m skipBy:1];
    NSCAssert(m.snapshot.index == 1, @"下一首");
    NSError *denied = [NSError errorWithDomain:SCResourceErrorDomain
                                          code:SCResourceBusinessError
                                      userInfo:@{
                                          SCResourceServiceStatusKey : @403
                                      }];
    provider.reply(nil, denied);
    NSCAssert(m.snapshot.issue == SCPlaybackIssuePermission && !m.snapshot.hasResource, @"显式拒绝授权");
    puts("Playback state, immutability, reentrancy and seek checks passed.");
}
void SCRunPlaybackTransitionTests(void);
void SCRunResourceTests(void) {
    SCRunPlaybackTransitionTests();
    runStateChecks();
    NSString *identifier = @"9007199254740993";
    SCPlaybackResource *trial = map(
        identifier,
        SCAudioQualityHigher,
        @{@"freeTrialInfo" : @{@"start" : @0, @"end" : @45}},
        40,
        0);
    NSCAssert([trial.trackID isEqual:identifier] && trial.access == SCResourceAccessTrial &&
                  trial.actualQuality == SCAudioQualityStandard && trial.trialEnd.integerValue == 45,
              @"Trial and exact ID");
    map(identifier, SCAudioQualityStandard, @{@"url" : NSNull.null}, 45, SCResourceUnavailable);
    map(identifier, SCAudioQualityStandard, @{@"id" : @5}, 45, SCResourceInvalidResponse);
    map(identifier, SCAudioQualityStandard, @{@"code" : @404}, 45, SCResourceUnavailable);
    map(identifier, SCAudioQualityStandard, @{@"url" : @"not-a-url"}, 45, SCResourceInvalidURL);
    map(identifier, SCAudioQualityStandard, @{@"freeTrialInfo" : @{}}, 45, SCResourceInvalidResponse);
    NSError *error = nil;
    [SCPlaybackResource resourceFromResponse:@{
        @"code" : @403
    }
                                     trackID:identifier
                                     quality:SCAudioQualityStandard
                                    obtained:NSDate.date
                                  reuseUntil:nil
                                       error:&error];
    NSCAssert(error.code == SCResourceBusinessError, @"Business error");
    SCNeteaseMusicService *live = [SCNeteaseMusicService new];
    [live resourceForTrack:@"0"
                   quality:SCAudioQualityStandard
                completion:^(SCPlaybackResource *r, NSError *e) {
                    NSCAssert(e.code == SCResourceInvalidResponse, @"ID");
                }];
    [live resourceForTrack:identifier
                   quality:SCAudioQualityUnknown
                completion:^(SCPlaybackResource *r, NSError *e) {
                    NSCAssert(e.code == SCResourceQualityUnavailable, @"Quality");
                }];
    SCFixtureResourceService *fake = [SCFixtureResourceService new];
    SCPlaybackResourceProvider *provider = [[SCPlaybackResourceProvider alloc] initWithService:fake];
    __block SCPlaybackResource *last;
    SCResourceCompletion receive = ^(SCPlaybackResource *r, NSError *e) {
        last = r;
    };
    [provider resourceForTrack:identifier quality:SCAudioQualityHigher completion:receive];
    fake.reply(trial, nil);
    [provider resourceForTrack:identifier quality:SCAudioQualityHigher completion:receive];
    NSCAssert(last == trial && fake.calls == 1, @"Cache hit");
    [provider resourceForTrack:identifier quality:SCAudioQualityStandard completion:receive];
    NSCAssert(fake.calls == 2, @"Separate quality");
    fake.reply(map(identifier, SCAudioQualityStandard, @{}, -1, 0), nil);
    [provider resourceForTrack:identifier quality:SCAudioQualityStandard completion:receive];
    NSCAssert(fake.calls == 3, @"Expired");
    fake.reply(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotConnectToHost userInfo:nil]);
    [provider clearCache];
    [provider resourceForTrack:identifier quality:SCAudioQualityHigher completion:receive];
    NSCAssert(fake.calls == 4, @"Clear");
    SCMockAudioEngine *engine = [SCMockAudioEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:fake engine:engine];
    NSMutableArray *queue = [NSMutableArray array];
    for (NSString *song in @[ @"1", @"2", @"3" ]) {
        SCTrack *track = [SCTrack new];
        track.identifier = song;
        track.duration = 200;
        [queue addObject:track];
    }
    [manager playQueue:queue atIndex:0 source:@"fixture"];
    NSURLSessionTask *task = fake.task;
    SCResourceCompletion a = fake.reply;
    [manager skipBy:1];
    SCResourceCompletion b = fake.reply;
    [manager selectQueueIndex:2];
    fake.reply(map(@"3", SCAudioQualityStandard, @{}, 20, 0), nil);
    a(map(@"1", SCAudioQualityStandard, @{}, 20, 0), nil);
    b(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]);
    drain();
    NSCAssert(task.state != NSURLSessionTaskStateSuspended && [manager.currentResource.trackID isEqual:@"3"] &&
                  manager.snapshot.index == 2 && !manager.resourceError,
              @"Only latest intent accepted");
    [manager toggleShuffle];
    [manager cycleRepeatMode];
    [manager togglePlayback];
    NSCAssert([manager.snapshot.track.identifier isEqual:@"3"] && manager.snapshot.queue.count == 3,
              @"Queue semantics");
    NSCAssert(manager.queueSnapshot.shuffleEnabled && manager.queueSnapshot.repeatMode == SCRepeatModeAll,
              @"随机与列表循环独立");
    [manager toggleShuffle];  // 后续资源测试使用确定的顺序播放，避免把随机下一首误当成歌曲 2。
    [manager playQueue:queue atIndex:0 source:@"fixture"];
    [manager togglePlayback];
    fake.reply(map(@"1", SCAudioQualityStandard, @{}, 20, 0), nil);
    drain();
    NSCAssert(!engine.playing && !manager.snapshot.wantsPlayback, @"Pause before URL callback");
    NSUInteger old = engine.session;
    [manager togglePlayback];
    [engine.delegate session:old changedState:SCAudioEngineBuffering error:nil];
    NSCAssert(manager.snapshot.wantsPlayback && !manager.snapshot.playing && manager.snapshot.statusMessage,
              @"Buffering");
    [engine.delegate session:old changedState:SCAudioEnginePlaying error:nil];
    [engine.delegate session:old updatedTime:12 duration:45];
    NSCAssert(manager.snapshot.playing && manager.snapshot.progress == 12 && manager.snapshot.duration == 45,
              @"Media clock");
    [engine.delegate session:old changedState:SCAudioEngineEnded error:nil];
    NSCAssert(manager.snapshot.index == 1, @"Natural end advances queue");
    [engine.delegate session:old changedState:SCAudioEngineEnded error:nil];
    [engine.delegate session:old updatedTime:44 duration:45];
    NSCAssert(manager.snapshot.index == 1 && manager.snapshot.progress == 0, @"Old item events ignored");
    NSError *timeout = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
    fake.reply(nil, timeout);
    drain();
    NSCAssert(manager.resourceError == timeout && !manager.snapshot.wantsPlayback, @"Network failure");
    [manager togglePlayback];
    SCPlaybackResource *expired = [SCPlaybackResource resourceFromResponse:@{
        @"code" : @200,
        @"data" : @[ @{
            @"id" : @2,
            @"code" : @200,
            @"url" : @"https://example.invalid/a",
            @"expi" : @10,
            @"freeTrialInfo" : @{@"start" : @0, @"end" : @30}
        } ]
    }
                                                                   trackID:@"2"
                                                                   quality:SCAudioQualityStandard
                                                                  obtained:[NSDate dateWithTimeIntervalSinceNow:-20]
                                                                reuseUntil:nil
                                                                     error:nil];
    fake.reply(expired, nil);
    drain();
    NSCAssert(engine.limit == 30, @"Trial cap passed to engine");
    [engine.delegate session:engine.session updatedTime:5 duration:30];
    NSUInteger calls = fake.calls;
    [engine.delegate session:engine.session changedState:SCAudioEngineFailed error:timeout];
    NSCAssert(fake.calls == calls + 1, @"Refresh expired resource");
    SCResourceCompletion refresh = fake.reply;
    refresh(expired, nil);
    drain();
    NSCAssert(engine.start == 5, @"Restore position");
    [engine.delegate session:engine.session changedState:SCAudioEngineFailed error:timeout];
    NSCAssert(fake.calls == calls + 1 && !manager.snapshot.wantsPlayback, @"Bounded refresh");
    [manager selectQueueIndex:2];
    refresh(expired, nil);
    drain();
    NSCAssert(!manager.currentResource && manager.snapshot.index == 2, @"Late refresh discarded");
    puts("Playback resource checks passed.");
}
