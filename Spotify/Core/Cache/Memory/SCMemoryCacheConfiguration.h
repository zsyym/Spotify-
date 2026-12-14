//
//  SCMemoryCacheConfiguration.h
//  Spotify
//
//  Created by MacBook Air on 2026/12/9.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * SCMemoryCache 初始化配置对象（支持 NSCopying）。
 *
 * 约定：
 * - countLimit == 0 表示不限制缓存条目数量。
 * - costLimit == 0 表示不限制缓存总成本。
 * - defaultTTL <= 0 表示默认永不过期（单调时钟相对有效期，单位：秒）。
 * - autoTrimInterval <= 0 表示关闭后台定时主动过期清理。
 * - cost 为业务估算权重，不一定等于真实物理内存占用。
 */
@interface SCMemoryCacheConfiguration : NSObject <NSCopying>

/// 缓存实例名称（便于日志与调试区分不同业务缓存）。
@property (nonatomic, copy, nullable) NSString *name;

/// 最大缓存条目数量限制（0 表示不限制，默认 0）。
@property (nonatomic, assign) NSUInteger countLimit;

/// 最大缓存总成本限制（0 表示不限制，默认 0）。
@property (nonatomic, assign) NSUInteger costLimit;

/// 默认相对 TTL（单位：秒；<= 0 表示永不过期，默认 0）。
@property (nonatomic, assign) NSTimeInterval defaultTTL;

/// 后台主动过期清理间隔（单位：秒；<= 0 表示关闭定时器，默认 0）。
@property (nonatomic, assign) NSTimeInterval autoTrimInterval;

/// 收到系统内存警告时是否自动清空缓存（默认 YES）。
@property (nonatomic, assign) BOOL shouldRemoveAllObjectsOnMemoryWarning;

/// App 进入后台时是否自动清空缓存（默认 NO）。
@property (nonatomic, assign) BOOL shouldRemoveAllObjectsWhenEnteringBackground;

/// 是否在后台低优先级队列中异步释放被移除/淘汰的对象（默认 YES，避免主线程集中析构卡顿）。
@property (nonatomic, assign) BOOL shouldReleaseObjectsAsynchronously;

/// 返回默认配置。
+ (instancetype)defaultConfiguration;

@end

NS_ASSUME_NONNULL_END
