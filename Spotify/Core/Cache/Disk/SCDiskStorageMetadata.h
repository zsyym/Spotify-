#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 表示永不过期的持久化时间戳常量（<= 0 均视为永不过期）。
FOUNDATION_EXPORT NSTimeInterval const SCDiskStorageNoExpiration;
FOUNDATION_EXPORT NSTimeInterval const SCDiskClockRollbackTolerance;

/**
 * 不可变磁盘缓存条目元数据模型（对应 SQLite cache_entries 表中的一行元信息）。
 *
 * 注意：
 * - 不直接携带主数据体，保持元数据查询与淘汰扫描的低内存占用。
 * - 所有时间字段均采用 UTC Unix 时间戳（timeIntervalSince1970），确保跨 App/系统重启后依然有效。
 */
@interface SCDiskStorageMetadata : NSObject <NSCopying>

/// 原始业务缓存键。
@property (nonatomic, copy, readonly) NSString *key;

/// 独立文件存储时在 data/ 目录下的 SHA-256 文件名；若为 nil 表示数据内联于 SQLite inline_data 列。
@property (nonatomic, copy, readonly, nullable) NSString *filename;

/// 数据有效负载字节数。
@property (nonatomic, assign, readonly) NSUInteger size;

/// 条目创建或最近覆写时的 UTC Unix 时间戳。
@property (nonatomic, assign, readonly) NSTimeInterval createdTime;

/// 条目最近一次读取或写入的 UTC Unix 时间戳（驱动磁盘 LRU 排序）。
@property (nonatomic, assign, readonly) NSTimeInterval lastAccessTime;

/// 过期截止 UTC Unix 时间戳（<= 0 表示永不过期）。
@property (nonatomic, assign, readonly) NSTimeInterval expirationTime;

/// 可选业务扩展元数据（如格式版本号、MIME 类型，或未来 Task 18 音频分片元信息）。
@property (nonatomic, copy, readonly, nullable) NSData *extendedData;

/// 是否为 SQLite 内联存储（filename.length == 0）。
@property (nonatomic, assign, readonly, getter=isInline) BOOL inlineStorage;

/// 将任意业务缓存键映射为定长 64 字符小写十六进制 SHA-256 安全文件名（防路径穿越与超长文件名）。
+ (NSString *)SHA256FilenameForKey:(NSString *)key;

/// 指定初始化方法：构造不可变磁盘元数据记录。
- (instancetype)initWithKey:(NSString *)key
                   filename:(nullable NSString *)filename
                       size:(NSUInteger)size
                createdTime:(NSTimeInterval)createdTime
             lastAccessTime:(NSTimeInterval)lastAccessTime
             expirationTime:(NSTimeInterval)expirationTime
               extendedData:(nullable NSData *)extendedData NS_DESIGNATED_INITIALIZER;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

/// 判断在指定 UTC Unix 时间戳下该条目是否已过期（包含对系统时间大幅倒拨的保守防御）。
- (BOOL)isExpiredAtTime:(NSTimeInterval)currentEpochTime;

@end

NS_ASSUME_NONNULL_END
