#import <XCTest/XCTest.h>
#import "SCLyricsProvider.h"
#import "SCDiskCache.h"
#import "SCTrack.h"

@interface SCOfflineLyricsService : NSObject <SCMusicLyricsProviding>
@property (nonatomic, assign) NSUInteger calls;
@property (nonatomic, copy) dispatch_block_t beforeResponse;
@end

@implementation SCOfflineLyricsService

#pragma mark - Public Methods

- (NSURLSessionTask *)fetchLyricPayload:(NSString *)identifier
                                 legacy:(BOOL)legacy
                             completion:(void (^)(NSDictionary *, NSError *))completion {
    self.calls++;
    if (self.beforeResponse)
        self.beforeResponse();
    completion(@{
        @"lrc" : @"[00:01]Hello",
        @"tlyric" : @"[00:01]你好",
        @"url" : @"https://example.invalid/audio?signature=secret",
        @"token" : @"secret"
    },
               nil);
    return nil;
}

@end

@interface SCLyricsDiskTests : XCTestCase
@property (nonatomic, strong) SCOfflineLyricsService *service;
@property (nonatomic, strong) SCPlaybackTrack *track;
@property (nonatomic, strong) SCDiskCacheConfiguration *config;
@property (nonatomic, strong) SCDiskCache *disk;
@property (nonatomic, strong) SCLyricsProvider *provider;
@end

@implementation SCLyricsDiskTests

#pragma mark - Lifecycle

- (void)setUp {
    [super setUp];
    self.service = [SCOfflineLyricsService new];
    SCTrack *track = [SCTrack new];
    track.identifier = @"42";
    track.title = @"Sample";
    self.track = [[SCPlaybackTrack alloc] initWithTrack:track];
    NSURL *root = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    self.config = [SCDiskCacheConfiguration configurationWithDirectoryURL:root];
    [self restart];
}

- (void)tearDown {
    self.provider = nil;
    self.disk = nil;
    [NSFileManager.defaultManager removeItemAtURL:self.config.directoryURL error:nil];
    [super tearDown];
}

#pragma mark - Public Methods

- (void)testColdReadAndClear {
    NSString *key = [self load].cacheKey;
    NSData *data = [self.disk dataForKey:key];
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    XCTAssertEqualObjects(json, (@{@"lrc" : @"[00:01]Hello", @"tlyric" : @"[00:01]你好"}));
    [self restart];
    XCTAssertEqualObjects([self load].lines.firstObject.text, @"Hello");
    XCTAssertEqual(self.service.calls, 1u);
    XCTAssertEqual(self.provider.cacheHits, 1u);
    [self.provider clearCache];
    XCTAssertNil([self.disk dataForKey:key]);
    XCTAssertNotNil([self load]);
    XCTAssertEqual(self.service.calls, 2u);
}

- (void)testCorruptPayloadFallsBack {
    NSString *key = [self load].cacheKey;
    XCTAssertTrue([self.disk setData:[@"[]" dataUsingEncoding:NSUTF8StringEncoding] forKey:key extendedData:nil]);
    [self restart];
    XCTAssertEqual([self load].kind, SCLyricsTimed);
    XCTAssertEqual(self.service.calls, 2u);
}

- (void)testClearDuringLoadDoesNotRefill {
    __weak SCLyricsProvider *provider = self.provider;
    self.service.beforeResponse = ^{
        [provider clearCache];
    };
    NSString *key = [self load].cacheKey;
    XCTAssertNil([self.disk dataForKey:key]);
    self.service.beforeResponse = nil;
    XCTAssertNotNil([self load]);
    XCTAssertEqual(self.service.calls, 2u);
}

#pragma mark - Private Methods

- (void)restart {
    self.provider = nil;
    self.disk = nil;
    self.disk = [[SCDiskCache alloc] initWithConfiguration:self.config];
    self.provider = [[SCLyricsProvider alloc] initWithService:self.service
                                             sourceIdentifier:@"fixture"
                                                    diskCache:self.disk];
}

- (SCLyricsModel *)load {
    XCTestExpectation *done = [self expectationWithDescription:@"lyrics"];
    __block SCLyricsModel *result;
    [self.provider loadTrack:self.track
                  completion:^(SCLyricsModel *model) {
                      XCTAssertTrue(NSThread.isMainThread);
                      result = model;
                      [done fulfill];
                  }];
    [self waitForExpectationsWithTimeout:3 handler:nil];
    return result;
}

@end
