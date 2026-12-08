# Task 14：高性能动态歌词系统学习笔记

本文对应 2026-12-06 的实际源码。主路径为 `Spotify/Player/Lyrics/`；复用现有 SCLyricsModel、SCLRCParser、SCLyricsTimeline、SCLyricsProvider、SCLyricsView、SCLyricsLineCell、SCKaraokeLyricLabel、SCLyricsViewController，仅新增具有同步职责的 `Coordination/SCLyricsCoordinator.{h,m}`。文中的拓展内容明确标注，未提前实现 Task 15—20。

## 1. 从播放器快照到歌词页面

图 1：整体架构。歌词模块不持有 AVPlayer，不操作音频引擎。

```mermaid
flowchart TD
 API[当前部署歌词接口] --> Service[SCNeteaseMusicService / YYModel DTO]
 Service --> Provider[SCLyricsProvider]
 Provider --> Parser[SCLRCParser 后台解析]
 Parser --> Document[不可变 SCLyricsModel]
 Document --> Timeline[SCLyricsTimeline]
 Engine[SCAVPlayerAudioEngine] --> Manager[SCPlaybackManager 状态隔离]
 Manager --> Snapshot[SCPlaybackSnapshot]
 Snapshot --> Coordinator[SCLyricsCoordinator]
 Timeline --> Coordinator
 Coordinator --> Inline[SCPlayerView 三行预览]
 Coordinator --> Full[SCLyricsView 完整列表]
```

图 2：实际网络请求与降级。只有缺少辅助翻译或新端点失败时补充旧端点，最终正文仍优先保留新版。

```mermaid
flowchart TD
 Load[loadTrack:completion:] --> Cache{NSCache 命中?}
 Cache -->|是| Main[主线程异步交付]
 Cache -->|否| New[fetchLyricPayload:legacy:NO]
 New --> Missing{失败或非无歌词且缺少译文?}
 Missing -->|是| Legacy[legacy:YES]
 Legacy --> Merge[补充缺失 LRC/tlyric/romalrc]
 Merge --> Parse[串行队列解析]
 Missing -->|否| Parse
 Parse --> Cancel{消费请求已取消?}
 Cancel -->|否| Main
 Cancel -->|是| Drop[丢弃]
```

网络契约由 `Common/Services/SCNeteaseMusicService.h` 的 SCMusicLyricsProviding 注入，入口和完成回调均在主线程。`fetchLyricPayload:legacy:completion:` 不把未经检查的 JSON 交给 VC：先由 SCLyricsPayloadDTO 使用 `lrc.lyric` 等键路径做 YYModel 映射，再以原始节点类型复核字符串，布尔标记只接受 NSNumber。服务保留现有顶层业务状态校验。独立错误仅生成 SCLyricsRequestFailed，不触发播放失败事件。

## 2. NSString、正则、NSScanner 与 Unicode

`Services/SCLRCParser.m` 中 SCPreparePatterns 用 dispatch_once 编译四个表达式，不在播放回调、每行循环中重新编译。LRC 表达式锚定行首：

```text
^\[([0-9]{1,7}):([0-5][0-9])(?:\.([0-9]{1,3}))?\]
```

捕获组依次为分钟、秒、小数。`NSTextCheckingResult.rangeAtIndex:` 返回 NSRange，单位是 NSString 的 UTF-16 code unit。没有小数时 range.location=NSNotFound，必须先判断。`.4` 右补到 `400`，`.45` 补到 `450`，`.456` 保持 `456`，然后 `(minute*60+second)*1000+fractionMs`。禁止把所有小数直接当作毫秒。

字符串“🎵”通常占两个 UTF-16 单元，但 UTF-8 编码是四字节；家庭 Emoji 是多个标量和连接符，用户看见一个符号也不表示 length=1。解析器按系统 NSRange 截取，不把 length 当 UTF-8 字节数；逐字模型的 textRange 保存原文拼接时的 UTF-16 区间。TextKit 再把字符区间映射到字形区间，不做“字符数×固定宽度”布局。

`lrcRows:metadata:malformed:` 用 enumerateLinesUsingBlock 支持 CR、LF、CRLF；清理 BOM，跳过空白，识别连续 metadata/time 标签。同一源行有两个时间标记就建立两个条目。JSON 元信息行不显示为歌词。无时间戳文本在没有有效定时行时作为静态歌词；非法方括号时间行跳过，其他有效行仍可用。2M UTF-16 单元输入上限、65536 单行上限、约 20000 条输出上限和每行最多 64 个前缀，限制异常输入成本。这是防护策略，不是支持无限歌词。

| 方案 | 本项目使用与取舍 |
|---|---|
| NSRegularExpression | 时间标签/逐字结构较固定，捕获组清楚；缓存编译结果；多次扫描和字符串副本要计入总成本 |
| NSScanner | 用 scanLongLong 解析 offset，再检查 isAtEnd 与 ±86400000 上限，避免接受 `500bad` |
| 手动字符扫描 | 拓展：可以减少短字符串和正则调度成本，但需自行检查位数、溢出、Unicode 索引；当前实测规模无需增加维护成本 |

图 3：LRC 解析。

```mermaid
flowchart LR
 Text[原始 NSString] --> Guard[长度上限 / BOM / 换行]
 Guard --> Tags[逐行前缀 metadata 与时间标签]
 Tags --> Rows[多时间戳展开]
 Rows --> Offset[最后确定的 offset 仅应用一次]
 Offset --> Sort[时间和原始序号排序]
 Sort --> Group[相同时间合并并去重]
 Group --> Ends[建立结束时间]
 Ends --> Model[不可变文档]
```

正 offset 表示歌词提前：`effectiveStart=max(0,rawStart-fileOffset)`，沿用项目原解析器语义；负 offset 延后。单元测试验证 +500、-500、负结果截零、翻译自身 offset。用户偏移另存协调器 userOffsetMs，正值表示显示延后；缓存文档不随用户偏移重建。YRC 是独立的绝对毫秒时间轴，不再套用 LRC offset；文档 metadata.format 标记实际来源，lrcOffset 保留辅助信息。

## 3. 不可变模型、有序数组和区间

`Models/SCLyricsModel.h/.m` 把旧的可写模型改为初始化后只读的值对象：字符串 copy、数组 initWithArray:copyItems:YES、metadata 的值复制；行和词自身无公开 setter，并禁用 KVC 直接修改 ivar。NSCopying 返回 self 仅因为这些对象在本项目中确实不可变。readonly 本身不能保证一个 NSMutableString 或数组内部对象不变，因此边界复制是必要的。没有将后台构建中的 NSMutableArray 交给 UIKit。

图 4：模型关系。

```mermaid
classDiagram
 class SCLyricsModel {
  trackID
  sourceIdentifier
  kind
  metadata
  cacheKey
  estimatedCost
 }
 class SCLyricLine {
  int64 startTimeMs
  int64 endTimeMs
  text
  translatedText
  romanization
 }
 class SCLyricWord {
  int64 startTimeMs
  int64 durationMs
  text
  NSRange textRange
 }
 SCLyricsModel "1" *-- "0..n" SCLyricLine
 SCLyricLine "1" *-- "0..k" SCLyricWord
```

图 5：构建示例。排序时比较时间，相同时比较原始 order，保证相同时间的文本不会随排序实现变化；重复相同文本不再次拼接。

```mermaid
flowchart LR
 Input[3000:C / 1000:A / 1000:B / 1000:B] --> Sorted[1000:A / 1000:B / 1000:B / 3000:C]
 Sorted --> Grouped[1000:A换行B / 3000:C]
 Grouped --> Intervals[第一行 1000至3000 / 末行结束未知]
```

LRC 区间为 `[当前开始,下一行开始)`。空时间标签保留为空白区间，查询不高亮空行。最后一行 endTimeMs=-1，代表未知，不伪造四秒尾时长。协调器查询时传入可靠媒体末端；已知时长截断区间，未知则允许末行继续显示，但含义是“当前显示行”，不推断一直在唱。YRC 使用真实 duration，行与行之间空隙返回 NSNotFound。

## 4. 二分查找的完整证明

`SCLyricsTimeline +indexInLines:atTimeMs:` 实现查找上界，前提是时间轴已按 startTimeMs 升序构建且播放期间保持稳定：

```objective-c
NSUInteger low = 0, high = lines.count;
while (low < high) {
    NSUInteger middle = low + (high - low) / 2;
    if (lines[middle].startTimeMs <= time)
        low = middle + 1;
    else
        high = middle;
}
```

待确定区间是左闭右开 `[low,high)`，初始可为空，不需要访问 `lines[count]`。循环不变量：`[0,low)` 都满足 `start<=time`；`[high,count)` 都满足 `start>time`。当 middle 满足条件时，包含 middle 的左半部全部可以排除，令 low=middle+1；否则 middle 及右侧都过大，令 high=middle。每次至少缩小一个位置，因此终止。终止时 low=high，是第一个 `start>time` 的位置，其前一项就是最后一个 `start<=time` 的位置。

必须先判断 low==0，再做 low-1，防止无符号下溢；数组为空、首句前、负时间均返回 NSNotFound。实现还检查文本非空和明确的 endTimeMs，因此“最近的开始时间”不自动等于“正在唱”。使用 low+(high-low)/2 避免 low+high 溢出。重复开始时间的上界会选择组内最后元素；正式 LRC 已合并重复组，静态算法仍有重复元素测试。

图 6：查找 `[10000,15000,21000,26000]`，目标 18000。

```mermaid
flowchart TD
 A[low=0 high=4 middle=2 值21000] --> B[21000大于18000 high=2]
 B --> C[low=0 high=2 middle=1 值15000]
 C --> D[15000小于等于18000 low=2]
 D --> E[low等于high等于2 上界索引2]
 E --> F[返回2减1等于1 检查行结束区间]
```

| 轮次 | low | high | middle | 比较与新范围 |
|---|---:|---:|---:|---|
| 1 | 0 | 4 | 2 | 21000>18000，范围变 [0,2) |
| 2 | 0 | 2 | 1 | 15000<=18000，范围变 [2,2) |
| 结束 | 2 | 2 | — | 检查索引 1 的有效区间 |

单次查找 O(log n) 时间、O(1) 额外空间；预排序、翻译匹配、字符串解析不包含在这个复杂度里。常见错误包括 high=count-1 却仍混用左闭右开规则、相等时提前返回、unsigned 减一、漏掉末行和已知结束时间、在每次查询前重新排序。

## 5. 游标快速路径与随机访问

`-indexAtTimeMs:durationMs:` 先检查 cursor 的区间，再检查 cursor+1，两次都是 O(1)。否则执行上界查询。绝不从当前游标 while 扫描到目标，因此任意 Seek 的最坏查找仍为 O(log n)。reset 在切歌、会话变化和用户偏移变化后清空游标；计数器 cursorHits、binarySearches 可支持后续性能分析。

图 7：混合定位。

```mermaid
flowchart TD
 Time[映射后的真实时间] --> Current{仍在当前区间?}
 Current -->|是| Hit[O1 返回游标]
 Current -->|否| Next{在相邻下一行?}
 Next -->|是| Advance[O1 游标加一]
 Next -->|否| Binary[Ologn 上界查询与区间检查]
 Binary --> Save[保存新游标或 NSNotFound]
```

随机测试用固定种子的 LCG 产生 10000 个查询，与独立线性 oracle 对照。不是只验证几组写死例子；还覆盖向前、向后跳转、空轴、同一行、首末边界、明确空隙及已知末端。

## 6. 翻译、罗马音：精确优先加单调匹配

`SCLRCParser +matchRows:auxiliary:` 不按数组下标配对。先用辅助时间的哈希表完成所有精确匹配，并记录已用索引；再过滤剩余辅助行，对尚未配对的原文用单调 cursor 检查前后邻近项，距离必须 <=150ms，同距保留较早候选，匹配成功后消费辅助行。先做全部精确匹配，避免较早一条原文用容差抢走后面本可精确匹配的译文。

图 8：排序后的辅助匹配。

```mermaid
flowchart LR
 Original[原文 1000 A / 1100 B / 2000 C] --> Exact[精确表先将1100译文保留给B]
 Aux[译文 1100 B译 / 2150 C译] --> Exact
 Exact --> Remaining[未匹配原文 A和C / 剩余译文2150]
 Remaining --> Cursor[双指针排除超出150ms候选]
 Cursor --> Result[A无译文 / B精确译文 / C容差译文]
```

匹配阶段平均 O(n+m)，需要 O(n+m) 的字典、索引和剩余数组空间；两条辅助轴各自解析和排序仍要付出对应 O(m log m) 成本。多余辅助行丢弃，缺译文就只展示原文。重复时间先稳定分组合并，再配对；罗马音走同一函数。YRC 优先选 ytlrc/yromalrc，不可用时选 tlyric/romalrc。字段存在而文本全空不代表 hasTranslation=true。

## 7. 真实 YRC 两级时间轴

`+wordRows:` 按当前部署文档与真实响应实现 `[行开始,行持续]` 和 `(词开始,词持续,未知字段)`。开始时间是歌曲绝对毫秒，未知第三字段只消费语法，不猜含义；JSON 元信息行跳过。词文本拼接生成整行文本和 UTF-16 textRange。检查词不倒退、不超出行末、不重叠，行 duration>0；零词持续时间允许，到达起点直接完成。行排序后再次检查重叠。

本阶段采用保守整份 YRC 降级策略：任一行/词区间不可靠则放弃 YRC，使用有效 LRC，并写 metadata.wordFallback。真实样本 1901371647 有 1ms 重叠，也会降级；这是明确的准确性取舍，不宣称已兼容全部供应商变体。1974443814 与 1859245776 的真实 YRC 通过解析。没有根据字符数平均分配时间。

图 9：两级定位。

```mermaid
flowchart TD
 T[完整歌曲歌词时间 1450ms] --> L[行二分或游标定位]
 L --> Line[行 1000至2000]
 Line --> W1[词A 1000至1300]
 Line --> W2[词B 1400至2000]
 L --> Word[行内词上界查询]
 Word --> P[词B进度等于50除600]
```

`wordIndexInLine:timeMs:` 是词起点上界，空隙时保留上一已唱词索引，并由 wordProgress 返回 1；下一词保持未唱。单行总词数为 k，定位 O(log k)。进度公式 `(time-start)/duration` 限制在 0..1；时间减法用较宽中间值，避免极端整数溢出。

## 8. 真实媒体时间、试听与异步 Seek

图 10：时间通路。

```mermaid
flowchart LR
 AV[AVPlayer currentTime CMTime] --> Engine[SCAVPlayerAudioEngine reportTime]
 Engine --> Event[主线程 session事件]
 Event --> Manager[SCPlaybackManager enqueue和快照]
 Manager --> Observe[SCPlaybackObservation]
 Observe --> Map[mediaMs加resourceOffsetMs减userOffsetMs]
 Map --> Locate[有序时间轴定位]
 Locate --> UI[可见歌词组件]
```

CMTime 是 value/timescale 的有理数，不能把无效、indefinite、infinite 时间直接转成 int64。引擎 reportTime 先检查 CMTIME_IS_NUMERIC 与有限秒数；领域入口 SCLyricsMilliseconds 再检查非负、有限、上限，然后 llround。时间单位只在边界转换；毫秒精度不表示 AVPlayer 观察精度是 1ms。

引擎继续每 1/4 秒一个 AVPlayer 周期观察，歌词没有新建音频观察者。snapshot.duration 来自真实媒体可播放区间，而非 SCTrack 的歌曲元数据时长。`SCAudioEngineDelegate -session:updatedLyricsOffset:rate:` 传递已确认的试听起点和实际 player.rate；管理器检查资源 attempt、状态和数值后发布快照。完整媒体和已验证试听片段由既有 trialStart/mediaOffset/limit 逻辑处理。

歌词查询用 `media+resourceOffset-userOffset`。反向 Seek 用 `line+userOffset-resourceOffset`，仅允许当前歌曲、当前会话、有资源、映射可信、时长已知且目标在可播放区间内。映射未知不猜起点，仍可浏览真实歌词但不高亮/Seek。

图 14：点击歌词 Seek（编号按任务要求保留）。

```mermaid
sequenceDiagram
 participant V as SCLyricsView
 participant C as SCLyricsCoordinator
 participant M as SCPlaybackManager
 participant E as SCAVPlayerAudioEngine
 V->>C: seekToLineTimeMs
 C->>C: 会话/文档/授权时段检查及反向映射
 C->>M: seekTo 局部媒体时间
 M->>M: 更新 seekVersion
 M->>E: 异步 seek
 E-->>M: 有效完成及真实时间
 M-->>C: 新快照
 C-->>V: 最终高亮
```

连续点击复用 Task 11/13 的 seekVersion，旧 completion 不能结束新 Seek；暂停点击保留播放意图，歌词不自行 play。UI 不在点击后直接把目标行设为当前行，失败或不可定位时仍以媒体快照为准。

## 9. TextKit、Core Animation 与视觉刷新

`Views/SCKaraokeLyricLabel.m` 仍是 UILabel，使用 UILabel 的 intrinsicContentSize 与 Masonry/UITableView 自动高度，drawTextInRect: 则由 TextKit 绘制。prepareTextLayout 缓存 inactive/active 两份文本布局、每个真实词的字形矩形、字体和容器大小。字体、宽高、行数或对齐变化时重建。每帧只根据词进度构建裁剪路径，再绘制缓存字形；不会每帧创建整段富文本或测量整段文本。

多行词的矩形按 TextKit 行片段返回，按实际累计宽度分配当前词的可视进度。中文、英文比例字体可正确排版；Emoji 使用系统字形，当前 iOS 26.3 独立模拟器探针有 Emoji 字库 fallback 警告，真机仍待验。对希伯来/阿拉伯等 RTL 范围保守整行降级，不宣称已验证所有双向文字扫色；减少动态效果也整行高亮。

CALayer 承载渐变背景、遮罩和阴影，fadeMask.frame 在 layoutSubviews 随容器 bounds 更新，只是图层绘制，不替代业务布局。业务子视图位置全部由 Masonry 约束。Core Text 是 TextKit 更底层的拓展路线，本阶段未直接调用 CTFramesetter。CAGradientLayer 在此负责现有氛围背景和列表淡出，不负责伪造歌词时序。

图 11：CADisplayLink 的用途。

```mermaid
flowchart TD
 Snapshot[最近可靠 progress / 实际 rate / 单调 anchor] --> Gate{可见且前台且playing且未seeking且有words?}
 Gate -->|是| Link[CADisplayLink 15至30Hz]
 Link --> Clamp[最多250ms有限插值并限制媒体末端]
 Clamp --> Paint[更新当前可见行裁剪]
 Gate -->|否| Stop[invalidate link]
 Paint --> Clock[下一次真实媒体快照重新校准]
```

CADisplayLink 是屏幕刷新机会，NSTimer 是 RunLoop 定时调度，都不能证明音频实际播到哪一刻。视觉插值使用 CACurrentMediaTime 单调时钟，并乘真实播放速度，最多外推250ms；不写回全局 progress。暂停、缓冲、切歌、Seek、退出、后台都停止或重置。弱代理打破 link→target→coordinator 环。RunLoopCommonModes 允许手动滚动时继续更新当前行颜色，同时展示状态阻止自动抢滚。

拓展：模型层保存目标属性值，呈现层反映动画进行中的值；本项目不把呈现层动画位置当媒体时间。没有逐字数据时不创建 display link。完整帧耗时、GPU/布局采样、120Hz 策略留 Task 20。

## 10. 列表复用、局部刷新与手动跟随

`SCLyricsView` 用 UITableView 自动行高和 Cell 复用；UICollectionView 是可替代列表，未同时引入第二套列表。UIScrollView 的拖拽/减速 delegate 负责展示状态，不触碰音频状态机。文档更换、用户切换翻译/罗马音、系统字体变化可以 reloadData；高频时间回调不 reloadData。行未变仅更新当前 cell 的 timeMs；行变化更新必要可见行层次，然后按 follows 决定是否滚动。使用统一行字体避免高亮时高度跳变。

图 12：自动滚动。

```mermaid
flowchart TD
 Index[新的currentIndex] --> Same{索引变化?}
 Same -->|否| Word[只更新当前行timeMs]
 Same -->|是| Cells[更新可见行层次]
 Cells --> Follow{follows?}
 Follow -->|是| Distance[判断距离 / Reduce Motion]
 Distance --> Scroll[近距离短动画 远距离直接定位]
 Follow -->|否| Browse[保留用户浏览位置]
```

顶部底部留白随列表可用高度变化，首末行可进入中部视觉区域；NSNotFound 时不反复滚回顶部。旧滚动动画在换文档、退出和开始手动拖拽时停止。

图 13：跟随状态转换。具体实现用 follows、table.dragging/decelerating 与 followGeneration，而非给全局播放器再添状态。

```mermaid
stateDiagram-v2
 [*] --> Following
 Following --> Dragging: scrollViewWillBeginDragging
 Dragging --> Decelerating: 松手且将减速
 Dragging --> Waiting: 松手不减速
 Decelerating --> Waiting: 减速结束
 Waiting --> Dragging: 再次拖动并使旧任务失效
 Waiting --> Following: 4秒且版本/文档/可见性有效
 Dragging --> Following: 返回当前歌词
 Waiting --> Following: 返回当前歌词
 Following --> Following: 更换文档并取消旧任务
```

scheduleFollowing 使用一次弱引用 dispatch_after，加 generation、document identity、window、前台、dragging、decelerating 校验。排入 GCD 的旧 block 不能从队列删除，但已失效不能执行滚动；连续拖动不产生多个有效恢复动作。视图退出 suspendFollowing 增加版本。自动滚动不会每次进度都触发。

## 11. GCD、状态隔离和异步身份

图 15：快速切歌。

```mermaid
sequenceDiagram
 participant M as PlaybackManager
 participant C as LyricsCoordinator
 participant P as Provider
 participant Q as ParseQueue
 M->>C: A session1
 C->>P: A request generation1
 M->>C: B session2
 C->>P: cancel A / request B generation2
 P->>Q: B payload
 Q-->>C: B immutable document
 C->>C: 校验song/session/generation并发布
 P-->>C: A旧结果即使到达
 C->>C: generation/session不符 丢弃
```

取消 NSURLSessionTask 只是减少资源消耗，不能让已排队 completion 或后台解析消失。SCLyricsRequest.cancelled 是消费令牌，provider 在网络、解析前、主线程交付处检查；协调器在交付处再核对 trackID、sessionID、generation、active 及 document.trackID。解析任务属于原消费请求，因此请求版本同时约束该次解析，不需要再维护职责相同的独立全局编号。相同歌曲不同会话仍区分；已完成不可变文档可复用，进行中的旧会话请求必须取消重建。

图 16：线程边界。

```mermaid
flowchart LR
 Main1[主线程网络回调与消费令牌] --> Queue[专用串行parseQueue]
 Queue --> Build[正则 排序 匹配 不可变模型]
 Build --> Main2[dispatch_async 主线程]
 Main2 --> Check[取消与身份检查]
 Check --> UI[UIKit更新]
```

管理器沿用 Task 11 的主线程事件队列与重入治理；歌词不使用 dispatch_sync 等待解析。provider 一个串行解析队列，不为每行起线程。缓存管理和计数器都在主线程读写；NSCache 自身线程安全不代表周边状态可以随意跨线程修改。

## 12. 缓存与页面生命周期

图 17：扩展点，虚线是后续任务。

```mermaid
flowchart TD
 Coordinator[SCLyricsCoordinator] --> Protocol[SCLyricsProviding]
 Protocol --> Provider[SCLyricsProvider]
 Provider --> Current[NSCache 32份 / 约4MiB成本预算]
 Current --> Document[不可变文档 cacheKey / parserVersion / estimatedCost]
 Provider -. Task16替换存储 .-> Memory[自研线程安全内存缓存]
 Provider -. Task17编码适配器 .-> Disk[许可内磁盘缓存]
 Protocol -. Task19消费请求合并 .-> Preload[下一首预测预加载]
```

cacheKey=`source|songID|yrc-lrc|v2`，当前类型策略是“逐字优先并降级逐行”。失败和不可用响应不缓存；定时、静态和纯音乐文档可复用。NSCache 的 countLimit/totalCostLimit 是驱逐提示，不是严格内存上限，也不是严格 LRU。estimatedCost 是估计，包含 UTF-16 文本与对象/词数量，不等于 Instruments 实测常驻内存。

Task16 可替换 provider 内存储实现或整个 SCLyricsProviding，保留值对象；Task17 应新增版本化编码器、验证源与服务许可，不直接归档任意对象。Task19 可添加消费级取消和请求合并，预加载只读下一首预测，不能推进队列或写播放历史。本阶段未提前实现这些功能。

图 18：歌词页生命周期。

```mermaid
stateDiagram-v2
 [*] --> Loaded: loadView和动作绑定
 Loaded --> Visible: viewDidAppear / coordinator.start
 Visible --> Background: 停displayLink并暂停界面回调
 Background --> Visible: 前台读取最新快照重定位
 Visible --> Hidden: viewWillDisappear / stop / suspendFollowing
 Hidden --> Visible: 复用文档或重新加载
 Hidden --> Released: 弱回调 观察者失效
 Released --> [*]
```

两个页面各自协调显示，但全屏歌词覆盖播放器时，原播放器 viewWillDisappear 停止其歌词订阅和 display link；没有为每个 cell 创建计时器。关闭歌词页只停止歌词消费，不停止音频。20 次页面释放探针通过，不等于做过完整 Memory Graph 或长期后台内存测试。

## 13. 成本与实际测试解读

| 操作 | 实际复杂度 |
|---|---|
| LRC 前缀扫描 | 与输入长度相关；每行前缀有64上限，存在 substring 副本成本 |
| 原文、两类辅助轴排序 | O(n log n + m log m + r log r) |
| 稳定分组及结束时间 | 排序后 O(n)，长拼接重复组含实际文本复制成本 |
| 精确和剩余辅助匹配 | 平均 O(n+m)，两类辅助分别计算 |
| YRC 解析和校验 | 与字符/词数相关，加行排序 O(n log n) |
| 行二分 / 游标命中 | O(log n) / O(1) |
| 词定位 | O(log k) |
| 一次词绘制 | 定位加已唱词矩形与字形绘制成本，最坏与当前行 k 和字形数相关，不声称 O(log k) 完成渲染 |
| 文档存储 | O(文本长度+行数+总词数) |
| TextKit 首次布局 | 与可见文本布局规模相关；两份颜色布局换取帧内不重排 |

实际数值和命令见 [验证记录](../qa/Task-14-Validation.txt)。本机非优化 Foundation 测试的一次10000行/20000查询样本，解析40.281ms、随机线性1918.759ms、随机二分6.861ms、顺序混合2.359ms。游标测试与随机二分的输入分布不同，不能据此宣称同条件提升比例；这些数值不是 UI 帧耗时、网络性能或真机内存指标。性能输入是原创合成数据，没有压测音乐接口。

## 14. 面试题：结合源码的45道问答

1. **怎样设计歌词系统？** 本项目把 SCNeteaseMusicService、SCLyricsProvider、SCLRCParser、SCLyricsModel、SCLyricsTimeline、SCLyricsCoordinator 和视图分层。音频管理器只发布真实状态，歌词失败有独立状态，不反向改变音频状态机。

2. **LRC 是什么？** 带 `[mm:ss.fraction]` 标签的文本格式，还可能包含 ti/ar/al/by/offset。SCLRCParser 把文件语法转换为整数毫秒文档，而非让 VC 处理标签。

3. **怎样处理不同小数位？** parser 对捕获的小数右补到三位，`.4`=400ms、`.45`=450ms、`.456`=456ms；无小数为0。testTimestampPrecision 同时验证四种表示。

4. **同一行多个时间戳怎么办？** lrcRows 循环消费前缀，每个时间建立一个 row，保留文本和 order，然后统一排序；不是只识别第一个标签。

5. **歌词乱序怎么办？** 在后台构建时按 time/order 排序一次。播放查询只读取有序结果，不每次重新排序。

6. **重复时间戳怎么办？** parser 稳定合并为一个时间点，文本按输入顺序换行，使用 groupTexts 去重相同文本；testStableDuplicateGrouping 检查结果。

7. **为什么使用 int64_t 毫秒？** SCLyricLine/Word 避免秒和毫秒混用、浮点相等比较及32位截断；只有媒体边界做 llround。精度选择不改变底层观察频率。

8. **浮点比较有什么问题？** 二进制浮点无法精确表达许多十进制小数，直接比较翻译时间会错过本应相同的时刻。parser 直接由十进制数字组成整数，而非先转 double 再比较。

9. **NSRegularExpression 在哪里使用？** SCPreparePatterns 编译 SCStamp/SCTag/SCWordHeader/SCWordStamp，NSTextCheckingResult 提供捕获范围；缓存避免每行编译和进度回调解析。

10. **正则和手动扫描怎么选？** 当前固定结构用正则更可读，offset 用 NSScanner 检查整数结束位置。手动扫描可能减少分配，但要维护格式和溢出边界，须有性能证据才替换。

11. **NSRange 和 Unicode 有什么关系？** NSString/正则范围是 UTF-16，不是字节或可见字符计数。word.textRange 和 TextKit glyphRangeForCharacterRange 统一这一语义，避免 Emoji 截断。

12. **为什么预先建立时间轴？** 排序、结束时间、翻译匹配都是低频构建工作。把它们放进后台解析，时间回调仅查询和局部绘制，避免重复 CPU 和临时对象。

13. **如何根据播放时间定位当前行？** coordinator 先映射局部媒体时间，再调用 timeline.indexAtTimeMs:durationMs:；找到起点后仍检查明确结束区间和文本是否为空。

14. **为什么选二分？** 顺序数组支持随机访问，线性查找最坏访问 n 行，二分每轮排除一半。Tests/Lyrics 中随机查询和线性 oracle 对照验证正确性，而非仅依赖性能假设。

15. **二分的前提是什么？** lines 必须稳定升序，查询过程中不能被其他线程修改。文档初始化复制、后台构建完成后主线程发布保证这个前提。

16. **什么是左闭右开？** `[low,high)` 包括 low，不包括 high，初始 high=count 合法但不能读取 lines[high]。区间空时 low=high，适合统一处理空数组。

17. **循环不变量是什么？** low 左边都 <=time，high 及其右边都 >time。更新 low=mid+1 或 high=mid 保持这一性质，终止时找到上界。

18. **为什么返回 low-1？** low 是第一个大于目标的索引，其前一项是最后一个不大于目标。low=0 时没有合法前项，必须先返回 NSNotFound，不能 unsigned 下溢。

19. **重复元素影响二分吗？** 相等时继续右移，最终落在所有相等项后方，所以不会任意返回某个重复项。生产 parser 已合并重复组，算法本身仍兼容上界语义。

20. **怎样防止整数溢出？** middle 用 low+(high-low)/2；时间转换检查有限值和上限；歌词映射用 long double 中间结果检查范围；绘制范围用 length-location 检查而非盲用溢出的 NSMaxRange。

21. **整个系统都是 O(log n) 吗？** 不是。只有行随机定位是 O(log n)。解析扫描、排序、辅助匹配、首次布局及绘制都有各自成本，详见本文复杂度表。

22. **游标怎么优化？** 先判断当前区间，再检查下一行，命中 O(1)，否则二分；不引入从游标到目标的无界线性扫描，保留随机跳转的性能上界。

23. **向后 Seek 如何处理？** 当前和下一行都不命中，就执行二分。testCursorAndSeekBothDirections 和真实 manager Seek 集成测试检查反向定位。

24. **翻译怎样匹配？** matchRows 先用哈希表占用精确时间，再以单调游标匹配剩余项，容差最多150ms；同一辅助项消费一次，多余说明丢弃。

25. **为什么不能按数组索引配翻译？** 某一行译文缺失后，后续所有索引都会错位。时间戳匹配只影响缺失那一行，hasTranslation 根据真正匹配结果计算。

26. **双指针为什么是线性？** 原文索引只向前，剩余辅助 cursor 也只向前，不回扫。精确哈希和过滤是线性预处理，不能忽略前面的辅助轴排序成本。

27. **如何建立逐字轴？** wordRows 从真实 YRC 中取行开始/时长及绝对词开始/时长，保存词文本和 UTF-16 区间，先行定位再词定位；不均分原文字符时长。

28. **零时长词怎么计算进度？** time<start 为0，到达 start 后 duration<=0 直接1；其他情况用(time-start)/duration并钳制。解析拒绝负持续时间，测试覆盖零时长。

29. **如何实现卡拉 OK？** SCKaraokeLyricLabel 缓存 TextKit 两份颜色布局，真实词时间决定裁剪面积；多行词按字形矩形累计宽度推进。RTL或减少动态效果时整行降级，明确能力边界。

30. **CADisplayLink 与 NSTimer 有何区别？** 前者和屏幕刷新机会关联，后者按 RunLoop 定时调度；两者都可能延迟，不能作为音频真相。协调器的 link 只在可见逐字播放时运行。

31. **为什么 link 不能当媒体时钟？** 音频会缓冲、暂停、Seek和改变速率。coordinator 每次以真实快照重新锚定，最多外推250ms，不把视觉插值写回 manager。

32. **歌词不同步怎样排查？** 先确认真实 progress 与资源试听 offset，再检查文件 offset、用户 offset、毫秒转换、是否是旧会话文档。不要只调动画速度掩盖时间映射错误。

33. **自动滚动和手动拖动怎样协调？** SCLyricsView 用 follows 与拖拽/减速回调暂停跟随，结束后4秒版本校验恢复；真实索引继续变化，返回按钮立即恢复，音频状态不变。

34. **点击歌词如何 Seek？** 视图交给 coordinator 校验歌曲/会话/资源，反向映射到媒体局部时间后调用 manager.seekTo。最终高亮等待有效媒体快照，失败不跳假进度。

35. **快速切歌如何防错位？** 取消旧请求，同时检查 trackID、sessionID、generation、active、document.trackID。不能只靠歌曲ID，因为同一首歌也能有新的播放会话。

36. **取消后为什么仍校验？** 旧 completion 可能已排入主队列，旧解析可能已经运行。provider 三处取消检查加 coordinator 身份检查覆盖这些时间窗口，延迟测试主动让旧回调到达。

37. **为什么后台解析？** 大文本正则、排序、匹配和对象构建会占用主线程，影响滚动和触摸。provider 专用串行队列解析，然后主线程异步发布，不用 dispatch_sync 等待。

38. **怎样减少列表刷新？** 当前行不变只更新 timeMs；行变化更新可见行，只有索引变化才滚动。UI探针截获 UITableView.reloadData，1000次进度更新次数为0。

39. **怎样避免歌词页泄漏？** coordinator.changed 和 seekLine 捕获 weakSelf，观察 token 在 stop 失效，display link 用弱代理，延迟滚动 block 弱引用页面并校验版本。20次页面释放探针不能替代长期 Instruments 检查。

40. **缓存键怎样设计？** source+歌曲ID+类型策略+解析器版本，避免换部署或格式解释改变后复用旧模型；userOffset 不写入原始文档，避免每次设置都生成新缓存项。

41. **NSCache 是 LRU 吗？** 不是。当前32项和成本预算是系统可驱逐提示，不保证顺序或严格上限；Task16 自研缓存需要单独并发与淘汰测试。

42. **如何验证二分正确性？** 固定边界测试加随机有序轴查询，以独立线性扫描作为 oracle，同时检查游标结果。测试空轴、首句前、相等、末句、空隙和反向跳转。

43. **怎样做性能测试？** 本地合成10000行，分别记录解析和20000次查询耗时，记录输入分布、编译模式和环境；不压测第三方、不用不等价查询分布计算提升比例。

44. **试听映射怎样做？** SCAVPlayerAudioEngine 验证媒体与 trialStart/limit 后公布 offset，coordinator 只在 lyricsMappingKnown 时映射。目标在试听范围外必须拒绝，不能用歌曲总时长冒充可Seek时长。

45. **如何接后续缓存与后台播放？** 保持不可变文档、source/version/cacheKey/cost 和 provider 协议，未来替换缓存或新增编码适配器。Task15 继续让音频独立于歌词页，前台按最新媒体时间恢复；本阶段不加锁屏或后台播放能力。

## 15. 可用于简历的实际描述

- 在既有 Objective-C/AVPlayer 播放器内自研 LRC/YRC 解析与不可变歌词文档，支持多时间戳、偏移、异常降级及翻译/罗马音匹配。
- 复用并完善上界二分定位，加入当前/相邻区间游标，使顺序命中 O(1)、任意跳转 O(log n)；随机对照测试与本地规模测试覆盖算法边界。
- 基于真实 AVPlayer 快照及资源时间映射同步两级歌词时间轴，用缓存 TextKit 字形和局部刷新实现逐字渐进高亮与手动/自动滚动协调。
- 使用消费取消令牌、歌曲/播放会话/请求版本校验治理旧网络和解析结果，独立歌词错误不影响音频状态机。

不写“首次把线性优化为二分”：项目 HEAD 已有二分；不写未经同条件验证的性能百分比、真机帧率或内存降低比例。
