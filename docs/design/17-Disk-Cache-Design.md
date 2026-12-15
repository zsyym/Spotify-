# Task 17：自研磁盘缓存与多级缓存架构设计（SCDiskCache & SCDataCache）

> 本文档为 Spotify iOS 工程（Objective-C + UIKit + Masonry + MVC）Task 17 的总体架构与现有磁盘存储调研设计文档，基于当前仓库实际源码编写，并随 Task 17.1 ~ 17.10 的推进增量维护。

---

## 一、实施前基线 · 现有工程磁盘存储与持久化调研（基于实际源码）

在设计自研磁盘缓存前，对 `Spotify/`（排除 `Pods/`）下全部磁盘 I/O 与持久化实现逐文件核查如下：

| 模块 | 文件路径 | 存储位置 | 存储内容 | 实现方式 | 容量/淘汰策略 | 线程安全 | 定位与 Task 17 决策 |
|---|---|---|---|---|---|---|---|
| 封面图片缓存 (`SCArtworkCache`) | `Spotify/Common/Services/SCArtworkCache.m` | `Library/Caches/.../spotify-artwork` | 原始封面图片文件 | `SDWebImage` (`SDImageCache`) | `maxDiskSize = 256MB`，`maxDiskAge = 7 天` | SDWebImage 内部串行 `ioQueue` | 成熟稳定，**继续由 SDWebImage 托管，不替换** |
| 播放队列持久化 (`SCPlaybackQueueStore`) | `Spotify/Player/Queue/SCPlaybackQueueStore.m`<br>`Spotify/Player/Services/SCPlaybackManager.m` | `Library/Application Support/Spotify/playback-queue.json` | 播放队列、当前进度、播放模式、音质（不含签名 URL） | 单 JSON 文件 + `NSDataWritingAtomic` + 0.25s 防抖 + `UIBackgroundTask` | 永久保存（用户状态不可淘汰） | 独立串行 `diskQueue` | 属于**不可丢弃的用户状态持久化**，保留不变 |
| 收藏与最近播放 (`SCLibraryStore`) | `Spotify/Library/Models/SCLibraryStore.m` | `NSUserDefaults` (`SCLibraryRealRecords.v2`) | 用户收藏的歌曲/专辑/歌手/歌单与最近播放 | `NSMutableDictionary` + `NSUserDefaults` | 永久保存（业务数据） | 主线程访问 | 属于**用户核心业务数据**，绝不能替换为可淘汰缓存 |
| 搜索历史 & 本地资料 (`SCSearchHistory` / `SCUser`) | `Spotify/Search/Models/SCSearchDataProvider.m`<br>`Spotify/Common/Models/SCUser.m` | `NSUserDefaults` | 最近 20 条搜索词、本地昵称 | `NSUserDefaults` | 搜索历史最多 20 条截断 | 主线程访问 | 轻量偏好设置，保留不变 |
| 歌词系统 (`SCLyricsProvider`) | `Spotify/Player/Lyrics/Services/SCLyricsProvider.m` | 仅 L1 内存 (`SCMemoryCache`)，**无磁盘缓存** | 解析后的 `SCLyricsModel`（32 条 / 4MB / 30min） | Task 16 内存缓存 | 进程重启即全部丢失 | `os_unfair_lock` | **Task 17 首选真实业务接入点**：原始校验后歌词载荷落盘，实现冷启动/弱网秒开 |
| 播放资源元数据 (`SCPlaybackResourceProvider`) | `Spotify/Common/Services/SCPlaybackResource.m` | 仅 L1 内存 (`SCMemoryCache`) | 含短期签名音频 URL 的 `SCPlaybackResource` | Task 16 内存缓存（`reuseUntil - 5s`） | 内存短期复用 | `os_unfair_lock` | **严禁落盘！** 签名媒体 URL 敏感且短时有效，只允许停留在 L1 内存 |
| 存储统计与清理页 (`SCStorageUsageView` / `SCSettingsViewController`) | `Spotify/Settings/Views/SCStorageUsageView.m`<br>`Spotify/Settings/ViewControllers/SCSettingsViewController.m` | 扫描 App Bundle + `SCArtworkCache` | 展示安装体积、图片缓存、占位 Downloads 与剩余空间 | `NSFileManager` + `SCArtworkCache measureDisk:` | 手动清空图片缓存（联动清 `SCGradient` 封面色） | 后台 `QOS_CLASS_UTILITY` 统计 | **Task 17 接入点**：补充展示并一键清理自研磁盘缓存（歌词/业务数据）体积 |

---

## 二、Task 17 整体架构设计

### 1. 工程目录结构（无新增第三方依赖）

在 Task 16 已建好的 `Spotify/Core/Cache/` 下扩展 `Disk/` 与 `Hybrid/`，直接基于 iOS 系统原生 **`libsqlite3`** + **`NSFileManager` / POSIX I/O** + **`CommonCrypto` (SHA-256)** 实现，不引入 `FMDB`、`YYDiskCache`、`PINCache` 等第三方框架：

```text
Spotify/Core/Cache/
├── Memory/                                 // Task 16 已完成（L1 内存缓存，保持稳定）
│   ├── SCLinkedNode.h/.m
│   ├── SCLinkedList.h/.m
│   ├── SCMemoryCacheConfiguration.h/.m
│   ├── SCCacheStatistics.h/.m
│   └── SCMemoryCache.h/.m
├── Disk/                                   // Task 17 新增（L2 磁盘缓存）
│   ├── SCDiskCacheConfiguration.h/.m       // 磁盘配置（根目录、inline 阈值、容量/条数/TTL/剩余空间保护）
│   ├── SCDiskStorageMetadata.h/.m          // 不可变条目元数据（key/filename/size/times/expiration/extendedData）
│   ├── SCDiskSQLiteIndex.h/.m              // 原生 libsqlite3 (WAL 模式) 索引与小对象 inline BLOB 引擎
│   ├── SCDiskFileStore.h/.m                // SHA-256 文件名、原子写盘防半成品、垃圾箱异步删除与孤儿对账
│   └── SCDiskCache.h/.m                    // 线程安全磁盘缓存门面（同步/异步 API、混合路由、LRU/TTL 清理、统计）
└── Hybrid/                                 // Task 17 新增（L1 + L2 多级缓存协调层）
    └── SCDataCache.h/.m                    // 组合 SCMemoryCache (L1) + SCDiskCache (L2)

Tests/Cache/
├── SCMemoryCacheTests.m                    // Task 16 既有（15 项 XCTest + TSan）
├── SCDiskCacheTests.m                      // Task 17 新增（磁盘/混合/崩溃恢复/并发压测）
└── run-tests.sh                            // 统一执行 L1 + L2 + TSan
```

### 2. 混合存储架构与数据流图

参考 SQLite 官方基准测试（"35% Faster Than The Filesystem"）与 `YYDiskCache` 的经典工程权衡，**采用 SQLite + 文件系统混合存储（Hybrid Storage）**：

```mermaid
flowchart TD
    Biz["Spotify 业务层\n(SCLyricsProvider / 详情页 / 未来 Task 18 音频元数据)"]
    Hybrid["SCDataCache (L1 + L2 协调层)\n读：先同步查 L1 -> Miss 异步查 L2 -> 回填 L1\n写：同步写 L1 + 异步写 L2"]
    L1["SCMemoryCache (L1 内存)\n微秒级 · 易失 · os_unfair_lock"]
    L2["SCDiskCache (L2 磁盘)\n毫秒级 · 跨启动持久化 · 串行 IOQueue"]
    Router{"data.length <= inlineThreshold ?\n(默认 20 KB)"}
    SQLite["SCDiskSQLiteIndex\nSQLite3 WAL 模式\n保存全部元数据 + <=20KB 小对象 inline_data BLOB"]
    FS["SCDiskFileStore\ndata/ 目录：>20KB 大文件 (SHA-256 命名，原子重命名写入)\ntmp/ 目录：写入期临时文件\ntrash/ 目录：延迟异步删除垃圾箱"]

    Biz --> Hybrid
    Hybrid --> L1
    Hybrid --> L2
    L2 --> Router
    Router -- "是 (<= 20KB)" --> SQLite
    Router -- "否 (> 20KB)" --> FS
    FS -. "记录 filename / size / times" .-> SQLite
```

### 3. 沙盒目录布局与 Task 18 音频缓存预留

所有可再生缓存统一落盘于 `Library/Caches/com.spotify.cache/`，并显式标记 `NSURLIsExcludedFromBackupKey = @YES`（避免同步可重新获取的缓存）：

```text
<Sandbox>/Library/Caches/com.spotify.cache/
├── lyrics/                     // Task 17 歌词 L2 磁盘缓存（SCDiskCache 实例）
│   ├── manifest.sqlite         // SQLite 元数据索引 + 小对象 inline BLOB
│   ├── manifest.sqlite-wal     // WAL 预写日志
│   ├── manifest.sqlite-shm     // WAL 共享内存索引
│   ├── data/                   // 大文件目录（按 SHA-256 哈希命名）
│   ├── tmp/                    // 写入中临时文件（启动时可安全清理，绝不误认为有效缓存）
│   └── trash/                  // 待低优先级异步 unlink 的文件（避免阻塞读写主路径）
├── metadata/                   // 预留给歌单/专辑/歌手等非敏感业务数据缓存
└── audio/                      // 为 Task 18（AVAssetResourceLoader + HTTP Range）预留的独立命名空间
                                // Task 17 不提前实现音频分段下载，仅在目录与扩展元数据设计上保持兼容
```

### 4. SQLite 核心表结构规划（`manifest.sqlite`）

```sql
CREATE TABLE IF NOT EXISTS cache_entries (
    key              TEXT PRIMARY KEY NOT NULL,   -- 业务缓存键（如 lyrics|api|12345|v2）
    filename         TEXT,                        -- NULL 表示小对象内联存储；非 NULL 表示 data/ 下 SHA-256 文件名
    size             INTEGER NOT NULL,            -- 数据字节数（用于统计有效载荷及 LRU 淘汰，不含 SQLite、文件系统开销）
    inline_data      BLOB,                        -- <= inlineThreshold 时的原始二进制数据；大文件为 NULL
    created_time     REAL NOT NULL,               -- 创建时间（UTC Unix 时间戳，跨重启有效）
    last_access_time REAL NOT NULL,               -- 最后访问时间（驱动磁盘 LRU 淘汰排序！）
    expiration_time  REAL NOT NULL,               -- 过期截止 UTC 时间戳（<= 0 表示永不过期）
    extended_data    BLOB                         -- 可选业务扩展元数据（为 Task 18 区间清单/MIME 预留）
);

CREATE INDEX IF NOT EXISTS idx_cache_last_access ON cache_entries(last_access_time);
CREATE INDEX IF NOT EXISTS idx_cache_expiration  ON cache_entries(expiration_time);
```

### 5. 为 Task 18 音频分段流式缓存预留的基础能力

1. **命名空间隔离**：音频缓存体积大（几十~几百 MB），与歌词/元数据（几 MB）独立目录与独立配额，防止几首无损音频把歌词缓存全挤掉。
2. **半成品隔离机制**：`tmp/` + 原子 `rename` 契约确保进程崩溃或杀 App 时，半成品文件绝不会出现在 `data/` 或 `cache_entries` 有效记录中。
3. **`extended_data` 扩展元数据列**：允许上层无需改表结构即可附带版本、校验和、HTTP `Content-Type`、`Content-Length` 等元信息。

---

## 三、Task 17 子任务教学路线（17.1 ~ 17.10）

| 阶段 | 子任务 | 核心交付物 | 关键知识点 |
|---|---|---|---|
| **17.1** | 磁盘缓存基础与 iOS 沙盒存储 | 调研报告 + 架构文档 + 学习文档 17.1 | iOS 沙盒目录规范、iCloud 备份排除、纯文件 vs 纯 SQLite vs 混合存储、20KB 阈值原理、原子写入与跨重启时钟差异 |
| **17.2** | 配置、元数据模型与 SHA-256 键映射 | `SCDiskCacheConfiguration.h/.m`、`SCDiskStorageMetadata.h/.m` | 不可变元数据、路径穿越攻击防护、为什么用 SHA-256 而非原始 Key 或 MD5 |
| **17.3** | 原子文件存储与垃圾箱机制 | `SCDiskFileStore.h/.m` | `tmp/` + 原子 `rename`、防半成品损坏、`trash/` 异步删文件、磁盘剩余空间探测 |
| **17.4** | 原生 SQLite 索引引擎（WAL 模式） | `SCDiskSQLiteIndex.h/.m` | `libsqlite3` C API、WAL 与 `synchronous=NORMAL`、Prepared Statement 缓存、防 SQL 注入、坏库重建自愈 |
| **17.5** | 混合存储路由与核心读写 (`SCDiskCache` v1) | `SCDiskCache.h/.m`（v1） | `<= 20KB` 与 `> 20KB` 自动路由、跨界更新清理旧文件、串行 I/O 队列与主线程不阻塞原则 |
| **17.6** | 磁盘 LRU、容量/TTL 淘汰与孤儿对账 | `SCDiskCache.h/.m`（v2） | `last_access_time` LRU、总字节/条数/最小剩余空间三重限制、跨重启 UTC TTL 与时钟回拨防御、孤儿文件清理 |
| **17.7** | L1 + L2 多级缓存协调层 | `SCDataCache.h/.m` | 组合 `SCMemoryCache` + `SCDiskCache`、L1 同步查 + L2 异步查回填、双写一致性与内存警告分级处理 |
| **17.8** | 单元测试、崩溃恢复与并发压测 | `Tests/Cache/SCDiskCacheTests.m` + `run-tests.sh` | 冷启动恢复、坏库/半成品/孤儿自愈、阈值跨越、LRU/TTL 淘汰、并发压测 + TSan |
| **17.9** | Spotify 真实业务接入与存储页联动 | `SCLyricsProvider` 接入 L2 磁盘缓存、`SCStorageUsageView` & 设置页联动 | 歌词冷启动秒开（非敏感载荷序列化）、设置页真实统计与一键清理、确认签名 URL 不落盘 |
| **17.10** | 最终验收与 40+ 磁盘缓存面试题 | 全工程回归、双端构建、文档 + 40+ 面试题 + Roadmap 更新 | 真实实测数据复盘、面试高频考点沉淀、衔接 Task 18 建议 |

## 四、交付版决策与运行边界（2026-12-15）

| 关注点 | 工程实现 | 验证入口 |
|---|---|---|
| 生命周期 | 每个目录由一个长生命周期实例独占。第一次 I/O 才建目录、开库、检查并对账。连接和语句在实例内复用。 | `SCDiskCache.prepare` |
| 数据隔离 | 共享歌词服务使用 lyrics 目录，按 API 来源、歌曲 ID、解析格式及版本区分键。旧的依赖注入入口保留纯内存行为。 | `SCLyricsProvider.sharedProvider` |
| 容量 | 通用默认 64 MiB，歌词覆盖为 16 MiB、1,000 条、24 小时。L1 仍为 4 MiB、32 条、30 分钟。内联分界 20 KiB，写前预留 50 MiB。 | `SCDiskCacheConfiguration` |
| 大文件提交 | 文件名取 SHA-256(key + 每次写入的 UUID)。索引存实际文件名。一次替换可短暂持有两份数据，SQLite 提交后回收旧版。 | `testFailedIndexCommitKeepsOldFile` |
| 过期与回填 | 写入时计算绝对截止时间。回填使用 L1 默认 TTL 与 L2 剩余寿命中较短的有效限制。 | `SCDataCache.cacheObject:key:cost:expiration:` |
| 一致性 | 主线程同步操作 L1 和版本标记，后台串行读写 L2，独立队列解码。清理后旧网络请求仍可完成展示，但不可写回。 | `testClearDuringLoadDoesNotRefill` |
| 统计 | Storage 显示歌词有效负载与记录数，图片仍由 SDWebImage 统计。清理等待两条路径完成，异步删除的垃圾和系统分配开销不计入逻辑大小。 | `SCStorageUsageView.measure` |

持久化只覆盖可重新获取的歌词。图片、登录态、收藏、播放队列和音频地址保持各自原有策略。上线前需确认具体服务对歌词保存期限与使用方式的许可。部署多进程共享、跨账户私有内容或真正的离线下载前需单独设计访问隔离与失效协议。

**复杂度与限制**　按键索引查找约 O(log n)，读写数据还需要 O(字节数)。启动检查和对账随库及目录规模增长，写后聚合总大小会扫描记录，当前歌词规模设有上限。每次 L2 命中会更新访问时间。Task 18 应先测量分片规模下的写放大，再决定是否维护事务内计数器、合并访问时间更新或分页对账。

[源码导读](../learning/17-Disk-Cache-and-Storage.md#source-guide) · [面试复盘](../learning/17-Disk-Cache-Interview.md)
