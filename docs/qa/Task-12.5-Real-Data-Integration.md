# Task 12.5：全项目真实数据接入与 Mock 清理报告

日期：2026-12-02。基线：`b5ec5c5cb292f8f2f465d5c7f99630a7a0a1260a`。完成源码修改、自动化回归、模拟器真实接口与真实播放验证；实体机和人工视觉/手势验收待验证。未提交 Git、未推送 GitHub，不进入 Task 13。

## 1. 修改前的数据来源审查

本表按实际调用关系判断，不把所有 imageNamed、sample 关键字都视为业务 Mock。

| 页面或模块 | 修改前实际来源 | 是否模拟 | 相关文件 | 真实接口/来源 | 修改方案 |
|---|---|---|---|---|---|
| 主 Tab 首页推荐 | 已注入 SCRemoteHomeProvider，推荐真实，但工厂混入其他本地区块 | 混合 | Home/Data、SCHomeViewController | personalized 等 | 移除工厂本地目录；分区独立联网 |
| Home 默认构造 | SCHomeDataProvider 本地实现 | 是 | SCHomeDataProvider | 公开推荐/歌曲/专辑/歌手/榜单 | 默认使用远端 Provider |
| 首页最近播放 | 固定本地专辑 | 是 | SCHomeDataProvider | 实际播放本地记录 | 空记录不填充 |
| 主 Tab 搜索 | 已注入远端四类型搜索，默认构造仍可走本地 | 混合 | SCSearchDataProvider、SCSearchViewController | cloudsearch | 统一远端默认；保留注入测试 |
| 热搜/建议 | 缺少真实入口 | 缺失 | SCSearchView | search/hot/detail、search/suggest | 独立请求与菜单 |
| 歌单详情 | 已有远端摘要/列表与分页 | 主要真实；缺失字段有虚构默认 | SCPlaylistDetailProvider/Model/HeaderView | playlist/detail、playlist/track/all | 真实创建者/统计/头像，明确已加载播放策略 |
| 专辑详情 | 传入摘要；曲目不从专辑接口补齐 | 不完整 | SCAlbumDetailViewController/Model | album | ID 请求完整模型与曲目 |
| 歌手详情 | 遍历 SCLocalMusicCatalog，生成简介 | 是 | SCArtistDetailModel | artist/detail、artist/top/song、artist/album | 独立元数据/热门曲/分页专辑 |
| 音乐库 | 默认收藏/最近/下载种子与无类型 ID | 是 | SCLibraryStore | 用户真实操作本地持久化 | 类型化真实模型记录，空库空状态 |
| 个人主页/侧栏 | 本地目录预览、默认人物/统计 | 是 | Profile、Sidebar、SCUser | Guest + 本地关注/播放 | 清除伪造用户信息及预览 |
| 播放器/队列 | 已有 AVPlayer、真实状态机与队列 | 主要真实；元信息不完整 | SCPlaybackSnapshot/Manager/QueueManager | 当前快照 + 资源解析 | 补充专辑/目录时长；仅 Playing 记录历史 |
| 歌词 | App bundle 原创示例 LRC | 测试数据被正式路径读取 | SCLyricsProvider | lyric | 真歌词接口；失败/缺失暂无歌词 |
| 歌曲/专辑/歌手封面 | DTO 缺字段时 SCCover00 | 是 | SCNeteaseMusicService、SCArtworkImageView | 各接口实际图片字段 | shared mapper + 中性占位 |
| 搜索分类装饰 | SCCover00～11 | 可保留 | SCCategoryCell | 本地静态装饰 | 保留；点击后远端搜索 |
| Logo/功能图标/渐变 sample | 本地图标/取色方法 | 否 | Auth、Settings、SCGradient | 静态 UI/像素采样 | 保留 |
| 单元测试/竞态/模拟引擎 | Tests 内 fixture/stub/engine | 必须隔离保留 | Tests/Music、Queue、Audio 等 | 确定性测试 | 保留；目录/LRC 移入 Tests/Fixtures |

扫描业务 .h/.m 的 Mock/mock/Sample/sample/Fake/fake/imageNamed 等命中逐一复核：剩余为 Logo、分类装饰、像素取色、占位组件。没有生产 SCLocalMusicCatalog 引用。未发现需要替换的生产本地 JSON 音乐数据源；接口样本属于测试资料。

## 2. 接口调研与实测

使用现有本地 Enhanced API **4.41.1**，匿名串行 GET，未携带 Cookie，未修改后端配置。以下探测均 HTTP 200、业务 code 200。参数、原始结构摘要见 [validation.json](../api/samples/task-12.5/validation.json)，字段白名单真实投影见[样本目录说明](../api/samples/task-12.5/README.md)。投影限制数组长度，不能把样本长度当远端总数。

| 接口 | 实测参数 | 实际数据/分页 | 本次用途 |
|---|---|---|---|
| /personalized | limit=6 | result；picUrl/id | 复用公开推荐、快捷歌单 |
| /personalized/newsong | limit=4（App 6） | result.song；artists/album/duration | 新音乐 |
| /album/newest | 无 | albums；picUrl/publishTime | 最新专辑 |
| /top/artists | limit=4&offset=0（App 6） | artists；picUrl | 热门歌手 |
| /toplist | 无 | list；coverImgUrl | 排行榜歌单 |
| /album | id=18905 | album + songs | 专辑完整详情 |
| /artist/detail | id=2116 | data.artist；avatar/cover/briefDesc | 歌手信息 |
| /artist/top/song | id=2116 | songs；ar/al/dt | 歌手热门歌曲、首页派生热门区 |
| /artist/album | id=2116&limit=6&offset=0（App 20） | hotAlbums + more | 歌手专辑分页 |
| /search/hot/detail | 无 | data.searchWord | 热门搜索 |
| /search/suggest | keywords=Beyond&type=mobile | result.allMatch.keyword | 搜索建议 |
| /playlist/detail | id=24381616 | playlist，creator/avatarUrl、统计 | 复用并补齐歌单元数据 |
| /playlist/track/all | id=24381616&limit=2&offset=0 | songs，al.picUrl/ar/dt | 复用真实分页 |
| /lyric | id=347230 | lrc/tlyric/nolyric 等 | 真歌词；样本只留可用性 |

cloudsearch 四种类型沿用 Task 8 参数，本轮通过实际控制器在线再次验证单曲、专辑、歌手、歌单以及后三类第二页。已有歌曲资源权限/音质/URL 服务继续复用。匿名本次成功不代表全部音乐无版权限制；资源不可用仍展示现有失败状态，不绕过权限。

候选接口中 banner、top/playlist、highquality、toplist/detail、catlist、song/detail、artist/songs、simi/playlist、simi/song 未新增调用：当前页面由已验证推荐/榜单/专辑/歌手热门接口满足，不为不存在的区块制造依赖。未实现登录每日推荐、账号云收藏/歌单管理/下载；需要后续对应任务，不伪装个性化。

## 3. 实现与页面结果

请求保持 Controller → Provider → SCNeteaseMusicService → SCNetworkClient → AFNetworking。新增 SCMusicResponseMapper 统一 YYModel DTO 与领域模型映射，拒绝无效/布尔 ID 和非法时长；兼容旧式 artists/album/duration 与现代 ar/al/dt。控制器不解析 JSON，不直接调用 AFNetworking。图片仅提升音乐 CDN HTTP 到 HTTPS；使用实际 artworkURL，缺失时空 URL + 中性占位。

首页五个直接接口独立更新分区，歌手成功后以其真实 ID 请求热门曲，标题明确 `Popular Songs · 歌手名`，不冒充全站热门或账号推荐。generation、取消和每区 loading/error 避免旧响应覆盖；成功区先展示，失败可重试，刷新失败保留已有真实模型，无本地假数据兜底。最近播放取实际记录。

搜索保留防抖、取消、版本、分页和真实历史；热搜与建议分离任务生命周期。分页按原响应数量推进 offset，展示去重不能影响页偏移。四类型结果传真实资源 ID，分类图片只作装饰。

歌单展示真实创建者头像、昵称、简介和统计；缺失项不生成数字。分页队列明确仅播放已加载条目，未宣称已加载整张歌单。专辑请求真实专辑和曲目，展示发行时间、类型、数量、简介；歌手三接口可部分成功，专辑每页20，去重并按原始数量推进。长简介使用 estimated compositional 尺寸。详情状态栏/创建者头像使用 Masonry。

音乐库使用 `SCLibraryRealRecords.v2`，保存真实模型元数据、类型化键和用户操作。支持歌曲/歌单/专辑收藏与歌手关注，最近实体最多200，收藏保留；不自动填充、不制造下载状态。旧 v1 无类型记录混有种子，原键保留但不盲目导入：旧用户收藏需确认类型后重新收藏，避免把同数字的歌单识别为歌曲。这是明确的兼容限制。

播放器继续由不可变快照展示；补齐多歌手、专辑名称和目录时长。实际进度/媒体时长仍由引擎提供。历史只在本会话接受 Playing 且有播放意图后记录一次，点击、失败和暂停恢复不伪造播放。来源 ID 使用 album:/artist:/playlist: 命名空间；真实接口 ID 本身不变。队列恢复拒绝旧 local-* 模拟条目，保留原算法及历史/优先 FIFO。

封面统一复用 SCArtworkImageView/SDWebImage；歌曲使用实际专辑封面，歌手详情区分真实头像/背景。旧 SCCover 占位被拒绝；cell 复用取消和身份校验保留；详情切换先重置默认渐变和颜色 token，再接受对应封面回调。未重新引入 AFImageDownloader。

歌词改为真实 lyric 请求，复用现有后台解析器；错误、缺失或无歌词显示暂无歌词。未提前实现 Task 14 高性能同步。Guest 明确本地资料；仅保留用户自己编辑的本地昵称、实际关注统计，不显示虚构粉丝、会员或权益。

## 4. 最终数据来源验收表

| 页面 | 音乐数据来源 | 封面来源 | 是否仍使用 Mock | 验收结果 |
|---|---|---|---|---|
| 首页推荐/快捷 | personalized | result.picUrl | 否 | 在线真实模型/入口通过 |
| 首页新音乐/热门曲 | newsong；热门歌手的 top/song | song.album.picUrl / al.picUrl | 否 | 在线6条热门曲及刷新通过 |
| 首页专辑/歌手/榜单 | newest/top artists/toplist | picUrl/coverImgUrl | 否 | 在线通过 |
| 首页最近播放 | 实际 Playing 记录 | 持久化真实 artworkURL | 否 | 历史一致性通过 |
| 搜索四类 | cloudsearch | 实际嵌套专辑/实体图片字段 | 否 | 四类及分页在线通过 |
| 热搜/建议 | hot/detail、suggest | 不涉及 | 否 | 在线菜单通过 |
| 歌单详情 | detail + track/all | 封面/创建者 avatarUrl/歌曲 al | 否 | 在线元数据与30条列表通过 |
| 专辑详情 | album | album.picUrl、歌曲封面 | 否 | 在线10条及顺序/随机入口通过 |
| 歌手详情 | detail/top song/album | avatar/cover/picUrl | 否 | 在线50曲、20专辑通过 |
| 音乐资料库 | 用户真实本地操作模型 | 真实保存 URL | 否 | 类型隔离、恢复、空库通过 |
| 迷你/全屏/队列 | 同一真实播放快照 | 同一 track.artworkURL | 否 | 在线身份/render/媒体时间通过 |
| 歌词 | 当前 ID 的 lyric | 不涉及 | 否 | 在线返回36行，缺失离线用例通过 |
| 个人主页/侧栏 | Guest + 实际关注/最近记录 | 真实模型 URL；中性头像 | 否 | 源码/本地记录验证；人工视觉待验 |
| 搜索分类 | 静态分类入口，点击后真实搜索 | 12张本地装饰 | 仅允许的静态装饰 | 源码引用确认 |

## 5. 清理和隔离清单

移除正式路径的本地 Home/Search Provider 内容、固定最近专辑、歌手目录遍历/生成简介、音乐库种子、假下载/人物预览、DTO SCCover 回退、bundle LRC 查询。原 `SCLocalMusicCatalog.h/.m` 移至 `Tests/Fixtures/`，五个原创 LRC 移至 `Tests/Fixtures/Lyrics/`，七个文件均与基线逐字节一致。App target 移除目录类和 LRC，最终 nm 无目录类，App bundle 无 LRC。

**删除模拟封面资源0张**：SCCover00～11 全部仍被 SCCategoryCell 的静态分类装饰引用，符合允许保留项；未批量删除 Assets。Logo、图标、中性占位、空态正常保留。Tests 中模拟引擎、可控竞态/stub、真实脱敏样本均保留，不加入正式 App 数据路径。

## 6. 测试、构建和证据

详细证据节选及可重跑命令见 [Task-12.5-Validation.txt](Task-12.5-Validation.txt)。

| 检查 | 本轮实际结果 |
|---|---|
| Tests/RealData | 35 XCTest，0失败；字段/ID/时长/参数/错误/空值/部分失败/旧回调/本地模型恢复/历史门控 |
| Tests/Queue | 52 XCTest，0失败；原随机/循环/编辑/恢复回归 |
| Tests/Lyrics | 3 XCTest，0失败；原创 fixture 解析 |
| Tests/Music | 原完整 harness 通过，含21条状态转换表、竞态/重入/资源/Home/推荐映射 |
| 定向变异 | 去掉嵌套歌手 ID 相等条件，真实回归用例失败；恢复后通过 |
| RealData UIKit + AFNetworking | 模拟器进程加载正式类、真实请求；首页刷新、部分模型、详情、四类搜索/分页/热搜/建议、播放快照/历史/歌词通过 |
| Queue UIKit | 数据源/删除/重排/清空/空态通过 |
| Artwork | cold/warm、磁盘命中/清理、复用取消检查通过 |
| Audio --network | 真实资源 AVPlayer，时间推进0.25秒、duration30秒，暂停/seek检查通过 |
| Simulator Debug | BUILD SUCCEEDED |
| iPhoneOS Release | CODE_SIGNING_ALLOWED=NO，BUILD SUCCEEDED；不是实体机运行 |
| 格式/布局/资源 | clang-format17 scoped dry-run通过；diff --check通过；无禁用原生业务约束/UIView frame，6处 layer 绘制尺寸合法 |
| 配置/依赖 | Config、Podfile/lock无差异，未新增依赖；引擎/reducer保留 |

35+52+3 合计90项不同 XCTest；不将重复 suite 摘要累加，也不把 harness/在线检查折算为 XCTest 数。UI 检查通过控件实际注册 target/action、delegate 和渲染调用运行，**不是自动手势/截图验收**；没有将60条全部标为人工通过。

### 60项验收的覆盖边界

| 原验收编号 | 本轮依据与边界 |
|---|---|
| 1～7 | 在线首页/刷新/真实入口；部分失败与旧响应由注入测试；每张图片人工视觉待验 |
| 8～15 | 四类搜索和三类分页/热搜/建议在线；快搜取消/旧回调/去重偏移可控 UI 检查 |
| 16～22 | 详情在线 + Provider 单元测试；页面封面字段一致，长简介视觉需人工 |
| 23～26 | 首页/歌单/专辑真实队列入口身份检查，搜索选曲实际出媒体时钟；并未逐入口逐首听音 |
| 27～34 | 三个视图 render/身份，真实 Playing/进度/历史，原队列52测试；快切取色由既有 token/取消检查保障，完整切歌手势/逐封面视觉待验 |
| 35～41 | 类型化收藏/关注/空库/无种子/恢复测试，在线真实歌曲收藏；其余逐页面手势待验 |
| 42～50 | Artwork缓存、错误/空数据/部分成功/真实缓存保留、隔离及旧Mock测试；真实断网整机手动操作待验 |
| 51～60 | 双平台构建、模拟器测试进程、真实 AF/YYModel/SDWebImage/AVPlayer、格式/布局扫描、状态机与队列通过；真机运行及全部屏幕视觉待验 |

## 7. 遗留事项与范围

实体机未连接，本轮不以历史设备成功替代验收；需要设备签名运行、出声/弱网听感、VoiceOver、长文本/小屏、所有手势与渐变视觉验收。Simulator 窗口获取未成功，未产生可审阅截图。

现有环境配置保持不变；第三方接口内容和权限可能变化，HTTP成功不保证任意曲目可播放。真实模型缓存为现有内存/本地操作记录策略，不是离线业务数据库。旧 v1 混合记录保留但不自动迁移；无账号同步、自建歌单/下载系统。后续任务编号不变。

## 8. 学习文档与文件清单

[12.5-Real-Data-Integration.md](../learning/12.5-Real-Data-Integration.md) 结合实际类/方法说明职责、YYModel、字段差异、SDWebImage、取消/复用/颜色竞态、实体/条目/会话身份、不可变快照与多接口状态；含请求、封面、颜色、多接口和页面链路图，以及24道参考问答。

新增/移动文件和修改文件的完整清单如下（本次工作树相对基线；不含本报告生成后的重复统计）：

```text
 M Spotify/Album/Models/SCAlbumDetailModel.m
 M Spotify/Album/ViewControllers/SCAlbumDetailViewController.m
 M Spotify/Artist/Models/SCArtistDetailModel.h
 M Spotify/Artist/Models/SCArtistDetailModel.m
 M Spotify/Artist/ViewControllers/SCArtistDetailViewController.m
 M Spotify/Artist/Views/SCArtistDetailView.m
 M Spotify/Artist/Views/SCArtistHeaderView.m
 M Spotify/Common/Models/SCAlbum.h
 M Spotify/Common/Models/SCAlbum.m
 M Spotify/Common/Models/SCArtist.h
 M Spotify/Common/Models/SCArtist.m
 D Spotify/Common/Models/SCLocalMusicCatalog.h
 D Spotify/Common/Models/SCLocalMusicCatalog.m
 M Spotify/Common/Models/SCPlaylist.h
 M Spotify/Common/Models/SCPlaylist.m
 M Spotify/Common/Models/SCUser.m
 M Spotify/Common/Services/SCNeteaseMusicService.h
 M Spotify/Common/Services/SCNeteaseMusicService.m
 M Spotify/Common/ViewControllers/SCCatalogDetailViewController.h
 M Spotify/Common/ViewControllers/SCCatalogDetailViewController.m
 M Spotify/Common/ViewControllers/SCMusicNavigation.h
 M Spotify/Common/ViewControllers/SCMusicNavigation.m
 M Spotify/Common/Views/SCArtworkImageView.m
 M Spotify/Common/Views/SCCatalogDetailView.h
 M Spotify/Common/Views/SCCatalogDetailView.m
 M Spotify/Common/Views/SCMusicItemCell.h
 M Spotify/Home/Data/SCHomeDataProvider.h
 M Spotify/Home/Data/SCHomeDataProvider.m
 M Spotify/Home/Data/SCRemoteHomeProvider.h
 M Spotify/Home/Data/SCRemoteHomeProvider.m
 M Spotify/Home/Models/SCHomeSectionModel.h
 M Spotify/Home/Models/SCHomeSectionModel.m
 M Spotify/Home/ViewControllers/SCHomeViewController.m
 M Spotify/Library/Models/SCLibraryStore.h
 M Spotify/Library/Models/SCLibraryStore.m
 M Spotify/Library/ViewControllers/SCLibraryViewController.m
 M Spotify/Library/Views/SCLibraryView.m
 D Spotify/Player/Lyrics/Resources/local-track-0-translation.lrc
 D Spotify/Player/Lyrics/Resources/local-track-0.lrc
 D Spotify/Player/Lyrics/Resources/local-track-1.lrc
 D Spotify/Player/Lyrics/Resources/local-track-2.lrc
 D Spotify/Player/Lyrics/Resources/local-track-3.lrc
 M Spotify/Player/Lyrics/Services/SCLyricsProvider.m
 M Spotify/Player/Models/SCPlaybackSnapshot.h
 M Spotify/Player/Models/SCPlaybackSnapshot.m
 M Spotify/Player/Queue/SCPlaybackQueueManager.m
 M Spotify/Player/Services/SCPlaybackManager.h
 M Spotify/Player/Services/SCPlaybackManager.m
 M Spotify/Player/Views/SCMiniPlayerView.m
 M Spotify/Player/Views/SCPlaybackQueueCell.m
 M Spotify/Player/Views/SCPlayerView.m
 M Spotify/Playlist/Models/SCPlaylistDetailModel.m
 M Spotify/Playlist/ViewControllers/SCPlaylistDetailViewController.m
 M Spotify/Playlist/Views/SCPlaylistHeaderView.m
 M Spotify/Profile/ViewControllers/SCProfileViewController.m
 M Spotify/Profile/Views/SCProfileHeader.m
 M Spotify/Profile/Views/SCProfileView.m
 M Spotify/Search/Models/SCSearchDataProvider.h
 M Spotify/Search/Models/SCSearchDataProvider.m
 M Spotify/Search/Models/SCSearchResultModel.h
 M Spotify/Search/ViewControllers/SCSearchViewController.m
 M Spotify/Search/Views/SCSearchView.h
 M Spotify/Search/Views/SCSearchView.m
 M Spotify/Sidebar/ViewControllers/SCRootContainerViewController.m
 M Spotify/Sidebar/ViewControllers/SCSidebarViewController.m
 M Spotify/Spotify.xcodeproj/project.pbxproj
 M Tests/Music/SCHomeProviderTests.m
 M Tests/Music/SCRecommendedPlaylistTests.m
 M Tests/Music/run-tests.sh
 M Tests/Queue/run-tests.sh
 M docs/api/NeteaseCloudMusicAPI.md
?? Spotify/Common/Services/SCCatalogDetailProvider.h
?? Spotify/Common/Services/SCCatalogDetailProvider.m
?? Spotify/Common/Services/SCMusicResponseMapper.h
?? Spotify/Common/Services/SCMusicResponseMapper.m
?? Tests/Fixtures/Lyrics/local-track-0-translation.lrc
?? Tests/Fixtures/Lyrics/local-track-0.lrc
?? Tests/Fixtures/Lyrics/local-track-1.lrc
?? Tests/Fixtures/Lyrics/local-track-2.lrc
?? Tests/Fixtures/Lyrics/local-track-3.lrc
?? Tests/Fixtures/SCLocalMusicCatalog.h
?? Tests/Fixtures/SCLocalMusicCatalog.m
?? Tests/RealData/SCRealDataTests.m
?? Tests/RealData/SCRealDataUIChecks.m
?? Tests/RealData/run-tests.sh
?? Tests/RealData/run-ui-checks.sh
?? docs/api/samples/task-12.5/README.md
?? docs/api/samples/task-12.5/album.json
?? docs/api/samples/task-12.5/artist-albums.json
?? docs/api/samples/task-12.5/artist-songs.json
?? docs/api/samples/task-12.5/artist.json
?? docs/api/samples/task-12.5/artists.json
?? docs/api/samples/task-12.5/hot.json
?? docs/api/samples/task-12.5/lyric.json
?? docs/api/samples/task-12.5/newalbums.json
?? docs/api/samples/task-12.5/newsong.json
?? docs/api/samples/task-12.5/playlist-page.json
?? docs/api/samples/task-12.5/playlist.json
?? docs/api/samples/task-12.5/recommendations.json
?? docs/api/samples/task-12.5/suggest.json
?? docs/api/samples/task-12.5/toplist.json
?? docs/api/samples/task-12.5/validation.json
?? docs/learning/12.5-Real-Data-Integration.md
```
