# Task 8 · 真实音乐搜索与异步竞态

## 改动和数据边界

此前 Search 使用本地目录同步筛选，每次文本变化都会刷新，控制器只用 requestNumber 拒收旧结果。保留了原有搜索框、浏览分类、结果 Cell、导航和模拟播放入口。正式 TabBar 通过既有构造器注入远端 Provider。本次提供单曲、专辑、歌手、歌单四种各自可分页的结果，默认单曲；浏览分类点击后以分类名搜索。历史在标题栏菜单内，支持重新搜索、删除和清空。

| 路径 | 实际责任 |
|---|---|
| Spotify/Common/ViewControllers/SCMainTabBarController.m | 正式入口选择 SCRemoteSearchProvider |
| Spotify/Search/Models/SCSearchDataProvider.h、.m | 分页协议、原本地目录适配、远端实现、SCSearchHistory |
| Spotify/Search/ViewControllers/SCSearchViewController.m | 输入法、请求会话、分页、历史操作与页面协调 |
| Spotify/Search/Views/SCSearchView.h、.m | 搜索分类、历史入口、底部状态与重试按钮 |
| Spotify/Common/Services/SCNeteaseMusicService.h、.m | cloudsearch 契约、错误转换、YYModel 与领域对象构造 |
| Spotify/Common/Models/SCMusicItem.h、SCAlbum.h、SCArtist.h；Spotify/Common/Views/SCMusicItemCell.m | 可选图片 URL 与公共图片绑定 |
| Tests/Music/SCRecommendedPlaylistTests.m、docs/api/samples/cloudsearch-types.json | 脱敏样本、四类解析、空数组和坏记录回归 |

## 架构与真实 API

```mermaid
flowchart LR
  VC[Search VC] --> P[SCSearchDataProviding]
  P --> R[Remote Provider]
  P --> M[Mock Provider]
  R --> S[SCNeteaseMusicService]
  S --> N[SCNetworkClient]
  N --> A[AFHTTPSessionManager]
  A --> API[本地 cloudsearch]
  S --> D[YYModel DTO → 领域对象]
  D --> R
  R --> VC
  VC --> C[UICollectionView 与结果 Cell]
```

本地匿名 GET 使用 keywords、type、limit、offset。抽样时 limit=2，正式页面每页 20。五次请求均为 HTTP 200、业务 code 200。样本只保留首条必要字段。此部署有模糊匹配，生僻串也返回两条歌曲；空结果的契约另用可控输入验证。

| 类型 | 请求与响应 | 本次总数 |
|---|---|---|
| 单曲 | 周杰伦、1、songs/songCount | 275 |
| 专辑 | Blue、10、albums/albumCount | 600 |
| 歌手 | Blue、100、artists/artistCount | 513 |
| 歌单 | Blue、1000、playlists/playlistCount | 428 |

Service 复用 getPath 的业务码和错误检查。单曲走 SCMapTracks：ar 是署名数组，al 是专辑，dt 是毫秒；首条 238698 转为 238.698 秒。其余分类用已有 DTO 验证 id/name，再分别构造 SCAlbum、SCArtist、SCPlaylist。ID 保留整数对象再 stringValue；不会经过 32 位 int 或浮点中转。图片是独立 URL，歌单用 coverImgUrl。类型错误、坏行与合法空数组分别处理，VC 只看 items、total 和 error。[样本](../api/samples/cloudsearch-types.json)

## 防抖、取消和页面状态

```mermaid
sequenceDiagram
  participant U as UITextField
  participant V as Search VC
  participant Q as 主队列
  participant P as Provider
  U->>V: 周 → 周杰 → 周杰伦
  V->>Q: 每次取消上个待执行 Block 并排入新的 300ms 延迟任务
  Q->>V: 最后一次任务满足执行条件
  V->>P: 查询周杰伦 offset 0
  Note over U,P: Return 提前执行待发请求，组合文字等待确认
```

```mermaid
sequenceDiagram
  participant V as VC
  participant A as 会话 A
  participant B as 会话 B
  V->>A: 发起 A
  V->>A: cancel 并递增 requestNumber
  V->>B: 发起 B
  B-->>V: 身份通过，写入快照
  A-->>V: 已入队的迟到回调，身份不符直接返回
```

```mermaid
stateDiagram-v2
  Idle --> Loading: 有效输入
  Loading --> Success: 有结果
  Loading --> Empty: 零条
  Loading --> Error: 错误
  Success --> LoadingMore: 近底部或手动加载
  LoadingMore --> Success: 合并
  LoadingMore --> Error: 保留已加载条目
  Error --> LoadingMore: 续页重试
  Error --> Loading: 首次重试
  Success --> Idle: 清空
```

beginSearchImmediately: 先 trim，比较关键词和分类。markedTextRange 存在时丢弃上轮待发工作；组合期间不发送拼音。dispatch_block_create 创建可取消的工作项，dispatch_after 使工作在延时后有资格进入主队列执行，主线程繁忙时仍会延后。Return 取消延迟并立即执行。防抖选择最后一次输入，节流则限制一段时间内的执行频率。

invalidateSearch 依次失效代次、取消待执行 Block、取消 NSURLSessionTask。已经 resume 的 I/O 由 URLSession 管理，取消只请求结束，无法取回一个已入队的完成 Block。loadPage 在主队列重新比对 generation、query、filter 和 offset 后才修改 items。Block 按值捕获会话身份，弱捕获控制器，进入有效回调时再临时强持有。页面离开会失效在途工作，重新出现时重启被打断的搜索。UI 事件与这些状态修改串行在主线程执行，无需额外加锁。

每个会话使用稳定 ID 去重；offset 累加接口原始页条数，重复项仍占用服务端的位置。短页或已达 total 即停止，缺总数时按短页停止。分页错误保留当前 items、offset，重试同一页。纯重复页也可用底部按钮继续。成功后 reloadData 读取统一快照，不把列表强制滚回顶部；新关键词或新分类才归零。

结果列表实际是 UICollectionView。SCSearchResultCell 复用 SCMusicItemCell，每次绑定 SCArtworkImageView 时加载对应 URL 或占位图，prepareForReuse 取消旧订阅。共享组件比较每次绑定的 UUID，延迟到达的旧图不能覆盖新模型。歌曲将已加载同类条目和选中索引交给模拟播放管理器。其他类型进入既有 SCMusicNavigation；歌单携带真实 ID，专辑/歌手复用已有详情能力。

## 搜索历史与面试复盘

SCSearchHistory 只写入用户按 Return 确认或从历史重新选择的词。写入前移除完全相同的字符串，插在最前，最多 20 条。NSUserDefaults 适合这个小型有序字符串数组，重启后用 stringArrayForKey: 读取。此规模没有引入数据库、索引或跨进程事务的需求。

| 题目 | 项目中的回答 |
|---|---|
| 1. dispatch_after 保证精确 300ms 吗？ | 只指定最早执行时间，还要等待主队列。 |
| 2. 为什么使用可取消 Block？ | 新输入可撤销尚未执行的调度，减少无效请求。 |
| 3. 为什么不能只取消 Block？ | 一旦开始网络 I/O，必须处理独立的 task 生命周期。 |
| 4. cancel 能保证旧回调不执行吗？ | 不能，完成回调可能早已入队；交付时仍需校验身份。 |
| 5. 为什么还检查 offset？ | 同一关键词同一分类也可能有不同分页，过期页不能推进新游标。 |
| 6. 为什么关键词相同也需要 generation？ | A→B→A 的首尾文本相同，但属于不同会话。 |
| 7. weakSelf 解决乱序吗？ | 它控制对象持有，乱序由会话身份控制。 |
| 8. 为什么 UI 状态不用锁？ | 所有输入与完成后的状态写入都集中到主队列。 |
| 9. 为什么不按去重后数量推进？ | offset 表示服务端消耗的位置，重复行也占位置。 |
| 10. 如何区分首页失败与分页失败？ | 同为 Error，offset 和已有快照决定提示；续页保留列表。 |
| 11. 为什么需要 markedTextRange？ | 输入法编辑事件也会携带尚未提交的候选串。 |
| 12. 回车与防抖如何配合？ | 立即执行当前待发任务；相同查询正在执行时避免再发。 |
| 13. 什么是协议注入的直接收益？ | 测试可按任意时序释放 A/B 回调，且不访问上游。 |
| 14. 为什么 Cell 的 indexPath 不能当图片身份？ | 相同位置刷新后可能对应不同资源，绑定令牌随模型配置更新。 |
| 15. 为什么不用数据库存历史？ | 少量字符串只需整体读取和替换，NSUserDefaults 即可跨启动恢复。 |
| 16. 歌曲搜索成功等于可以播放吗？ | 搜索提供元数据，当前点击建立本地模拟队列，未验证播放 URL 或音频权限。 |

## 验收

iPhone 17 Pro 模拟器正式 Search Tab 搜索周杰伦得到 20 条，首条《想你就写信 (Live)》。运行实际 VC 并注入可控 Provider，验证空词、marked text、快速输入只发一次、Return 立即搜索、B 先回 A 后回、分页合并、错误保留、重复页 offset 从 20 到 40、空结果、切类迟到、退出迟到。重启后确认历史词仍在且只出现一次。连接拒绝使用 NSURLErrorCannotConnectToHost 注入，避免中断开发者正在使用的本地服务。组合输入验证为 UITextField 标记文本事件，实体中文键盘手感待验收。

仓库离线命令为 bash Tests/Music/run-tests.sh，实际四类样本映射、空值和坏行测试、首页 Provider 与歌单映射回归均通过。模拟器与 generic iOS Debug 未签名构建均通过。Task 7.5 真机运行成功由开发者确认，Task 8 实体 iPhone 签名运行留待开发者验收。

英文 Blue 切换到 Playlists 后快速滚动，检查时 7/7 个可见 Cell 的绑定 URL 与对应模型一致，均已替换占位图。进入首条歌单后实测 SCPlaylistDetailViewController 的 ID 匹配，并展示 30 条真实曲目。测试结束已恢复模拟器普通启动。
