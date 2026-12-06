# Task 13 开发报告：全局播放器联动与界面状态同步

日期：2026-12-06。基线 `da5421b`。本轮仅 Task 13；不提交、不 push，不修改接口/环境配置、Podfile/lock，也不新增第三方依赖。功能已实现；自动化、构建与实际运行结果按下文分别记录，不把77项场景全部标为人工通过。

## 1. 前置任务和原架构的实际情况

| 检查项 | 开发前实际情况 | 本轮增量 |
|---|---|---|
| Manager/引擎 | 生产单例 SCPlaybackManager + 一个 SCAVPlayerAudioEngine，已有协议注入测试 | 保留，不重建 |
| 状态机/资源/队列 | Task11 reducer、资源代次/seekVersion、Task12 UUID队列与模式组合均已有 | 保留算法、控制入口及持久化 |
| 迷你播放器 | SCMainTabBarController 单一实例；iOS26 accessory、旧系统浮层 | 保留所有权；订阅差异化、键盘避让及旧系统 inset 增量 |
| 页面切换 | 音频已不依赖 Home/详情生命周期 | Library 补同步；隐藏页面减少渲染 |
| 全屏展示 | Tab 强缓存同一个 full controller；系统 coverVertical | 协调器每次新建，weak引用，UIKit共享封面/反向动画 |
| 下滑关闭 | 真实 view.transform 后按120pt/速度直接 dismiss | UIPercentDrivenInteractiveTransition，取消/恢复与手势冲突 |
| 状态分发 | 已有低频/进度两个通知，进度不重建队列 | SCPlaybackObservation + O(1) changes，比对版本并立即交付 |
| 列表 | Home/Search/Playlist/Album/Artist 已有可见项状态更新；Library缺播放观察 | Library补当前歌高亮；旧页面离窗跳过渲染 |
| 队列 | 仅低频通知，已有删除/移动/清空/UUID当前位置 | 当前行状态图标、模式文字、重排版本防护 |
| 进度交互 | tracking期间不覆盖，但目标标签不即时更新、切歌旧触摸可能提交、失败后的目标可能滞留 | 本地preview、session取消、松手才seek、结束恢复真实快照 |
| 缓冲 | 状态机有Buffering，但没有公开缓冲范围 | loadedTimeRanges→可选delegate→只读bufferedTime→缓冲层 |
| 封面/背景 | 已有SDWebImage/generation/ambientToken/后台取色 | 保留；纯进度快速路径不触碰图片/背景；转场切歌隐藏旧快照 |
| 歌词 | 基线已实现解析/时间轴/逐字绘制及弱代理display link | 只修订seek/后台/外推边界，不扩展Task14 |
| 内存 | selector通知多数有dealloc处理；full被根缓存 | 显式token取消，full不缓存，转场清理，补Manager/Catalog通知移除 |

没有发现生产业务新引入 Mock 的需求；测试引擎/fixture继续留在Tests。所有业务请求沿用Task12.5真实网络路径。

## 2. 整体设计、订阅和差异更新

架构与17张图、40题详细答案见[技术学习文档](../learning/13-Global-Player-Synchronization.md)。

SCMainTabBarController持有mini和SCPlayerPresentationCoordinator，后者weak记录源封面与full controller。用户操作统一调用Manager，状态机与引擎/队列发布不可变快照。新增SCPlaybackObservation仍依托原两个通知，不另建全局事件总线。

订阅在主线程先注册后立即读取快照；deliver先提交previous/version再回调，跳过旧版本与无差异对象，支持分发中取消/重入。token.invalidate及dealloc清理通知；页面handler弱引用自身。full在willAppear取最新，didAppear订阅，willDisappear取消；取消关闭后重新出现立即恢复，不累加观察者。

SCPlaybackChangesBetween在既有Snapshot文件中定义七类位掩码，固定次数比较session、冻结track、state/intent/error/seeking/source、progress/duration、queue version、quality/access/bitrate、favorite和buffer。没有高频遍历大队列。纯Progress/Buffer只更新进度；上一首跨3秒阈值触发Controls，避免按钮一直禁用。Manager.updatedTime不调用队列重建。

## 3. 根容器、全屏和控制状态

mini继续使用真实模型及快照，准备/缓冲/失败用现有statusMessage，按钮根据wantsPlayback而非AVPlayer.rate；失败沿用retry入口，暂停保留元信息。iOS26由UITabAccessory管理底部预留；旧系统在导航容器只增减自身reservedBottom，保留其他inset，标签栏隐藏时改锚安全区。键盘覆盖底部时mini隐藏且不拦截触摸。没有给所有页面额外写死底部高度。

full保留当前玻璃/暗色/真实封面与三行歌词设计。打开、关闭不发播放或资源请求、不清队列、不修改会话。进度/缓冲不重新触发名称动画或取色。播放器mode按钮使用独立shuffle/repeat菜单，显示列表循环及组合，队列页从同一快照显示一致模式；收藏仍由SCLibraryStore维护，音质沿用真实资源。

## 4. 实际进度、缓冲和拖动

AVPlayer原有0.25秒周期观察仍是实际时间来源；不新增页面NSTimer。reportTime读取真实loadedTimeRanges，按mediaOffset转换并只合并与当前位置相接的区间，限制试听范围；可选delegate兼容原mock。Manager拒绝旧会话、非法范围/数字，bufferedTime在快照发布前赋值，对外只读。

拖动中previewChanged只改标签；实际progress持续到达但不盖slider。松手发送seek，cancel不seek。切歌session变化立即取消本地tracking，continue/end不再为新歌提交旧目标。结束或失败后用最新真实快照恢复，未知时长禁用并显示--:--、空进度。连续seek依旧由seekVersion/resourceGeneration判定有效completion，不把目标写成实际播放时间。

既有歌词CADisplayLink只绘制，最多外推0.25秒；暂停/缓冲/seeking/后台/退出停止或重置。full与lyrics均在重新出现时读取真实快照，不提前实现新歌词时间轴或预加载。

## 5. 多列表、队列和异步图片

业务列表按歌曲ID标记同资源，Queue按UUID标记唯一当前位置；引擎/取色/图片分别使用会话、token、generation。Home/Search/Playlist隐藏时不做可见项刷新，Album/Artist共用视图仍只更新可见歌曲与控件；Library新增播放观察及首次cell配置。队列播放/暂停/缓冲/失败只更新当前图标，无图片重载；时间通知不进入队列页。结构改变沿用安全删除/必要完整刷新，移动前比对版本。

SDWebImage下载、缓存和降采样仍由SCArtworkImageView承担；真实cover失败使用中性占位。SCGradient后台取色与token保留；没有重复创建渐变层，没有每进度更新取色。没有宣称第三方缓存/合并为自研，也未提前开发Task16缓存。

## 6. 展开、反向动画和交互取消

SCPlayerTransitionAnimator实现UIViewControllerAnimatedTransitioning与interruptibleAnimatorForTransition，缓存单次UIViewPropertyAnimator。toView使用context.finalFrame；封面convertRect到containerView坐标，用临时snapshot从mini小rect到full大rect，整体背景/信息/控件淡入轻移，反向关闭同理。没有移动真实封面或改其Masonry约束。

缺少可用源/快照时退化淡化；减少动态效果缩短淡化、不做共享封面移动。完成与取消均恢复真实封面hidden、alpha/transform，移除临时snapshot和通知token，清空interaction，调用completeTransition:!cancelled。session改变时旧snapshot隐藏，展示真实新封面；不在动画里发音频命令。

手势只接受向下且大于横向速度；排除进度区域/tracking，内部scrollView不在顶部时优先滚动。Began创建UIPercentDrivenInteractiveTransition并dismiss，Changed按位移/高度更新，Ended按30%或速度>900且至少3%位移完成，其余取消；Failed/Cancelled和应用失活取消。歌词独立模态，不将歌词表格pan接入full关闭。

## 7. 内存管理与性能检查

所有者：单例→engine/queue；Tab→mini/coordinator；full→观察token和自身views；coordinator→weak player/source；动画→临时context/snapshot/animator。页面blocks弱引用，display link弱代理并invalidate；token取消移除通知，关闭页面不stop Manager。

模拟器检查有weak full controller释放断言、转场完成/取消恢复与无临时view残留断言、观察token释放后不再交付。**未执行Xcode Memory Graph/Instruments，不能据此宣称全工程零泄漏。**真实shared snapshot分支、系统手势取消、后台中断、减少动态效果等实际设备路径仍按下表标明边界。

基础性能通过代码路径/对象身份和定向测试验证：纯进度不改queueSnapshot身份、不含Track变化；无进度通知到Queue；局部层几何而非重建约束；不可见full取消订阅；现有图片组件同URL短路。没有帧率、内存峰值或提升百分比，完整基准留Task20。

## 8. 实测结果与边界

详细命令和日志节选见[Task-13-Validation.txt](Task-13-Validation.txt)。

| 测试/构建 | 结果 |
|---|---|
| 新同步XCTest | 20项通过：立即交付、取消/释放、重入、移除观察者、版本递增、旧time/buffer、重复歌曲UUID、buffer范围、非法time、3秒阈值、连续seek/切歌旧completion、模式差异、停止及新资源清除旧缓冲 |
| 原RealData XCTest | 35项通过，与新增同步用例同bundle共55项 |
| 原Queue XCTest | 52项通过 |
| 原Lyrics XCTest | 3项通过 |
| 原Music harness | 通过，含21条状态转换、重入/seek/资源/Home/映射 |
| 定向变异 | 暂时移除Buffer变化位，对应testBufferOnlyHasBufferDifference失败；原源码恢复后通过 |
| Presentation UIKit harness | 进度预览/切session取消/未知时长、8种动画完成/取消组合、页面弱引用释放、mini跨Tab同一实例通过；非真实手指手势 |
| Queue UIKit harness | 删除/移动/清空/分区通过；模式标签约束冲突已修复并重跑成功 |
| Artwork cold/warm | 通过，实际磁盘命中与清理日志 |
| 真实网络Audio | AVPlayer checks passed，时间0.25秒，真实媒体duration30秒；暂停/seek回归通过 |
| Simulator Debug | BUILD SUCCEEDED，最终构建与App实际运行通过 |
| iPhoneOS Release | BUILD SUCCEEDED，最终未签名Release产物，不是实体机运行 |
| 原RealData在线UIKit | 真实Home三行入口、四类搜索及分页、歌单/专辑/歌手、队列身份、媒体时钟、歌词与历史通过 |
| 格式/布局/配置 | scoped clang-format17 dry-run与diff --check通过；无新增原生业务约束或业务UIView固定frame，环境及依赖无差异 |

XCTest不同用例合计110（20+35+52+3），不重复累加suite摘要；UIKit harness/变异/状态表不折算成XCTest。新增UI检查用实际正式类和UIKit动画对象、模拟context做断言；它不等于真实呈现/手势全通过。

### 实际界面复验与修复

模拟器原生界面已实际操作并观察：mini打开full时保留暂停；模式菜单选列表循环后图标与队列文字一致；打开队列显示当前暂停图标；正常关闭完整返回首页/资料库；播放中切搜索和资料库仍保留同歌mini及真实推进进度；mini暂停后打开full保持暂停；暂停状态点击进度条从约29秒跳到约11秒，关闭后mini进度一致。

实际复验发现并修复两项实现缺陷：队列模式标签混用方向属性导致异常；custom dismiss不应把仍在根层级的presenting view搬进临时container，否则返回黑屏。后者加入UIKit harness父级不变断言，并再次实际打开/关闭通过。未知媒体时长从恢复进度误显满格也已修复为禁用、空进度。

原在线测试仍点击旧首页外层CollectionView，本轮适配为由UIKit正常请求的可见三行cell内部UITableView行委托，禁止测试在数据源回调外直接dequeue。完整在线回归在适配后通过。这是测试入口修订，不改正式首页点击行为。

原生拖动尝试未取得可确认的长下滑完成结果，因此不把短拖动后仍显示full单独当作交互取消通过；实际下滑完成/回弹/后台/减少动态效果矩阵仍待设备手势验收。动画context的8组合恢复断言与真实手势验收分别记录。

### 77项场景覆盖方式

| 场景编号 | 验证依据和仍需补验的范围 |
|---|---|
| 1～8 | 单例/单mini源码及UIKit身份断言；实际切搜索/资料库保留同歌与真实进度已见；导航持续播放待逐页手势；空/恢复状态代码检查 |
| 9～20 | 可控状态/订阅XCTest、真实UI打开暂停状态、独立模式菜单；多列表同歌/收藏/音质逐页手势待验 |
| 21～30 | 实际Audio媒体时钟、连续seek与旧回调XCTest、UIKit tracking/未知时长；真实拖动途中暂停/切歌/失败手势仍待验 |
| 31～38 | 原52队列用例、QueueUI删除移动清空；time不订阅队列，snapshot身份测试；自动切歌同时拖动需要设备验收 |
| 39～46 | Artwork冷暖/取消测试与既有generation/token路径；播放器真实封面实际显示；连续快切逐封面视觉待验 |
| 47～56 | 实际mini打开、正常关闭根界面恢复、模式菜单；模拟context完成/取消8组合含根视图父级不变；真实下滑完成/回弹/后台/减少动态效果全路径待手势验收 |
| 57～65 | token释放/重入/差异测试、weak页面释放、模拟转场清理；Xcode内存图和系统动画中快切仍待验 |
| 66～77 | RealData/Music/Queue/Lyrics/Artwork/Audio与双平台构建；实际真机运行、旧系统和横屏/键盘矩阵待验 |

## 9. 遗留事项和Task14建议

本轮不自动签名/安装实体机，不以历史真机通过替代当前验收；应补实体机出声/弱网/系统中断、iOS15～25的浮层与隐藏栏、iPad/横屏/动态字体/键盘矩阵、减少动态效果和真实交互取消、Memory Graph与Instruments。第三方音乐可能仅提供30秒试听，UI必须使用实际资源时长，不能拿目录总时长充当媒体时长。

已有逐字歌词是基线功能，不在Task13扩展。Task14可订阅Track/Controls/Progress并读取sessionID，所有seek仍走Manager，需另行验证歌词正文时间基准与试听偏移。Task15系统媒体信息/远程命令/后台策略继续未开发。用户本地配置保持不变，尚未提交或push。

## 10. 文件与交付

新增业务文件仅SCPlayerPresentationCoordinator.h/.m；Animator在同实现文件。Snapshot差异函数与Observer放在现有模块，不复制Manager或创建新全局总线。

学习文档包含17图、40题、实际类/方法解释和可用于简历的技术描述；路线图保留后续编号。

完整改动清单（生成报告时的工作树）：

```text
 M Spotify/Common/ViewControllers/SCCatalogDetailViewController.m
 M Spotify/Common/ViewControllers/SCMainTabBarController.m
 M Spotify/Home/ViewControllers/SCHomeViewController.m
 M Spotify/Library/ViewControllers/SCLibraryViewController.m
 M Spotify/Player/Lyrics/ViewControllers/SCLyricsViewController.m
 M Spotify/Player/Models/SCPlaybackSnapshot.h
 M Spotify/Player/Models/SCPlaybackSnapshot.m
 M Spotify/Player/Services/SCAVPlayerAudioEngine.m
 M Spotify/Player/Services/SCAudioEngine.h
 M Spotify/Player/Services/SCPlaybackManager.h
 M Spotify/Player/Services/SCPlaybackManager.m
 M Spotify/Player/ViewControllers/SCPlaybackQueueViewController.m
 M Spotify/Player/ViewControllers/SCPlayerViewController.m
 M Spotify/Player/Views/SCMiniPlayerView.h
 M Spotify/Player/Views/SCMiniPlayerView.m
 M Spotify/Player/Views/SCPlaybackQueueCell.h
 M Spotify/Player/Views/SCPlaybackQueueCell.m
 M Spotify/Player/Views/SCPlaybackQueueView.h
 M Spotify/Player/Views/SCPlaybackQueueView.m
 M Spotify/Player/Views/SCPlayerControlsView.m
 M Spotify/Player/Views/SCPlayerProgressView.m
 M Spotify/Player/Views/SCPlayerView.h
 M Spotify/Player/Views/SCPlayerView.m
 M Spotify/Player/Views/SCScrubberView.h
 M Spotify/Player/Views/SCScrubberView.m
 M Spotify/Playlist/ViewControllers/SCPlaylistDetailViewController.m
 M Spotify/Search/ViewControllers/SCSearchViewController.m
 M Spotify/Spotify.xcodeproj/project.pbxproj
 M SpotifyClone_Development_Roadmap.md
 M Tests/RealData/SCRealDataUIChecks.m
?? Spotify/Player/Presentation/SCPlayerPresentationCoordinator.h
?? Spotify/Player/Presentation/SCPlayerPresentationCoordinator.m
?? Tests/Presentation/SCPlaybackSynchronizationTests.m
?? Tests/Presentation/SCPlayerPresentationChecks.m
?? Tests/Presentation/run-tests.sh
?? Tests/Presentation/run-ui-checks.sh
?? docs/learning/13-Global-Player-Synchronization.md
?? docs/qa/Task-13-Global-Player-Synchronization.md
?? docs/qa/Task-13-Validation.txt
```
