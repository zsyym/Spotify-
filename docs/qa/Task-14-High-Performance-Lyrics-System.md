# Task 14 高性能动态歌词系统：中文开发报告

日期：2026-12-06。范围仅 Task 14；没有开发后台播放/锁屏控制，没有自动 Git 提交或推送。开始时工作区已存在一批 Task 14 未提交改动，本次在其上继续实现和验证，没有重置它们。以下“原有”以 Git HEAD 为基准，“交付”以当前工作区为准。

## 1. 前置任务实际完成情况

| 前置模块 | 源码检查结果与保留策略 |
|---|---|
| Task 10 真音频引擎 | SCAVPlayerAudioEngine 使用 AVPlayer、KVO、1/4秒周期观察和异步Seek；保留，增加安全时间检查及资源时间映射事件 |
| Task 11 状态机 | SCPlaybackStateMachine + SCPlaybackManager 的事件隔离、session/resource/seek版本仍在；歌词失败不接入音频失败事件 |
| Task 11.5 图片 | SCArtworkImageView/SCArtworkCache 的 SDWebImage 加载、图片身份校验与氛围渐变保留 |
| Task 12 队列 | SCPlaybackQueueManager/Store、四种模式和队列条目身份保留；52项既有队列测试通过 |
| Task 12.5 真实数据 | 原有 AFNetworking、SCNeteaseMusicService、YYModel 和环境配置保留；35项真实数据测试通过 |
| Task 13 联动 | SCPlaybackObservation/Changes、共享迷你播放器、播放器转场和交互关闭保留；20项同步测试及8种转场组合探针通过 |

未把前置阶段的历史文档当作本次所有人工验收已通过的证据。实体机和完整手势矩阵仍待验证。

## 2. 原有歌词系统问题与16项源码回答

| 检查问题 | HEAD 的实际情况 | Task 14 结果 |
|---|---|---|
| 1 是否真实网络 | 是，provider 请求 /lyric | 继续真实网络，新版优先并按需旧版补充 |
| 2 是否固定模拟歌词 | 正式provider已不读本地LRC，fixture在Tests | 不引入业务Mock，合成文本仅用于Tests |
| 3 是否已有LRC解析 | 已有，包括小数/多时间戳/offset | 原类内完善异常、BOM、稳定分组、不可变文档 |
| 4 是否已有二分 | 已有上界查询 | 复用完善，增加有效区间与游标；不宣称本次首次实现二分 |
| 5 时间单位 | 模型存NSTimeInterval秒 | 领域存int64_t毫秒，startTime保留界面边界适配 |
| 6 时间轴有序 | 解析完成后排序 | 继续预排序，重复时间稳定合并，不可变发布 |
| 7 是否真实媒体时间 | 快照来自真音频；UI另做整句时长估计 | 统一coordinator消费快照与可信资源offset |
| 8 快速切歌旧歌词风险 | UI有歌曲generation但不取消网络，未完整校验session | 取消令牌+歌曲/会话/请求解析代次检查 |
| 9 是否主线程解析 | provider已在全局后台队列解析 | 专用串行解析队列，主线程异步交付 |
| 10 每次遍历全部歌词 | 行定位已经二分；整句演唱时长额外扫描字符 | 游标/二分定位，删除按字符推算演唱时间路径 |
| 11 每次刷新列表 | 旧列表已更新可见行而非每次reload | 保留并验证1000次进度无整表刷新 |
| 12 拖动后定位 | 能按snapshot重新二分，但无试听完整轴映射 | 统一正/反向映射及Seek最终快照 |
| 13 翻译 | 已有精确时间字典匹配 | 精确优先+最多150ms容差+不重复消费 |
| 14 逐字 | 无真实YRC轴；按整句/字符权重估算渐进色 | 真实YRC解析+词区间+TextKit渐进裁剪，无数据整行降级 |
| 15 重复计时器 | 两种VC各维护display link；每行不建timer | 时间刷新归coordinator，可见逐字时启用；父页被覆盖会停 |
| 16 观察者释放 | 已有removeObserver和弱代理，不等于没有生命周期缺口 | stop统一取消观察/请求/link；退出使旧滚动失效；释放探针通过 |

旧代码不足包括：请求错误和无歌词混为Unavailable、末句伪造演唱时长、重复时间覆盖文本、无词级校验/空隙、UI协调逻辑重复。

## 3. 真实歌词接口验证

读取当前本地部署 `GET /docs/home.md`，确认 `/lyric`、`/lyric/new`、YRC绝对毫秒词时间及未知第三字段。没有改 Debug/Release/Remote/Local 配置。匿名低频请求，不绕过权限，不压力测试。

[脱敏样本及说明](../api/samples/task-14/README.md)覆盖中文、英文、翻译、罗马音、逐字、纯音乐、未收录和字段缺失。1974443814 的21行和1859245776 的48行真实YRC有效；1901371647 的1ms词/行重叠触发保守LRC降级。字段存在不等于有效译文，186016 的辅助文本没有有效匹配。

本轮成功采样业务code均为200；超时失败由注入服务模拟，不能称为真实服务故障。数据源响应可能变化；API给歌词不代表音频有完整版权限。

## 4. 整体架构

AFNetworking → SCNeteaseMusicService/YYModel DTO → SCLyricsProvider → 后台SCLRCParser → 不可变SCLyricsModel → SCLyricsTimeline → SCLyricsCoordinator ← SCPlaybackObservation/快照 → 原内嵌预览/完整歌词页。歌词不创建AVPlayer，不直接调用引擎。完整图见[学习笔记](../learning/14-High-Performance-Lyrics-System.md)。

## 5. 新增文件

- `Spotify/Player/Lyrics/Coordination/SCLyricsCoordinator.h/.m`：唯一新增生产职责，同步、消费生命周期及点击Seek。
- `Tests/Lyrics/SCLyricsRaceTests.m`、`SCLyricsUIChecks.m`、`run-integration-tests.sh`、`run-ui-checks.sh`、`probe-api.py`。
- 本报告、`Task-14-Validation.txt`、`task-14/lyrics-synthetic-ui.png`。
- `docs/learning/14-High-Performance-Lyrics-System.md`、`docs/api/samples/task-14/README.md`、`responses.json`。

这些文件包含开始时已存在但未跟踪的Coordination文件，未误称全部为从零新增设计。

## 6. 修改文件

- `Common/Services/SCNeteaseMusicService.h/.m`：歌词协议、规范化载荷、YYModel字段映射。
- `Player/Lyrics/Models/SCLyricsModel.h/.m`：不可变毫秒文档/行/词。
- `Player/Lyrics/Services/SCLRCParser.h/.m`、`SCLyricsTimeline.h/.m`、`SCLyricsProvider.h/.m`。
- `Player/Lyrics/ViewControllers/SCLyricsViewController.m`；`Views/SCLyricsView.h/.m`、`SCLyricsLineCell.h/.m`、`SCKaraokeLyricLabel.h/.m`。
- `Player/ViewControllers/SCPlayerViewController.m`、`Player/Views/SCPlayerView.h/.m`：复用同步协调器。
- `Player/Models/SCPlaybackSnapshot.h/.m`、`Player/Services/SCAudioEngine.h`、`SCAVPlayerAudioEngine.m`、`SCPlaybackManager.m`：真实映射和rate边界。
- `Spotify/Spotify.xcodeproj/project.pbxproj`：将Coordination组纳入target。
- `Tests/Lyrics/SCLyricsTests.m`、`run-tests.sh`；`SpotifyClone_Development_Roadmap.md`。

未修改Pods、网络环境配置、无关业务模块。

## 7. 歌词领域模型

SCLyricsModel具备trackID/sourceIdentifier/kind/metadata/lines、translation/romanization/words可用性、offsetMs、parserVersion参与cacheKey及estimatedCost。SCLyricLine使用startTimeMs/endTimeMs/text/translatedText/romanization/words；SCLyricWord使用startTimeMs/durationMs/text/textRange。字符串和集合复制，无公开setter，禁用KVC直接写ivar；后台只发布构建完成的值对象。unknownEnd=-1。

## 8. LRC解析实现

支持四种小数精度、多时间戳、连续元信息、BOM、换行、Unicode、稳定重复组、空时间标签、静态文本、非法行跳过和输入上限。无法解析YRC但有有效LRC则降级；只有坏YRC没有正文则Invalid。原文有timed行时不把无时戳说明混入定时列表。

## 9. 时间戳解析方案

正则缓存于dispatch_once；NSScanner检查offset整数字段与尾部；NSRange统一UTF-16；不在播放回调做正则。LRC正offset提前，raw-offset仅应用一次；用户offset与文件offset分离。YRC不重复套用LRC标签偏移。

## 10. 时间轴构建

按time/order排序，重复时间合并为一行、不同文本稳定换行、相同文本去重。LRC使用下一句起点作结束，末句未知不捏造时长；YRC使用真实end。空白或明确区间外不高亮。已知媒体末端会截断有效范围。

## 11. 二分查找

沿用上界算法，左闭右开[low,high)，相等向右查找，low=0先返回NSNotFound，其他候选为low-1并做区间检查。支持空轴、首句前、重复值、末句、空隙、前后Seek。详细循环不变量和逐轮示例见学习笔记第4节。

## 12. 游标快速路径

当前区间/相邻下一行命中O(1)，否则O(log n)二分，无无界线性扫描。切歌、会话变化、偏移变化reset；cursorHits/binarySearches保留后续分析入口。

## 13. 原文与翻译匹配

先哈希精确匹配并占用译文，再用有序剩余项单调扫描匹配最近候选，最多150ms，不复用给无关原文。罗马音走同样逻辑。多余辅助行丢弃、缺少则仅原文；YRC优先ytlrc/yromalrc。

## 14. 逐字解析

按当前部署文档和真实样本实现绝对毫秒格式。验证行duration>0、词范围合法、词序不倒退和无重叠，允许零词时长。未知额外字段不猜含义。任一结构不可靠则整份YRC降级并记wordFallback，未承诺兼容所有供应商变体。

## 15. 动态高亮

SCKaraokeLyricLabel缓存两份颜色的TextKit布局及词字形矩形，当前词真实时间决定渐进裁剪；多行按字形矩形宽度推进，不按字符等宽，不每帧重建整段富文本。无YRC、RTL保守范围或减少动态效果使用整行高亮。模拟器Emoji字库fallback属于当前环境限制，已记录。

## 16. 真实媒体同步

引擎验证CMTime有效有限，快照新增lyricsMappingKnown、lyricsTimeOffset、playbackRate。coordinator安全转ms、验证映射，time=media+resourceOffset-userOffset。视觉插值最多250ms，乘实际rate，不写回全局时间；未知映射不猜试听起点。歌词通过既有快照订阅，不新增AVPlayer观察者。

## 17. 自动滚动

仅currentIndex变化时滚动；相同行更新当前cell。行切换只更新可见行层次；大跨度直接定位，近距离短动画，Reduce Motion无滚动动画。动态上下留白支持首末句。

## 18. 手动滚动恢复

拖动停止follows；拖动/减速结束4秒后恢复，校验followGeneration、文档身份、window、前台及dragging/decelerating。连续拖动/换文档/退出使旧任务失效；返回按钮立即恢复。旧GCD block可能仍在队列，但不能再滚动新页面。

## 19. 点击歌词跳转

统一进入coordinator后反向映射，校验当前歌曲/会话/资源/时长/区间，交给manager.seekTo。允许连续点击，由已有seekVersion保证最终意图；不改暂停意图。最终高亮由有效媒体快照决定，失败不把目标行标为已播放。

## 20. 请求与解析竞态

消费请求cancelled + 网络任务取消 + coordinator的track/session/generation/active/document身份校验。相同歌不同会话的未完成请求重建，已完成文档可复用。测试主动让旧请求和已解析但尚未主队列交付的结果延迟到达，验证不会覆盖新文档。

## 21. 后台解析与线程安全

服务入口/回调、消费取消、coordinator、cache计数及UIKit在主线程；专用串行parseQueue做解析、排序、匹配和不可变构建。无生产dispatch_sync等待。测试中有一次有界semaphore刻意暂缓主队列，制造解析完成未交付竞态，与生产线程策略区分。

## 22. 缓存与复用

共享provider内NSCache，32项与约4MiB估计成本预算；键为source+songID+yrc-lrc策略+parserVersion。定时/静态/纯音乐文档可缓存，失败/无数据不缓存。单曲循环、同曲重进、切音质复用；不是严格LRU，也不保证硬内存上限。未实现磁盘或预加载，provider协议与文档成本/版本是后续接入点。

## 23. 复杂度

扫描与输入字符相关；行排序O(n log n)，辅助轴各自排序；构建O(n)加实际文本复制成本；匹配平均O(n+m)且使用hash集合；行随机定位O(log n)，游标O(1)，词定位O(log k)。逐字绘制还需处理已唱词矩形和字形，不能把整个渲染声称为O(log k)。文档内存与文本/行/总词数相关，TextKit两份布局增加有限的可见行布局存储。

## 24. 算法性能检查

实际执行10000行原创合成文本、20000次查询：最近一次解析40.281ms、随机线性1918.759ms、随机二分6.861ms、顺序混合2.359ms，游标命中19999次。非优化macOS Foundation测试，仅代表此运行；随机与顺序分布不同，不据此给出通用提升百分比。精确输出见验证记录，完整UI量化留Task20。

## 25. 内存管理检查

弱代理、weak回调、观察token失效和延迟滚动弱引用均已查；20次完整歌词页创建/启动/停止/销毁探针断言释放通过，Task13播放器释放回归通过。未做真机Memory Graph/Allocations长期量化，不声称无任何泄漏或内存降低比例。

## 26. XCTest算法与竞态检查

28项歌词解析/时间轴/性能XCTest和18项歌词同步/异步XCTest，0失败；已有55项真实数据/Task13同步和52项队列回归，0失败。共153个执行测试方法，不把需求列出的88个场景编号当成88个独立已运行方法。边界可由一个方法覆盖多条需求，人工场景仍有待验。

## 27. 模拟器编译与UI运行检查

iPhone17 Pro、iOS26.3；Simulator Debug构建成功。UIKit探针通过1000次无整表刷新、当前行/手动恢复/Seek拒绝/翻译和罗马音/绘制/旧恢复版本失效/20次释放检查。[合成文本截图](task-14/lyrics-synthetic-ui.png)已实际检查，非正式歌词或生产Mock。原Task13的8种转场组合、迷你播放器唯一性及进度探针通过。独立探针直接调用动作入口，不等同于完成全套手指触摸验收。

## 28. 真实歌词与音频同步检查

通过正常业务服务获取1974443814的21行YRC和授权音频，AVPlayer真实进度0.500秒，offset=0，coordinator=500ms；首句前NSNotFound正确。选择授权可播放范围内首句，Seek被接受且完成，歌词时间到28480ms；没有通过伪造进度完成该检查。未逐首人工听辨唱词与声音的声学同步误差，不能把算法时间一致性称为全曲听感零误差。

## 29. 真机构建与待验证

iPhoneOS Release未签名构建成功，不能等同于真机安装/播放通过。待验真机字库/Emoji、动态字体大尺寸、VoiceOver、Reduce Motion实机观感、试听非零起点的真实资源、后台前台长期运行及完整手势矩阵。

## 30. 技术知识点总结

学习笔记详细关联NSString/NSScanner/正则/UTF-16、不可变模型/有序数组/哈希/上界二分/双指针/游标、CMTime/试听/Seek、UIKit复用/TextKit/CoreText拓展、CoreAnimation/CADisplayLink/RunLoop、GCD/身份校验/观察者、provider策略与缓存扩展。实际代码与拓展路线分开，提供18张Mermaid图。

## 31. 面试题与参考答案

[学习笔记第14节](../learning/14-High-Performance-Lyrics-System.md#14-面试题结合源码的45道问答)包含45道详细回答，覆盖算法证明、真实媒体、歌词匹配/高亮、竞态、生命周期和后续缓存。答案引用实际类/方法，不声称当前代码实现了拓展研究项。

## 32. 学习文档路径

`docs/learning/14-High-Performance-Lyrics-System.md`。

## 33. 实际简历亮点

自研LRC/YRC解析和不可变文档；在已有二分基础上完善区间校验并新增游标；真实两级轴和缓存TextKit局部绘制；真实媒体/资源时间映射；取消与多重身份防止旧网络/后台解析结果覆盖。只写复杂度与实际验证，不写虚构比例或“此前线性查询”叙事。

## 34. 当前遗留与验收矩阵

| 需求场景编号 | 本轮证据 | 范围/未覆盖项 |
|---|---|---|
| 1—20 LRC | SCLyricsTests / SCLyricsAlgorithmTests | 小数、多标记、元信息、正负偏移、乱序重复、BOM、异常、Unicode、静态及超长均有断言 |
| 21—35 查找 | RandomAccess、ExplicitGaps、Cursor、Randomized… | 空、单行、首末、重复、区间、双向跳转和10000随机对照；同一方法可含多个场景 |
| 36—42 辅助歌词 | TranslationExact、Tolerance、DuplicateTranslationAndRomanization | 精确优先、150ms边界、行数不等、重复、缺失、罗马音 |
| 43—48、50 逐字 | WordTimeline、ZeroWordDuration、MalformedWord… | 真实格式、词边界空隙、零时长、无效降级；重叠严格降级，不做容差修复 |
| 49、79 多行逐字UI | UIKit绘制+已检查合成截图 | 中文/英文多行字形检查；Emoji模拟器fallback，复杂RTL整行降级 |
| 51—62 播放同步 | LyricsRaceTests、真实AVPlayer探针 | 暂停、缓冲、Seek、连续点击、快速切歌、replay/quality、映射未知/已知及未知时长；真实非零试听起点待采样 |
| 63—70 异步 | ThreeTracks、SameSongDifferentSession、ClosingDropsLate、QueuedParse、AlreadyParsedResult… | 包括旧网络、排队解析、解析完未交付、页面释放、重试及音频独立失败 |
| 71—78、81—82 交互 | UIKit探针、coordinator关闭重启、文档/恢复版本检查 | 程序化动作与状态断言；全套手指滚动、返回按钮触摸、前后台动画体验待人工验收 |
| 80 关闭手势协调 | 保留Task13手势+8种转场回归 | 真实拖拽方向/取消矩阵仍待手动验收 |
| 83—85 性能 | LargeInputAndLookupTimings | 实际数值见第24节；不同查询分布不直接比较提升比例 |
| 86 高频无reload | UIKit拦截reloadData，1000次更新为0 | 已执行，非仅静态扫描 |
| 87 后台解析 | provider串行队列代码及后台已完成/主队列尚未交付测试 | 非Instruments主线程卡顿量化 |
| 88 释放 | 20次页面释放、协调器未完成请求释放测试 | 长期Memory Graph/真机内存待验 |

代码复核采用code-review-and-quality技能的五个维度：正确性以边界/随机oracle/延迟结果为证据；可读性检查方法分区与格式；架构检查歌词不持有AVPlayer及两个界面复用协调器；输入安全检查DTO类型/长度/区间；性能检查后台解析、游标与缓存布局。已修复复核中发现的重复文本去重、错误YRC状态、已知末端截断、范围溢出、后台界面回调和动态字体缓存问题，未发现阻断本阶段交付的问题。该复核是本次源码自查，不声称独立人工或其他模型复审。

其他限制：NSCache无严格LRU/硬预算；没有磁盘序列化器或预加载系统；旧block仅逻辑取消；逐字绘制最坏需遍历当前行已唱词矩形；未知末行结束只作为显示状态，不伪造演唱结束。现有第三方Pods的部署版本警告、项目既有搜索头文件nullability警告未为本任务修改。

## 35. Task 15 接入建议与交付边界

Task15继续由全局管理器拥有音频/系统会话，歌词页只观察快照；后台停界面刷新，前台从最新真实时间重新定位。锁屏控制、后台播放能力、音频中断扩展仍留下一任务。Task16/17/19/20扩展点已在学习文档说明，本次未提前实现。

本次已按root .clang-format使用Apple clang-format17格式化与dry-run检查；扫描修改范围内手写h/m，未发现原生业务约束或手动frame布局，唯一frame命中是既有CAGradientLayer遮罩随bounds绘制。已检查diff与相关构建。没有提交、推送或开始Task15。
