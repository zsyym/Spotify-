# Task 15：后台播放、锁屏控制与原生灵动岛适配

实现入口：`Spotify/Player/System/SCSystemPlaybackCoordinator.h/.m`，由 `Spotify/AppDelegate.m` 进程级持有。音频会话继续由 `Player/Services/SCAVPlayerAudioEngine.m` 管理；中断上下文、显式系统模式事件与重置复用 `SCPlaybackManager`；系统只消费 `SCPlaybackSnapshot`。

## 实现与源码导读

- **生命周期**：AppDelegate 创建系统适配器但不主动播放；SceneDelegate 保持窗口职责。前后台、非活跃、挂起和终止不是同一状态。两份实际plist声明audio，工程标记Background Modes，未改证书。
- **音频会话**：引擎reconcile在Ready且有播放意图时使用Playback/Default/0；sessionActive防止重复激活。pause/stop/fail释放，NotifyOthersOnDeactivation礼让其他音频。激活错误进入原错误链，停用错误保留lastSessionError。未增加录音/混音选项。
- **事件与意图**：beginSystemInterruption保存会话与意图版本，内部暂停；end检查ShouldResume与相同上下文。中断期间play保守拒绝立即播放，需要有效结束恢复或用户之后重新点击；pause增加意图版本。系统事件不绕过enqueue。
- **媒体重置**：resetSystemMediaServices使旧资源与Seek版本失效，保留queue/progress，重建同一引擎内部Player及KVO。不会无限自动重试，也不自动恢复；再次播放重新解析可过期资源。
- **MediaPlayer**：render发布真实标题/歌手/专辑、实际可播放时长、局部媒体进度和真实rate。控制状态/歌曲/封面/Seek变化即时发布，普通周期最多5秒校准；系统用时间和rate外推。
- **远程命令**：8种命令保存target token，回调转主线程；Seek校验有限时间和实际范围。shuffle/repeat用显式赋值，不靠重复toggle；enabled遵守当前内容与队列可用性。成功返回代表已接受，不能等同异步音频成功。
- **封面**：SCArtworkCache的SDWebImageManager、512缩略上下文、MPMediaItemArtwork。identity=歌曲ID+session+URL，再加generation；取消与身份校验并用。失败复用统一中性占位，Artwork回调不访问网络。
- **后台刷新**：SCPlaybackObservation默认暂停UI交付，系统订阅明确选择后台交付；前台重新读取最新快照。歌词的displayLink、延迟滚动停用；引擎真实观察与队列继续运行。
- **断点**：复用SCPlaybackQueueStore后台串行JSON与原子写入，保存队列/条目/位置/模式/quality/时间戳。已有10秒检查点与状态变化保存，不每250ms写盘；重启不自动播放，不保存资源URL/凭据。

## 系统能力与边界

原生灵动岛由系统媒体会话驱动，不自建页面、不强制显示、不自绘波形。后台音频不是保活工具，强制结束不继续播放。UIKit程序探针和合成事件是已执行证据；真机锁屏、真实中断、蓝牙、AirPlay及灵动岛均待硬件验收。未来缓存任务未实现。

官方依据：[AVAudioSession](https://developer.apple.com/documentation/avfaudio/avaudiosession)、[中断处理](https://developer.apple.com/library/archive/documentation/Audio/Conceptual/AudioSessionProgrammingGuide/HandlingAudioInterruptions/HandlingAudioInterruptions.html)、[媒体服务重置](https://developer.apple.com/documentation/avfaudio/avaudiosession/mediaserviceswereresetnotification)。当前部署目标iOS15、构建SDK26.2，使用该SDK可用的中断通知，不以网上更高版本API替换当前构建接口。

## 14张实现流程图

### 1. 整体系统架构

```mermaid
flowchart TD
 System[锁屏 控制中心 耳机 灵动岛] --> Adapter[SCSystemPlaybackCoordinator]
 Adapter --> Manager[SCPlaybackManager enqueue]
 Manager --> State[原全局状态机]
 State --> Queue[播放队列]
 State --> Engine[SCAVPlayerAudioEngine]
 Engine --> Snapshot[真实快照]
 Snapshot --> Adapter
 Snapshot --> UI[播放器和歌词]
```

### 2. 音频会话生命周期

```mermaid
stateDiagram-v2
 [*] --> Inactive
 Inactive --> Active: Ready且wantsPlayback 激活成功
 Active --> Inactive: pause stop fail end
 Inactive --> Error: 激活失败
 Error --> Inactive: 用户重试
```

### 3. 应用前后台

```mermaid
stateDiagram-v2
 Foreground --> Inactive: resignActive
 Inactive --> Background: didEnterBackground
 Background --> Foreground: didBecomeActive
 Background --> Terminated: 系统或用户终止
```

### 4. 后台播放

```mermaid
flowchart LR
 Background[进入后台] --> Save[保存断点]
 Background --> Audio[保留真实音频和队列]
 Background --> StopUI[抑制UI交付 停歌词视觉刷新]
 Audio --> Natural[自然结束按原队列策略切歌]
```

### 5. Now Playing更新

```mermaid
flowchart TD
 Snapshot[新快照] --> Gate{结构变化 或5秒校准}
 Gate -->|是| Info[真实元信息和rate]
 Gate -->|否| Skip[不重建字典]
 Info --> Center[MPNowPlayingInfoCenter]
```

### 6. 远程命令

```mermaid
flowchart LR
 Event[MPRemoteCommandEvent] --> Accept[检查存活和内容]
 Accept --> Main[异步主队列]
 Main --> Validate[检查类型 范围 队列]
 Validate --> Manager[manager业务入口]
 Manager --> Snapshot[最终快照]
```

### 7. 原生灵动岛

```mermaid
flowchart TD
 AV[AVPlayer实际音频] --> Session[Playback会话与audio声明]
 Session --> Media[Now Playing加Remote Commands]
 Media --> OS[iOS原生媒体展示]
 OS --> Island[支持机型的原生灵动岛 待真机验收]
```

### 8. 锁屏Seek

```mermaid
sequenceDiagram
 participant S as 系统进度条
 participant C as 系统适配器
 participant M as PlaybackManager
 participant E as 音频引擎
 S->>C: positionTime
 C->>M: 合法局部时间seekTo
 M->>E: 版本化异步Seek
 E-->>M: 真实时间及有效完成
 M-->>C: 新快照校准系统进度
```

### 9. 中断上下文

```mermaid
stateDiagram-v2
 Playing --> Interrupted: 记录session和intent 暂停
 Interrupted --> Playing: ShouldResume且上下文未变
 Interrupted --> Paused: 用户暂停 切歌 或不建议恢复
 Paused --> Playing: 用户之后点播放
```

### 10. 耳机拔出

```mermaid
flowchart TD
 Route[路由变化] --> Old{OldDeviceUnavailable}
 Old --> Private{旧路由为私人耳机}
 Private --> New{新路由外放或空}
 New --> Pause[manager.pause]
 Old -->|否| Ignore[忽略 不自动恢复]
```

### 11. 媒体服务重置

```mermaid
flowchart LR
 Lost[媒体服务丢失] --> Pause[取消资源 暂停 阻止播放]
 Reset[重置通知] --> Cleanup[失效旧attempt和Seek 清理对象]
 Cleanup --> Player[同一引擎重建Player和KVO]
 Player --> Restored[保留队列断点 等用户播放]
```

### 12. 封面竞态

```mermaid
sequenceDiagram
 participant C as 系统适配器
 participant I as SDWebImage
 C->>I: A封面 generation1
 C->>I: 取消A 请求B generation2
 I-->>C: B完成 身份匹配采用
 I-->>C: A迟到 代次不符丢弃
```

### 13. 歌词恢复

```mermaid
flowchart LR
 Back[非活跃] --> Stop[停displayLink与延迟滚动]
 Front[前台] --> Snap[观察者重读最新快照]
 Snap --> Map[Task14媒体映射]
 Map --> Binary[游标或二分定位]
 Binary --> Paint[恢复高亮]
```

### 14. 断点持久化

```mermaid
flowchart LR
 Trigger[状态变化 后台 10秒检查点] --> State[queue progress source quality savedAt]
 State --> Store[SCPlaybackQueueStore串行JSON原子写入]
 Store --> Launch[重启安全恢复元数据]
 Launch --> Paused[保持暂停 用户操作后重新取资源]
```

## 45道面试题及源码参考答案

1. **iOS 如何实现后台音乐播放？**

本项目由 Info.plist 的 UIBackgroundModes=audio、SCAVPlayerAudioEngine 的 Playback 会话和真实 AVPlayer 共同提供条件。SCSystemPlaybackCoordinator 在 AppDelegate 中持有，页面销毁不销毁音频引擎；实际锁屏持续播放必须真机验收。

2. **Background Modes 的作用是什么？**

后台声明允许系统为实际音频播放提供后台执行机会。Debug 使用 Config/Info-Local.plist，Release 使用 Info.plist，两份都添加且只有 audio，不改变签名或其他权限。

3. **后台音频播放与后台保活有什么区别？**

本项目只播放用户选择的真实媒体，不用静音文件、无限任务或后台循环保持进程。系统随时可以因资源、权限或终止进程而停止播放，不能承诺永久后台运行。

4. **应用进入后台后一定会立即挂起吗？**

进入后台与挂起是不同阶段；符合音频条件的实际播放可以继续。当前代码不在 sceneDidEnterBackground 暂停，只沿用后台通知保存断点并停止界面刷新。

5. **AppDelegate 与 SceneDelegate 有什么区别？**

AppDelegate 拥有进程级系统适配器，SceneDelegate 继续管理窗口与导航。系统媒体会话不能绑定一个歌词页或 Scene 短暂可见状态，否则页面切换会丢失控制。

6. **AVAudioSession 的作用是什么？**

AVAudioSession 协调应用与系统音频的类别、焦点、路由和激活。实际配置仍集中在 SCAVPlayerAudioEngine.reconcile/deactivateSession，系统适配器不重复设置类别。

7. **AVAudioSession 与 AVPlayer 有什么区别？**

AVPlayer 解码、缓冲和推进媒体时间；AVAudioSession 决定音频环境与路由。后台声明、会话和播放器三者缺一都不能用一个计时器补足。

8. **常见音频会话类别有哪些？**

Playback 适用于媒体播放，Ambient 可混合且受静音影响，PlayAndRecord 面向输入输出。这里没有录音业务，不添加录音权限或通话类别。

9. **为什么音乐播放器使用 Playback 类别？**

Playback 适合以用户选择的音乐为主要输出，并支持合规的后台播放。引擎使用 ModeDefault 和 options=0，避免默认混音。

10. **Category、Mode 和 Options 有什么区别？**

Category 定义业务音频类型，Mode 调整相应场景策略，Options 定义附加行为。引擎保持 Playback/Default/0，不盲加录音蓝牙选项。

11. **音频会话应该什么时候激活？**

只有资源已准备且 wantsPlayback 时，引擎 reconcile 才激活。首页请求、AppDelegate 创建适配器或恢复队列均不抢音频焦点，sessionActive 避免重复激活。

12. **音频会话应该什么时候停用？**

当前策略在显式暂停、停止、失败或自然结束时释放音频会话，并在下次真实播放前激活。它牺牲暂停后的保留焦点以礼让其他音频，不在每次周期进度回调切换激活。

13. **NotifyOthersOnDeactivation 有什么作用？**

停用时使用 NotifyOthersOnDeactivation 提示系统其他音频可恢复，不保证其他应用一定播放。停用错误保留在引擎 lastSessionError 并记录日志，激活失败进入原有引擎错误链。

14. **如何处理电话来电造成的音频中断？**

系统适配器监听 InterruptionNotification 并转入 manager.beginSystemInterruption。管理器保存中断前意图、sessionID和意图版本，内部暂停后在结束时执行受控恢复。

15. **ShouldResume 是否意味着必须恢复播放？**

ShouldResume 只是建议。endSystemInterruptionShouldResume 还要求中断前想播放、同一会话、意图未改变；任一不满足就维持暂停。

16. **如何区分用户暂停与系统中断？**

没有新增一套播放器状态机；管理器用独立 systemInterrupted 上下文记录系统暂停来源。中断期间用户 pause 即使已有暂停状态也增加 intentVersion，使旧恢复资格失效。

17. **如何处理中断期间切歌？**

切歌会改变现有播放会话，旧 interruptionSession 无法匹配。中断期间禁止真正 engine.play，结束后也不会用歌曲甲的恢复资格自动播放歌曲乙。

18. **如何监听音频路由变化？**

系统适配器只注册一次 RouteChangeNotification，在主线程读取 reason、previousRoute 和 currentRoute。不是任意路由变动都暂停，只处理私人输出丢失且输出回到扬声器/听筒或暂时空路由。

19. **如何实现耳机拔出自动暂停？**

识别旧输出 Headphones、BluetoothA2DP/HFP/LE，再检查新输出。条件满足调用 manager.pause，避免直接操作 AVPlayer 或仅凭 OldDeviceUnavailable 就误伤 AirPlay 切换。

20. **为什么耳机重新连接后不应该自动播放？**

新设备连接不是用户播放意图。当前实现不在 NewDeviceAvailable 调用 play，因此重新连接耳机仍由用户决定恢复。

21. **如何支持蓝牙耳机播放控制？**

蓝牙和 AirPods 的媒体按键由系统转成 MPRemoteCommandCenter 事件。这里接入 play/pause/toggle/previous/next，不使用 CoreBluetooth 重建媒体控制协议。

22. **如何实现 AirPlay？**

SCPlayerView 在设备入口内嵌 AVRoutePickerView，子视图位置使用 Masonry。真实设备发现与输出协议交给系统；没有可用 AirPlay 接收器时不得声称传输验证通过。

23. **如何处理媒体服务重置？**

媒体服务丢失先取消资源、暂停并保留断点；resetSystemMediaServices 清理旧观察者与对象，再通过同一个引擎对象重建 AVPlayer。重置后恢复队列元数据并要求用户点播放重新解析资源，不自动重启音频。

24. **MPNowPlayingInfoCenter 的作用是什么？**

它是发布系统媒体元信息的出口，驱动系统锁屏、控制中心和原生媒体展示。SCSystemPlaybackCoordinator.render 只消费统一快照，不另维护媒体进度。

25. **如何实现锁屏歌曲信息展示？**

用 track.title/artistName/albumTitle、实际 duration/progress/rate 填入系统字段。未知时长不伪造，缓冲/暂停/Seek 时 rate 为零，失败或无歌曲清空无效信息。

26. **如何实现锁屏真实封面展示？**

loadArtwork 使用 SCArtworkCache.manager，即已有 SDWebImage 缓存和下载管理器，提供512像素缩略上下文。回调校验歌曲+session+URL组成的 identity 和 artworkGeneration，然后更新系统封面。

27. **MPMediaItemArtwork 的作用是什么？**

它把已解码图片交给系统，请求回调只返回已有 UIImage。不会在 Artwork requestHandler 里发网络请求，也不会每个进度 tick 重建 Artwork。

28. **MPRemoteCommandCenter 的作用是什么？**

它是系统控制适配入口，而非第二个业务控制器。registerCommand 保存8个 target token，start 幂等，stop 逐个 removeTarget，并用 weakSelf 解除环引用。

29. **如何实现锁屏播放与暂停？**

远程回调不假设主线程，先返回接受状态，再投递主队列调用 manager.play/pause。无当前内容时返回 NoSuchContent；最终播放成功与否由快照显示。

30. **如何实现锁屏进度跳转？**

事件必须是 MPChangePlaybackPositionCommandEvent，positionTime 需有限、非负且在实际可播放 duration 内。调用既有 manager.seekTo，复用 Task11/13 的 session/seekVersion 防止旧 completion 覆盖。

31. **为什么不需要每秒更新完整 Now Playing 字典？**

系统可以用 elapsedTime 与 playbackRate 外推进度。render 对结构变化立即更新，其余最多每5秒校准一次，不在250ms周期事件中重建完整字典。

32. **系统如何根据播放速率推算播放进度？**

例如 elapsed=10、rate=1，系统在两秒后可显示约12秒。暂停或缓冲 rate=0 后停止外推，恢复或Seek完成重新用真实媒体时间校准，而非用 wantsPlayback 冒充实际播放。

33. **如何解决快速切歌导致锁屏封面错位？**

artworkIdentity 包含歌曲ID、session及URL，异步完成还检查代次与当前session。取消旧图片任务只是减少工作，身份校验才是避免旧封面覆盖的最后保障。

34. **Objective-C 如何适配原生媒体灵动岛？**

通过 AVPlayer、Playback 音频会话、后台 audio、Now Playing 和 Remote Command 让系统识别原生媒体会话。没有专用灵动岛 View，是否实际显示仍由支持机型上的系统决定。

35. **原生灵动岛是否可以自定义布局？**

不能。应用提供媒体和控制信息，系统绘制原生布局、波形及展开形式；本项目不使用私有API或强占展示。

36. **为什么不需要为原生媒体灵动岛创建 Widget Extension？**

当前需求是系统媒体展示，媒体会话本身就是系统入口，不是自定义实时活动。项目没有新增扩展target或其他语言文件。

37. **如何将系统播放命令接入全局状态机？**

所有系统动作映射到 SCPlaybackManager 的既有 play/pause/skipBy/seekTo 或显式 shuffle/repeat 方法，仍经 enqueue 和原状态机。系统层不持有AVPlayer实例。

38. **如何避免后台歌词刷新浪费资源？**

SCPlaybackObservation 默认抑制非活跃状态的界面交付；系统适配器单独设置 deliversInBackground=YES。歌词已有displayLink停用，本阶段再让待恢复滚动任务在后台失效。

39. **如何恢复前台歌词位置？**

前台通知让界面观察者丢弃旧比较基准并读取 manager.snapshot。Task14协调器从最新真实时间重定位，保留已解析歌词，不用后台timer累加进度。

40. **如何持久化播放断点？**

复用 SCPlaybackQueueStore 串行原子JSON写入；publish/暂停/Seek与后台保存，进度每10秒变化才检查点。新增quality偏好，重启只恢复元数据和位置，不保存签名URL或音频对象。

41. **如何避免系统通知重复注册？**

start 检查 started；通知只由进程级适配器统一注册，stop/dealloc removeObserver。页面重复进入不重新创建生产系统适配器。

42. **如何避免远程命令处理器循环引用？**

命令中心持有block，block弱引用适配器，适配器保存token供移除。生命周期测试验证重复start仍8项，stop后0项及对象释放。

43. **如何解决系统事件与用户操作之间的异步竞态？**

复用sessionID/resourceGeneration/intentVersion/seekVersion，所有写入在manager主线程事件隔离中。旧媒体事件、旧封面与旧资源分别经过相应身份检查，不能仅依靠多个无关联BOOL。

44. **哪些系统音频能力需要真机验证？**

真实电话中断、锁屏后台播放、AirPods/蓝牙、AirPlay以及原生灵动岛必须真机验证。模拟器只证明编译、适配器调用与可控事件行为，不替代这些硬件验收。

45. **为什么应用被强制结束后无法继续普通后台播放？**

普通后台音频没有在强制结束后继续运行应用代码的权利。项目不尝试绕过系统限制，用户再次启动后从安全断点恢复，但必须主动播放。

## 实际简历描述

基于既有AVPlayer与全局状态机接入后台音频、系统媒体元信息及统一远程控制；通过中断上下文、会话和意图版本治理系统事件恢复竞态；复用SDWebImage和多重身份校验处理异步系统封面；以低频系统校准和UI后台抑制降低无意义刷新。原生灵动岛实际展示与后台锁屏稳定性未经真机验收，不写入已验证成果，也不虚构性能比例。
