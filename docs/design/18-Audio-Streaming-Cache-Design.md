# Task 18 · 从一次 Seek 理解音频分段缓存

2026-12-15 已接入渐进式音频分片缓存。另见 [源码导读与复盘](../learning/18-Audio-Streaming-Cache.md) 和 [40 道面试题](../learning/18-Audio-Cache-Interview.md)。

## 1. 先读现有代码

| 断点 | 观察内容 | 实际接入点 |
|---|---|---|
| [SCPlaybackManager · fetchResource](../../Spotify/Player/Services/SCPlaybackManager.m#L946) | 核对曲目、请求音质、resourceGeneration 和当前状态 | 保留现有资源解析与授权路径，先取得本次播放资源 |
| [SCPlaybackResource](../../Spotify/Common/Services/SCPlaybackResource.h#L21) | requestedQuality、actualQuality、access、format、trialStart、reuseUntil | 区分用户选择、实际返回内容和当前可播放范围 |
| [SCPlaybackManager · SCPrepareItem](../../Spotify/Player/Services/SCPlaybackManager.m#L889) | 优先传完整播放资源、恢复位置与会话号 | 新增可选的资源准备入口，保留现有引擎和测试替身可用的 URL 入口 |
| [SCAVPlayerAudioEngine · prepareURL](../../Spotify/Player/Services/SCAVPlayerAudioEngine.m#L171) | 先 stop，再创建 asset 和 item | 在构建 item 之前选择系统直连或自定义加载，强持有本次加载器 |
| [引擎 Seek](../../Spotify/Player/Services/SCAVPlayerAudioEngine.m#L95) | mediaOffset、seekGeneration 和目标时间 | 保留时间定位，让 AVFoundation 决定需要哪些字节 |
| [引擎 stop](../../Spotify/Player/Services/SCAVPlayerAudioEngine.m#L136) | 清理观察者、Seek 和旧 item | 同时使加载会话失效，移除请求，取消无人使用的下载 |

**为什么要补充资源准备入口？** 仅凭 URL 无法可靠判断曲目、实际音质和试听权限。签名会改变，同一曲目也可能返回不同编码。引擎需要一份不可变的本次资源描述，不能从 URL 猜测这些字段。

## 2. 三个容易混淆的量

| 量 | 单位 | 谁负责 | 能回答什么 |
|---|---|---|---|
| 播放进度 | 秒 | AVPlayer、播放引擎 | 用户听到了哪里 |
| 连续缓冲 | 时间区间 | AVPlayerItem.loadedTimeRanges | 从当前位置往后连续加载到哪里 |
| 磁盘覆盖 | 字节区间 | SCAudioSegmentStore | 哪些内容经过验证且仍可从磁盘取回 |

[现有缓冲统计](../../Spotify/Player/Services/SCAVPlayerAudioEngine.m#L284)只合并与当前位置相接的时间区间。即使歌曲末尾已有缓存，中间的缺口仍会导致播放等待。不要用缓存总字节占比替换播放器缓冲进度。

## 3. 一次加载请求的完整路径

```mermaid
sequenceDiagram
    participant P as AVFoundation
    participant L as SCAudioResourceLoader
    participant S as SCAudioSegmentStore
    participant N as SCAudioRangeDownloader
    P->>L: 请求内容信息或字节
    L->>S: 查询当前资源版本的覆盖范围
    S-->>L: 返回可读分片和缺口
    L-->>P: 交付从 currentOffset 开始的连续前缀
    L->>N: 请求缺失区间
    N-->>L: 返回已校验的响应数据
    L-->>P: 继续按顺序交付
    L->>S: 异步提交完整且合规的分片
    L-->>P: 全部满足后 finishLoading
```

- 对允许缓存的渐进式资源，使用只含本次会话标识的自定义地址，例如 `scaudio://asset/<uuid>`。真实 HTTPS URL 留在内存。先设置代理和串行回调队列，再创建 AVPlayerItem。
- 单次请求可能只要内容信息、只要数据，或同时需要两者。分别检查两个可选对象。内容类型由 MIME 转为 UTI，总长度取完整资源长度。不要预设第一次一定请求多少字节。
- 接受请求后保存上下文。加载中可以多次调用 `respondWithData:`，每次以最新 currentOffset 为准。成功、失败、取消互斥。系统已经取消的请求只做清理，迟到的数据不能再交付。
- 下载与磁盘读取可以并行。请求状态、交付顺序和终态由加载器串行队列管理。主线程只协调播放器，磁盘队列只管理文件与索引。

参阅 Apple 的 [资源加载代理](https://developer.apple.com/documentation/avfoundation/avassetresourceloaderdelegate) 和 [增量返回数据](https://developer.apple.com/documentation/avfoundation/avassetresourceloadingdatarequest/respond%28with%3A%29)。

## 4. 用纸笔模拟一次跨分片请求

假设分片大小 256 KiB，当前资源至少有三个完整分片。第 0、2 片已缓存，第 1 片缺失。播放器请求 [192, 576) KiB。这里的偏移来自播放器，数字仅用于教学。

| 顺序 | 交付区间 KiB | 来源 | 交付后 currentOffset |
|---|---|---|---|
| 1 | [192, 256) | 第 0 片末尾 64 KiB | 256 KiB |
| 2 | [256, 512) | 网络取回第 1 片，共 256 KiB | 512 KiB |
| 3 | [512, 576) | 第 2 片开头 64 KiB | 576 KiB |

实际交付 384 KiB，本地贡献 128 KiB。中间一段对应 HTTP 头 `Range: bytes=262144-524287`。即使第 2 片先读完，也要等第 1 片补齐。可以逐块交付第 1 片，无需等待写盘。

内部区间统一采用 64 位左闭右开形式。非空区间 [start, end) 的首片编号为 start / 分片大小，末片编号为 (end - 1) / 分片大小，均使用整数除法。先检查负数、空区间、加法溢出和文件末尾。请求直到末尾时，由可信总长或有效的结束信号决定终点。

## 5. 服务端响应如何决定缓存能否复用

| 结果 | 处理方案 |
|---|---|
| 206 | 校验 Content-Range 的起止、总长和本次资源版本。按实际收到的字节累计，截断响应不能标记为完整分片。 |
| 200 | 可能忽略 Range，也可能因 If-Range 验证失败返回完整资源。不可把响应起点视为请求偏移。停止混用旧片，必要时重建直连 item。 |
| 416 | 本地已知 EOF 直接完成。服务端 416 视为范围不可用，允许一次系统直连。 |
| 401、403 | 交回现有资源刷新与权限判断流程。禁止凭旧缓存继续播放失去权限的内容。 |
| 网络中断或磁盘满 | 不发布不完整分片。可用的网络数据仍可继续交付；无法满足请求时报告错误。 |

跨会话复用需要稳定来源、曲目、实际音质、格式、访问范围和可信的版本证据。强 ETag 可配合 If-Range 验证。缺少强 ETag 或可靠的资源长度时，首版回退系统直连。临时 URL 的 reuseUntil 只限制地址复用，不能证明内容相同或授予离线权限。参阅 [RFC 9110 的 If-Range](https://www.rfc-editor.org/rfc/rfc9110.html#section-13.1.5) 与 [Range 语义](https://www.rfc-editor.org/rfc/rfc9110.html#section-14)。

## 6. 与 Task 17 的边界

- **复用** [SCDiskCache](../../Spotify/Core/Cache/Disk/SCDiskCache.h) 的后台读写、版本化发布、容量限制和恢复。音频使用独立目录和配额。分片大小为 256 KiB，容量 128 MiB、TTL 24 小时，后续按首播、Seek 延迟和流量实测调整。
- **新增** SCAudioRangeSet 计算覆盖及缺口，SCAudioSegmentStore 将区间映射到分片，SCAudioRangeDownloader 校验 HTTP，SCAudioLoadingSession 追踪单个请求，SCAudioResourceLoader 管理当前资源。
- **防止两份真相** 首版以成功提交且仍可读取的分片为准。不持久化第二份区间清单。若被 LRU 淘汰，读不到就重新计算缺口。若只下载了分片的一部分，可满足当前请求，但不把整片标为已缓存。
- **性能风险** 现有磁盘层每次写后会做容量聚合，读命中会更新访问时间。长音频需先量化 SQLite 写放大和队列等待，不能直接沿用歌词条数和 TTL。
- **适用范围** 先验证允许缓存的渐进式音频。试听、授权不明确、HLS、DRM 和不支持范围读取的资源沿用原路径。保留已有试听限制和歌词时间映射。正式离线下载另行设计。

## 7. Seek、切歌与验收

同一首歌的连续 Seek 可能产生多个资源请求。引擎的 seekGeneration 保护时间定位回调，Manager 的 resourceGeneration 保护资源解析及引擎事件。加载器仍须按 AVFoundation 的请求身份独立取消，不能把每次 Seek 等同于销毁整个资源。切歌或 stop 才整体失效旧会话。

| 验收场景 | 可观察结果 |
|---|---|
| 冷播、重播 | 记录首个可播放时刻、请求区间、有效本地字节和网络字节，重播命中已验证分片 |
| 跨片、乱序、尾片 | 交付结果逐字节等于同一原文件切片，无重复、无空洞、无越界 |
| 连续拖动、切歌、停止 | 取消后无回调写入旧请求，无重复完成，无旧会话污染 |
| 服务器忽略 Range、版本变化、响应截断 | 不拼错数据，不发布残片，回退有上限 |
| 试听、权限过期、资源更新 | 保留原权限和时间边界，旧版本不能混入新资源 |
| 清理或淘汰与读取并发 | 已取得的不可变数据可完成交付，后续读不到的部分重新请求 |

**边界练习**　把请求改为 [256, 512) KiB。它只覆盖第 1 片。若用 end / 分片大小作为末片编号，会错误地多取第 2 片。Task 18.2 从这个边界开始测试字节区间模型。
