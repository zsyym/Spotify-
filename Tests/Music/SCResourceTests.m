#import "SCPlaybackManager.h"
#import "SCNeteaseMusicService.h"

@interface SCMockAudioEngine : NSObject <SCAudioEngine>
@property (nonatomic) NSUInteger session;
@property (nonatomic) BOOL playing;
@property (nonatomic) double limit, start;
@end

@implementation SCMockAudioEngine
@synthesize delegate = _delegate;
- (void)prepareURL:(NSURL *)url
        trialStart:(double)trialStart
     durationLimit:(double)limit
         startTime:(double)start
           session:(NSUInteger)session {
    self.session = session;
    self.limit = limit;
    self.start = start;
}
- (void)play {
    self.playing = YES;
}
- (void)pause {
    self.playing = NO;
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
void SCRunResourceTests(void) {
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
