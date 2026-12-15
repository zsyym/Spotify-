# SpotifyClone 开发路线图

## 0. 设计冻结与合规（1 周）

- 确定音乐数据、播放 URL、封面和歌词的合法来源；
- 固定 iOS 最低版本、Objective-C 编译设置、CocoaPods 和环境配置；
- 定义 `SCTrack`、`SCAlbum`、`SCArtist`、`SCPlaylist`、`SCUser`、`SCPlaybackSnapshot`；
- 建立 API 错误码、鉴权和日志脱敏规范。

验收：能用本地 mock JSON 展示模型；没有业务页面代码中的硬编码网络字典。

## 1. 客户端骨架与设计系统（1–2 周）

- 完成 Application/Base/Core/Shared/Modules 目录；
- 实现 `SCAppRouter`、TabBar、主题、空状态、加载态、通用 Cell；
- 用代码完成 Home、Search、Library、Profile 空壳；
- 建立 fake Service 和 UI 测试启动流程。

验收：无 Storyboard；四个 Tab 可以导航；主题和组件可复用。

## 2. 播放器 P0（2–3 周）

- `SCPlayerEngine` 接入 AVPlayer；
- `SCPlaybackQueueManager` 完成队列、循环、随机、边界测试；
- `SCMusicPlayerManager` 统一播放门面；
- Mini Player、全屏页、进度拖动、歌词、Now Playing、音频中断；
- 暂不实现 Range 缓存，先确保播放状态可靠。

验收：从 Home、Search、Playlist 任意入口播放，Mini Player 和全屏页始终同步；后台和锁屏可暂停/继续。

## 3. 网络、音乐库和歌单（2–3 周）

- NSURLSession client、认证拦截器、请求取消和错误映射；
- WCDB 表、迁移和 Repository；
- Home/Search/Library/Playlist 的真实 Service；
- 收藏、最近播放、创建歌单、歌曲排序；
- 搜索建议和结果必须以真实接口或明确 mock 实现，避免 NLSpotify 当前“只打印搜索文本”的缺口。

验收：断网可查看本地库；网络恢复后队列和收藏状态一致。

## 4. 缓存、下载和统计 P1（2 周）

- `SCCacheResourceLoader` Range 请求、区间合并、断点续传；
- 下载队列和状态恢复；
- 播放时长事件、批量上传和本地统计；
- 缓存容量限制和 LRU 清理。

验收：杀进程后下载任务/缓存元数据可恢复；缓存文件不会被半成品误认为完整音频。

## 5. 一起听 P0/P1（3–4 周）

- 服务端 HTTP 房间 API、WebSocket gateway、Redis 房间快照；
- 客户端 `SCWebSocketClient` 心跳/重连/去重；
- 房主控制、成员列表、邀请码、房主转让、关闭房间；
- 服务器权威播放快照、时间 offset、误差校准；
- 集成测试：乱序、重复、断线、房主掉线。

验收：两台设备在可测网络下能复现实例；日志能显示版本、RTT、校准误差和重连次数。

## 6. 协作歌单与服务端扩展（2–3 周）

- playlist version、操作日志、幂等键、冲突响应；
- 添加/删除/移动歌曲实时广播；
- MySQL 事务、Redis Pub/Sub、MQ 统计；
- k6/自定义脚本压测 WebSocket 连接和房间广播。

验收：并发修改不丢操作；压测报告只记录实测连接数、广播延迟、错误率和资源使用。

## 7. 智能播放与发布质量（持续）

- 先做本地智能随机和相似标签过滤；
- 再接后端召回/排序和周报；
- 补充崩溃监控、网络指标、播放器状态日志脱敏、隐私和版权审查；
- TestFlight 前完成冷启动、后台、弱网、低磁盘和内存压力测试。

## 8. P0/P1/P2 优先级

| 等级 | 内容 | 难度 | 简历价值 | Objective-C 适配 |
|---|---|---:|---:|---|
| P0 | 播放器、队列、Mini/全屏、基础库、歌单、基础一起听 | 中 | 高 | 很适合 |
| P1 | Range 缓存、下载恢复、时间校准、协作歌单版本控制 | 高 | 很高 | 适合，但需严谨测试 |
| P2 | 智能推荐、房间聊天、热点治理、跨设备、周报平台化 | 很高 | 高 | 可做，但依赖服务端和数据量 |

任何性能指标必须来自压测和线上监控，不能用架构设计文档代替测试结果。

## Phase 7.1 · 专辑与歌手详情（2026-11-24）

- 已接通首页最近播放专辑、搜索结果与音乐库的详情入口。专辑可进入歌手，歌手可进入发行作品和相关歌手。
- 专辑曲序、歌手热门歌曲、收藏及关注复用本地音乐目录、播放器和音乐库。已完成 iPhone 17 Pro 模拟器联动检查，视觉效果待人工验收。详见[实测记录与截图](docs/qa/Phase-7.1.md)。
- Phase 7.2 规划统一歌曲、专辑、歌单和歌手的更多操作 Sheet。
- 后续前端待办包括搜索历史、真实播放历史、个人主页、歌单与文件夹创建、歌词和播客。真实音乐目录、音频播放与下载分别接入对应的数据、播放器和缓存层。

## 前端阶段顺序更新（2026-11-24）

| 阶段 | 状态 | 范围 |
|---|---|---|
| 7.2 | Deferred | 统一操作菜单、歌单创建与编辑、资料库管理 |
| 7.3 | 待开发 | 首页筛选、播放历史、搜索历史 |
| 7.4A | 已开发，待人工 UI 验收 | Home / Library 共用侧栏与主容器，见[验收记录](docs/qa/Phase-7.4A.md) |
| 7.4B | 已开发，待人工 UI 验收 | 会话内个人主页与资料编辑，见[实测记录与截图](docs/qa/Phase-7.4B.md) |
| 7.4C | 已开发，待人工 UI 验收 | 设置与隐私、会话内选项、设备存储与许可证，见[验收记录](docs/qa/Phase-7.4C.md) |
| 7.4D | 待确认后开发 | 游客入口、退出与账号流程 |
| 7.5 | 已开发，待人工 UI 验收 | 原创本地歌词、翻译、同步模拟进度与手动浏览，见[验收记录](docs/qa/Phase-7.5.md) |

## 真实音乐业务 · Learning Driven Development

2026-11-25 完成 Phase 0 的九个匿名 GET 调研。[接口与真实样本](docs/api/NeteaseCloudMusicAPI.md)

自 2026-11-26 起逐项在项目内实现，每阶段完成构建、必要测试、技术学习记录及路线图更新，等待确认后进入下一项。

| Music Phase 1 | 阶段结果与验收范围 |
|---|---|
| Task 1–3 · NetworkClient、通用 GET、公共推荐 Service | 已复核匿名 Manager 配置、取消入口、错误传递及接口契约。首次实际首页联网随首页接入验收。 |
| Task 4 · YYModel 推荐歌单映射 | 已实现。Spotify 模拟器构建和离线真实样本回归通过。[源码解析与自测](docs/learning/03-YYModel.md) |
| Task 5 · 真实 Home Provider | 已实现。共享分区组装、推荐空结果与错误、取消及迟到回调通过离线验证，Spotify 模拟器构建通过。[技术复盘](docs/learning/04-HomeProvider.md) |
| Task 6 · 真实首页接入与联网验收 | 已通过。模拟器正式首页返回六条推荐、六张封面，详情入口保留模型身份。[验收与学习文档](docs/learning/05-HomeRemoteIntegration.md) |
| Task 7 · 歌单详情与歌曲列表 | 待确认，根据远端歌单 ID 请求真实详情与歌曲列表。 |
| Task 7.5 · 网易云音乐 API 本地部署与多环境配置 | 已实施：独立 Enhanced 服务、本地/远程 xcconfig、Debug 局部 ATS、双环境编译、本地模拟器推荐与详情/列表验收；依赖审计及真机边界见[验收报告](docs/qa/Task-7.5-LocalAPI.md)和[技术学习](docs/learning/06-LocalAPI-MultiEnvironment.md)。 |
| Task 8 · 真实音乐搜索 | 四类搜索、会话防抖与分页、历史、模拟器联网与可控竞态验收通过。[实战复盘](docs/learning/08-Real-Search-System.md) |

后续按歌单详情、歌曲搜索与竞态、播放 URL、AVPlayer 与队列、歌词与系统播放集成、缓存、并发优化、收藏与最近播放的依赖顺序推进。

本次 Task 7.5 属于真实音乐业务路线；上方历史 UI 阶段 7.5 歌词记录保留。Task 7 表中原有状态未用本次基础设施验收替代完整任务验收。

Task 7.5 真机调试补充：已实现 SDK 条件地址、忽略的 Local.xcconfig、单 IP ATS 例外及 Debug 脱敏日志；Simulator Debug、iPhoneOS Debug/Release 未签名构建通过。2026-11-27 开发者确认已在实体 iPhone 成功运行，本轮另核实 Local.xcconfig 被忽略且未跟踪。本轮模拟器运行日志确认回环 API HTTP 200，详情 UI 未重复完成验收。见[真机技术复盘与面试题](docs/learning/07-iPhone-API-Environment.md)。Task 8 的设备验收与上一阶段真机结果分别记录。

| 播放阶段 | 实现与验收 |
|---|---|
| Task 9 · 播放资源解析 | 已复核资源权限、音质、URL 复用期限、请求代数及 Task 9 的可控测试。 |
| Task 10 · AVPlayer 前台音频引擎 | 已接入正式播放器，完成真实媒体时间、模拟器端到端和未签名真机构建验证；实体设备出声及弱网听感待验收。[实现、测试和 28 道面试题](docs/learning/10-AVPlayer-Audio-Engine.md) |
| Task 11 · 全局播放状态机 | 已实现。21 条表驱动转换用例、Manager 竞态与重入测试、模拟器真实播放回归通过；iPhoneOS Debug/Release 构建通过，实体机听感待验。[状态转换表、验收与面试复盘](docs/learning/11-Playback-State-Machine.md) |
| Task 11.5 · 封面图片迁移 | SDWebImage 5.21.7、按尺寸降采样、独立缓存与存储统计已接入。模拟器缓存和播放链路通过，远端首页推荐接口超时，真机视觉与性能待验。[实现、测试与面试复盘](docs/learning/11.5-SDWebImage-Architecture.md) |
| Task 12 · 播放队列管理 | 2026-12-02 已开发并完成本地自动化验证：独立 UUID 条目队列、Fisher-Yates 周期、随机×循环组合、历史/优先 FIFO、编辑、JSON 保存与暂停恢复。52 项 XCTest、原 Music 回归、UIKit 编辑检查、SDWebImage cold/warm、本地 WAV AVPlayer 通过；模拟器 Debug 与 iPhoneOS Release 未签名构建通过。远端音频前置校验失败且本地 API 探测超时，实体机与完整手势/联网入口待验；未自动跳过坏歌，历史前进分支期间暂禁拖动。详见[开发验收报告](docs/qa/Task-12-Playback-Queue.md)及[算法学习、15 图与 35 题](docs/learning/12-Playback-Queue-and-Shuffle-Algorithm.md)。 |
| Task 12.5 · 全项目真实数据接入与 Mock 清理 | 2026-12-02 已完成代码及本地自动化验证：首页多接口、四类搜索/热搜建议、真实专辑/歌手/歌单、真实本地收藏历史、歌词与中性封面；Mock目录/LRC隔离到Tests。35项真实数据、52项队列、3项歌词XCTest及原Music、模拟器在线UIKit/真实AVPlayer、封面冷暖缓存通过；Simulator Debug/iPhoneOS Release未签名构建通过。实体机、手势与视觉待验；旧无类型收藏保留但不盲目迁移。未开发Task13，未自动提交/push。见[中文开发报告](docs/qa/Task-12.5-Real-Data-Integration.md)、[实测证据](docs/qa/Task-12.5-Validation.txt)和[架构图与24题](docs/learning/12.5-Real-Data-Integration.md)。 |
| Task 13 · 全局播放器联动与界面状态同步 | 2026-12-06 已实现：快照订阅与差异、真实缓冲与seek交互、多页面/队列模式同步、共享封面与百分比交互关闭。新增20项同步及原35/52/3项XCTest、UIKit、在线API/真实音频、Simulator Debug和iPhoneOS Release未签名构建通过；实际跨Tab、暂停/seek、正常打开关闭通过。完整下滑手势矩阵、真机与Memory Graph待验。见[开发报告](docs/qa/Task-13-Global-Player-Synchronization.md)、[验证记录](docs/qa/Task-13-Validation.txt)、[17图与40题](docs/learning/13-Global-Player-Synchronization.md)。未开发Task14/15，未提交或push。 |
| Task 14 · 高性能动态歌词系统 | 2026-12-06 已实现并完成自动化验证：真实LRC/YRC、不可变毫秒文档、上界二分/游标、翻译与罗马音匹配、真实词级TextKit高亮、媒体与试听时间映射、手动/自动滚动和Seek、取消/会话/解析身份校验及有限NSCache复用。28项歌词算法+18项同步竞态、原55项真实数据/Task13和52项队列XCTest通过；UIKit1000次更新无reload、20次歌词页释放、真实YRC/AVPlayer Seek、Simulator Debug/iPhoneOS Release未签名构建通过。真机、完整手势/无障碍、真实非零试听起点和Memory Graph待验；重叠YRC/RTL保守降级。见[35项开发报告](docs/qa/Task-14-High-Performance-Lyrics-System.md)、[实测证据](docs/qa/Task-14-Validation.txt)、[18图与45题](docs/learning/14-High-Performance-Lyrics-System.md)。未开发Task15，未提交或push。 |
| Task 15 · 后台播放、锁屏控制与原生灵动岛适配 | 2026-12-06 已接入后台audio、Playback会话复用、Now Playing/8种远程命令、原生AirPlay选择、中断/路由/媒体服务重置、后台UI门控与断点音质。新增13项系统XCTest及原同步/数据/队列/歌词回归，模拟器MediaPlayer探针和Debug/真机Release未签名构建；实际输出见[验证记录](docs/qa/Task-15-Validation.txt)。原生灵动岛、电话、锁屏后台播放、蓝牙/AirPods及AirPlay全部待真机硬件验收。见[35项报告](docs/qa/Task-15-Background-Playback-and-Dynamic-Island.md)、[14图与45题](docs/learning/15-Background-Playback-and-Dynamic-Island.md)。未开发Task16，未自动提交/push。 |
| Task 16 · 自研线程安全 LRU 内存缓存 | 2026-12-10 已实现 `Spotify/Core/Cache/Memory/` 完整组件（`SCLinkedNode`、`SCLinkedList`、`SCMemoryCacheConfiguration`、`SCCacheStatistics`、`SCMemoryCache`）：哈希表+哨兵双向链表严格 LRU、正向 strong/反向 weak 与迭代断链、`countLimit`+`costLimit` 双上限防溢出与单对象超限保护、`CLOCK_MONOTONIC_RAW` 单调时钟相对 TTL 与 CDN 绝对截止时间、可注入时钟、惰性+主动/GCD Timer 清理、`os_unfair_lock` 统一隔离、内存警告 $O(1)$ 原子交换与锁外/后台 `@autoreleasepool` 释放、不可变统计快照；已接入 `SCLyricsProvider`（32条/4MB/30min）、`SCGradient`（120条并发+设置页联动清理）与 `SCPlaybackResourceProvider`（32条/CDN `reuseUntil-5s`），保持 `SDWebImage` 图片缓存与 `AVPlayer` 系统缓冲不变。新增 15 项 XCTest 及 Clang Thread Sanitizer（`-fsanitize=thread`）8 线程压测 0 告警通过，原 Music/28 项歌词算法/18 项歌词竞态/52 项队列/68 项系统与真实数据回归、Simulator Debug 及 iPhoneOS Release 未签名构建全部通过；真实设备长时内存警告与线上命中率留待真机与 Task 20 实测。见[架构设计](docs/design/16-Memory-Cache-Design.md)及[学习记录与42道面试题](docs/learning/16-LRU-Memory-Cache.md)。未开发Task17，未自动提交/push。 |
| Task 17 · 磁盘与多级缓存 | 2026-12-15 完成 17.1–17.10。SQLite WAL + 20 KiB 混合存储、文件版本化与崩溃恢复、LRU/TTL、分层回填、歌词白名单 JSON 和设置页统计清理。29 项缓存、21 项歌词集成、8 线程 TSan、模拟器 Debug 与 iPhoneOS Release 未签名构建通过。[设计](docs/design/17-Disk-Cache-Design.md) · [源码导读与验证](docs/learning/17-Disk-Cache-and-Storage.md) · [44 道面试题](docs/learning/17-Disk-Cache-Interview.md) |
| Task 18 · 音频分段流式缓存 | 2026-12-15 完成 AVAssetResourceLoader 接入、HTTP Range / If-Range 校验、256 KiB 分片、取消与 Seek、独立配额及设置页。10 项音频专项测试连续三轮通过。合成 WAV 验证跨片字节、复用和版本失效，真实试听验证直连。模拟器 Debug、iPhoneOS Release 未签名构建通过。[设计](docs/design/18-Audio-Streaming-Cache-Design.md) · [源码导读和测试](docs/learning/18-Audio-Streaming-Cache.md) · [40 道面试题](docs/learning/18-Audio-Cache-Interview.md) |

| 后续编号 | 缓存与性能工作的范围 |
|---|---|
| Task 19 | 业务网络与音频请求合并、并发限流、调度和预加载。 |
| Task 20 | 增加 SDWebImage 冷暖缓存命中、加载延迟、传输次数与滚动内存/帧时间的同条件测量。 |
