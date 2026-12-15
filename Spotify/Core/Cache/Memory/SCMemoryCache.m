//
//  SCMemoryCache.m
//  Spotify
//
//  Created by MacBook Air on 2026/12/8.
//

#import "SCMemoryCache.h"

#import <TargetConditionals.h>
#import <os/lock.h>
#import <time.h>
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#endif

#import "SCLinkedList.h"
#import "SCLinkedNode.h"

NS_ASSUME_NONNULL_BEGIN

static inline NSUInteger SCSaturatedAdd(NSUInteger lhs, NSUInteger rhs) {
    return (lhs > NSUIntegerMax - rhs) ? NSUIntegerMax : (lhs + rhs);
}

static inline NSUInteger SCSaturatedSubtract(NSUInteger lhs, NSUInteger rhs) {
    return (lhs >= rhs) ? (lhs - rhs) : 0;
}

static inline NSTimeInterval SCNormalizedTTL(NSTimeInterval ttl) {
    return (isfinite(ttl) && ttl > 0.0) ? ttl : 0.0;
}

static NSTimeInterval SCDefaultMonotonicTime(void) {
    // 使用单调时钟 CLOCK_MONOTONIC_RAW：免疫用户手动修改系统时间与 NTP 校时跳变，且在锁屏休眠期间持续单调递增。
    return (NSTimeInterval)clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1e9;
}

@interface SCMemoryCache () {
    os_unfair_lock _lock;
    NSUInteger _countLimit;
    NSUInteger _costLimit;
    NSUInteger _totalCost;
    NSTimeInterval _defaultTTL;
}

@property (nonatomic, copy, readwrite, nullable) NSString *name;
@property (nonatomic, strong) NSMutableDictionary<id<NSCopying>, SCLinkedNode *> *map;
@property (nonatomic, strong) SCLinkedList *list;

@property (nonatomic, copy) SCCacheTimeProvider timeProvider;
@property (nonatomic, assign) NSTimeInterval autoTrimInterval;
@property (nonatomic, assign, readwrite) BOOL shouldRemoveAllObjectsOnMemoryWarning;
@property (nonatomic, assign, readwrite) BOOL shouldRemoveAllObjectsWhenEnteringBackground;
@property (nonatomic, assign, readwrite) BOOL shouldReleaseObjectsAsynchronously;

@property (nonatomic, strong) dispatch_queue_t releaseQueue;
@property (nonatomic, strong, nullable) dispatch_queue_t trimQueue;
@property (nonatomic, strong, nullable) dispatch_source_t trimTimer;

@property (nonatomic, assign) NSUInteger hitCount;
@property (nonatomic, assign) NSUInteger missCount;
@property (nonatomic, assign) NSUInteger evictionCount;
@property (nonatomic, assign) NSUInteger expiredCount;
@property (nonatomic, assign) NSUInteger manualRemovalCount;
@property (nonatomic, assign) NSUInteger memoryWarningRemovalCount;

@end

@implementation SCMemoryCache

#pragma mark - Lifecycle

- (instancetype)init {
    return [self initWithConfiguration:nil timeProvider:nil];
}

- (instancetype)initWithCountLimit:(NSUInteger)countLimit {
    SCMemoryCacheConfiguration *config = [SCMemoryCacheConfiguration defaultConfiguration];
    config.countLimit = countLimit;
    return [self initWithConfiguration:config timeProvider:nil];
}

- (instancetype)initWithConfiguration:(nullable SCMemoryCacheConfiguration *)configuration {
    return [self initWithConfiguration:configuration timeProvider:nil];
}

- (instancetype)initWithConfiguration:(nullable SCMemoryCacheConfiguration *)configuration
                         timeProvider:(nullable SCCacheTimeProvider)timeProvider {
    self = [super init];
    if (self) {
        _lock = OS_UNFAIR_LOCK_INIT;
        SCMemoryCacheConfiguration *copiedConfig =
            [configuration copy] ?: [SCMemoryCacheConfiguration defaultConfiguration];
        _name = [copiedConfig.name copy];
        _countLimit = copiedConfig.countLimit;
        _costLimit = copiedConfig.costLimit;
        _defaultTTL = SCNormalizedTTL(copiedConfig.defaultTTL);
        _autoTrimInterval = SCNormalizedTTL(copiedConfig.autoTrimInterval);
        _shouldRemoveAllObjectsOnMemoryWarning = copiedConfig.shouldRemoveAllObjectsOnMemoryWarning;
        _shouldRemoveAllObjectsWhenEnteringBackground = copiedConfig.shouldRemoveAllObjectsWhenEnteringBackground;
        _shouldReleaseObjectsAsynchronously = copiedConfig.shouldReleaseObjectsAsynchronously;
        if (timeProvider) {
            _timeProvider = [timeProvider copy];
        } else {
            _timeProvider = ^NSTimeInterval {
                return SCDefaultMonotonicTime();
            };
        }

        _map = [NSMutableDictionary dictionary];
        _list = [[SCLinkedList alloc] init];
        _totalCost = 0;

        dispatch_queue_attr_t releaseAttr =
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0);
        _releaseQueue = dispatch_queue_create("com.spotify.memory-cache.release", releaseAttr);

        [self setupAutoTrimTimerIfNeeded];
        [self registerSystemNotifications];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (_trimTimer) {
        dispatch_source_cancel(_trimTimer);
        _trimTimer = nil;
    }
}

#pragma mark - Public Methods

- (nullable id)objectForKey:(nullable id<NSCopying>)key {
    if (!key) {
        return nil;
    }
    // 在锁外获取时间，避免持锁期间执行外部注入的 Block。
    NSTimeInterval now = self.timeProvider();
    id result = nil;
    SCLinkedNode *expiredNode = nil;

    os_unfair_lock_lock(&_lock);
    SCLinkedNode *node = self.map[key];
    if (!node) {
        self.missCount++;
    } else if ([node isExpiredAtTime:now]) {
        expiredNode = node;
        [self removeNodeLocked:node];
        self.expiredCount++;
        self.missCount++;
    } else {
        [self.list moveNodeToHead:node];
        self.hitCount++;
        result = node.value;
    }
    os_unfair_lock_unlock(&_lock);

    if (expiredNode) {
        [self releaseObjectsOffLock:@[ expiredNode ]];
    }
    return result;
}

- (void)setObject:(nullable id)object forKey:(nullable id<NSCopying>)key {
    [self setObject:object forKey:key cost:0];
}

- (void)setObject:(nullable id)object forKey:(nullable id<NSCopying>)key cost:(NSUInteger)cost {
    [self setObject:object forKey:key cost:cost useDefaultTTL:YES explicitTTL:0.0];
}

- (void)setObject:(nullable id)object forKey:(nullable id<NSCopying>)key cost:(NSUInteger)cost ttl:(NSTimeInterval)ttl {
    [self setObject:object forKey:key cost:cost useDefaultTTL:NO explicitTTL:ttl];
}

- (void)setObject:(nullable id)object
            forKey:(nullable id<NSCopying>)key
              cost:(NSUInteger)cost
    expirationDate:(nullable NSDate *)expirationDate {
    if (!expirationDate) {
        [self setObject:object forKey:key cost:cost useDefaultTTL:NO explicitTTL:0.0];
        return;
    }
    // 将服务端/CDN 提供的绝对截止时间折算为剩余秒数后写入单调时钟，避免后续修改系统时间破坏过期判定。
    NSTimeInterval remaining = expirationDate.timeIntervalSinceNow;
    if (!isfinite(remaining) || remaining <= 0.0) {
        [self setObject:object forKey:key cost:cost useDefaultTTL:NO explicitTTL:-1.0];
        return;
    }
    [self setObject:object forKey:key cost:cost useDefaultTTL:NO explicitTTL:remaining];
}

- (BOOL)containsObjectForKey:(nullable id<NSCopying>)key {
    if (!key) {
        return NO;
    }
    NSTimeInterval now = self.timeProvider();
    BOOL exists = NO;
    SCLinkedNode *expiredNode = nil;

    os_unfair_lock_lock(&_lock);
    SCLinkedNode *node = self.map[key];
    if (node) {
        if ([node isExpiredAtTime:now]) {
            expiredNode = node;
            [self removeNodeLocked:node];
            self.expiredCount++;
        } else {
            exists = YES;
        }
    }
    os_unfair_lock_unlock(&_lock);

    if (expiredNode) {
        [self releaseObjectsOffLock:@[ expiredNode ]];
    }
    return exists;
}

- (void)removeObjectForKey:(nullable id<NSCopying>)key {
    if (!key) {
        return;
    }
    SCLinkedNode *removedNode = nil;

    os_unfair_lock_lock(&_lock);
    SCLinkedNode *node = self.map[key];
    if (node) {
        removedNode = node;
        [self removeNodeLocked:node];
        self.manualRemovalCount++;
    }
    os_unfair_lock_unlock(&_lock);

    if (removedNode) {
        [self releaseObjectsOffLock:@[ removedNode ]];
    }
}

- (void)removeAllObjects {
    [self removeAllObjectsWithCategory:NO isEviction:NO];
}

- (void)trimToCount:(NSUInteger)count {
    if (count == 0) {
        [self removeAllObjectsWithCategory:NO isEviction:YES];
        return;
    }
    NSMutableArray<SCLinkedNode *> *evictedNodes = nil;

    os_unfair_lock_lock(&_lock);
    if (self.list.count > count) {
        evictedNodes = [NSMutableArray array];
        while (self.list.count > count) {
            SCLinkedNode *evicted = [self evictTailNodeLocked];
            if (!evicted) {
                break;
            }
            [evictedNodes addObject:evicted];
        }
    }
    os_unfair_lock_unlock(&_lock);

    if (evictedNodes.count > 0) {
        [self releaseObjectsOffLock:evictedNodes];
    }
}

- (void)trimToCost:(NSUInteger)cost {
    NSMutableArray<SCLinkedNode *> *evictedNodes = nil;

    os_unfair_lock_lock(&_lock);
    if (_totalCost > cost) {
        evictedNodes = [NSMutableArray array];
        while (_totalCost > cost) {
            SCLinkedNode *evicted = [self evictTailNodeLocked];
            if (!evicted) {
                break;
            }
            [evictedNodes addObject:evicted];
        }
    }
    os_unfair_lock_unlock(&_lock);

    if (evictedNodes.count > 0) {
        [self releaseObjectsOffLock:evictedNodes];
    }
}

- (NSUInteger)removeExpiredObjects {
    NSTimeInterval now = self.timeProvider();
    NSMutableArray<SCLinkedNode *> *expiredNodes = nil;

    os_unfair_lock_lock(&_lock);
    SCLinkedNode *current = self.list.firstNode;
    while (current && !current.isSentinel) {
        // 先保存后继指针，避免当前节点被摘除后无法继续遍历。
        SCLinkedNode *next = current.next;
        if ([current isExpiredAtTime:now]) {
            if (!expiredNodes) {
                expiredNodes = [NSMutableArray array];
            }
            [self removeNodeLocked:current];
            [expiredNodes addObject:current];
            self.expiredCount++;
        }
        current = next;
    }
    os_unfair_lock_unlock(&_lock);

    if (expiredNodes.count > 0) {
        [self releaseObjectsOffLock:expiredNodes];
    }
    return expiredNodes.count;
}

- (void)handleMemoryWarning {
    if (!self.shouldRemoveAllObjectsOnMemoryWarning) {
        return;
    }
    [self removeAllObjectsWithCategory:YES isEviction:NO];
}

- (SCCacheStatistics *)statisticsSnapshot {
    os_unfair_lock_lock(&_lock);
    SCCacheStatistics *snapshot = [[SCCacheStatistics alloc] initWithHitCount:self.hitCount
                                                                    missCount:self.missCount
                                                                evictionCount:self.evictionCount
                                                                 expiredCount:self.expiredCount
                                                           manualRemovalCount:self.manualRemovalCount
                                                    memoryWarningRemovalCount:self.memoryWarningRemovalCount
                                                                   totalCount:self.list.count
                                                                    totalCost:_totalCost];
    os_unfair_lock_unlock(&_lock);
    return snapshot;
}

- (void)resetStatistics {
    os_unfair_lock_lock(&_lock);
    self.hitCount = 0;
    self.missCount = 0;
    self.evictionCount = 0;
    self.expiredCount = 0;
    self.manualRemovalCount = 0;
    self.memoryWarningRemovalCount = 0;
    os_unfair_lock_unlock(&_lock);
}

- (void)setCountLimit:(NSUInteger)countLimit {
    NSMutableArray<SCLinkedNode *> *evictedNodes = nil;

    os_unfair_lock_lock(&_lock);
    _countLimit = countLimit;
    if (countLimit > 0 && self.list.count > countLimit) {
        evictedNodes = [NSMutableArray array];
        while (self.list.count > countLimit) {
            SCLinkedNode *evicted = [self evictTailNodeLocked];
            if (!evicted) {
                break;
            }
            [evictedNodes addObject:evicted];
        }
    }
    os_unfair_lock_unlock(&_lock);

    if (evictedNodes.count > 0) {
        [self releaseObjectsOffLock:evictedNodes];
    }
}

- (void)setCostLimit:(NSUInteger)costLimit {
    NSMutableArray<SCLinkedNode *> *evictedNodes = nil;

    os_unfair_lock_lock(&_lock);
    _costLimit = costLimit;
    if (costLimit > 0 && _totalCost > costLimit) {
        evictedNodes = [NSMutableArray array];
        while (_totalCost > costLimit) {
            SCLinkedNode *evicted = [self evictTailNodeLocked];
            if (!evicted) {
                break;
            }
            [evictedNodes addObject:evicted];
        }
    }
    os_unfair_lock_unlock(&_lock);

    if (evictedNodes.count > 0) {
        [self releaseObjectsOffLock:evictedNodes];
    }
}

- (void)setDefaultTTL:(NSTimeInterval)defaultTTL {
    NSTimeInterval normalized = SCNormalizedTTL(defaultTTL);
    os_unfair_lock_lock(&_lock);
    _defaultTTL = normalized;
    os_unfair_lock_unlock(&_lock);
}

#pragma mark - Private Methods

- (void)setObject:(nullable id)object
           forKey:(nullable id<NSCopying>)key
             cost:(NSUInteger)cost
    useDefaultTTL:(BOOL)useDefaultTTL
      explicitTTL:(NSTimeInterval)explicitTTL {
    if (!key) {
        return;
    }
    if (!object) {
        [self removeObjectForKey:key];
        return;
    }

    // 1. 锁外完成不可变键拷贝与单调时间戳采样，最大限度缩短临界区。
    id<NSCopying> copiedKey = [key copyWithZone:nil];
    if (!copiedKey) {
        return;
    }
    NSTimeInterval now = self.timeProvider();
    BOOL immediatelyExpired = (!useDefaultTTL && (!isfinite(explicitTTL) || explicitTTL < 0.0));

    id replacedValue = nil;
    NSMutableArray<SCLinkedNode *> *removedNodes = nil;

    os_unfair_lock_lock(&_lock);

    // 2. 已过期 TTL 或单个对象成本超过 costLimit：拒绝存入，并删除旧值以防陈旧数据残留。
    if (immediatelyExpired || (_costLimit > 0 && cost > _costLimit)) {
        SCLinkedNode *staleNode = self.map[copiedKey];
        if (staleNode) {
            removedNodes = [NSMutableArray arrayWithObject:staleNode];
            [self removeNodeLocked:staleNode];
            if (immediatelyExpired) {
                self.expiredCount++;
            } else {
                self.manualRemovalCount++;
            }
        }
        os_unfair_lock_unlock(&_lock);
        if (removedNodes.count > 0) {
            [self releaseObjectsOffLock:removedNodes];
        }
        return;
    }

    // 3. 在锁内确定有效 TTL（若使用 defaultTTL，在锁内读取 _defaultTTL 保证无数据竞争）。
    NSTimeInterval effectiveTTL = useDefaultTTL ? _defaultTTL : explicitTTL;
    NSTimeInterval expirationTime =
        (isfinite(effectiveTTL) && effectiveTTL > 0.0) ? (now + effectiveTTL) : SCLinkedNodeNoExpiration;

    SCLinkedNode *existingNode = self.map[copiedKey];
    if (existingNode) {
        // 原地更新：先保留旧 value 到锁外释放，再扣旧成本、更新字段、移头防误伤、留空间淘汰、累加新成本。
        replacedValue = existingNode.value;
        _totalCost = SCSaturatedSubtract(_totalCost, existingNode.cost);
        existingNode.value = object;
        existingNode.cost = cost;
        existingNode.expirationTime = expirationTime;
        [self.list moveNodeToHead:existingNode];

        removedNodes = [self evictForIncomingCostLocked:cost preservingHead:YES];
        _totalCost = SCSaturatedAdd(_totalCost, cost);
        os_unfair_lock_unlock(&_lock);

        [self releaseValueOffLock:replacedValue nodes:removedNodes];
        return;
    }

    SCLinkedNode *node = [[SCLinkedNode alloc] initWithKey:copiedKey
                                                     value:object
                                                      cost:cost
                                            expirationTime:expirationTime];
    if (node.key && [self.list insertNodeAtHead:node]) {
        self.map[node.key] = node;
        removedNodes = [self evictForIncomingCostLocked:cost preservingHead:YES];
        _totalCost = SCSaturatedAdd(_totalCost, cost);
        if (_countLimit > 0 && self.list.count > _countLimit) {
            if (!removedNodes) {
                removedNodes = [NSMutableArray array];
            }
            while (self.list.count > _countLimit) {
                SCLinkedNode *evicted = [self evictTailNodeLocked];
                if (!evicted) {
                    break;
                }
                [removedNodes addObject:evicted];
            }
        }
    }
    os_unfair_lock_unlock(&_lock);

    if (removedNodes.count > 0) {
        [self releaseObjectsOffLock:removedNodes];
    }
}

- (void)removeAllObjectsWithCategory:(BOOL)isMemoryWarning isEviction:(BOOL)isEviction {
    NSMutableDictionary<id<NSCopying>, SCLinkedNode *> *oldMap = nil;
    SCLinkedList *oldList = nil;

    os_unfair_lock_lock(&_lock);
    NSUInteger removedCount = self.list.count;
    if (removedCount > 0) {
        // 锁内 O(1) 原子替换为空容器，确保任何对象开始析构之前缓存结构已经完全一致。
        oldMap = self.map;
        oldList = self.list;
        self.map = [NSMutableDictionary dictionary];
        self.list = [[SCLinkedList alloc] init];
        _totalCost = 0;
        if (isMemoryWarning) {
            self.memoryWarningRemovalCount += removedCount;
        } else if (isEviction) {
            self.evictionCount += removedCount;
        } else {
            self.manualRemovalCount += removedCount;
        }
    }
    os_unfair_lock_unlock(&_lock);

    if (oldMap && oldList) {
        [self releaseContainerOffLock:oldMap list:oldList];
    }
}

- (void)removeNodeLocked:(SCLinkedNode *)node {
    if (node.key) {
        [self.map removeObjectForKey:node.key];
    }
    if ([self.list removeNode:node]) {
        _totalCost = SCSaturatedSubtract(_totalCost, node.cost);
    }
}

- (nullable NSMutableArray<SCLinkedNode *> *)evictForIncomingCostLocked:(NSUInteger)incomingCost
                                                         preservingHead:(BOOL)preservingHead {
    if (_costLimit == 0) {
        return nil;
    }
    NSUInteger allowedCost = _costLimit - incomingCost;
    NSUInteger minCount = preservingHead ? 1 : 0;
    NSMutableArray<SCLinkedNode *> *evictedNodes = nil;
    while (self.list.count > minCount && _totalCost > allowedCost) {
        SCLinkedNode *evicted = [self evictTailNodeLocked];
        if (!evicted) {
            break;
        }
        if (!evictedNodes) {
            evictedNodes = [NSMutableArray array];
        }
        [evictedNodes addObject:evicted];
    }
    return evictedNodes;
}

- (nullable SCLinkedNode *)evictTailNodeLocked {
    SCLinkedNode *evicted = [self.list removeTailNode];
    if (!evicted) {
        return nil;
    }
    if (evicted.key) {
        [self.map removeObjectForKey:evicted.key];
    }
    _totalCost = SCSaturatedSubtract(_totalCost, evicted.cost);
    self.evictionCount++;
    return evicted;
}

- (void)releaseObjectsOffLock:(NSArray *)objects {
    if (objects.count == 0) {
        return;
    }
    if (self.shouldReleaseObjectsAsynchronously) {
        dispatch_async(self.releaseQueue, ^{
            @autoreleasepool {
                (void)objects.count;
            }
        });
    }
}

- (void)releaseValueOffLock:(nullable id)value nodes:(nullable NSArray<SCLinkedNode *> *)nodes {
    if (!value && nodes.count == 0) {
        return;
    }
    if (self.shouldReleaseObjectsAsynchronously) {
        dispatch_async(self.releaseQueue, ^{
            @autoreleasepool {
                (void)value;
                (void)nodes.count;
            }
        });
    }
}

- (void)releaseContainerOffLock:(NSMutableDictionary *)map list:(SCLinkedList *)list {
    dispatch_block_t cleanup = ^{
        @autoreleasepool {
            [map removeAllObjects];
            [list removeAllNodes];
        }
    };
    if (self.shouldReleaseObjectsAsynchronously) {
        dispatch_async(self.releaseQueue, cleanup);
    } else {
        cleanup();
    }
}

- (void)setupAutoTrimTimerIfNeeded {
    if (self.autoTrimInterval <= 0.0) {
        return;
    }
    dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0);
    self.trimQueue = dispatch_queue_create("com.spotify.memory-cache.trim", attr);
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self.trimQueue);
    uint64_t intervalNs = (uint64_t)(self.autoTrimInterval * (NSTimeInterval)NSEC_PER_SEC);
    if (intervalNs == 0) {
        intervalNs = 1;
    }
    uint64_t leewayNs = MAX((uint64_t)(NSEC_PER_SEC / 10), intervalNs / 10);
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)intervalNs), intervalNs, leewayNs);
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(timer, ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        [strongSelf removeExpiredObjects];
    });
    self.trimTimer = timer;
    dispatch_resume(timer);
}

- (void)registerSystemNotifications {
#if TARGET_OS_IOS
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    if (self.shouldRemoveAllObjectsOnMemoryWarning) {
        [center addObserver:self
                   selector:@selector(handleMemoryWarning)
                       name:UIApplicationDidReceiveMemoryWarningNotification
                     object:nil];
    }
    if (self.shouldRemoveAllObjectsWhenEnteringBackground) {
        [center addObserver:self
                   selector:@selector(handleDidEnterBackground)
                       name:UIApplicationDidEnterBackgroundNotification
                     object:nil];
    }
#endif
}

- (void)handleDidEnterBackground {
    if (!self.shouldRemoveAllObjectsWhenEnteringBackground) {
        return;
    }
    [self removeAllObjectsWithCategory:YES isEviction:NO];
}

#pragma mark - Getters

- (NSUInteger)totalCount {
    os_unfair_lock_lock(&_lock);
    NSUInteger count = self.list.count;
    os_unfair_lock_unlock(&_lock);
    return count;
}

- (NSUInteger)totalCost {
    os_unfair_lock_lock(&_lock);
    NSUInteger cost = _totalCost;
    os_unfair_lock_unlock(&_lock);
    return cost;
}

- (NSUInteger)countLimit {
    os_unfair_lock_lock(&_lock);
    NSUInteger limit = _countLimit;
    os_unfair_lock_unlock(&_lock);
    return limit;
}

- (NSUInteger)costLimit {
    os_unfair_lock_lock(&_lock);
    NSUInteger limit = _costLimit;
    os_unfair_lock_unlock(&_lock);
    return limit;
}

- (NSTimeInterval)defaultTTL {
    os_unfair_lock_lock(&_lock);
    NSTimeInterval ttl = _defaultTTL;
    os_unfair_lock_unlock(&_lock);
    return ttl;
}

@end

NS_ASSUME_NONNULL_END
