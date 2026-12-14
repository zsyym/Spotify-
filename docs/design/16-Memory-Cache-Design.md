# Task 16：自研线程安全 LRU 内存缓存架构设计（SCMemoryCache）

> 本文档为 Spotify iOS 工程（Objective-C + UIKit + Masonry + MVC）Task 16 的总体架构与工程调研设计文档，基于当前仓库实际源码编写，并随 Task 16.1 ~ 16.12 的推进增量维护。

---

## 一、现有工程缓存系统全面调研（基于实际源码）

在设计自研缓存组件前，对 `Spotify/` 目录（排除 `Pods/`）下全部源码进行逐文件排查，整理出现有缓存与持久化机制如下：

| 缓存模块 | 文件路径 | 缓存内容 | 数据结构 | 淘汰策略 | 线程安全 | 有效期 | 存在的问题 |
|---|---|---|---|---|---|---|---|
| 播放资源元数据缓存 (`SCPlaybackResourceProvider`) | `Spotify/Common/Services/SCPlaybackResource.h/.m` | `SCPlaybackResource`（含签名音频 URL、音质、试听区间、码率、`expi`、`obtainedAt`、`reuseUntil`） | `NSCache`（`countLimit = 32`，未设 `totalCostLimit`） | 系统黑盒（Apple `NSCache` 非严格 LRU，内存紧张时自动回收） | `NSCache` 本身读写安全；Provider 用 `NSAssert(NSThread.isMainThread)` 约束主线程；`clearCache` 直接替换整个实例 | 业务层自管：`SCNeteaseMusicService.m` 解析 HTTP `Cache-Control: max-age` 与 `Age` 得到 `reuseUntil`（上限 60s），读取要求 `reuseUntil.timeIntervalSinceNow > 5` 否则惰性删除；播放失败时 `SCPlaybackManager.m` 按服务端 `reportedExpiry` 触发 `invalidateTrack:quality:` | 1. 淘汰策略黑盒不可控；<br>2. 有效期依赖墙上时钟 `NSDate`（修改系统时间会误判）；<br>3. 无命中率/淘汰统计（仅 Debug `NSLog`）；<br>4. 过期判断散落在业务层与容器割裂；<br>5. 需明确区分 CDN 绝对/保守截止时间与普通相对 TTL |
| 解析后的歌词文档缓存 (`SCLyricsProvider`) | `Spotify/Player/Lyrics/Services/SCLyricsProvider.h/.m`<br>`Spotify/Player/Lyrics/Models/SCLyricsModel.h/.m` | `SCLyricsModel`（不可变毫秒级解析后歌词，含逐行/逐字数组、翻译、罗马音、`estimatedCost`） | `NSCache<NSString *, SCLyricsModel *>`（`countLimit = 32`，`totalCostLimit = 4MB`） | 系统黑盒 `NSCache`（按条数与成本） | `NSCache` 本身安全；`loadTrack:`/`clearCache` 断言主线程；统计计数器仅主线程自增 | 无 TTL（仅随容量、内存压力或重启失效） | 1. 非严格 LRU，切歌往返可能被系统提前逐出；<br>2. 无 TTL，服务端修订歌词后客户端长期读旧文档；<br>3. 缺少 `missCount`、`evictionCount`、`hitRate`、`totalCost` 等可观测指标 |
| 歌词原始文本缓存 | `Spotify/Common/Services/SCNeteaseMusicService.m`<br>`Spotify/Player/Lyrics/Services/SCLyricsProvider.m` | 无独立缓存（`/lyric/new` 与 `/lyric` 原始文本在 `parseQueue` 解析完即释放） | 无 | 无 | 不适用 | 无 | 内存中不重复存原始文本是合理的（避免双重内存占用与重复解析）；但缺少磁盘级持久化缓存（归属 Task 17） |
| 封面环境色缓存 (`SCGradient`) | `Spotify/Common/DesignSystem/SCGradient.h/.m` | 封面 `CGImage` 24×24 降采样计算后的 `UIColor` 主色 | 单例 `NSCache<NSString *, UIColor *>`（`countLimit = 120`） | 系统黑盒 `NSCache` | **跨线程并发**：主线程读 `[cache objectForKey:]`，未命中在 `QOS_CLASS_USER_INITIATED` 并发队列采样并写入 `[cache setObject:forKey:]` | 无 TTL | 1. 淘汰策略黑盒；<br>2. 无命中率统计与统一清理入口（Settings 清理图片缓存时无法同步清理封面色）；<br>3. 同一封面并发触发时无去重（后续可由 Task 19 合并请求） |
| 封面图片缓存 (`SCArtworkCache`) | `Spotify/Common/Services/SCArtworkCache.h/.m`<br>`Spotify/Common/Views/SCArtworkImageView.m` | 降采样后的封面 `UIImage`（内存）及原始图片数据（磁盘），独立命名空间 `spotify-artwork` | `SDWebImage`（`SDImageCache`：内存 `maxMemoryCount = 200` / `maxMemoryCost = 64MB`，磁盘 `maxDiskSize = 256MB`） | 内存由 `SDMemoryCache`（`NSCache` + 弱表）管理；磁盘按大小与访问时间清理 | `SDImageCache` 内部线程安全；`SCArtworkCache` 中 `#if DEBUG` 统计变量无锁（约定主线程调用） | 磁盘 `maxDiskAge = 7 天`；内存无固定 TTL | 图片解码、缩略图上下文与磁盘管理已经成熟稳定，**继续由 SDWebImage 管理，不替换**；仅后续 Task 20 补充同条件性能测量 |
| HTTP 协议层缓存 (`SCNetworkClient`) | `Spotify/Core/Network/SCNetworkClient.m` | 无（显式禁用） | `configuration.URLCache = nil`，`NSURLRequestReloadIgnoringLocalCacheData` | 无 | 不适用 | 无 | 为防止短期签名音频 URL 被系统 HTTP 缓存落盘或错用而主动禁用；副作用是普通音乐元数据（歌单/专辑/歌手详情）也完全无缓存 |
| 首页分区内存态 (`SCRemoteHomeProvider`) | `Spotify/Home/Data/SCRemoteHomeProvider.m` | 首页 6 个分区的 `NSArray` 模型数据与 `NSError` | `NSMutableDictionary<NSString *, NSArray *>` | 无（跟随单个 Provider 实例，刷新即覆盖） | 主线程串行（`dispatch_async(main)` + 主线程断言） | 无 | 属于单页视图状态快照，非跨页面共享缓存；重建或刷新时全部重新拉取 |
| 歌单/专辑/歌手详情与搜索结果 | `Spotify/Playlist/Models/SCPlaylistDetailProvider.m`<br>`Spotify/Common/Services/SCCatalogDetailProvider.m`<br>`Spotify/Search/Models/SCSearchDataProvider.m` | 无跨页面缓存（仅 `SCPlaylistDetailProvider` 用 `prefix` 暂存当前歌单首包前缀歌曲） | 页面级临时属性 / 无共享缓存 | 页面销毁即释放 | 主线程串行 | 无 | 用户反复进出同一歌单、专辑、歌手详情页时每次均触发完整网络请求，体验有加载闪烁且浪费流量 |
| AVPlayer 系统缓冲 (`SCAVPlayerAudioEngine`) | `Spotify/Player/Services/SCAVPlayerAudioEngine.m` | 当前 `AVPlayerItem` 的流媒体音频缓冲（通过 `loadedTimeRanges` 观测） | AVFoundation 内部缓冲（`automaticallyWaitsToMinimizeStalling = YES`） | 系统全权管理，切歌 `stop` 后释放 | 系统内部安全，上层主线程回调 | 仅限当前播放会话 | **不属于自研内存缓存**；真正的音频分段流式磁盘缓存属于 Task 18（`AVAssetResourceLoader` + HTTP Range） |
| 已有磁盘持久化 (`SCPlaybackQueueStore` / `SCLibraryStore` / `SCSearchHistory`) | `Spotify/Player/Queue/SCPlaybackQueueStore.m`<br>`Spotify/Library/Models/SCLibraryStore.m`<br>`Spotify/Search/Models/SCSearchDataProvider.m` | 播放队列与进度 JSON 文件（`SCPlaybackManager` 含 `cachedQueueState` 防重复序列化）；用户收藏/最近播放（`NSUserDefaults`）；搜索历史（上限 20 条） | JSON 原子文件 + 串行 `diskQueue`；`NSMutableDictionary` + `NSUserDefaults` | 业务数据不可按 LRU 淘汰（搜索历史按最近 20 条截断） | `SCPlaybackQueueStore` 后台串行写盘；`SCLibraryStore` 主线程访问 | 永久持久化（直到用户清除） | 属于**用户数据与状态持久化**，不是可丢弃的缓存，不能替换为 LRU 内存缓存 |
| 缓存管理与存储页 (`SCSettingsViewController` / `SCStorageUsageView`) | `Spotify/Settings/ViewControllers/SCSettingsViewController.m`<br>`Spotify/Settings/Views/SCStorageUsageView.m` | 展示设备空间、App Bundle、`SCArtworkCache` 磁盘大小与文件数；提供“Clear image cache”操作 | UI 展示层，无自身缓存 | 调用 `[SCArtworkCache clearWithCompletion:]` | 后台 `QOS_CLASS_UTILITY` 扫描磁盘，主线程刷新 UI | 不适用 | 当前只覆盖了 SDWebImage 图片磁盘缓存，尚未接入自研内存缓存的统计展示或一键清理入口 |
| 逐字歌词排版微缓存 (`SCKaraokeLyricLabel`) | `Spotify/Player/Lyrics/Views/SCKaraokeLyricLabel.m` | 单行歌词的 `NSTextStorage` / `NSLayoutManager` 及 `cachedSize` 等脏标记 | UIView 实例属性 | 随 Label/Cell 生命周期或文本变化失效 | 主线程 UI 专用 | 不适用 | 局部 View 渲染缓存，职责极窄，**无需替换为通用 LRU 缓存** |

---

## 二、替换边界与治理决策

并非工程中所有“带缓存语义”的地方都应该替换成 `SCMemoryCache`。合理划分边界比盲目替换更重要：

### 1. 明确适合接入 `SCMemoryCache` 的场景（Task 16.12 重点验证）

1. **解析后的歌词文档 (`SCLyricsProvider`)** — **第一优先接入**
   - 已有清晰的 `cacheKey`、`estimatedCost`、`countLimit = 32`、`totalCostLimit = 4MB`。
   - 替换 `NSCache` 后立刻获得：严格 LRU、可配置 TTL（防止服务端修正歌词后永久读旧）、完整命中率与淘汰统计、以及内存警告时的可控释放。
2. **封面环境色计算结果 (`SCGradient`)** — **极佳的并发场景验证**
   - 真实存在“主线程高频读 + 后台并发队列采样后写”的多线程模型，天然验证 `SCMemoryCache` 的并发安全与低锁竞争。
   - 接入后同时补齐清理入口与命中率监控。
3. **播放资源元数据 (`SCPlaybackResourceProvider`)** — **验证绝对过期时间与安全失效**
   - 音频 URL 具有服务端提供的保守复用截止时间 `reuseUntil`（由 HTTP `max-age`/`Age` 推导，上限 60s），且存在“播放失败后根据 `reportedExpiry` 主动 `invalidate`”的场景。
   - 特别注意：播放资源需要按**剩余有效期 / 绝对截止时间**写入，并保留 5 秒安全余量，不能简单套用固定长 TTL。
4. **音乐业务详情模型（专辑详情 `SCAlbum` / 歌手详情 `SCArtist` / 歌单元数据 `SCPlaylist`）** — **新增业务提速**
   - 现有 `SCCatalogDetailProvider`、`SCPlaylistDetailProvider` 完全没有跨页面缓存。
   - 接入 `SCMemoryCache`（短 TTL，如 3~5 分钟）后，反复进出歌单/专辑/歌手页可实现瞬开，同时避免详情数据长期陈旧。

### 2. 明确不替换、继续由系统或第三方框架管理的模块

- **图片缓存 (`SCArtworkCache` / SDWebImage)**：继续由 `SDWebImage` 负责内存解码、降采样缩略图和磁盘管理。
- **AVPlayer 系统缓冲 (`SCAVPlayerAudioEngine`)**：属于 AVFoundation 内部流媒体缓冲，不属于自研内存缓存；真正的音频分段流式磁盘缓存留待 Task 18。
- **用户持久化数据 (`SCLibraryStore` / `SCPlaybackQueueStore` / `SCSearchHistory`)**：属于不可随意淘汰的用户状态与持久化数据，不是 Cache。
- **UI 局部排版缓存 (`SCKaraokeLyricLabel`)**：与单个 `UIView` 强绑定的脏标记缓存，直接持于 View 内部最高效。

---

## 三、Task 16 整体架构设计

### 1. 工程目录结构

结合当前工程已有 `Spotify/Core/Network/` 目录，将自研缓存基础设施置于 `Spotify/Core/Cache/` 下，并在单元测试目录 `Tests/Cache/` 下编写配套测试：

```text
Spotify/
└── Core/
    ├── Network/
    │   ├── SCNetworkClient.h
    │   └── SCNetworkClient.m
    └── Cache/
        └── Memory/
            ├── SCLinkedNode.h                 // 双向链表节点（内部实现组件）
            ├── SCLinkedNode.m
            ├── SCLinkedList.h                 // 带哨兵头尾节点的双向链表（内部实现组件）
            ├── SCLinkedList.m
            ├── SCMemoryCacheConfiguration.h   // 不可变/可复制配置对象（容量、成本、TTL、策略）
            ├── SCMemoryCacheConfiguration.m
            ├── SCCacheStatistics.h            // 不可变缓存统计快照（命中率、淘汰分类等）
            ├── SCCacheStatistics.m
            ├── SCMemoryCache.h                // 对外核心门面：线程安全泛型 LRU 内存缓存
            └── SCMemoryCache.m

Tests/
└── Cache/
    ├── SCMemoryCacheTests.m                   // 单元测试 + 边界测试 + 并发压力测试
    └── run-tests.sh                           // 自动化测试执行脚本
```

### 2. 模块依赖关系图

```mermaid
flowchart TD
    Biz["业务层\n(SCLyricsProvider / SCGradient /\nSCPlaybackResourceProvider / DetailProviders)"]
    Facade["SCMemoryCache<KeyType, ObjectType>\n对外门面：泛型读写 / 锁隔离 / TTL / 内存警告 / 统计"]
    Config["SCMemoryCacheConfiguration\n配置模型：countLimit / costLimit / defaultTTL / 清理策略"]
    Stats["SCCacheStatistics\n不可变统计快照：hit / miss / eviction / expired / hitRate"]
    Dict["NSMutableDictionary<KeyType, SCLinkedNode *>\n平均 O(1) 哈希索引"]
    List["SCLinkedList<KeyType, ObjectType>\n带哨兵头尾节点的双向链表，维护 LRU 顺序"]
    Node["SCLinkedNode<KeyType, ObjectType>\n缓存条目：key / value / cost / expirationTime / prev / next"]
    Clock["可注入时间源 (SCTimeProvider Block)\n默认单调时钟 CACurrentMediaTime()，单测可注入虚拟时钟"]

    Biz --> Facade
    Biz --> Config
    Biz --> Stats
    Facade --> Config
    Facade --> Stats
    Facade --> Dict
    Facade --> List
    Facade --> Clock
    Dict --> Node
    List --> Node
```

### 3. 各核心类职责与公私边界

| 类名 | 可见性定位 | 核心职责 | 关键成员 / 能力 |
|---|---|---|---|
| `SCMemoryCache<KeyType, ObjectType>` | **对外公开（Public API）** | 缓存统一入口与状态协调者 | 泛型约束 `KeyType<NSCopying>`；维护哈希表与双向链表的一致性；统一锁保护临界区；执行 count/cost 淘汰、TTL 判定与主动清理；监听内存警告与锁外释放；输出统计快照 |
| `SCMemoryCacheConfiguration` | **对外公开（Public API）** | 缓存初始化配置容器（支持 `NSCopying`） | `name`、`countLimit`、`costLimit`、`defaultTTL`、`autoTrimInterval`、`shouldRemoveAllObjectsOnMemoryWarning`、`shouldRemoveAllObjectsWhenEnteringBackground` |
| `SCCacheStatistics` | **对外公开（Public API）** | 只读、不可变的统计快照对象 | `hitCount`、`missCount`、`evictionCount`（容量淘汰）、`expiredCount`（TTL 过期）、`manualRemovalCount`（主动删除）、`memoryWarningRemovalCount`（内存警告清理）、`totalCount`、`totalCost`、`hitRate` |
| `SCLinkedNode<KeyType, ObjectType>` | **模块内部（Internal）** | 存储单条缓存的元数据与链表连接指针 | `key`（copy）、`value`（strong）、`cost`（NSUInteger）、`expirationTime`（单调时间戳，0 或负数表示永不过期）、`prev`（weak 防循环引用）、`next`（strong） |
| `SCLinkedList<KeyType, ObjectType>` | **模块内部（Internal）** | 纯粹的双向链表结构操作（无锁、无哈希、无业务逻辑） | 哨兵节点 `head` / `tail`、`count`；提供 `insertNodeAtHead:`、`insertNodeAtTail:`、`moveNodeToHead:`、`removeNode:`、`removeTailNode`、`removeAllNodes` |

> **为什么需要明确区分“对外公开”与“内部实现”？**
> - 业务调用方只需要依赖 `SCMemoryCache`、`SCMemoryCacheConfiguration` 和 `SCCacheStatistics`，完全不需要知道底层是双向链表还是红黑树。
> - `SCLinkedNode` 和 `SCLinkedList` 保持独立 `.h/.m` 文件的原因有二：一是职责清晰（数据结构操作与并发/TTL/统计解耦），二是方便单元测试直接验证链表结构完整性（如头尾指针、前后驱对称性、节点释放无环），同时业务代码禁止直接 `#import "SCLinkedNode.h"` 或操作节点指针。

### 4. 模块划分理由与“是否过度封装”的诚实评估

参考工业界三大实现的设计思想：
- **Apple `NSCache`**：接口极简，自动响应内存警告，但淘汰算法不透明、不支持 TTL、无统计、不支持遍历/精确容量保证。
- **`YYMemoryCache`**：将 `_YYLinkedMapNode` 与 `_YYLinkedMap` 写在 `.m` 内部，直接通过 `->` 访问结构体式成员变量（避免 ObjC 消息派发），用 `pthread_mutex` 加锁 + 后台异步释放（将待释放对象转移到临时数组并在低优先级队列释放，避免阻塞主线程与持锁析构），用 `CFDictionaryCreateMutable` 减少桥接开销。
- **`SDMemoryCache`**：继承 `NSCache`，额外维护一层 `NSMapTable` 弱引用表，用于在 `NSCache` 逐出后、若对象仍被 UI 持有时二次找回。

**本设计是否过度封装？**
- **合理之处**：将节点（`SCLinkedNode`）、链表（`SCLinkedList`）、配置（`SCMemoryCacheConfiguration`）、统计快照（`SCCacheStatistics`）、缓存主体（`SCMemoryCache`）拆分为 5 个类，严格对应单一职责原则，避免单文件膨胀为 800+ 行的“上帝类”，且让 Task 16.3 ~ 16.10 可以按递进教学节奏逐步构建并独立单元测试。
- **刻意克制（不做过度抽象）**：
  - **不引入** `SCEvictionPolicyProtocol`（策略工厂）：当前只实现严格 LRU，过早抽离淘汰策略协议只会增加虚函数调用和理解负担。
  - **不引入** 最小堆/时间轮来做 TTL 过期：内存缓存条目通常在几十到几百条量级（如歌词 32 条、封面色 120 条、播放资源 32 条），采用“读取时惰性判定 + 低频定时扫描（或按需主动清理）”即可满足性能要求，代码简单、无双索引同步 bug。
  - **不引入** 锁抽象层（`SCLockingProtocol`）：确定最适合的锁原语（如 `os_unfair_lock` 或 `pthread_mutex`）后直接持有，避免多余的动态派发开销。

### 5. 为 Task 17 磁盘缓存预留统一接口

Task 17 将实现自研磁盘缓存 `SCDiskCache`，并最终通过多级缓存协调层（如 `SCDataCache`）串联“内存缓存（L1）+ 磁盘缓存（L2）”。因此 Task 16 在设计时提前做好以下兼容预留：

1. **Key 语义兼容**：虽然 `SCMemoryCache` 泛型支持任意 `id<NSCopying>`，但在 Spotify 业务接入中统一使用 `NSString *` 且规范命名空间格式（如 `lyrics|<source>|<trackID>|v2`、`album|<albumID>`），确保 Task 17 可以直接对 Key 做哈希映射为安全文件名。
2. **元数据语义一致**：`cost`（字节估算）、`TTL`（相对有效期）、`expirationDate`（绝对截止时间）和 `SCCacheStatistics` 统计字段设计在概念上与磁盘缓存对齐，方便 Task 20 对 L1/L2 做统一指标汇总。
3. **同步与异步边界清晰**：
   - 内存缓存 `SCMemoryCache` 操作微秒级完成，主 API 保持**同步方法**（`objectForKey:`、`setObject:forKey:cost:ttl:`），避免给纯内存访问引入不必要的异步回调和线程切换开销。
   - 磁盘缓存 `SCDiskCache`（Task 17）涉及文件 I/O，必须提供**异步回调 API**；未来混合缓存层可在调用点先同步查 `SCMemoryCache`（L1 命中直接返回），未命中再异步查 `SCDiskCache`（L2 命中后回填 L1）。
4. **生命周期钩子预留**：`SCCacheStatistics` 独立于 `SCMemoryCache`，Task 17 可复用同一统计数据结构或作为组合指标的一部分暴露给 Settings 存储与性能调试面板。

---

## 四、Task 16 完整子任务开发路线（16.1 ~ 16.12）

| 阶段 | 子任务 | 核心交付物 | 关键知识点与验收重点 |
|---|---|---|---|
| **16.1** | 缓存基础与淘汰算法 | 调研报告 + 架构文档 + 学习文档 16.1 | 局部性原理、多级缓存、FIFO/LRU/LFU、TTL、命中率、Count/Cost、NSCache 局限 |
| **16.2** | 哈希表与双向链表 | 学习文档 16.2（含全流程状态图示） | 哈希冲突、`hash`/`isEqual:`、`NSCopying`、哨兵节点、组合原理、真实时间复杂度分析 |
| **16.3** | 缓存节点实现 | `SCLinkedNode.h/.m` | `strong`/`weak` 防环、ARC 生命周期、ObjC 泛型、`NS_DESIGNATED_INITIALIZER`、Nullability |
| **16.4** | 双向链表实现 | `SCLinkedList.h/.m` | 哨兵头尾、头插/尾插/删除/移头/删尾/清空、指针修改顺序与 9 种边界图示 |
| **16.5** | 基础 LRU 缓存实现 | `SCMemoryCache.h/.m`（v1） | 哈希表与双向链表双写一致性、读命中移头、更新复用节点、删与清 |
| **16.6** | 数量限制与成本限制 | `SCMemoryCacheConfiguration.h/.m` + `SCMemoryCache`（v2） | `countLimit`/`costLimit`、无符号整数溢出防护、单对象超限策略、动态缩容批量淘汰复杂度 |
| **16.7** | TTL 过期机制 | `SCMemoryCache`（v3）+ 可注入时间源 | 墙上时钟 vs 单调时钟、惰性删除 + 主动清理、GCD Timer、相对 TTL vs CDN 绝对过期时间 |
| **16.8** | 线程安全 | `SCMemoryCache`（v4） | 8 种锁对比、严格 LRU 读即写、为何 `atomic`/`rwlock` 不适合、锁粒度、锁外回调/析构 |
| **16.9** | 内存警告与对象释放优化 | `SCMemoryCache`（v5） | `UIApplicationDidReceiveMemoryWarningNotification`、锁外批量释放、避免主线程卡顿与 `@autoreleasepool` |
| **16.10** | 缓存统计 | `SCCacheStatistics.h/.m` + `SCMemoryCache`（v6） | 分类计数（淘汰/过期/主动删/内存警告）、不可变快照、线程安全统计 |
| **16.11** | 单元测试与并发测试 | `Tests/Cache/SCMemoryCacheTests.m` + `run-tests.sh` | 全功能单测、链表完整性检验、弱引用释放验证、GCD 并发压测、TSan 分析 |
| **16.12** | Spotify 真实业务接入 | 接入歌词/封面色/播放资源/详情页 + 最终验收与 40+ 面试题 | 分模块渐进接入、真实 Key/Cost/TTL/失效规则、编译测试验证与 Roadmap 更新 |

## 五、16.3 节点教学接口确认（2026-12-07）

当前只交付节点参考，正式工程无SCLinkedNode源码。参考节点包含key/value/cost/expirationTime/prev/next；前驱weak、后继strong，普通节点和哨兵使用统一指定初始化与字段配对检查。key复制但自定义Key仍需稳定hash/isEqual，value不深拷贝。expirationTime是同一单调时钟域的deadline，0表示无期限、有限非正数归零、非有限数拒绝；TTL计算与删除策略待16.7，不直接写系统墙上时间。

当前接口附加计算属性isSentinel，不实现链表操作、锁、LRU、统计或业务接入。此前文档中的对象规模/微秒描述是设计预期而非实测性能。临时Foundation参考检查已通过，正式代码、iOS集成构建和开发者源码审查待自主编码后进行。完整代码与执行顺序解释见学习文档16.3节；本次不将本阶段标记为正式实现验收完成。

---

## 五、Task 16.12 Spotify 真实业务接入设计与落地方案

### 1. 业务场景缓存治理设计表

| 业务模块 | 缓存 Key | 缓存 Value | 估算 Cost | TTL 策略 | 容量限制 | 数据失效条件 | 命中处理 | 未命中处理 | 清理时机 | 线程安全要求 | 落地状态 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| **解析后歌词文档** (`SCLyricsProvider`) | `<source>\|<trackID>\|yrc-lrc\|v2` | `SCLyricsModel`（不可变） | `model.estimatedCost` | 相对 TTL 30 分钟（`1800s`） | `countLimit = 32`<br>`costLimit = 4MB` | TTL 到期、LRU 淘汰、`clearCache`、内存警告 | 异步主线程交付 + `cacheHits++` | 请求 `/lyric/new`（按需回退 `/lyric`）→ `parseQueue` 解析 → 写入缓存 | 内存警告自动清、`clearCache` | 主线程读写，`SCMemoryCache` 内部 `os_unfair_lock` 兜底 | **已正式接入** |
| **封面环境色** (`SCGradient`) | `artworkURL.absoluteString ?: artworkName ?: identifier` | `UIColor` | `0`（轻量对象） | 永不过期（`0`） | `countLimit = 120`<br>`costLimit = 0` | LRU 淘汰、内存警告、设置页清空图片缓存时联动 `clearColorCache` | 直接主线程回调 `completion(cached)` | `QOS_CLASS_USER_INITIATED` 并发队列 24×24 像素采样 → 写回缓存 → 主线程回调 | 内存警告自动清、设置页 Clear image cache 联动清理 | **真实多线程并发**：主线程高频读 + 后台并发队列写 | **已正式接入** |
| **播放资源元数据** (`SCPlaybackResourceProvider`) | `<trackID>/<quality>` | `SCPlaybackResource`（含签名 URL） | `0` | 服务端绝对截止时间：`reuseUntil - 5.0s` 折算单调时钟 | `countLimit = 32`<br>`costLimit = 0` | 单调 TTL 到期、双重校验 `reuseUntil.timeIntervalSinceNow <= 5`、播放失败触发 `invalidateTrack:quality:`、`clearCache`、内存警告 | 校验安全余量后同步回调，不发网络请求 | 请求 `song/url/v1` → 解析 `Cache-Control: max-age` 与 `Age` → 写入安全截止时间 | 内存警告自动清、过期主动 `invalidate`、`clearCache` | Provider 入口主线程断言，`SCMemoryCache` 线程安全保护 | **已正式接入** |
| **歌单/专辑/歌手/歌曲详情**（规划预留） | `album:<id>` / `artist:<id>` / `playlist:<id>` / `track:<id>` | 不可变详情快照模型 | 按曲目数估算（如 `256 + tracks.count * 128`） | 相对 TTL 3~5 分钟（`180s~300s`） | `countLimit = 64`<br>`costLimit = 2MB` | 下拉强制刷新（绕过缓存并覆盖写入）、收藏/编辑变更主动失效、TTL 过期 | 首屏瞬开渲染 | 请求远端详情接口并回填缓存 | 内存警告、退后台可选清理、手动刷新覆盖 | 多页面共享静态/注入缓存需线程安全 | **设计冻结，待 Task 17 联合 L2 磁盘缓存落地（避免破坏现有 `refresh` 强制刷新契约）** |

### 2. Task 17 磁盘缓存接入建议

1. **组合而非继承**：在 `Spotify/Core/Cache/` 下新增 `Disk/SCDiskCache.h/.m` 与协调层 `SCDataCache.h/.m`，通过**组合**持有 `SCMemoryCache`（L1）与 `SCDiskCache`（L2）。
2. **读写链路**：
   - 读取：先同步查 `SCMemoryCache`（微秒级命中直接返回）→ 未命中再派发异步任务查 `SCDiskCache`（SQLite 元数据索引 + 文件存储/小对象 inline blob）→ L2 命中后回填 L1。
   - 写入：同步写 L1 + 异步串行写 L2（注意磁盘落盘需要对象支持序列化如 JSON / `NSSecureCoding` / `YYModel`，音频 URL 等敏感短期签名数据禁止落盘）。
3. **统一可观测性**：Task 17 的磁盘统计复用 `SCCacheStatistics` 语义维度，Task 20 可在同一面板对比 L1 命中率、L2 命中率、淘汰次数与端到端延迟。
