# Task 11 · 全局播放状态机

## 一次点击究竟改变了什么

点击播放时，用户已经表达了意图，资源服务可能还没有返回 URL，AVPlayer 也可能正在等待缓冲。首页歌曲行上的播放指示应反映媒体是否正在播放；MiniPlayer 按钮却应该允许用户在等待时取消播放。这两个控件从同一份快照分别读取 `playing` 和 `wantsPlayback`。实际时间仍来自 AVPlayer。

Task 10 已实现 AVPlayerItem 观察、试听窗口、Seek 代数、真实媒体时间和过期地址的有限刷新。原来的 Manager 把获取 URL 和准备 Item 合并为 Preparing，状态回调、用户操作和自然结束分别直接推动后续工作。通知中心会同步调用观察者；一个观察者在回调内切歌，另一个观察者就可能读到下一首。旧快照虽然复制了数组，却和目录模型共享可写的 SCTrack。Task 11 把转换规则抽出、串行处理事件，并在入队时冻结展示数据。

### 文件索引

下表涵盖阶段实现和续作验收。续作开始时仓库 HEAD 为 `cd3254c`，其中已经包含第一轮状态机源码。

| 位置 | 实际职责和变化 |
|---|---|
| Spotify/Player/Services/SCPlaybackStateMachine.h/.m | 新增全局状态、事件、effect 和纯转换函数 |
| Spotify/Player/Services/SCPlaybackManager.h/.m | 用户命令、主线程 FIFO、会话和请求代数、恢复预算、执行 effect、发布快照 |
| Spotify/Player/Models/SCPlaybackSnapshot.h/.m | 新增只读 SCPlaybackTrack 展示值，快照记录状态、意图、错误类别、音质、访问范围、Seek、来源、会话与版本 |
| Spotify/Player/Services/SCAudioEngine.h、SCAVPlayerAudioEngine.m | 带完成回调的 Seek、音频会话错误、权限错误分类；在 delegate 返回后复核 Item |
| Spotify/Common/Services/SCPlaybackResource.h/.m | 错误附带原业务状态码，原错误域、错误码和缓存契约保留 |
| Spotify/Player/Views 下的 SCMiniPlayerView.m、SCPlayerView.h/.m、SCPlayerProgressView.h/.m、SCPlaybackQueueCell.h/.m | 消费冻结的曲目信息和快照内的音质元数据 |
| Spotify/Player/ViewControllers 下的 SCPlayerViewController.m、SCPlaybackQueueViewController.m | 分享、歌词、队列和音质面板使用同一快照 |
| Spotify/Player/Lyrics 下的 SCLyricsProvider.h/.m、SCLyricsView.h/.m、SCLyricsViewController.m | 按不可变曲目标识读取歌词，沿用真实时间索引 |
| Spotify/Spotify.xcodeproj/project.pbxproj、Tests/Music/run-tests.sh | 注册状态机编译单元及命令行测试 |
| Tests/Music/SCPlaybackTransitionTests.m、SCResourceTests.m | 新增转换表测试；扩展可控引擎、资源回调、观察者和旧快照断言 |
| SpotifyClone_Development_Roadmap.md、本篇文档 | 阶段记录、验收边界与下一阶段接口 |

## 架构、状态和转换表

~~~mermaid
flowchart LR
UI[首页 / 搜索 / 歌单 / 播放页] --> M[SCPlaybackManager]
M --> R[SCPlaybackReduce]
R -->|转换和 effect| M
M --> P[资源 Provider 与缓存]
M --> E[音频引擎协议]
E --> A[AVPlayer]
P -->|结果| M
A -->|Item 事实经引擎 delegate| M
M --> S[SCPlaybackSnapshot]
S --> UI
~~~

~~~mermaid
stateDiagram-v2
[*] --> Idle
Idle --> Resolving: 选歌
Resolving --> Preparing: 资源成功
Resolving --> Failed: 资源失败
Preparing --> Ready: 已就绪且希望播放
Preparing --> Paused: 已就绪且希望暂停
Preparing --> Playing: 首个事实已是播放
Ready --> Playing: 实际播放
Playing --> Paused: 引擎确认暂停
Playing --> Buffering: 等待播放
Buffering --> Playing: 恢复播放
Buffering --> Paused: 引擎确认暂停
Paused --> Playing: 用户继续且引擎运行
Playing --> Ended: 自然结束
Ended --> Resolving: 下一轮
Failed --> Resolving: 手动重试
~~~

`SCPlaybackReduce(state, wants, event)` 只读取三个参数，返回 state、wantsPlayback、accepted、effect。以下表中的“有 Item”指 Preparing、Ready、Playing、Paused、Buffering。在所有规则之前，Manager 先检查事件所属尝试；以下没有匹配的组合均保持原值、无副作用。相同输出且没有 effect 的输入被判为重复或不适用。

| 输入与条件 | 目标状态、意图 | 待执行操作 |
|---|---|---|
| SCSelectTrack，合法位置，任意状态 | Resolving，播放 | 新会话，取消旧请求，取资源 |
| SCResolveAgain，非 Idle | Resolving，保留意图 | 同曲重新解析；暂停时手动跳曲由 Manager 先开启新会话 |
| SCResourceExpired，有 Item 且希望播放 | Resolving，保留意图 | 有到期证据、尚有预算时使对应缓存失效，再取地址 |
| SCResourceLoaded，仅 Resolving | Preparing，保留意图 | 准备 Item，依据当前意图驱动引擎 |
| SCResourceFailed，仅 Resolving | Failed，暂停 | 清理引擎，保存错误类别 |
| SCItemFailed，有 Item | Failed，暂停 | 清理引擎；符合过期恢复规则时优先进入上一条刷新路径 |
| SCRequestPlay，非 Idle 且当前意图为暂停 | 普通情况下状态不变，播放；Ended / Failed 转 Resolving | 有 Item 则 play；终态重新取资源；解析中只更新意图 |
| SCRequestPause，当前意图为播放 | 状态不变，暂停 | 有 Item 则 pause；引擎确认后更新主状态 |
| SCRequestStop，非 Idle | Idle，暂停 | 取消、清 Item 和队列，废弃旧尝试 |
| SCItemReady，仅 Preparing | 希望播放时 Ready，否则 Paused | 无 |
| SCItemPlaying，有 Item 且希望播放 | Playing | 无 |
| SCItemWaiting，有 Item 且希望播放 | Buffering | 无 |
| SCItemPaused，有 Item 且暂停反馈未被新意图取代 | Paused，暂停 | 无 |
| SCItemEnded，有 Item | Ended，暂停 | 原意图为播放才交给队列，当前周期仅消费一次 |
| SCRequestSeek，有已准备 Item、有限目标时间、正媒体时长 | 主状态不变，意图不变 | 增加 Seek 版本，开启独立 seeking 标记，提交引擎 |
| 合法时间采样或当前 Seek 完成 | 主状态不变 | 前者只发进度通知；后者清 seeking，必要时呈现非终止性错误 |
| 收藏、顺序调整或模式变化 | 主状态和意图不变 | 沿用原队列规则，通过同一串行入口发布新快照 |

### 事件入口、提交与通知

~~~mermaid
flowchart LR
U[用户命令] --> Q[enqueue]
C[资源完成 / 引擎事实] --> Q
Q -->|非主线程| Main[异步切主队列]
Main --> FIFO[主线程 FIFO]
Q -->|主线程| FIFO
FIFO --> G[会话 / 身份 / 参数检查]
G --> R[apply 或独立进度操作]
~~~

~~~mermaid
flowchart LR
Calc[纯函数计算] --> Accept{accepted}
Accept -->|否| Drop[结束]
Accept -->|是| Commit[写入新状态和意图]
Commit --> Run[Manager 按 effect 协调外部对象]
Run --> Again[同步产生的回调排到 FIFO 尾部]
Run --> Snap[发布对应快照]
Snap --> Again
~~~

解析资源时，Manager 先发布 Resolving，再请求 Provider，让同步缓存命中也经历完整的业务阶段。其他 effect 通常在更新内部状态后执行，再发布快照。`draining` 保证在当前事件和通知分发结束前不处理队尾命令。它保护的是主线程内的重入；跨线程事件另由主队列串行化。

~~~mermaid
flowchart LR
M[Manager] --> S[不可变快照 version]
S --> Low[业务变化通知]
S --> High[进度变化通知]
Low --> List[列表行 / 控件 / 来源]
High --> Clock[MiniPlayer 进度 / 全屏时钟 / 歌词索引]
~~~

~~~mermaid
flowchart TD
Tap[请求暂停] --> Intent[wantsPlayback 立即为 NO]
Intent --> Button[按钮允许继续]
Intent --> Effect[有 Item 时执行 pause]
Effect --> Fact[引擎确认 Paused]
Fact --> Row[列表播放指示停止]
Intent --> Guard[忽略迟到的 Playing 和 Buffering]
~~~

每次有效发布增加 version。进度采样先检查 session、有效状态、数值和是否变化；不重新生成曲目数组。队列页比较数组身份、索引、模式，首页与搜索列表只订阅业务变化。快照复制字符串和不可变数组，并把可写 SCTrack、嵌套 artist 投影为只读标量、字符串和 URL；两种快照对象都禁用了 KVC 的直接实例变量回退。快照里的 URL 用于封面，播放签名 URL 仅传给引擎。未知媒体时长为零，缓冲仅表示等待条件；当前界面没有消费或估算缓冲百分比。

## 四种容易复现的时序

~~~mermaid
sequenceDiagram
participant U as 用户
participant M as Manager
participant P as Provider
participant E as 引擎
U->>M: 依次选甲乙丙
M->>P: 三次尝试，取消前两次
P-->>M: 丙先返回
M->>E: 准备丙
P-->>M: 甲迟到，代数不符
E-->>M: 乙结束，尝试不符
M-->>U: 仍展示丙
~~~

~~~mermaid
sequenceDiagram
participant U as 用户
participant M as Manager
participant E as 引擎
U->>M: 选曲后在 Resolving 暂停
M->>M: 只更新意图
M->>E: 地址到达后 prepare
E-->>M: Ready
M->>M: 快照 Paused
~~~

~~~mermaid
sequenceDiagram
participant E as 引擎
participant M as Manager
participant U as 用户
E->>M: Waiting
U->>M: pause
M->>E: pause
E->>M: Paused
E->>M: 迟到 Playing
M->>M: 意图冲突，忽略
~~~

~~~mermaid
sequenceDiagram
participant U as 用户
participant M as Manager
participant E as 引擎
U->>M: Seek 8 秒
M->>E: Seek 1
U->>M: Seek 10 秒
M->>E: Seek 2
E-->>M: Seek 1 完成，废弃
U->>M: 暂停
E-->>M: Seek 2 完成
M->>M: 清 seeking，保留暂停
~~~

sessionID 用于标识业务播放周期；resourceGeneration 用于标识当前地址或 Item 尝试，自动换地址时业务会话可保持不变。相同 ID 的歌重播也开启新会话。引擎内部以 Item 指针筛选 KVO 和结束通知；Seek 在引擎和 Manager 分别检查代数，前者保护 AV 状态，后者保护 UI 操作状态。intentVersion 用于识别已经进入 Manager 队列、但随后被较新意图取代的暂停反馈。

## 结束、故障、测试替身与持有关系

~~~mermaid
flowchart LR
End[Item 自然结束] --> Valid{尝试有效且有 Item}
Valid -->|是| Terminal[提交 Ended]
Terminal --> Mode{原意图和模式}
Mode -->|单曲循环| Same[同一 index 开启新周期]
Mode -->|存在下一位置| Next[沿用队列索引]
Mode -->|队尾且顺序播放或已暂停| Stay[保持 Ended]
Valid -->|否| Ignore[忽略重复或旧通知]
~~~

~~~mermaid
flowchart TD
F[事件失败] --> Old{仍是当前尝试}
Old -->|否| Drop[忽略]
Old -->|是| K{原因}
K -->|当前资源请求被取消| Idle[清理至 Idle]
K -->|明确到期且满足刷新条件| Once[清单条缓存并重新解析一次]
K -->|Seek 失败| Seek[保留主状态，发布 Seek 错误]
K -->|其他错误| Failed[Failed，保存安全错误类别]
Failed -->|用户重试| Resolve[重新解析]
~~~

`SCPlaybackIssue` 区分超时、连接、资源响应、无可用资源、明确拒绝、无效地址、准备、播放、音频会话、Seek 和未知故障。403/401 可保留原服务状态，空 URL 自身不足以断定是会员限制。Provider 继续使用原错误域和缓存键。自动刷新只针对服务端有效期已过的当前资源，有一次预算；引擎明确报告权限拒绝时跳过刷新。调试输出会话、尝试、曲目 ID、事件、状态、effect 和错误码，仅在 DEBUG 编译，不记录临时媒体 URL。进度采样不写逐帧历史。

~~~mermaid
flowchart LR
Table[21 条表驱动用例] --> Pure[SCPlaybackReduce]
Test[集成断言] --> M[新 Manager 实例]
M --> Fake[可控资源服务]
M --> Mock[SCMockAudioEngine]
Fake -->|保存并任意顺序回送 completion| M
Mock -->|主动上报或同步回报| M
M --> Test
~~~

~~~mermaid
flowchart LR
Root[共享业务入口] --> M[Manager]
M --> E[Engine]
E -.弱 delegate.-> M
M --> Task[当前请求]
Task -.弱捕获.-> M
M --> Queue[短期事件块]
Queue -.消费后移除.-> M
M --> S[最新快照]
S --> Tracks[共享冻结曲目]
E --> Item[当前 Item 和观察 token]
~~~

短期事件块可以强持有 Manager，消费时先从数组移除；外部网络 completion 和 Seek completion 使用弱引用。主队列上的同步执行不会被进度采样打断；一次通知内多个观察者能读到同一版快照。队列没有人为丢弃用户命令，也没有保存历史事件。若以后接入远高于当前约 4 Hz 的来源，需要重新测量队列积压和主线程开销。

## 源码阅读与设计取舍

1. **从 `SCPlaybackReduce` 看纯计算。** 例如 Playing 收到暂停请求返回同一主状态、暂停意图和 SCPauseItem；收到实际 Paused 后才确认主状态。返回值不持有网络或 UI 对象，测试可以直接比较四个字段。使用有限枚举和条件表即可，无须为九个状态各建一个类。
2. **从 `enqueue:` 看串行隔离。** 主队列调度解决同时写同一状态的数据竞争。FIFO 解决同线程同步回调造成的重入。旧事件即使有序执行仍可能过时，因此串行化之后还要验证尝试编号。没有在持锁期间调用 Provider，也没有使用 dispatch_sync 回到主队列。
3. **从 `apply:` 看业务与副作用。** apply 提交 reducer 的结果，按 effect 调用 Provider 或 Engine。时间采样、Seek 完成、收藏和模式调整经相同入口，但不必制造新的主状态。资源、曲目和外部错误描述均不进入 reducer。
4. **从 `refreshSnapshot` 看 MVC 边界。** 管理器负责产生展示值，控制器订阅变化，View 负责渲染。观察者模式体现在 NotificationCenter，代理模式体现在引擎回报。协议与构造器注入使真实引擎和测试替身可替换，符合依赖倒置。Manager 有中介者的协调作用；枚举事件有命令的语义，但项目没有专门的命令类、策略类层级或每状态一个对象的 GoF 状态模式。
5. **从 `runStateChecks` 看可重复性。** 测试保存资源回调、Seek completion，显式决定返回顺序。一个观察者在 Ready 回调请求暂停，另一个仍应看见 Ready。另有测试从后台投递资源结果与暂停命令，再以主线程最终快照验收。真实 AVPlayer 和联网测试补充系统行为，不能替代确定性竞态断言。

## 面试与自测

| 题目 | 结合当前项目的参考回答 |
|---|---|
| 1. 为什么音乐播放器适合有限状态机？ | 同一个“结束”输入，在 Playing 要推进队列，在 Ended 必须忽略。把当前阶段作为显式输入，可以在不创建 AVPlayer 的情况下证明这两条规则。 |
| 2. 多个 BOOL 有什么风险？ | 若独立修改 isPlaying、isPaused、isLoading，很难限制组合。这里主阶段只有一个枚举；用户想播放和正在 Seek 可以与多个阶段合法并存，保留为独立量。 |
| 3. 有限状态机与状态模式有何区别？ | 前者描述行为规则，后者是用多个对象实现规则的一种设计。项目用一个输入枚举和纯函数表达规则，避免引入九套状态类及其相互依赖。 |
| 4. 事件驱动在项目里具体体现在哪里？ | 总管理器接受 UI 命令、资源结果和引擎事实。生产者只报告自己的输入；例如 AVPlayerItem 结束时不需要知道下一首是循环还是队尾。 |
| 5. 单一数据源意味着什么？ | 业务层以 Manager 的当前状态为准，引擎提供真实媒体事实。MiniPlayer 和列表都消费同一快照，不再从各自的按钮图标猜测实际播放。 |
| 6. 为什么发布不可变快照？ | 某个观察者可能保留旧值用于比较。旧快照的标题、索引和进度必须代表发布当时的值，否则更新前后对比就失去意义。 |
| 7. readonly 足够吗？ | 旧快照的 NSArray 只冻结了容器。测试修改原 SCTrack.title 并清空原数组；新方案的只读投影仍能读回原来的标题和队列长度。 |
| 8. 如何保证同一通知的多个观察者一致？ | Manager 在事件消费者中同步发布；期间新的命令排队。测试让第一个观察者请求暂停，然后检查两个观察者看到 Ready，通知返回后再看到 Paused。 |
| 9. 快速切歌靠什么隔离？ | Provider 回调比较当前尝试编号、资源曲目和音质，引擎核对 Item 对象，向上报告尝试编号。任何一处仅依靠“当前有一首歌”都会放行旧回调。 |
| 10. 取消请求后还要检查代数吗？ | 取消可能晚于 completion 入队。测试让甲的成功在丙后到达；只要编号不匹配就返回，不触碰丙的资源、错误或进度。 |
| 11. 歌曲 ID 能否代表一次播放？ | 用户可连点同一首，单曲循环也会再次准备同一 ID。测试为同一首创建两个周期，旧结束、旧失败和旧 Seek 都不能结束新周期。 |
| 12. 等待资源时按钮为什么能显示暂停？ | 用户希望播放，但没有媒体时间在前进。wantsPlayback 控制按钮可以取消请求后的自动播放，playing 只在引擎报告实际运行时为真。 |
| 13. 缓冲期间暂停如何处理？ | 先提交意图并向引擎发 pause。即使迟到 Waiting 或 Playing，只要意图已撤销，就不能重新进入播放状态。 |
| 14. 什么是同线程重入？ | 在 apply 的执行栈内，Engine.prepare 或通知观察者又调用 Manager。即使从头到尾都在主线程，递归提交也可能使外层旧数据覆盖内层新结果。 |
| 15. 如何处理同步缓存命中？ | Provider 可以在返回 task 前同步 completion。enqueue 会把接下来的工作留到当前取资源命令返回后执行，task 的赋值与后续清空因此有确定顺序。 |
| 16. 为何分离规则与副作用？ | SCPlaybackReduce 只决定是否取资源、暂停、清理或推进；网络、队列及 AVPlayer 调用由 Manager 执行。表驱动断言能直接检查 effect，且不会真的播放音乐。 |
| 17. 幂等在这里如何定义？ | 对已提交的同一意图重复 play，不增加请求、Item 或播放命令。toggle 刻意切换意图，不具有该性质，因此自动恢复逻辑使用显式事件。 |
| 18. 如何避免重复结束导致跳过一首？ | 先进入 Ended，再消费推进 effect。下一轮有新尝试；同一轮的重复结束既过不了终态规则，也不能通过下一轮的身份校验。 |
| 19. 为什么线程安全仍会出现业务竞态？ | 两个回调都在主线程，旧请求仍可能最后到达。串行隔离解决写入冲突，session 和 generation 解决结果与当前任务的相关性。 |
| 20. 为何用主队列而不用锁？ | 现有 UI、Provider 和引擎都以主线程交接状态，主队列免去在多个对象间约定锁顺序。媒体解码和 HTTP 仍由底层异步执行。 |
| 21. 主线程隔离的代价是什么？ | 入队时需要一次冻结曲目，超大队列可能影响首次响应。进度更新不再逐曲复制，但本阶段没有对数万首队列做性能测量。 |
| 22. 如何避免死锁？ | 后台事件异步派发到主队列，已经在主线程则直接入 FIFO。没有 dispatch_sync 等待自身，也不持锁执行用户观察者。 |
| 23. 如何分发约 4 Hz 的进度？ | 过滤过时、非有限和未变化的采样，只发布 SCPlaybackProgressDidChange。列表只监听主状态通知，不会每 250 ms reload。 |
| 24. 快照版本多会不会导致队列重复分配？ | 每版创建小型快照，复用同一不可变数组和曲目投影。仅入新队列、打乱或还原顺序时变更队列结构。测试比较旧新 queue 的对象身份。 |
| 25. 依赖注入怎样帮助测试？ | 测试自行创建 Manager 并传入 SCMockAudioEngine 和 SCFixtureResourceService，可以记录 play 次数、控制 Seek 完成、在 prepare 内同步回调。 |
| 26. 怎么测试请求乱序？ | 捕获三次 completion，主动按丙、甲、乙的次序回送。检查曲目、index、错误以及后续 session，避免用随机网络延迟碰运气。 |
| 27. 怎么测试转换表和系统集成？ | 纯函数测试核对状态、意图、effect 和 accepted 四项。Manager 测试再核对通知和调用次数。正式 App 测试最后验证搜索、播放及暂停时间。 |
| 28. 底层 Ready 为什么不总显示为 Ready？ | AVPlayerItem 已经具备播放条件，但用户在准备期间可能已暂停。业务状态机读取最新意图，可以直接发布 Paused。 |
| 29. 什么时候允许自动换地址？ | 必须是当前有效 Item 失败、有到期证据、仍希望播放、支持缓存失效且预算未消费。普通缓冲不刷新，明确的权限拒绝也不应尝试用换地址解决。 |
| 30. 将来加音频缓存应改哪里？ | 地址元数据仍由 Provider 提供；本地文件或自定义字节加载属于资源提供器和引擎边界。命中缓存仍需发出同一套准备、实际播放、失败和结束事件。 |
| 31. Seek 失败是否让整首歌 Failed？ | 普通定位失败只清 seeking 并发布 Seek 错误，保留原主状态。若底层发现试听安全边界无法维持，引擎可主动报告致命失败。 |
| 32. 错误快照为什么不直接携带完整 NSError？ | 底层 userInfo 可能包含签名 URL。快照只携带 SCPlaybackIssue 与安全提示，业务层保留错误供本地诊断，发布和日志都不需要复制临时访问凭据。 |

## 验收记录 · 2026-12-01

| 测试层 | 本轮观察 |
|---|---|
| 转换与业务 | `bash Tests/Music/run-tests.sh` 退出 0。21 条纯转换断言，加上独立的 Manager、资源、搜索和首页 Provider 回归。21 仅指表格行数。 |
| 用户意图与 Seek | 覆盖原资源请求期间暂停、准备期间暂停、缓冲暂停后迟到恢复、重复 play/pause、连续 Seek、暂停期间 Seek 失败，以及切歌后迟到 completion。 |
| 竞态与幂等 | 三首乱序回调、同 ID 不同周期、旧结束/Ready/失败/时钟/刷新、一次过期恢复、终态重试、重复 stop、重复缓冲、重复 Ready、单曲循环两轮和重复结束均有断言。向后台队列投递资源回调与暂停命令，最终检查主线程读到的状态。 |
| 快照与队列 | 外部修改原 track 和原数组不影响旧快照；进度通知不触发业务通知；两个观察者在重入环境读到同一状态。重复曲目在随机模式还原后保留原索引，手动上/下一首各走一个位置。 |
| 本地 AVPlayer | `bash Tests/Audio/run-tests.sh` 通过。真实 WAV 媒体时钟到 0.25 秒，授权上限 2 秒；包括暂停、连续 Seek、自然结束、非零试听起点、旧 Item 释放、格式错误。错误样本的 -11828 是用例预期结果。 |
| 真实网络资源 | `bash Tests/Audio/run-tests.sh --network` 通过。本地 API 返回的公开资源 347230 在本轮有效时长为 35.00 秒；时间到 0.25 秒，暂停及 Seek 通过。 |
| 正式 App 模拟器 | iPhone 17 Pro / iOS 26.3，XCTest 从开发登录进入首页，点击本地歌曲 Somewhere in Blue，看到对应 MiniPlayer；进入 Liked Songs 点击播放，再从搜索“晴天”选择首条真实结果并展开全屏。最终读到“晴天 (原唱 周杰伦)” / RyaVocal，0:04、剩余 4:26、STANDARD · 128 KBPS；全屏暂停后进度稳定，再点播放恢复暂停按钮。用例通过。首页本地歌曲与本地歌单没有远端资源，这两步验证入口与展示，没有把展示曲目当成可听音频。 |
| 构建与歌词 | 模拟器 Debug、iPhoneOS 未签名 Debug 和 Release 均构建成功；已有歌词 3 项 XCTest 全部通过。既有 Pods 最低系统版本仍有警告。 |
| 边界 | 这次没有在实体 iPhone 验收声音、后台或中断。没有执行 Instruments 长时间分析、网络整形或给出覆盖率。没有单独遍历全部远端歌单、音质和 CDN。 |

本地复验可运行以下命令。网络用例依赖当前 Mac 的 API 服务；其余命令用于离线验证。

~~~sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
bash Tests/Music/run-tests.sh
bash Tests/Audio/run-tests.sh
bash Tests/Lyrics/run-tests.sh
bash Tests/Audio/run-tests.sh --network
~~~

**可用于简历**：在 Objective-C 音乐应用中，将播放意图、资源解析和 AVPlayer 事件收敛到可注入的全局状态机，使用主线程事件队列、请求与 Seek 代数、不可变快照处理切歌竞态和通知重入；用表驱动测试、可控引擎和模拟器真实播放分别验证规则、事件顺序及页面联动。面试时可演示缓冲期间暂停以及重复结束两条具体轨迹。

**Task 12 接口**：以 SCAdvanceQueue 作为自然结束后的接入点，沿用队列位置、来源和快照版本。若后续支持增删与重排，应把队列编辑也作为串行输入，明确定义当前歌曲被移除及重复 ID 的位置语义，再扩充测试。
