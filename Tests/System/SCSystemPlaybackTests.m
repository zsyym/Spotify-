#import <XCTest/XCTest.h>
#import "SCPlaybackManager.h"

@interface SCSystemTestResource : NSObject <SCResourceProviding>
@end
@implementation SCSystemTestResource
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
@interface SCSystemTestEngine : NSObject <SCAudioEngine>
@property (nonatomic, weak) id<SCAudioEngineDelegate> delegate;
@property (nonatomic) NSUInteger session, prepares;
@property (nonatomic, strong) NSMutableArray *seeks;
@end
@implementation SCSystemTestEngine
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

@interface SCSystemPlaybackTests : XCTestCase
@property (nonatomic, strong) SCPlaybackManager *manager;
@property (nonatomic, strong) SCSystemTestEngine *engine;
@end
@implementation SCSystemPlaybackTests
- (void)setUp {
    self.engine = [SCSystemTestEngine new];
    self.manager = [[SCPlaybackManager alloc] initWithResourceProvider:[SCSystemTestResource new] engine:self.engine];
    SCTrack *a = [SCTrack new];
    a.identifier = @"1";
    a.title = @"A";
    SCTrack *b = [SCTrack new];
    b.identifier = @"2";
    b.title = @"B";
    [self.manager playQueue:@[ a, b ] atIndex:0 source:@"test"];
    [self.engine.delegate session:self.engine.session changedState:SCAudioEngineReady error:nil];
    [self.engine.delegate session:self.engine.session changedState:SCAudioEnginePlaying error:nil];
    [self.engine.delegate session:self.engine.session updatedTime:6 duration:30];
}

- (void)testInterruptionPauses {
    [self.manager beginSystemInterruption];
    XCTAssertFalse(self.manager.snapshot.wantsPlayback);
}

- (void)testResumeAllowed {
    [self.manager beginSystemInterruption];
    [self.manager endSystemInterruptionShouldResume:YES];
    XCTAssertTrue(self.manager.snapshot.wantsPlayback);
}

- (void)testResumeDenied {
    [self.manager beginSystemInterruption];
    [self.manager endSystemInterruptionShouldResume:NO];
    XCTAssertFalse(self.manager.snapshot.wantsPlayback);
}

- (void)testUserPauseDuringInterruptionWins {
    [self.manager beginSystemInterruption];
    [self.manager pause];
    [self.manager endSystemInterruptionShouldResume:YES];
    XCTAssertFalse(self.manager.snapshot.wantsPlayback);
}

- (void)testTrackSwitchInvalidatesResume {
    [self.manager beginSystemInterruption];
    [self.manager skipBy:1];
    [self.manager pause];
    [self.manager endSystemInterruptionShouldResume:YES];
    XCTAssertFalse(self.manager.snapshot.wantsPlayback);
    XCTAssertEqualObjects(self.manager.snapshot.track.identifier, @"2");
}

- (void)testDuplicateBeginDoesNotReplaceContext {
    [self.manager beginSystemInterruption];
    [self.manager beginSystemInterruption];
    [self.manager endSystemInterruptionShouldResume:YES];
    XCTAssertTrue(self.manager.snapshot.wantsPlayback);
}

- (void)testEndWithoutBeginDoesNotPlay {
    [self.manager pause];
    [self.manager endSystemInterruptionShouldResume:YES];
    XCTAssertFalse(self.manager.snapshot.wantsPlayback);
}

- (void)testPausedBeforeInterruptionStaysPaused {
    [self.manager pause];
    [self.manager beginSystemInterruption];
    [self.manager endSystemInterruptionShouldResume:YES];
    XCTAssertFalse(self.manager.snapshot.wantsPlayback);
}

- (void)testResetPreservesPositionAndDoesNotAutoPlay {
    [self.manager resetSystemMediaServices];
    XCTAssertFalse(self.manager.snapshot.wantsPlayback);
    XCTAssertEqual(self.manager.snapshot.progress, 6);
    XCTAssertFalse(self.manager.snapshot.hasResource);
    [self.manager play];
    XCTAssertTrue(self.manager.snapshot.wantsPlayback);
}

- (void)testOldEngineTimeAfterResetIgnored {
    NSUInteger old = self.engine.session;
    [self.manager resetSystemMediaServices];
    [self.engine.delegate session:old updatedTime:29 duration:30];
    XCTAssertEqual(self.manager.snapshot.progress, 6);
}

- (void)testExplicitShuffleIsIdempotent {
    [self.manager setSystemShuffleEnabled:YES];
    [self.manager setSystemShuffleEnabled:YES];
    XCTAssertTrue(self.manager.queueSnapshot.shuffleEnabled);
}

- (void)testExplicitRepeatIsIdempotent {
    [self.manager setSystemRepeatMode:SCRepeatModeOne];
    [self.manager setSystemRepeatMode:SCRepeatModeOne];
    XCTAssertEqual(self.manager.queueSnapshot.repeatMode, SCRepeatModeOne);
}

- (void)testInvalidRepeatIgnored {
    [self.manager setSystemRepeatMode:99];
    XCTAssertEqual(self.manager.queueSnapshot.repeatMode, SCRepeatModeOff);
}

@end
