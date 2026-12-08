#import <XCTest/XCTest.h>
#import "SCPlaybackManager.h"

@interface SCLyricTestResource : NSObject <SCResourceProviding>
@end
@implementation SCLyricTestResource

- (NSURLSessionTask *)resourceForTrack:(NSString *)identifier
                               quality:(SCAudioQuality)quality
                            completion:(SCResourceCompletion)completion {
    SCPlaybackResource *resource = [SCPlaybackResource resourceFromResponse:@{
        @"code" : @200,
        @"data" : @[ @{
            @"id" : @([identifier longLongValue]),
            @"code" : @200,
            @"url" : @"https://example.invalid/audio",
            @"level" : @"standard"
        } ]
    }
                                                                    trackID:identifier
                                                                    quality:quality
                                                                   obtained:NSDate.date
                                                                 reuseUntil:nil
                                                                      error:nil];
    completion(resource, nil);
    return nil;
}

@end
@interface SCLyricTestEngine : NSObject <SCAudioEngine>
@property (nonatomic, weak) id<SCAudioEngineDelegate> delegate;
@property (nonatomic) NSUInteger session, prepares;
@property (nonatomic, strong) NSMutableArray *seeks;
@property (nonatomic) double target;
@end
@implementation SCLyricTestEngine

- (instancetype)init {
    if ((self = [super init]))
        _seeks = [NSMutableArray new];
    return self;
}

- (void)prepareURL:(NSURL *)url
        trialStart:(NSTimeInterval)start
     durationLimit:(NSTimeInterval)limit
         startTime:(NSTimeInterval)time
           session:(NSUInteger)session {
    self.session = session;
    self.prepares++;
}

- (void)play {
}

- (void)pause {
}

- (void)stop {
}

- (void)seekTo:(NSTimeInterval)seconds {
}

- (void)seekTo:(NSTimeInterval)seconds completion:(void (^)(BOOL))completion {
    self.target = seconds;
    [self.seeks addObject:[completion copy]];
}

@end

#import "SCLyricsCoordinator.h"
#import "SCLRCParser.h"
#import "SCNetworkClient.h"
// 链接业务层但不进行网络请求；网络行为由 SCMusicLyricsProviding 注入。
@implementation SCNetworkClient

+ (NSURLSessionTask *)GET:(NSString *)path
               parameters:(NSDictionary *)parameters
                  success:(SCNetworkSuccessBlock)success
                  failure:(SCNetworkFailureBlock)failure {
    return nil;
}

@end
@interface SCLyricDelayedProvider : NSObject <SCLyricsProviding>
@property (nonatomic, strong) NSMutableArray *callbacks, *requests, *tracks;
@end
@implementation SCLyricDelayedProvider

- (instancetype)init {
    if ((self = [super init])) {
        _callbacks = [NSMutableArray new];
        _requests = [NSMutableArray new];
        _tracks = [NSMutableArray new];
    }
    return self;
}

- (SCLyricsRequest *)loadTrack:(SCPlaybackTrack *)track completion:(void (^)(SCLyricsModel *))completion {
    SCLyricsRequest *request = [SCLyricsRequest new];
    [self.callbacks addObject:[completion copy]];
    [self.requests addObject:request];
    [self.tracks addObject:track];
    return request;
}

- (void)complete:(NSUInteger)index {
    SCPlaybackTrack *track = self.tracks[index];
    SCLyricsModel *model = [SCLRCParser parsePayload:@{@"lrc" : @"[00:01]A\n[00:05]B\n[00:10]C"}
                                             trackID:track.identifier
                                               title:track.title
                                              artist:@""
                                              source:@"test"];
    void (^callback)(SCLyricsModel *) = self.callbacks[index];
    callback(model);
}

@end
@interface SCLyricDelayedService : NSObject <SCMusicLyricsProviding>
@property (nonatomic, strong) NSMutableArray *callbacks;
@end
@implementation SCLyricDelayedService

- (instancetype)init {
    if ((self = [super init]))
        _callbacks = [NSMutableArray new];
    return self;
}

- (NSURLSessionTask *)fetchLyricPayload:(NSString *)identifier
                                 legacy:(BOOL)legacy
                             completion:(void (^)(NSDictionary *, NSError *))completion {
    [self.callbacks addObject:[completion copy]];
    return nil;
}

- (void)finish:(NSUInteger)index payload:(NSDictionary *)payload error:(NSError *)error {
    void (^callback)(NSDictionary *, NSError *) = self.callbacks[index];
    callback(payload, error);
}

@end
@interface SCLyricsRaceTests : XCTestCase
@property (nonatomic, strong) SCPlaybackManager *manager;
@property (nonatomic, strong) SCLyricTestEngine *engine;
@property (nonatomic, strong) SCLyricDelayedProvider *provider;
@property (nonatomic, strong) SCLyricsCoordinator *coordinator;
@property (nonatomic, strong) NSArray<SCTrack *> *tracks;
@end
@implementation SCLyricsRaceTests

- (void)setUp {
    self.engine = [SCLyricTestEngine new];
    self.manager = [[SCPlaybackManager alloc] initWithResourceProvider:[SCLyricTestResource new] engine:self.engine];
    NSMutableArray *tracks = [NSMutableArray new];
    for (NSString *identifier in @[ @"1", @"2", @"3" ]) {
        SCTrack *track = [SCTrack new];
        track.identifier = identifier;
        track.title = identifier;
        [tracks addObject:track];
    }
    self.tracks = tracks;
    self.provider = [SCLyricDelayedProvider new];
    self.coordinator = [[SCLyricsCoordinator alloc] initWithManager:self.manager provider:self.provider];
    [self.manager playQueue:self.tracks atIndex:0 source:@"test"];
    [self.coordinator start];
}

- (void)tearDown {
    [self.coordinator stop];
    [self.manager stop];
}

- (void)readyAt:(double)time {
    [self.engine.delegate session:self.engine.session changedState:SCAudioEngineReady error:nil];
    [self.engine.delegate session:self.engine.session updatedLyricsOffset:0 rate:1];
    [self.engine.delegate session:self.engine.session updatedTime:time duration:30];
}

- (void)testThreeTracksLateResponsesCannotOverwrite {
    [self.manager skipBy:1];
    [self.manager skipBy:1];
    XCTAssertTrue([self.provider.requests[0] isCancelled]);
    XCTAssertTrue([self.provider.requests[1] isCancelled]);
    [self.provider complete:2];
    [self.provider complete:0];
    [self.provider complete:1];
    XCTAssertEqualObjects(self.coordinator.document.trackID, @"3");
}

- (void)testSameSongDifferentSessionDropsOldResponse {
    [self.manager playQueue:@[ self.tracks[0], self.tracks[0] ] atIndex:0 source:@"repeat"];
    NSUInteger old = self.provider.callbacks.count - 1;
    [self.manager skipBy:1];
    NSUInteger latest = self.provider.callbacks.count - 1;
    XCTAssertGreaterThan(latest, old);
    [self.provider complete:latest];
    SCLyricsModel *document = self.coordinator.document;
    [self.provider complete:old];
    XCTAssertEqual(self.coordinator.document, document);
}

- (void)testClosingDropsLateResultAndCanRestart {
    [self.coordinator stop];
    [self.provider complete:0];
    XCTAssertNil(self.coordinator.document);
    [self.coordinator start];
    [self.provider complete:self.provider.callbacks.count - 1];
    XCTAssertEqualObjects(self.coordinator.document.trackID, @"1");
}

- (void)testLoadedDocumentReusedAcrossQualityAndReplay {
    [self.provider complete:0];
    SCLyricsModel *document = self.coordinator.document;
    [self.manager resolveCurrentResourceWithQuality:SCAudioQualityStandard];
    [self.manager replay];
    XCTAssertEqual(self.coordinator.document, document);
    XCTAssertEqual(self.provider.callbacks.count, 1u);
}

- (void)testProgressPauseBufferAndBidirectionalSeek {
    [self.provider complete:0];
    [self readyAt:6];
    XCTAssertEqual(self.coordinator.currentIndex, 1);
    [self.manager pause];
    XCTAssertEqual(self.coordinator.currentTimeMs, 6000);
    [self.engine.delegate session:self.engine.session changedState:SCAudioEngineBuffering error:nil];
    XCTAssertEqual(self.coordinator.currentTimeMs, 6000);
    [self.engine.delegate session:self.engine.session updatedTime:12 duration:30];
    XCTAssertEqual(self.coordinator.currentIndex, 2);
    [self.engine.delegate session:self.engine.session updatedTime:1 duration:30];
    XCTAssertEqual(self.coordinator.currentIndex, 0);
}

- (void)testUnknownMappingDoesNotGuessTrialStart {
    [self.provider complete:0];
    [self.engine.delegate session:self.engine.session updatedTime:6 duration:30];
    XCTAssertFalse(self.coordinator.mappingAvailable);
    XCTAssertEqual(self.coordinator.currentIndex, NSNotFound);
    XCTAssertFalse([self.coordinator seekToLineTimeMs:5000]);
}

- (void)testTrialMappingAndSeekInverse {
    [self.provider complete:0];
    [self readyAt:2];
    [self.engine.delegate session:self.engine.session updatedLyricsOffset:3 rate:1];
    XCTAssertEqual(self.coordinator.currentTimeMs, 5000);
    XCTAssertTrue([self.coordinator seekToLineTimeMs:10000]);
    XCTAssertEqual(self.engine.target, 7);
    XCTAssertFalse([self.coordinator seekToLineTimeMs:1000]);
}

- (void)testUserOffsetAndRapidClicksUseManagerSeekVersions {
    [self.provider complete:0];
    [self readyAt:6];
    self.coordinator.userOffsetMs = 1000;
    XCTAssertEqual(self.coordinator.currentTimeMs, 5000);
    XCTAssertTrue([self.coordinator seekToLineTimeMs:10000]);
    XCTAssertEqual(self.engine.target, 11);
    XCTAssertTrue([self.coordinator seekToLineTimeMs:5000]);
    XCTAssertEqual(self.engine.target, 6);
    void (^old)(BOOL) = self.engine.seeks[0];
    old(YES);
    XCTAssertTrue(self.manager.snapshot.seeking);
    void (^latest)(BOOL) = self.engine.seeks[1];
    latest(YES);
    XCTAssertFalse(self.manager.snapshot.seeking);
}

- (void)testUnknownDurationDisablesSeek {
    [self.provider complete:0];
    [self.engine.delegate session:self.engine.session updatedLyricsOffset:0 rate:0];
    XCTAssertFalse([self.coordinator seekToLineTimeMs:1000]);
}

- (void)testOldMediaMappingSessionIsIgnored {
    [self readyAt:1];
    NSUInteger old = self.engine.session;
    [self.manager skipBy:1];
    [self.engine.delegate session:old updatedLyricsOffset:100 rate:1];
    XCTAssertFalse(self.manager.snapshot.lyricsMappingKnown);
}

- (void)testCoordinatorReleasedWhileRequestOutstanding {
    __weak SCLyricsCoordinator *released;
    @autoreleasepool {
        SCLyricsCoordinator *coordinator = [[SCLyricsCoordinator alloc] initWithManager:self.manager
                                                                               provider:self.provider];
        [coordinator start];
        released = coordinator;
    }
    XCTAssertNil(released);
    [self.provider complete:self.provider.callbacks.count - 1];
}

- (void)testProviderCancellationDuringQueuedParseAndMainThreadDelivery {
    SCLyricDelayedService *service = [SCLyricDelayedService new];
    SCLyricsProvider *provider = [[SCLyricsProvider alloc] initWithService:service sourceIdentifier:@"test"];
    dispatch_queue_t queue = [provider valueForKey:@"parseQueue"];
    dispatch_semaphore_t gate = dispatch_semaphore_create(0);
    dispatch_async(queue, ^{
        dispatch_semaphore_wait(gate, DISPATCH_TIME_FOREVER);
    });
    __block BOOL oldDelivered = NO;
    SCLyricsRequest *request = [provider loadTrack:[[SCPlaybackTrack alloc] initWithTrack:self.tracks[0]]
                                        completion:^(SCLyricsModel *model) {
                                            oldDelivered = YES;
                                        }];
    [service finish:0 payload:@{@"lrc" : @"[00:01]A", @"tlyric" : @"[00:01]译"} error:nil];
    [request cancel];
    XCTestExpectation *finished = [self expectationWithDescription:@"new parse delivered"];
    [provider loadTrack:[[SCPlaybackTrack alloc] initWithTrack:self.tracks[1]]
             completion:^(SCLyricsModel *model) {
                 XCTAssertTrue(NSThread.isMainThread);
                 XCTAssertFalse(oldDelivered);
                 XCTAssertEqualObjects(model.trackID, @"2");
                 [finished fulfill];
             }];
    [service finish:1 payload:@{@"lrc" : @"[00:01]B", @"tlyric" : @"[00:01]译"} error:nil];
    dispatch_semaphore_signal(gate);
    [self waitForExpectationsWithTimeout:3 handler:nil];
}

- (void)testProviderIgnoresCancelledNetworkCallback {
    SCLyricDelayedService *service = [SCLyricDelayedService new];
    SCLyricsProvider *provider = [[SCLyricsProvider alloc] initWithService:service sourceIdentifier:@"test"];
    __block BOOL delivered = NO;
    SCLyricsRequest *request = [provider loadTrack:[[SCPlaybackTrack alloc] initWithTrack:self.tracks[0]]
                                        completion:^(SCLyricsModel *model) {
                                            delivered = YES;
                                        }];
    [request cancel];
    [service finish:0 payload:@{} error:nil];
    XCTAssertFalse(delivered);
    XCTAssertEqual(provider.parsedDocuments, 0u);
}

- (void)testProviderFailureDoesNotFailAudio {
    [self readyAt:1];
    SCPlaybackState state = self.manager.snapshot.state;
    SCLyricDelayedService *service = [SCLyricDelayedService new];
    SCLyricsProvider *provider = [[SCLyricsProvider alloc] initWithService:service sourceIdentifier:@"test"];
    XCTestExpectation *finished = [self expectationWithDescription:@"failed lyric"];
    [provider loadTrack:self.manager.snapshot.track
             completion:^(SCLyricsModel *model) {
                 XCTAssertEqual(model.kind, SCLyricsRequestFailed);
                 XCTAssertEqual(self.manager.snapshot.state, state);
                 [finished fulfill];
             }];
    NSError *error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
    [service finish:0 payload:nil error:error];
    [service finish:1 payload:nil error:error];
    [self waitForExpectationsWithTimeout:3 handler:nil];
}

- (void)testProviderCacheReuseAndClear {
    SCLyricDelayedService *service = [SCLyricDelayedService new];
    SCLyricsProvider *provider = [[SCLyricsProvider alloc] initWithService:service sourceIdentifier:@"test"];
    SCPlaybackTrack *track = self.manager.snapshot.track;
    XCTestExpectation *first = [self expectationWithDescription:@"first"];
    __block SCLyricsModel *original;
    [provider loadTrack:track
             completion:^(SCLyricsModel *model) {
                 original = model;
                 [first fulfill];
             }];
    [service finish:0 payload:@{@"lrc" : @"[00:01]A", @"tlyric" : @"[00:01]译"} error:nil];
    [self waitForExpectationsWithTimeout:3 handler:nil];
    XCTestExpectation *cached = [self expectationWithDescription:@"cache"];
    [provider loadTrack:track
             completion:^(SCLyricsModel *model) {
                 XCTAssertEqual(model, original);
                 [cached fulfill];
             }];
    [self waitForExpectationsWithTimeout:3 handler:nil];
    XCTAssertEqual(provider.cacheHits, 1u);
    XCTAssertEqual(service.callbacks.count, 1u);
    [provider clearCache];
    [provider loadTrack:track
             completion:^(SCLyricsModel *model){
             }];
    XCTAssertEqual(service.callbacks.count, 2u);
}

- (void)testProviderDropsAlreadyParsedResultBeforeMainDelivery {
    SCLyricDelayedService *service = [SCLyricDelayedService new];
    SCLyricsProvider *provider = [[SCLyricsProvider alloc] initWithService:service sourceIdentifier:@"test"];
    __block BOOL delivered = NO;
    SCLyricsRequest *request = [provider loadTrack:self.manager.snapshot.track
                                        completion:^(SCLyricsModel *model) {
                                            delivered = YES;
                                        }];
    [service finish:0 payload:@{@"lrc" : @"[00:01]A", @"tlyric" : @"[00:01]译"} error:nil];
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    dispatch_queue_t queue = [provider valueForKey:@"parseQueue"];
    dispatch_async(queue, ^{
        dispatch_semaphore_signal(finished);
    });
    // 测试刻意暂缓主队列，让后台解析完成但交付尚未运行；生产路径不阻塞主线程。
    XCTAssertEqual(dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)), 0);
    [request cancel];
    XCTestExpectation *drained = [self expectationWithDescription:@"main delivery drained"];
    dispatch_async(dispatch_get_main_queue(), ^{
        XCTAssertFalse(delivered);
        [drained fulfill];
    });
    [self waitForExpectationsWithTimeout:2 handler:nil];
}

- (void)testRetryInvalidatesPreviousRequest {
    [self.coordinator retry];
    XCTAssertTrue([self.provider.requests[0] isCancelled]);
    [self.provider complete:0];
    XCTAssertNil(self.coordinator.document);
    [self.provider complete:1];
    XCTAssertNotNil(self.coordinator.document);
}

- (void)testWrongDocumentIdentityIsRejected {
    void (^callback)(SCLyricsModel *) = self.provider.callbacks[0];
    callback([SCLRCParser parsePayload:@{@"lrc" : @"[00:01]wrong"} trackID:@"2" title:@"" artist:@"" source:@"test"]);
    XCTAssertNil(self.coordinator.document);
}

@end
