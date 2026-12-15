# Task 16：自研线程安全 LRU 内存缓存学习记录（SCMemoryCache）

> 本文档为 Spotify iOS 工程 Task 16 的持续维护技术学习文档，采用教学式开发节奏，按子任务（Task 16.1 ~ 16.12）增量沉淀原理、架构、参考实现、代码审查记录、测试结果与面试复盘。
>
> 配套架构与工程调研文档：[16-Memory-Cache-Design.md](../design/16-Memory-Cache-Design.md)

---

## Task 16.1：缓存基础与淘汰算法

### 1. 学习目标

在动手写第一行 `SCLinkedNode` 代码之前，需要把“为什么要自研缓存、缓存为什么有效、不同淘汰策略的取舍是什么、以及系统 `NSCache` 为什么无法满足全部业务诉求”彻底想清楚，避免为了写 LRU 而写 LRU。

---

### 2. 为什么需要缓存（缓存的核心作用）

缓存（Cache）本质上是**用相对较小的快速存储空间（内存），暂存高开销计算或低速 I/O（网络、磁盘）的结果，以空间换时间**。

在 Spotify iOS 客户端中，缓存解决三类高代价瓶颈：

1. **消除重复网络延迟与流量消耗**
   - 例如：用户从歌单进入播放页，又返回再点开同一张专辑或切回上一首歌。没有缓存时，每次都要重新发起 HTTP 请求（几十到几百毫秒 RTT），弱网下直接表现为加载转圈或切歌卡顿。
2. **消除重复 CPU 计算开销**
   - 例如：`SCGradient` 从封面 `CGImage` 采样计算 24×24 像素加权主色；`SCLRCParser` 对几百行 YRC/LRC 文本做正则/逐字时间戳解析并合并翻译和罗马音。结果都是**确定性纯函数输出**，重复计算纯粹浪费 CPU 与电量。
3. **降低后端压力并提升弱网可用性**
   - 在切歌、队列前进/后退、首页与详情页反复横跳时，内存命中可以在微秒级返回数据，UI 零闪烁。

---

### 3. 缓存之所以有效的底层基石：局部性原理

缓存空间永远远小于数据源总量（音乐库有千万首歌，但手机内存只能缓存几十首的歌词或元数据）。缓存之所以还能保持很高的命中率，依赖计算机体系结构中的**局部性原理（Principle of Locality）**：

#### （1）时间局部性（Temporal Locality）
- **定义**：如果一个数据此刻被访问，那么在**不久的将来它很可能再次被访问**。
- **Spotify 真实场景**：
  - 用户单曲循环，或听完一首歌后点“上一首”重听，同一首 `trackID` 的歌词（`SCLyricsModel`）、封面环境色（`UIColor`）和未过期播放资源（`SCPlaybackResource`）会在短时间内被反复读取。
  - MiniPlayer、全屏播放器、歌词页、歌单详情页在几秒内多次用同一个 `cacheKey` 请求同一张封面的环境色。
- **对应算法**：**LRU（最近最少使用）** 正是对时间局部性的直接建模——刚刚用过的数据最可能马上再用，因此排在最前面；最久没用过的数据最不热，优先淘汰。

#### （2）空间局部性（Spatial Locality）
- **定义**：如果一个数据被访问，那么**在逻辑或存储位置上与它相邻的数据也很可能很快被访问**。
- **Spotify 真实场景**：
  - 用户正在播放歌单中的第 5 首歌，下一秒极大概率播放第 6 首歌（或用户向上滑动歌单列表，即将曝光下一屏的封面与曲目）。
  - 这也是后续 **Task 19（预加载 / Prefetching）** 的理论依据：当第 $N$ 首歌开始播放时，提前预取第 $N+1$ 首的歌词或音频片段并放入缓存。

---

### 4. 多级缓存体系（Multi-Level Cache）

在真实客户端架构中，单一存储介质无法兼顾“极速”与“大容量持久化”，因此通常按访问速度与容量构建**金字塔式多级缓存**：

```mermaid
flowchart TD
    Req["业务读取请求\n(例如：加载歌曲 12345 的歌词/详情)"] --> L1{"L1 内存缓存\nSCMemoryCache (Task 16)\n微秒级 · 几十KB~数MB · 进程级易失"}
    L1 -- "命中 (Hit)" --> Return1["立即返回结果"]
    L1 -- "未命中 (Miss)" --> L2{"L2 磁盘缓存\nSCDiskCache (Task 17)\n毫秒级 · 数十MB~数百MB · 重启可复用"}
    L2 -- "命中 (Hit)" --> Backfill1["回填 L1 内存缓存"] --> Return2["返回结果"]
    L2 -- "未命中 (Miss)" --> L3["L3 远端数据源\nSCNeteaseMusicService / CDN\n数十~数百毫秒 · 全量数据"]
    L3 --> Backfill2["写入 L2 磁盘 + L1 内存"] --> Return3["返回结果"]
```

| 层级 | 在 Spotify 工程中的对应组件 | 访问延迟量级 | 生命周期 | 典型容量 |
|---|---|---|---|---|
| **L1 内存缓存** | `SCMemoryCache`（Task 16）、`SDMemoryCache`（图片） | 微秒级（$\mu\text{s}$） | 进程存活期，内存警告或杀进程即释放 | 几 MB ~ 几十 MB |
| **L2 磁盘缓存** | `SCDiskCache`（Task 17）、`SDDiskCache`（图片）、分段音频缓存（Task 18） | 毫秒级（$\text{ms}$） | 跨冷启动持久存在，受磁盘配额和过期时间约束 | 几十 MB ~ 几百 MB |
| **L3 远端网络** | `SCNetworkClient` + `SCNeteaseMusicService` / 音频 CDN | 几十 ~ 数百毫秒 | 服务端实时数据源 | 无限（全量曲库） |

> **关键工程意识**：L1 与 L2 并不是替代关系，而是互补关系。Task 16 专注把 L1 做到严格、可控、线程安全、可观测，同时在 Key 规范、Cost、TTL 与统计模型上为 Task 17 留好接口。

---

### 5. 常见缓存淘汰算法对比（FIFO vs LRU vs LFU）

当缓存达到容量上限而又有新数据写入时，必须决定**淘汰哪一条旧数据**。三种最经典的淘汰算法如下：

```mermaid
flowchart LR
    subgraph FIFO["FIFO（先进先出）"]
        F1["仅按写入时间排队\n最早写入的最先淘汰"]
    end
    subgraph LRU["LRU（最近最少使用）"]
        R1["按最近一次访问时间排序\n读/写均刷新到头部\n尾部最久未访问者先淘汰"]
    end
    subgraph LFU["LFU（最不经常使用）"]
        U1["按历史访问频次排序\n频次最低者先淘汰\n同频次再按时间淘汰"]
    end
```

| 维度 | FIFO（First-In, First-Out） | LRU（Least Recently Used） | LFU（Least Frequently Used） |
|---|---|---|---|
| **核心思想** | 谁最早进缓存，就淘汰谁 | 谁最久没被访问，就淘汰谁 | 谁历史访问总次数最少，就淘汰谁 |
| **读命中时是否更新顺序** | 否 | **是**（节点移到表头） | **是**（访问频次 +1，重排频次桶） |
| **核心数据结构** | 队列（或数组/链表）+ 哈希表 | **哈希表 + 双向链表** | 哈希表 + 频次哈希表 + 多条双向链表 |
| **单次读写时间复杂度** | 平均 $O(1)$ | 平均 $O(1)$ | 平均 $O(1)$（实现复杂，常数开销更大） |
| **优点** | 实现最简单，读操作无写锁需求 | 极好契合时间局部性，结构清晰，工程性价比最高 | 抗偶发顺序扫描能力更强，热点保留稳定 |
| **缺点 / 经典陷阱** | **Belady 异常**；高频热点数据仅仅因为“进得早”就被误淘汰 | **缓存污染（Scan Pollution）**：一次性批量扫描大量冷数据会把热点全顶出去 | **历史包袱（Cache Aging）**：曾经爆火但现在过气的数据长期占坑；冷启动新数据频次为 1 容易刚进来就被淘汰 |
| **Spotify 场景适用性** | 不适合：用户一直循环听的第 1 首歌的歌词会因进得最早被逐出 | **最适合大多数业务**：听歌/切歌/浏览详情具有极强的时间局部性 | 适合需要长期热度建模的推荐/后端热点，客户端通用内存缓存通常无需引入其复杂度 |

#### 举例直观对比（假设缓存容量 `countLimit = 2`）

操作序列：`Put(A)` → `Put(B)` → `Get(A)` → `Put(C)`（触发淘汰）：
- **FIFO**：`Get(A)` 不改变顺序，队列仍为 `[A(旧), B(新)]`，写入 `C` 时淘汰 **`A`**（但 `A` 刚刚才被读过！）。
- **LRU**：`Get(A)` 把 `A` 提到最热端，链表变为 `[A(热), B(冷)]`，写入 `C` 时淘汰 **`B`**，保留刚刚活跃的 `A`。
- **LFU**：`A` 频次为 2，`B` 频次为 1，写入 `C` 时淘汰 **`B`**；但如果之后用户切去狂听 `C`，而不再听 `A`，只要 `C` 的累计次数没超过 `A`，`A` 仍会赖在缓存里不走（除非额外引入频次衰减机制）。

---

### 6. TTL（Time To Live）有效期与数据新鲜度

容量淘汰解决的是**“内存放不下”**的问题，而 TTL 解决的是**“数据放久了会过期/失真”**的问题。

- **相对 TTL（Relative TTL）**：自写入时刻起存活 $T$ 秒，例如“歌单详情缓存 180 秒”、“解析歌词缓存 30 分钟”。
  - 适合使用**单调时钟**（如 `CACurrentMediaTime()` / `CLOCK_UPTIME_RAW`）计算截止时刻，避免用户手动把手机时间调快/调慢导致缓存瞬间全部过期或永不过期。
- **绝对截止时间 / 服务端过期时间（Absolute Expiry）**：
  - 在 Spotify 当前源码中，`SCNeteaseMusicService.m` 从 `song/url/v1` 的 HTTP `Cache-Control: max-age` 与 `Age` 计算出保守复用截止时间 `reuseUntil`（上限 60 秒），并且读取时留出 5 秒安全余量（`reuseUntil.timeIntervalSinceNow > 5`）。
  - 播放资源 URL 带有 CDN 签名过期限制，绝不能给它设置一个随意的长相对 TTL，否则拿过期 URL 喂给 `AVPlayer` 会直接导致 403/播放失败。因此我们的缓存设计必须区分“相对 TTL”与“按指定剩余时间/截止时间写入”。

---

### 7. 缓存命中率（Hit Rate）与核心可观测指标

没有度量的缓存优化都是盲人摸象。核心指标定义如下：

$$\text{Hit Rate} = \frac{\text{hitCount}}{\text{hitCount} + \text{missCount}}$$

- **`hitCount`**：查询时键存在**且未过期**的次数。
- **`missCount`**：查询时键不存在，**或键已存在但已超过 TTL 被判定失效**的次数（注意：过期读必须算 miss，同时累计 `expiredCount`！）。
- **为什么不能只看命中率？**
  - 如果把缓存设成无限大，命中率可能很高，但 App 会因为内存暴涨被系统 Jetsam 直接杀掉（OOM Crash）。
  - 如果缓存太小（例如只设 `countLimit = 2`），用户切 3 首歌就反复淘汰再重建，出现**缓存抖动（Thrashing）**，`evictionCount` 暴涨而 `hitRate` 暴跌。
  - 因此必须同时观测：`hitRate`、`totalCount`、`totalCost`、`evictionCount`（容量淘汰）、`expiredCount`（TTL 过期）、`manualRemovalCount`（主动删除）和 `memoryWarningRemovalCount`（内存警告清理）。

---

### 8. 数量限制（Count Limit）与成本限制（Cost Limit）

为什么缓存需要**双重上限**，而不能只靠其中一个？

1. **只有 `countLimit`（数量限制）的隐患**：
   - 假设 `SCLyricsProvider` 设置 `countLimit = 32`。普通 3 分钟流行歌的歌词模型约 10 KB，32 首仅占 320 KB；但如果遇到超长歌剧、带完整逐字 YRC + 双语翻译 + 罗马音的曲目，单首 `SCLyricsModel` 的 `estimatedCost` 可能高达几百 KB。如果不限制成本，内存占用会不可控。
   - 详见现有源码 `Spotify/Player/Lyrics/Models/SCLyricsModel.m` 第 99~106 行，项目已经精确估算了 `estimatedCost`（基础对象 256 字节 + 每行 96 字节 + 字符串 UTF-16 长度×2 + 每个逐字对象 64 字节）。
2. **只有 `costLimit`（成本限制）的隐患**：
   - 假设 `SCGradient` 缓存 `UIColor`，每个 `UIColor` 对象很小（仅几十字节）。如果只设 `costLimit = 4MB` 而不设 `countLimit`，缓存可能塞入数万个微小对象，导致哈希表桶数组和链表节点本身的元信息（`SCLinkedNode` + Key 字符串 + 字典槽位）反而占用大量内存。
3. **重要认知：Cost 是业务估算成本，不等于真实物理内存占用**
   - Objective-C 对象在堆上存在 `isa` 指针、malloc 对齐、Tagged Pointer、集合内部缓冲区、引用共享字符串等因素，无法（也无需）在写入时精确统计真实字节数。
   - Cost 是业务方给出的相对权重（如 `SCLyricsModel.estimatedCost`、图片像素字节数 `w * h * 4`，或轻量对象统一填 `1` 或 `0`）。当某项业务不想按成本淘汰时，可将 `costLimit` 设为 `0`（表示不限制成本，仅按 `countLimit` 控制）。

---

### 9. 系统 `NSCache` vs 自研 `SCMemoryCache` 深度对比

Spotify 工程目前在 `SCPlaybackResourceProvider`、`SCLyricsProvider`、`SCGradient` 三处都使用了系统 `NSCache`。为什么我们还要自研 `SCMemoryCache`？

| 对比维度 | 系统 `NSCache` | 自研 `SCMemoryCache` |
|---|---|---|
| **淘汰算法** | **黑盒**（Apple 文档明确不保证严格 LRU，底层依赖 Foundation 内部启发式策略） | **确定性严格 LRU**（双向链表 + 哈希表，行为 100% 可预测、可单测验证） |
| **TTL 过期机制** | **不支持**（必须由业务层在每个 Provider 里重复手写过期判断） | **原生支持**（默认 TTL、单条自定义 TTL、单调时钟判定、惰性删除 + 主动清理） |
| **容量与成本控制** | 软上限（Apple 文档声明 `countLimit` 和 `totalCostLimit` 并非严格硬限制，系统可能延后或提前清理） | **严格硬上限**（写入或调整上限后即时按 LRU 淘汰至满足 `totalCount <= countLimit` 且 `totalCost <= costLimit`） |
| **可观测性与统计** | **无任何统计 API**（无法查看当前 `totalCount`、`totalCost`、`hitRate`、`evictionCount`） | **原生不可变统计快照**（`SCCacheStatistics`，直接服务于调试与 Task 20 性能分析） |
| **Key 要求** | 不要求 Key 实现 `NSCopying`（直接强引用 Key，若外部传入 `NSMutableString` 并修改，会破坏哈希结构！） | 要求 `KeyType<NSCopying>` 并在写入时 `copy`，免疫外部修改可变 Key 的隐患 |
| **对象释放控制** | 内部黑盒释放，内存警告时可能一次性在当前线程集中触发大量 `dealloc` | 可控的**锁外异步/分批释放**，避免长时间占锁与主线程析构卡顿 |
| **清理与退后台策略** | 收到内存警告自动清空，但策略不可细粒度配置；也无法按需主动清理过期项 | 可配置内存警告/退后台清理策略，支持主动 `trimToCount:` / `trimToCost:` / `removeExpiredObjects` |
| **可测试性** | 淘汰时机不可控，难以编写确定性单元测试 | 可注入虚拟时钟，LRU 顺序、边界淘汰、TTL、并发竞争全部可 100% 自动化验证 |
| **适用场景** | 极简单的临时缓存、不关心精确淘汰和过期、追求零代码量 | 需要确定性行为、TTL、可观测指标、高并发可控性的核心业务缓存 |

---

### 10. Task 16.1 复盘与高频面试延伸

#### 核心知识点总结
1. 缓存的本质是利用**时间局部性**与**空间局部性**，以内存换取网络 I/O 和 CPU 计算时间。
2. 客户端架构通常采用 **L1 内存 + L2 磁盘 + L3 远端** 的多级缓存；图片继续由 `SDWebImage` 管理，音频流缓冲由 `AVPlayer` 管理，持久化用户数据不属于可丢弃缓存。
3. **LRU** 最适合音乐 App 的切歌与详情浏览场景；但要注意顺序扫描导致的缓存污染问题。
4. 生产级缓存必须同时具备 **Count + Cost 双重限制**、**TTL 过期控制**（区分单调时钟相对 TTL 与服务端 CDN 绝对截止时间）以及**可观测统计指标**。
5. `NSCache` 虽然线程安全且开箱即用，但存在**淘汰算法黑盒、软容量限制、无 TTL、无统计、不 copy Key** 等明确局限，这是自研 `SCMemoryCache` 的根本工程动因。

#### 阶段思考题（可自检）
1. 在 Spotify 工程中，为什么 `SCNetworkClient` 明确把 `configuration.URLCache` 设为 `nil`，却仍然需要业务层内存缓存？
2. 如果用户把 iPhone 系统时间手动往后调了 2 小时，当前 `SCPlaybackResourceProvider` 中基于 `reuseUntil.timeIntervalSinceNow > 5` 的判断会发生什么？如果把系统时间往前调了 2 小时，又会发生什么安全风险？
3. 为什么 `SCLibraryStore`（用户收藏与最近播放）虽然也用了内存 `NSMutableDictionary`，却绝对不能替换成 LRU 内存缓存？

---

> 后续子任务（Task 16.2 ~ Task 16.12）及最终 40+ 面试题将随开发进度增量追加至本文档。

---

## Task 16.3：缓存节点实现（`SCLinkedNode`）

> 本次仅按指令推进16.3。工程尚无正式节点类；文中实现是待自主编码的参考，不代表16.2已验收或16.3正式实现已完成。

### 1. 学习目标

掌握双向链表缓存节点 `SCLinkedNode` 的完整设计与实现，重点理解：
- 双向链表中 `prev`（`weak`）与 `next`（`strong`）的 ARC 所有权模型，避免相邻前后指针形成强引用环，理解弱引用归零的边界。
- Objective-C 轻量级泛型（Lightweight Generics）的声明方式、上界约束与 `.m` 中的类型擦除规则。
- 属性内存语义（`copy` / `strong` / `weak` / `assign`）的精准选型。
- 指定初始化方法（`NS_DESIGNATED_INITIALIZER`）与 `NS_UNAVAILABLE` 的规范写法。
- Nullability（`NS_ASSUME_NONNULL_BEGIN/END`、`nullable`）与哨兵节点的统一建模。

### 2. 基础原理

#### （1）双向链表循环引用与 ARC 所有权模型

在双向链表中，相邻节点互指：如果 `prev` 和 `next` 同时声明为 `strong`，就会形成经典的**双向强引用环**：

```mermaid
flowchart LR
    subgraph Bad["错误：prev 与 next 均为 strong（不主动断环时会互相保留）"]
        BA["Node A"] -- "strong next" --> BB["Node B"]
        BB -- "strong prev" --> BA
    end
```

即使外部把链表头尾指针全部置 `nil`，`Node A` 与 `Node B` 的引用计数依然各自 ≥ 1，ARC 永远无法释放它们。

正确做法是**单向强引用 + 反向弱引用**：

```mermaid
flowchart LR
    List["SCLinkedList"] -- "strong head" --> H["head 哨兵"]
    H -- "strong next" --> A["Node A"]
    A -- "strong next" --> B["Node B"]
    B -- "strong next" --> T["tail 哨兵"]
    List -- "strong tail" --> T
    T -. "weak prev" .-> B
    B -. "weak prev" .-> A
    A -. "weak prev" .-> H
```

- **`next` 使用 `strong`**：保证整条链表从 `head` 顺着 `next` 持有所有节点，节点不会在链表存在期间被意外释放。
- **`prev` 使用 `weak`**：打破所有相邻环路；当某节点被销毁时，ARC 通过 Runtime Weak Side Table 自动把指向它的 `prev` 置为 `nil`，避免该弱引用指向已释放前驱；这不保证所有业务指针或整个缓存都安全。
- **对比 `__unsafe_unretained`（如 `YYMemoryCache`）**：`__unsafe_unretained` 省去了 weak 表的加锁与查表开销，极致追求性能时可用；但一旦指针摘除顺序出现任何 Bug，访问已释放前驱会直接触发 `EXC_BAD_ACCESS` 野指针崩溃。在通用工程与教学场景中，`weak` 的安全性收益远大于微小的性能损耗。
- **ARC 隐藏深坑（长链递归 `dealloc` 栈溢出）**：因为 `next` 是 `strong` 链，如果链表有数万个节点，直接 `head = nil` 会触发 `head -> Node1 -> Node2 -> ...` 的递归式 `objc_release`/`dealloc`，严重时可能导致线程栈溢出。因此后续 `SCLinkedList` 的 `removeAllNodes` 与 `dealloc` 必须通过 `while` 循环迭代断开 `next = nil`。

#### （2）Objective-C 轻量级泛型与类型擦除

```objc
@interface SCLinkedNode<KeyType : id<NSCopying>, ObjectType> : NSObject
```

- **编译期类型检查**：调用方写 `SCLinkedNode<NSString *, SCLyricsModel *> *node` 时，编译器会检查 `key` 必须遵循 `NSCopying`，`value` 匹配 `SCLyricsModel *`。
- **运行期类型擦除（Type Erasure）**：Objective-C 泛型只在编译期生效，运行时所有泛型参数都被擦除为它们的上界类型（`KeyType` → `id<NSCopying>`，`ObjectType` → `id`）。
- **`.m` 实现文件注意事项**：`@implementation SCLinkedNode` 中**无法直接引用 `KeyType` / `ObjectType`**（会报 `Unknown type name`），必须使用擦除后的上界类型 `id<NSCopying>` 和 `id`。
- **`copy` vs `copyWithZone:`**：`copy` 是 `NSObject` 的方法而非 `<NSCopying>` 协议方法；对于类型为 `id<NSCopying>` 的 `key`，调用 `[key copyWithZone:nil]` 既完全符合协议签名（无编译器警告），又归属 ARC `copy` 方法族，内存管理自动正确。

#### （3）`NS_DESIGNATED_INITIALIZER`（指定初始化方法规则）

1. 一个类应有清晰唯一的“初始化汇聚点”并标注 `NS_DESIGNATED_INITIALIZER`，确保所有成员都在此处完成规范初始化。
2. 便捷初始化方法（Convenience Initializer，如 `initWithKey:value:`）应调用本类其他初始化方法，并最终汇聚到指定初始化方法，不能直接调用 `[super init]`。
3. 本类指定初始化方法必须直接调用父类的指定初始化方法（`[super init]`）。
4. 将不希望外部直接调用的父类无参构造标记为 `- (instancetype)init NS_UNAVAILABLE;` 与 `+ (instancetype)new NS_UNAVAILABLE;`，防止构造出状态未定义的“半成品”节点。

### 3. 节点字段与 Spotify 业务的映射

| 属性 | 类型与修饰符 | 对应 Spotify 真实业务诉求 |
|---|---|---|
| `key` | `copy, readonly, nullable` | `SCLyricsModel.cacheKey`、`SCPlaybackResource` 的 `"trackID/quality"`、`SCGradient` 的封面 `cacheKey`；`copy` 防止外部传入 `NSMutableString` 后被修改导致哈希失效 |
| `value` | `strong, nullable` | 实际缓存对象（`SCLyricsModel *`、`UIColor *`、`SCPlaybackResource *`、`SCAlbum *`）；可写是为了更新已有 key 时原地复用节点 |
| `cost` | `assign, NSUInteger` | 对应 `SCLyricsModel.estimatedCost` 等业务估算成本权重（非负整数） |
| `expirationTime` | `assign, NSTimeInterval` | 仅存储同一单调时钟域的截止时间；有限非正数规范化为0，NaN/正负无穷拒绝。当前阶段不计算TTL或判断过期 |
| `prev` / `next` | `weak` / `strong` | 双向链表前驱后继指针，实现 $O(1)$ 任意节点摘除与头插 |
| `sentinel` | `readonly, getter=isSentinel` | 计算属性（`self.key == nil`），零额外内存开销，供 `SCLinkedList` 识别虚拟头尾哨兵 |

### 4. 参考实现（`Spotify/Core/Cache/Memory/SCLinkedNode.h/.m`）

> 正式源码由开发者亲手编写，此处保存完整参考代码供对照与审查。

**`SCLinkedNode.h`**：

```objc
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSTimeInterval const SCLinkedNodeNoExpiration;

/// 缓存内部节点；本类本身不提供线程安全保证。
@interface SCLinkedNode<KeyType : id <NSCopying>, ObjectType> : NSObject

/// 普通节点保存键的副本；哨兵节点没有键。
@property (nonatomic, copy, readonly, nullable) KeyType key;
@property (nonatomic, strong, nullable) ObjectType value;
@property (nonatomic, assign) NSUInteger cost;

/// 同一单调时钟域中的截止时间；0 表示永不过期，不是相对 TTL。
@property (nonatomic, assign) NSTimeInterval expirationTime;

@property (nonatomic, weak, nullable) SCLinkedNode<KeyType, ObjectType> *prev;
@property (nonatomic, strong, nullable) SCLinkedNode<KeyType, ObjectType> *next;
@property (nonatomic, assign, readonly, getter=isSentinel) BOOL sentinel;

+ (instancetype)sentinelNode;

/// 普通节点的 key/value 必须同时非空；哨兵必须为空键值、零成本、无过期时间。
- (instancetype)initWithKey:(nullable KeyType)key
                      value:(nullable ObjectType)value
                       cost:(NSUInteger)cost
             expirationTime:(NSTimeInterval)expirationTime NS_DESIGNATED_INITIALIZER;

- (instancetype)initWithKey:(KeyType)key value:(ObjectType)value;

- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
```

**`SCLinkedNode.m`**：

```objc
#import "SCLinkedNode.h"
#import <math.h>

NSTimeInterval const SCLinkedNodeNoExpiration = 0.0;

/// 非有限值属于编程错误；有限的非正数统一规范化为无过期时间。
static NSTimeInterval SCNormalizedNodeExpiration(NSTimeInterval expirationTime) {
    if (!isfinite(expirationTime)) {
        [NSException raise:NSInvalidArgumentException format:@"节点过期时间必须是有限数值。"];
    }
    return expirationTime > 0 ? expirationTime : SCLinkedNodeNoExpiration;
}

@implementation SCLinkedNode

#pragma mark - Lifecycle

- (instancetype)initWithKey:(id<NSCopying>)key value:(id)value {
    return [self initWithKey:key value:value cost:0 expirationTime:SCLinkedNodeNoExpiration];
}

- (instancetype)initWithKey:(nullable id<NSCopying>)key
                      value:(nullable id)value
                       cost:(NSUInteger)cost
             expirationTime:(NSTimeInterval)expirationTime {
    NSTimeInterval normalizedExpiration = SCNormalizedNodeExpiration(expirationTime);
    if ((key == nil) != (value == nil) ||
        (key == nil && (cost != 0 || normalizedExpiration != SCLinkedNodeNoExpiration))) {
        [NSException raise:NSInvalidArgumentException format:@"普通节点需要键值；哨兵需要空键值、零成本和无过期时间。"];
    }
    if ((self = [super init])) {
        _key = [key copyWithZone:NULL];
        _value = value;
        _cost = cost;
        _expirationTime = normalizedExpiration;
    }
    return self;
}

#pragma mark - Public Methods

+ (instancetype)sentinelNode {
    return [[self alloc] initWithKey:nil value:nil cost:0 expirationTime:SCLinkedNodeNoExpiration];
}

- (void)setExpirationTime:(NSTimeInterval)expirationTime {
    _expirationTime = SCNormalizedNodeExpiration(expirationTime);
}

#pragma mark - Getters

- (BOOL)isSentinel {
    return self.key == nil;
}

@end
```

### 5. 按执行顺序讲解与不变量

1. `initWithKey:value:` 是便捷入口，默认cost=0、无过期时间，调用本类指定初始化方法，不直接初始化另一套字段。
2. `SCNormalizedNodeExpiration` 不读系统时钟。它只把有限非正数统一为0，拒绝NaN/正负无穷，避免非法值静默变成永久缓存。异常代表内部API误用；外部输入应在未来缓存边界转换和校验，不用异常作为正常缓存未命中流程。
3. 指定初始化先验证键值配对与哨兵字段，再调用`[super init]`。普通节点key/value同时非空；哨兵key/value均空、cost=0、expirationTime=0。初始化后prev/next由ObjC对象清零机制置nil。
4. `_key = [key copyWithZone:NULL]`实际执行副本语义，`copy`属性修饰符不会替直接ivar赋值自动复制。不可变NSString通常可复用对象；NSMutableString需要复制字符。自定义NSCopying不保证深拷贝、不可变或哈希稳定，仍需调用方契约。
5. `_value = value`在ARC下由strong ivar持有，不复制业务文档。解除节点所有权或替换value可能执行对象析构，不能把任意对象释放成本声称为O(1)。key只读仅指无公开setter，不是反射层面的不可变或线程安全保证。
6. `sentinelNode`是工厂方法，复用同一个指定初始化方法，返回节点的生命周期仍由ARC和调用方strong引用管理。
7. `setExpirationTime:`与构造共用规范化函数，验证失败不会覆盖旧值。只保存deadline，未实现TTL计算、读取过期删除、清理定时器。
8. `isSentinel`由key是否为空计算；不额外存BOOL，避免两份状态失配。value可写且nullable，是为哨兵和底层内部更新服务，不意味着未来缓存对外允许以nil作为正常缓存值。

`NS_DESIGNATED_INITIALIZER`为编译器提供继承/初始化链检查，不会自动执行字段验证；`NS_UNAVAILABLE`限制编译期直接调用init/new，不是运行时防护。轻量级泛型提供编译期提示，运行时不验证value类型；实现文件用`id<NSCopying>`和`id`匹配擦除后的类型。

### 6. 所有权、复杂度与风险

- 正向strong维持存活，反向weak打破相邻节点环；weak归零不是线程安全屏障，nonatomic节点将在16.8由缓存统一保护。
- weak属性读取时若准备多步修改，应先存到局部strong变量，防止前驱在操作间失去最后持有者。正式摘链顺序属于16.4，本阶段不实现。
- 若业务value反向strong持有node，或错误地令next指向自身/前面节点，仍可能成环。weak prev不能解决任意对象图循环。
- 强next长链在无人逐个断开时可能级联析构并造成深调用栈。16.4清空/销毁需要迭代断链；本阶段不在node.dealloc里访问或修改相邻结构。
- 初始化除Key复制外为常数数量操作；Key复制可能O(L)，由其实现决定。节点元数据额外空间O(1)，不含Key副本和Value对象图；比较或指针赋值之外的ARC析构成本另计。
- 不在description递归打印prev/next，也不默认打印业务Key或Value。reference没有自定义description，不会额外遍历链表或输出缓存内容。
- NSUInteger不表示能识别原始负输入：传入-1会先转换成大无符号数。Cost边界和总成本溢出留16.6，不能说本节点已解决成本限制。

### 7. 当前验证状态（仅参考代码）

2026-12-07，在`/tmp/spotify-task16-3-reference/`写出与上述代码一致的临时文件，使用Apple clang-format17及根配置；macOS Foundation、ARC、`-Wall -Wextra -Werror`编译成功。实际执行断言覆盖：可变字符串键拷贝、普通节点初值、哨兵、value强持有/替换释放、prev弱归零、next强持有/断开释放、非正时间规范化、NaN拒绝及不完整初始化拒绝，均通过。

这些是临时Foundation断言检查，不是正式项目XCTest、iOS工程集成测试或并发安全验证。工程内未创建SCLinkedNode.h/.m，未修改业务源码、工程文件和Git提交。你的正式源码、编译/代码审查与本阶段验收仍等待你完成自主编码后进行。

### 8. 自主编码步骤——到此停止

1. 在工程内创建`Spotify/Core/Cache/Memory/SCLinkedNode.h`和`SCLinkedNode.m`，核对实际Xcode target包含关系；现有Core使用文件系统同步组，若是手动添加文件仍检查Target Membership。
2. 先写头文件泛型/Nullability及属性，再写指定初始化、便捷初始化和哨兵工厂，最后写时间setter与isSentinel。
3. 检查key copy、value/next strong、prev weak和默认nil；不要写SCLinkedList、SCMemoryCache或替换SCLyricsProvider的NSCache。
4. 写完后告诉我“16.3写好了”，我再读取你的实际文件逐项审查、执行构建与必要测试；不自动替你修源码。

### 9. 复盘与检查题

- 为什么key属性已标copy，`_key=key`仍然不够？因为直接ivar赋值绕开setter。
- 为什么prev不能用strong？未断开的相邻节点会互相保留；但weak也不是所有对象图不成环的证明。
- 为什么next不能也用weak？没有哈希表等其他strong持有者时，链表从head出发不能拥有完整节点链。
- 为什么不调用当前时间计算TTL？节点只保存元数据；统一可注入时钟与过期策略属于缓存层16.7。
- 泛型、readonly、nonatomic分别不保证什么？运行时类型安全、深不可变和复合操作线程安全，都不能从这些声明自动获得。


### 10. 实际源码审查与编译验证记录（2026-12-08）

- **审查对象**：`Spotify/Core/Cache/Memory/SCLinkedNode.h`、`Spotify/Core/Cache/Memory/SCLinkedNode.m`
- **功能、边界与 ARC 审查结果**：
  - ✅ ARC 所有权（`prev` weak / `next` strong）设计正确，实测相邻互指离开作用域后无泄漏。
  - ✅ `_key = [key copyWithZone:nil]` 正确实现可变键防御性拷贝，外部修改 `NSMutableString` 不影响节点 `key`。
  - ✅ 指定初始化链、`NS_UNAVAILABLE`、Objective-C 泛型声明与 `.m` 类型擦除、`isfinite` 边界防护全部正确。
  - ✅ Xcode `Core` 文件系统同步组已自动纳入 `SCLinkedNode.m`，完整 iOS Simulator Debug 构建 `** BUILD SUCCEEDED **`，DerivedData 已产出 `arm64/SCLinkedNode.o` 和 `x86_64/SCLinkedNode.o`。
  - ✅ `clang -fobjc-arc -Wall -Wextra -Werror` 零警告编译并通过哨兵、可变 Key 拷贝、过期边界/`NaN`/负数归一化、ARC 弱引用无环释放 4 组运行时验证。
- **审查发现的问题（待开发者自行修正）**：
  1. `SCLinkedNode.m` 第 43 行哨兵分支的 `description` 格式串末尾遗漏闭合 `>`（实测输出 `<SCLinkedNode: 0x... sentinel prev=0x0 next=0x0`）。
  2. `SCLinkedNode.m` 缺少 `#pragma mark - Lifecycle` / `#pragma mark - Public Methods` / `#pragma mark - Getters` 分区标注，且方法间缺少空行分隔（不符合 `AGENTS.md` 规范）。
  3. `xcrun clang-format --dry-run --Werror`（Apple clang-format 17.0.0）未通过：包括 `@property(`、`-(`、`+(` 缺空格，多参数声明未按 `BinPackParameters: false` 对齐换行，单行超过 120 列，以及 `.h` 泛型上界 `id <NSCopying>` 空格规范。
- **尚未验证项**：正式 XCTest 用例与多线程并发场景将在后续 Task 16.4 ~ 16.11 补充；修正上述 3 项后可完成 Task 16.3 最终验收并进入 Task 16.4。
- **复核通过（2026-12-08）**：已按授权修正哨兵 `description` 闭合 `>`、补齐 `#pragma mark -` 与方法空行，并完成格式对齐；`xcrun clang-format --dry-run --Werror` 通过、`clang -Wall -Wextra -Werror` 与 4 组运行时断言全通过、`xcodebuild` Simulator Debug `** BUILD SUCCEEDED **`。**Task 16.3 正式验收通过。**

---

## Task 16.4：双向链表实现（`SCLinkedList`）

### 1. 学习目标

实现带虚拟头尾哨兵节点的双向链表 `SCLinkedList`，为严格 LRU 提供 $O(1)$ 的头部插入、尾部插入、任意节点删除、节点移至头部与尾部淘汰能力，同时在 ARC 下保证指针修改顺序绝对安全、无悬空释放、无自环、无深链表递归 `dealloc` 栈溢出。

### 2. 基础原理与 9 大核心场景图示

#### （1）虚拟头尾哨兵节点（Dummy Head / Tail Sentinels）

没有哨兵节点时，插入/删除每次都要写大量特判：`if (head == nil)`、`if (node == head)`、`if (node == tail)`、`if (head == tail)`，极易漏掉某个边界导致崩溃或断链。

引入两个永不删除、对外不可见的虚拟哨兵节点 `head` 和 `tail` 后，**任何真实数据节点永远同时拥有非空的 `prev` 和 `next`**，所有增删改逻辑瞬间统一：

```mermaid
flowchart LR
    subgraph Empty["场景 1：空链表 (count = 0)"]
        EH["head (哨兵)"] -- "strong next" --> ET["tail (哨兵)"]
        ET -. "weak prev" .-> EH
    end
```

```mermaid
flowchart LR
    subgraph Single["场景 2：单节点链表 (count = 1)"]
        SH["head"] -- "next" --> SA["A (MRU & LRU)"] -- "next" --> ST["tail"]
        ST -. "prev" .-> SA -. "prev" .-> SH
    end
```

```mermaid
flowchart LR
    subgraph Multi["场景 3：多节点链表 (count = 3)"]
        MH["head"] -- "next" --> MA["A (MRU 头部)"] -- "next" --> MB["B (中间)"] -- "next" --> MC["C (LRU 尾部)"] -- "next" --> MT["tail"]
        MT -. "prev" .-> MC -. "prev" .-> MB -. "prev" .-> MA -. "prev" .-> MH
    end
```

#### （2）指针修改顺序与 ARC 持有关系（场景 4 ~ 9）

- **场景 4（删除头节点 `A`）**：`prev = head`，`next = B` → `head.next = B`，`B.prev = head`，`A.prev = nil`，`A.next = nil`，`count--`。与删除普通节点逻辑完全一致。
- **场景 5（删除尾节点 `C` / `removeTailNode`）**：先用局部强引用 `SCLinkedNode *tailNode = self.tail.prev;` 保住 `C`（因为 `tail.prev` 是 `weak`），若 `tailNode == self.head` 说明为空链返回 `nil`；否则 `prev = B`，`next = tail` → `B.next = tail`，`tail.prev = B`，清空 `C.prev`/`C.next`，`count--`，返回 `tailNode`。
- **场景 6（删除中间节点 `B`）**：`prev = A`，`next = C` → `A.next = C`，`C.prev = A`，清空 `B.prev`/`B.next`，`count--`。
- **场景 7（节点重复插入防御）**：若不校验，把已在头部的 `A` 再次头插会执行 `first = head.next (= A); A.next = A;` 直接构造出**自环泄漏**且 `count` 虚增。因为游离节点的 `prev`/`next` 恒为 `nil`、已入链节点的 `prev`/`next` 恒非空，在 `insertNodeAtHead:` / `insertNodeAtTail:` 入口拦截 `node.prev != nil || node.next != nil` 即可在 $O(1)$ 彻底杜绝重复插入。
- **场景 8（节点移动到头部 `moveNodeToHead:`）**：
  - 若 `prev == self.head`（包括单节点链表），节点已经在最热端，直接返回 `YES`，零指针写入。
  - 否则先用局部强引用保住 `target`、`prev`、`next`，执行原位摘除（`prev.next = next; next.prev = prev;`）再头插到 `head` 后（`first = head.next; target.prev = head; target.next = first; first.prev = target; head.next = target;`），全程不改变 `count`。
- **场景 9（ARC 持有关系与清空防栈溢出）**：
  - 节点在链表中仅由前驱的 `next`（`strong`）持有。执行 `removeNode:` 或 `moveNodeToHead:` 时，一旦先执行 `prev.next = next`，若没有局部强引用 `target`，节点引用计数可能当场归 0 被提前 `dealloc`，后续访问 `target.prev = nil` 会触发未定义行为。因此必须先用局部强引用 `target`、`prev`、`next` 兜底。
  - `removeAllNodes` 与 `dealloc` 中，先把 `head.next = tail; tail.prev = head; count = 0;` 恢复空链表一致性，再通过 `while` 循环逐一断开 `current.prev = nil; current.next = nil;`，既防止数万节点递归 `dealloc` 栈溢出，又确保对象析构回调触发时链表已处于一致状态。

### 3. 完整参考代码（`Spotify/Core/Cache/Memory/SCLinkedList.h/.m`）

> 正式源码由开发者亲手编写；本参考实现已预先通过 Apple clang-format 17.0.0 与 `-fobjc-arc -Wall -Wextra -Werror` 编译校验。

**`SCLinkedList.h`**：

```objc
#import <Foundation/Foundation.h>

#import "SCLinkedNode.h"

NS_ASSUME_NONNULL_BEGIN

/**
 * 带虚拟头尾哨兵节点的双向链表（SCMemoryCache 内部数据结构组件，非线程安全）。
 *
 * 约定：
 * - 头部（firstNode）为最近使用端（MRU），尾部（lastNode）为最久未使用端（LRU）。
 * - 虚拟头尾哨兵节点对外隐藏，保证插入、删除与移动操作均无首尾特判分支。
 */
@interface SCLinkedList<KeyType : id <NSCopying>, ObjectType> : NSObject

/// 链表中当前有效数据节点的数量（不包含虚拟头尾哨兵节点）。
@property (nonatomic, assign, readonly) NSUInteger count;

/// 链表是否为空（count == 0）。
@property (nonatomic, assign, readonly, getter=isEmpty) BOOL empty;

/// 当前真实头节点（MRU 端）；空链表时返回 nil。
@property (nonatomic, strong, readonly, nullable) SCLinkedNode<KeyType, ObjectType> *firstNode;

/// 当前真实尾节点（LRU 端）；空链表时返回 nil。
@property (nonatomic, strong, readonly, nullable) SCLinkedNode<KeyType, ObjectType> *lastNode;

/// 将游离节点插入链表头部（MRU 端）。若节点为 nil、哨兵或已处于链表中，返回 NO。
- (BOOL)insertNodeAtHead:(SCLinkedNode<KeyType, ObjectType> *)node;

/// 将游离节点插入链表尾部（LRU 端）。若节点为 nil、哨兵或已处于链表中，返回 NO。
- (BOOL)insertNodeAtTail:(SCLinkedNode<KeyType, ObjectType> *)node;

/// 从链表中摘除指定节点并清空其 prev/next 指针。若节点无效或未处于链表中，返回 NO。
- (BOOL)removeNode:(SCLinkedNode<KeyType, ObjectType> *)node;

/// 将已在链表中的节点移动到头部（MRU 端）。已在头部直接返回 YES；节点无效或未入链返回 NO。
- (BOOL)moveNodeToHead:(SCLinkedNode<KeyType, ObjectType> *)node;

/// 删除并返回当前尾部节点（LRU 端淘汰入口）；空链表返回 nil。
- (nullable SCLinkedNode<KeyType, ObjectType> *)removeTailNode;

/// 清空链表中所有有效节点（迭代断链，防止深链表递归 dealloc 栈溢出）。
- (void)removeAllNodes;

@end

NS_ASSUME_NONNULL_END
```

**`SCLinkedList.m`**：

```objc
#import "SCLinkedList.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCLinkedList ()

@property (nonatomic, strong) SCLinkedNode *head;
@property (nonatomic, strong) SCLinkedNode *tail;
@property (nonatomic, assign, readwrite) NSUInteger count;

@end

@implementation SCLinkedList

#pragma mark - Lifecycle

- (instancetype)init {
    self = [super init];
    if (self) {
        _head = [SCLinkedNode sentinelNode];
        _tail = [SCLinkedNode sentinelNode];
        _head.next = _tail;
        _tail.prev = _head;
        _count = 0;
    }
    return self;
}

- (void)dealloc {
    // 迭代断开 next 强引用链，避免深链表释放时递归触发 dealloc 导致线程栈溢出。
    SCLinkedNode *current = _head;
    while (current) {
        SCLinkedNode *next = current.next;
        current.prev = nil;
        current.next = nil;
        current = next;
    }
}

#pragma mark - Public Methods

- (BOOL)insertNodeAtHead:(SCLinkedNode *)node {
    if (!node || node.isSentinel || node.prev != nil || node.next != nil) {
        return NO;
    }
    SCLinkedNode *first = self.head.next;
    node.prev = self.head;
    node.next = first;
    first.prev = node;
    self.head.next = node;
    self.count++;
    return YES;
}

- (BOOL)insertNodeAtTail:(SCLinkedNode *)node {
    if (!node || node.isSentinel || node.prev != nil || node.next != nil) {
        return NO;
    }
    // 使用局部强引用持有 weak 属性 tail.prev，确保整个插入过程中前驱存活且避免重复查弱引用表。
    SCLinkedNode *last = self.tail.prev;
    if (!last) {
        return NO;
    }
    node.prev = last;
    node.next = self.tail;
    self.tail.prev = node;
    last.next = node;
    self.count++;
    return YES;
}

- (BOOL)removeNode:(SCLinkedNode *)node {
    if (!node || node.isSentinel) {
        return NO;
    }
    // 局部强引用保护 target、prev、next，防止修改 prev.next 时 target 引用计数归零被提前释放。
    SCLinkedNode *target = node;
    SCLinkedNode *prev = target.prev;
    SCLinkedNode *next = target.next;
    if (!prev || !next || prev.next != target || next.prev != target) {
        return NO;
    }
    prev.next = next;
    next.prev = prev;
    target.prev = nil;
    target.next = nil;
    if (self.count > 0) {
        self.count--;
    }
    return YES;
}

- (BOOL)moveNodeToHead:(SCLinkedNode *)node {
    if (!node || node.isSentinel) {
        return NO;
    }
    SCLinkedNode *target = node;
    SCLinkedNode *prev = target.prev;
    SCLinkedNode *next = target.next;
    if (!prev || !next || prev.next != target || next.prev != target) {
        return NO;
    }
    if (prev == self.head) {
        return YES;
    }
    // 1. 从原位置摘除（不改变 count）。
    prev.next = next;
    next.prev = prev;
    // 2. 插入到 head 之后。
    SCLinkedNode *first = self.head.next;
    target.prev = self.head;
    target.next = first;
    first.prev = target;
    self.head.next = target;
    return YES;
}

- (nullable SCLinkedNode *)removeTailNode {
    SCLinkedNode *tailNode = self.tail.prev;
    if (!tailNode || tailNode == self.head) {
        return nil;
    }
    [self removeNode:tailNode];
    return tailNode;
}

- (void)removeAllNodes {
    // 先将链表头尾恢复为空链一致状态，再迭代断开被移除节点的强引用链。
    SCLinkedNode *current = self.head.next;
    self.head.next = self.tail;
    self.tail.prev = self.head;
    self.count = 0;

    while (current && current != self.tail) {
        SCLinkedNode *next = current.next;
        current.prev = nil;
        current.next = nil;
        current = next;
    }
}

#pragma mark - Getters

- (BOOL)isEmpty {
    return self.count == 0;
}

- (nullable SCLinkedNode *)firstNode {
    SCLinkedNode *first = self.head.next;
    return (first && first != self.tail) ? first : nil;
}

- (nullable SCLinkedNode *)lastNode {
    SCLinkedNode *last = self.tail.prev;
    return (last && last != self.head) ? last : nil;
}

@end

NS_ASSUME_NONNULL_END
```

### 4. 时间与空间复杂度

- `insertNodeAtHead:` / `insertNodeAtTail:` / `removeNode:` / `moveNodeToHead:` / `removeTailNode` / `firstNode` / `lastNode`：严格 $O(1)$（不计对象析构触发的业务自定义 `dealloc` 耗时）。
- `removeAllNodes` 与 `dealloc`：$O(N)$（遍历所有 $N$ 个节点并迭代断开 `next` 强引用，空间复杂度 $O(1)$，避免递归调用栈 $O(N)$）。
- 额外空间开销：仅两个常驻哨兵节点 `head` 和 `tail`，为 $O(1)$。

### 5. 代码审查与编译验证记录（Task 16.4，2026-12-08）

- **审查对象**：`Spotify/Core/Cache/Memory/SCLinkedList.h`、`Spotify/Core/Cache/Memory/SCLinkedList.m`
- **功能、指针与 ARC 审查结果**：
  - ✅ 所有 6 个核心方法指针逻辑、哨兵防御、重复插入防御、游离节点保护与 ARC 局部强引用保护全部正确；`moveNodeToHead:` 采用了“局部 strong + 表头早退 + 校验 `removeNode:` 返回值 + `insertNodeAtHead:`”的修正复用版，简洁安全。
  - ✅ `clang -fobjc-arc -Wall -Wextra -Werror` 零警告编译，并通过全部 9 大场景及 50,000 节点深链表 `removeAllNodes` / `dealloc` 实测（前向/反向对称性、无内存泄漏、无递归栈溢出）。
  - ✅ `xcodebuild`（iOS Simulator Debug）`** BUILD SUCCEEDED **`，DerivedData 确认产出 `arm64/SCLinkedList.o` 与 `x86_64/SCLinkedList.o`。
- **审查发现的规范细节（零功能 Bug，仅代码规范）**：
  1. `SCLinkedList.m` 缺少 `#pragma mark - Lifecycle` / `Public Methods` / `Getters` 分区。
  2. `SCLinkedList.m` 第 98 行 `SCLinkedNode* target` 指针未右对齐，注释 `delloc` 拼写应为 `dealloc`。
  3. `xcrun clang-format --dry-run --Werror` 未通过（`.h` 中 `getter = isEmpty` 空格及行尾注释空格；`.m` 中 `-(...)` 缺少 `-` 后空格、第 96 行多缩进 4 空格）。
- **复核通过（2026-12-08）**：已按授权补齐 `#pragma mark -`、修正注释拼写并执行 `xcrun clang-format -i`；`xcrun clang-format --dry-run --Werror` 通过，9 大场景与 50,000 节点深链表测试复跑全通过。**Task 16.4 正式验收通过。**

### 6. Task 16.4 阶段复盘

- **核心知识点**：虚拟头尾哨兵节点消除边界分支；`insertNodeAtTail:` 在防预加载缓存污染与顺序回填中的真实价值；`moveNodeToHead:` 复用 `removeNode:` 时必须校验返回值防游离节点误插并加表头早退；ARC 下 `target/prev/next` 局部强引用保活；先恢复空链一致性再迭代断开 `next` 强链防深链 `dealloc` 栈溢出。
- **面试常考**：
  1. 双向链表为什么推荐加虚拟头尾哨兵节点？
  2. 在 ARC 下删除双向链表节点时，如果 `prev` 是 `weak`、`next` 是 `strong`，直接写 `node.prev.next = node.next` 而不先用局部 strong 持有 `node` 会有什么风险？
  3. 如果双向链表节点很多，清空或销毁时只写 `head.next = tail` 会发生什么？


---

## Task 16.5：基础 LRU 缓存实现（`SCMemoryCache` 第一版）

### 1. 学习目标

将 `NSMutableDictionary`（哈希表）与 `SCLinkedList`（双向链表）组合起来，构建 `SCMemoryCache` 的核心主干，重点掌握：
- 为什么单独用哈希表或单独用链表都无法实现平均 $O(1)$ 的严格 LRU，以及两者如何互补。
- 写入、读取、更新、删除、清空、超容淘汰 6 种操作中，**哈希表与双向链表的双写一致性不变量**。
- ARC 下节点被 `map` 与 `list` **双重强引用**的生命周期模型。
- 为什么 `objectForKey:`（读操作）实质上修改了数据结构，而 `containsObjectForKey:` 不应修改顺序。

### 2. 核心原理：哈希表 + 双向链表组合与双写一致性

#### （1）为什么必须组合使用？

| 操作 | 仅用哈希表 (`NSMutableDictionary`) | 仅用双向链表 (`SCLinkedList`) | 哈希表 + 双向链表 (`SCMemoryCache`) |
|---|---|---|---|
| 按 Key 查找 | 平均 $O(1)$ | $O(N)$（逐个扫描） | **平均 $O(1)$**（查 `map[key]`） |
| 淘汰最久未用 | $O(N)$（无序，需全表找最旧） | $O(1)$（删尾节点） | **$O(1)$**（`removeTailNode` + `map removeObjectForKey:evicted.key`） |
| 访问后更新热度 | 无法维护顺序 | 查到节点后 $O(1)$ 移头 | **平均 $O(1)$**（查 `map[key]` 得节点 + `moveNodeToHead:`） |
| 删除指定 Key | 平均 $O(1)$ | $O(N)$（先找再删） | **平均 $O(1)$**（查 `map[key]` + 两边同步删） |

#### （2）ARC 双重所有权与核心不变量

```mermaid
flowchart TD
    Cache["SCMemoryCache"]
    Map["NSMutableDictionary (map)\nKey -> SCLinkedNode"]
    List["SCLinkedList (list)\nMRU 头部 <---> LRU 尾部"]
    NA["Node A (k1 -> v1)"]
    NB["Node B (k2 -> v2)"]

    Cache -- "strong" --> Map
    Cache -- "strong" --> List
    Map -- "strong (k1)" --> NA
    Map -- "strong (k2)" --> NB
    List -- "strong next 链" --> NA
    NA -- "strong next" --> NB
    NB -. "weak prev" .-> NA
```

每个有效缓存节点同时被 `map` 和 `list` **两处强持有**，因此必须时刻维持四条**黄金不变量**：
1. **数量相等**：`self.map.count == self.list.count`。
2. **映射对称**：`map` 中每个 `(k -> node)` 都在 `list` 中且 `[node.key isEqual:k]`；`list` 中每个节点都满足 `map[node.key] == node`。
3. **双删才释放**：淘汰或删除节点时，必须**同时**从 `list` 和 `map` 移除；漏删任意一边都会造成内存泄漏与计数失真。
4. **Key 不可变复用**：通过 `SCLinkedNode` 内部的 `copyWithZone:nil` 得到不可变 `node.key`，再用 `self.map[node.key] = node` 写入字典，确保两端持有同一不可变键副本。

#### （3）完整读写淘汰流程推演（假设 `countLimit = 2`）

```mermaid
sequenceDiagram
    participant Caller as 业务调用方
    participant Map as map (NSMutableDictionary)
    participant List as list (SCLinkedList)

    Caller->>Map: 1. setObject:@"V1" forKey:@"A" (未命中)
    Caller->>List: insertNodeAtHead(A) -> [A]
    Caller->>Map: map[@"A"] = NodeA

    Caller->>Map: 2. setObject:@"V2" forKey:@"B" (未命中)
    Caller->>List: insertNodeAtHead(B) -> [B, A]
    Caller->>Map: map[@"B"] = NodeB

    Caller->>Map: 3. objectForKey:@"A" (命中 NodeA!)
    Caller->>List: moveNodeToHead(A) -> [A, B]

    Caller->>Map: 4. setObject:@"V3" forKey:@"C" (新节点)
    Caller->>List: insertNodeAtHead(C) -> [C, A, B] (count=3 > 2)
    Caller->>List: removeTailNode() -> 淘汰 NodeB, 链表变 [C, A]
    Caller->>Map: removeObjectForKey:@"B" -> NodeB 引用归零释放
```

### 3. 完整参考代码（`Spotify/Core/Cache/Memory/SCMemoryCache.h/.m` 第一版）

> 正式源码由开发者亲手编写；本参考实现已预先通过 Apple clang-format 17.0.0 与 `-fobjc-arc -Wall -Wextra -Werror` 编译校验。

**`SCMemoryCache.h`**：

```objc
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * 基于哈希表与双向链表的严格 LRU 内存缓存（Task 16.5 基础版）。
 *
 * 当前阶段聚焦核心 LRU 读写、更新、删除、清空、数量上限淘汰与双结构一致性；
 * 成本限制、TTL 过期、线程安全、内存警告与统计快照将在 Task 16.6 ~ 16.10 逐步增量演进。
 *
 * 注意：当前版本尚未加锁，非线程安全。
 */
@interface SCMemoryCache<KeyType : id <NSCopying>, ObjectType> : NSObject

/// 当前缓存中的对象数量。
@property (nonatomic, assign, readonly) NSUInteger totalCount;

/// 最大缓存数量限制（0 表示不限制数量）。
@property (nonatomic, assign, readonly) NSUInteger countLimit;

/// 指定初始化方法：创建带数量上限的 LRU 内存缓存（countLimit == 0 表示不限制）。
- (instancetype)initWithCountLimit:(NSUInteger)countLimit NS_DESIGNATED_INITIALIZER;

/// 便捷初始化方法：创建默认不限制数量的内存缓存。
- (instancetype)init;

/// 读取指定键对应的缓存对象；命中时会将对应节点提升至最近使用端（MRU）。
- (nullable ObjectType)objectForKey:(nullable KeyType)key;

/// 写入或更新缓存；若 key 为 nil 则忽略；若 object 为 nil 则等价于删除该 key。
- (void)setObject:(nullable ObjectType)object forKey:(nullable KeyType)key;

/// 判断指定键是否存在于缓存中（仅查存在性，不改变 LRU 访问顺序）。
- (BOOL)containsObjectForKey:(nullable KeyType)key;

/// 删除指定键对应的缓存对象。
- (void)removeObjectForKey:(nullable KeyType)key;

/// 清空全部缓存对象。
- (void)removeAllObjects;

@end

NS_ASSUME_NONNULL_END
```

**`SCMemoryCache.m`**：

```objc
#import "SCMemoryCache.h"

#import "SCLinkedList.h"
#import "SCLinkedNode.h"

NS_ASSUME_NONNULL_BEGIN

@interface SCMemoryCache ()

@property (nonatomic, strong) NSMutableDictionary<id<NSCopying>, SCLinkedNode *> *map;
@property (nonatomic, strong) SCLinkedList *list;
@property (nonatomic, assign, readwrite) NSUInteger countLimit;

@end

@implementation SCMemoryCache

#pragma mark - Lifecycle

- (instancetype)init {
    return [self initWithCountLimit:0];
}

- (instancetype)initWithCountLimit:(NSUInteger)countLimit {
    self = [super init];
    if (self) {
        _map = [NSMutableDictionary dictionary];
        _list = [[SCLinkedList alloc] init];
        _countLimit = countLimit;
    }
    return self;
}

#pragma mark - Public Methods

- (nullable id)objectForKey:(nullable id<NSCopying>)key {
    if (!key) {
        return nil;
    }
    SCLinkedNode *node = self.map[key];
    if (!node) {
        return nil;
    }
    [self.list moveNodeToHead:node];
    return node.value;
}

- (void)setObject:(nullable id)object forKey:(nullable id<NSCopying>)key {
    if (!key) {
        return;
    }
    if (!object) {
        [self removeObjectForKey:key];
        return;
    }
    SCLinkedNode *existingNode = self.map[key];
    if (existingNode) {
        // 已存在：原地替换 value 并提升至头部，避免重复创建节点与字典重建。
        existingNode.value = object;
        [self.list moveNodeToHead:existingNode];
        return;
    }
    SCLinkedNode *node = [[SCLinkedNode alloc] initWithKey:key value:object];
    if (!node.key) {
        return;
    }
    // 同步写入双向链表与哈希表，保持 map.count == list.count 不变量。
    if ([self.list insertNodeAtHead:node]) {
        self.map[node.key] = node;
        [self trimToCountLimit];
    }
}

- (BOOL)containsObjectForKey:(nullable id<NSCopying>)key {
    if (!key) {
        return NO;
    }
    return self.map[key] != nil;
}

- (void)removeObjectForKey:(nullable id<NSCopying>)key {
    if (!key) {
        return;
    }
    SCLinkedNode *node = self.map[key];
    if (!node) {
        return;
    }
    [self.map removeObjectForKey:key];
    [self.list removeNode:node];
}

- (void)removeAllObjects {
    [self.map removeAllObjects];
    [self.list removeAllNodes];
}

#pragma mark - Private Methods

- (void)trimToCountLimit {
    if (self.countLimit == 0) {
        return;
    }
    while (self.list.count > self.countLimit) {
        SCLinkedNode *evicted = [self.list removeTailNode];
        if (!evicted) {
            break;
        }
        if (evicted.key) {
            [self.map removeObjectForKey:evicted.key];
        }
    }
}

#pragma mark - Getters

- (NSUInteger)totalCount {
    return self.list.count;
}

@end

NS_ASSUME_NONNULL_END
```

### 4. 复杂度与设计细节分析

- **单次读 / 写 / 更新 / 删除 / 单节点淘汰**：平均 $O(1)$（哈希表均摊 $O(1)$，最坏哈希冲突 $O(N)$；链表操作严格 $O(1)$；不含对象自定义 `dealloc` 开销）。
- **清空 `removeAllObjects`**：$O(N)$。先清空 `map` 再调用 `[self.list removeAllNodes]`，确保在首个对象析构前 `map` 与 `list` 均已恢复一致空态。
- **`containsObjectForKey:` 不移头的原因**：探测存在性不是业务消费，若顺手移头会导致观测行为污染真实访问热度。
- **`object == nil` 等价删除的原因**：比 `NSMutableDictionary` 直接抛异常更安全，且杜绝缓存中出现“key 存在但 value 为 nil”的假命中节点。

### 5. 代码审查与编译验证记录（Task 16.5，2026-12-09）

- **审查对象**：`Spotify/Core/Cache/Memory/SCMemoryCache.h`、`Spotify/Core/Cache/Memory/SCMemoryCache.m`
- **功能、数据结构与 ARC 审查结果**：
  - ✅ 封装边界干净：`SCMemoryCache.h` 不暴露 `SCLinkedNode.h` / `SCLinkedList.h`。
  - ✅ `objectForKey:`、`setObject:forKey:`（含 `nil` key 忽略、`nil` object 删键、更新原地复用节点并移头、新插双写与尾部淘汰）、`containsObjectForKey:`（不破坏 LRU 顺序）、`removeObjectForKey:`、`removeAllObjects`、`trimToCountLimit` 全部逻辑正确。
  - ✅ `clang -fobjc-arc -Wall -Wextra -Werror` 零警告编译，并通过 7 组完整行为与 ARC 弱引用释放测试（淘汰对象、被替换旧值、`setObject:nil` 删除对象、`removeAllObjects` 剩余对象全部在对应 `@autoreleasepool` 结束后释放为 `nil`，证实 `map` 与 `list` 双边严格同步无泄漏）。
  - ✅ `xcodebuild`（iOS Simulator Debug）`** BUILD SUCCEEDED **`，DerivedData 确认产出 `arm64/SCMemoryCache.o` 与 `x86_64/SCMemoryCache.o`。
- **审查发现的规范细节（零功能 Bug，仅命名/格式规范）**：
  1. `SCMemoryCache.h` 第 24 行与 `SCMemoryCache.m` 第 51~65 行：`forKey:` 参数名大写 `Key`，按规范应为 lowerCamelCase `key`。
  2. `SCMemoryCache.m` 缺少 `#pragma mark - Lifecycle` / `Public Methods` / `Private Methods` / `Getters` 分区，第 28~29 行方法间缺少空行。
  3. `xcrun clang-format --dry-run --Werror` 未通过（`.h` 第 12 行泛型前多余空格、行尾注释缺空格；`.m` 第 18 行 `SCLinkedList* list` 指针未右对齐、第 67 行注释缺空格）。
- **复核通过（2026-12-09）**：已按授权修正参数名 `Key -> key`、补齐 4 个 `#pragma mark -`、显式增加 `node.key` 防御并完成 `xcrun clang-format -i`；`xcrun clang-format --dry-run --Werror` 通过，7 组 LRU 与 ARC 弱引用释放测试全通过。**Task 16.5 正式验收通过。**

### 6. Task 16.5 阶段复盘

- **核心知识点**：哈希表 + 双向链表双写一致性四条黄金不变量；ARC 下节点被 `map` 与 `list` 双重强引用，必须双边删除才会释放；`removeAllObjects` 先清 `map` 再清 `list` 让结构在首个对象 `dealloc` 前已恢复一致空态；`containsObjectForKey:` 不应扰乱访问顺序；ARC 测试弱引用释放时需注意非 `alloc`/`new`/`copy` 方法（如 `objectForKey:`）返回值会进入外层 `@autoreleasepool`。
- **面试常考**：
  1. 为什么 LRU 节点在链表里必须存 `key`？（淘汰尾节点 `evicted` 时，需要用 `evicted.key` 反查并删除哈希表里的对应条目，否则无法实现 $O(1)$ 双删。）
  2. 为什么 `removeAllObjects` 推荐先清空字典、再迭代清空链表？
  3. 为什么严格 LRU 的 `objectForKey:` 本质上是写操作？


---

## Task 16.6：数量限制与成本限制（`SCMemoryCacheConfiguration` + `SCMemoryCache` v2）

### 1. 学习目标

在已有 `SCMemoryCache` 基础上引入配置模型 `SCMemoryCacheConfiguration` 以及完整的**数量限制 + 成本限制双重约束**，重点掌握：
- 为什么需要 `countLimit` 与 `costLimit` 双重限制，以及为什么 `cost` 只是业务估算权重而非精确物理内存。
- **单个对象成本超限（`cost > costLimit`）**的正确处理（为什么绝不能“先插后淘汰”，以及为什么更新场景必须同时清理旧值）。
- **无符号整数（`NSUInteger`）溢出与下溢防护**：如何通过 `allowedCost = costLimit - incomingCost` 在数学上彻底消灭加法溢出。
- 更新已有节点时的成本重算顺序与**防误伤自身**原则。
- 动态调整容量上限与批量淘汰的**真实时间复杂度分析**（单次最坏 $O(k)$，均摊 $O(1)$）。

### 2. 核心原理与边界条件深度剖析

#### （1）Cost 的本质：业务估算成本 ≠ 真实堆内存占用
- 在 Objective-C 中，对象的实际内存占用受 `isa` 指针、malloc 16 字节对齐、Tagged Pointer、不可变字符串常量池、共享子对象（如多个 `SCTrack` 共用同一张专辑元数据）影响，运行期无法做到字节级精确统计。
- 因此 `cost` 是由业务方给出的**估算权重**：例如 [SCLyricsModel.m](file:///Users/macbookair/Desktop/Spotify/Spotify/Player/Lyrics/Models/SCLyricsModel.m#L99-L106) 已按 `256 + 行数×96 + 字符×2 + 词数×64` 计算了 `estimatedCost`；图片通常按 `width * height * 4` 估算；轻量对象（如 `UIColor`）可设 `cost = 0`（仅用 `countLimit` 控制）。
- 约定：`countLimit == 0` 表示**不限数量**，`costLimit == 0` 表示**不限成本**（与 Apple `NSCache` 和 `YYMemoryCache` 一致）。

#### （2）单个对象成本超限（`costLimit > 0 && cost > costLimit`）
```mermaid
flowchart TD
    In["写入 (key, object, cost)"] --> Check{"costLimit > 0 且\ncost > costLimit ?"}
    Check -- "是（单对象超限）" --> Remove["removeObjectForKey:key\n（若原 key 存在则失效旧值；不存在则无操作）"]
    Remove --> Done["直接返回：不存入大对象，且绝不清空其他热缓存"]
    Check -- "否（允许存入）" --> Normal["正常更新或新插，按需从尾部 LRU 淘汰"]
```
- **错误写法（先插再淘汰）**：把超限大对象插入头部后执行 `while (totalCost > costLimit)`，会把之前所有热数据全踢光，最后连自己也被踢掉——结果缓存瞬间全空！
- **更新场景隐藏陷阱**：若 `key` 原本已经缓存了一个旧值 `v1`，本次更新成超限大对象 `v2`，若只 `return` 而不删 `key`，业务方就会一直读到陈旧的 `v1`！因此必须 `[self removeObjectForKey:key]` 后返回。

#### （3）无符号整数溢出防护（`NSUInteger` Wrap-Around）
假设 `costLimit = NSUIntegerMax`，缓存里已有 `A(cost = NSUIntegerMax - 10)`，现在写入 `B(cost = 50)`：
- **错误写法**：先执行 `self.totalCost += 50` → 无符号整数回绕为 `39`，`39 <= NSUIntegerMax`，完全漏掉淘汰且 `totalCost` 彻底损坏！
- **正确写法（先留空间，再累加）**：
  - 入口已保证 `cost <= costLimit`，所以 `allowedCost = self.costLimit - cost` 绝不下溢。
  - 先从尾部淘汰其他节点，直到 `self.totalCost <= allowedCost`。
  - 此时必然满足 `self.totalCost + cost <= self.costLimit <= NSUIntegerMax`，**数学上不可能发生上溢**！
  - 在 `costLimit == 0`（无上限）时，辅以饱和加减 `SCSaturatedAdd` / `SCSaturatedSubtract` 防止极端测试输入回绕或下溢成 `NSUIntegerMax`。

#### （4）更新已有对象时的精确执行顺序
1. 先用 `SCSaturatedSubtract` 扣减 `existingNode.cost`；
2. 更新 `existingNode.value = object`、`existingNode.cost = cost`；
3. **立刻 `[self.list moveNodeToHead:existingNode]`**（关键！必须先移到 MRU 头部，否则后续淘汰尾部时可能把正在更新的 `existingNode` 自己踢掉！）；
4. 执行 `evictForIncomingCost:cost preservingHead:YES`（保留头节点，从尾部淘汰直到剩余空间足够）；
5. 累加新 `cost` 到 `self.totalCost`。

#### （5）批量淘汰的真实时间复杂度
- **单次插入大对象 / 动态调小 `countLimit` 或 `costLimit`**：可能连续淘汰 $k$ 个尾节点，**单次操作最坏时间复杂度为 $O(k)$（最坏 $O(N)$）**，绝不能笼统宣称“所有操作都是 $O(1)$”。
- **均摊复杂度（Amortized Analysis）**：每个节点在整个生命周期内最多被插入 1 次、被淘汰 1 次，因此连续 $M$ 次写入的总淘汰次数不超过 $M$，**长期均摊时间复杂度仍为 $O(1)$**。

### 3. 完整参考代码

> 正式源码由开发者亲手编写；以下代码已预先通过 Apple clang-format 17.0.0 与 `-fobjc-arc -Wall -Wextra -Werror` 编译校验。

#### （1）`Spotify/Core/Cache/Memory/SCMemoryCacheConfiguration.h`

```objc
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * SCMemoryCache 初始化配置对象（支持 NSCopying）。
 *
 * 约定：
 * - countLimit == 0 表示不限制缓存条目数量。
 * - costLimit == 0 表示不限制缓存总成本。
 * - cost 为业务层估算权重，不代表对象在堆上的精确物理内存字节数。
 */
@interface SCMemoryCacheConfiguration : NSObject <NSCopying>

/// 缓存实例名称（便于日志与调试区分不同业务缓存）。
@property (nonatomic, copy, nullable) NSString *name;

/// 最大缓存条目数量限制（0 表示不限制，默认 0）。
@property (nonatomic, assign) NSUInteger countLimit;

/// 最大缓存总成本限制（0 表示不限制，默认 0）。
@property (nonatomic, assign) NSUInteger costLimit;

/// 返回默认配置（countLimit = 0, costLimit = 0）。
+ (instancetype)defaultConfiguration;

@end

NS_ASSUME_NONNULL_END
```

#### （2）`Spotify/Core/Cache/Memory/SCMemoryCacheConfiguration.m`

```objc
#import "SCMemoryCacheConfiguration.h"

NS_ASSUME_NONNULL_BEGIN

@implementation SCMemoryCacheConfiguration

#pragma mark - Lifecycle

+ (instancetype)defaultConfiguration {
    return [[self alloc] init];
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _name = nil;
        _countLimit = 0;
        _costLimit = 0;
    }
    return self;
}

#pragma mark - Public Methods

- (id)copyWithZone:(nullable NSZone *)zone {
    SCMemoryCacheConfiguration *copy = [[[self class] allocWithZone:zone] init];
    copy.name = self.name;
    copy.countLimit = self.countLimit;
    copy.costLimit = self.costLimit;
    return copy;
}

@end

NS_ASSUME_NONNULL_END
```

#### （3）`Spotify/Core/Cache/Memory/SCMemoryCache.h`（Task 16.6 升级版）

```objc
#import <Foundation/Foundation.h>

#import "SCMemoryCacheConfiguration.h"

NS_ASSUME_NONNULL_BEGIN

/**
 * 基于哈希表与双向链表的严格 LRU 内存缓存（Task 16.6：数量限制与成本限制版）。
 *
 * 约定：
 * - countLimit == 0 表示不限制数量；costLimit == 0 表示不限制成本。
 * - cost 为业务估算权重，不一定等于真实堆内存占用。
 * - 单个对象成本超限时拒绝写入（若原 key 存在则删除旧值），避免清空热数据。
 * - 注意：当前版本尚未加锁，非线程安全（将在 Task 16.8 加入线程安全隔离）。
 */
@interface SCMemoryCache<KeyType : id <NSCopying>, ObjectType> : NSObject

/// 缓存名称（可选，便于调试与区分业务模块）。
@property (nonatomic, copy, readonly, nullable) NSString *name;

/// 当前缓存中的对象数量。
@property (nonatomic, assign, readonly) NSUInteger totalCount;

/// 当前缓存中的估算总成本。
@property (nonatomic, assign, readonly) NSUInteger totalCost;

/// 最大缓存数量限制（0 表示不限制；动态调小后立即按 LRU 淘汰超出部分）。
@property (nonatomic, assign) NSUInteger countLimit;

/// 最大缓存总成本限制（0 表示不限制；动态调小后立即按 LRU 淘汰超出部分）。
@property (nonatomic, assign) NSUInteger costLimit;

/// 指定初始化方法：通过配置对象创建内存缓存（内部拷贝配置，避免外部后续修改影响缓存）。
- (instancetype)initWithConfiguration:(nullable SCMemoryCacheConfiguration *)configuration NS_DESIGNATED_INITIALIZER;

/// 便捷初始化方法：仅指定数量限制。
- (instancetype)initWithCountLimit:(NSUInteger)countLimit;

/// 便捷初始化方法：创建默认不限制数量与成本的内存缓存。
- (instancetype)init;

/// 读取指定键对应的缓存对象；命中时会将节点提升至最近使用端（MRU）。
- (nullable ObjectType)objectForKey:(nullable KeyType)key;

/// 写入或更新缓存（默认 cost = 0）；key 为 nil 则忽略；object 为 nil 等价于删除该 key。
- (void)setObject:(nullable ObjectType)object forKey:(nullable KeyType)key;

/// 写入或更新缓存并指定业务估算成本。
- (void)setObject:(nullable ObjectType)object forKey:(nullable KeyType)key cost:(NSUInteger)cost;

/// 判断指定键是否存在于缓存中（仅查存在性，不改变 LRU 顺序）。
- (BOOL)containsObjectForKey:(nullable KeyType)key;

/// 删除指定键对应的缓存对象。
- (void)removeObjectForKey:(nullable KeyType)key;

/// 清空全部缓存对象。
- (void)removeAllObjects;

/// 主动按 LRU 顺序淘汰，直到 totalCount <= count。
- (void)trimToCount:(NSUInteger)count;

/// 主动按 LRU 顺序淘汰，直到 totalCost <= cost。
- (void)trimToCost:(NSUInteger)cost;

@end

NS_ASSUME_NONNULL_END
```

#### （4）`Spotify/Core/Cache/Memory/SCMemoryCache.m`（Task 16.6 升级版）

```objc
#import "SCMemoryCache.h"

#import "SCLinkedList.h"
#import "SCLinkedNode.h"

NS_ASSUME_NONNULL_BEGIN

static inline NSUInteger SCSaturatedAdd(NSUInteger lhs, NSUInteger rhs) {
    return (lhs > NSUIntegerMax - rhs) ? NSUIntegerMax : (lhs + rhs);
}

static inline NSUInteger SCSaturatedSubtract(NSUInteger lhs, NSUInteger rhs) {
    return (lhs >= rhs) ? (lhs - rhs) : 0;
}

@interface SCMemoryCache ()

@property (nonatomic, copy, readwrite, nullable) NSString *name;
@property (nonatomic, strong) NSMutableDictionary<id<NSCopying>, SCLinkedNode *> *map;
@property (nonatomic, strong) SCLinkedList *list;
@property (nonatomic, assign, readwrite) NSUInteger totalCost;

@end

@implementation SCMemoryCache

#pragma mark - Lifecycle

- (instancetype)init {
    return [self initWithConfiguration:nil];
}

- (instancetype)initWithCountLimit:(NSUInteger)countLimit {
    SCMemoryCacheConfiguration *config = [SCMemoryCacheConfiguration defaultConfiguration];
    config.countLimit = countLimit;
    return [self initWithConfiguration:config];
}

- (instancetype)initWithConfiguration:(nullable SCMemoryCacheConfiguration *)configuration {
    self = [super init];
    if (self) {
        SCMemoryCacheConfiguration *copiedConfig =
            [configuration copy] ?: [SCMemoryCacheConfiguration defaultConfiguration];
        _name = [copiedConfig.name copy];
        _countLimit = copiedConfig.countLimit;
        _costLimit = copiedConfig.costLimit;
        _map = [NSMutableDictionary dictionary];
        _list = [[SCLinkedList alloc] init];
        _totalCost = 0;
    }
    return self;
}

#pragma mark - Public Methods

- (void)setCountLimit:(NSUInteger)countLimit {
    _countLimit = countLimit;
    if (countLimit > 0) {
        [self trimToCount:countLimit];
    }
}

- (void)setCostLimit:(NSUInteger)costLimit {
    _costLimit = costLimit;
    if (costLimit > 0) {
        [self trimToCost:costLimit];
    }
}

- (nullable id)objectForKey:(nullable id<NSCopying>)key {
    if (!key) {
        return nil;
    }
    SCLinkedNode *node = self.map[key];
    if (!node) {
        return nil;
    }
    [self.list moveNodeToHead:node];
    return node.value;
}

- (void)setObject:(nullable id)object forKey:(nullable id<NSCopying>)key {
    [self setObject:object forKey:key cost:0];
}

- (void)setObject:(nullable id)object forKey:(nullable id<NSCopying>)key cost:(NSUInteger)cost {
    if (!key) {
        return;
    }
    if (!object) {
        [self removeObjectForKey:key];
        return;
    }
    // 单个对象成本超过 costLimit 时：拒绝存入，避免淘汰清空所有热数据；
    // 若该 key 原本已有旧缓存，需删除旧值以防调用方读到过期陈旧数据。
    if (self.costLimit > 0 && cost > self.costLimit) {
        [self removeObjectForKey:key];
        return;
    }

    SCLinkedNode *existingNode = self.map[key];
    if (existingNode) {
        // 1. 先扣减旧成本，更新值与新成本，并将节点提升至头部（防止后续成本淘汰误伤自身）。
        self.totalCost = SCSaturatedSubtract(self.totalCost, existingNode.cost);
        existingNode.value = object;
        existingNode.cost = cost;
        [self.list moveNodeToHead:existingNode];
        // 2. 先留足成本空间再累加新成本，数学上彻底避免 totalCost + cost 发生无符号整数溢出。
        [self evictForIncomingCost:cost preservingHead:YES];
        self.totalCost = SCSaturatedAdd(self.totalCost, cost);
        return;
    }

    SCLinkedNode *node = [[SCLinkedNode alloc] initWithKey:key
                                                     value:object
                                                      cost:cost
                                            expirationTime:SCLinkedNodeNoExpiration];
    if (!node.key) {
        return;
    }
    if ([self.list insertNodeAtHead:node]) {
        self.map[node.key] = node;
        [self evictForIncomingCost:cost preservingHead:YES];
        self.totalCost = SCSaturatedAdd(self.totalCost, cost);
        if (self.countLimit > 0) {
            [self trimToCount:self.countLimit];
        }
    }
}

- (BOOL)containsObjectForKey:(nullable id<NSCopying>)key {
    if (!key) {
        return NO;
    }
    return self.map[key] != nil;
}

- (void)removeObjectForKey:(nullable id<NSCopying>)key {
    if (!key) {
        return;
    }
    SCLinkedNode *node = self.map[key];
    if (!node) {
        return;
    }
    [self.map removeObjectForKey:key];
    if ([self.list removeNode:node]) {
        self.totalCost = SCSaturatedSubtract(self.totalCost, node.cost);
    }
}

- (void)removeAllObjects {
    [self.map removeAllObjects];
    [self.list removeAllNodes];
    self.totalCost = 0;
}

- (void)trimToCount:(NSUInteger)count {
    if (count == 0) {
        [self removeAllObjects];
        return;
    }
    while (self.list.count > count) {
        if (![self evictTailNode]) {
            break;
        }
    }
}

- (void)trimToCost:(NSUInteger)cost {
    while (self.totalCost > cost) {
        if (![self evictTailNode]) {
            break;
        }
    }
}

#pragma mark - Private Methods

- (void)evictForIncomingCost:(NSUInteger)incomingCost preservingHead:(BOOL)preservingHead {
    if (self.costLimit == 0) {
        return;
    }
    // 调用前已保证 incomingCost <= self.costLimit，因此 allowedCost 绝不会下溢。
    NSUInteger allowedCost = self.costLimit - incomingCost;
    NSUInteger minCount = preservingHead ? 1 : 0;
    while (self.list.count > minCount && self.totalCost > allowedCost) {
        if (![self evictTailNode]) {
            break;
        }
    }
}

- (BOOL)evictTailNode {
    SCLinkedNode *evicted = [self.list removeTailNode];
    if (!evicted) {
        return NO;
    }
    if (evicted.key) {
        [self.map removeObjectForKey:evicted.key];
    }
    self.totalCost = SCSaturatedSubtract(self.totalCost, evicted.cost);
    return YES;
}

#pragma mark - Getters

- (NSUInteger)totalCount {
    return self.list.count;
}

@end

NS_ASSUME_NONNULL_END
```

*(待开发者自主编码完成后，补充 Task 16.6 代码审查、编译测试与复盘记录)*

### 4. Task 16.6 验收结论（2026-12-10）

- 已补齐 `SCMemoryCacheConfiguration`、`countLimit`/`costLimit`/`totalCost` 双重上限、单对象超限拒绝与旧值失效、无符号溢出防护（`allowedCost = costLimit - incomingCost` + 饱和加减）、动态缩容与 `trimToCount:`/`trimToCost:`。
- `testCountLimitDynamicResizeAndTrim` 与 `testCostLimitOversizeUpdateOverflowAndTrim`（含 `NSUIntegerMax` 边界测试）全部通过。

---

## Task 16.7：TTL 过期机制

### 1. 时钟选型：`NSDate`（墙上时钟）vs `CLOCK_MONOTONIC_RAW`（单调时钟）

| 时钟方案 | 底层原理 | 受用户修改系统时间 / NTP 跳变影响 | 锁屏休眠期间是否推进 | 适用场景 |
|---|---|---|---|---|
| `NSDate` / `time()`（墙上时钟） | 现实日历时间（UTC 时间戳） | **会跳变**（调快 1 小时导致全量误过期；调慢 1 小时导致过期数据长期残留！） | 推进 | 仅用于展示现实时间或与服务端绝对时间换算 |
| `CACurrentMediaTime()` / `CLOCK_UPTIME_RAW` | 自开机以来的运行时间 | 免疫跳变 | **休眠时暂停** | 动画帧间隔、短时耗时统计 |
| **`CLOCK_MONOTONIC_RAW`（本工程选型）** | 硬件单调计数器（对应 `mach_continuous_time`） | **完全免疫跳变** | **休眠期间持续推进** | **缓存相对 TTL 最佳选择**（锁屏听歌 10 分钟后，60 秒音频 URL 与短 TTL 数据正常过期） |

- **可测试时间源**：`SCMemoryCache` 通过指定初始化方法 `initWithConfiguration:timeProvider:` 注入 `SCCacheTimeProvider` Block，测试时无需 `sleep`，可精确拨动虚拟时间验证边界点（`currentTime == expirationTime`）。
- **区分相对 TTL 与 CDN 绝对截止时间**：
  - 歌词等业务使用相对 TTL（`defaultTTL = 1800s`），直接在写入时算 `expirationTime = now + ttl`。
  - 播放资源 `SCPlaybackResource` 的 `reuseUntil` 来自服务端 HTTP `Cache-Control: max-age` 与 `Age`，通过 `setObject:forKey:cost:expirationDate:` 传入 `[resource.reuseUntil dateByAddingTimeInterval:-5.0]`：写入瞬间计算剩余秒数并转换为单调时钟截止点（若已 `<= 0` 直接拒绝写入并清理旧值），此后即使用户修改系统时间也不受影响。

### 2. 过期清理策略对比与选型

| 策略 | 原理 | 时间复杂度 | 优缺点与本项目取舍 |
|---|---|---|---|
| **惰性过期（Lazy Expiration）** | 读取 `objectForKey:` / `containsObjectForKey:` 时检查 `isExpiredAtTime:now`，过期则当场删掉 | 单次 $O(1)$ | 零后台耗电、无多余扫描；缺点是长期不再访问的过期项会占着内存直到被 LRU 挤出。**采用！** |
| **主动全量扫描（`removeExpiredObjects`）** | 遍历链表逐个摘除过期节点 | **$O(N)$** | 实现简单、无额外索引同步 Bug；对几十到几百条的内存缓存仅需几微秒。**采用！** |
| **最小堆 / 时间轮** | 额外维护按过期时间排序的优先队列 | 插入/删除 $O(\log N)$ | 与哈希表+双向链表构成**三结构同步**，更新 TTL/移头/删除复杂度暴涨且极易引入一致性 Bug；内存缓存条目规模小，属于典型过度设计。**不采用！** |
| **`NSTimer` vs GCD `dispatch_source_t`** | 定时触发主动扫描 | 触发时 $O(N)$ | `NSTimer` 依赖 RunLoop 且强引用 target 易内存泄漏；**GCD Timer** 运行在后台 `QOS_CLASS_UTILITY` 串行队列、支持 leeway 节能、配合 `__weak self` 与 `dealloc` 中 `dispatch_source_cancel` 彻底无环。**采用 GCD Timer（`autoTrimInterval > 0` 按需开启）！** |

```mermaid
flowchart TD
    Read["objectForKey:key"] --> Clock["锁外采样 now = timeProvider()"]
    Clock --> Lock["加锁 os_unfair_lock_lock"]
    Lock --> Lookup{"map[key] 存在?"}
    Lookup -- "否" --> Miss1["missCount++"] --> Unlock1["解锁返回 nil"]
    Lookup -- "是" --> Exp{"isExpiredAtTime:now ?"}
    Exp -- "是（惰性过期）" --> Remove["从 map 和 list 摘除\n扣减 totalCost\nexpiredCount++ / missCount++"] --> Unlock2["解锁 -> 锁外释放过期节点 -> 返回 nil"]
    Exp -- "否（命中）" --> Promote["moveNodeToHead:node\nhitCount++\n保留局部强引用 result = node.value"] --> Unlock3["解锁 -> 返回 result"]
```

---

## Task 16.8：线程安全与锁选型深度分析

### 1. 为什么严格 LRU 必须统一加锁（四个核心面试问题）

1. **为什么严格 LRU 的读操作 `objectForKey:` 实质上是写操作？**
   - 命中时必须调用 `[self.list moveNodeToHead:node]` 修改双向链表的前后驱指针，并更新 `hitCount++`；遇到过期条目时还会删除节点并修改 `map`、`list`、`totalCost`、`expiredCount`、`missCount`。因此严格 LRU **不存在真正的纯读路径**。
2. **为什么仅保证 `NSMutableDictionary` 线程安全远远不够？**
   - 即使给 `map` 单独加锁，`map`、`list`、`_totalCost`、`_countLimit`、`_costLimit`、`_defaultTTL` 与 6 个统计计数器之间存在**跨数据结构复合不变量**（如 `map.count == list.count`）。线程 A 删了 `map[k]` 还没删 `list` 中的 `node`，线程 B 同时命中或淘汰就会立刻破坏链表结构并崩溃（**竞态条件 Race Condition**）。
3. **为什么 `atomic` 属性不能保证复合操作线程安全？**
   - `atomic` 只给单个属性的 getter/setter 加了一把自旋/内部锁，无法保护“先查 `map` → 判过期 → 移头 → 改 `totalCost` → 淘汰尾节点”这样的多步临界区，也无法保护 `NSMutableDictionary` 内部可变容器操作。
4. **为什么读写锁（`pthread_rwlock` / GCD Concurrent + Barrier）反而不一定适合严格 LRU？**
   - 读写锁的优势在于“多读并发、极少写”。但严格 LRU 的每次 `objectForKey:` 都要改链表和计数器，被迫全部升级为**写锁**，不仅享受不到并发读收益，还要承受比轻量互斥锁更高的内核调度/队列派发开销（GCD Barrier 还会引入队列切换与 Block 堆分配开销）。

### 2. iOS 8 种主流同步原语全面对比

| 方案 | 底层机制 | 性能开销 | 是否支持重入 | 优先级反转处理 | 适用场景与本项目评价 |
|---|---|---|---|---|---|
| `@synchronized(self)` | ObjC Runtime 哈希查找全局 `SyncData` 递归互斥锁 | 较慢（哈希查锁 + 异常处理栈） | 是 | 互斥锁阻塞 | 写法最简，但临界区高频调用开销偏大 |
| `NSLock` | 封装 `pthread_mutex`（默认非递归） | 中（多一层 ObjC 消息派发） | 否 | 互斥锁阻塞 | 通用业务安全易用 |
| `NSRecursiveLock` | 封装 `pthread_mutex(PTHREAD_MUTEX_RECURSIVE)` | 中偏慢 | 是 | 互斥锁阻塞 | 仅当确需递归重入时使用（容易掩盖架构设计问题） |
| `pthread_mutex` | POSIX 互斥锁（无竞争时用户态快路径） | 快 | 可配置 | 支持 `PTHREAD_PRIO_INHERIT` | `YYMemoryCache` 选型，跨平台 C API 非常稳健 |
| `pthread_rwlock` | 读写锁 | 读快/写慢 | 否 | 易写饥饿 | 适合“真·读多写少”；**不适合严格 LRU（读即写）** |
| **`os_unfair_lock`（本项目选型）** | iOS 10+ 替代已废弃 `OSSpinLock` 的底层快锁，无忙等休眠 | **极快（纯 C、无堆分配、纳秒级）** | 否（误重入直接 trap 暴露 Bug） | **原生支持内核优先级继承**，彻底解决 `OSSpinLock` 优先级反转 | **最契合严格 LRU 短临界区高频互斥访问** |
| GCD 串行队列 (`dispatch_sync`) | 队列 FIFO 串行调度 | 中（队列状态切换，易死锁） | 否（同队列 `dispatch_sync` 必死锁） | QoS 提升 | 适合包含异步 I/O 的磁盘缓存（Task 17），内存短临界区偏重 |
| GCD 并发队列 + `dispatch_barrier_async` | 多读单写栅栏 | 较重（`barrier_async` 拷贝 Block 与调度） | 否 | QoS 提升 | 不适合严格 LRU（读也要改链表，全部变 barrier 退化为慢速串行） |

> **典型锁方案对照写法**：
> - `os_unfair_lock`：`os_unfair_lock_lock(&_lock); ... os_unfair_lock_unlock(&_lock);`（严禁拷贝锁结构体；不可重入，因此在锁内访问受保护标量必须直读 ivar `_totalCost`/`_countLimit`/`_costLimit`/`_defaultTTL`，严禁调用同样加锁的 `self.totalCost`！）
> - `pthread_mutex`：`pthread_mutex_lock(&_mutex); ... pthread_mutex_unlock(&_mutex);`（需在 `init` 中 `pthread_mutex_init`，`dealloc` 中 `pthread_mutex_destroy`）。
> - GCD 串行队列：`dispatch_sync(self.queue, ^{ ... });`（不能在持队列时同步重入，适合异步落盘层）。

### 3. 锁粒度控制与“绝不在锁内做三件事”
1. **绝不在锁内调用外部回调**：`timeProvider()`、`[key copyWithZone:nil]` 都在加锁之前执行。
2. **绝不在锁内执行耗时 I/O**：内存缓存只做纯内存数据结构操作，微秒级完成。
3. **绝不在锁内触发用户对象析构（`dealloc`）**：被替换的旧 `value`、被淘汰/过期/删除的 `SCLinkedNode` 全部用局部变量或临时 `NSMutableArray` 接出到 **`os_unfair_lock_unlock(&_lock)` 之后**再释放。如果业务对象的 `dealloc` 回调恰好反过来查询缓存（重入），在锁内释放会导致 `os_unfair_lock` **立即自死锁崩溃**，而在锁外释放则完全安全（已在 `testARCNodeReleaseAndReentrantDeallocDoesNotDeadlock` 中实测通过！）。

---

## Task 16.9：内存警告与对象释放优化

### 1. 大量对象集中释放的主线程卡顿问题
- 当 App 收到 `UIApplicationDidReceiveMemoryWarningNotification` 时，系统通知默认在**主线程**派发。
- 如果缓存里存有数百个复杂模型（例如几十首完整解析的 `SCLyricsModel`，每首含数百个 `SCLyricLine` 与数千个 `SCLyricWord`），直接在主线程持锁逐个 `removeAllObjects`：
  1. 会长时间霸占锁阻塞所有工作线程（如 `SCGradient` 后台采样线程）；
  2. 主线程集中执行成千上万次 `objc_release` / `dealloc` 可能直接造成掉帧卡顿；
  3. 若在无独立 `@autoreleasepool` 的后台循环中批量产生 autorelease 临时对象，会造成瞬时内存峰值反而加速 Jetsam OOM。

### 2. 锁内 $O(1)$ 原子交换 + 锁外/后台 `@autoreleasepool` 释放

```mermaid
sequenceDiagram
    participant Sys as UIApplication (主线程)
    participant Cache as SCMemoryCache
    participant Lock as os_unfair_lock
    participant BG as releaseQueue (QOS_CLASS_UTILITY)

    Sys->>Cache: UIApplicationDidReceiveMemoryWarningNotification
    Cache->>Lock: lock()
    Note over Cache: oldMap = self.map; oldList = self.list<br/>self.map = 新空字典; self.list = 新空链表<br/>_totalCost = 0; memoryWarningRemovalCount += removedCount<br/>锁内耗时 O(1) 纳秒级，缓存结构已 100% 一致！
    Cache->>Lock: unlock()
    Cache->>BG: dispatch_async (持有 oldMap / oldList)
    Note over Sys: 主线程立刻返回，零卡顿！
    BG->>BG: @autoreleasepool { [oldMap removeAllObjects]; [oldList removeAllNodes]; }
    Note over BG: 后台迭代断链释放全部对象，无栈溢出、不阻塞锁与主线程
```

- **同步模式开关**：通过 `configuration.shouldReleaseObjectsAsynchronously = NO` 可在单元测试中切换为“锁外同步释放”，确定性验证对象析构与重入安全而不依赖脆弱的 `sleep`。

---

## Task 16.10：缓存统计（`SCCacheStatistics`）

- **不可变值快照**：`statisticsSnapshot` 在一次加锁内原子拷贝全部 8 个字段，返回不可变的 `SCCacheStatistics` 实例（`copyWithZone:` 直接返回 `self`），避免业务或监控面板读到“一半旧值一半新值”的数据撕裂。
- **6 类事件严格正交统计**：
  - `hitCount`：有效且未过期命中。
  - `missCount`：键不存在 **+ 读取时发现已过期**（过期读必须算未命中）。
  - `evictionCount`：仅包含数量/成本超限淘汰、动态缩容、`trimToCount:` / `trimToCost:`。
  - `expiredCount`：仅包含读取惰性过期、`containsObjectForKey:` 惰性过期、`removeExpiredObjects` 主动清理及写入已过期 TTL 清理的旧条目。
  - `manualRemovalCount`：仅包含 `removeObjectForKey:`、`setObject:nil`、`removeAllObjects` 以及单对象超限更新时失效的旧条目。
  - `memoryWarningRemovalCount`：仅包含内存警告与退后台触发的清理。
- **命中率计算**：`hitRate = (hit + miss == 0) ? 0.0 : (double)hit / (double)(hit + miss)`，直接为 Task 20 性能对比预留观测入口。

---

## Task 16.11：单元测试、并发压测与 Thread Sanitizer 实测结果

测试套件位于：[SCMemoryCacheTests.m](file:///Users/macbookair/Desktop/Spotify/Tests/Cache/SCMemoryCacheTests.m) 与 [run-tests.sh](file:///Users/macbookair/Desktop/Spotify/Tests/Cache/run-tests.sh)。

### 1. 实测验证结果（2026-12-10 真实执行）
- **缓存单元与并发测试（`./Tests/Cache/run-tests.sh --tsan`）**：
  - **XCTest**：**15 / 15 全部通过**（0 failures，耗时 `0.310s`），覆盖基础读写、nil 安全、重复写入原地更新、严格 LRU 顺序、单节点边界、数量/成本动态缩容、单对象超限与 `NSUIntegerMax` 溢出、虚拟时钟 TTL 惰性/主动/绝对时间/GCD Timer、10,000 节点深链清空、链表前后驱对称性完整性、自定义 `dealloc` 重入不死锁、同步与异步内存警告释放、统计分类快照一致性、以及 8 线程高强度并发读写删清压测。
  - **Thread Sanitizer（`-fsanitize=thread`）**：8 并发工作线程 + 后台 `autoTrimInterval` GCD Timer 线程 + `QOS_CLASS_UTILITY` 异步释放线程混合高频压测（覆盖 hit / miss / evict / expire / manual remove / memory warning / 动态改上限 / 快照读取），**0 条数据竞争告警**，干净退出。
- **全工程回归测试**：
  - `Tests/Music/run-tests.sh`（含 `SCResourceTests` 验证接入后的 `SCPlaybackResourceProvider`）：**通过**
  - `Tests/Lyrics/run-tests.sh`（28 项算法测试）：**28 / 28 通过**
  - `Tests/Lyrics/run-integration-tests.sh`（18 项竞态与 `SCLyricsProvider` 集成测试）：**18 / 18 通过**
  - `Tests/Queue/run-tests.sh`（52 项队列测试）：**52 / 52 通过**
  - `Tests/System/run-tests.sh`（35 项 RealData + 20 项同步 + 13 项系统播放）：**68 / 68 通过**
- **工程构建与格式校验**：
  - `xcrun clang-format --dry-run --Werror`（18 个新建/改动 `.h/.m` 文件）：**全部 0 违规通过**
  - `xcodebuild` iOS Simulator Debug：**`BUILD SUCCEEDED`**
  - `xcodebuild` iPhoneOS Release 未签名（`CODE_SIGNING_ALLOWED=NO`）：**`BUILD SUCCEEDED`**

### 2. 关于并发测试与 Thread Sanitizer 的严谨边界认知
- **绝不能仅凭并发测试和 TSan 通过就声称“绝对不存在任何线程安全问题”**！
- 原因：并发测试和 TSan 都属于**动态检测**，只能覆盖**实际执行到的调度交错路径**。真正的线程安全保证首先来自**静态不变量设计**（所有可变共享状态严格收敛在单一 `os_unfair_lock` 临界区内、锁外读写的配置属性均为 `init` 后只读不可变、所有外部回调与对象析构均移出临界区），再由并发压测与 TSan 作为验证手段交叉印证。

---

## Task 16.12：Spotify 真实业务接入总览

```mermaid
flowchart LR
    Lyrics["SCLyricsProvider\n32 条 / 4MB / 30min TTL\ncost = model.estimatedCost"] --> Cache["SCMemoryCache\nos_unfair_lock + 严格 LRU\n+ 单调时钟 TTL + 锁外释放\n+ SCCacheStatistics"]
    Grad["SCGradient\n120 条 / 主线程读 + 并发队列写\n+ Settings 联动 clearColorCache"] --> Cache
    Res["SCPlaybackResourceProvider\n32 条 / CDN reuseUntil - 5s\n绝对截止时间折算单调时钟"] --> Cache
    Settings["SCSettingsViewController\nClear image cache"] -. "联动清理封面色" .-> Grad
    Art["SCArtworkCache (SDWebImage)\n保持不变"]
    AV["SCAVPlayerAudioEngine (AVFoundation)\n保持不变"]
```

- 实际替换了工程中原有的全部 3 处黑盒 `NSCache`：`SCLyricsProvider`、`SCGradient`、`SCPlaybackResourceProvider`，同时保持 `SCArtworkCache`（SDWebImage）与 `SCAVPlayerAudioEngine`（AVFoundation）各自职责不变；并修复了 `SCSettingsViewController` 清理图片缓存时未联动清理封面环境色的遗留缺陷。

---

## Task 16 深度面试题与参考答案（共 42 题，结合本项目源码）

### 一、缓存基础与淘汰算法（1 ~ 8）

1. **什么是时间局部性与空间局部性？在 Spotify 客户端中分别对应什么场景？**
   - 答：时间局部性指刚访问的数据不久后很可能再次被访问（如单曲循环、点“上一首”、播放器与 MiniPlayer 连续读取同一首歌的歌词和封面色），LRU 正是对此建模；空间局部性指相邻数据很快被访问（如播完第 $N$ 首紧接着播第 $N+1$ 首），是后续 Task 19 预加载的基础。
2. **对比 FIFO、LRU、LFU 三种淘汰算法，为什么客户端通用内存缓存优先选 LRU？**
   - 答：FIFO 只看写入时间，会误淘汰常听的第一首歌且存在 Belady 异常；LFU 抗扫描强但存在“历史老热数据长期占坑（Cache Aging）”与冷启动新数据易被秒杀的问题，且需要维护频次哈希表+多条链表，工程复杂度高；LRU 用单一哈希表+双向链表即可平均 $O(1)$ 实现，最契合客户端强时间局部性场景。
3. **LRU 的最大弱点是什么？你的 `SCLinkedList` 是如何为缓解它留出能力的？**
   - 答：最大弱点是**缓存污染（Scan Pollution）**——一次性顺序预读大量冷数据会把热点顶出缓存。本工程 `SCLinkedList` 同时保留了 `insertNodeAtTail:`，后续预加载或磁盘回填数据时可先插入冷端，只有被用户真正命中读取才通过 `moveNodeToHead:` 晋升。
4. **为什么不能只设置 `countLimit` 或只设置 `costLimit`？**
   - 答：只设 `countLimit` 时，32 首带逐字 YRC+翻译+罗马音的长歌词可能占很大内存；只设 `costLimit` 时，数万个极小对象（如 `UIColor`）会让哈希表桶和链表节点元数据反客为主。因此 `SCMemoryCache` 支持双重限制。
5. **缓存中的 `cost` 等于对象在堆上的真实物理内存占用吗？**
   - 答：不等于。ObjC 对象存在 `isa`、malloc 对齐、Tagged Pointer、不可变字符串常量池与子对象共享，`cost` 是业务方提供的估算权重（如 `SCLyricsModel.estimatedCost` 按对象头+行数+字符+词数估算），不是精确物理字节数。
6. **在 Spotify 工程中，为什么 `SCNetworkClient` 禁用 `NSURLCache`，却仍要自研内存缓存？**
   - 答：`SCNetworkClient` 禁用 `URLCache` 是为了防止包含短期签名音频 URL 的原始 HTTP 响应被系统落盘或错误复用；而业务层 `SCMemoryCache` 可以按业务类型精细控制（歌词 30min + 4MB、音频资源按 `reuseUntil - 5s` 精确过期、封面色仅存计算结果 `UIColor`），兼顾安全性与速度。
7. **Apple `NSCache` 和自研 `SCMemoryCache` 有哪些本质区别？**
   - 答：`NSCache` 淘汰算法是黑盒（非严格 LRU）、`countLimit`/`totalCostLimit` 是软提示、不支持 TTL、无统计快照、不要求 Key 实现 `NSCopying`（传入 `NSMutableString` 修改后可能破坏内部查找）；`SCMemoryCache` 具备确定性严格 LRU、硬上限、单调时钟 TTL、不可变统计快照、防御性 Key 拷贝与可控锁外释放。
8. **为什么工程里的 `SCArtworkCache`（SDWebImage）和 `SCLibraryStore` 没有替换为 `SCMemoryCache`？**
   - 答：`SCArtworkCache` 涉及图片异步解码、按尺寸降采样与磁盘管理，由成熟的 SDWebImage 托管更合适；`SCLibraryStore` 保存用户收藏与最近播放，属于**不可随意丢弃的用户持久化数据**而非可淘汰缓存。

### 二、数据结构、哈希表与双向链表（9 ~ 17）

9. **为什么 LRU 必须同时使用哈希表和双向链表？单链表为什么不行？**
   - 答：哈希表提供平均 $O(1)$ 查找，双向链表提供 $O(1)$ 头部插入和任意节点删除/移头。如果用单链表，删除或移动指定节点时无法在 $O(1)$ 找到其前驱节点 `prev`，必须从头遍历 $O(N)$。
10. **为什么 `SCLinkedNode` 内部也必须保存一份 `key`？**
    - 答：当容量或成本超限调用 `removeTailNode` 淘汰尾节点 `evicted` 时，需要通过 `evicted.key` 在哈希表中执行平均 $O(1)$ 的 `[self.map removeObjectForKey:evicted.key]`，否则无法同步从字典删除对应记录。
11. **双向链表为什么要引入虚拟头尾哨兵节点（Dummy Head / Tail）？**
    - 答：引入私有的常驻哨兵 `head` 与 `tail` 后，任何真实数据节点永远满足 `prev != nil && next != nil`，彻底消除了“空链表插入、删头节点、删尾节点、单节点删除”等所有特殊 `if` 分支，极大降低指针写错的概率。
12. **`SCLinkedList` 如何防止“同一节点重复插入”导致链表自环？**
    - 答：游离节点恒有 `prev == nil && next == nil`，已入链节点恒有 `prev != nil && next != nil`。在 `insertNodeAtHead:` 和 `insertNodeAtTail:` 入口拦截 `node.isSentinel || node.prev != nil || node.next != nil`，在 $O(1)$ 杜绝 `A.next = A` 自环与 `count` 虚增。
13. **`moveNodeToHead:` 如果简单写成 `[self removeNode:node]; [self insertNodeAtHead:node];` 有什么 Bug？**
    - 答：如果传入的是一个未入链的游离节点，`removeNode:` 返回 `NO` 但若忽略返回值，下一句 `insertNodeAtHead:` 会把游离节点错误插进链表并 `count++`！此外还需局部强引用保活 `target` 以及加 `target == self.head.next` 表头早退优化。
14. **为什么 `NSMutableDictionary` 的 Key 必须同时遵循 `NSCopying` 且满足 `isEqual:` 与 `hash` 契约？**
    - 答：字典用 `hash` 定位桶位、用 `isEqual:` 解决哈希冲突；若两个对象 `isEqual:` 为 `YES` 则 `hash` 必须相等。同时字典对 Key 执行 `copy`，防止外部修改可变对象（如 `NSMutableString`）导致 `hash` 改变后永远找不到原条目。本工程 `SCLinkedNode` 也用 `_key = [key copyWithZone:nil]` 保证节点键不可变。
15. **为什么 `containsObjectForKey:` 不应该调用 `moveNodeToHead:`？**
    - 答：存在性探测属于状态检查而非业务消费，若顺手移头会导致观测行为反向污染真实 LRU 热度排序；但若查到已过期条目，仍应顺带惰性清理并计入 `expiredCount`。
16. **能说“自研 LRU 缓存的所有操作都是 $O(1)$”吗？请准确给出各操作真实时间复杂度。**
    - 答：不能！单次 `objectForKey:`、普通写入、原地更新、单键删除和单节点淘汰是**平均 $O(1)$**（哈希表极端冲突最坏 $O(N)$，且不含对象自定义 `dealloc` 开销）；而插入大对象或动态调小上限触发的**批量淘汰是 $O(k)$**（均摊 $O(1)$）；主动过期清理 `removeExpiredObjects` 是全量扫描 **$O(N)$**；`removeAllObjects` 锁内原子交换为 $O(1)$，但锁外迭代断链释放仍是 **$O(N)$**。
17. **写入 `setObject:nil forKey:key` 时为什么不等价于抛异常，而是等价于删除该 key？**
    - 答：如果缓存里允许存 `value == nil` 的节点，会导致 `containsObjectForKey:` 返回 `YES` 而 `objectForKey:` 返回 `nil` 的语义分裂；而像 `NSMutableDictionary` 一样抛异常在线上极易引发崩溃。因此转为删除该 `key`（与 `YYMemoryCache` 一致）最安全。

### 三、Objective-C 语法与 ARC 内存管理（18 ~ 25）

18. **双向链表节点中 `prev` 和 `next` 分别使用什么修饰符？为什么？**
    - 答：`next` 用 `strong` 维持从 `head` 到 `tail` 的单向强引用链，`prev` 用 `weak` 打破相邻节点循环引用，并在前驱释放后由 Runtime 弱引用表自动置 `nil`，避免悬空指针。
19. **对比 `prev` 用 `weak` 和 `YYMemoryCache` 中用 `__unsafe_unretained` 的利弊？**
    - 答：`__unsafe_unretained` 省去了 weak side-table 的查表与加锁开销，极限吞吐略高；但一旦指针摘除顺序有微小失误就会直接野指针崩溃（`EXC_BAD_ACCESS`）。`weak` 以极小代价换取内存安全，对于通用业务内存缓存性价比更高。
20. **如果双向链表有 5 万个节点，清空或 `dealloc` 时只写 `head.next = tail` 会发生什么？**
    - 答：因为 `next` 是 `strong` 链，释放首节点会级联触发第 2、3、...、50000 个节点的递归 `objc_release`/`dealloc`，极易撑爆线程调用栈导致栈溢出崩溃（Stack Overflow）。必须在 `removeAllNodes` 与 `dealloc` 中通过 `while` 循环**迭代断开 `current.next = nil`**，把栈空间从 $O(N)$ 降到 $O(1)$。
21. **在 ARC 下执行 `removeNode:` 时，为什么必须先用局部变量强持有 `target`、`prev`、`next`？**
    - 答：当 `target` 仅被 `prev.next` 强持有（例如 `removeTailNode` 通过 `weak` 属性 `tail.prev` 取出）时，先写 `prev.next = next` 会立即释放 `target`，若无局部强引用保活，后续访问 `target.prev = nil` 可能操作已销毁对象；同时将 `weak` 属性 `prev` 读入局部强变量也避免了重复查弱表及中途归 `nil`。
22. **为什么在 `SCLinkedNode.h` 声明了 `@property (copy) KeyType key`，在 `init` 里仍然要写 `_key = [key copyWithZone:nil]`？**
    - 答：因为在 `init` 中直接给实例变量 `_key` 赋值不会走 setter，也就不会触发属性声明的 `copy` 语义；且 `<NSCopying>` 协议声明的方法是 `copyWithZone:` 而非 `NSObject` 的 `copy`，在泛型擦除类型 `id<NSCopying>` 下调用 `[key copyWithZone:nil]` 零警告且归属 ARC `copy` 方法族。
23. **Objective-C 轻量级泛型在编译期和运行期分别有什么行为？为什么 `.m` 中不能写 `KeyType`？**
    - 答：ObjC 泛型是编译期类型擦除机制，运行时不保留类型参数信息，统一擦除为上界类型（`id<NSCopying>` 和 `id`）。`@implementation` 不带泛型参数列表，因此 `.m` 内无法识别 `KeyType`/`ObjectType`，必须写擦除后的上界类型。
24. **为什么在 `SCLinkedNode` 的 `description` 中绝不能用 `%@` 打印 `self.prev` 或 `self.next`？**
    - 答：因为 `A.description` 调 `B.description`，`B.description` 又调 `A.description`，会瞬间造成无限递归爆栈；应该用 `%p` 仅打印指针地址。
25. **在写 XCTest 验证缓存淘汰或清空后对象是否释放（`__weak` 归 `nil`）时，为什么常常容易误报“未释放”？**
    - 答：像 `[cache objectForKey:key]` 这类非 `alloc`/`new`/`copy`/`mutableCopy` 开头的方法，ARC 会把返回值放入最近的 `@autoreleasepool`（通常是外层测试方法池），导致测试代码误以为缓存泄漏。验证弱引用释放必须将读取与移除包在独立的局部 `@autoreleasepool { ... }` 块内（且异步释放模式需关闭或等待释放队列排空）。

### 四、容量、成本与 TTL 边界设计（26 ~ 31）

26. **单个对象的 `cost` 超过了 `costLimit` 时应该怎么处理？如果该 `key` 之前已经缓存过怎么办？**
    - 答：绝不能先插进链表再 `while` 淘汰（那会把所有已有热数据全清光，最后连自己也踢掉）。正确做法是在写入前拦截 `costLimit > 0 && cost > costLimit`，直接拒绝写入；**且如果该 `key` 原先已存在缓存，必须删除旧条目**，防止调用方继续读到陈旧旧值。
27. **如何彻底防止 `totalCost += cost` 发生 `NSUInteger` 无符号整数上溢？**
    - 答：在 `costLimit > 0` 且已验证 `cost <= costLimit` 的前提下，先算出 `allowedCost = _costLimit - cost`（绝不下溢），先从尾部淘汰旧节点直到 `_totalCost <= allowedCost`，最后再加 `cost`。此时 `_totalCost + cost <= _costLimit <= NSUIntegerMax`，数学上不可能溢出；无上限模式下再辅以 `SCSaturatedAdd`/`SCSaturatedSubtract` 防回绕。
28. **更新一个已存在节点的 `cost` 变大时，为什么必须先 `moveNodeToHead:` 再执行成本淘汰？**
    - 答：如果不先移到头部，假设被更新的节点恰好原本在链表尾部，紧接着执行的尾部淘汰循环会直接把刚刚更新的节点自己淘汰出去！
29. **为什么相对 TTL 不能用 `NSDate`，而应该用单调时钟？`CLOCK_UPTIME_RAW` 和 `CLOCK_MONOTONIC_RAW` 有什么区别？**
    - 答：`NSDate` 受用户手动修改系统时间和 NTP 跳变影响（改时间会导致缓存瞬间全失效或永不过期）。`CLOCK_UPTIME_RAW`（`CACurrentMediaTime()`）在设备锁屏休眠时会暂停计时；`CLOCK_MONOTONIC_RAW` 既单调防篡改，又在设备休眠期间持续推进，更适合音乐 App 锁屏后台播放时的缓存过期判定。
30. **服务端音频 URL 的绝对过期时间（如 `reuseUntil`）和普通相对 TTL 应该如何区分处理？**
    - 答：普通业务（如歌词 30 分钟）用相对 TTL 即可；音频 URL 带有 CDN 签名绝对截止时间，本工程通过 `setObject:forKey:cost:expirationDate:` 传入 `[resource.reuseUntil dateByAddingTimeInterval:-5.0]`（预留 5 秒网络与起播缓冲余量），写入时折算为剩余秒数转入单调时钟，若剩余时间 `<= 0` 直接拒绝缓存并清理旧条目。
31. **为什么要引入 `SCCacheTimeProvider` 可注入时钟？**
    - 答：避免单元测试调用 `sleep` 真实等待（测试慢且在 CI 上易偶发超时抖动）。通过注入虚拟时钟 Block，可以在 1 毫秒内精确测试 `t = deadline - 0.1`、`t == deadline`、`t > deadline` 等全部边界条件。

### 五、并发安全、内存警告与工程实战（32 ~ 42）

32. **数据竞争（Data Race）和竞态条件（Race Condition）有什么区别？**
    - 答：数据竞争指两个线程并发访问同一块内存且至少一个是写、且缺乏同步原语（C/ObjC 中属于未定义行为，TSan 直接报错）；竞态条件指程序逻辑正确性依赖不可控的线程交错顺序（即使每次单独访问字典都加了锁，“先判不存在再插入”仍可能出现竞态条件）。
33. **为什么 `OSSpinLock` 被 Apple 废弃，而 `os_unfair_lock` 可以安全替代？**
    - 答：`OSSpinLock` 在等锁时忙等（Spin），若低优先级线程持锁期间被高优先级线程抢占 CPU，高优先级线程死循环空转不让出 CPU，导致低优先级线程永远得不到调度释放锁（**优先级反转死锁**）。`os_unfair_lock` 发生竞争时会陷入内核休眠并触发**优先级继承**（临时提升持锁线程优先级），彻底解决优先级反转。
34. **在使用 `os_unfair_lock` 时有哪些绝对不能犯的错误？**
    - 答：① `os_unfair_lock` 不可重入，**绝对不能在持锁期间调用同样会加锁的自身属性 getter/setter（如 `self.totalCost`）或触发外部回调/用户对象 `dealloc`**，否则立刻自死锁；② `os_unfair_lock` 是值类型结构体，绝对不能拷贝，必须固定存放在对象实例变量中并始终传 `&_lock` 地址。
35. **为什么必须做到“锁外析构”？不这么做会有什么线上风险？**
    - 答：① 业务对象的 `dealloc` 可能很耗时（递归释放大图、复杂树状模型、清理 KVO/文件句柄），在锁内释放会大幅拉长持锁时间引发严重锁竞争；② 更致命的是，若某个对象 `dealloc` 中反过来访问同一个缓存实例，在非递归锁（`os_unfair_lock`）内释放会直接**死锁崩溃**！
36. **在 `removeAllObjects` 和收到内存警告时，如何做到锁内耗时 $O(1)$ 且不卡主线程？**
    - 答：锁内直接用局部变量接管旧的 `map` 与 `list`，把 `self.map` 和 `self.list` 原子替换成全新的空容器并归零 `_totalCost`（锁内仅几条指针赋值，$O(1)$ 纳秒级完成，且保证任何对象析构前缓存结构已 100% 一致）；解锁后把旧容器 `dispatch_async` 到 `QOS_CLASS_UTILITY` 串行队列并在 `@autoreleasepool` 中迭代断链释放。
37. **为什么异步批量释放队列里还要包一层 `@autoreleasepool`？**
    - 答：后台 GCD 线程虽然最终会回收自动释放池，但在批量遍历清空成百上千个对象期间，若某个对象的 `dealloc` 内部产生了大量 autorelease 临时对象，显式包一层 `@autoreleasepool` 能确保清理结束后临时内存立刻回落，降低内存警告场景下被 Jetsam 杀掉的风险。
38. **为什么统计查询要返回不可变的 `SCCacheStatistics` 快照，而不是把 `hitCount`/`missCount` 等逐个暴露为属性？**
    - 答：逐个读取属性时，刚读完 `hitCount`、还没读 `missCount` 期间其他线程可能已完成多次查询，导致算出来的 `hitRate` 或 `totalCount`/`totalCost` 相互矛盾（状态撕裂）。在一次锁内抓取不可变快照能保证所有指标来自同一时间切片。
39. **并发测试和 Thread Sanitizer 全部 0 告警通过，能证明缓存 100% 没有线程安全 Bug 吗？**
    - 答：不能。并发压测与 TSan 都只能检查**本次运行实际走到的代码路径与线程交错时序**。线程安全必须建立在严格的静态锁纪律（所有可变共享状态由同一锁保护、锁外无裸写、不持锁调外部代码）之上，TSan 是强有力的动态验证手段而非数学完备证明。
40. **在本工程 `SCGradient` 接入 `SCMemoryCache` 时，为什么说它是最真实的并发验收场景？**
    - 答：`SCGradient` 的 `extractAmbientColorFromImage:cacheKey:completion:` 在主线程高频读缓存，未命中时派发到 `QOS_CLASS_USER_INITIATED` 全局并发队列做 24×24 像素采样，采样完直接在后台线程写回缓存，天然存在多页面主线程读 + 多封面后台并发写，并且这次接入顺带补齐了在设置页清空图片缓存时联动 `[SCGradient clearColorCache]` 的能力。
41. **为什么 `SCLyricsProvider` 接入 `SCMemoryCache` 后要增加 30 分钟 `defaultTTL`？**
    - 答：原 `NSCache` 没有 TTL，一旦某首歌解析了不完整或旧版歌词，只要未被内存回收，整个 App 会话期间都不会刷新；增加 30 分钟相对 TTL 既能在听歌周期内保持高命中率，又能让服务端修正或补录的逐字/翻译歌词在合理窗口内生效。
42. **Task 16 的内存缓存如何平滑衔接到 Task 17 的自研磁盘缓存？**
    - 答：Task 16 保持微秒级同步 API，业务 Key 规范化为带命名空间的不可变字符串，元数据（`cost`、相对 TTL、绝对截止时间）与 `SCCacheStatistics` 统计维度均与 L2 磁盘缓存对齐；Task 17 新增 `SCDiskCache`（异步磁盘 I/O）与上层组合门面 `SCDataCache`（先同步查 L1，未命中再异步查 L2 并回填 L1），同时禁止将短期签名音频 URL 落盘。

---

## 可直接用于简历的技术亮点（仅基于真实实现与实测证据）

- **自研线程安全泛型 LRU 内存缓存组件（`SCMemoryCache`）**：基于 `NSMutableDictionary` + 带虚拟头尾哨兵节点的双向链表（`SCLinkedList` / `SCLinkedNode`）实现平均 $O(1)$ 读写、更新、删除与单节点淘汰；采用正向 `strong` + 反向 `weak` 破除循环引用，并在清空与析构阶段通过迭代断链彻底规避深链表递归 `dealloc` 栈溢出。
- **严谨边界与防溢出设计**：支持 `countLimit` + `costLimit` 双重硬上限；通过 `allowedCost = costLimit - incomingCost` 前置留白数学消除 `NSUInteger` 加法上溢，并拦截单对象超限写入与旧值失效以防热数据被清空；基于 `CLOCK_MONOTONIC_RAW` 单调时钟实现免疫系统时间篡改的相对 TTL、面向音频 CDN 的 `expirationDate` 安全余量折算、惰性删除与后台 GCD Timer 主动清理。
- **高并发隔离与主线程防卡顿优化**：基于严格 LRU“读即写”的特性选型 `os_unfair_lock`（无忙等且支持优先级继承）统一隔离容器与统计状态；通过锁内 $O(1)$ 原子容器交换 + 锁外/后台 `QOS_CLASS_UTILITY` `@autoreleasepool` 释放，规避主线程集中 `dealloc` 卡顿及对象析构重入死锁。
- **工程落地与质量验证**：平稳替换 Spotify 工程中歌词文档（`SCLyricsProvider`）、封面环境色（`SCGradient`）与播放资源元数据（`SCPlaybackResourceProvider`）3 处 `NSCache` 实现；编写 15 项 XCTest 单元/边界/重入/并发压测并通过 Clang Thread Sanitizer（`-fsanitize=thread`）零数据竞争验证，全工程 181 项自动化回归用例及 Simulator Debug / iPhoneOS Release 未签名构建全部通过。
