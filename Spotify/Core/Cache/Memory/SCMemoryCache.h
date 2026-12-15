//
//  SCMemoryCache.h
//  Spotify
//
//  Created by MacBook Air on 2026/12/8.
//

#import <Foundation/Foundation.h>

#import "SCCacheStatistics.h"
#import "SCMemoryCacheConfiguration.h"

NS_ASSUME_NONNULL_BEGIN

/// 可注入的单调时钟时间源 Block（返回单调递增秒数；默认使用 CLOCK_MONOTONIC_RAW，测试可注入虚拟时钟）。
typedef NSTimeInterval (^SCCacheTimeProvider)(void);

/**
 * 线程安全、泛型、严格 LRU 内存缓存（Task 16 完整版）。
 *
 * 核心能力：
 * - 哈希表 + 双向链表：平均 O(1) 单节点读写、更新、删除与单节点 LRU 淘汰；批量淘汰 O(k)，主动全量过期清理 O(N)。
 * - 双重上限：支持 countLimit 与 costLimit，防整数溢出与单对象超限血洗缓存。
 * - TTL 过期：基于单调时钟的相对 TTL 与面向 CDN 资源的绝对截止时间（expirationDate），支持惰性删除与主动/定时清理。
 * - 线程安全：采用 os_unfair_lock 统一隔离内部状态，所有对象析构与外部时钟调用均在锁外执行，避免长占锁与重入死锁。
 * - 内存警告与统计：支持系统内存警告原子交换清空、锁外异步批量释放，以及不可变 SCCacheStatistics 统计快照。
 */
@interface SCMemoryCache<KeyType : id <NSCopying>, ObjectType> : NSObject

/// 缓存名称（只读，初始化时确定）。
@property (nonatomic, copy, readonly, nullable) NSString *name;

/// 当前缓存中的对象数量（线程安全读取）。
@property (nonatomic, assign, readonly) NSUInteger totalCount;

/// 当前缓存中的估算总成本（线程安全读取）。
@property (nonatomic, assign, readonly) NSUInteger totalCost;

/// 最大缓存数量限制（0 表示不限制；动态调小后立即按 LRU 淘汰超出部分）。
@property (nonatomic, assign) NSUInteger countLimit;

/// 最大缓存总成本限制（0 表示不限制；动态调小后立即按 LRU 淘汰超出部分）。
@property (nonatomic, assign) NSUInteger costLimit;

/// 默认相对 TTL（单位：秒；<= 0 表示默认永不过期；仅影响后续写入）。
@property (nonatomic, assign) NSTimeInterval defaultTTL;

/// 收到系统内存警告时是否自动清空缓存（初始化配置确定）。
@property (nonatomic, assign, readonly) BOOL shouldRemoveAllObjectsOnMemoryWarning;

/// 进入后台时是否自动清空缓存（初始化配置确定）。
@property (nonatomic, assign, readonly) BOOL shouldRemoveAllObjectsWhenEnteringBackground;

/// 是否在后台低优先级队列异步释放被移除对象（初始化配置确定）。
@property (nonatomic, assign, readonly) BOOL shouldReleaseObjectsAsynchronously;

/// 指定初始化方法：支持注入配置对象与可测试单调时间源（timeProvider 为 nil 时使用系统单调时钟）。
- (instancetype)initWithConfiguration:(nullable SCMemoryCacheConfiguration *)configuration
                         timeProvider:(nullable SCCacheTimeProvider)timeProvider NS_DESIGNATED_INITIALIZER;

/// 便捷初始化方法：使用默认单调时钟与指定配置。
- (instancetype)initWithConfiguration:(nullable SCMemoryCacheConfiguration *)configuration;

/// 便捷初始化方法：仅指定数量限制。
- (instancetype)initWithCountLimit:(NSUInteger)countLimit;

/// 便捷初始化方法：创建默认配置内存缓存。
- (instancetype)init;

/// 读取指定键对应的缓存对象；未过期命中会提升至 MRU 头部；已过期则惰性删除并计为 miss + expired。
- (nullable ObjectType)objectForKey:(nullable KeyType)key;

/// 写入或更新缓存（cost = 0，使用 defaultTTL）；key 为 nil 则忽略；object 为 nil 等价于删除该 key。
- (void)setObject:(nullable ObjectType)object forKey:(nullable KeyType)key;

/// 写入或更新缓存并指定估算成本（使用 defaultTTL）。
- (void)setObject:(nullable ObjectType)object forKey:(nullable KeyType)key cost:(NSUInteger)cost;

/// 写入或更新缓存并显式指定相对 TTL（> 0 表示存活秒数；== 0 表示永不过期；< 0 或非有限数视为已失效并清理旧键）。
- (void)setObject:(nullable ObjectType)object
           forKey:(nullable KeyType)key
             cost:(NSUInteger)cost
              ttl:(NSTimeInterval)ttl;

/// 写入或更新缓存并指定绝对过期日期（适合音频 CDN 服务端截止时间；nil 表示永不过期；已过期日期将拒绝写入并删旧键）。
- (void)setObject:(nullable ObjectType)object
            forKey:(nullable KeyType)key
              cost:(NSUInteger)cost
    expirationDate:(nullable NSDate *)expirationDate;

/// 判断指定键是否存在且未过期（不改变 LRU 顺序，不计入 hit/miss；若已过期会顺带惰性清理）。
- (BOOL)containsObjectForKey:(nullable KeyType)key;

/// 主动删除指定键对应的缓存对象。
- (void)removeObjectForKey:(nullable KeyType)key;

/// 主动清空全部缓存对象（锁内原子交换，锁外释放对象）。
- (void)removeAllObjects;

/// 主动按 LRU 顺序淘汰，直到 totalCount <= count（时间复杂度 O(k)）。
- (void)trimToCount:(NSUInteger)count;

/// 主动按 LRU 顺序淘汰，直到 totalCost <= cost（时间复杂度 O(k)）。
- (void)trimToCost:(NSUInteger)cost;

/// 主动全量扫描并清理所有已过期对象（时间复杂度 O(N)），返回本次清理数量。
- (NSUInteger)removeExpiredObjects;

/// 手动触发内存警告清理逻辑（系统收到 UIApplicationDidReceiveMemoryWarningNotification 时也会自动调用）。
- (void)handleMemoryWarning;

/// 返回当前时刻线程安全的不可变统计快照。
- (SCCacheStatistics *)statisticsSnapshot;

/// 重置累计统计计数器（保留当前缓存数据及 totalCount / totalCost）。
- (void)resetStatistics;

@end

NS_ASSUME_NONNULL_END
