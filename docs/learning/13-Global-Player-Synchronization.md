# Task 13：全局播放器联动与界面状态同步

日期：2026-12-06。本文对应本轮实际源码；既有歌词解析/时间轴/逐字绘制属于 Task 13 前的实现，本轮只修正订阅、seek 和视觉插值生命周期，不宣称新增 Task 14 能力。系统锁屏、远程命令、后台策略和完整性能基准仍留后续任务。

## 1. 源码基础与整体设计

生产入口 `SCPlaybackManager.sharedManager` 创建一个 `SCAVPlayerAudioEngine`，管理 Task 11 reducer 与 Task 12 队列；测试允许协议注入其他引擎。`SCMainTabBarController` 持有一个 `SCMiniPlayerView`，iOS 26 使用 UITabAccessory；更早系统使用一个 Masonry 浮层，并只在导航容器增加一次额外安全区域。本轮没有另外创建同职责的播放 Manager。

`SCPlaybackObservation` 放在既有 `Player/Services/SCPlaybackManager.h/.m`，作为通知的可取消订阅 token；`SCPlaybackChangesBetween` 放在既有 `Player/Models/SCPlaybackSnapshot.h/.m`。只新增 `Player/Presentation/SCPlayerPresentationCoordinator.h/.m` 管理展示，其实现文件内的 `SCPlayerTransitionAnimator` 管理动画。保留当前三行歌词、玻璃按钮、封面与暗色渐变。

## 2. 容器、生命周期和安全区域

`SCRootContainerViewController` 管理侧栏及主 Tab 子控制器；Tab 内是各自 UINavigationController。自定义容器必须 addChild → 添加 view/约束 → didMove；移除时先 willMove:nil、移除 view，再 removeFromParent。系统 Tab/Navigation 内部的控制器管理由 UIKit 完成，不重复添加子控制器。

`SCMainTabBarController.setupMiniPlayer` 只执行一次。旧系统迷你播放器高58、距栏6；额外底部预留由根容器统一增加/撤回，使用自身增量保留原有 additionalSafeAreaInsets，不对每个页面写死占位。`viewDidLayoutSubviews` 仅在标签栏隐藏状态变化时 remake 迷你播放器约束，显示时锚定标签栏，隐藏时锚定安全区。iOS 26 由系统 accessory 管理预留，不能再叠加旧系统预留。

键盘通知 `keyboardChanged:` 将屏幕键盘 frame 转到当前 view 坐标，覆盖底部时隐藏且禁止迷你播放器交互；业务搜索框不被它遮挡。没有变更业务页面的键盘约束。旋转尺寸适配由现有 Masonry 和系统 accessory 完成；旧系统、浮动键盘、横屏的人工验证边界见 QA。

## 3. 状态订阅与单向数据流

所有播放命令经过 Manager 主线程事件泵。引擎回调带 resourceGeneration，状态机先提交状态再执行 effect；同步回调或订阅中重入命令均排队，不打断当前分发。页面不直接操作 AVPlayer。

`SCPlaybackObservation.initWithManager:handler:` 断言主线程，先注册低频和进度两个通知，然后同步交付 manager.snapshot。因为注册与读取都在同一主线程序列中，不存在另一个主线程事件插入中间的窗口。deliver: 先保存 previous/version，再执行 handler，跳过旧版本和完全无差异快照。handler 可以取消自己、移除别的订阅或发起暂停。每个 token 持有自己的通知 token 数组，不遍历自定义全局观察者集合。

`invalidate` 清除通知 token 和 handler；dealloc 同样移除 token。通知 block 弱引用订阅 token；页面的 handler 必须 weak 引用页面。全屏在 viewDidAppear 建立订阅，在 viewWillDisappear 取消；viewWillAppear 先渲染当前快照以免转场第一帧显示旧内容。交互关闭取消后重新 didAppear，会重新订阅并立即取最新快照。

## 4. 状态差异与高低频分离

`SCPlaybackChanges` 使用 NS_OPTIONS，Track/Controls/Progress/Queue/Quality/Favorite/Buffer 可以同时出现。`SCPlaybackChangesBetween` 对 session、当前冻结 track、标量和队列 version 做 O(1) 比较，不遍历整个队列。初次订阅交付 All；同一 snapshot 返回0。

Track 包括新会话，即重复歌曲的新队列位置也能重新处理异步身份。Queue 用队列快照 version；Controls 包括 state、wantsPlayback、seeking、issue、来源、模式以及上一首可用性跨越3秒阈值。Progress 只比较实际时间和媒体时长；Buffer 只比较真实可用缓冲终点；Quality 比较资源/音质/试听/bitrate；Favorite 来自现有 SCLibraryStore，未让 Manager 接管全部资料库。

`SCPlayerView.render:changes:` 对纯 Progress/Buffer 只调用 progressView.render，不重载封面、名称、控制组件或颜色。低频变化仍使用既有控件渲染，SCArtworkImageView 通过 URL/像素尺寸/placeholder 身份短路重复加载。Manager.updatedTime 复用已有 queueSnapshot 和冻结 track 数组，不调用队列重新发布，不重新生成完整队列内容。

## 5. 实际时间、缓冲和视觉插值

`SCAVPlayerAudioEngine` 原有一个 addPeriodicTimeObserver，每0.25秒读取 AVPlayer。stop 时 removeTimeObserver；换资源仍是一退一建，不因打开页面增加观察者。SCSeconds 排除未知、无限和非法 CMTime。媒体时长、trialStart/mediaOffset 与 limit 的处理保留。

本轮在 reportTime 中读取 item.loadedTimeRanges，仅合并与实际当前位置相接的区间，减 mediaOffset 并限制试听时长，通过可选 delegate `session:updatedBuffer:` 传给 Manager。旧 mock 引擎无需实现这个可选方法。Manager 校验会话、状态和有限数值，将 bufferedTime 写入新快照后才发布；对外仍只读，不在分发后修改快照。

NSTimer 是 RunLoop 调度，不等于实际媒体时钟；CADisplayLink 对齐屏幕绘制，也不能证明音频正在前进。既有歌词 display link 只对已接受的真实 Playing 快照插值，最多外推0.25秒，遇 seeking/暂停/缓冲/后台/页面退出停止或重置。不把插值值写回 Manager，不触发音频 seek。Task 20 才做帧率、内存与功耗对比，本文没有性能提升百分比。

## 6. 进度拖动的四种时间

实际媒体时间来自 snapshot.progress；本地选择时间来自 SCScrubberView.value；全局 seek 中状态是 snapshot.seeking；媒体 seek 是否完成由音频引擎异步回调决定。

`SCPlayerProgressView` 保存上一次 session。相同会话且 slider.isTracking 时不自动覆盖滑块；`previewChanged` 仅更新当前时间/剩余时间标签，不发送请求。松手 ValueChanged 才交给 Manager.seekTo，取消手势不发送请求；新的 session 调用 cancelScrubbing，旧手势结束后不会为新歌提交旧目标。未知 duration 禁用并显示 --:--，试听使用实际资源局部时长。

Manager 使用 seekVersion + resourceGeneration 校验连续 seek、切歌后的旧 completion。页面不再把 seek 目标乐观写成真实歌词时钟。seek 失败恢复实际快照并保留错误状态；关闭页面不终止全局 seek。

## 7. 多页面列表和队列

Home/Search/Playlist 继续订阅低频通知，刷新可见项；离开 window 后跳过渲染，已有 viewWillAppear 立即恢复。Album/Artist 共用 SCCatalogDetailView，只更新可见歌曲和播放控制，不 reloadData。Library 补上播放通知，对 SCTrack 的 identifier 做当前歌曲判断；cell 首次出现也从最新快照设置状态。

业务列表用歌曲 ID；Queue 用 queueItemID（UUID）；异步引擎用会话/资源代次。相同歌曲在多个业务列表都可高亮，但 Queue 只有当前 UUID 所在 NOW PLAYING 行高亮。队列页仍只订阅低频；播放/暂停/缓冲/失败时只更新当前 cell 的图标和 accessibilityValue，不重载其图片。队列结构保留现有删除批量更新及安全完整刷新，重排前核对队列版本。复杂结构变化完整刷新是允许的，禁止的是播放时间驱动完整刷新。

模式按钮保留外观，以菜单独立控制 shuffle 与 repeat Off/All/One，避免原三态轮换丢失组合。队列页的模式文字从同一个 queueSnapshot 生成。用户意图决定播放/暂停按钮，真实 playing 决定波形/封面缩放；准备或缓冲时仍能取消播放意图，失败时沿用 togglePlayback 的 retry。

## 8. 封面、动态颜色与 Core Animation

SCArtworkImageView 继续提供 SDWebImage、尺寸降采样、generation 与复用取消；封面 callback 只把真实图交给 SCGradient，后台取色后通过 ambientToken 校验，再回主线程改现有 CAGradientLayer。没有进度到图片的依赖，没有每 tick 创建渐变图层。失败使用中性占位与默认背景。

layerClass 为 CAGradientLayer 的 view 复用根 layer；布局时用 CATransaction.disableActions 更新遮罩、进度层、shadowPath。模型层保存目标值，呈现层反映屏幕过渡值；CABasicAnimation/CATransition 属于显式动画，直接修改 layer 属性可能触发隐式动画。这里保留既有渐变动画，不增加无限循环图层。圆角、阴影、毛玻璃有渲染成本，本轮未将静态推断当作实际掉帧测量。

## 9. 自定义与交互式转场

根 Tab 持有 SCPlayerPresentationCoordinator；每次 presentFrom:sourceView: 创建一个全屏控制器，协调器仅 weak 记录 player/source，重复点击由 presentedViewController/player 检查阻止。关闭后不缓存页面，不改队列、不请求音频、不改变播放会话。

TransitioningDelegate 提供 animator 和可选 UIPercentDrivenInteractiveTransition。SCPlayerTransitionAnimator.interruptibleAnimatorForTransition: 展示时将 toView 加入 UIKit container，按 context.finalFrame 布置转场根视图；关闭时保留仍在原父级的 presenting view，不能将它搬进临时容器。真实封面位置用 convertRect:toView: 转到同一容器。临时封面快照在小/大 rect 间插值，背景/文字/控件整体淡入并轻移。对应源码只对系统容器和临时快照设置 frame，真实业务约束仍由 Masonry 管理。

UIViewPropertyAnimator 缓存在单次 animator 中，重复查询返回同一个实例，可由系统驱动交互百分比。完成时根据 transitionWasCancelled 恢复 alpha/transform/真实封面，移除 snapshot/通知 token、清空 driver、调用 completeTransition。取消不能只删除目标 view 而不恢复原 view。缺少可用源视图或快照时退化为淡入淡出；减少动态效果使用更短淡化，不做共享元素移动。

UIPanGestureRecognizer Began 创建 driver 并请求 dismiss；Changed 使用向下位移/容器高更新0～1；Ended 以30%距离或速度>900且已有3%位移判断完成，否则取消。Cancelled/Failed 取消，应用失活也取消。播放器的 canBeginDismissAtPoint 排除进度条、正在拖动和内部滚动尚未回到顶部，横向速度也不触发。歌词页是独立模态，不把它的滚动手势挂到播放器上。

转场中的低频通知监视 session：切歌时隐藏旧临时快照并恢复真实封面，避免旧封面覆盖新歌曲。订阅在完成/取消后移除。共享元素只是临时视觉层，不移动实际 Masonry 封面。

## 10. 内存、验证和后续边界

ARC 中 strong 用于生命周期所有权，weak 用于观察者、delegate、source、player、异步页面回调；动画 context/snapshot 由单次转场临时持有。Coordinator 不持有音频引擎，关闭 full player 不 stop Manager。display link 使用弱代理并在退出失活时 invalidate；通知 token 取消要与创建对应。

测试有实际的弱引用释放断言、动画取消/恢复断言，以及订阅重入/旧 session/连续 seek；这些不能替代 Xcode Memory Graph 和 Instruments。本轮是否完成真机、实际共享快照、真实手势见 QA 实测边界。Task 14 建议订阅 SCPlaybackObservation 的 Track/Progress/Controls，保留会话身份，seek 经 Manager；Task 15 可直接复用统一控制接口，但本轮不添加系统媒体权限。

## 11. 架构与流程图（17 图）

### 图1：全局播放器界面架构

```mermaid
flowchart TD
 Root[SCRootContainer] --> Tab[SCMainTabBarController]
 Tab --> Nav[三个导航控制器]
 Tab --> Mini[单一 SCMiniPlayerView]
 Tab --> C[展示协调器]
 C --> Full[SCPlayerViewController]
 Full --> M[全局 Manager]
 Mini --> M
 M --> E[真实音频引擎]
 M --> Q[队列管理器]
 M --> R[状态机]
```

### 图2：根容器与控制器

```mermaid
flowchart TD
 Root[根容器] --> Sidebar[侧栏]
 Root --> Tab[Tab 子控制器]
 Tab --> Home[首页导航栈]
 Tab --> Search[搜索导航栈]
 Tab --> Lib[资料库导航栈]
 Tab -.模态展示.-> Full[全屏播放器]
 Full -.模态展示.-> Lyrics[既有歌词页]
```

### 图3：状态分发

```mermaid
flowchart LR
 Engine[引擎带代次回调] --> Pump[主线程事件泵]
 Pump --> Snapshot[构建只读快照]
 Snapshot --> Low[低频通知]
 Snapshot --> High[进度通知]
 Low --> Obs[SCPlaybackObservation]
 High --> Obs
 Obs --> UI[差异渲染]
```

### 图4：单向数据流

```mermaid
flowchart LR
 UI[用户点击] --> Command[Manager 命令]
 Command --> Reducer[先提交 reducer 结果]
 Reducer --> Effect[执行引擎或队列 effect]
 Effect --> Snapshot[发布快照]
 Snapshot --> Render[界面渲染]
 Render -.下一次用户操作.-> UI
```

### 图5：状态差异

```mermaid
flowchart TD
 New[新快照] --> Version{版本递增?}
 Version --否--> Skip[跳过]
 Version --是--> Diff[常数次字段比较]
 Diff --> Mask[Track / Controls / Progress / Queue / Quality / Favorite / Buffer]
 Mask --> Route[按位选择渲染组件]
```

### 图6：高频实际进度

```mermaid
flowchart TD
 AV[AVPlayer 周期观察 0.25秒] --> Read[实际时间与 loadedTimeRanges]
 Read --> Guard[校验资源会话/有限数值]
 Guard --> Reuse[复用队列快照]
 Reuse --> Notify[进度通知]
 Notify --> Progress[只更新进度与缓冲]
 Notify --> Lyric[既有歌词绘制]
```

### 图7：迷你与全屏

```mermaid
flowchart LR
 M[同一 Manager 快照] --> Mini[迷你播放器]
 M --> Full[全屏播放器]
 Mini --暂停命令--> M
 Full --继续命令--> M
 Full --关闭--> Alive[全局音频继续]
```

### 图8：歌曲列表同步

```mermaid
flowchart TD
 Low[低频播放通知] --> Visible{页面在 window?}
 Visible --否--> Wait[出现时立即刷新]
 Visible --是--> Cells[仅可见 cells]
 Cells --> ID[按歌曲 ID 设置 current/playing]
 ID --> Lists[首页/搜索/资料库/三类详情]
```

### 图9：队列刷新

```mermaid
flowchart TD
 Note[低频通知] --> Same{队列 snapshot 相同?}
 Same --是--> Icon[仅当前行状态图标]
 Same --否--> Version[更新稳定 UUID 数据源]
 Version --> Delete{单条可安全删除?}
 Delete --是--> Batch[deleteRows]
 Delete --否--> Reload[结构变化完整刷新]
 Time[高频时间] -.不订阅.-> Note
```

### 图10：转场对象关系

```mermaid
flowchart TD
 Tab[Tab 强持有] --> C[Coordinator]
 C -.weak.-> Full[播放器]
 C -.weak.-> Source[迷你封面]
 UIKit[UIKit] --> Animator[单次 Animator]
 Animator --> PA[UIViewPropertyAnimator]
 Animator -.weak.-> C
 C --> Driver[交互 driver]
```

### 图11：展开动画时序

```mermaid
sequenceDiagram
 participant U as 用户
 participant C as 协调器
 participant K as UIKit
 participant A as Animator
 U->>C: 点击迷你播放器
 C->>K: present 新控制器
 K->>A: 获取 interruptibleAnimator
 A->>A: 转换封面坐标/创建快照
 A->>K: 动画完成并清理
 Note over C,K: 不发送播放命令
```

### 图12：交互式关闭

```mermaid
flowchart TD
 Pan[纵向下滑且无手势冲突] --> Begin[创建 driver 并 dismiss]
 Begin --> Update[位移除以高度]
 Update --> End{位移/速度满足?}
 End --是--> Finish[finishInteractiveTransition]
 End --否--> Cancel[cancelInteractiveTransition]
```

### 图13：取消恢复

```mermaid
flowchart TD
 Cancel[取消或应用失活] --> Context[context.transitionWasCancelled]
 Context --> Restore[恢复真实封面/alpha/transform]
 Restore --> Clean[移除快照和临时观察者]
 Clean --> Complete[completeTransition:NO]
 Complete --> Appear[didAppear 重新订阅最新状态]
```

### 图14：拖动时序

```mermaid
sequenceDiagram
 participant U as 用户
 participant V as Scrubber
 participant M as Manager
 participant E as 引擎
 U->>V: 拖动
 V->>V: 本地预览目标时间
 M-->>V: 周期进度仍到达，不覆盖 tracking
 U->>V: 松手
 V->>M: seekTo 目标
 M->>E: seek + version
 E-->>M: completion / 实际时间
 M-->>V: 发布真实快照
```

### 图15：封面取色竞态

```mermaid
sequenceDiagram
 participant P as 播放器
 participant I as ArtworkImageView
 participant G as SCGradient
 P->>I: 新 URL / generation
 I->>I: 取消旧加载
 I-->>P: 身份有效的真实封面
 P->>G: 后台取色 + token
 G-->>P: 取色结果
 P->>P: token 相同才更新现有渐变
```

### 图16：观察者生命周期

```mermaid
stateDiagram-v2
 [*] --> 未订阅
 未订阅 --> 已订阅: didAppear 注册并初次交付
 已订阅 --> 已订阅: 新版本差异渲染
 已订阅 --> 未订阅: willDisappear invalidate
 未订阅 --> 已订阅: 取消关闭后 didAppear
 未订阅 --> [*]: dealloc
```

### 图17：对象持有

```mermaid
flowchart TD
 Singleton[全局 Manager] --> Engine[生产引擎]
 Singleton --> Queue[队列]
 Page[播放器页面] --> Token[观察 token]
 Token -.弱回调.-> Page
 Center[通知中心] --> Block[通知 block]
 Block -.weak.-> Token
 Page --> Link[display link]
 Link --> Proxy[弱代理]
 Proxy -.weak.-> Page
```

## 12. 面试题与参考答案（40 题）

### 1. 如何设计全局音乐播放器？

本项目把播放生命周期放在 SCPlaybackManager.sharedManager，而不是任何 UIViewController；引擎/状态机/队列统一发布快照，Tab 拥有迷你播放器，Coordinator 只负责模态页面。关闭视图不能 stop 音频。

### 2. 为什么迷你播放器应由根容器持有？

SCMainTabBarController.setupMiniPlayer 只创建一次，不在 Home/Search/详情分别创建。三个导航栈切换只改变内容；mini 的身份、观察 token 和控制目标保持一致。

### 3. 切换页面为什么不会停止音乐？

导航控制器和播放器页面没有音频所有权；播放命令到同一个 Manager，只有显式 pause/stop 改变业务意图。页面退出仅停止自身渲染与订阅。

### 4. UIViewController 生命周期如何用于播放器？

loadView 创建 SCPlayerView，viewDidLoad 绑定一次控件；viewWillAppear 渲染最新快照，didAppear 订阅，willDisappear 取消并停 display link，dealloc 清理通知。取消交互关闭后必须允许 didAppear 恢复。

### 5. 自定义容器如何正确添加子控制器？

沿用 SCRootContainer 的 addChild/view/约束/didMove 顺序，移除执行反向 willMove:nil/remove view/removeFromParent。不要手工重做系统 Tab 内部 containment。

### 6. 安全区域与额外 inset 的区别？

safeArea 来自系统栏、刘海与容器；additionalSafeAreaInsets 是容器额外保留。旧系统 mini 只增加自己的增量，iOS26 accessory 由系统处理，不能把两者再相加。

### 7. 如何避免迷你播放器遮挡列表？

在 Tab 统一预留，而不是每个列表写死底部空白；Home 的 inset 继续基于 safeArea 变化同步。键盘覆盖时 mini 不可交互；详情仍在相同导航容器中。

### 8. 多个界面如何同步？

SCPlaybackObservation 将通知转为最新只读快照及 changes；业务列表继续低频可见项刷新。所有操作回 Manager，UI 不相互修改对方按钮。

### 9. 单一数据源具体是什么？

实际时间/状态/资源来自 Manager.snapshot，队列位置来自其中 queueSnapshot。slider.value 只在 tracking 期间代表本地选择，不能冒充实际媒体进度。

### 10. 单向数据流有什么价值？

用户命令→事件泵→reducer→effect→快照→界面，避免 mini 暂停后直接调用 full view 导致状态分叉。回调触发新命令时排队处理。

### 11. 通知与代理各在哪里使用？

引擎→Manager 使用单一 weak delegate 携带会话；Manager→多界面使用两个通知；订阅 token 对通知取消和首次交付进行封装，没有增加全局事件总线。

### 12. 如何避免重复观察者？

mini 根容器只在 setup 注册一次；full 将 token 限定在可见阶段，离开 invalidate 并置空；token.dealloc 兜底移除。不能每次 willAppear 累加 selector。

### 13. 如何避免订阅初始状态竞态？

SCPlaybackObservation 要求主线程，注册两个通知后同步 deliver 当前 snapshot；事件泵也在主线程。在同一串行执行片段里不会插入另一个主线程播放事件。

### 14. 如何做状态差异？

SCPlaybackChangesBetween 用固定数量字段与 queueSnapshot.version，初始 All、同对象0；Track/Controls/Progress 等分开。不会在0.25秒回调中遍历整个队列。

### 15. NS_OPTIONS 与 NS_ENUM 有何区别？

repeatMode 的 Off/All/One 是互斥 NS_ENUM；changes 是可组合 NS_OPTIONS，一次快照可同时含 Progress 和 Buffer。不能用 changes==Progress 代替按位判断所有组合。

### 16. 位掩码怎么使用？

用 changes & SCPlaybackChangeTrack 判断是否需要元数据更新；纯 Progress/Buffer 走 SCPlayerView 快速分支。All 是七个位的并集，方便首次完整渲染。

### 17. 如何优化高频进度？

引擎已有一个0.25秒观察者，Manager 复用 queueSnapshot；full 纯进度只更新 progressView，mini 只更新 layer宽度。进度不触发图片请求或队列 reloadData。

### 18. 为什么不能每个页面建计时器？

计时器只能说明时间流逝，不能说明 AVPlayer 前进；缓冲、试听、seek、后台会造成各页面漂移。统一使用真实媒体时钟，页面只负责必要绘制。

### 19. CADisplayLink 与 NSTimer 不同在哪里？

前者跟随屏幕刷新，适合既有歌词视觉插值；后者按 RunLoop 时间调度。两者均不是真实媒体来源。本轮保留 link 但限制外推0.25秒并在 seeking/失活停止。

### 20. RunLoop mode 有什么影响？

既有歌词 link 使用 DefaultRunLoopMode，手动滚动期间可减少逐帧工作；通知的实际媒体时间仍更新。不能为了流畅把插值变成播放业务时钟。

### 21. 为何时间必须来自 AVPlayer？

SCAVPlayerAudioEngine.reportTime 读取 currentTime/duration，包含 trial offset/limit；Manager 拒绝旧 resourceGeneration 和非法数字，页面没有权力把目标时间写成事实。

### 22. 如何处理滑块自动更新冲突？

SCPlayerProgressView 在 slider.isTracking 时保留 value，previewChanged 更新标签，松手才 send ValueChanged。session 变化 cancelScrubbing，旧 endTracking 不再提交。

### 23. UITableView 如何局部刷新？

Queue 播放状态只改当前行图标；单条安全删除用 deleteRows。复杂结构变化 reloadData 可以保守保证一致，关键是不要在每次真实进度变化时刷新队列。

### 24. 复用错图如何防止？

沿用 SCArtworkImageView 的 URL/pixel identity、generation、取消加载和 SDWebImageAvoidAutoSetImage。异步完成时再验证 identity，不因缓存很快就省略校验。

### 25. 动态颜色竞态如何防止？

SCGradient 后台计算，播放器 ambientToken 每次身份变化递增；旧 token 的结果被忽略。更新现有渐变而不是不断 addSublayer。

### 26. 自定义转场完整流程是什么？

Coordinator 作为 transitioningDelegate 提供 Animator，UIKit 传 context；Animator 在 context.containerView 插入目标、转换坐标、运行 property animator，最后清理并 completeTransition。

### 27. 转场代理与执行对象为何分开？

Coordinator 管理重复展示/源封面/交互 driver；SCPlayerTransitionAnimator 仅管理单次 context、快照和动画。音频业务不进入其中。

### 28. 共享元素如何实现？

SCMiniPlayerView/SCPlayerView 只暴露 transitionArtworkView。取临时封面 snapshot，在同一 container 坐标的小 rect 和大 rect 间插值，隐藏并最终恢复两个真实封面。

### 29. 不同坐标系如何转换？

使用 view convertRect:view.bounds toView:context.containerView，不直接把父 view 的 frame 当全局位置。转场根 view 的 frame 由 context.finalFrame 给定，属于 UIKit 必要几何。

### 30. 交互式关闭如何实现？

pan Began 建 UIPercentDrivenInteractiveTransition 并 dismiss；Changed 以translationY/height更新，Ended 根据距离/速度finish或cancel。不是简单把真实 view 下移后突然 dismiss。

### 31. 取消关闭时需要恢复什么？

context.transitionWasCancelled 决定完成结果；恢复真实封面 hidden、moving alpha和transform，移除快照与临时通知，清空 driver，completeTransition:NO。页面 didAppear 恢复订阅。

### 32. 如何处理滚动和进度条冲突？

SCPlayerView.canBeginDismissAtPoint 排除进度区域和 tracking，并要求内部 scrollView 到顶部；手势 delegate 只接受向下且大于水平速度的 pan。歌词独立模态不挂同一个 pan。

### 33. UIViewPropertyAnimator 的优势？

interruptibleAnimatorForTransition 缓存同一个实例，系统能驱动时间进度和取消，避免多次创建动画。完成清理必须与取消路径共享，不能只写成功回调。

### 34. 模型层与呈现层有什么不同？

模型层存动画目标，呈现层代表当前屏幕插值。进度/遮罩几何使用 CATransaction 禁止隐式动作；共享元素由 property animator 驱动，不靠进度通知堆动画。

### 35. 如何避免动画循环引用？

Coordinator weak 持有 player/source；Animator weak 持有 owner，完成后清空缓存 animator并移除通知。页面 blocks weak 捕获自己，display link 指向弱代理。

### 36. 如何验证控制器释放？

UIKit 检查用 autoreleasepool 外的 weak controller 断言 nil；这验证特定路径，不等于全工程无泄漏。真实呈现/取消和 Memory Graph 仍需单独验证。

### 37. 如何避免渐变层重复创建？

现有 player view 使用 layerClass，mini进度等 layer 在 setupUI 创建；layoutSubviews 只改尺寸/路径，进度回调不 addSublayer 或重复 makeConstraints。

### 38. 动画期间快速切歌怎么办？

动画订阅同一 Manager 的低频事件；session变化立即隐藏旧 snapshot并恢复真实 cover，完成后彻底移除临时观察者。转场自身不触发 prepare/play，不改变音频会话。

### 39. 如何减少掉帧？

当前采取纯进度路径、版本比较、隐藏页取消、复用图片/颜色、一次性图层约束。毛玻璃/阴影仍需真机 Instruments 测量，不能凭代码推断给出帧率提升百分比。

### 40. 为何界面与音频生命周期分离？

用户关闭全屏或换导航只应改变可视内容，歌曲/队列/seek还在 Manager。Coordinator 每次新建页面释放旧页面，音频引擎仍由全局架构持有，为 Task15 系统控制提供统一入口。

## 13. 可用于简历的描述与边界

- 基于统一 Tab 容器、全局播放管理器和不可变快照连接迷你/全屏播放器与多业务列表，隔离界面和音频生命周期。
- 通过固定字段差异比较、高低频通知分离及可见项刷新，避免播放时间更新触发封面下载、完整队列刷新和颜色重算。
- 基于 UIKit transitioning delegate、UIViewPropertyAnimator 和百分比交互驱动实现播放器共享封面过渡及下滑完成/取消恢复。
- 复用 SDWebImage 的缓存、取消与请求能力，并结合封面 generation、颜色 token、播放会话校验治理异步错位；不将第三方缓存能力描述为自研。

简历中的“验证”须附 QA 范围：模拟器用例/实际手势/真机运行分别注明；没有提供性能提升比例或未经测量的稳定帧率承诺。
