#import <XCTest/XCTest.h>
#import "SCPlaybackQueueManager.h"
#import "SCPlaybackManager.h"
#import "SCLibraryStore.h"
#import "SCPlaybackQueueStore.h"
#import "SCNetworkClient.h"

// 离线测试只替换网络传输边界，禁止测试意外请求真实服务。
@implementation SCNetworkClient
+ (NSURLSessionTask *)GET:(NSString *)path
               parameters:(NSDictionary *)parameters
                  success:(SCNetworkSuccessBlock)success
                  failure:(SCNetworkFailureBlock)failure {
    NSCAssert(NO, @"测试不得访问网络");
    return nil;
}
@end

@interface SCQueueTestEngine : NSObject <SCAudioEngine>
@property (nonatomic, weak) id<SCAudioEngineDelegate> delegate;
@property (nonatomic) NSUInteger session, preparations, seeks;
@property (nonatomic) NSTimeInterval startTime;
@end
@implementation SCQueueTestEngine
- (void)prepareURL:(NSURL *)url
        trialStart:(double)trialStart
     durationLimit:(double)limit
         startTime:(double)start
           session:(NSUInteger)session {
    self.session = session;
    self.startTime = start;
    self.preparations++;
}

- (void)play {
}

- (void)pause {
}

- (void)stop {
}

- (void)seekTo:(double)seconds {
    self.seeks++;
}

- (void)seekTo:(double)seconds completion:(void (^)(BOOL))completion {
    self.seeks++;
    completion(YES);
}
@end
@interface SCQueueTestProvider : NSObject <SCResourceProviding>
@property (nonatomic, strong) NSMutableArray<SCResourceCompletion> *callbacks;
@property (nonatomic, strong) NSMutableArray<NSString *> *identifiers;
@end
@implementation SCQueueTestProvider
- (instancetype)init {
    if ((self = [super init])) {
        _callbacks = [NSMutableArray new];
        _identifiers = [NSMutableArray new];
    }
    return self;
}

- (NSURLSessionTask *)resourceForTrack:(NSString *)trackID
                               quality:(SCAudioQuality)quality
                            completion:(SCResourceCompletion)completion {
    [self.callbacks addObject:completion];
    [self.identifiers addObject:trackID];
    return nil;
}

- (void)completeLatest {
    NSString *identifier = self.identifiers.lastObject;
    SCPlaybackResource *resource = [SCPlaybackResource resourceFromResponse:@{
        @"code" : @200,
        @"data" : @[ @{
            @"id" : @([identifier integerValue]),
            @"code" : @200,
            @"url" : @"https://example.invalid/audio",
            @"level" : @"standard"
        } ]
    }
                                                                    trackID:identifier
                                                                    quality:SCAudioQualityStandard
                                                                   obtained:NSDate.date
                                                                 reuseUntil:nil
                                                                      error:nil];
    self.callbacks.lastObject(resource, nil);
}
@end
@interface SCPlaybackQueueTests : XCTestCase
@property (nonatomic, strong) SCPlaybackQueueManager *queue;
@end
@implementation SCPlaybackQueueTests
- (NSArray<SCTrack *> *)tracks {
    NSMutableArray *tracks = [NSMutableArray new];
    for (NSUInteger i = 1; i <= 5; i++) {
        SCTrack *track = [SCTrack new];
        track.identifier = [@(i) stringValue];
        track.title = track.identifier;
        [tracks addObject:track];
    }
    return tracks;
}

- (void)setUp {
    self.queue = [[SCPlaybackQueueManager alloc] initWithRandomSource:^NSUInteger(NSUInteger bound) {
        return 0;
    }];
    NSMutableArray *tracks = [NSMutableArray new];
    for (SCTrack *track in self.tracks)
        [tracks addObject:[[SCPlaybackTrack alloc] initWithTrack:track]];
    [self.queue replaceTracks:tracks index:2];
}

- (NSArray *)order {
    return [self.queue.snapshot.orderedItems valueForKey:@"queueItemID"];
}

- (NSString *)current {
    return self.queue.snapshot.currentItem.queueItemID;
}

- (void)testEmpty {
    [self.queue replaceTracks:@[] index:0];
    XCTAssertNil([self.queue advanceNaturally:YES]);
    XCTAssertNil([self.queue previousItem]);
    [self.queue setShuffleEnabled:YES];
    XCTAssertEqual(self.order.count, 0u);
}

- (void)testSingle {
    [self.queue replaceTracks:@[ self.queue.snapshot.currentItem.track ] index:0];
    [self.queue setShuffleEnabled:YES];
    XCTAssertNil([self.queue advanceNaturally:NO]);
    [self.queue setRepeatMode:SCRepeatModeAll];
    XCTAssertEqualObjects([self.queue advanceNaturally:YES].queueItemID, self.current);
}

- (void)testSequential {
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"4");
    XCTAssertEqualObjects([self.queue previousItem].track.identifier, @"3");
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"4");
}

- (void)testEdges {
    [self.queue replaceTracks:[self.queue.snapshot.originalItems valueForKey:@"track"] index:0];
    XCTAssertNil([self.queue previousItem]);
    [self setUp];
    [self.queue advanceNaturally:NO];
    [self.queue advanceNaturally:NO];
    XCTAssertNil([self.queue advanceNaturally:YES]);
}

- (void)testDuplicateIdentity {
    SCPlaybackTrack *track = self.queue.snapshot.currentItem.track;
    [self.queue replaceTracks:@[ track, track ] index:0];
    NSString *first = self.current;
    XCTAssertNotEqualObjects([self.queue advanceNaturally:NO].queueItemID, first);
}

- (void)testShufflePermutation {
    NSArray *original = self.order;
    NSString *current = self.current;
    [self.queue setShuffleEnabled:YES];
    XCTAssertEqualObjects(self.current, current);
    XCTAssertEqualObjects(self.order.firstObject, current);
    XCTAssertEqualObjects([NSSet setWithArray:original], [NSSet setWithArray:self.order]);
    XCTAssertEqual([NSSet setWithArray:self.order].count, 5u);
}

- (void)testDeterministicShuffle {
    [self.queue setShuffleEnabled:YES];
    XCTAssertEqualObjects([self.queue.snapshot.orderedItems valueForKeyPath:@"track.identifier"],
                          (@[ @"3", @"2", @"4", @"5", @"1" ]));
}

- (void)testDisableShuffleRestoresIdentity {
    NSArray *original = self.order;
    [self.queue setShuffleEnabled:YES];
    [self.queue advanceNaturally:NO];
    NSString *current = self.current;
    [self.queue setShuffleEnabled:NO];
    XCTAssertEqualObjects(self.order, original);
    XCTAssertEqualObjects(self.current, current);
}

- (void)testShuffleCycleExhaustion {
    [self.queue setShuffleEnabled:YES];
    NSMutableSet *seen = [NSMutableSet setWithObject:self.current];
    for (NSUInteger i = 0; i < 4; i++) {
        SCPlaybackQueueItem *item = [self.queue advanceNaturally:YES];
        XCTAssertFalse([seen containsObject:item.queueItemID]);
        [seen addObject:item.queueItemID];
    }
    XCTAssertEqual(seen.count, 5u);
    XCTAssertNil([self.queue advanceNaturally:YES]);
}

- (void)testShuffleRepeatCycle {
    [self.queue setShuffleEnabled:YES];
    [self.queue setRepeatMode:SCRepeatModeAll];
    for (NSUInteger i = 0; i < 4; i++)
        [self.queue advanceNaturally:YES];
    NSString *last = self.current;
    XCTAssertNotEqualObjects([self.queue advanceNaturally:YES].queueItemID, last);
}

- (void)testRepeatOneManualNext {
    [self.queue setRepeatMode:SCRepeatModeOne];
    NSString *current = self.current;
    XCTAssertEqualObjects([self.queue advanceNaturally:YES].queueItemID, current);
    XCTAssertNotEqualObjects([self.queue advanceNaturally:NO].queueItemID, current);
}

- (void)testShuffleRepeatOne {
    [self.queue setShuffleEnabled:YES];
    [self.queue setRepeatMode:SCRepeatModeOne];
    NSString *current = self.current;
    XCTAssertEqualObjects([self.queue advanceNaturally:YES].queueItemID, current);
    XCTAssertTrue(self.queue.snapshot.shuffleEnabled);
}

- (void)testRepeatAll {
    [self.queue setRepeatMode:SCRepeatModeAll];
    [self.queue advanceNaturally:NO];
    [self.queue advanceNaturally:NO];
    XCTAssertEqualObjects([self.queue advanceNaturally:YES].track.identifier, @"1");
}

- (void)testPriorityFIFOAndResume {
    SCPlaybackTrack *track = self.queue.snapshot.currentItem.track;
    [self.queue appendTrack:track playNext:YES];
    [self.queue appendTrack:track playNext:YES];
    NSArray *priority = self.queue.snapshot.priorityItems;
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].queueItemID, [priority[0] queueItemID]);
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].queueItemID, [priority[1] queueItemID]);
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"4");
    XCTAssertEqual(self.queue.snapshot.originalItems.count, 5u);
}

- (void)testPriorityHistory {
    [self.queue appendTrack:self.queue.snapshot.currentItem.track playNext:YES];
    NSString *first = self.current;
    NSString *priority = [self.queue advanceNaturally:NO].queueItemID;
    XCTAssertEqualObjects([self.queue previousItem].queueItemID, first);
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].queueItemID, priority);
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"4");
}

- (void)testAppend {
    [self.queue appendTrack:self.queue.snapshot.currentItem.track playNext:NO];
    XCTAssertEqual(self.queue.snapshot.originalItems.count, 6u);
    XCTAssertEqual(self.queue.snapshot.upcomingItems.count, 3u);
}

- (void)testDeleteBeforeCurrent {
    NSString *current = self.current;
    [self.queue removeItemID:[self.order firstObject]];
    XCTAssertEqualObjects(self.current, current);
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"4");
}

- (void)testDeleteAfterCurrent {
    [self.queue removeItemID:self.order[3]];
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"5");
}

- (void)testDeleteCurrentProtected {
    NSString *current = self.current;
    [self.queue removeItemID:current];
    XCTAssertEqualObjects(self.current, current);
    XCTAssertEqual(self.order.count, 5u);
}

- (void)testMoveUpcoming {
    [self.queue moveUpcomingItemID:self.order[4] beforeItemID:self.order[3]];
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"5");
}

- (void)testMoveShufflePreservesOriginal {
    [self.queue setShuffleEnabled:YES];
    NSArray *original = [self.queue.snapshot.originalItems valueForKey:@"queueItemID"];
    [self.queue moveUpcomingItemID:self.order[4] beforeItemID:self.order[1]];
    XCTAssertEqualObjects([self.queue.snapshot.originalItems valueForKey:@"queueItemID"], original);
}

- (void)testClearUpcoming {
    [self.queue appendTrack:self.queue.snapshot.currentItem.track playNext:YES];
    [self.queue clearUpcoming];
    XCTAssertEqual(self.queue.snapshot.upcomingItems.count, 0u);
    XCTAssertNil([self.queue advanceNaturally:NO]);
}

- (void)testRemoveHistory {
    [self.queue setShuffleEnabled:YES];
    NSString *old = self.current;
    [self.queue advanceNaturally:NO];
    [self.queue removeItemID:old];
    XCTAssertNil([self.queue previousItem]);
}

- (void)testBranchHistory {
    [self.queue advanceNaturally:NO];
    [self.queue advanceNaturally:NO];
    [self.queue previousItem];
    [self.queue selectItemID:self.order[0]];
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"2");
}

- (void)testSnapshotImmutable {
    SCPlaybackQueueSnapshot *old = self.queue.snapshot;
    [self.queue advanceNaturally:NO];
    XCTAssertEqualObjects(old.currentItem.track.identifier, @"3");
    XCTAssertEqual(old.upcomingItems.count, 2u);
}

- (void)testPreviewHasNoSideEffects {
    SCPlaybackQueueSnapshot *old = self.queue.snapshot;
    for (NSUInteger i = 0; i < 100; i++)
        XCTAssertEqual(self.queue.snapshot, old);
}

- (void)testRestoreRoundTrip {
    [self.queue setShuffleEnabled:YES];
    [self.queue setRepeatMode:SCRepeatModeAll];
    [self.queue appendTrack:self.queue.snapshot.currentItem.track playNext:YES];
    [self.queue advanceNaturally:NO];
    NSDictionary *state = self.queue.persistentState;
    SCPlaybackQueueManager *restored = [SCPlaybackQueueManager new];
    XCTAssertTrue([restored restoreState:state]);
    XCTAssertEqualObjects(restored.persistentState, state);
}

- (void)testRestoreCorruption {
    NSDictionary *old = self.queue.persistentState;
    for (id invalid in @[ @{}, @{@"version" : @2}, @{@"version" : @1, @"items" : @"bad"} ])
        XCTAssertFalse([self.queue restoreState:invalid]);
    XCTAssertEqualObjects(old, self.queue.persistentState);
}

- (void)testRestoreInvalidMapping {
    NSMutableDictionary *state = self.queue.persistentState.mutableCopy;
    state[@"order"] = @[];
    XCTAssertFalse([self.queue restoreState:state]);
    state = self.queue.persistentState.mutableCopy;
    state[@"current"] = @"missing";
    XCTAssertFalse([self.queue restoreState:state]);
}

- (void)testShuffleAllPermutationsWithInjectedChoices {
    NSMutableSet *permutations = [NSMutableSet new];
    for (NSUInteger a = 0; a < 3; a++)
        for (NSUInteger b = 0; b < 2; b++) {
            __block NSUInteger call = 0;
            SCPlaybackQueueManager *queue =
                [[SCPlaybackQueueManager alloc] initWithRandomSource:^NSUInteger(NSUInteger bound) {
                    return call++ == 0 ? a : b;
                }];
            [queue replaceTracks:[[self.queue.snapshot.originalItems subarrayWithRange:NSMakeRange(0, 4)]
                                     valueForKey:@"track"]
                           index:0];
            [queue setShuffleEnabled:YES];
            [permutations addObject:[[queue.snapshot.orderedItems valueForKeyPath:@"track.identifier"]
                                        componentsJoinedByString:@","]];
        }
    XCTAssertEqual(permutations.count, 6u);
}

- (void)testDiskMissingCorruptAndCoalescedWrites {
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    SCPlaybackQueueStore *store = [[SCPlaybackQueueStore alloc] initWithURL:url];
    XCTestExpectation *missing = [self expectationWithDescription:@"missing"];
    [store loadWithCompletion:^(NSDictionary *state) {
        XCTAssertNil(state);
        [missing fulfill];
    }];
    [self waitForExpectations:@[ missing ] timeout:3];
    [@"broken" writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil];
    XCTestExpectation *corrupt = [self expectationWithDescription:@"corrupt"];
    [store loadWithCompletion:^(NSDictionary *state) {
        XCTAssertNil(state);
        [corrupt fulfill];
    }];
    [self waitForExpectations:@[ corrupt ] timeout:3];
    for (NSUInteger i = 0; i < 20; i++)
        [store saveState:@{@"value" : @(i)}];
    XCTestExpectation *saved = [self expectationWithDescription:@"latest save"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [store loadWithCompletion:^(NSDictionary *state) {
            XCTAssertEqualObjects(state[@"value"], @19);
            [saved fulfill];
        }];
    });
    [self waitForExpectations:@[ saved ] timeout:4];
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
}

- (void)testManagerRapidNavigationAndOldCallbacks {
    SCQueueTestProvider *provider = [SCQueueTestProvider new];
    SCQueueTestEngine *engine = [SCQueueTestEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:provider engine:engine];
    [manager playQueue:self.tracks atIndex:0 source:@"test"];
    SCResourceCompletion old = provider.callbacks.firstObject;
    for (NSUInteger i = 0; i < 4; i++)
        [manager skipBy:1];
    XCTAssertEqualObjects(manager.snapshot.track.identifier, @"5");
    old(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]);
    XCTAssertEqual(manager.snapshot.state, SCPlaybackResolving);
    for (NSUInteger i = 0; i < 4; i++)
        [manager skipBy:-1];
    XCTAssertEqualObjects(manager.snapshot.track.identifier, @"1");
}

- (void)testManagerEditingDoesNotInvalidateRequest {
    SCQueueTestProvider *provider = [SCQueueTestProvider new];
    SCQueueTestEngine *engine = [SCQueueTestEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:provider engine:engine];
    [manager playQueue:self.tracks atIndex:0 source:@"test"];
    [manager removeQueueItemID:manager.queueSnapshot.originalItems.lastObject.queueItemID];
    [manager toggleShuffle];
    [manager cycleRepeatMode];
    XCTAssertEqual(provider.callbacks.count, 1u);
    [provider completeLatest];
    XCTAssertEqual(engine.preparations, 1u);
    XCTAssertEqualObjects(manager.snapshot.track.identifier, @"1");
}

- (void)testManagerDuplicateAndStaleEnds {
    SCQueueTestProvider *provider = [SCQueueTestProvider new];
    SCQueueTestEngine *engine = [SCQueueTestEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:provider engine:engine];
    [manager playQueue:self.tracks atIndex:0 source:@"test"];
    [provider completeLatest];
    NSUInteger attempt = engine.session;
    [engine.delegate session:attempt changedState:SCAudioEnginePlaying error:nil];
    [engine.delegate session:attempt changedState:SCAudioEngineEnded error:nil];
    [engine.delegate session:attempt changedState:SCAudioEngineEnded error:nil];
    XCTAssertEqualObjects(manager.snapshot.track.identifier, @"2");
    XCTAssertEqual(provider.callbacks.count, 2u);
}

- (void)testManagerPauseBeforeEnd {
    SCQueueTestProvider *provider = [SCQueueTestProvider new];
    SCQueueTestEngine *engine = [SCQueueTestEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:provider engine:engine];
    [manager playQueue:self.tracks atIndex:0 source:@"test"];
    [provider completeLatest];
    [engine.delegate session:engine.session changedState:SCAudioEnginePlaying error:nil];
    [manager pause];
    [engine.delegate session:engine.session changedState:SCAudioEngineEnded error:nil];
    XCTAssertEqualObjects(manager.snapshot.track.identifier, @"1");
    XCTAssertFalse(manager.snapshot.wantsPlayback);
}

- (void)testManagerPreviousSeeksWithoutRequest {
    SCQueueTestProvider *provider = [SCQueueTestProvider new];
    SCQueueTestEngine *engine = [SCQueueTestEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:provider engine:engine];
    [manager playQueue:self.tracks atIndex:0 source:@"test"];
    [provider completeLatest];
    [engine.delegate session:engine.session changedState:SCAudioEnginePlaying error:nil];
    [engine.delegate session:engine.session updatedTime:4 duration:30];
    SCPlaybackQueueSnapshot *snapshot = manager.queueSnapshot;
    [manager skipBy:-1];
    XCTAssertEqual(engine.seeks, 1u);
    XCTAssertEqual(provider.callbacks.count, 1u);
    XCTAssertEqual(manager.queueSnapshot, snapshot);
}

- (void)testListeningCheckpointSurvivesRestartOnce {
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    SCLibraryStore *store = [[SCLibraryStore alloc] initWithDefaults:defaults];
    [store selectAccount:@"first"];
    [store beginListeningToTrack:self.tracks.firstObject];
    [store accumulateListeningTime:10.5];
    [store accumulateListeningTime:2];
    [store checkpointListening];
    XCTAssertEqual(store.pendingOperations.count, 0u);
    store = [[SCLibraryStore alloc] initWithDefaults:defaults];
    [store selectAccount:@"second"];
    XCTAssertEqual(store.pendingOperations.count, 0u);
    [store selectAccount:@"first"];
    NSArray *batch = store.pendingOperations;
    XCTAssertEqual(batch.count, 1u);
    XCTAssertEqualObjects(batch.firstObject[@"listened_ms"], @12500);
    [store selectAccount:@"first"];
    XCTAssertEqualObjects(store.pendingOperations, batch);
    [defaults removePersistentDomainForName:suite];
}

- (void)testManagerFailureStopsWithoutLoop {
    for (NSNumber *code in @[ @(SCResourceUnavailable), @(SCResourceBusinessError) ]) {
        SCQueueTestProvider *provider = [SCQueueTestProvider new];
        SCQueueTestEngine *engine = [SCQueueTestEngine new];
        SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:provider engine:engine];
        [manager playQueue:self.tracks atIndex:0 source:@"test"];
        [manager cycleRepeatMode];
        provider.callbacks.lastObject(
            nil, [NSError errorWithDomain:SCResourceErrorDomain code:code.integerValue userInfo:nil]);
        XCTAssertEqual(manager.snapshot.state, SCPlaybackFailed);
        XCTAssertFalse(manager.snapshot.wantsPlayback);
        XCTAssertEqual(provider.callbacks.count, 1u);
    }
}

- (void)testManagerRestoresPausedAndResumesProgress {
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    SCPlaybackQueueStore *store = [[SCPlaybackQueueStore alloc] initWithURL:url];
    [store saveState:@{@"queue" : self.queue.persistentState, @"progress" : @12, @"source" : @"restored"}];
    XCTestExpectation *written = [self expectationWithDescription:@"written"];
    [store flushWithCompletion:^{
        [written fulfill];
    }];
    [self waitForExpectations:@[ written ] timeout:3];
    SCQueueTestProvider *provider = [SCQueueTestProvider new];
    SCQueueTestEngine *engine = [SCQueueTestEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:provider
                                                                              engine:engine
                                                                          queueStore:store];
    XCTestExpectation *restored = [self expectationWithDescription:@"restored"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{
        XCTAssertEqual(manager.snapshot.state, SCPlaybackPaused);
        XCTAssertFalse(manager.snapshot.wantsPlayback);
        XCTAssertEqual(manager.snapshot.progress, 12);
        XCTAssertEqual(provider.callbacks.count, 0u);
        [manager play];
        XCTAssertEqual(provider.callbacks.count, 1u);
        XCTAssertEqual(manager.snapshot.progress, 12);
        [provider completeLatest];
        XCTAssertEqual(engine.startTime, 12);
        [restored fulfill];
    });
    [self waitForExpectations:@[ restored ] timeout:3];
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
}

- (void)testAccountSwitchDiscardsDelayedRestore {
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    SCPlaybackQueueStore *store = [[SCPlaybackQueueStore alloc] initWithURL:url];
    [store saveState:@{@"queue" : self.queue.persistentState, @"source" : @"previous"}];
    XCTestExpectation *written = [self expectationWithDescription:@"saved original queue"];
    [store flushWithCompletion:^{
        [written fulfill];
    }];
    [self waitForExpectations:@[ written ] timeout:3];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:[SCQueueTestProvider new]
                                                                              engine:[SCQueueTestEngine new]
                                                                          queueStore:store];
    [manager switchQueueToAccount:NSUUID.UUID.UUIDString];
    XCTestExpectation *checked = [self expectationWithDescription:@"previous load finished"];
    [store loadWithCompletion:^(NSDictionary *state) {
        XCTAssertNotNil(state[@"queue"]);
        XCTAssertNil(manager.snapshot.track);
        XCTAssertEqual(manager.queueSnapshot.orderedItems.count, 0u);
        [checked fulfill];
    }];
    [self waitForExpectations:@[ checked ] timeout:3];
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
}

- (void)testLateRestoreDoesNotReplaceUserQueue {
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    SCPlaybackQueueStore *store = [[SCPlaybackQueueStore alloc] initWithURL:url];
    [store saveState:@{@"queue" : self.queue.persistentState, @"progress" : @12}];
    XCTestExpectation *written = [self expectationWithDescription:@"written"];
    [store flushWithCompletion:^{
        [written fulfill];
    }];
    [self waitForExpectations:@[ written ] timeout:3];
    SCQueueTestProvider *provider = [SCQueueTestProvider new];
    SCQueueTestEngine *engine = [SCQueueTestEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:provider
                                                                              engine:engine
                                                                          queueStore:store];
    [manager playQueue:self.tracks atIndex:0 source:@"user"];
    XCTestExpectation *settled = [self expectationWithDescription:@"load settled"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{
        XCTAssertEqualObjects(manager.snapshot.track.identifier, @"1");
        XCTAssertEqualObjects(manager.snapshot.source, @"user");
        [settled fulfill];
    });
    [self waitForExpectations:@[ settled ] timeout:3];
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
}

- (void)testShuffleToggleWhilePriorityPlayingKeepsOrdinaryAnchor {
    [self.queue appendTrack:self.queue.snapshot.currentItem.track playNext:YES];
    [self.queue advanceNaturally:NO];
    NSString *priority = self.current;
    [self.queue setShuffleEnabled:YES];
    [self.queue setShuffleEnabled:NO];
    XCTAssertEqualObjects(self.current, priority);
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"4");
}

- (void)testModeChangeBranchesForwardHistory {
    [self.queue setShuffleEnabled:YES];
    [self.queue advanceNaturally:NO];
    [self.queue advanceNaturally:NO];
    [self.queue previousItem];
    XCTAssertEqualObjects(self.queue.snapshot.currentItem.track.identifier, @"2");
    [self.queue setShuffleEnabled:NO];
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"3");
}

- (void)testHistoryBounded {
    [self.queue setRepeatMode:SCRepeatModeAll];
    for (NSUInteger i = 0; i < 550; i++)
        [self.queue advanceNaturally:NO];
    XCTAssertEqual([self.queue.persistentState[@"history"] count], 500u);
}

- (void)testOverallNetworkFailureDoesNotSkip {
    SCQueueTestProvider *provider = [SCQueueTestProvider new];
    SCQueueTestEngine *engine = [SCQueueTestEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:provider engine:engine];
    [manager playQueue:self.tracks atIndex:0 source:@"test"];
    [manager cycleRepeatMode];
    provider.callbacks.lastObject(
        nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]);
    XCTAssertEqual(manager.snapshot.issue, SCPlaybackIssueNetwork);
    XCTAssertEqualObjects(manager.snapshot.track.identifier, @"1");
    XCTAssertEqual(provider.callbacks.count, 1u);
}

- (void)testMoveToEnd {
    NSString *last = self.order[3];
    [self.queue moveUpcomingItemID:last beforeItemID:nil];
    XCTAssertEqualObjects(self.order.lastObject, last);
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"5");
}

- (void)testHistoryForwardMoveProtected {
    [self.queue advanceNaturally:NO];
    [self.queue previousItem];
    XCTAssertEqual(self.queue.snapshot.historyForwardCount, 1u);
    NSArray *order = self.order;
    [self.queue moveUpcomingItemID:self.order[4] beforeItemID:self.order[3]];
    XCTAssertEqualObjects(self.order, order);
}

- (void)testManagerAddToEmptyStagesPausedWithoutResourceRequest {
    SCQueueTestProvider *provider = [SCQueueTestProvider new];
    SCQueueTestEngine *engine = [SCQueueTestEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:provider engine:engine];
    [manager addTrack:self.tracks.firstObject playNext:NO];
    XCTAssertEqual(manager.snapshot.state, SCPlaybackPaused);
    XCTAssertFalse(manager.snapshot.wantsPlayback);
    XCTAssertEqual(provider.callbacks.count, 0u);
    [manager play];
    XCTAssertEqual(provider.callbacks.count, 1u);
    [provider completeLatest];
    XCTAssertEqual(engine.preparations, 1u);
}

- (void)testStagedPausedNavigationDoesNotAutoplay {
    SCQueueTestProvider *provider = [SCQueueTestProvider new];
    SCQueueTestEngine *engine = [SCQueueTestEngine new];
    SCPlaybackManager *manager = [[SCPlaybackManager alloc] initWithResourceProvider:provider engine:engine];
    [manager addTrack:self.tracks[0] playNext:NO];
    [manager addTrack:self.tracks[1] playNext:NO];
    [manager skipBy:1];
    XCTAssertFalse(manager.snapshot.wantsPlayback);
    [provider completeLatest];
    XCTAssertEqual(engine.preparations, 1u);
    XCTAssertFalse(manager.snapshot.wantsPlayback);
}

- (void)testBatchClearPublishesOneVersion {
    [self.queue appendTrack:self.queue.snapshot.currentItem.track playNext:YES];
    NSUInteger version = self.queue.snapshot.version;
    [self.queue clearUpcoming];
    XCTAssertEqual(self.queue.snapshot.version, version + 1);
    XCTAssertEqual(self.queue.snapshot.originalItems.count, 3u);
    XCTAssertEqual(self.queue.snapshot.upcomingItems.count, 0u);
}

- (void)testRestoreAfterRemovingForwardHistoryAcrossCycle {
    [self.queue setShuffleEnabled:YES];
    [self.queue setRepeatMode:SCRepeatModeAll];
    for (NSUInteger i = 0; i < 5; i++)
        [self.queue advanceNaturally:NO];
    NSString *forward = self.current;
    [self.queue previousItem];
    [self.queue removeItemID:forward];
    SCPlaybackQueueManager *restored = [SCPlaybackQueueManager new];
    XCTAssertTrue([restored restoreState:self.queue.persistentState]);
    XCTAssertEqualObjects(restored.snapshot.currentItem.queueItemID, self.current);
}

- (void)testMixedOperationsPreserveRestorableInvariants {
    SCPlaybackTrack *track = self.queue.snapshot.currentItem.track;
    for (NSUInteger i = 0; i < 200; i++) {
        SCPlaybackQueueSnapshot *snapshot = self.queue.snapshot;
        switch ((i * 7 + i / 11) % 10) {
            case 0:
                [self.queue advanceNaturally:YES];
                break;
            case 1:
                [self.queue previousItem];
                break;
            case 2:
                [self.queue setShuffleEnabled:!snapshot.shuffleEnabled];
                break;
            case 3:
                [self.queue setRepeatMode:(snapshot.repeatMode + 1) % 3];
                break;
            case 4:
                [self.queue appendTrack:track playNext:YES];
                break;
            case 5:
                [self.queue appendTrack:track playNext:NO];
                break;
            case 6:
                if (snapshot.upcomingItems.count)
                    [self.queue removeItemID:snapshot.upcomingItems[0].queueItemID];
                break;
            case 7:
                if (snapshot.upcomingItems.count)
                    [self.queue moveUpcomingItemID:snapshot.upcomingItems[0].queueItemID beforeItemID:nil];
                break;
            case 8:
                if (snapshot.originalItems.count)
                    [self.queue selectItemID:snapshot.originalItems.lastObject.queueItemID];
                break;
            case 9:
                [self.queue clearUpcoming];
                break;
        }
        SCPlaybackQueueManager *restored = [SCPlaybackQueueManager new];
        XCTAssertTrue([restored restoreState:self.queue.persistentState], @"混合操作第%lu步", (unsigned long)i);
        XCTAssertEqualObjects(restored.persistentState, self.queue.persistentState);
    }
}

- (void)testSequentialRepeatAllPreviousAtStart {
    [self.queue replaceTracks:[self.queue.snapshot.originalItems valueForKey:@"track"] index:0];
    [self.queue setRepeatMode:SCRepeatModeAll];
    XCTAssertTrue(self.queue.snapshot.canGoBack);
    XCTAssertEqualObjects([self.queue previousItem].track.identifier, @"5");
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"1");
    XCTAssertEqualObjects([self.queue advanceNaturally:NO].track.identifier, @"2");
}

- (void)testRestorePreservesMissingOptionalMetadata {
    SCTrack *track = [SCTrack new];
    track.identifier = @"no-artwork";
    track.subtitle = @"fallback artist";
    [self.queue replaceTracks:@[ [[SCPlaybackTrack alloc] initWithTrack:track] ] index:0];
    SCPlaybackQueueManager *restored = [SCPlaybackQueueManager new];
    XCTAssertTrue([restored restoreState:self.queue.persistentState]);
    XCTAssertNil(restored.snapshot.currentItem.track.artworkURL);
    XCTAssertNil(restored.snapshot.currentItem.track.artistName);
    XCTAssertNil(restored.snapshot.currentItem.track.albumIdentifier);
    XCTAssertEqualObjects(restored.snapshot.currentItem.track.subtitle, @"fallback artist");
}
@end
