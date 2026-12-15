# Task 17：自研磁盘缓存与多级缓存学习记录（SCDiskCache & SCDataCache）

> **阅读入口**　[源码导读与故障推演](#source-guide) · [测试记录](#verification) · [44 道面试题与参考答案](17-Disk-Cache-Interview.md)
>
> 本文档为 Spotify iOS 工程 Task 17 的持续维护技术学习文档，采用教学式开发节奏，按子任务（Task 17.1 ~ 17.10）增量沉淀原理、架构、参考实现、代码审查记录、测试结果与面试复盘。
>
> 配套架构与工程调研文档：[17-Disk-Cache-Design.md](../design/17-Disk-Cache-Design.md)

---

## Task 17.1：磁盘缓存基础、iOS 沙盒存储与混合存储架构

### 1. 学习目标

在动手写第一行磁盘缓存代码前，彻底弄明白 5 个核心工程问题：
1. **放哪里？** iOS 沙盒四大目录的本质差异、系统清理策略与 App Store iCloud 审核红线。
2. **怎么存？** 为什么不直接全存文件，也不直接全存 SQLite，而是采用 **20KB 阈值的混合存储（SQLite + 文件系统）**？
3. **怎么防损坏？** 进程随时可能被 Jetsam 强杀或断电，如何用**原子写入（Atomic Write）**杜绝半成品损坏？
4. **怎么算过期？** 为什么 Task 16 内存缓存用**单调时钟**，而 Task 17 磁盘缓存跨重启必须使用 **UTC 墙上时钟**？
5. **怎么不卡 UI？** 磁盘 I/O 与内存操作在量级与线程模型上的根本区别。

---

### 2. iOS 沙盒目录选型与审核红线

在 iOS 上，App 只能在自己的沙盒（Sandbox）内读写文件。四大核心目录职责绝对不能混用：

| 目录 | 获取 API | iCloud / iTunes 备份 | 系统低空间自动清理 | 典型用途与本工程映射 |
|---|---|---|---|---|
| **`Documents/`** | `NSDocumentDirectory` | **自动备份** | 永不自动清理 | 用户显式创建、不可再生的文档（若把大量可重新下载的缓存放这里，**App Store 审核会因违反 2.23 准则直接被拒**！） |
| **`Library/Application Support/`** | `NSApplicationSupportDirectory` | **自动备份**（除非手动排除） | 永不自动清理 | App 运行必需的持久化状态，例如本工程的 [SCPlaybackManager.m](../../Spotify/Player/Services/SCPlaybackManager.m) 存放 `Spotify/playback-queue.json` |
| **`Library/Caches/`（Task 17 选型）** | `NSCachesDirectory` | **不备份**（仍建议显式设 `NSURLIsExcludedFromBackupKey`） | 磁盘极度紧张且 App 未运行时系统可清理 | **一切可从服务端重新获取的缓存**：`SDWebImage` 图片缓存、本工程自研 `SCDiskCache`（歌词、业务元数据、未来 Task 18 音频缓冲） |
| **`tmp/`** | `NSTemporaryDirectory()` | 不备份 | App 未运行时系统随时可能清空 | 极短生命周期临时文件 |

> **关键工程习惯**：创建缓存目录后，即使已在 `Library/Caches/` 下，也主动设置 `[dirURL setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil]`，这是防御性编程的最佳实践（兼容未来自定义根目录放到非 Caches 路径的场景）。

---

### 3. 三种磁盘存储方案的深度权衡：纯文件 vs 纯 SQLite vs 混合存储

这是 iOS 磁盘缓存架构里最经典的面试题与设计分水岭：

#### 方案 A：纯文件系统（一个 Key 一个文件）
- **优点**：大文件（几百 KB ~ 几十 MB）顺序读写快，可做流式读取、文件映射（`mmap`），不把 SQLite 单库文件撑到几百 MB 导致 B-Tree 碎片与 `VACUUM` 昂贵。
- **致命缺点**：
  1. **小文件性能极差**：每个小文件都要经历 `open()` → `read()/write()` → `close()` + inode 元数据分配 + 文件系统块对齐浪费（APFS 常见 4KB 块，存 500 字节歌词实际占 4KB 磁盘，空间放大 8 倍！）。
  2. **LRU 与容量统计极慢**：想知道总缓存大小或按“最后访问时间”淘汰最旧的 50 个文件，必须枚举整个目录逐个 `stat()` 并在内存排序——文件数上千时极其耗时，且 `atime` 在现代文件系统上常被关闭（`noatime`）导致 LRU 失效！

#### 方案 B：纯 SQLite（所有数据统统存 BLOB）
- **优点**：单次查询就能搞定存在性、元数据、过期判断与 LRU 排序（B-Tree 索引）；小于一页的小对象读写甚至比文件系统快（SQLite 官方实测小对象读取比单独 `open/read/close` 快 35%）。
- **致命缺点**：
  1. **大对象写放大与内存峰值**：把几 MB 的数据写进 SQLite `BLOB`，WAL 日志 + 主库页分裂会导致双倍甚至多倍磁盘写入，且查询时一次性把大 `BLOB` 读进堆内存，容易触发内存峰值。
  2. **大对象删除不立刻归还磁盘空间**：SQLite `DELETE` 只是标记空闲页（Freelist），不会立刻缩小 `.sqlite` 文件体积（除非耗时的 `VACUUM` 锁整库重建），用户点完“清除缓存”发现占用空间没降！

#### 方案 C：混合存储（SQLite 索引 + 阈值拆层，Task 17 选型！）
参考 SQLite 官方基准和 `YYDiskCache` 的经典实测拐点（约 **20 KB**）：
- **所有条目**都在 SQLite（`cache_entries` 表）里登记元数据：`key`、`filename`、`size`、`created_time`、`last_access_time`、`expiration_time`、`extended_data`。
- **小对象（`data.length <= 20 KB`，例如几乎所有 LRC/YRC 歌词和 JSON 详情）**：直接存入 SQLite 的 `inline_data BLOB` 列，`filename = NULL`。单次 SQL 搞定读写，零多余文件句柄、零 4KB 块碎片浪费！
- **大对象（`data.length > 20 KB`，例如超大专辑/歌单完整包、未来大二进制资源）**：原始二进制流独立写入 `data/<sha256>` 文件，SQLite 仅保存元信息和 `filename`，`inline_data = NULL`。删除时把文件移入 `trash/` 后台异步 `unlink`，磁盘空间立刻真实释放！

```mermaid
flowchart LR
    Data["待写入 NSData"] --> Size{"size <= 20 KB ?"}
    Size -- "是（小对象：歌词/接口摘要）" --> Inline["SQLite inline_data BLOB\n单次事务完成 · 无 inode 开销 · 无 4KB 对齐浪费"]
    Size -- "否（大对象：大包体/媒体数据）" --> File["tmp/ 写入 -> 原子 rename 到 data/<sha256>\nSQLite 仅存 filename 与元数据 · 移入垃圾箱后异步删除"]
```

---

### 4. 崩溃一致性与原子写入（为什么绝不能直接覆写目标文件？）

移动端随时可能被系统 Jetsam 强杀、用户上滑杀进程或电量耗尽关机。
- **错误写法**：直接打开 `data/<sha256>` 从头开始写，写到 60% 时 App 闪退 → 磁盘上留下一个**半成品损坏文件**，下次冷启动读取时解析崩溃或播出一半噪音！
- **正确做法（Write-Then-Rename 原子替换）**：
  1. 先写入 `tmp/<uuid>.tmp` 临时文件；
  2. 数据完整落盘后，通过 POSIX `rename()`（或 `NSDataWritingAtomic`）将其**原子移动**为 `data/<sha256>`（同一 APFS 文件系统内的 `rename` 是原子元数据操作：要么看到完整旧文件，要么看到完整新文件，绝不会出现写了一半的残缺文件！）；
  3. 再更新 SQLite 索引（开启 WAL 模式，事务具备 ACID 原子性）；
  4. 启动或空闲时清理残留的 `tmp/` 文件，并通过“索引 ↔ 文件双向对账”清理极端崩溃遗留的孤儿文件。

---

### 5. 关键架构对比：L1 内存缓存（Task 16）vs L2 磁盘缓存（Task 17）

| 对比维度 | L1 内存缓存 (`SCMemoryCache`, Task 16) | L2 磁盘缓存 (`SCDiskCache`, Task 17) |
|---|---|---|
| **访问耗时** | 微秒级（$\mu\text{s}$） | 毫秒级（$\text{ms}$，涉及系统调用、闪存 I/O 与 SQLite） |
| **主线程调用策略** | 可直接主线程同步读写 | **主线程严禁同步大 I/O**；提供异步回调 API（后台串行队列执行）为主，同步 API 仅限后台线程使用 |
| **存储形态** | 任意 Objective-C 对象引用（无需序列化） | 字节流 `NSData`（需要序列化/反序列化，如 JSON / `NSSecureCoding` / `YYModel`） |
| **TTL 时钟选择** | **单调时钟 `CLOCK_MONOTONIC_RAW`**（进程内防改时间、休眠不暂停） | **UTC 墙上时钟 `timeIntervalSince1970`**（因为重启手机后单调时钟会归零重置！同时需防御系统时间倒流异常） |
| **淘汰依据** | 双向链表内存指针顺序（严格 LRU） | SQLite `last_access_time` 索引排序（磁盘 LRU） + `sizeLimit` / `countLimit` / `freeDiskSpaceLimit` |
| **内存警告响应** | 立即原子交换并后台释放全部内存条目 | **不受内存警告清空**（这正是保留 L2 的核心价值：内存被清后仍可从磁盘毫秒级恢复，无需重走网络！） |
| **敏感短期数据** | 允许短期缓存（如 `SCPlaybackResource` 按 `reuseUntil - 5s`） | **严禁落盘短期签名音频 URL**（防止过期错播与安全凭据持久化风险） |

---

### 6. Task 17.1 思考题（自检）

1. 如果把 `SCDiskCache` 的根目录错设在了 `Documents/` 目录下，上线 App Store 会遇到什么问题？
2. 为什么 Task 16 内存缓存我们刻意用 `CLOCK_MONOTONIC_RAW` 而不用 `NSDate`，但到了 Task 17 磁盘缓存却必须存 UTC Unix 时间戳（`timeIntervalSince1970`）？
3. 如果某条 Key 原本存了一个 50 KB 的大文件（存在 `data/` 下），后来被更新成了一个 5 KB 的小对象（改走 SQLite `inline_data`），如果不小心忘了做一件事，磁盘上会发生什么？

---

## Task 17.2：磁盘配置、不可变元数据模型与 SHA-256 安全文件名映射

### 1. 学习目标

构建磁盘缓存最底层的配置容器 `SCDiskCacheConfiguration` 与不可变元数据模型 `SCDiskStorageMetadata`，重点掌握：
- 为什么磁盘配置必须强制绑定非空 `directoryURL`（禁用无参 `init`/`new`），并对命名空间字符串做路径穿越清洗。
- 为什么**绝不能直接用原始业务 Key 作为文件名**，以及为什么用 **`CC_SHA256`** 替代已废弃的 `CC_MD5`。
- 不可变元数据模型与主数据体分离的设计思想（元数据扫表、淘汰排序不加载大文件）。
- 跨重启 UTC 时间戳过期判定如何兼容 NTP 轻微抖动，同时防御用户大幅向后倒拨系统时钟。

### 2. 基础原理

#### （1）路径穿越防护与 SHA-256 安全键映射
在 Spotify 工程中，真实业务 Key 类似：`http://192.168.1.49:3000/|186016|yrc-lrc|v2`。如果直接拿 Key 拼文件路径：
1. 包含 `/`、`:`、`|` 等非法路径字符，文件创建会直接失败；
2. 恶意或异常 Key（如 `../../Documents/secret`）会触发**路径穿越攻击（Path Traversal）**，越权覆写缓存目录外的文件；
3. 超长 URL 超过 APFS 单文件名 255 字节上限。

因此两处都要做安全治理：
- **目录命名空间清洗**（`SCSanitizedNamespaceName`）：只允许 `[A-Za-z0-9._-]`，其余字符替换为 `_`，并拦截 `""`、`"."`、`".."` 统一兜底为 `"default"`。
- **文件键哈希**（`SHA256FilenameForKey:`）：使用 Apple 原生 `<CommonCrypto/CommonDigest.h>` 中的 `CC_SHA256`（无需引入第三方库、ARM64 硬件加速，且避免 iOS 13+ `CC_MD5` 弃用告警与碰撞风险），把任意长度、任意字符的 UTF-8 Key 确定性映射为**定长 64 字符小写十六进制文件名**（`[0-9a-f]{64}`）。

#### （2）跨重启 UTC 时间戳与“时钟倒拨”防御
磁盘缓存必须跨重启保留，不能存重启归零的 `CLOCK_MONOTONIC_RAW`，而要存 `NSDate.timeIntervalSince1970`（UTC Unix 秒数）。但墙上时钟存在用户手动把系统时间往回拨 1 天的风险：
- 如果写入时 `createdTime = T`，`expirationTime = T + 1800`，用户把系统时间拨回 `T - 86400`，那么单纯判断 `now >= expirationTime` 会返回 `NO`，导致本该 30 分钟过期的条目错误存活一天多！
- **防御机制**：允许 `SCClockRollbackTolerance = 60.0` 秒的正常 NTP 校时微调；对**有限 TTL 条目（`expirationTime > 0`）**，一旦发现 `currentEpochTime + 60.0 < createdTime`（系统时间大幅倒流到创建时间之前），保守判定为已过期（`YES`），宁可重拉一次网络也不返回陈旧数据。永不过期条目（`expirationTime <= 0`）不受影响。

### 3. 完整参考代码（`Spotify/Core/Cache/Disk/`）

> 以下保留 17.2 的初版教学示例。工程版增加了 Release 目录参数检查，并让 SQL 与模型共用倒拨容差。请以 [Disk 源码](../../Spotify/Core/Cache/Disk/) 为准。

#### （1）`SCDiskCacheConfiguration.h`

```objc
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
```

#### （2）`SCDiskCacheConfiguration.m`

```objc
#import "SCDiskCacheConfiguration.h"

NS_ASSUME_NONNULL_BEGIN

NSUInteger const SCDiskCacheDefaultInlineThreshold = 20 * 1024;
NSUInteger const SCDiskCacheDefaultSizeLimit = 64 * 1024 * 1024;
NSUInteger const SCDiskCacheDefaultFreeDiskSpaceLimit = 50 * 1024 * 1024;
NSTimeInterval const SCDiskCacheDefaultAutoTrimInterval = 60.0;

static NSString *SCSanitizedNamespaceName(NSString *name) {
    NSCharacterSet *allowed = [NSCharacterSet
        characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"];
    NSMutableString *sanitized = [NSMutableString stringWithCapacity:name.length];
    for (NSUInteger i = 0; i < name.length; i++) {
        unichar ch = [name characterAtIndex:i];
        if ([allowed characterIsMember:ch]) {
            [sanitized appendFormat:@"%C", ch];
        } else {
            [sanitized appendString:@"_"];
        }
    }
    // 防止 "."、".." 或空字符串导致目录路径穿越。
    if (sanitized.length == 0 || [sanitized isEqualToString:@"."] || [sanitized isEqualToString:@".."]) {
        return @"default";
    }
    return [sanitized copy];
}

@implementation SCDiskCacheConfiguration

#pragma mark - Lifecycle

+ (instancetype)configurationWithName:(NSString *)name {
    NSString *safeName = SCSanitizedNamespaceName(name);
    NSURL *cachesDir =
        [[NSFileManager defaultManager] URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    if (!cachesDir) {
        cachesDir = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
    }
    NSURL *rootURL = [[cachesDir URLByAppendingPathComponent:@"com.spotify.cache"
                                                 isDirectory:YES] URLByAppendingPathComponent:safeName isDirectory:YES];
    SCDiskCacheConfiguration *config = [[self alloc] initWithDirectoryURL:rootURL];
    config.name = safeName;
    return config;
}

+ (instancetype)configurationWithDirectoryURL:(NSURL *)directoryURL {
    return [[self alloc] initWithDirectoryURL:directoryURL];
}

- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL {
    NSParameterAssert(directoryURL.isFileURL);
    self = [super init];
    if (self) {
        _directoryURL = [directoryURL copy];
        _name = [directoryURL.lastPathComponent copy];
        _inlineThreshold = SCDiskCacheDefaultInlineThreshold;
        _sizeLimit = SCDiskCacheDefaultSizeLimit;
        _countLimit = 0;
        _defaultTTL = 0.0;
        _freeDiskSpaceLimit = SCDiskCacheDefaultFreeDiskSpaceLimit;
        _autoTrimInterval = SCDiskCacheDefaultAutoTrimInterval;
        _shouldExcludeFromBackup = YES;
    }
    return self;
}

#pragma mark - Public Methods

- (id)copyWithZone:(nullable NSZone *)zone {
    SCDiskCacheConfiguration *copy = [[[self class] allocWithZone:zone] initWithDirectoryURL:self.directoryURL];
    copy.name = self.name;
    copy.inlineThreshold = self.inlineThreshold;
    copy.sizeLimit = self.sizeLimit;
    copy.countLimit = self.countLimit;
    copy.defaultTTL = self.defaultTTL;
    copy.freeDiskSpaceLimit = self.freeDiskSpaceLimit;
    copy.autoTrimInterval = self.autoTrimInterval;
    copy.shouldExcludeFromBackup = self.shouldExcludeFromBackup;
    return copy;
}

@end

NS_ASSUME_NONNULL_END
```

#### （3）`SCDiskStorageMetadata.h`

```objc
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 表示永不过期的持久化时间戳常量（<= 0 均视为永不过期）。
FOUNDATION_EXPORT NSTimeInterval const SCDiskStorageNoExpiration;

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
```

#### （4）`SCDiskStorageMetadata.m`

```objc
#import "SCDiskStorageMetadata.h"

#import <CommonCrypto/CommonDigest.h>

NS_ASSUME_NONNULL_BEGIN

NSTimeInterval const SCDiskStorageNoExpiration = 0.0;

/// 允许的轻微 NTP 校时抖动容差（秒）；若当前系统时间比创建时间倒退超过此值，保守判定限时条目已过期。
static NSTimeInterval const SCClockRollbackTolerance = 60.0;

@implementation SCDiskStorageMetadata

#pragma mark - Lifecycle

- (instancetype)initWithKey:(NSString *)key
                   filename:(nullable NSString *)filename
                       size:(NSUInteger)size
                createdTime:(NSTimeInterval)createdTime
             lastAccessTime:(NSTimeInterval)lastAccessTime
             expirationTime:(NSTimeInterval)expirationTime
               extendedData:(nullable NSData *)extendedData {
    self = [super init];
    if (self) {
        _key = [key copy];
        _filename = filename.length > 0 ? [filename copy] : nil;
        _size = size;
        _createdTime = isfinite(createdTime) ? createdTime : 0.0;
        _lastAccessTime = isfinite(lastAccessTime) ? lastAccessTime : _createdTime;
        _expirationTime = (isfinite(expirationTime) && expirationTime > SCDiskStorageNoExpiration)
                              ? expirationTime
                              : SCDiskStorageNoExpiration;
        _extendedData = [extendedData copy];
    }
    return self;
}

#pragma mark - Public Methods

+ (NSString *)SHA256FilenameForKey:(NSString *)key {
    NSData *utf8Data = [key dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    const void *bytes = utf8Data.length > 0 ? utf8Data.bytes : "";
    CC_SHA256(bytes, (CC_LONG)utf8Data.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return [hex copy];
}

- (BOOL)isExpiredAtTime:(NSTimeInterval)currentEpochTime {
    if (!isfinite(self.expirationTime) || self.expirationTime <= SCDiskStorageNoExpiration) {
        return NO;
    }
    if (!isfinite(currentEpochTime)) {
        return NO;
    }
    if (currentEpochTime >= self.expirationTime) {
        return YES;
    }
    // 防御系统墙上时钟被大幅向后倒拨：避免有限 TTL 缓存因改系统时间而无限期滞留。
    if (self.createdTime > 0.0 && currentEpochTime + SCClockRollbackTolerance < self.createdTime) {
        return YES;
    }
    return NO;
}

- (id)copyWithZone:(nullable NSZone *)zone {
    // 所有字段均为只读不可变副本，直接返回自身满足值语义拷贝。
    return self;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %p key=%@ mode=%@ size=%lu lastAccess=%.0f exp=%.0f>",
                                      NSStringFromClass(self.class),
                                      self,
                                      self.key,
                                      self.isInline ? @"inline" : self.filename,
                                      (unsigned long)self.size,
                                      self.lastAccessTime,
                                      self.expirationTime];
}

#pragma mark - Getters

- (BOOL)isInline {
    return self.filename.length == 0;
}

@end

NS_ASSUME_NONNULL_END
```


<a id="source-guide"></a>

## Task 17.3–17.7 · 源码导读与重点推演

### 先跟一首歌走完读写路径

假设同一首歌首次返回 30 KiB 的歌词 JSON。第一次访问会请求网络，第二次访问可以直接拿到模型。重启后，内存里的模型消失，磁盘里的 JSON 还能重新解析。下面按断点顺序阅读。

| 顺序 | 在哪里打断点 | 看什么 |
|---|---|---|
| 1 | [SCLyricsProvider.m](../../Spotify/Player/Lyrics/Services/SCLyricsProvider.m) 的 `loadTrack:completion:` | 检查 key 包含来源、曲目 ID、格式和解析器版本。同名歌曲不能只按标题查找。 |
| 2 | [SCDataCache.m](../../Spotify/Core/Cache/Hybrid/SCDataCache.m) 的 `objectForKey:decoder:completion:` | 内存命中直接返回。未命中才创建版本标记并交给 L2。 |
| 3 | [SCDiskCache.m](../../Spotify/Core/Cache/Disk/SCDiskCache.m) 的 `prepare`、`readKey:metadata:` | 第一次访问开库对账。先取元数据判断过期，再根据 filename 读取 BLOB 或文件。 |
| 4 | [SCLyricsProvider.m](../../Spotify/Player/Lyrics/Services/SCLyricsProvider.m) 的 `fetchTrack:request:completion:`、`parse:error:track:request:completion:` | 双层未命中时沿用新版接口和旧版补译流程，在解析队列校验并编码。 |
| 5 | [SCDataCache.m](../../Spotify/Core/Cache/Hybrid/SCDataCache.m) 的 `setObject:cost:encodedData:forKey:` | 模型进入 L1，编码后的 NSData 交给串行 I/O 队列。模型估算内存与 JSON 字节长度分别计费。 |
| 6 | [SCDiskFileStore.m](../../Spotify/Core/Cache/Disk/SCDiskFileStore.m) 的 `writeData:filename:` | 30 KiB 超过阈值。先写 tmp，再用 rename 发布独立文件。 |
| 7 | [SCDiskSQLiteIndex.m](../../Spotify/Core/Cache/Disk/SCDiskSQLiteIndex.m) 的 `saveMetadata:inlineData:`、`execute:bindings:row:` | 观察 filename 有值，inline_data 为 NULL。换成 20 KiB 时应当相反。 |
| 8 | [SCDiskCache.m](../../Spotify/Core/Cache/Disk/SCDiskCache.m) 的 `enforceLimits` | 先清过期，再按最旧访问顺序分批淘汰。最后重建 Provider，重复第 1–3 步，确认跳过网络。 |

### 17.3 · 同一首歌被改写，为什么文件名要变？

假设旧记录指向 A，新的歌词和旧歌词长度恰好相同。直接覆盖 A 后若索引提交失败，旧的过期时间会搭配新歌词，长度检查也发现不了。工程版对每次写入生成新的文件名 B，让索引决定哪个版本可见。

| 中断发生的位置 | 索引指向 | 下一次打开时的处理 |
|---|---|---|
| tmp 只写了一半 | A | 清理临时文件，A 继续可读 |
| B 已完成 rename，索引还没提交 | A | B 没有引用，按孤儿处理 |
| 索引已提交，A 尚未移入 trash | B | 清理 A |
| A 已在 trash | B | 后台队列继续删除 A |
| 系统清掉了 B | B | 对账删除悬空索引，业务重新请求 |

原子 rename 只保证同文件系统内路径切换的可见性。SQLite 的单语句事务负责索引提交。两者之间仍存在中断窗口，因此要依靠不同版本的文件名和启动对账。当前目标是缓存可恢复，掉电后允许丢失最近一次写入。

### 17.4 · 读懂 SQLite 的对象生命周期

阅读 `execute:bindings:row:` 时，按 `prepare → bind → step → reset → clear_bindings` 跟踪同一条语句。SQL 模板固定，业务值单独绑定。UTF-8 使用显式字节长度，键内的零字节不会截断。空 NSData 绑定非空指针和长度 0，保留它与 SQL NULL 的差别。

SQLite 返回的列指针只在有限生命周期内有效，代码在 row 回调里复制出 NSData 和 NSString，再重置语句。关闭连接前逐条 finalize。WAL 让提交先追加到日志，NORMAL 模式降低同步开销。缓存可重建，因此接受意外掉电后最近提交可能丢失的取舍。

### 17.5 · 三种覆盖路径

- **小变大**。先发布新文件，再把一行中的 inline_data 改成 NULL，同时写入 filename。
- **大变小**。先将 BLOB 连同空 filename 一起提交，再回收旧文件。
- **大变大**。先发布 B，索引从 A 切到 B，最后回收 A。提交失败只丢弃 B。

同步接口供后台工具和测试使用。业务使用异步入口，完成回调回主线程。串行队列只保证本实例内排序，同一目录不能让两个写入实例各自对账。

### 17.6 · 淘汰的顺序会改变结果

设容量为 10，A 和 B 各占 4，刚访问过 A。写入 C 占 5 后总量为 13。若 A、B 均有效，优先淘汰 B，剩余 9。若 A 已过期，先移除 A 就够了，B 无须淘汰。若 C 自身占 11，先拒绝写入，避免为了一个放不下的对象清空整个缓存。

设备剩余空间检查先判断 free 是否低于保留值，再计算可用差额，避免无符号整数下溢。剩余空间随其他进程、WAL 和文件系统分配变化，写入仍可能失败。每批最多读取 64 条候选元数据，避免一次加载全部大对象。启动对账仍需枚举所有条目。

### 17.7 · 两种时间、两种竞态

**回填案例**　歌词 12:00 写入，次日 12:00 到期。次日 11:58 从磁盘命中，L1 的默认值为 30 分钟，实际只应保留 2 分钟。先用墙上时钟算出剩余 120 秒，再交给内存缓存的单调时钟计时。解码期间也可能过期，因此主线程回填前再检查一次。

**旧读晚到**　先读 A，磁盘尚未返回时写入 B。写操作使 A 的版本标记失效。A 回调发现标记不匹配，读取当前内存值，不能把 A 填回去。标记由在途回调持有，映射表弱引用它，避免为每个历史键永久保留状态。

**清理晚到**　网络请求发起时记录 Provider 的 generation。用户点击清理后 generation 增加。旧响应仍可交给未取消的消费者，但跳过缓存写入。请求取消另由 SCLyricsRequest 控制，防止切歌后交付旧结果。

<a id="verification"></a>

## Task 17.8 · 测试和异常复盘

在仓库根目录执行以下命令。测试使用独立临时目录，歌词集成测试使用可控的服务替身。

```bash
bash Tests/Cache/run-tests.sh --tsan
bash Tests/Lyrics/run-tests.sh
bash Tests/Lyrics/run-integration-tests.sh
```

| 2026-12-15 本机结果 | 覆盖范围 |
|---|---|
| 缓存 29/29，通过的一次运行约 0.94 秒 | 15 项 L1、[14 项磁盘及混合测试](../../Tests/Cache/SCDiskCacheTests.m)，包括阈值、空 BLOB、并发、坏库、孤儿、缺失与截断文件 |
| TSan 8 × 600 轮，未报告竞争 | 同一批工作线程交错访问 L1、L2，磁盘定时清理同时运行 |
| 歌词算法 28/28，集成 21/21 | 原 18 项竞态用例和 [3 项磁盘集成测试](../../Tests/Lyrics/SCLyricsDiskTests.m) |
| 队列 54/54、展示 55/55、系统 68/68、真实数据 35/35 | Music 映射和本地音频播放检查同时通过 |
| Simulator Debug、iPhoneOS Release 未签名构建通过 | 图片冷暖、歌词、队列、展示、系统、真实数据模拟器检查通过。额外运行存储视图检查，观察到 4 KB、1 条歌词。 |

**复盘一**　重开测试最初出现 8 个断言失败，集中在重建实例后的第一次操作。旧连接在后台关闭，新连接立即启动时可能遇到锁竞争。设置 1 秒 busy timeout 后复测通过。只有确认损坏或文件并非 SQLite 数据库时才尝试重建。锁竞争、空间不足和权限问题不应触发删库。

**复盘二**　测试用 SQLite 触发器主动拒绝一次 INSERT。预期写入返回失败、旧文件列表不变、旧数据仍然可读。这样能验证文件发布与索引提交之间的失败路径，单测成功写入无法覆盖这个窗口。

**验证边界**　通过构造中断残留状态、损坏数据库、强制 SQL 失败和重建缓存实例验证恢复路径。未做真机断电、长时间磁盘压力、全部账号服务端测试或线上命中率测量。测试套件耗时不能当作单次磁盘延迟。

## Task 17.9 · 业务接入和手动复现

1. 在模拟器播放有时间轴的歌曲，打开歌词。首次请求成功后查看 Settings → Storage 的 Lyrics cache。
2. 结束并重启 App，保持 API 来源和歌曲 ID 不变。观察 `objectForKey:decoder:completion:` 命中，`fetchTrack:request:completion:` 无须执行。歌词缓存命中不代表音频可以离线播放。
3. 点击 Clear cache，等待 [设置控制器](../../Spotify/Settings/ViewControllers/SCSettingsViewController.m) 的 dispatch group 完成。[存储视图](../../Spotify/Settings/Views/SCStorageUsageView.m) 会重新统计。图片、封面色和歌词一起清除，收藏与播放队列不受影响。

歌词 JSON 仅允许六个文本字段 lrc、yrc、tlyric、ytlrc、romalrc、yromalrc 以及数字标志 nolyric。只接纳可用的时间轴、纯文本和纯音乐结果。解析器版本由缓存键隔离。受信任的 API 来源标识也会出现在索引键中，不能把含密钥的地址用作来源。真实服务上线前应核对内容缓存授权与保留期限。

## Task 17.10 · 知识点总结

- **存储边界**　用户状态要独立持久化。缓存可被系统回收，所有未命中路径必须能恢复。
- **提交顺序**　新文件先发布，索引再切换，旧文件最后回收。读写都由同一串行队列排序。
- **生命周期**　L1 以单调时钟计算相对时间，L2 保存 UTC 截止时间。晋升时取剩余时间。
- **并发正确性**　串行 I/O、主线程版本检查和业务请求代次分别解决执行顺序、旧值回填和清理后复活。
- **可观测性**　区分模型成本、有效负载、目录物理占用和设备剩余空间。测量时分别记录冷读、热读和解析耗时。
- **下一步**　Task 18 可复用目录、元数据与提交顺序。仍需单独处理 HTTP Range、内容版本、区间合并、请求取消和播放中分片保护。

[进入 44 道面试题与参考答案](17-Disk-Cache-Interview.md)
