# Task 15：后台播放、锁屏控制与原生灵动岛适配开发报告

2026-12-06；仅Task15，未自动提交/推送，未开发Task16。代码接入和自动化验证已实施，真实电话、锁屏后台持续播放、蓝牙、AirPlay和原生灵动岛仍需硬件验收，不能以模拟器结果替代。

## 1. 前置完成情况与源码分析

Task10的真实AVPlayer、Task11的主线程事件队列/状态机与用户意图、Task12队列/JSON断点、Task11.5 SDWebImage、Task13快照联动/转场、Task14动态歌词均存在。引擎已经设置Playback，但plist无audio声明，无NowPlaying或RemoteCommand，也无系统中断/路由治理。SceneDelegate没有后台pause，页面不拥有引擎；已有10秒断点检查与后台保存。问题是系统接口缺失而非需要重建播放器。

## 2. 原系统播放问题

缺后台能力声明、系统元信息/命令和媒体服务处理；中断后无法可靠区分用户暂停，输出入口仍是假提示；UI快照订阅在后台继续交付。没有新增第二套引擎/队列/状态机，会话设置仍集中在原引擎。

## 3. 架构

AppDelegate持有SCSystemPlaybackCoordinator：系统通知/远程命令→主队列→SCPlaybackManager.enqueue→原状态机/队列/引擎→SCPlaybackSnapshot→UI及系统元信息。歌词不接管系统媒体事件。

## 4. 新增文件

`Spotify/Player/System/SCSystemPlaybackCoordinator.h/.m`；`Tests/System/SCSystemPlaybackTests.m`、`SCSystemPlaybackUIChecks.m`、`run-tests.sh`、`run-ui-checks.sh`；本报告、Task-15-Validation.txt及学习文档。

## 5. 修改文件

AppDelegate.m；Info.plist与Config/Info-Local.plist；SCAVPlayerAudioEngine.m、SCAudioEngine.h、SCPlaybackManager.h/.m；SCPlayerView.m及SCPlayerViewController.m；SCLyricsView.m；project.pbxproj；根路线图。未改网络环境、Pods、签名或开发者账号。

## 6. 后台音频配置检查

Debug/Release两种实际plist均只有UIBackgroundModes.audio；project增加Background Modes标记。编译产物另行读取验证，不仅检查源plist。没有静音保活、无限后台循环或额外权限。

## 7. AVAudioSession统一管理

继续由SCAVPlayerAudioEngine.reconcile设置Playback/Default/options0并激活，系统适配器不重复配置。不盲加录音蓝牙或混音选项。激活失败按原SCAudioSession错误链进入管理器，停用NSError保留lastSessionError并记录。

## 8. 激活与释放

资源Ready、有播放意图且未started才激活；sessionActive防止重复激活。暂停/停止/结束/失败释放，使用NotifyOthersOnDeactivation。App启动和资源请求不提前占焦点。

## 9. 后台生命周期

后台不调用pause，不新建音频引擎；自然切歌/随机/循环继续交给原队列。用户暂停后不会因为前台通知而播放，终止后不承诺继续。系统适配器为进程级，播放器页面可销毁。

## 10. 锁屏媒体信息

render从真实快照构建标题、歌手、专辑、媒体类型、队列位置、实际局部duration/progress与rate；未知时长不填假数，失败/空队列清空系统信息。

## 11. 专辑封面

SCArtworkCache.manager复用SDWebImage，512缩略上下文控制图像尺寸。MPMediaItemArtwork回调只返回已有UIImage，失败使用统一SCImagePlaceholder。不重复实现下载器或在Artwork回调联网。

## 12. Now Playing更新策略检查

歌曲/状态/时长/速率/Seek与封面变化立即发布，纯周期时间最多5秒校准一次；系统依rate外推进度。暂停/缓冲/Seek速率为0，不以wantsPlayback替代实际playing。模拟器已检查高频时间不改完整字典。

## 13. 系统远程命令

play/pause/toggle/previous/next/seek/shuffle/repeat共8种。start幂等、保存token、stop精确removeTarget；弱引用避免环。命令回调可能在后台线程，异步进入主线程，不阻塞网络；成功仅代表接受，无内容返回NoSuchContent，最终结果由快照提供。启用状态遵守队列和可Seek能力。

## 14. 控制中心

与锁屏、耳机共用MPRemoteCommandCenter，全部调用管理器业务方法，没有直接操作Player。循环/随机采用显式模式赋值，重复系统事件不会意外toggle两次。

## 15. 锁屏Seek

仅接受正确事件类型、有限非负时间及实际可播放范围内的位置。复用manager.seekTo、session/seekVersion；暂停Seek不擅自play，试听以局部时间范围计。错误与旧回调沿用原机制。

## 16. 原生灵动岛适配结果

已提供原生媒体识别条件，没有独立View、扩展或实时活动。实际展示时机、封面、波形、展开控制由iOS决定；**未做支持机型真机验收，不声称灵动岛已实测显示**。

## 17. 系统中断检查

beginSystemInterruption记录中断前意图、会话、内部暂停后的intentVersion；重复begin幂等。end须同时满足ShouldResume、原本有意图、会话相同、意图未变。用户pause即使已暂停也使旧资格失效。中断期间play不立即激活；不满足恢复条件维持暂停，用户可之后主动播放。

## 18. 路由变化

只处理OldDeviceUnavailable，检查旧输出私人耳机与新输出扬声器/听筒或暂时空路由，才调用manager.pause；其他路由变化不盲停。重新连接不自动播放。真实路由拓扑需要硬件验收。

## 19. 蓝牙/AirPods

系统媒体按键映射到上述统一命令，不引入CoreBluetooth。代码条件已接入，实际锁屏/后台按键和设备断开矩阵待验。

## 20. AirPlay

SCPlayerView现有设备按钮内添加AVRoutePickerView，setupUI创建，setupConstraints用Masonry；不伪造列表或调用私有方法。实际发现/传输/切换等待可用接收器验证。

## 21. 媒体服务丢失与重置

丢失时取消资源、暂停并阻止播放；重置时失效旧attempt和seekVersion，清理PlayerItem/周期观察/KVO，通过同一个引擎实例重建Player。保留队列和断点、清除旧资源，明确错误提示“点击播放重试”；不自动重新播放或无限重试。系统通知保持一次注册。

## 22. 后台UI和歌词

SCPlaybackObservation新增deliversInBackground，默认抑制非活跃界面交付；系统订阅明确开启。前台重读快照，Task14媒体映射/游标/二分重定位。歌词后台使延迟恢复任务失效，已有displayLink停用继续保留；不创建后台歌词计时器。

## 23. 断点持久化检查

复用SCPlaybackQueueStore串行原子JSON，原有状态变化保存、后台flush及10秒进度检查点。新增quality偏好读写，恢复队列/位置/模式/来源，保持暂停，首次用户播放重新请求资源。没有保存AVPlayer、会话对象、签名URL或凭据。真实跨进程终止/重启人工矩阵待验，原队列自动化恢复测试保留。

## 24. 异步竞态

中断session/intent、原资源generation/Seek版本、封面identity/generation、命令生命周期commandGeneration分别约束异步结果。旧命令在stop/start后不得执行；旧封面即使取消后到达仍需校验。没有用UI状态替代播放状态真相。

## 25. 内存管理检查

系统命令弱引用、保存并移除token；通知stop/dealloc清理；封面取消且版本失效。模拟器检查适配器释放，原播放器页面释放回归通过。未进行真机Memory Graph/Allocations，不虚构内存比例。

## 26. 单元测试检查

新增13项系统管理器XCTest，覆盖允许/拒绝恢复、主动暂停、切歌、重复begin/end、原先暂停、媒体重置/旧时间、shuffle/repeat幂等与非法模式。与35项真实数据、20项同步一起运行68项；歌词28项算法+18项同步竞态、队列52项另行回归。总计166个执行方法，不把65个需求场景声称为65个独立通过测试。本地AVPlayer回归通过；在线探针在资源接口前置校验退出（exit3），未验证本次网络音频播放，不将其记为成功。实际输出见验证记录。意图判断变异应触发测试失败后恢复原文件，防止只测实现表面。

## 27. 模拟器编译运行检查

Debug模拟器构建、系统MediaPlayer程序探针和原8种播放器转场组合检查；主应用安装启动冒烟。独立探针直接调用适配入口，不代表完成真实锁屏触摸验收。

## 28. 真机构建检查

iPhoneOS Release未签名构建；不改签名。成功仅代表目标编译链接，不等于安装到设备或通过硬件能力验收。

## 29. 65场景验收映射与真机待验

| 场景 | 自动化/源码证据 | 实际设备限制 |
|---|---|---|
| 1—10 后台播放 | audio产物、生命周期不暂停、原引擎/队列回归 | 锁屏持续播放、多次前后台、后台网络及终止实际矩阵待验 |
| 11—24 系统媒体 | 模拟器元信息/时长/rate/节流/注册/清理；原Seek与会话测试 | 锁屏和控制中心真实触摸、封面快速切歌视觉待验 |
| 25—32 原生灵动岛 | 系统媒体会话接入；无自定义UI | 支持机型展示/展开/跨应用切换全部待真机验收 |
| 33—41 中断与重置 | 新13项可控事件及旧attempt治理，真实音频回归 | 电话/助手/激活失败注入、设置中Reset Media Services真机待验 |
| 42—49 路由与耳机 | 路由条件源码、统一命令、原生picker | 有线/蓝牙/AirPods/AirPlay设备矩阵待验 |
| 50—55 生命周期与断点 | 订阅后台门控、歌词取消、原持久化/恢复及quality字段 | 真机冷启动与挂起边界待验 |
| 56—65 回归 | 音频、55项既有同步/数据、52队列、46歌词、构建与布局扫描 | 实机安装与硬件运行待验 |

## 30. 技术知识总结

学习文档按实际路径讲解应用生命周期/挂起、会话类别与焦点、MediaPlayer、系统状态上下文、GCD与版本校验、封面缓存、后台UI节流和断点。实际代码、系统提供能力与未来拓展分开。

## 31. 面试题

学习文档提供45题，结合实际类和方法解释设计、边界、异步与设备限制，未加入其他语言或自定义实时活动教程。

## 32. 学习文档

[15-Background-Playback-and-Dynamic-Island.md](../learning/15-Background-Playback-and-Dynamic-Island.md)，含14张Mermaid架构/流程图。

## 33. 实际简历描述

在既有全局状态机中接入系统后台音频/锁屏媒体信息与统一远程命令；以会话和意图版本治理中断恢复，复用SDWebImage与封面代次检查防错位；后台UI抑制与低频系统时间校准减少无意义刷新。真机稳定性与灵动岛实际展示未经验证，不写成已验收成果，不写虚构性能提升比例。

## 34. 遗留与风险

真机列表详见第29节；未知错误不自动无限恢复，媒体服务重置要求用户播放；暂停释放会话是当前策略。现有Pods部署目标/头文件警告不在本任务改动范围。系统依旧掌握后台调度和媒体界面展示。按code-review-and-quality五维复核，修复了循环队列末端下一首启用状态、失效命令生命周期、旧设备入口占位动作等问题；意图条件变异触发预期失败，原代码恢复后测试通过。此为源码自查，不声称独立人工复核。未进行完整耗电/帧耗时分析，留Task20。

## 35. Task16建议与边界

后续自研线程安全内存缓存可替换当前业务缓存实现，但不可绕过SDWebImage或重建播放器。保留歌词cacheKey/cost/版本和真实状态接口。本任务未新增Swift文件、SwiftUI页面、ActivityKit、WidgetKit、Widget Extension、App Intents或自定义实时活动；未新增第三方依赖，未自动Git提交/推送。

## 后续真机 API 排查补充（2026-12-07）

发现本地后端未运行，现有启动脚本默认仅监听回环；以单次进程HOST=0.0.0.0启动后，Mac回环/局域网业务接口均正常，用户确认iPhone Safari能显示JSON。真机Debug未签名构建与产物API/ATS/本地网络声明检查通过；未改项目网络环境或提交个人地址。这只验证局域网HTTP可达，不能替代App权限、网络音频、锁屏或灵动岛验收，前述在线音频失败保留为当时结果。
