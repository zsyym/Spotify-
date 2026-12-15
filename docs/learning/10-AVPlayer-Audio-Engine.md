# Task 10 · 让媒体时钟驱动前台播放

## 起点和验收范围

Task 9 的资源接口、权限解析、短期 URL 缓存及请求代数已提交于 `819bb66`。Antigravity 的全局设计系统及 A–E 页面改动已提交于 `7800e9c`。检查发现原来的 `selectQueueIndex:` 在 URL 尚未返回时就将 playing 设为 YES，`advanceClock:` 根据系统 uptime 累加进度，导致没有音频也能走完一首歌。此阶段保留设计系统、队列索引、收藏、歌词和模块入口，把时间来源和播放结果替换为系统媒体引擎。

## 变更清单

| 位置 | 用途 |
|---|---|
| Spotify/Player/Services/SCAudioEngine.h、SCAVPlayerAudioEngine.h/.m | 新增命令协议、主线程事件、系统播放器适配器 |
| Spotify/Player/Services/SCPlaybackManager.h/.m | 注入引擎、协调用户意图、请求、有限刷新和队列 |
| Spotify/Player/Models/SCPlaybackSnapshot.h/.m | 发布实际播放、按钮意图、媒体时长和状态提示 |
| Spotify/Common/Services/SCPlaybackResource.h/.m | 允许按歌曲和请求音质使缓存失效 |
| Spotify/Player/Views/SCMiniPlayerView.m、SCPlayerView.m、SCPlayerControlsView.m、SCScrubberView.m | 状态和进度绑定，拖动结束提交 Seek |
| Spotify/Player/Lyrics/Views/SCLyricsView.m | 歌词播放按钮与共享意图一致 |
| Spotify/Playlist/Views/SCPlaylistHeaderView.m、Spotify/Settings/Models/SCSettingsItem.m | 修正播放按钮的动画目标，更新“音频模拟播放”旧说明 |
| Spotify/Spotify.xcodeproj/project.pbxproj | 源文件加入现有 Spotify target |
| Tests/Music/SCResourceTests.m、run-tests.sh | Mock 引擎、资源服务及管理器回归 |
| Tests/Audio/SCAudioChecks.m、run-tests.sh | 真实 AVPlayer 时钟、本地媒体和可选单曲联网验收 |
| SpotifyClone_Development_Roadmap.md | 登记阶段验收及下一阶段边界 |

## 架构与对象所有权

~~~mermaid
flowchart LR
    Home[首页 / 搜索 / 歌单] --> M[SCPlaybackManager]
    M --> R[SCPlaybackResourceProvider]
    R --> S[SCNeteaseMusicService]
    R --> C[按 ID 和音质缓存资源]
    M --> E[id of SCAudioEngine]
    E --> A[SCAVPlayerAudioEngine]
    E --> T[测试中的 SCMockAudioEngine]
    A -.主线程 delegate.-> M
    M --> Snap[SCPlaybackSnapshot]
    Snap --> UI[MiniPlayer / Player / 歌词 / 列表]
~~~

~~~mermaid
flowchart LR
    Manager -->|strong| Engine
    Engine -->|strong| Player[AVPlayer]
    Engine -->|strong| Item[当前 AVPlayerItem]
    Player -->|currentItem| Item
    Item --> Asset[AVURLAsset]
    Asset --> URL[授权媒体 URL]
    Engine -.weak delegate.-> Manager
~~~

`SCPlaybackManager.sharedManager` 是业务入口。资源 Provider 通过 completion 交回资源，Manager 再驱动 Engine。Engine 只接触 URL、时间、授权窗口和 session。VC 关闭不会销毁 Manager。独立的测试对象可以同时注入可控的 Provider 和 Engine，无须修改单例。

## 资源加载时序

~~~mermaid
sequenceDiagram
    participant U as 用户
    participant M as Manager
    participant R as ResourceProvider
    participant E as Engine
    participant P as AVPlayer
    U->>M: 选中队列位置
    M->>E: stop 旧 session
    M->>R: 获取合法资源
    R-->>M: resource 或 error
    M->>M: 校验 generation、歌曲、音质
    M->>E: prepareURL + 授权窗口 + 恢复位置
    E->>P: replaceCurrentItemWithPlayerItem
    M->>E: 按当前意图 play
    P-->>E: KVO ready / waiting / playing
    E-->>M: 状态、实际时间和时长
    M-->>U: 发布快照，刷新已有视图
~~~

请求返回地址仅完成了资源解析。引擎将明文媒体 URL 的 scheme 升级为 HTTPS，保留主机、路径和签名查询；系统继续校验证书。一次真正在模拟器遇到的错误是 NSURLErrorDomain -1022。桌面媒体测试能够推进也不能代替 App 的 ATS 验收。Provider 仍按原 xcconfig 访问本地 API。加载失败时保留错误链，界面只显示安全的短提示。

## 核心实现

### 状态和控制

~~~mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Preparing: prepare
    Preparing --> Ready: item.status ready
    Preparing --> Failed: 加载错误
    Ready --> Paused: 暂停意图
    Ready --> Playing: timeControlStatus playing
    Ready --> Buffering: 等待
    Playing --> Buffering: 等待恢复
    Buffering --> Playing: 系统恢复
    Playing --> Paused: pause
    Buffering --> Paused: pause
    Paused --> Playing: play 且时钟运行
    Playing --> Ended: 自然结束通知
    Playing --> Failed: 播放失败通知
    Ended --> Idle: stop
    Failed --> Idle: stop
~~~

~~~mermaid
flowchart TD
    Tap[点击播放键] --> Intent[切换 Manager.wantsPlayback]
    Intent -->|暂停| Pause[engine.pause / 保留 Item]
    Intent -->|播放且仍在获取 URL| Wait[保存意图等待回调]
    Intent -->|播放且有 Item| Reconcile[reconcile]
    Wait --> Reconcile
    Reconcile -->|准备好且期望播放| Activate[激活音频会话并 play]
    Reconcile -->|最新意图为暂停| Keep[保持暂停]
~~~

`requestResource:` 在停旧引擎前递增 generation。资源回调进入主队列后，需要与当前 generation、音质和队列歌曲一致才接纳。`prepareURL:trialStart:durationLimit:startTime:session:` 创建 AVURLAsset 和 Item，将 Item 交给 Player 后异步读取 Item 的 status。没有在主线程同步读取远端 asset 的 duration 或 tracks。引擎的 `started` 记录当前播放命令是否已经送给 AVPlayer，避免每个 KVO 回调都调用 play。业务的 wantsPlayback 允许用户在加载阶段取消自动播放。实际 playing 继续用于列表的正在播放指示与封面动画。

~~~objc
self.timeObserver = [self.player addPeriodicTimeObserverForInterval:CMTimeMake(1, 4)
                                                            queue:dispatch_get_main_queue()
                                                       usingBlock:…];
~~~

上例节选自 SCAVPlayerAudioEngine.m。回调读取当前 Item 的实际时间；新的 Seek 生效后，早先入队的采样不能把进度拨回旧位置。主线程只协调状态、时间和快照，媒体加载和解码由 AVFoundation 调度。队列、歌词索引和图片加载延用已有机制。

### 时间、试听和 Seek

~~~mermaid
flowchart LR
    Drag[拖动更新滑块] --> End[松手提交或 VoiceOver 步进]
    End --> Check[过滤非有限值及未知时长]
    Check --> Clamp[限制到媒体及试听窗口]
    Clamp --> Seek[取消旧 Seek 并记录代数]
    Seek --> Completion[返回主队列检查代数与 finished]
    Completion --> Clock[以 player.currentTime 校准 UI]
~~~

CMTime 的 value/timescale 表示有理数秒，flags 描述有效性和特殊值，epoch 用于区分时间线段。CMTimeMake(1,4) 表示四分之一秒；用户输入的秒值用 CMTimeMakeWithSeconds 转到 600 的刻度，再由 CMTimeGetSeconds 转回展示值。先验证 CMTIME_IS_NUMERIC 和 isfinite，未知、无穷或负的时长不能开放任意 Seek。整数刻度能准确表示选定刻度上的值，跨刻度取整和最终浮点展示仍有误差。

SCTrack.duration 是目录元数据。实际媒体时长来自已加载的 Item，并按服务器试听范围收紧。对完整媒体中的非零授权区间，引擎设置正向结束点、反向下界并先定位到区间起点；已经裁成短片时从媒体零点播放；无法安全解释的窗口直接失败。UI 使用相对试听起点的时间。拖动时滑块保留手指位置，松手提交一次；VoiceOver 步进仍单次提交。连续 Seek 的完成即使迟到也要检查 seekGeneration。通常允许前后 50 ms 容差，起点禁止向前偏移。两侧零容差可能要求从前一个可解码位置额外解码，压缩媒体或远端资源上成本更明显。

### 缓冲、故障及有限恢复

~~~mermaid
flowchart TD
    K[Item status / timeControlStatus / stalled 通知] --> R[读取当前 Item 与用户意图]
    R -->|尚未就绪| P[Preparing]
    R -->|用户暂停| H[Paused]
    R -->|就绪且 Player 正在等待| B[Buffering]
    B -->|系统恢复且仍有播放意图| A[Playing]
    R -->|明确错误| F[Failed]
~~~

automaticallyWaitsToMinimizeStalling 让系统平衡启动延迟和后续卡顿。timeControlStatus 描述实际运输状态；reasonForWaitingToPlay 可细分等待原因。playbackBufferEmpty 描述储备耗尽，playbackLikelyToKeepUp 是系统预测，均不能独立证明未来可流畅播放。loadedTimeRanges 可能含有不连续区间，若将来绘制缓冲条，只能从当前播放点所在区间计算连续可播范围。本阶段没有绘制缓冲百分比，也没有持久化字节缓存。网络吞吐长期低于音频比特率时，预读储备终会被耗尽。

失败和结束各自处理。Manager 检查服务端 reportedExpiry 与 obtainedAt；本地缓存复用期限到达仅表示不再复用。播放失败且有服务端到期证据时按 trackID/quality 清理旧缓存，有限刷新一次，携带最后有效位置。普通超时、无权限或未知错误不触发自动刷新。用户主动重试开启新的请求。自然结束走原队列或重复逻辑。没有媒体的本地展示曲目会显示不可播放。

### 切歌、KVO 与释放

~~~mermaid
sequenceDiagram
    participant M as Manager
    participant E as Engine
    participant A as Item A
    participant B as Item B
    M->>E: prepare(A, session 1)
    M->>E: stop / prepare(B, session 2)
    A-->>E: 迟到的 KVO 或结束通知
    E->>E: 对照当前 Item，丢弃 A
    A-->>E: 旧 Seek 完成
    E->>E: seekGeneration 已改变
    B-->>E: 实际时间
    E-->>M: session 2
    M->>M: 仅接受当前 session
~~~

~~~mermaid
flowchart LR
    Init[init 注册 Player KVO] --> Load[绑定 Item status 和三个通知]
    Load --> Tick[保存周期 observer token]
    Tick --> Stop[stop 递增 Seek 代数]
    Stop --> Remove[原 Player 移除 token / 移除 Item KVO 和通知]
    Remove --> Clear[取消 Seek / replace nil / 释放 Item]
    Clear --> Load
    Clear --> Free[dealloc 移除 Player KVO]
~~~

图中 dealloc 的最终效果是释放两组观察关系；源码先移除 Player 自身的观察，再调用 stop 清 Item。传统自动 KVO 可由 Runtime 建立动态子类拦截变更，AVFoundation 的内部通知实现由系统决定。用静态 context 地址区分本类注册的 keyPath，其余交给 super。Item 的身份和值在主线程重新检查；Player 本身长期复用，其回调读取当前值。通知用具体 Item 作为 object。Periodic block 弱捕获引擎，delegate 为 weak。选择器通知没有 block token；周期观察者返回不透明 token，必须交还给注册它的 Player。失败的 AVPlayer 可能不能复用，准备下一资源时会重建该实例。

### 会话和扩展边界

iOS 的 reconcile 在真正执行 play 之前设置 AVAudioSessionCategoryPlayback、默认 mode 与 options 0，检查 setActive 错误。暂停、停止、失败和结束会释放已激活的会话，通知其他音频应用可恢复。桌面测试通过条件编译跳过 iOS 会话配置。路由变化会改变输出设备，电话等系统中断会改变播放条件；后台能力、锁屏命令和中断结束后的恢复策略属于后续阶段。

AVQueuePlayer 自带媒体 Item 队列，但本项目的授权、随机索引和循环规则均由 Manager 持有。AVAudioPlayer 适合文件或内存数据的简单播放，AVAudioEngine 用于节点图、混音、DSP。此处选择 AVPlayer 来获得流式 URL 播放、媒体时间线与系统缓冲；SCAudioEngine 是本项目的业务协议。

## 面试与自测

| 问题 | 可结合项目作答的要点 |
|---|---|
| 1. 获取播放 URL 后为什么仍然显示准备中？ | 鉴权服务只返回了媒体地址；CDN、容器格式、解码和系统音频会话仍可能失败。Manager 在资源回调后继续等引擎事件。 |
| 2. 三个 AV 对象分别持有什么？ | Asset 描述资源，Item 保存本次呈现的状态、时间窗口和错误，Player 控制媒体时间。切歌替换 Item，暂停复用三者。 |
| 3. 何时需要重建 Player？ | 普通切歌用 replaceCurrentItem；若 Player 自身已进入 failed，其后准备新资源时重建并重新注册 Player KVO。 |
| 4. 为什么选择 AVPlayer？ | 当前输入包含远端 URL，需要流式准备、缓冲和时间观察。AVAudioPlayer 更适合简单的文件或内存播放。 |
| 5. AVQueuePlayer 能简化这个项目吗？ | 它能顺序调度 Item，但本项目还要在资源请求后判断授权、处理随机索引及过期。双重队列会增加协调成本。 |
| 6. CMTime 的 1/4 有什么意义？ | value=1、timescale=4 表示 250 ms 的媒体时间；暂停、缓冲时媒体时间可以停止前进。 |
| 7. 为什么验证 flags 和浮点结果？ | 尚未准备好的时长可为 invalid 或 indefinite，也有无穷时间；直接转换会使 slider 范围和标签计算失真。 |
| 8. 准备期间暂停怎么保证有效？ | Manager 立即更新 wantsPlayback。即使 URL 或 ready 迟到，只有最新意图仍为播放才启动。 |
| 9. rate 为零说明什么？ | 单看速率无法区分用户暂停、未准备、等待和自然结束。结合意图、Item.status、timeControlStatus 和通知判定。 |
| 10. 为什么 KVO 适合 status？ | 订阅的是一个会异步改变、且可重新读取的属性；收到通知后回到主队列检查当前 Item 和当前值。 |
| 11. context 有什么用？ | 注册时用静态地址识别观察来源，移除时用同一 context，未知观察交给父类处理。 |
| 12. KVO 与 NotificationCenter 如何分工？ | KVO 适合状态值；自然结束与失败结束是一次性事件，用按 Item 过滤的不同通知传递。 |
| 13. 为什么取消请求后还要代数？ | 已排队的 completion 依旧可能到达。同一歌曲甚至可以被选两次，所以 manager 的 generation 也必须变化。 |
| 14. 时间观察者为何必须保存 token？ | 移除所需的身份由 Player 返回，不能靠 Block 自身反推出；注册它的 Player 与移除它的 Player 必须一致。 |
| 15. 周期观察和边界观察的区别？ | 周期回调用于刷新时间。边界观察用于在指定媒体时刻执行动作；试听硬边界由 Item.forwardPlaybackEndTime 设置，不依赖 UI 采样。 |
| 16. 为什么 NSTimer 不能当媒体时钟？ | RunLoop 可能晚调度，音频等待时系统 uptime 仍前进，用两者相减会造成假播放和错误切歌。 |
| 17. 为什么使用带容差的 Seek？ | 解码器可能需要从更早的同步位置开始，容差有助于降低定位成本。接近试听起点时要收紧向前的容差。 |
| 18. finished=NO 能否更新到目标时间？ | 不可以。其他 Seek 或替换 Item 都能中断定位；比较 seekGeneration 后，只接受当前完成结果，进度再读取实际时间。 |
| 19. 缓冲恢复时谁来调用 play？ | 用户有播放意图时，引擎发一次 play，后续通常由 AVPlayer 自行恢复。用户暂停则撤销意图，缓冲通知不能重新授权播放。 |
| 20. loadedTimeRanges 为什么不能取最后的 end？ | 若已有 0–5 秒和 20–30 秒两个区间，从第 4 秒只剩约 1 秒连续缓冲，中间有洞。 |
| 21. 资源缓存和媒体缓冲的区别？ | Provider 缓存地址、音质和有效期，媒体缓冲是 AVPlayer 控制的临时可播数据，两者都不能证明歌曲已可离线播放。 |
| 22. 切歌时为什么不能只检查 ID？ | 重播同一首、切换音质也能产生新 Item。请求代数、Item 指针、Seek 代数分别隔离不同生命周期。 |
| 23. 怎么避免过期地址无限刷新？ | 读取服务端到期证据，精准失效当前缓存，同一轮最多重新解析一次；权限和一般网络失败正常上报。 |
| 24. 为什么 Ready 与 Playing 要分别展示？ | Item 已可用时用户可能已暂停，Player 也可能还在等待。按钮响应当前意图，正在播放的动画使用实际状态。 |
| 25. 音频会话应该何时激活？ | 用户有播放意图且 Item 已就绪，在实际 play 前激活。暂停和结束停用会话；未选择歌曲时不抢占输出。 |
| 26. 如何验证没有陈旧观察者？ | 注入旧结束事件，连续替换 Item，检查 session、结束次数与旧 Item 的弱引用，再以未知格式验证失败路径。 |
| 27. 为什么测试 weak 引用时需要排空 autorelease pool？ | 命令行测试的最外层 pool 可能覆盖整个用例。逐次切歌排空临时对象后再验证 weak 清零，避免把测试本身的临时持有误判成泄漏。 |
| 28. 哪个对象决定下一首？ | 引擎只报告当前 session 已结束；Manager 根据 index、队列与互斥模式决定重复、下一首或停止。 |

原理可对照 [Apple AVPlayer](https://developer.apple.com/documentation/avfoundation/avplayer) 和 [timeControlStatus](https://developer.apple.com/documentation/avfoundation/avplayer/timecontrolstatus-swift.property)。

## 验收记录

2026-11-30，Xcode 使用已安装的完整 Developer 目录。可在仓库根目录运行：

~~~sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
bash Tests/Music/run-tests.sh
bash Tests/Lyrics/run-tests.sh
bash Tests/Audio/run-tests.sh
# 可选。依赖项目本地 3000 端口的公开 API，每次只解析一首。
bash Tests/Audio/run-tests.sh --network
~~~

| 验收层 | 实际观察及范围 |
|---|---|
| 确定性业务测试 | 既有首页 Provider、搜索、歌单映射和资源映射通过。Mock Engine 和 Fake Provider 覆盖连续 A→B→C、取消后的响应、准备时暂停、播放与缓冲分离、超时、无资源、试播限制、自然结束推进队列、旧时钟与旧结束拒收、过期刷新一次以及旧刷新回调。 |
| 桌面 AVFoundation + 原创 WAV | 脚本生成低幅值 3 秒测试音。验证准备时 play/pause、实际进度到 0.25 秒、限制到 2 秒、连续 Seek 到 1.2 秒并保持暂停、继续至自然结束。验证完整 3 秒时长、非零试听区间、连续替换、陈旧通知、弱引用释放以及不支持格式进入失败。 |
| 真实网络资源 | 经本地 Task 9 接口请求歌曲 347230、standard；AVPlayer 读到本次有效时长 35.00 秒，时钟推进到 0.25 秒，暂停后连续 Seek 通过。本次结果依服务器授权动态变化；没有保存临时 URL。 |
| 正式 App 模拟器 | iPhone 17 Pro，iOS 26.3。通过开发登录入口进入首页，打开首页首个歌单详情，切换搜索、检索“晴天”、点选首条歌曲、从 MiniPlayer 展开全屏。自动化读到“晴天 (原唱 周杰伦)” / RyaVocal、STANDARD · 128 KBPS、已播 0:02、剩余 4:28。点击暂停后的 1.2 秒观察窗内时间保持一致，再点击播放。 |
| 构建及回归 | Spotify workspace 的 Debug 模拟器和 Release iPhoneOS 未签名产物构建通过。歌词解析、翻译、回退和时间线三个已有 XCTest 全部通过。Pod 工程仍有历史最低部署版本警告。 |
| 未经实测的边界 | 真机扬声器、耳机实际出声和断网恢复的听感仍需人工验收。缓冲/超时业务路径用替身验证，未以网络整形复现弱网全过程。弱引用和快速替换检查了一个退役 Item，不等同于整套 Instruments 长时间泄漏分析。 |

运行中的一次回归揭示了 ATS 差异。修复前模拟器 UI 能正常进入播放器，进度始终为零，日志出现 -1022；仅升级媒体传输 scheme 后，同一路径的真实时间和暂停断言通过。另一个现有问题位于歌单头部，播放按钮的 UIAction 处理器把 action 对象传给需要 UIView 的动画方法，已改为传递实际按钮。

**可写入简历的实现**：在模块化 Objective-C 项目中接入 AVPlayer 流式播放，使用请求代数、Item 身份及 Seek 代数隔离异步事件，通过媒体时钟驱动共享快照，限制试听窗口并对明确过期的资源做一次恢复。可以展示真实测试路径及错误复现，暂时没有启动耗时、内存下降比例或弱网性能数据。

**Task 11 的接入点**：沿用 SCPlaybackManager 的主线程事件入口，将“资源、意图、引擎和队列事件 → 新快照”的转移规则集中整理，并加入状态转移表测试。保留现有引擎协议和已经验证的媒体时钟。后续可明确中断恢复策略、非零试听的歌词原曲时间偏移和重复点击策略。

### 按任务编号复核覆盖范围

| 场景 | 依据 |
|---|---|
| 1–4 播放、暂停继续、进度、时长 | 正式 App 实际进度和本地 AVPlayer 自动化，桌面端另核对远端试听有效时长。 |
| 5–7 Seek、结束、队列接续 | 本地媒体真实 Seek 和自然结束；队列推进用同一 delegate 接口和可控引擎验证。 |
| 8–10 连续切歌、准备中切歌、准备中暂停 | 真实引擎循环替换 Item、迟到 Provider completion、在 ready 前执行 play/pause。 |
| 11–13 连续播放命令、连续 Seek、Seek 中切歌 | 本地播放/暂停/继续，连续两个目标只接纳最新结果；替换前提交 Seek，session 变更后拒绝旧事件。未做高频点击压力测试。 |
| 14–16 旧 KVO、旧结束、旧刷新 | 快速替换覆盖异步准备，手工投递旧 Item 结束通知，Mock 明确回送旧 session 进度与旧刷新结果。系统内部 KVO 实际交付次数未做计数。 |
| 17–19 缓冲、断网、无效 URL | 用 Mock 状态验证 Buffering 展示和超时错误；Task 9 资源映射用例覆盖非法地址。实际无线网络断连及恢复未实测。 |
| 20–24 格式、过期、刷新、试听、拒绝 | 不可解码本地输入触发失败；Fake Provider 检查相同意图只刷新一次、恢复位置，以及无 URL 或拒绝响应。用真实媒体检查 0 起点和非零起点的试听边界。 |
| 25–27 MiniPlayer、全屏、页面切换 | 模拟器从真实搜索结果触发播放，在 MiniPlayer 打开同一首歌的全屏页，确认媒体进度。歌词回归覆盖时间索引逻辑。 |
| 28–29 Observer 和旧 Item | 检查切歌时注册/移除配对，迟到事件未二次结束，退役 Item 的 weak 引用释放。没有对系统私有 observer 表计数。 |
| 30–32 模拟器、真机构建、入口回归 | 实际启动 Debug App，自动化访问首页、歌单详情、搜索、MiniPlayer 和全屏页，Release 针对 iPhoneOS 未签名构建。实体机插线及音频输出待验。 |

一次重复运行用全 App 的首个 Pause 按钮定位，暂停断言失败。最终用全屏 scroll view 内可点击的按钮执行操作，等待按钮确实切换到 Play，再核对暂停期间时间稳定和恢复后的 Pause 标签；最终完整 XCTest 通过。MiniPlayer 和全屏播放器共用英文按钮名，后续 UI 自动化应限定容器。
