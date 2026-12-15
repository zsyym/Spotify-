#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 默认内联存储阈值：20 KB（<= 20 KB 存 SQLite inline_data，> 20 KB 存独立文件）。
FOUNDATION_EXPORT NSUInteger const SCDiskCacheDefaultInlineThreshold;

/// 默认最大磁盘缓存体积：64 MB。
FOUNDATION_EXPORT NSUInteger const SCDiskCacheDefaultSizeLimit;

/// 默认设备最小保留可用空间：50 MB（防止缓存写满用户磁盘）。
FOUNDATION_EXPORT NSUInteger const SCDiskCacheDefaultFreeDiskSpaceLimit;

/// 默认后台定时清理间隔：60 秒。
FOUNDATION_EXPORT NSTimeInterval const SCDiskCacheDefaultAutoTrimInterval;

/**
 * SCDiskCache 初始化配置对象（支持 NSCopying）。
 *
 * 约定：
 * - sizeLimit == 0 表示不限制总字节数；countLimit == 0 表示不限制条目数量。
 * - defaultTTL <= 0 表示默认永不过期（基于 UTC 时间戳持久化）。
 * - freeDiskSpaceLimit == 0 表示不检查设备剩余磁盘空间。
 * - autoTrimInterval <= 0 表示关闭后台定时清理。
 */
@interface SCDiskCacheConfiguration : NSObject <NSCopying>

/// 缓存命名空间名称（如 "lyrics"、"metadata"）。
@property (nonatomic, copy, nullable) NSString *name;

/// 磁盘缓存根目录 URL（必填，推荐位于 Library/Caches/com.spotify.cache/<name>）。
@property (nonatomic, copy, readonly) NSURL *directoryURL;

/// 混合存储内联阈值（单位：字节，默认 20 KB；0 表示全文件存储，NSUIntegerMax 表示全 SQLite 存储）。
@property (nonatomic, assign) NSUInteger inlineThreshold;

/// 最大缓存总字节数限制（默认 64 MB；0 表示不限制）。
@property (nonatomic, assign) NSUInteger sizeLimit;

/// 最大缓存条目数限制（默认 0，不限制）。
@property (nonatomic, assign) NSUInteger countLimit;

/// 默认相对 TTL（单位：秒，默认 0 表示永不过期；落盘时换算为 UTC 截止时间戳）。
@property (nonatomic, assign) NSTimeInterval defaultTTL;

/// 设备最小保留剩余磁盘空间（单位：字节，默认 50 MB；0 表示不限制）。
@property (nonatomic, assign) NSUInteger freeDiskSpaceLimit;

/// 后台定时清理间隔（单位：秒，默认 60 秒；<= 0 表示关闭）。
@property (nonatomic, assign) NSTimeInterval autoTrimInterval;

/// 是否对根目录设置 NSURLIsExcludedFromBackupKey 以避免同步至 iCloud（默认 YES）。
@property (nonatomic, assign) BOOL shouldExcludeFromBackup;

/// 便捷工厂：按命名空间自动定位到 Library/Caches/com.spotify.cache/<name>。
+ (instancetype)configurationWithName:(NSString *)name;

/// 便捷工厂：使用显式根目录创建配置（单元测试推荐传入临时目录）。
+ (instancetype)configurationWithDirectoryURL:(NSURL *)directoryURL;

/// 指定初始化方法：创建带合法根目录的配置对象。
- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL NS_DESIGNATED_INITIALIZER;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
