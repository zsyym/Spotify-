//
//  SCMemoryCacheTests.m
//  Spotify
//
//  Created by MacBook Air on 2026/12/9.
//

#import <XCTest/XCTest.h>

#import "SCCacheStatistics.h"
#import "SCLinkedList.h"
#import "SCLinkedNode.h"
#import "SCMemoryCache.h"
#import "SCMemoryCacheConfiguration.h"

@interface SCDeallocProbe : NSObject

@property (nonatomic, copy, nullable) dispatch_block_t onDealloc;

- (instancetype)initWithOnDealloc:(nullable dispatch_block_t)onDealloc;

@end

@implementation SCDeallocProbe

- (instancetype)initWithOnDealloc:(nullable dispatch_block_t)onDealloc {
    self = [super init];
    if (self) {
        _onDealloc = [onDealloc copy];
    }
    return self;
}

- (void)dealloc {
    if (_onDealloc) {
        _onDealloc();
    }
}

@end

@interface SCMemoryCacheTests : XCTestCase
@end

@implementation SCMemoryCacheTests

#pragma mark - Helpers

- (SCMemoryCache *)makeSyncCacheWithConfigBlock:(void (^)(SCMemoryCacheConfiguration *config))block
                                   timeProvider:(nullable SCCacheTimeProvider)timeProvider {
    SCMemoryCacheConfiguration *config = [SCMemoryCacheConfiguration defaultConfiguration];
    config.shouldReleaseObjectsAsynchronously = NO;
    if (block) {
        block(config);
    }
    return [[SCMemoryCache alloc] initWithConfiguration:config timeProvider:timeProvider];
}

- (void)assertInternalIntegrityOfCache:(SCMemoryCache *)cache {
    NSDictionary *map = [cache valueForKey:@"map"];
    SCLinkedList *list = [cache valueForKey:@"list"];
    XCTAssertEqual(map.count, list.count);
    XCTAssertEqual(cache.totalCount, list.count);

    NSUInteger walkedCount = 0;
    NSUInteger summedCost = 0;
    SCLinkedNode *current = list.firstNode;
    NSMutableSet *visitedKeys = [NSMutableSet set];
    while (current && !current.isSentinel) {
        XCTAssertNotNil(current.key);
        XCTAssertNotNil(current.prev);
        XCTAssertNotNil(current.next);
        XCTAssertEqual(current.prev.next, current);
        XCTAssertEqual(current.next.prev, current);
        XCTAssertEqual(map[current.key], current);
        XCTAssertFalse([visitedKeys containsObject:current.key]);
        [visitedKeys addObject:current.key];
        walkedCount++;
        summedCost += current.cost;
        current = current.next;
    }
    XCTAssertEqual(walkedCount, list.count);
    XCTAssertEqual(summedCost, cache.totalCost);

    // 反向遍历对称性验证。
    NSUInteger reverseCount = 0;
    current = list.lastNode;
    while (current && !current.isSentinel) {
        reverseCount++;
        current = current.prev;
    }
    XCTAssertEqual(reverseCount, list.count);
}

#pragma mark - Basic & Boundary Tests

- (void)testBasicReadWriteAndNilSafety {
    SCMemoryCache<NSString *, NSString *> *cache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.name = @"basic-cache";
            c.countLimit = 4;
        }
                        timeProvider:nil];

    XCTAssertEqualObjects(cache.name, @"basic-cache");
    XCTAssertEqual(cache.totalCount, 0u);
    XCTAssertEqual(cache.totalCost, 0u);
    XCTAssertNil([cache objectForKey:nil]);
    XCTAssertNil([cache objectForKey:@"missing"]);
    XCTAssertFalse([cache containsObjectForKey:nil]);
    XCTAssertFalse([cache containsObjectForKey:@"missing"]);

    [cache setObject:@"v" forKey:nil];
    XCTAssertEqual(cache.totalCount, 0u);

    [cache setObject:@"v1" forKey:@"k1"];
    XCTAssertEqualObjects([cache objectForKey:@"k1"], @"v1");
    XCTAssertTrue([cache containsObjectForKey:@"k1"]);
    XCTAssertEqual(cache.totalCount, 1u);

    // setObject:nil 等价于删除该 key。
    [cache setObject:nil forKey:@"k1"];
    XCTAssertFalse([cache containsObjectForKey:@"k1"]);
    XCTAssertEqual(cache.totalCount, 0u);

    // 可变键防御性拷贝验证。
    NSMutableString *mutKey = [NSMutableString stringWithString:@"track_1"];
    [cache setObject:@"songA" forKey:mutKey];
    [mutKey appendString:@"_mutated"];
    XCTAssertEqualObjects([cache objectForKey:@"track_1"], @"songA");
    XCTAssertNil([cache objectForKey:@"track_1_mutated"]);
    [self assertInternalIntegrityOfCache:cache];
}

- (void)testDuplicateWriteAndInPlaceUpdate {
    SCMemoryCache<NSString *, SCDeallocProbe *> *cache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.countLimit = 2;
        }
                        timeProvider:nil];

    __block BOOL oldReleased = NO;
    @autoreleasepool {
        SCDeallocProbe *oldVal = [[SCDeallocProbe alloc] initWithOnDealloc:^{
            oldReleased = YES;
        }];
        [cache setObject:oldVal forKey:@"A" cost:10];
        [cache setObject:[[SCDeallocProbe alloc] initWithOnDealloc:nil] forKey:@"B" cost:20];
        // 更新 A：替换旧值、更新成本并移到头部（[A, B]），不应触发淘汰。
        [cache setObject:[[SCDeallocProbe alloc] initWithOnDealloc:nil] forKey:@"A" cost:30];
    }
    XCTAssertTrue(oldReleased);
    XCTAssertEqual(cache.totalCount, 2u);
    XCTAssertEqual(cache.totalCost, 50u);

    // 插入 C 应淘汰尾部 B，保留刚刚更新的 A。
    [cache setObject:[[SCDeallocProbe alloc] initWithOnDealloc:nil] forKey:@"C" cost:5];
    XCTAssertTrue([cache containsObjectForKey:@"A"]);
    XCTAssertFalse([cache containsObjectForKey:@"B"]);
    XCTAssertTrue([cache containsObjectForKey:@"C"]);
    XCTAssertEqual(cache.totalCost, 35u);
    [self assertInternalIntegrityOfCache:cache];
}

- (void)testStrictLRUOrderAndContainsDoesNotPromote {
    SCMemoryCache<NSString *, NSString *> *cache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.countLimit = 3;
        }
                        timeProvider:nil];

    [cache setObject:@"1" forKey:@"A"];  // [A]
    [cache setObject:@"2" forKey:@"B"];  // [B, A]
    [cache setObject:@"3" forKey:@"C"];  // [C, B, A]

    // containsObjectForKey 不应改变顺序，A 仍是尾部。
    XCTAssertTrue([cache containsObjectForKey:@"A"]);
    // objectForKey 命中 B -> [B, C, A]。
    XCTAssertEqualObjects([cache objectForKey:@"B"], @"2");
    // 插入 D -> 淘汰尾部 A -> [D, B, C]。
    [cache setObject:@"4" forKey:@"D"];

    XCTAssertFalse([cache containsObjectForKey:@"A"]);
    XCTAssertTrue([cache containsObjectForKey:@"B"]);
    XCTAssertTrue([cache containsObjectForKey:@"C"]);
    XCTAssertTrue([cache containsObjectForKey:@"D"]);
    [self assertInternalIntegrityOfCache:cache];
}

- (void)testSingleNodeCacheBoundary {
    SCMemoryCache<NSString *, NSString *> *cache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.countLimit = 1;
        }
                        timeProvider:nil];

    [cache setObject:@"v1" forKey:@"k1"];
    XCTAssertEqual(cache.totalCount, 1u);
    XCTAssertEqualObjects([cache objectForKey:@"k1"], @"v1");
    [cache setObject:@"v2" forKey:@"k2"];
    XCTAssertEqual(cache.totalCount, 1u);
    XCTAssertNil([cache objectForKey:@"k1"]);
    XCTAssertEqualObjects([cache objectForKey:@"k2"], @"v2");
    [cache removeObjectForKey:@"k2"];
    XCTAssertEqual(cache.totalCount, 0u);
    [self assertInternalIntegrityOfCache:cache];
}

- (void)testLinkedListDirectBoundaryAndIntegrity {
    SCLinkedList<NSString *, NSString *> *list = [[SCLinkedList alloc] init];
    XCTAssertTrue(list.isEmpty);
    XCTAssertEqual(list.count, 0u);
    XCTAssertNil(list.firstNode);
    XCTAssertNil(list.lastNode);
    XCTAssertNil([list removeTailNode]);

    SCLinkedNode<NSString *, NSString *> *sentinel = [SCLinkedNode sentinelNode];
    XCTAssertTrue(sentinel.isSentinel);
    XCTAssertFalse([list insertNodeAtHead:sentinel]);
    XCTAssertFalse([list insertNodeAtTail:sentinel]);
    XCTAssertFalse([list removeNode:sentinel]);
    XCTAssertFalse([list moveNodeToHead:sentinel]);

    SCLinkedNode<NSString *, NSString *> *a = [[SCLinkedNode alloc] initWithKey:@"A" value:@"vA"];
    SCLinkedNode<NSString *, NSString *> *b = [[SCLinkedNode alloc] initWithKey:@"B" value:@"vB"];
    SCLinkedNode<NSString *, NSString *> *c = [[SCLinkedNode alloc] initWithKey:@"C" value:@"vC"];
    XCTAssertTrue([list insertNodeAtHead:a]);
    XCTAssertFalse([list insertNodeAtHead:a]);  // 重复插入必须拒绝
    XCTAssertTrue([list insertNodeAtTail:b]);
    XCTAssertTrue([list insertNodeAtHead:c]);  // [C, A, B]
    XCTAssertEqual(list.firstNode, c);
    XCTAssertEqual(list.lastNode, b);

    XCTAssertTrue([list moveNodeToHead:b]);  // [B, C, A]
    XCTAssertEqual(list.firstNode, b);
    XCTAssertEqual(list.lastNode, a);

    XCTAssertTrue([list removeNode:c]);  // [B, A]
    XCTAssertNil(c.prev);
    XCTAssertNil(c.next);
    XCTAssertFalse([list removeNode:c]);      // 二次删除拒绝
    XCTAssertFalse([list moveNodeToHead:c]);  // 游离节点拒绝

    XCTAssertEqual([list removeTailNode], a);  // [B]
    [list removeAllNodes];
    XCTAssertTrue(list.isEmpty);
    XCTAssertNil(list.firstNode);
    XCTAssertNil(list.lastNode);
}

#pragma mark - Count & Cost Limit Tests

- (void)testCountLimitDynamicResizeAndTrim {
    SCMemoryCache<NSString *, NSNumber *> *cache = [self makeSyncCacheWithConfigBlock:nil timeProvider:nil];
    for (NSUInteger i = 1; i <= 5; i++) {
        [cache setObject:@(i) forKey:[NSString stringWithFormat:@"k%lu", (unsigned long)i] cost:10];
    }
    XCTAssertEqual(cache.totalCount, 5u);

    // 动态调小 countLimit 立即按 LRU 淘汰最旧的 k1、k2。
    cache.countLimit = 3;
    XCTAssertEqual(cache.totalCount, 3u);
    XCTAssertFalse([cache containsObjectForKey:@"k1"]);
    XCTAssertFalse([cache containsObjectForKey:@"k2"]);
    XCTAssertTrue([cache containsObjectForKey:@"k3"]);
    XCTAssertTrue([cache containsObjectForKey:@"k5"]);

    // 设 countLimit = 0 代表解除限制，不应清空现有缓存。
    cache.countLimit = 0;
    XCTAssertEqual(cache.totalCount, 3u);

    // 主动 trimToCount:1 只保留最新的 k5。
    [cache trimToCount:1];
    XCTAssertEqual(cache.totalCount, 1u);
    XCTAssertTrue([cache containsObjectForKey:@"k5"]);

    // 主动 trimToCount:0 清空全部条目并计入 evictionCount。
    [cache trimToCount:0];
    XCTAssertEqual(cache.totalCount, 0u);
    XCTAssertEqual(cache.totalCost, 0u);
    XCTAssertEqual([cache statisticsSnapshot].evictionCount, 5u);
    [self assertInternalIntegrityOfCache:cache];
}

- (void)testCostLimitOversizeUpdateOverflowAndTrim {
    SCMemoryCache<NSString *, NSString *> *cache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.costLimit = 100;
        }
                        timeProvider:nil];

    [cache setObject:@"vA" forKey:@"A" cost:60];
    [cache setObject:@"vB" forKey:@"B" cost:40];
    XCTAssertEqual(cache.totalCost, 100u);

    // 1. 单个新对象超限（150 > 100）：拒绝写入，绝不清空现有热数据 A、B。
    [cache setObject:@"huge" forKey:@"HUGE" cost:150];
    XCTAssertEqual(cache.totalCount, 2u);
    XCTAssertEqual(cache.totalCost, 100u);
    XCTAssertTrue([cache containsObjectForKey:@"A"]);
    XCTAssertTrue([cache containsObjectForKey:@"B"]);

    // 2. 更新已有键 B 为超限对象（120 > 100）：必须删除旧 B 防止陈旧残留，且保护 A。
    [cache setObject:@"hugeB" forKey:@"B" cost:120];
    XCTAssertEqual(cache.totalCount, 1u);
    XCTAssertEqual(cache.totalCost, 60u);
    XCTAssertTrue([cache containsObjectForKey:@"A"]);
    XCTAssertFalse([cache containsObjectForKey:@"B"]);

    // 3. 更新尾部节点成本增大：先移头防误伤自身，再淘汰旧头部 A。
    [cache setObject:@"vC" forKey:@"C" cost:40];   // [C(40), A(60)]
    [cache setObject:@"vA2" forKey:@"A" cost:80];  // 更新 A -> 移头 [A(80), C(40)] -> 淘汰 C -> [A(80)]
    XCTAssertEqual(cache.totalCount, 1u);
    XCTAssertEqual(cache.totalCost, 80u);
    XCTAssertEqualObjects([cache objectForKey:@"A"], @"vA2");
    XCTAssertFalse([cache containsObjectForKey:@"C"]);

    // 4. 动态调小 costLimit 与主动 trimToCost。
    [cache setObject:@"vD" forKey:@"D" cost:20];  // [D(20), A(80)]
    cache.costLimit = 50;                         // 淘汰 A(80)，保留 D(20)
    XCTAssertEqual(cache.totalCount, 1u);
    XCTAssertEqual(cache.totalCost, 20u);
    XCTAssertTrue([cache containsObjectForKey:@"D"]);

    [cache trimToCost:0];
    XCTAssertEqual(cache.totalCount, 0u);
    XCTAssertEqual(cache.totalCost, 0u);

    // 5. NSUIntegerMax 溢出边界防护验证。
    SCMemoryCache<NSString *, NSString *> *maxCache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.costLimit = NSUIntegerMax;
        }
                        timeProvider:nil];
    [maxCache setObject:@"big1" forKey:@"K1" cost:NSUIntegerMax - 10];
    [maxCache setObject:@"big2" forKey:@"K2" cost:50];
    // 不应溢出回绕，必须淘汰 K1 并保留 K2（总成本严格等于 50）。
    XCTAssertEqual(maxCache.totalCount, 1u);
    XCTAssertEqual(maxCache.totalCost, 50u);
    XCTAssertFalse([maxCache containsObjectForKey:@"K1"]);
    XCTAssertTrue([maxCache containsObjectForKey:@"K2"]);
    [self assertInternalIntegrityOfCache:maxCache];
}

#pragma mark - TTL & Expiration Tests

- (void)testTTLLazyExpirationActiveCleanupAndOverride {
    __block NSTimeInterval fakeNow = 1000.0;
    SCMemoryCache<NSString *, NSString *> *cache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.defaultTTL = 10.0;
        }
        timeProvider:^NSTimeInterval {
            return fakeNow;
        }];

    [cache setObject:@"default10" forKey:@"kDefault" cost:10];      // exp = 1010
    [cache setObject:@"short5" forKey:@"kShort" cost:20 ttl:5.0];   // exp = 1005
    [cache setObject:@"forever" forKey:@"kForever" cost:30 ttl:0];  // 永不过期（覆盖 defaultTTL）
    [cache setObject:@"neg" forKey:@"kNeg" cost:5 ttl:-1.0];        // 负 TTL 直接拒绝
    XCTAssertEqual(cache.totalCount, 3u);
    XCTAssertEqual(cache.totalCost, 60u);

    // 时间推进到 1004.9：全部未过期。
    fakeNow = 1004.9;
    XCTAssertEqualObjects([cache objectForKey:@"kShort"], @"short5");
    XCTAssertEqualObjects([cache objectForKey:@"kDefault"], @"default10");

    // 时间推进到 1005.0：kShort 精确到期，读取触发惰性删除并计入 expired + miss。
    fakeNow = 1005.0;
    XCTAssertNil([cache objectForKey:@"kShort"]);
    XCTAssertEqual(cache.totalCount, 2u);
    XCTAssertEqual(cache.totalCost, 40u);

    // 时间推进到 1015.0：kDefault 到期，调用主动清理 removeExpiredObjects。
    fakeNow = 1015.0;
    NSUInteger cleaned = [cache removeExpiredObjects];
    XCTAssertEqual(cleaned, 1u);
    XCTAssertEqual(cache.totalCount, 1u);
    XCTAssertEqual(cache.totalCost, 30u);
    XCTAssertEqualObjects([cache objectForKey:@"kForever"], @"forever");

    SCCacheStatistics *stats = [cache statisticsSnapshot];
    XCTAssertEqual(stats.expiredCount, 2u);
    XCTAssertEqual(stats.hitCount, 3u);
    XCTAssertEqual(stats.missCount, 1u);
    [self assertInternalIntegrityOfCache:cache];
}

- (void)testAbsoluteExpirationDateForCDNResources {
    SCMemoryCache<NSString *, NSString *> *cache = [self makeSyncCacheWithConfigBlock:nil timeProvider:nil];

    // 未来截止时间可正常命中。
    NSDate *future = [NSDate dateWithTimeIntervalSinceNow:30.0];
    [cache setObject:@"url1" forKey:@"song1" cost:10 expirationDate:future];
    XCTAssertEqualObjects([cache objectForKey:@"song1"], @"url1");

    // 用已过期截止时间更新同一 key：拒绝存入并清除旧值。
    NSDate *past = [NSDate dateWithTimeIntervalSinceNow:-1.0];
    [cache setObject:@"url1_expired" forKey:@"song1" cost:10 expirationDate:past];
    XCTAssertNil([cache objectForKey:@"song1"]);
    XCTAssertEqual(cache.totalCount, 0u);

    // expirationDate = nil 表示永不过期。
    [cache setObject:@"url2" forKey:@"song2" cost:10 expirationDate:nil];
    XCTAssertEqualObjects([cache objectForKey:@"song2"], @"url2");
}

- (void)testAutoTrimGCDTimerCleansExpiredAndReleasesCache {
    __block NSTimeInterval fakeNow = 100.0;
    __weak SCMemoryCache *weakCache = nil;
    @autoreleasepool {
        SCMemoryCache<NSString *, NSString *> *cache = [self
            makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
                c.autoTrimInterval = 0.05;
            }
            timeProvider:^NSTimeInterval {
                return fakeNow;
            }];
        weakCache = cache;
        [cache setObject:@"val" forKey:@"k" cost:10 ttl:5.0];
        fakeNow = 110.0;

        XCTestExpectation *trimmed = [self expectationWithDescription:@"GCD timer trims expired entries"];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (cache.totalCount == 0 && [cache statisticsSnapshot].expiredCount == 1) {
                [trimmed fulfill];
            }
        });
        [self waitForExpectations:@[ trimmed ] timeout:2.0];
    }
    // 验证 GCD Timer 使用 weakSelf，未造成循环引用。
    XCTAssertNil(weakCache);
}

#pragma mark - Scale, ARC & Memory Warning Tests

- (void)testLargeScaleInsertionAndClearNoStackOverflow {
    SCMemoryCache<NSString *, NSNumber *> *cache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.countLimit = 10000;
        }
                        timeProvider:nil];

    for (NSUInteger i = 0; i < 12000; i++) {
        [cache setObject:@(i) forKey:[NSString stringWithFormat:@"key_%lu", (unsigned long)i] cost:1];
    }
    XCTAssertEqual(cache.totalCount, 10000u);
    XCTAssertEqual(cache.totalCost, 10000u);
    XCTAssertEqual([cache statisticsSnapshot].evictionCount, 2000u);
    [self assertInternalIntegrityOfCache:cache];

    [cache removeAllObjects];
    XCTAssertEqual(cache.totalCount, 0u);
    XCTAssertEqual(cache.totalCost, 0u);
}

- (void)testARCNodeReleaseAndReentrantDeallocDoesNotDeadlock {
    SCMemoryCache<NSString *, SCDeallocProbe *> *cache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.countLimit = 2;
        }
                        timeProvider:nil];

    __block BOOL reentrantQuerySucceeded = NO;
    __block NSUInteger observedCountDuringDealloc = NSUIntegerMax;
    @autoreleasepool {
        // 当对象被清除触发 dealloc 时，在 dealloc 中重入访问 cache ——
        // 若持锁期间析构，os_unfair_lock 会立刻死锁/崩溃；锁外释放则完全安全且结构已一致。
        SCDeallocProbe *probe = [[SCDeallocProbe alloc] initWithOnDealloc:^{
            observedCountDuringDealloc = cache.totalCount;
            [cache objectForKey:@"reentrant_probe"];
            reentrantQuerySucceeded = YES;
        }];
        [cache setObject:probe forKey:@"A" cost:10];
        [cache removeAllObjects];
    }
    XCTAssertTrue(reentrantQuerySucceeded);
    XCTAssertEqual(observedCountDuringDealloc, 0u);
}

- (void)testMemoryWarningSyncAndAsyncRelease {
    // 1. 同步释放模式：handleMemoryWarning 后立刻全部释放并计入 memoryWarningRemovalCount。
    SCMemoryCache<NSString *, SCDeallocProbe *> *syncCache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.shouldRemoveAllObjectsOnMemoryWarning = YES;
        }
                        timeProvider:nil];
    __block NSUInteger deallocCount = 0;
    @autoreleasepool {
        for (NSUInteger i = 0; i < 5; i++) {
            SCDeallocProbe *p = [[SCDeallocProbe alloc] initWithOnDealloc:^{
                deallocCount++;
            }];
            [syncCache setObject:p forKey:[NSString stringWithFormat:@"k%lu", (unsigned long)i] cost:10];
        }
        [syncCache handleMemoryWarning];
    }
    XCTAssertEqual(syncCache.totalCount, 0u);
    XCTAssertEqual(syncCache.totalCost, 0u);
    XCTAssertEqual(deallocCount, 5u);
    XCTAssertEqual([syncCache statisticsSnapshot].memoryWarningRemovalCount, 5u);

    // 2. 异步后台释放模式：锁内 O(1) 清空，随后在后台 utility 队列释放全部对象。
    SCMemoryCacheConfiguration *asyncConfig = [SCMemoryCacheConfiguration defaultConfiguration];
    asyncConfig.shouldReleaseObjectsAsynchronously = YES;
    asyncConfig.shouldRemoveAllObjectsOnMemoryWarning = YES;
    SCMemoryCache<NSString *, SCDeallocProbe *> *asyncCache = [[SCMemoryCache alloc] initWithConfiguration:asyncConfig];

    XCTestExpectation *asyncReleased = [self expectationWithDescription:@"Async off-lock release completes"];
    @autoreleasepool {
        SCDeallocProbe *p = [[SCDeallocProbe alloc] initWithOnDealloc:^{
            XCTAssertFalse([NSThread isMainThread]);
            [asyncReleased fulfill];
        }];
        [asyncCache setObject:p forKey:@"async_key" cost:10];
        [asyncCache handleMemoryWarning];
        XCTAssertEqual(asyncCache.totalCount, 0u);
    }
    [self waitForExpectations:@[ asyncReleased ] timeout:2.0];

    // 3. 关闭内存警告清理开关时应保留数据。
    SCMemoryCache<NSString *, NSString *> *optOutCache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.shouldRemoveAllObjectsOnMemoryWarning = NO;
        }
                        timeProvider:nil];
    [optOutCache setObject:@"keep" forKey:@"k"];
    [optOutCache handleMemoryWarning];
    XCTAssertEqual(optOutCache.totalCount, 1u);
}

#pragma mark - Statistics Tests

- (void)testStatisticsConsistencyAndCategorySeparation {
    __block NSTimeInterval fakeNow = 50.0;
    SCMemoryCache<NSString *, NSString *> *cache = [self
        makeSyncCacheWithConfigBlock:^(SCMemoryCacheConfiguration *c) {
            c.countLimit = 2;
        }
        timeProvider:^NSTimeInterval {
            return fakeNow;
        }];

    [cache setObject:@"v1" forKey:@"k1" cost:10 ttl:10.0];  // exp 60
    [cache setObject:@"v2" forKey:@"k2" cost:20 ttl:0.0];
    XCTAssertEqualObjects([cache objectForKey:@"k1"], @"v1");  // hit 1 ([k1, k2])
    XCTAssertNil([cache objectForKey:@"missing"]);             // miss 1

    // 写入 k3 触发容量淘汰 k2（eviction 1）。
    [cache setObject:@"v3" forKey:@"k3" cost:30 ttl:0.0];

    // 时间推进到 65，读取 k1 触发 TTL 过期（expired 1, miss 2）。
    fakeNow = 65.0;
    XCTAssertNil([cache objectForKey:@"k1"]);

    // 主动删除 k3（manual 1）。
    [cache removeObjectForKey:@"k3"];

    // 写入 k4、k5 后触发内存警告（memoryWarning 2）。
    [cache setObject:@"v4" forKey:@"k4" cost:40];
    [cache setObject:@"v5" forKey:@"k5" cost:50];
    [cache handleMemoryWarning];

    SCCacheStatistics *snapshot = [cache statisticsSnapshot];
    XCTAssertEqual(snapshot.hitCount, 1u);
    XCTAssertEqual(snapshot.missCount, 2u);
    XCTAssertEqualWithAccuracy(snapshot.hitRate, 1.0 / 3.0, 1e-6);
    XCTAssertEqual(snapshot.evictionCount, 1u);
    XCTAssertEqual(snapshot.expiredCount, 1u);
    XCTAssertEqual(snapshot.manualRemovalCount, 1u);
    XCTAssertEqual(snapshot.memoryWarningRemovalCount, 2u);
    XCTAssertEqual(snapshot.totalCount, 0u);
    XCTAssertEqual(snapshot.totalCost, 0u);

    // 验证快照不可变且 resetStatistics 不影响缓存已有数据。
    [cache setObject:@"stay" forKey:@"kStay" cost:7];
    [cache resetStatistics];
    SCCacheStatistics *afterReset = [cache statisticsSnapshot];
    XCTAssertEqual(afterReset.hitCount, 0u);
    XCTAssertEqual(afterReset.missCount, 0u);
    XCTAssertEqual(afterReset.totalCount, 1u);
    XCTAssertEqual(afterReset.totalCost, 7u);
    // 旧快照值保持不变。
    XCTAssertEqual(snapshot.hitCount, 1u);
}

#pragma mark - Concurrency Stress Tests

- (void)testConcurrentReadWriteDeleteTrimAndClear {
    SCMemoryCacheConfiguration *config = [SCMemoryCacheConfiguration defaultConfiguration];
    config.countLimit = 64;
    config.costLimit = 4096;
    config.defaultTTL = 0.05;
    config.shouldReleaseObjectsAsynchronously = YES;
    SCMemoryCache<NSString *, NSString *> *cache = [[SCMemoryCache alloc] initWithConfiguration:config];

    dispatch_queue_t concurrentQueue =
        dispatch_queue_create("com.spotify.cache.test.concurrent", DISPATCH_QUEUE_CONCURRENT);
    dispatch_group_t group = dispatch_group_create();
    XCTestExpectation *done = [self expectationWithDescription:@"Concurrent stress test completes"];

    const NSUInteger workerCount = 8;
    const NSUInteger iterations = 500;
    for (NSUInteger w = 0; w < workerCount; w++) {
        dispatch_group_async(group, concurrentQueue, ^{
            for (NSUInteger i = 0; i < iterations; i++) {
                NSString *key = [NSString stringWithFormat:@"track_%lu", (unsigned long)((i * 7 + w * 3) % 30)];
                NSUInteger op = (i + w) % 10;
                if (op < 4) {
                    [cache setObject:[NSString stringWithFormat:@"val_%lu_%lu", (unsigned long)w, (unsigned long)i]
                              forKey:key
                                cost:(i % 128) + 1
                                 ttl:(i % 3 == 0) ? 0.02 : 0.0];
                } else if (op < 7) {
                    (void)[cache objectForKey:key];
                } else if (op == 7) {
                    [cache removeObjectForKey:key];
                } else if (op == 8) {
                    (void)[cache containsObjectForKey:key];
                    if (i % 50 == 0) {
                        [cache removeExpiredObjects];
                    }
                    if (i % 100 == 0) {
                        cache.countLimit = 32 + (i % 64);
                    }
                } else {
                    if (i % 80 == 0) {
                        [cache removeAllObjects];
                    } else if (i % 120 == 0) {
                        [cache handleMemoryWarning];
                    } else {
                        SCCacheStatistics *snap = [cache statisticsSnapshot];
                        XCTAssertGreaterThanOrEqual(snap.hitRate, 0.0);
                        XCTAssertLessThanOrEqual(snap.hitRate, 1.0);
                    }
                }
            }
        });
    }

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        [done fulfill];
    });
    [self waitForExpectations:@[ done ] timeout:15.0];

    // 所有并发操作结束后，链表、字典、成本和统计必须完全一致。
    [self assertInternalIntegrityOfCache:cache];
    SCCacheStatistics *finalStats = [cache statisticsSnapshot];
    XCTAssertEqual(finalStats.totalCount, cache.totalCount);
    XCTAssertEqual(finalStats.totalCost, cache.totalCost);
    XCTAssertGreaterThan(finalStats.hitCount + finalStats.missCount, 0u);
}

@end
