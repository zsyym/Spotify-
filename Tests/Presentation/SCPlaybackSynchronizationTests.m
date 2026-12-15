#import <XCTest/XCTest.h>
#import "SCPlaybackManager.h"

@interface SCSyncResource : NSObject <SCResourceProviding>
@end
@implementation SCSyncResource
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
@interface SCSyncEngine : NSObject <SCAudioEngine>
@property (nonatomic, weak) id<SCAudioEngineDelegate> delegate;
@property (nonatomic) NSUInteger session, prepares;
@property (nonatomic, strong) NSMutableArray *seeks;
@end
@implementation SCSyncEngine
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
    [self.seeks addObject:[completion copy]];
}
@end

@interface SCPlaybackSynchronizationTests : XCTestCase
@property (nonatomic, strong) SCPlaybackManager *manager;
@property (nonatomic, strong) SCSyncEngine *engine;
@property (nonatomic, strong) SCTrack *track;
@end
@implementation SCPlaybackSynchronizationTests
- (void)setUp {
    self.engine = [SCSyncEngine new];
    self.manager = [[SCPlaybackManager alloc] initWithResourceProvider:[SCSyncResource new] engine:self.engine];
    self.track = [SCTrack new];
    self.track.identifier = @"347230";
    self.track.title = @"同步测试";
}
- (void)ready {
    [self.manager playQueue:@[ self.track, self.track ] atIndex:0 source:@"测试队列"];
    [self.engine.delegate session:self.engine.session changedState:SCAudioEngineReady error:nil];
    [self.engine.delegate session:self.engine.session updatedTime:1 duration:30];
}
- (void)testInitialObservationIsImmediate {
    __block NSUInteger calls = 0;
    SCPlaybackObservation *token =
        [[SCPlaybackObservation alloc] initWithManager:self.manager
                                               handler:^(SCPlaybackSnapshot *s, SCPlaybackChanges c) {
                                                   calls++;
                                                   XCTAssertTrue(NSThread.isMainThread);
                                                   XCTAssertEqual(c, SCPlaybackChangeAll);
                                               }];
    XCTAssertEqual(calls, 1u);
    [token invalidate];
}
- (void)testProgressKeepsQueueSnapshotAndDoesNotFlagArtwork {
    [self ready];
    SCPlaybackSnapshot *old = self.manager.snapshot;
    SCPlaybackQueueSnapshot *queue = old.queueSnapshot;
    [self.engine.delegate session:self.engine.session updatedTime:2 duration:30];
    XCTAssertEqual(queue, self.manager.snapshot.queueSnapshot);
    XCTAssertEqual(SCPlaybackChangesBetween(old, self.manager.snapshot), SCPlaybackChangeProgress);
}
- (void)testIdenticalStateProducesNoChanges {
    XCTAssertEqual(SCPlaybackChangesBetween(self.manager.snapshot, self.manager.snapshot), 0u);
}
- (void)testInvalidationStopsDelivery {
    __block NSUInteger count = 0;
    SCPlaybackObservation *token =
        [[SCPlaybackObservation alloc] initWithManager:self.manager
                                               handler:^(SCPlaybackSnapshot *s, SCPlaybackChanges c) {
                                                   count++;
                                               }];
    [token invalidate];
    [self ready];
    XCTAssertEqual(count, 1u);
}
- (void)testReleasedTokenStopsDelivery {
    __block NSUInteger count = 0;
    @autoreleasepool {
        __unused SCPlaybackObservation *token =
            [[SCPlaybackObservation alloc] initWithManager:self.manager
                                                   handler:^(SCPlaybackSnapshot *s, SCPlaybackChanges c) {
                                                       count++;
                                                   }];
    }
    [self ready];
    XCTAssertEqual(count, 1u);
}
- (void)testObservationCanReenterPauseWithoutLosingOrder {
    __block NSMutableArray *versions = [NSMutableArray new];
    SCPlaybackManager *manager = self.manager;
    SCPlaybackObservation *token =
        [[SCPlaybackObservation alloc] initWithManager:manager
                                               handler:^(SCPlaybackSnapshot *s, SCPlaybackChanges c) {
                                                   [versions addObject:@(s.version)];
                                                   if (s.state == SCPlaybackResolving && s.wantsPlayback)
                                                       [manager pause];
                                               }];
    [self ready];
    for (NSUInteger i = 1; i < versions.count; i++)
        XCTAssertTrue([versions[i] unsignedIntegerValue] > [versions[i - 1] unsignedIntegerValue]);
    XCTAssertFalse(manager.snapshot.wantsPlayback);
    [token invalidate];
}
- (void)testObserverCanRemoveAnotherObserverDuringDelivery {
    __block SCPlaybackObservation *second = nil;
    __block NSUInteger calls = 0;
    SCPlaybackObservation *first =
        [[SCPlaybackObservation alloc] initWithManager:self.manager
                                               handler:^(SCPlaybackSnapshot *s, SCPlaybackChanges c) {
                                                   if (s.track)
                                                       [second invalidate];
                                               }];
    second = [[SCPlaybackObservation alloc] initWithManager:self.manager
                                                    handler:^(SCPlaybackSnapshot *s, SCPlaybackChanges c) {
                                                        calls++;
                                                    }];
    [self ready];
    XCTAssertLessThanOrEqual(calls, 2u);
    [first invalidate];
    [second invalidate];
}
- (void)testOldSessionTimeCannotOverwriteCurrent {
    [self ready];
    NSUInteger old = self.engine.session;
    [self.manager skipBy:1];
    SCPlaybackSnapshot *state = self.manager.snapshot;
    [self.engine.delegate session:old updatedTime:28 duration:30];
    XCTAssertEqual(self.manager.snapshot, state);
}
- (void)testDuplicateResourceHasDistinctCurrentQueueIdentity {
    [self ready];
    NSString *old = self.manager.queueSnapshot.currentItem.queueItemID;
    [self.manager skipBy:1];
    XCTAssertNotEqualObjects(old, self.manager.queueSnapshot.currentItem.queueItemID);
    XCTAssertEqualObjects(self.manager.snapshot.track.identifier, self.track.identifier);
}
- (void)testBufferOnlyHasBufferDifference {
    [self ready];
    SCPlaybackSnapshot *old = self.manager.snapshot;
    [self.engine.delegate session:self.engine.session updatedBuffer:15];
    XCTAssertEqualWithAccuracy(self.manager.snapshot.bufferedTime, 15, 0.01);
    XCTAssertEqual(SCPlaybackChangesBetween(old, self.manager.snapshot), SCPlaybackChangeBuffer);
}
- (void)testBufferClampedToTrialDuration {
    [self ready];
    [self.engine.delegate session:self.engine.session updatedBuffer:100];
    XCTAssertEqual(self.manager.snapshot.bufferedTime, 30);
}
- (void)testOldBufferIgnored {
    [self ready];
    NSUInteger old = self.engine.session;
    [self.manager skipBy:1];
    [self.engine.delegate session:old updatedBuffer:29];
    XCTAssertEqual(self.manager.snapshot.bufferedTime, 0);
}
- (void)testInvalidMediaTimeIgnored {
    [self ready];
    SCPlaybackSnapshot *old = self.manager.snapshot;
    [self.engine.delegate session:self.engine.session updatedTime:NAN duration:30];
    XCTAssertEqual(old, self.manager.snapshot);
}
- (void)testPreviousAvailabilityChangesAtThreshold {
    [self ready];
    SCPlaybackSnapshot *old = self.manager.snapshot;
    [self.engine.delegate session:self.engine.session updatedTime:4 duration:30];
    XCTAssertTrue(SCPlaybackChangesBetween(old, self.manager.snapshot) & SCPlaybackChangeControls);
}
- (void)testLateSeekCannotCompleteNewerSeek {
    [self ready];
    [self.manager seekTo:10];
    [self.manager seekTo:20];
    XCTAssertTrue(self.manager.snapshot.seeking);
    void (^first)(BOOL) = self.engine.seeks[0];
    first(YES);
    XCTAssertTrue(self.manager.snapshot.seeking);
    void (^second)(BOOL) = self.engine.seeks[1];
    second(NO);
    XCTAssertFalse(self.manager.snapshot.seeking);
    XCTAssertEqual(self.manager.snapshot.issue, SCPlaybackIssueSeek);
}
- (void)testSeekResultAfterTrackChangeIgnored {
    [self ready];
    [self.manager seekTo:10];
    void (^completion)(BOOL) = self.engine.seeks.firstObject;
    [self.manager skipBy:1];
    SCPlaybackSnapshot *old = self.manager.snapshot;
    completion(NO);
    XCTAssertEqual(old, self.manager.snapshot);
}
- (void)testQueueModeDiffDoesNotFlagTrack {
    [self ready];
    SCPlaybackSnapshot *old = self.manager.snapshot;
    [self.manager toggleShuffle];
    SCPlaybackChanges changes = SCPlaybackChangesBetween(old, self.manager.snapshot);
    XCTAssertTrue(changes & SCPlaybackChangeQueue);
    XCTAssertFalse(changes & SCPlaybackChangeTrack);
}
- (void)testObserverOwnerCanDeallocate {
    __weak NSObject *weakOwner;
    SCPlaybackObservation *token;
    @autoreleasepool {
        NSObject *owner = [NSObject new];
        weakOwner = owner;
        __weak NSObject *weak = owner;
        token = [[SCPlaybackObservation alloc] initWithManager:self.manager
                                                       handler:^(SCPlaybackSnapshot *s, SCPlaybackChanges c) {
                                                           __unused NSObject *value = weak;
                                                       }];
    }
    XCTAssertNil(weakOwner);
    [token invalidate];
}
- (void)testStopClearsBufferedRange {
    [self ready];
    [self.engine.delegate session:self.engine.session updatedBuffer:20];
    [self.manager stop];
    XCTAssertEqual(self.manager.snapshot.bufferedTime, 0);
}
- (void)testNewResourceAttemptClearsOldBufferedRange {
    [self ready];
    [self.engine.delegate session:self.engine.session updatedBuffer:20];
    [self.manager resolveCurrentResourceWithQuality:SCAudioQualityHigher];
    XCTAssertEqual(self.manager.snapshot.bufferedTime, 0);
}
@end
