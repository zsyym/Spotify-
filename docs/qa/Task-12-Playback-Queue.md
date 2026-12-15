# Task 12 开发报告：播放队列管理与随机播放

日期：2026-12-02。范围仅 Task 12；未提交 Git、未推送 GitHub、未修改接口/环境配置。实现与本地自动化验证已完成；远端真实音乐、实体设备及部分手势体验仍待验收。

## 1. 前置任务实际情况

源码中已有 Task 10 的 `SCAVPlayerAudioEngine/SCAudioEngine`、Task 11 的 `SCPlaybackReduce`、主线程事件泵、会话/资源代次与不可变播放快照，以及 Task 11.5 的 `SCArtworkImageView/SCArtworkCache` 与 SDWebImage。本次保留引擎、资源解析、状态转换表和图片加载架构，没有重新实现它们。实际音频与图片回归见第 20～23 节；历史文档中曾通过的远端测试不能替代本轮结果。

## 2. 原队列的问题与已有能力

原 `SCPlaybackManager` 持有歌曲数组、原始数组、源索引洗牌映射与当前索引。已有固定当前歌曲的 Fisher-Yates，也能在静态队列中恢复重复歌曲的源位置，不能把它误报为“完全没有随机算法”。缺少稳定条目身份、独立模型测试、真实访问历史、优先 FIFO、动态编辑、持久化和组合播放模式；队列页面只有只读展示。开发前十五项分析见[学习文档第 1 节](../learning/12-Playback-Queue-and-Shuffle-Algorithm.md)。

## 3. 本次架构

独立 `SCPlaybackQueueManager` 决定播放条目，`SCPlaybackManager` 继续负责资源、引擎、状态机和发布。队列类不请求网络、不创建 AVPlayer、不处理缓冲或 UI。`SCPlaybackQueueStore` 只负责 JSON 磁盘读写。条目和快照与队列管理器放在同一对文件，避免为了目录示例制造多个空壳模块。

全局播放快照持有本次队列快照，两个层次在一次发布中保持对应。原 `queue/index/mode` 保留为协调器的派生兼容值，页面编辑统一使用条目 ID。

## 4. 新增文件

- `Spotify/Player/Queue/SCPlaybackQueueManager.h`
- `Spotify/Player/Queue/SCPlaybackQueueManager.m`
- `Spotify/Player/Queue/SCPlaybackQueueStore.h`
- `Spotify/Player/Queue/SCPlaybackQueueStore.m`
- `Tests/Queue/SCPlaybackQueueTests.m`
- `Tests/Queue/run-tests.sh`
- `Tests/Queue/SCPlaybackQueueUIChecks.m`
- `Tests/Queue/run-ui-checks.sh`
- `docs/learning/12-Playback-Queue-and-Shuffle-Algorithm.md`
- `docs/qa/Task-12-Playback-Queue.md`
- `docs/qa/Task-12-Validation.txt`

## 5. 修改文件

| 文件 | 修改原因 |
| --- | --- |
| `Spotify/Player/Services/SCPlaybackManager.h/.m` | 队列委托、编辑命令、自然推进、上一首阈值、保存恢复与依赖注入 |
| `Spotify/Player/Models/SCPlaybackSnapshot.h/.m` | 将对应队列快照纳入全局快照 |
| `Spotify/Player/ViewControllers/SCPlaybackQueueViewController.h/.m` | 实际后续序列、分区缓存、删除/排序/选择及可注入管理器 |
| `Spotify/Player/ViewControllers/SCPlayerViewController.m` | 进度跨 3 秒阈值时同步上一首按钮可用性 |
| `Spotify/Player/Views/SCPlaybackQueueView.h/.m` | Masonry 布局的清空后续按钮与空态 |
| `Spotify/Player/Views/SCPlayerControlsView.m` | 分别显示随机与循环，按真实后续决定按钮状态 |
| `Spotify/Player/Views/SCMiniPlayerView.m` | 下一首可用性读取真实队列快照 |
| `Spotify/Common/ViewControllers/SCMusicNavigation.m` | 共用歌曲菜单加入 Play next/Add to queue |
| `Spotify/Spotify.xcodeproj/project.pbxproj` | 将新增队列源码注册到原 target |
| `Tests/Music/run-tests.sh` | 将队列模块加入现有回归编译 |
| `Tests/Music/SCResourceTests.m` | 显式验证随机+循环组合；后续资源测试切回顺序模式以保持确定性 |
| `SpotifyClone_Development_Roadmap.md` | 记录实际进度、验证与待验事项 |

## 6. 核心数据结构

`items`：ID→不可变条目字典；`original/order`：普通原始/实际 ID 数组；`priority`：优先 FIFO；`history/historyPosition`：有界实际访问路径；`position`：普通播放前进边界；`currentID`：当前条目身份。`SCPlaybackTrack` 复用原有冻结歌曲模型。相同资源可出现多次，每次加入拥有不同 UUID。

普通前进边界与当前歌曲不同，特别是在播放优先条目、历史回退和跨周期重播时。恢复不能错误要求二者永远指向同一个数组位置。

## 7. Fisher-Yates 实现

`shuffle:` 从数组末尾向前，使用注入随机源选择 `[0,i)` 并交换 `i-1` 与 j。默认源为 `arc4random_uniform`；空/单元素不进入循环；未使用随机排序或抽样排重。交换 O(n)、原地额外 O(1)，保留原始顺序的整体实现额外 O(n)。固定当前项时均匀的是其余条目的排列空间。

## 8. 随机顺序管理

开启时把当前普通条目固定在首项，剩余洗牌；关闭时恢复 original 并定位同一条目。优先歌曲播放中切换模式保留普通锚点。同一周期推进不重洗牌，Off 到尾停止，All 创建新周期。多项队列新周期首项若等于上一周期末项，交换首两项；单项允许自己循环。

直接选择或切换洗牌会丢弃历史前进分支、保留后退历史。界面刷新和查询快照都不调用 advance，不消耗随机源。

## 9. 模式决策

`shuffleEnabled` 与 `SCRepeatModeOff/All/One` 独立，支持六种组合。旧 SCPlaybackMode 是兼容展示字段，组合状态以 queueSnapshot 为准。自然结束传 YES，单曲循环返回当前条目；用户下一首传 NO，不受 One 阻挡。列表循环可与随机同时显示并工作，切循环不重新洗牌。

## 10. 上一首与下一首

下一首依次考虑单曲自然循环、历史前进、优先 FIFO、普通后续、列表新周期。上一首在真实进度超过 3 秒且有有效资源时 seek 到 0，复用当前媒体；否则回退实际历史。顺序模式没有历史时可补入原始前项，列表循环在开头可回绕；随机模式不凭空构造未访问历史。

恢复/空队列添加只建立 Paused 元数据，首次主动播放才解析地址；暂停状态下手动下一首仍保持暂停意图。

## 11. 历史方案

使用数组+游标而非链表或双栈。普通回退不改变前进边界，下一首先重走前进历史。直接选择建立新分支。删除条目清除其全部历史出现并修正游标。历史最多 500，已消费优先条目在历史淘汰且无其他引用后回收。切换来源歌单清空历史；本阶段不实现长期播放统计。

## 12. 优先队列

多次 Play next 按点击顺序 FIFO，可重复添加相同歌曲。消费后进入历史，不进入普通 original/order，也不参与下轮普通列表循环。优先条目消费不会推进普通位置。原歌曲菜单和队列内菜单支持下一首播放、追加；立即播放由点击具体条目完成。

## 13. 动态编辑与界面

当前项独立高亮，受保护不直接删除/拖动。普通删除不打断当前音频；删除前项修正边界。拖动仅调整同组未来顺序，随机下不破坏 original；顺序下同步 original。移到末尾用 nil 目标，一次版本提交。有历史前进分支时暂禁拖动，可直接选项建立新分支后排序。

清空后续按 ID 集合批量过滤各数组、修正游标，只生成一次快照；保留当前项和未展示的过去普通项，因此列表循环仍可能进入保留项的新周期。

页面缓存分组数组，不在每个 cell 创建全量切片。常规单行删除进行局部更新，复杂分区变化安全 reload；拖动回调内抑制同步通知重载。封面继续使用已有 SCArtworkImageView。自动化程序验证实际 UIKit 数据源/代理；完整手指拖动体验仍待手工验收。

## 14. 持久化与恢复

Application Support/Spotify/playback-queue.json 保存 version=1、原始/实际 ID 顺序、优先条目、历史/游标、当前 ID、模式、展示字段和进度/来源/时间。未保存音频 URL、凭证、请求任务、AVPlayer/Item、旧会话。缺失可选封面/艺人字段恢复为 nil，避免错误创建空 URL 或遮蔽副标题。

250ms 合并保存，单一串行磁盘队列按提交顺序写入，NSDataWritingAtomic 替换。媒体进度相差至少 10 秒才触发周期保存；同队列版本复用持久化字典。后台/终止通知 flush，并申请有限后台时间。

恢复在临时状态中进行版本、类型、集合、身份、位置/历史游标检查，全部通过后提交。读取期间用户已改变队列则丢弃旧恢复。恢复默认 Paused，不请求音频；主动播放使用默认 Standard 音质重新解析并把恢复进度传给引擎。

## 15. 状态机集成

唯一自然结束入口仍是引擎→管理器→`SCPlaybackReduce`→SCAdvanceQueue→队列决策。没有新增 AVPlayer 通知监听者，没有修改 Task 11 转换表。模式或后续编辑只同步派生快照并 publish，不请求资源，也不改变有效媒体项。

## 16. 异步竞态

统一沿用主线程 `enqueue/events/draining` 处理命令和通知重入。queue version 判断队列变化；sessionID 表示播放任务；resourceGeneration 屏蔽旧解析/引擎事件；intentVersion/seekVersion 保留既有语义。移动未来项只增加队列版本，不取消当前资源。重复结束通过原 reducer 状态与代次拒绝。保存 generation 独立用于合并磁盘请求。

## 17. 错误处理

沿用 Task 11 的权限、不可用、网络、超时、准备/播放等 issue 和手动恢复；过期地址仍只允许原有的一次刷新。未新增坏歌自动跳过：失败后停止播放意图，等待重试或用户切歌。因此不会因列表循环无限尝试，也不把整体网络故障当成每首无版权。不绕过版权与试听限制。

## 18. 复杂度

哈希当前项查找预期 O(1)；索引推进/历史游标决策 O(1)，FIFO 首项删除 O(p)。含不可变快照的正常推进、插入、删除、移动为 O(n+h)；批量清空预期 O(n+h+k)；洗牌 O(n)；保存字典因稳定 ID 排序为 O(n log n)，JSON 与写盘按字节数线性。h≤500。快照 O(n+h) 空间，媒体 tick 不重新生成队列快照。完整表格与容器取舍见学习文档第 3/12 节。

## 19. 内存、布局与代码审查

ARC 下条目/冻结歌曲被快照共享，字符串/数组/block 采用 copy；引擎 delegate 保持 weak。异步恢复使用 weakSelf，磁盘 block 在任务结束释放捕获值，消费优先条目随历史淘汰回收。未进行 Instruments、Leaks 或长期内存曲线测量，不据静态检查宣称无泄漏。

按 code-review-and-quality 技能检查正确性、可读性、架构、安全、性能并执行变异验证。审查已修复：恢复默认音质未初始化、恢复/暂存队列暂停意图、优先歌曲切换随机时普通锚点、历史删除跨周期恢复、空可选元数据，以及拖动同步重载/删除分区变化风险。原有队列 backing properties 与洗牌方法由独立模块替代，未保留并行可写业务队列。

19 个范围内 Objective-C 文件通过 Apple clang-format 17 `--dry-run --Werror`，git diff --check 通过。布局扫描没有新增 UIView 手写 frame 或原生业务约束；唯一 frame 匹配是原有 SCMiniPlayerView 的 CALayer 进度绘制几何，CALayer 不参与 Auto Layout，并非用 frame 替代 UIView 业务布局。本次未改其绘制逻辑，新增 UIView 布局全部 Masonry。

## 20. 实际单元测试与边界覆盖

**52 项 XCTest，0 失败。** 测试使用真实队列/协调器/状态机，模拟音频引擎与资源提供器，以及临时 JSON 文件。包含 200 步确定性混合操作逐步恢复校验，仍计为一个 XCTest，不把断言数或步骤数充当用例数量。

原 Music 回归脚本通过，包括 21 行表驱动状态转换，以及资源、搜索映射、首页 provider、推荐歌单、旧回调、重入与 Seek 检查。它是原断言式检查程序，不额外虚报 XCTest 数量。

变异测试临时反转自然单曲循环条件，原 43 项版本测试中 2 项失败；还原后最终完整套件通过。未计算覆盖率或全量变异分数。

| 用户验收场景编号 | 实际覆盖与限制 |
| --- | --- |
| 1～10 基础队列 | 空/单/多项、指定开始、首尾、重复资源/独立 ID、前后切换均有 XCTest |
| 11～22 随机 | 集合完整、唯一、当前固定、恢复原序、历史、周期及循环；注入确定序列与 6 种排列穷举；未做大样本统计随机源审计 |
| 23～28 循环 | 顺序/随机与 Off/All/One 的关键路径，手动下一首绕过 One |
| 29～38 编辑 | FIFO、append、前后删除、当前保护、移动/末尾、批量清空、随机原序保护、历史清理 |
| 39～46 竞态 | 快速切歌/回退、编辑与旧资源回调、重复/旧结束、模式变化、暂停后结束；本阶段无自动跳过事件，失败停止策略已测 |
| 47～55 保存恢复 | 往返、位置/模式/历史、缺文件/坏文件/未知版本/失效映射、合并写入、迟到恢复、恢复暂停与真实引擎 startTime 参数 |
| 56～60 错误 | 明确不可用/业务拒绝/整体网络均停止不跳过；原回归含权限与引擎错误；没有“连续自动跳过坏歌”功能或测试声明 |
| 61～65 入口与播放器 | 已实看开发首页、歌单整张播放入口、迷你/全屏及组合模式和队列；首页/搜索共用菜单接入已编译，搜索端到端联网播放未重做 |
| 66 真实音频 | 本地 WAV 的真实 AVPlayer 回归通过；远端音乐资源前置校验失败，详见第 22 节 |
| 67～68 状态机/图片 | 原音乐回归通过；SDWebImage 模拟器 cold/warm 检查通过 |
| 69～70 构建/运行 | 模拟器 Debug 构建运行通过；iPhoneOS Release 未签名构建通过，非实体设备运行结论 |

## 21. 模拟器编译与运行

Xcode workspace `Spotify/Spotify.xcworkspace`，scheme Spotify，Debug，generic iOS Simulator，CODE_SIGNING_ALLOWED=NO：BUILD SUCCEEDED。构建目录 `/tmp/spotify-task12-build`。

已安装并启动 iPhone 17 Pro / iOS 26.3 模拟器，通过 Enter App (Dev Only) 进入首页，打开 Daily Mix 1，点击整张播放，检查迷你/全屏播放器；当前是本地示例歌曲，按既有规则显示不可播放提示。开启随机并点击循环，实际界面同时显示 Shuffle On / Repeat Queue；队列页面展示当前高亮和真实随机后续、删除与拖动控件。

`run-ui-checks.sh` 使用最终 Debug 对象在模拟器执行实际 QueueVC/UITableView 数据源和代理，验证重复优先项、局部删除、移到末尾、清空/空态及历史重播分区边界变化，结果通过。它不替代完整手势自动化。

Pods 的旧 deployment target 警告仍存在，属于已有依赖配置，本次未修改 Pods。

## 22. 真实音频回归

`Tests/Audio/run-tests.sh` 使用生成的本地 WAV 驱动真实 AVPlayer，通过媒体时钟前进、暂停/Seek、结束与错误路径；输出 Media clock advanced to 0.25s、duration 2.00s、AVPlayer checks passed。日志中的 -11828 是脚本错误路径检查，不是将失败播放冒充成功。

`Tests/Audio/run-tests.sh --network` 本轮退出码 3，未通过歌曲 347230 的资源响应前置校验，因此未进入远端音频播放验证。对既有 `127.0.0.1:3000/song/url/v1` 的额外 10 秒探测超时。没有修改本地/真机/正式接口地址，没有更换音乐资源或绕过权限。**本轮真实远端音乐播放待验证。**

## 23. 真机结果

Release + iphoneos + generic/platform=iOS + CODE_SIGNING_ALLOWED=NO：BUILD SUCCEEDED，目录 `/tmp/spotify-task12-device`。本次没有连接实体设备进行安装/签名/出声/后台体验验证。原路线图的历史真机结果不计作 Task 12 验收。

## 24. 技术知识点与图示

[技术学习文档](../learning/12-Playback-Queue-and-Shuffle-Algorithm.md)结合实际类/方法说明数组与动态数组、哈希与集合、栈/队列/链表取舍、历史游标、均匀性证明、取模偏差、确定随机测试、状态机/策略/观察者、串行隔离/幂等、JSON 原子写入/合并/版本/恢复。包含用户要求的 15 张 Mermaid 架构/流程/时序图，未把拓展学习模式误写成已实现框架。

## 25. 面试题与答案

学习文档第 15 节提供 **35 道题及项目相关参考答案**，覆盖用户列出的全部 35 个主题，包含复杂度、随机证明、重复条目、优先 FIFO、历史、竞态、恢复、错误边界与 AVQueuePlayer 取舍。

## 26. 文档与验证记录

- 学习：`docs/learning/12-Playback-Queue-and-Shuffle-Algorithm.md`
- 报告：`docs/qa/Task-12-Playback-Queue.md`
- 精简执行证据：`docs/qa/Task-12-Validation.txt`
- 完整临时日志：`/tmp/task12-queue.log`、`/tmp/task12-music.log`、`/tmp/task12-ui.log`、`/tmp/task12-build.log`、`/tmp/task12-device.log`、`/tmp/task12-audio-local.log`、`/tmp/task12-artwork.log`、`/tmp/task12-mutation.log`

## 27. 可用于简历的实际亮点

- 基于 Fisher-Yates 与原始/实际 ID 顺序分离实现无重复随机周期，支持随机与三种循环规则组合，并使用注入随机源验证精确排列及周期边界。
- 提取独立 Objective-C 播放队列模块，通过 UUID 条目身份、优先 FIFO、有界访问历史和不可变快照支持重复歌曲与动态编辑。
- 沿用串行事件隔离、播放会话与资源代次，保证队列编辑不误取消当前播放请求，覆盖快速切歌、旧回调和重复结束竞态。
- 使用合并保存、串行 JSON I/O、原子替换与版本校验恢复队列与进度，默认暂停；新增 52 项 XCTest，并完成模拟器及未签名真机构建验证。

未写入未经验证的性能提升比例、覆盖率、线上规模或实体设备结果。

## 28. 遗留与限制

1. 远端真实音乐回归受当前本地 API 超时阻塞；环境恢复后重跑 --network、首页/搜索/远端歌单完整链路。
2. 实体机出声、手势拖动/删除确认体验、大字号与 VoiceOver 全流程尚未验收；自动化窗口工具不能操作队列 sheet 的坐标，已用实际 UIKit 代理检查弥补逻辑层验证。
3. 没有 Instruments/TSan、大规模队列耗时或持续压力测量；快照事件为线性开销，保存按 ID 排序。
4. 不可播放歌曲停止等待用户，没有自动跳过。历史前进分支存在时暂不支持拖动，当前项受保护。
5. 清空后续不删除过去普通项，列表循环仍会重访保留项；随机下一周期未创建时，预览不推测新的随机首项。
6. 强杀前未到保存时机的最新几秒可能丢失；文件版本不兼容采用放弃恢复，未实现跨版本迁移。
7. 条目级加入时间/来源歌单字段尚未添加；当前来源保存于全局管理器，不宣称已支持逐条来源追踪。

## 29. Task 13 接入建议

只订阅 SCPlaybackDidChangeNotification，比较 `currentItem.queueItemID` 与 `queueSnapshot.version` 进行局部刷新；媒体进度继续走独立通知。不要重新创建可写队列或使用歌曲 ID 判断重复条目的当前行。转场优化、全页面联动、歌词扩展、锁屏/后台、预加载和一起听保持后续任务范围。

本次到 Task 12 为止，等待下一步指令。
