# Task 18 · 音频分段流式缓存源码导读

[架构与时序图](../design/18-Audio-Streaming-Cache-Design.md) · [40 道面试题与参考答案](18-Audio-Cache-Interview.md) · [完整测试源码](../../Tests/Audio/SCAudioCacheTests.m)

## 一、先理解播放时间和文件偏移

用户拖到第 17 秒，播放器要读取哪些字节？仅凭时长和文件大小无法精确回答。可变码率、音频帧边界与容器索引都会改变映射。项目继续向 AVPlayer 传递 CMTime，等系统发出具体的资源请求后，再处理字节区间。

| 数据 | 单位 | 负责对象 | 常见误判 |
|---|---|---|---|
| 当前播放位置 | 秒 | AVPlayer | 按文件大小等比例换算偏移 |
| 连续缓冲进度 | 秒 | AVPlayerItem.loadedTimeRanges | 将不连续区间的最远端当成可连续播放的终点 |
| 下载进度 | 字节 | NSURLSession | 把已收到的部分数据视为完整分片 |
| 持久化覆盖 | 分片 | SCAudioSegmentStore | 认为上一次写过就必然命中，忽略 TTL 和淘汰 |

## 二、源码阅读路线

按下表设置断点。第一遍只看同一首歌冷播与重播，第二遍切换 ETag、取消请求并拖动进度条。

| 阶段 | 源码及方法 | 观察点 |
|---|---|---|
| 18.1 资源准入 | [SCPlaybackManager.m](../../Spotify/Player/Services/SCPlaybackManager.m#L889) 的 SCPrepareItem | 是否支持 prepareResource，是否沿用旧引擎入口 |
| 18.2 区间 | [SCAudioByteRange.m](../../Spotify/Core/Cache/Audio/SCAudioByteRange.m) 的 rangeFrom:length: | int64_t 加法溢出、非空区间和 HTTP 右端点 |
| 18.3 合并 | 同文件的 addRange:、missingInRange: | 相邻区间合并、单次线性扫描求缺口。固定分片主路径只需定位当前片，不扫描整个集合 |
| 18.4 存储 | [SCAudioCache.m](../../Spotify/Core/Cache/Audio/SCAudioCache.m) 的 identityForResource:url:、storeData:identity:range:generation: | 准入、版本键、完整片写入与清理代次 |
| 18.5 下载 | [SCAudioRangeDownloader.m](../../Spotify/Core/Cache/Audio/SCAudioRangeDownloader.m) 的 validateResponse:transfer: | 206、区间起止、总长、强 ETag、内容编码、MIME、缓存指令 |
| 18.6 资源加载 | [SCAudioResourceLoader.m](../../Spotify/Core/Cache/Audio/SCAudioResourceLoader.m) 的 probeResource、begin: | 2 字节探测、内容信息、请求到末尾、EOF |
| 18.7 交付 | 同文件的 advance:、fetchJob:、deliverPrefix:job:、deliver:job:cached: | 同一分片合并在途任务，逐个消费者计算切片，从 currentOffset 交付 |
| 18.8 引擎 | [SCAVPlayerAudioEngine.m](../../Spotify/Player/Services/SCAVPlayerAudioEngine.m#L95) 的 seekTo:completion:、fail:、stop | 连续定位、暂停意图、一次性直连、会话释放 |
| 18.9 治理 | [存储视图](../../Spotify/Settings/Views/SCStorageUsageView.m) 和 [设置控制器](../../Spotify/Settings/ViewControllers/SCSettingsViewController.m) | Audio cache 显示分片数和有效字节，Clear cache 等待图片、歌词与音频清理 |
| 18.10 验收 | [SCAudioCacheTests.m](../../Tests/Audio/SCAudioCacheTests.m) | 先运行 testColdWarmAndNewVersion，再看跨片比对和失败分支 |

## 三、重点讲解

### 1. 从歌曲身份到分片键

同一首歌有三层身份。第一层把 API 来源、CDN 主机、端口、路径、曲目 ID、实际音质、格式和编码序列化后求 SHA-256。查询参数中的临时签名不进入磁盘键。第二层加入 UTI、资源总长和强 ETag，形成版本摘要。第三层把版本摘要和分片起止位置组成磁盘键。

例如请求更高音质，服务端实际返回标准音质，此时按实际内容区分。若 CDN 路径或版本改变，会保守地重新获取。旧片仍受配额和 TTL 管理，不会与新版本拼接。摘要只能稳定命名，不能验证本地内容是否发生等长损坏。

仅处理明确标为完整候选、实际音质已知、格式在支持列表内的 HTTPS 资源。试听、未知访问级别、过期地址及不适用格式跳过。每个新资源会话先验证服务器。没有强 ETag、返回重定向、不可缓存或响应不符合要求时，允许系统直连一次。401/403 单独通知 Manager，符合刷新条件时最多换一次资源。新会话仍需网络，因此不提供离线播放。上线需核实内容缓存许可。

### 2. 为什么第 0 片结束在 262144，Range 却写 262143？

分片大小 B = 262144 字节。内部使用 [start, end)，长度等于 end - start。HTTP 使用包含两端的写法。下面三条算式决定了跨分片逻辑。

```text
片起点 = floor(currentOffset / B) × B
实际片长 = min(B, 文件总长 - 片起点)
当次交付 = [currentOffset, 请求终点) ∩ [片起点, 片终点)
```

对 640044 字节测试文件，最后一片是 [524288, 640044)，共 115756 字节。若硬性要求最后一片也达到 256 KiB，尾片就会被永久判为损坏。

**练习答案**　已有 [0,100)、[150,250)、[300,400)，请求 [50,350)。本地可用 50 + 100 + 50 = 200 字节。缺口 [100,150) 和 [250,300) 共 100 字节。加入 [80,320) 后三个区间连接成 [0,400)。实际下载按固定片对齐，可能多取请求两端的数据。

### 3. 请求与分片任务是多对多关系

一个请求可以跨三个分片，两个请求也可能同时需要同一片。加载器给每个请求独立的 SCAudioLoadingSession，jobs 按片起点索引。每个会话只等待当前缺少的一片。后来者可加入同一个任务，交付时按各自的偏移截取。

例如 A 请求 [100,500)，B 请求 [300,700)。A 取消后先移除 A，仍有 B 就保留下载。最后一个消费者离开才取消网络任务。即使旧磁盘读取已经开始，回调也要对比任务对象身份，防止同一偏移上的新任务误收旧结果。

### 4. 什么时候可以播，什么时候可以写盘？

收到响应头时先确认范围与版本，随后把到达的连续前缀复制为不可变 NSData 交给播放器。结束请求的最后一次交付留到传输完成，避免提前报告成功。只有实际收到的长度等于目标片长且网络无错误才排队写盘。写盘失败不撤销已经成功交付的数据，下次按未命中处理。

每个请求从自己的 currentOffset 继续。若已交付 32 KiB，完整片返回时仍从 0 交付就会重复前 32 KiB。用 testCrossSegmentOrderingAndCancellation 对照原文件逐字节检查，可以捕获这种仅看“能否播放”难以发现的错位。

### 5. 四种失效分别解决什么问题？

| 标记 | 生命周期 | 解决的问题 |
|---|---|---|
| resourceGeneration | 播放资源尝试 | 切歌或刷新后的旧引擎事件 |
| seekGeneration | 同一个引擎的定位操作 | 第一次拖动晚于最后一次完成 |
| 分片任务对象身份 | 一次在途读取或下载 | 取消后同一偏移再次发起请求 |
| store.generation | 两次手动清理之间 | 清理前已发起的分片晚到重新落盘 |

缓存清理不终止播放。已经读到内存的 NSData 仍可安全交付，新请求可以重新生成缓存。128 MiB 是有效载荷上限，SQLite、WAL、临时文件和垃圾箱会额外占用空间。默认保存 24 小时，继承 Task 17 的 LRU、最低剩余空间检查和恢复机制。

### 6. 实际排查过的 Seek 问题

连续从 3 秒跳到 17 秒时，早期测试曾得到成功回调，但时间仍接近开头。增加等待后，时钟只自然前进约 2 秒。随后用暂停状态下的定位对照，确认该路径能到达 17 秒。工程版在缓存路径主动冻结播放，保留 wantsPlayback，定位完成后由 reconcile 读取最新意图。用户在等待期间点暂停就保持暂停。

测试分成两层。第一层验证 AVPlayer 暂停后精确定位。第二层调用真实 SCAVPlayerAudioEngine，在播放中连续 Seek，要求时钟越过 17.1 秒、速率大于 0，stop 后清除 item 和加载器。这里记录的是本机复现和处理方式，尚未证明所有系统版本都有相同表现。

## 四、验证步骤和实测记录

在仓库根目录运行。专项测试使用 macOS XCTest、真实 AVPlayer、内存生成的 WAV 和 NSURLProtocol 响应替身，不依赖第三方 CDN。

```bash
bash Tests/Audio/run-cache-tests.sh
bash Tests/Audio/run-tests.sh
bash Tests/Cache/run-tests.sh
```

真实播放冒烟测试需本地音乐 API 已在 127.0.0.1:3000 提供服务，执行 `bash Tests/Audio/run-tests.sh --network`。本次该入口返回 45 秒试听，验证了系统直连播放。它没有验证完整歌曲 CDN 的分片复用。

### 2026-12-15 本机数据

测试资源为 20 秒、16 kHz、单声道 PCM WAV，文件共 640044 字节。连续运行三轮，每轮 10 项全部通过。下表为三个样本的中位数，计时包含播放器准备和测试调度。

| 场景 | 播放时钟超过 20 ms 的耗时 | 暂停后连续 Seek 耗时 | 加载器接收正文 |
|---|---:|---:|---:|
| v1 初次加载 | 917.4 ms | 36.1 ms | 640046 B |
| v1 同版本重播 | 248.7 ms | 35.6 ms | 2 B |
| v2 版本变化 | 247.9 ms | 37.4 ms | 640046 B |

**如何解读**　初次接收量等于文件加 2 字节探测。重播省去了文件正文，版本变化后重新传输。v2 虽然重新取回整份数据，准备时间仍接近重播，因此不能把首轮与重播的时间差全部归功于缓存。播放器预热、同机响应替身和并行构建都可能影响时间。统计不含 TLS、HTTP 头或系统直连流量。缓存交付字节可能包含同一字节的重复读取，不能直接当作唯一覆盖率。

### 验收范围

- 10 项专项测试覆盖 64 位边界、区间集合、落盘及清理、HTTP 异常、冷暖与版本、严格字节比对、取消探测、访问隔离、引擎 Seek 和直连回退。异常样本包含 200、401、403、416、错位、弱 ETag、no-store、截断和版本变化。
- 原有缓存 29、歌词算法 28、歌词集成 21、队列 54、展示 55、系统 68、真实数据 35 项均通过。不同套件会重复包含部分用例。另通过音乐映射、本地音频与六组模拟器检查、Storage 音频行显示检查、模拟器 Debug 和 iPhoneOS Release 未签名构建。
- 尚需实机弱网、不同格式与 CDN 兼容性、多小时容量压力及耗电评估。HLS、DRM、正式离线下载和跨资源全局调度均不在当前实现内。

## 五、复习提纲

能手算区间边界，能画出探测、读盘、下载、交付、取消的时序，能解释强 ETag、权限和 TTL 的区别，最后用重播及换版本的网络字节证明实现是否正确。接着用 [40 道面试题](18-Audio-Cache-Interview.md) 自测。
