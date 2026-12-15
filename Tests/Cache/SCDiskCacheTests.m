#import <XCTest/XCTest.h>
#import "SCDataCache.h"
#import <sqlite3.h>

@interface SCDiskCacheTests : XCTestCase
@property (nonatomic, strong) SCDiskCacheConfiguration *config;
@property (nonatomic, strong) SCDiskCache *cache;
@property (nonatomic, strong) NSData *small;
@property (nonatomic, strong) NSData *large;
@end

@implementation SCDiskCacheTests

#pragma mark - Lifecycle

- (void)setUp {
    [super setUp];
    NSURL *root = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    self.config = [SCDiskCacheConfiguration configurationWithDirectoryURL:root];
    self.config.inlineThreshold = 4;
    self.config.autoTrimInterval = 0;
    self.small = [@"abcd" dataUsingEncoding:NSUTF8StringEncoding];
    self.large = [@"中文歌词" dataUsingEncoding:NSUTF8StringEncoding];
}

- (void)tearDown {
    self.cache = nil;
    [NSFileManager.defaultManager removeItemAtURL:self.config.directoryURL error:nil];
    [super tearDown];
}

#pragma mark - Public Methods

- (void)testConfigurationAndHash {
    XCTAssertEqualObjects([SCDiskCacheConfiguration configurationWithName:@".."].name, @"default");
    XCTAssertEqualObjects([SCDiskCacheConfiguration configurationWithName:@"../a/b"].name, @".._a_b");
    XCTAssertEqualObjects([SCDiskStorageMetadata SHA256FilenameForKey:@"abc"],
                          @"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
    SCDiskCacheConfiguration *copy = self.config.copy;
    copy.sizeLimit = 1;
    XCTAssertNotEqual(copy.sizeLimit, self.config.sizeLimit);
}

- (void)testMetadataClockAndSnapshot {
    NSMutableData *extra = [self.small mutableCopy];
    SCDiskStorageMetadata *entry = [[SCDiskStorageMetadata alloc] initWithKey:@"x"
                                                                     filename:nil
                                                                         size:4
                                                                  createdTime:100
                                                               lastAccessTime:100
                                                               expirationTime:120
                                                                 extendedData:extra];
    extra.length = 0;
    XCTAssertEqualObjects(entry.extendedData, self.small);
    XCTAssertFalse([entry isExpiredAtTime:40]);
    XCTAssertTrue([entry isExpiredAtTime:39]);
    XCTAssertFalse([entry isExpiredAtTime:119]);
    XCTAssertTrue([entry isExpiredAtTime:120]);
}

- (void)testRoutingAndReplacement {
    [self reopen];
    NSString *key = @"../a' OR 1=1;--";
    XCTAssertTrue([self.cache setData:self.small forKey:key extendedData:nil]);
    XCTAssertEqual(self.files.count, 0u);
    XCTAssertTrue([self.cache setData:self.large forKey:key extendedData:self.small]);
    XCTAssertEqual(self.files.count, 1u);
    XCTAssertTrue([self.cache setData:self.large forKey:key extendedData:self.small]);
    XCTAssertEqual(self.files.count, 1u);
    [self reopen];
    XCTAssertEqualObjects([self.cache dataForKey:key], self.large);
    XCTestExpectation *done = [self expectationWithDescription:@"metadata"];
    [self.cache dataForKey:key
                completion:^(NSData *data, SCDiskStorageMetadata *metadata) {
                    XCTAssertTrue(NSThread.isMainThread);
                    XCTAssertEqualObjects(data, self.large);
                    XCTAssertEqualObjects(metadata.extendedData, self.small);
                    XCTAssertEqual(metadata.filename.length, 64u);
                    [done fulfill];
                }];
    [self waitForExpectationsWithTimeout:3 handler:nil];
    XCTAssertTrue([self.cache setData:self.small forKey:key extendedData:nil]);
    XCTAssertEqual(self.files.count, 0u);
    XCTAssertEqualObjects([self.cache dataForKey:key], self.small);
    XCTAssertTrue([self.cache removeAllData]);
    XCTAssertNil([self.cache dataForKey:key]);
}

- (void)testFailedIndexCommitKeepsOldFile {
    [self reopen];
    XCTAssertTrue([self.cache setData:self.large forKey:@"a" extendedData:nil]);
    NSArray *old = self.files;
    NSURL *url = [self.config.directoryURL URLByAppendingPathComponent:@"manifest.sqlite"];
    sqlite3 *database = NULL;
    XCTAssertEqual(sqlite3_open(url.fileSystemRepresentation, &database), SQLITE_OK);
    const char *trigger =
        "CREATE TRIGGER fail_write BEFORE INSERT ON cache_entries BEGIN SELECT RAISE(ABORT,'test'); END";
    XCTAssertEqual(sqlite3_exec(database, trigger, NULL, NULL, NULL), SQLITE_OK);
    sqlite3_close(database);
    XCTAssertFalse([self.cache setData:[NSMutableData dataWithLength:32] forKey:@"a" extendedData:nil]);
    XCTAssertEqualObjects([self.cache dataForKey:@"a"], self.large);
    XCTAssertEqualObjects(self.files, old);
}

- (void)testHybridIgnoresSupersededRead {
    [self reopen];
    XCTAssertTrue([self.cache setData:self.small forKey:@"a" extendedData:nil]);
    SCDataCache *hybrid = [[SCDataCache alloc] initWithMemory:[SCMemoryCache new] disk:self.cache];
    XCTestExpectation *done = [self expectationWithDescription:@"latest write"];
    [hybrid objectForKey:@"a"
        decoder:^id(NSData *data, NSUInteger *cost) {
            *cost = data.length;
            return data;
        }
        completion:^(id value) {
            XCTAssertEqualObjects(value, self.large);
            [done fulfill];
        }];
    [hybrid setObject:self.large cost:self.large.length encodedData:self.large forKey:@"a"];
    [self waitForExpectationsWithTimeout:3 handler:nil];
    XCTAssertEqualObjects([self.cache dataForKey:@"a"], self.large);
}

- (void)testEmptyBlobAndEmbeddedNull {
    [self reopen];
    XCTAssertTrue([self.cache setData:NSData.data forKey:@"a\0b" extendedData:nil]);
    XCTAssertNil([self.cache dataForKey:@"a"]);
    XCTAssertEqualObjects([self.cache dataForKey:@"a\0b"], NSData.data);
}

- (void)testLRUAndOversize {
    self.config.countLimit = 2;
    [self reopen];
    for (NSString *key in @[ @"a", @"b" ])
        XCTAssertTrue([self.cache setData:self.small forKey:key extendedData:nil]);
    XCTAssertNotNil([self.cache dataForKey:@"a"]);
    XCTAssertTrue([self.cache setData:self.large forKey:@"c" extendedData:nil]);
    XCTAssertNil([self.cache dataForKey:@"b"]);
    self.config.sizeLimit = 4;
    [self reopen];
    XCTAssertNil([self.cache dataForKey:@"c"]);
    XCTAssertTrue([self.cache setData:self.small forKey:@"a" extendedData:nil]);
    XCTAssertFalse([self.cache setData:self.large forKey:@"a" extendedData:nil]);
    XCTAssertEqualObjects([self.cache dataForKey:@"a"], self.small);
}

- (void)testFreeSpaceGuard {
    self.config.freeDiskSpaceLimit = NSUIntegerMax;
    [self reopen];
    XCTAssertFalse([self.cache setData:self.large forKey:@"a" extendedData:nil]);
    XCTAssertEqual(self.files.count, 0u);
}

- (void)testExpiryAndTimer {
    self.config.defaultTTL = 0.08;
    self.config.autoTrimInterval = 0.02;
    [self reopen];
    XCTAssertTrue([self.cache setData:self.large forKey:@"a" extendedData:nil]);
    [NSThread sleepForTimeInterval:0.3];
    XCTAssertEqual(self.files.count, 0u);
    XCTAssertNil([self.cache dataForKey:@"a"]);
}

- (void)testCorruptDatabaseRecovery {
    NSURL *root = self.config.directoryURL;
    [NSFileManager.defaultManager createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:nil];
    [[NSMutableData dataWithLength:1024] writeToURL:[root URLByAppendingPathComponent:@"manifest.sqlite"]
                                         atomically:YES];
    [self reopen];
    XCTAssertTrue([self.cache setData:self.small forKey:@"a" extendedData:nil]);
    XCTAssertEqualObjects([self.cache dataForKey:@"a"], self.small);
}

- (void)testMissingAndOrphanedFiles {
    [self reopen];
    XCTAssertTrue([self.cache setData:self.large forKey:@"a" extendedData:nil]);
    NSURL *root = self.config.directoryURL;
    NSURL *data = [root URLByAppendingPathComponent:@"data"];
    [NSFileManager.defaultManager removeItemAtURL:[data URLByAppendingPathComponent:self.files.firstObject] error:nil];
    NSURL *temp = [root URLByAppendingPathComponent:@"tmp/interrupted"];
    [self.small writeToURL:temp atomically:NO];
    [self.small writeToURL:[data URLByAppendingPathComponent:[SCDiskStorageMetadata SHA256FilenameForKey:@"orphan"]]
                atomically:NO];
    [self reopen];
    XCTAssertNil([self.cache dataForKey:@"a"]);
    XCTAssertEqual(self.files.count, 0u);
    for (int i = 0; i < 100 && [temp checkResourceIsReachableAndReturnError:nil]; i++)
        [NSThread sleepForTimeInterval:0.01];
    XCTAssertFalse([temp checkResourceIsReachableAndReturnError:nil]);
}

- (void)testTruncatedFile {
    [self reopen];
    XCTAssertTrue([self.cache setData:self.large forKey:@"a" extendedData:nil]);
    NSURL *directory = [self.config.directoryURL URLByAppendingPathComponent:@"data"];
    [self.small writeToURL:[directory URLByAppendingPathComponent:self.files.firstObject] atomically:YES];
    XCTAssertNil([self.cache dataForKey:@"a"]);
    XCTAssertEqual(self.files.count, 0u);
}

- (void)testHybridRefillAndClearRace {
    [self reopen];
    SCDataCache *hybrid = [[SCDataCache alloc] initWithMemory:[SCMemoryCache new] disk:self.cache];
    [hybrid setObject:self.small cost:4 encodedData:self.small forKey:@"a"];
    [hybrid.memory handleMemoryWarning];
    XCTestExpectation *done = [self expectationWithDescription:@"refill"];
    id (^decode)(NSData *, NSUInteger *) = ^id(NSData *data, NSUInteger *cost) {
        *cost = data.length;
        return data;
    };
    [hybrid objectForKey:@"a"
                 decoder:decode
              completion:^(id value) {
                  XCTAssertEqualObjects(value, self.small);
                  XCTAssertEqualObjects([hybrid.memory objectForKey:@"a"], self.small);
                  [done fulfill];
              }];
    [self waitForExpectationsWithTimeout:3 handler:nil];
    [hybrid.memory removeAllObjects];
    XCTestExpectation *cleared = [self expectationWithDescription:@"clear"];
    [hybrid objectForKey:@"a"
                 decoder:decode
              completion:^(id value) {
                  XCTAssertNil(value);
                  [cleared fulfill];
              }];
    [hybrid clearWithCompletion:nil];
    [self waitForExpectationsWithTimeout:3 handler:nil];
    XCTAssertNil([self.cache dataForKey:@"a"]);
}

- (void)testConcurrentReadWrite {
    [self reopen];
    dispatch_apply(8, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t worker) {
        NSString *key = @(worker).stringValue;
        for (int i = 0; i < 50; i++) {
            NSData *data = i % 2 ? self.small : self.large;
            XCTAssertTrue([self.cache setData:data forKey:key extendedData:nil]);
            XCTAssertEqualObjects([self.cache dataForKey:key], data);
            if (i % 5 == 0)
                XCTAssertTrue([self.cache removeDataForKey:key]);
        }
    });
}

#pragma mark - Private Methods

- (void)reopen {
    self.cache = nil;
    self.cache = [[SCDiskCache alloc] initWithConfiguration:self.config];
}

- (NSArray *)files {
    return [NSFileManager.defaultManager
        contentsOfDirectoryAtPath:[self.config.directoryURL.path stringByAppendingPathComponent:@"data"]
                            error:nil];
}

@end
