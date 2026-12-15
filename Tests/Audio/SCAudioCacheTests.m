#import <XCTest/XCTest.h>
#import "SCAudioResourceLoader.h"
#import "SCAudioRangeDownloader.h"
#import "SCDiskCache.h"
#import "SCPlaybackResource.h"
#import "SCAVPlayerAudioEngine.h"

static NSData *SCTestWAV(void) {
    static NSData *wave;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // 20 秒、16 kHz、单声道 PCM，跨三个分片。
        uint32_t bytes = 640000;
        uint8_t header[44] = {'R', 'I', 'F', 'F', 0,  0, 0,   0,   'W', 'A', 'V', 'E', 'f', 'm', 't',
                              ' ', 16,  0,   0,   0,  1, 0,   1,   0,   128, 62,  0,   0,   0,   125,
                              0,   0,   2,   0,   16, 0, 'd', 'a', 't', 'a', 0,   0,   0,   0};
        uint32_t fileSize = bytes + 36;
        memcpy(header + 4, &fileSize, 4);
        memcpy(header + 40, &bytes, 4);
        NSMutableData *data = [NSMutableData dataWithBytes:header length:44];
        for (uint32_t i = 0; i < bytes / 2; i++) {
            int16_t sample = (int16_t)(512 * sin(2 * M_PI * 220 * i / 16000));
            [data appendBytes:&sample length:2];
        }
        wave = data.copy;
    });
    return wave;
}

@interface SCAudioFixtureProtocol : NSURLProtocol
@end

@implementation SCAudioFixtureProtocol

#pragma mark - Public Methods

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return [request.URL.host isEqual:@"fixture.invalid"];
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}
- (void)stopLoading {
}
- (void)startLoading {
    NSString *mode = self.request.URL.lastPathComponent;
    NSData *wave = SCTestWAV();
    long long start = 0, end = 0;
    NSString *header = [self.request valueForHTTPHeaderField:@"Range"];
    if (!header || sscanf(header.UTF8String, "bytes=%lld-%lld", &start, &end) != 2 || start < 0 || end < start ||
        end >= (long long)wave.length) {
        [self.client URLProtocol:self
                didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadURL userInfo:nil]];
        return;
    }
    NSString *version = [mode isEqual:@"v2"] ? @"\"two\"" : @"\"one\"";
    if ([mode isEqual:@"weak"])
        version = @"W/\"one\"";
    if ([mode isEqual:@"changed"] && end > 1)
        version = @"\"changed\"";
    NSInteger status = [mode integerValue] ?: 206;
    if (end > 1 && ![[self.request valueForHTTPHeaderField:@"If-Range"] isEqual:@"\"one\""] && ![mode isEqual:@"v2"])
        status = 400;
    NSString *range = [NSString stringWithFormat:@"bytes %lld-%lld/%lu", start, end, (unsigned long)wave.length];
    NSUInteger length = end - start + 1;
    NSDictionary *fields = @{
        @"Content-Range" : [mode isEqual:@"wrong"] ? @"bytes 8-9/100" : range,
        @"Content-Length" : @(length).stringValue,
        @"Content-Type" : @"audio/wav",
        @"ETag" : version,
        @"Cache-Control" : [mode isEqual:@"private"] ? @"no-store" : @"public"
    };
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL
                                                              statusCode:status
                                                             HTTPVersion:@"HTTP/1.1"
                                                            headerFields:fields];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    if ([mode isEqual:@"short"])
        length--;
    for (NSUInteger offset = 0; offset < length; offset += 32768) {
        [self.client URLProtocol:self
                     didLoadData:[wave subdataWithRange:NSMakeRange(start + offset, MIN(32768u, length - offset))]];
    }
    [self.client URLProtocolDidFinishLoading:self];
}

@end

/// 记录每次交付的真正字节，补足 AVPlayer 黑盒测试只看播放时间的局限。
@interface SCRecordingRequest : NSObject
@property (nonatomic, strong) NSURLRequest *request;
@property (nonatomic, assign) int64_t requestedOffset, currentOffset;
@property (nonatomic, assign) NSInteger requestedLength;
@property (nonatomic, assign) BOOL requestsAllDataToEndOfResource;
@property (nonatomic, assign, getter=isCancelled) BOOL cancelled;
@property (nonatomic, assign, getter=isFinished) BOOL finished;
@property (nonatomic, strong) NSMutableData *received;
@property (nonatomic, strong) XCTestExpectation *done;
@property (nonatomic, strong) NSError *error;
@end

@implementation SCRecordingRequest

#pragma mark - Lifecycle

- (instancetype)initWithURL:(NSURL *)url start:(int64_t)start length:(NSInteger)length {
    if ((self = [super init])) {
        _request = [NSURLRequest requestWithURL:url];
        _requestedOffset = start;
        _currentOffset = start;
        _requestedLength = length;
        _requestsAllDataToEndOfResource = length == 0;
        _received = [NSMutableData new];
    }
    return self;
}

#pragma mark - Public Methods

- (void)respondWithData:(NSData *)data {
    [self.received appendData:data];
    self.currentOffset += data.length;
}

- (void)finishLoading {
    self.finished = YES;
    [self.done fulfill];
}

- (void)finishLoadingWithError:(NSError *)error {
    self.error = error;
    [self finishLoading];
}

#pragma mark - Getters

- (id)contentInformationRequest {
    return nil;
}
- (id)dataRequest {
    return self;
}
@end

@interface SCFixtureResource : NSObject
@property (nonatomic, copy) NSURL *audioURL;
@property (nonatomic, copy) NSString *trackID, *format, *encoding;
@property (nonatomic, copy) NSNumber *trialStart, *trialEnd;
@property (nonatomic, copy) NSDate *reuseUntil;
@property (nonatomic, assign) SCResourceAccess access;
@property (nonatomic, assign) SCAudioQuality actualQuality;
@end

@implementation SCFixtureResource

@end

@interface SCFixtureEngine : SCAVPlayerAudioEngine
@property (nonatomic, strong) SCAudioSegmentStore *fixtureStore;
@property (nonatomic, assign) NSUInteger fallbackCount;
@property (nonatomic, strong) NSURLSessionConfiguration *configuration;
@end

@implementation SCFixtureEngine

#pragma mark - Public Methods

- (void)prepareURL:(NSURL *)url
        trialStart:(NSTimeInterval)trialStart
     durationLimit:(NSTimeInterval)limit
         startTime:(NSTimeInterval)start
           session:(NSUInteger)session {
    // 截获直连，避免测试发出外部网络请求。
    self.fallbackCount++;
    [self stop];
}

#pragma mark - Private Methods

- (SCAudioResourceLoader *)loaderForURL:(NSURL *)url identity:(NSString *)identity {
    return [[SCAudioResourceLoader alloc] initWithURL:url
                                             identity:identity
                                                store:self.fixtureStore
                                        configuration:self.configuration];
}

@end

@interface SCAudioCacheTests : XCTestCase
@property (nonatomic, strong) SCAudioSegmentStore *store;
@property (nonatomic, strong) NSURL *root;
@property (nonatomic, strong) NSURLSessionConfiguration *configuration;
@end

@implementation SCAudioCacheTests

#pragma mark - Lifecycle

- (void)setUp {
    [super setUp];
    self.root = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    SCDiskCacheConfiguration *policy = [SCDiskCacheConfiguration configurationWithDirectoryURL:self.root];
    policy.inlineThreshold = 0;
    self.store = [[SCAudioSegmentStore alloc] initWithDisk:[[SCDiskCache alloc] initWithConfiguration:policy]];
    self.configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    self.configuration.protocolClasses = @[ SCAudioFixtureProtocol.class ];
}

- (void)tearDown {
    self.store = nil;
    [NSFileManager.defaultManager removeItemAtURL:self.root error:nil];
    [super tearDown];
}

#pragma mark - Public Methods

- (void)testBoundsAndHeaders {
    XCTAssertNil([SCAudioByteRange rangeFrom:-1 length:1]);
    XCTAssertNil([SCAudioByteRange rangeFrom:0 length:0]);
    XCTAssertNil([SCAudioByteRange rangeFrom:INT64_MAX length:1]);
    XCTAssertEqual([SCAudioByteRange rangeFrom:INT64_MAX - 1 length:1].end, INT64_MAX);
    SCAudioByteRange *range = [SCAudioByteRange rangeFrom:262144 length:262144];
    XCTAssertEqualObjects(range.rangeHeader, @"bytes=262144-524287");
    XCTAssertNil([range intersection:[SCAudioByteRange rangeFrom:524288 length:8]]);
}

- (void)testMergeAndMissing {
    SCAudioRangeSet *set = [SCAudioRangeSet new];
    for (NSNumber *start in @[ @300, @0, @150, @150 ])
        [set addRange:[SCAudioByteRange rangeFrom:start.longLongValue length:100]];
    SCAudioByteRange *request = [SCAudioByteRange rangeFrom:50 length:300];
    NSArray<SCAudioByteRange *> *gaps = [set missingInRange:request];
    XCTAssertEqual(gaps.count, 2u);
    XCTAssertEqualObjects(gaps.firstObject.rangeHeader, @"bytes=100-149");
    XCTAssertEqualObjects(gaps.lastObject.rangeHeader, @"bytes=250-299");
    [set addRange:[SCAudioByteRange rangeFrom:80 length:240]];
    [set addRange:[SCAudioByteRange rangeFrom:400 length:1]];
    XCTAssertEqual(set.ranges.count, 1u);
    XCTAssertEqual(set.ranges.firstObject.end, 401);
    XCTAssertEqual([set missingInRange:request].count, 0u);
}

- (void)testClearAndTruncatedWrite {
    SCAudioByteRange *range = [SCAudioByteRange rangeFrom:0 length:4];
    NSUInteger generation = self.store.generation;
    [self.store storeData:NSData.data identity:@"a" range:range generation:generation];
    XCTAssertNil([self.store dataForIdentity:@"a" range:range]);
    NSData *four = [SCTestWAV() subdataWithRange:NSMakeRange(0, 4)];
    [self.store storeData:four identity:@"a" range:range generation:generation];
    NSData *held = [self.store dataForIdentity:@"a" range:range];
    XCTAssertEqualObjects(held, four);
    XCTestExpectation *done = [self expectationWithDescription:@"clear"];
    [self.store clearWithCompletion:^{
        [done fulfill];
    }];
    [self waitForExpectationsWithTimeout:3 handler:nil];
    [self.store storeData:four identity:@"a" range:range generation:generation];
    XCTAssertNil([self.store dataForIdentity:@"a" range:range]);
    XCTAssertEqualObjects(held, four);
}

- (void)testRejectsInvalidResponses {
    for (NSString *mode in @[ @"200", @"416", @"401", @"403", @"wrong", @"weak", @"private", @"short", @"changed" ]) {
        NSURL *url = [NSURL URLWithString:[@"https://fixture.invalid/" stringByAppendingString:mode]];
        dispatch_queue_t queue = dispatch_queue_create("test.range", DISPATCH_QUEUE_SERIAL);
        SCAudioRangeDownloader *downloader = [[SCAudioRangeDownloader alloc] initWithURL:url
                                                                                identity:@"test"
                                                                           configuration:self.configuration
                                                                                   queue:queue];
        XCTestExpectation *done = [self expectationWithDescription:mode];
        BOOL changed = [mode isEqual:@"changed"];
        SCAudioCacheMetadata *metadata =
            changed ? [[SCAudioCacheMetadata alloc] initWithIdentity:@"test"
                                                         contentType:@"com.microsoft.waveform-audio"
                                                                etag:@"\"one\""
                                                              length:SCTestWAV().length]
                    : nil;
        dispatch_async(queue, ^{
            [downloader download:[SCAudioByteRange rangeFrom:0 length:changed ? 8 : 2]
                        metadata:metadata
                        progress:nil
                      completion:^(NSData *data, SCAudioCacheMetadata *info, NSError *error) {
                          XCTAssertNil(data);
                          XCTAssertNil(info);
                          XCTAssertNotNil(error, @"%@", mode);
                          if (mode.integerValue == 401 || mode.integerValue == 403)
                              XCTAssertEqual(error.code, NSURLErrorUserAuthenticationRequired);
                          [downloader invalidate];
                          [done fulfill];
                      }];
        });
        [self waitForExpectationsWithTimeout:3 handler:nil];
    }
}

- (void)testCrossSegmentOrderingAndCancellation {
    SCAudioResourceLoader *loader = [[SCAudioResourceLoader alloc] initWithURL:[self fixture].audioURL
                                                                      identity:@"cross"
                                                                         store:self.store
                                                                 configuration:self.configuration];
    AVAssetResourceLoader *delegate = loader.asset.resourceLoader;
    SCRecordingRequest *cross = [[SCRecordingRequest alloc] initWithURL:loader.asset.URL
                                                                  start:192 * 1024
                                                                 length:384 * 1024];
    SCRecordingRequest *tail = [[SCRecordingRequest alloc] initWithURL:loader.asset.URL start:620000 length:0];
    SCRecordingRequest *cancelled = [[SCRecordingRequest alloc] initWithURL:loader.asset.URL start:0 length:1024];
    cross.done = [self expectationWithDescription:@"cross"];
    tail.done = [self expectationWithDescription:@"tail"];
    dispatch_async(delegate.delegateQueue, ^{
        for (SCRecordingRequest *request in @[ cross, tail, cancelled ])
            XCTAssertTrue([loader resourceLoader:delegate shouldWaitForLoadingOfRequestedResource:(id)request]);
        cancelled.cancelled = YES;
        [loader resourceLoader:delegate didCancelLoadingRequest:(id)cancelled];
    });
    [self waitForExpectationsWithTimeout:5 handler:nil];
    XCTAssertNil(cross.error);
    XCTAssertNil(tail.error);
    XCTAssertEqualObjects(cross.received, [SCTestWAV() subdataWithRange:NSMakeRange(192 * 1024, 384 * 1024)]);
    XCTAssertEqualObjects(tail.received,
                          [SCTestWAV() subdataWithRange:NSMakeRange(620000, SCTestWAV().length - 620000)]);
    XCTAssertEqual(cancelled.received.length, 0u);
    XCTAssertFalse(cancelled.finished);
    XCTAssertEqual(loader.networkBytes, SCTestWAV().length + 2);
    [loader invalidate];
}

- (void)testCancelledProbeDoesNotDeliver {
    SCAudioResourceLoader *loader = [[SCAudioResourceLoader alloc] initWithURL:[self fixture].audioURL
                                                                      identity:@"cancel"
                                                                         store:self.store
                                                                 configuration:self.configuration];
    AVAssetResourceLoader *delegate = loader.asset.resourceLoader;
    SCRecordingRequest *old = [[SCRecordingRequest alloc] initWithURL:loader.asset.URL start:10 length:100];
    SCRecordingRequest *next = [[SCRecordingRequest alloc] initWithURL:loader.asset.URL start:20 length:100];
    next.done = [self expectationWithDescription:@"new"];
    dispatch_async(delegate.delegateQueue, ^{
        [loader resourceLoader:delegate shouldWaitForLoadingOfRequestedResource:(id)old];
        old.cancelled = YES;
        [loader resourceLoader:delegate didCancelLoadingRequest:(id)old];
        [loader resourceLoader:delegate shouldWaitForLoadingOfRequestedResource:(id)next];
    });
    [self waitForExpectationsWithTimeout:3 handler:nil];
    XCTAssertEqual(old.received.length, 0u);
    XCTAssertFalse(old.finished);
    XCTAssertEqualObjects(next.received, [SCTestWAV() subdataWithRange:NSMakeRange(20, 100)]);
    [loader invalidate];
}

- (void)testIdentityAndAccess {
    SCFixtureResource *fixture = [self fixture];
    SCPlaybackResource *resource = (id)fixture;
    NSString *key = [SCAudioCache identityForResource:resource url:fixture.audioURL];
    XCTAssertNotNil(key);
    XCTAssertEqualObjects(
        key,
        [SCAudioCache identityForResource:resource url:[NSURL URLWithString:@"https://fixture.invalid/v1?token=new"]]);
    fixture.actualQuality = SCAudioQualityHigher;
    XCTAssertNotEqualObjects(key, [SCAudioCache identityForResource:resource url:fixture.audioURL]);
    fixture.access = SCResourceAccessTrial;
    XCTAssertNil([SCAudioCache identityForResource:resource url:fixture.audioURL]);
    fixture.access = SCResourceAccessUnspecified;
    XCTAssertNil([SCAudioCache identityForResource:resource url:fixture.audioURL]);
    fixture.access = SCResourceAccessFullCandidate;
    fixture.reuseUntil = NSDate.distantPast;
    XCTAssertNil([SCAudioCache identityForResource:resource url:fixture.audioURL]);
}

- (void)testFallbackAndAuthorization {
    for (NSString *mode in @[ @"200", @"403" ]) {
        SCFixtureEngine *engine = [SCFixtureEngine new];
        engine.fixtureStore = self.store;
        engine.configuration = self.configuration;
        SCFixtureResource *fixture = [self fixture];
        fixture.audioURL = [NSURL URLWithString:[@"https://fixture.invalid/" stringByAppendingString:mode]];
        [engine prepareResource:(id)fixture startTime:0 session:1];
        [engine play];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
        while (deadline.timeIntervalSinceNow > 0 && [engine valueForKey:@"audioLoader"])
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        XCTAssertNil([engine valueForKey:@"audioLoader"]);
        XCTAssertEqual(engine.fallbackCount, [mode isEqual:@"200"] ? 1u : 0u);
        [engine stop];
    }
}

- (void)testEngineRapidSeekResumesAndStops {
    SCFixtureEngine *engine = [SCFixtureEngine new];
    engine.fixtureStore = self.store;
    engine.configuration = self.configuration;
    AVPlayer *player = [engine valueForKey:@"player"];
    player.muted = YES;
    [engine prepareResource:(id)[self fixture] startTime:0 session:7];
    [engine play];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (deadline.timeIntervalSinceNow > 0 && !(CMTimeGetSeconds(player.currentTime) > 0.05))
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    XCTAssertNotNil([engine valueForKey:@"audioLoader"]);
    XCTAssertGreaterThan(CMTimeGetSeconds(player.currentTime), 0.05);
    [engine seekTo:3];
    XCTestExpectation *done = [self expectationWithDescription:@"engine seek"];
    [engine seekTo:17
        completion:^(BOOL finished) {
            XCTAssertTrue(finished);
            [done fulfill];
        }];
    [self waitForExpectationsWithTimeout:5 handler:nil];
    deadline = [NSDate dateWithTimeIntervalSinceNow:2];
    while (deadline.timeIntervalSinceNow > 0 && !(CMTimeGetSeconds(player.currentTime) > 17.1))
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    XCTAssertGreaterThan(CMTimeGetSeconds(player.currentTime), 17.1);
    XCTAssertGreaterThan(player.rate, 0);
    [engine stop];
    XCTAssertNil(player.currentItem);
    XCTAssertNil([engine valueForKey:@"audioLoader"]);
}

- (void)testColdWarmAndNewVersion {
    SCAudioResourceLoader *cold = [self play:@"v1"];
    XCTAssertGreaterThan(cold.networkBytes, 2u);
    SCAudioResourceLoader *warm = [self play:@"v1"];
    XCTAssertGreaterThan(warm.cacheBytes, 0u);
    XCTAssertLessThan(warm.networkBytes, cold.networkBytes);
    SCAudioResourceLoader *changed = [self play:@"v2"];
    XCTAssertGreaterThan(changed.networkBytes, 2u);
}

#pragma mark - Private Methods

- (SCFixtureResource *)fixture {
    SCFixtureResource *fixture = [SCFixtureResource new];
    fixture.audioURL = [NSURL URLWithString:@"https://fixture.invalid/v1"];
    fixture.trackID = @"42";
    fixture.format = @"wav";
    fixture.access = SCResourceAccessFullCandidate;
    fixture.actualQuality = SCAudioQualityStandard;
    return fixture;
}

- (SCAudioResourceLoader *)play:(NSString *)version {
    NSURL *url = [NSURL URLWithString:[@"https://fixture.invalid/" stringByAppendingString:version]];
    SCAudioResourceLoader *loader = [[SCAudioResourceLoader alloc] initWithURL:url
                                                                      identity:@"track"
                                                                         store:self.store
                                                                 configuration:self.configuration];
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:loader.asset];
    AVPlayer *player = [AVPlayer playerWithPlayerItem:item];
    player.muted = YES;
    NSTimeInterval start = NSProcessInfo.processInfo.systemUptime;
    [player play];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (deadline.timeIntervalSinceNow > 0 && item.status != AVPlayerItemStatusFailed &&
           !(CMTimeGetSeconds(player.currentTime) > 0.02)) {
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    XCTAssertEqual(item.status, AVPlayerItemStatusReadyToPlay, @"%@ %@", item.error, loader.loadingError);
    XCTAssertGreaterThan(CMTimeGetSeconds(player.currentTime), 0.02);
    NSTimeInterval seek = NSProcessInfo.processInfo.systemUptime;
    XCTestExpectation *done = [self expectationWithDescription:@"seek"];
    [player pause];
    XCTAssertEqualWithAccuracy(CMTimeGetSeconds(item.duration), 20, 0.01);
    [player seekToTime:CMTimeMakeWithSeconds(3, 600)];
    [item cancelPendingSeeks];
    [player seekToTime:CMTimeMakeWithSeconds(17, 600)
          toleranceBefore:kCMTimeZero
           toleranceAfter:kCMTimeZero
        completionHandler:^(BOOL finished) {
            XCTAssertTrue(finished);
            [done fulfill];
        }];
    [self waitForExpectationsWithTimeout:5 handler:nil];
    deadline = [NSDate dateWithTimeIntervalSinceNow:2];
    while (deadline.timeIntervalSinceNow > 0 && CMTimeGetSeconds(player.currentTime) < 16.5) {
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    XCTAssertEqualWithAccuracy(CMTimeGetSeconds(player.currentTime), 17, 0.5);
    NSLog(@"Task18 %@ start=%.1fms seek=%.1fms network=%lu cache=%lu",
          version,
          (seek - start) * 1000,
          (NSProcessInfo.processInfo.systemUptime - seek) * 1000,
          (unsigned long)loader.networkBytes,
          (unsigned long)loader.cacheBytes);
    [player pause];
    [player replaceCurrentItemWithPlayerItem:nil];
    [loader invalidate];
    return loader;
}

@end
