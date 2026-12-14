//
//  SCCacheStatistics.h
//  Spotify
//
//  Created by MacBook Air on 2026/12/9.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * 不可变缓存统计快照对象（线程安全值语义，为调试与 Task 20 性能分析提供一致指标）。
 *
 * 严格区分 5 类事件：
 * - 命中（hitCount）
 * - 未命中（missCount，含键不存在与因 TTL 过期导致的未命中）
 * - 容量淘汰（evictionCount：数量/成本超限、动态缩容、trimToCount/trimToCost）
 * - TTL 过期清理（expiredCount：读取惰性删除与主动过期清理）
 * - 主动删除（manualRemovalCount：removeObjectForKey / setObject:nil / removeAllObjects）
 * - 内存警告/后台清理（memoryWarningRemovalCount）
 */
@interface SCCacheStatistics : NSObject <NSCopying>

/// 缓存命中次数。
@property (nonatomic, assign, readonly) NSUInteger hitCount;

/// 缓存未命中次数（包含键不存在和读取时发现已过期）。
@property (nonatomic, assign, readonly) NSUInteger missCount;

/// 因容量或成本限制触发的 LRU 淘汰次数。
@property (nonatomic, assign, readonly) NSUInteger evictionCount;

/// 因 TTL 到期被惰性或主动清理的条目数。
@property (nonatomic, assign, readonly) NSUInteger expiredCount;

/// 调用方主动删除或清空的条目数。
@property (nonatomic, assign, readonly) NSUInteger manualRemovalCount;

/// 因系统内存警告或退后台清理的条目数。
@property (nonatomic, assign, readonly) NSUInteger memoryWarningRemovalCount;

/// 生成快照时缓存内的当前条目总数。
@property (nonatomic, assign, readonly) NSUInteger totalCount;

/// 生成快照时缓存内的当前估算总成本。
@property (nonatomic, assign, readonly) NSUInteger totalCost;

/// 缓存命中率：hitCount / (hitCount + missCount)，无查询时返回 0.0。
@property (nonatomic, assign, readonly) double hitRate;

/// 指定初始化方法：构造全字段一致的不可变统计快照。
- (instancetype)initWithHitCount:(NSUInteger)hitCount
                       missCount:(NSUInteger)missCount
                   evictionCount:(NSUInteger)evictionCount
                    expiredCount:(NSUInteger)expiredCount
              manualRemovalCount:(NSUInteger)manualRemovalCount
       memoryWarningRemovalCount:(NSUInteger)memoryWarningRemovalCount
                      totalCount:(NSUInteger)totalCount
                       totalCost:(NSUInteger)totalCost NS_DESIGNATED_INITIALIZER;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
