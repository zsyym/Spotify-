# Spotify iOS — Premium UI/UX Redesign Plan (Phase A)

> 版本：Phase A 设计与审查基线（2026-11-28）
> 适用范围：UIKit / Objective-C / Masonry / Module-first MVC
> 设计定位：融合 Spotify 音乐产品辨识度与 Apple Music 沉浸式编辑排版的原生 iOS 深色音乐 App

---

## 1. 优化前 UI 全面审查（源码 + iPhone 17 Pro / iOS 26.3 截图实测）

本次审查综合了完整 Objective-C 视图层源码（12 个模块、100+ UI 文件）与 iPhone 17 Pro（iOS 26.3）实机模拟器截图，包含本次实时截取的首页/迷你播放器基线图以及已有 QA 截图：

- 首页顶部与迷你播放器（含远端真实歌曲）：[home-before.png](screenshots/before/home-before.png)
- 首页下滚与推荐歌单：[Task6-Home.png](../qa/Task6-Home.png)
- 歌单详情页（真实网易云歌单）：[LocalPlaylist.png](../qa/task-7.5/LocalPlaylist.png)
- 专辑详情页：[Album.png](../qa/phase-7.1/Album.png)
- 歌手详情页与目录：[Artist.png](../qa/phase-7.1/Artist.png) / [ArtistCatalog.png](../qa/phase-7.1/ArtistCatalog.png)
- 歌词页面：[Lyrics.png](../qa/phase-7.5/Lyrics.png)
- 个人主页与设置页：[Profile.png](../qa/phase-7.4b/Profile.png) / [Settings.png](../qa/phase-7.4c/Settings.png) / [Playback.png](../qa/phase-7.4c/Playback.png) / [Storage.png](../qa/phase-7.4c/Storage.png)

### 1.1 关键视觉与交互问题清单

| 模块 / 页面 | 实测现象与代码定位 | 严重度 | 根因分析 |
|---|---|---|---|
| **全局视觉 Token** | 全项目 17 个文件散落 **45+ 处硬编码 Hex 颜色**（`0x121212` / `0x181818` / `0x242424` / `0xB3B3B3` / `0x1ED760` / `0x30363B` / `0x606665`）及大量魔法数字圆角（`3 / 4 / 6 / 8 / 12 / 13 / 18 / 20 / 26 / 27 / 34`）。 | 高 | `SCMusicStyle.h` 仅 32 行，缺少语义色、字号体系、间距、圆角、图标、动效、占位图和渐变规范。 |
| **迷你播放器 (`SCMiniPlayerView` + `SCMainTabBarController`)** | 1. 远端歌曲（如周杰伦《一笑而过 + 你的背包》）封面退化为紫色爱心本地 SVG；<br>2. iOS 26 `UITabAccessory` 液态玻璃胶囊内嵌了不透明 `#242424` 圆角矩形，出现双层边框割裂；<br>3. 缺少底部播放进度指示线；<br>4. 缺少“下一首”快捷按钮（`SCPlaybackManager` 已支持 `skipBy:1`）。 | 极高 | `SCMiniPlayerView` 使用了普通 `UIImageView` 而非 `SCArtworkImageView`（未加载 `track.artworkURL`），且未针对 iOS 26 玻璃胶囊与 `< iOS 26` 独立毛玻璃做差异化材质适配。 |
| **全屏播放器 (`SCPlayerView` / `SCPlayerProgressView` / `SCPlayerControlsView`)** | 1. 背景为写死灰渐变（`0x363634 -> 0x181818 -> 0x121212`），无封面动态取色氛围；<br>2. 封面未使用 `SCArtworkImageView`，远端曲目不显示真实专辑封面；<br>3. 默认 `UISlider` 在 iOS 26 上呈现巨大白色药丸滑块，严重破坏音乐播放器精致度；<br>4. 缺少直达歌词入口按钮（当前藏在右上角 `...` ActionSheet 中）；<br>5. 顶部 `sourceCaption` 写着生硬的 `"PLAYBACK PREVIEW FROM"`，且未利用 `SCPlaybackManager.currentResource` 展示真实解析到的音质/码率胶囊。 | 极高 | 早期实现仅完成功能接线，未引入自定义纤细进度条、异步主色提取和动效转场。 |
| **歌词页 (`SCLyricsView`)** | 1. 翻译按钮在 `selected = YES` 时，因 `UIButtonTypeSystem` 系统默认高亮，在图标背后绘制了一块突兀的**实心白色方块**；<br>2. 背景色仅硬编码映射 `SCCover06`~`SCCover11` 字典，对远端歌曲全部退化为灰蓝 `0x30383A`；<br>3. 未唱/已唱/当前行透明度对比过弱（`0.78` vs `1.0`），字号完全相同（29pt Bold），视觉缺乏焦点；<br>4. 列表上下边缘无渐隐遮罩，文字直接硬截断；<br>5. 进度条同为 iOS 26 笨重药丸 `UISlider`。 | 极高 | 使用通用 `UITableViewCell` + `UIListContentConfiguration`，缺少自定义歌词行层级、动态取色和边缘渐变遮罩。 |
| **歌单详情页 (`SCPlaylistDetailView` / `SCPlaylistHeaderView` / `SCPlaylistTrackCell`)** | 1. 顶部 `collectionView` 被约束在 `backButton.mas_bottom` 下方，顶部留出 48pt 死板断层，无法实现全屏沉浸通栏渐变；<br>2. 背景渐变写死冷灰 `0x30363B`，与封面色彩（如暖墨竹林古琴图）脱节；<br>3. 歌曲列表未监听全局播放状态，当前播放曲目无高亮/音律指示；<br>4. 底部 `statusButton`（如 `"End of available tracks"`）作为固定条钉在列表下方，悬空在 TabBar 上方显得割裂；<br>5. 封面无柔和阴影，标题 32pt Heavy 在中英混排时略显笨重。 | 高 | 布局结构将顶部导航和底部状态栏与滚动内容硬拆开；缺少异步封面取色和播放状态联动。 |
| **专辑 / 歌手详情页 (`SCCatalogDetailView` / `SCAlbumHeaderView` / `SCArtistHeaderView`)** | 1. 同歌单页，顶部 `back.mas_bottom` 导致歌手全宽大图上方出现整条纯黑断层（见 `Artist.png`）；<br>2. 专辑页完全纯黑底无封面渐变；<br>3. `SCAlbumHeaderView` / `SCArtistHeaderView` / `SCNumberedTrackCell` 使用 `UIImageView`，未接入 `SCArtworkImageView` 支持远端封面；<br>4. 当前播放行用 Unicode `♫` / `Ⅱ`，而非统一 SF Symbol / 律动指示器；<br>5. 歌手 `Following` 按钮为生硬 12pt 方框而非精致胶囊。 | 高 | 共享基类 `SCCatalogDetailView` 顶部约束和渐变背景未按沉浸式详情设计。 |
| **首页 (`SCHomeView` / `SCHomeHeaderView` / `SCHomeShortcutCell` / `SCTrackCell`)** | 1. 顶部仅有头像 + 过高的 44pt 筛选胶囊，缺乏问候语与氛围渐变，首屏缺少编辑感；<br>2. `Jump Back In` 歌曲行 (`SCTrackCell`) 右侧是设置列表风格的 `chevron.right` 箭头，且未加载 `track.artworkURL`、无播放高亮；<br>3. 快捷入口卡片、推荐歌单卡片、最近播放专辑卡片视觉材质过于扁平雷同；<br>4. 滚动时顶部筛选条生硬固定，无毛玻璃/渐变过渡。 | 中高 | 各 Section 仅做了基础尺寸区分，未构建首屏层次、焦点推荐样式与音乐行组件语义。 |
| **搜索页 (`SCSearchView` / `SCSearchViewController` / `SCCategoryCell`)** | 1. 顶部 `"History"` 为裸露系统蓝色/绿色文字按钮，无最近搜索标签展示或精致图标入口；<br>2. 搜索框外观平淡，缺少聚焦态微边框高亮与平滑取消动画；<br>3. 底部 `statusButton` 固定在 `UIStackView` 最底部，无独立 Loading / Empty / Error 视觉插画态；<br>4. 分类卡片 (`SCCategoryCell`) 仅纯色块 + 硬斜贴图，缺少微妙高光渐变与精致排版比例；<br>5. 筛选条与内容区间距紧凑，搜索结果行未突出当前播放单曲。 | 中高 | 继承通用 `SCMusicBrowserView`，未针对音乐发现场景定制视觉细节与状态视图。 |
| **资料库 (`SCLibraryView` / `SCMusicItemCell`)** | 1. 工具栏排序按钮（`arrow.up.arrow.down`）与网格切换按钮缺乏统一图标权重和视觉层级；<br>2. 网格模式与列表模式切换无过渡动画，网格卡片缺少微弱边框/阴影与类型标识区分（歌单圆角矩形 / 专辑带年份 / 歌手正圆）；<br>3. 空状态仅为居中单行灰字；<br>4. 缺少快捷入口感与置顶/最近播放视觉区分。 | 中 | 复用 `SCMusicBrowserView` 与 `SCMusicItemCell` 基础样式，信息层级较弱。 |
| **侧边栏 / 个人主页 / 设置页** | 1. 侧边栏纯 `#181818` 背景，缺少毛玻璃层级与区块分隔线；<br>2. 个人主页顶栏棕色 `0x514235` 为硬编码固定值；<br>3. 设置页背景、Surface 色阶与新 Design System（`#1C1C1E`）存在微小偏差；<br>4. `Playback` 设置页 `UISlider` 同样受 iOS 26 大药丸滑块影响。 | 中低 | 各阶段独立实现，未统一接入 Design System Token。 |

### 1.2 16 维度综合评估

1. **视觉层级**：当前页面间对比度平缓，标题、副标题、元信息缺少明确 4 级字号与透明度阶梯。
2. **色彩搭配**：主绿用了 `0x1ED760`（偏荧光亮绿），建议以 `#1DB954` 作为统一克制的高级主绿，配合 `#080808` 深邃底、`#121212` 主画布、`#1C1C1E` 表面层与封面提取低饱和环境色。
3. **字体层级**：虽接入了 `UIFontMetrics` 动态字体，但未区分 Display / Headline / Title / Body / Caption / Monospaced（时间戳抖动）。
4. **页面留白**：顶部安全区与标题之间、Section 之间节奏偏紧，详情页顶部反而因 `back.mas_bottom` 出现错误空白带。
5. **组件间距**：`3 / 4 / 6 / 8 / 10 / 12 / 14 / 16 / 18 / 20 / 24` 随意混用，需收敛为 4pt 网格 Token。
6. **卡片比例**：首页歌单/专辑/推荐卡宽度差较小，缺少焦点大卡与精致次级卡的节奏变化。
7. **图标一致性**：SF Symbols 粗细与尺寸不统一（17~27pt 混杂），部分位置仍使用 Unicode 符号（`♫`/`Ⅱ`）。
8. **圆角一致性**：从 3pt 到 34pt 有 11 种硬编码值，需统一到标准圆角阶梯及同心圆角关系。
9. **信息密度**：搜索页与详情页状态提示占用了固定底部条，浪费垂直空间；首页信息层次可更有呼吸感。
10. **图片展示质量**：**最显著体验短板**——仅 `SCPlaylistCardView` / `SCMusicItemCell` / `SCPlaylistHeaderView` / `SCPlaylistTrackCell` 使用了 `SCArtworkImageView`；MiniPlayer、FullPlayer、Queue、Home Shortcut、TrackCell、Album/Artist Detail 均未加载 `artworkURL`！且 `SCArtworkImageView` 无淡入过渡与渐变骨架占位。
11. **页面滚动体验**：详情页顶部渐变未随滚动平滑过渡，列表未做顶部通栏延伸，滚动到顶部时视觉生硬。
12. **动画与转场**：除按钮 cross-dissolve 和抽屉平移外，几乎没有按压缩放、收藏弹跳、封面切歌过渡、播放态微动效和触觉反馈。
13. **Safe Area 适配**：详情页 `contentInsetAdjustmentBehavior = Never` 但 `collectionView.top` 又被锁在 `backButton.mas_bottom`，导致半适配状态；需改为全屏通栏 + 精确安全区 contentInset。
14. **不同屏幕尺寸适配**：`SCCatalogDetailView` 与 `SCPlayerView` 已考虑部分小屏比例，但需统一验证 iPhone 16e（小屏）与 iPhone 17 Pro / Pro Max。
15. **Cell 复用与滚动性能**：
    - `SCArtworkImageView` 已有 UUID binding + cancel，需补充 `prepareForReuse` 全覆盖与主线程外封面取色缓存（`NSCache` + 缩略采样 24×24，零主线程阻塞）。
    - `SCMusicItemCell` 在 `layoutSubviews` 计算圆角可优化为仅尺寸变化时更新；`SCCatalogDetailView` 的 `cellForItemAtIndexPath:` 每次复用都在 `SCNumberedTrackCell.moreButton` 和 `SCReleaseControlsCell` 按钮上重复 `addTarget:`（虽 UIKit 对同 target/action 去重，但仍建议规范化闭包或一次性绑定）。
16. **原生 iOS 设计规范**：需尊重 iOS 26 Liquid Glass `UITabBar` + `UITabAccessory`，同时确保 `< iOS 26` 优雅回退；严格遵循 Reduce Motion、Dynamic Type 与 VoiceOver。

---

## 2. 全局设计方向（Spotify × Apple Music Dark Editorial）

### 2.1 设计原则

1. **Artwork-First Immersion（封面即氛围）**：音乐 App 的色彩来自音乐本身。播放页、歌词页、歌单/专辑详情页均从当前封面异步提取低饱和、高质感的环境主色，构造柔顺的多段纵向深色渐变，融入 `#121212` / `#080808` 画布。
2. **Editorial Hierarchy（编辑级排版）**：用字重对比、字距微调、清晰的行高和透明度阶梯（100% / 72% / 48% / 28%）替代厚重边框和多余卡片背景；时间戳统一采用 `monospacedDigitSystemFont` 防止跳动。
3. **Quiet Surfaces & Subtle Depth（克制材质与层次）**：摒弃“所有页面都是灰色矩形卡片堆叠”的后台感。列表行保持通透，仅对焦点卡片、浮层控件和筛选胶囊使用 `#1C1C1E` / 极细 1px `white@8%` 内描边或原生 `UIVisualEffectView` 毛玻璃。
4. **Tactile & Restrained Motion（克制且跟手的动效）**：按压微缩（`0.96–0.98`）、弹簧收藏反馈、切歌封面与背景渐变交叉融解、细粒度触觉反馈（`UIImpactFeedbackGenerator` / `UISelectionFeedbackGenerator`），全程尊重 `UIAccessibilityIsReduceMotionEnabled()`。
5. **Native iOS 26 & Backward Compatibility**：在 iOS 26 上让 `SCMiniPlayerView` 原生贴合 `UITabAccessory` 玻璃胶囊（透明背景 + 同心圆角 + 底部纤细进度条），在 `< iOS 26` 上呈现悬浮毛玻璃卡片，一套业务代码双端精致。

### 2.2 Phase A 设计参考图（Visual Direction Mockups）

> 以下参考图仅用于 Phase A 视觉方向对齐，最终交付全部由原生 Objective-C + UIKit + Masonry 代码实现，并严格接入现有真实 API 与全局播放器状态。

- 首页与悬浮玻璃迷你播放器参考：[home-redesign-mockup.jpg](mockups/home-redesign-mockup.jpg)
- 沉浸式歌单详情页参考：[playlist-redesign-mockup.jpg](mockups/playlist-redesign-mockup.jpg)
- 沉浸式全屏播放器与歌词页参考：[player-lyrics-redesign-mockup.jpg](mockups/player-lyrics-redesign-mockup.jpg)

---

## 3. 统一 Design System 架构方案

### 3.1 目录与文件规划

为保留现有模块化结构且不破坏全项目对 `SCMusicStyle.h` 的既有引用，新增独立公共目录 `Spotify/Common/DesignSystem/`，并将现有 `SCMusicStyle.h` / `SCPlayerStyle.h` / `SCAuthStyle.h` 桥接到新 Design System（不删除或破坏已有 public API）：

```
Spotify/Common/DesignSystem/
├── SCTheme.h / .m              # 聚合入口 + 全局外观配置（TabBar/NavBar/Alert）
├── SCColor.h / .m              # 语义化颜色 Token + 透明度助手
├── SCTypography.h / .m         # Dynamic Type 字体层级 + 等宽数字字体 + 标签工厂
├── SCSpacing.h                 # 4pt 网格间距 & 页面边距常量
├── SCCornerRadius.h            # 统一圆角阶梯（含同心圆角规范）
├── SCIcon.h / .m               # 统一 SF Symbols 尺寸/字重配置与按钮工厂
├── SCAnimation.h / .m          # 统一时长、弹簧参数、微交互（按压/收藏/淡入）、触觉反馈
├── SCGradient.h / .m           # 渐变图层配置工厂 + 异步主色提取缓存 (SCArtworkPalette)
├── SCImagePlaceholder.h / .m   # 精致占位图生成与微光骨架加载态
└── SCStateView.h / .m          # 统一 Loading / Empty / Error 状态视图组件
```

### 3.2 核心 Design Token 规范

#### A. 色彩系统 (`SCColor`)

| Token | Hex / 值 | 用途 |
|---|---|---|
| `primaryGreen` | `#1DB954` | 主操作按钮（Play）、激活态（Shuffle/Repeat/已收藏/当前播放曲目） |
| `primaryGreenHighlight` | `#1ED760` | 主按钮高亮 / 焦点微光 |
| `deepBackground` | `#080808` | 全屏播放器底部、沉浸页面最深基底 |
| `background` | `#121212` | App 主画布背景 |
| `surface` | `#1C1C1E` | 分组卡片、抽屉、Sheet、设置分组、搜索输入容器 |
| `surfaceElevated` | `#262629` | 悬浮菜单、高亮按压态、未选中胶囊底 |
| `hairline` | `rgba(255,255,255,0.08)` | 1px 细腻描边与微分割线 |
| `textPrimary` | `#FFFFFF` | 主标题、曲目名、当前歌词 |
| `textSecondary` | `#B3B3B3` | 歌手名、副标题、元信息 |
| `textTertiary` | `rgba(255,255,255,0.48)` | 弱化时间戳、次级提示、未唱歌词 |
| `textMuted` | `rgba(255,255,255,0.30)` | 已唱歌词、禁用态 |
| `destructive` | `#F15E6C` | 错误与删除提示 |

#### B. 字体层级 (`SCTypography`，全部支持 Dynamic Type)

| Token | 基准字号 / 字重 | 场景 |
|---|---|---|
| `displayTitle` | 34pt Bold / Heavy | 歌手详情英雄名、核心欢迎标题 |
| `pageTitle` | 28pt Bold | 首页问候语、搜索/资料库/设置主标题 |
| `detailTitle` | 26pt Bold | 歌单/专辑详情标题、全屏播放器歌曲名 |
| `sectionTitle` | 20pt Bold | 各板块 Section Header |
| `cardTitle` | 15pt Semibold | 推荐歌单/专辑卡标题、列表主标题 |
| `rowTitle` | 15pt Medium | 歌曲行标题、迷你播放器歌名 |
| `body` | 14pt Regular | 简介、正文、状态说明 |
| `caption` | 13pt Regular | 歌手名、专辑元数据、卡片副标题 |
| `micro` | 11pt Semibold (tracked) | 播放器顶部来源标签、音质徽标 |
| `tabularTime` | 12pt Medium Monospaced | 播放器与歌词时间戳（防数字抖动） |
| `lyricActive` | 28pt Bold | 歌词当前高亮行 |
| `lyricInactive` | 24pt Semibold | 歌词非当前行 |

#### C. 间距与圆角 (`SCSpacing` & `SCCornerRadius`)

- **间距**：`xxs = 4`, `xs = 8`, `sm = 12`, `md = 16`, `lg = 20`, `xl = 24`, `xxl = 32`
- **圆角**：`xs = 4`（小缩略图）, `sm = 6`（歌曲行封面）, `md = 10`（快捷卡/搜索框）, `lg = 12`（歌单/专辑封面卡）, `xl = 16`（全屏播放器大封面/弹窗卡片）, `pill = full capsule`（筛选胶囊/关注按钮/音质徽标）

#### D. 异步封面主色提取 (`SCGradient` / `SCArtworkColorExtractor`)

- 输入 `UIImage *` + `NSString *cacheKey`（URL 或资源名），先查内存 `NSCache`。
- 未命中时派发到 `DISPATCH_QUEUE_PRIORITY_DEFAULT` 后台队列，将图片重绘采样到 `24 × 24` RGBA 缓冲区，计算加权平均主色后转 HSB：
  - 将饱和度钳制在 `[0.25, 0.62]`，亮度钳制在 `[0.22, 0.42]`，避免过亮刺眼或脏灰，保证白色文字对比度 ≥ WCAG AA（4.5:1）。
- 回主线程前校验 token/key，避免 Cell 复用或快速切歌时旧回调覆盖新背景！

---

## 4. 各页面分阶段改造方案

### Phase B：首页、搜索页、音乐资料库（+ Design System 落地）

#### 1) 首页 (`SCHomeViewController`, `SCHomeView`, `SCHomeHeaderView`, `SCHomeShortcutCell`, `SCHomePlaylistCell`, `SCPlaylistCardView`, `SCTrackCell`, `SCHomeSectionHeaderView`)
- **顶部区域 (`SCHomeHeaderView`)**：
  - 增加动态时段问候语（`Good morning` / `Good afternoon` / `Good evening`）与精致圆形头像并列，下方排布紧凑的 `34pt` 高级胶囊筛选条（`All` / `Music` / `Podcasts`），选中态使用 `#1DB954` 搭配深色文字，未选中态使用 `#1C1C1E` + 1px `hairline` 描边。
  - 顶部背景铺设极克制的深翡翠炭灰氛围渐变，随 `collectionView` 滚动平滑过渡为带极细底线的深色磨砂顶栏。
- **差异化 Section 排版**（严格继续使用现有 `SCHomeDataProvider` / `SCRemoteHomeProvider` 的 5 个分区数据，不伪造数据）：
  1. **Shortcuts（2×3 快捷入口）**：升级为 `#1C1C1E` 精致圆角卡片（`10pt` 圆角 + 1px `hairline` 微描边），封面切换为 `SCArtworkImageView` 支持远端封面，右侧 13pt Semibold 清晰排版，按压带微缩动画与轻触觉反馈。
  2. **Made For You（推荐歌单）**：`160pt` 编辑级方卡（`12pt` 圆角 + 微描边），标题与 2 行副标题层次清晰，封面淡入加载。
  3. **Recently Played（最近播放专辑）**：较紧凑的 `132pt` 专辑卡，展示封面 + 标题 + 年份/歌手副信息，形成与 Made For You 的视觉节奏差异。
  4. **Jump Back In（推荐单曲列表）**：**移除类似设置页的 `>` 箭头**，升级为真正音乐单曲行——48×48 `SCArtworkImageView`（6pt 圆角）+ 歌曲名 + 歌手名 + 右侧 `...` 选项按钮，并监听 `SCPlaybackDidChangeNotification` 高亮当前正在播放的曲目（绿色标题 + 波形图标）。
  5. **Recommended For Today（真实 API 推荐歌单）**：打造为**焦点大卡横滑区**（`196pt` 宽焦点卡片，封面底部带极轻渐隐暗角与右下角半透明绿色播放角标，突出真实远端推荐内容），并将加载/刷新/空态/错误重试升级为统一的精致内联状态条（带小菊花与胶囊 Retry 按钮）。

#### 2) 搜索页 (`SCSearchViewController`, `SCSearchView`, `SCMusicBrowserView`, `SCCategoryCell`, `SCSearchResultCell`)
- **严守业务不破坏**：完全保留现有防抖（300ms）、`markedTextRange` 中文输入法保护、`requestNumber` 竞态丢弃、分页去重、取消与 `SCSearchHistory` 逻辑。
- **顶部与搜索框**：
  - 大标题 `"Search"` + 右侧精致时钟图标胶囊 `"Recent"`（替代裸露文字按钮，保留 `UIMenu` 搜索/删除/清空功能）。
  - 搜索栏采用 `#1C1C1E` 圆角容器（`12pt`）+ 1px 聚焦态微白描边，编辑时平滑动画展开/收起 `Cancel` 按钮。
- **浏览态（Browse All）**：
  - 升级 `SCCategoryCell`：精致深邃低饱和色板 + 对角线柔光 `CAGradientLayer`（复用单图层、在 `layoutSubviews` 更新 frame）+ 旋转专辑缩略图配真实柔和投影，卡片高宽比更舒展（104pt 高）。
- **搜索结果态**：
  - 顶部筛选胶囊（`Songs / Artists / Albums / Playlists`）统一样式，切换时轻触觉反馈 + 平滑选中态。
  - `SCMusicItemCell` 增强类型区分：歌手正圆头像、歌单/专辑/单曲 8pt 圆角封面、增加单曲正在播放绿色高亮。
  - 将底部悬空的 `statusButton` 改为更优雅的 Footer / 状态容器；使用统一 `SCStateView` 呈现 Loading（细腻活动指示器）、Empty（搜索无结果插画图标 + 引导文案）、Error（断网/不可用提示 + 胶囊 Retry 按钮）。

#### 3) 音乐资料库 (`SCLibraryViewController`, `SCLibraryView`, `SCLibraryItemCell`, `SCLibraryOptionsViewController`)
- 顶部头像 + `"Your Library"` 排版优化，搜索与新建按钮统一为 36pt 圆形浅色玻璃图标按钮（扩大热区至 44pt）。
- 筛选胶囊（`Playlists / Artists / Albums / Downloaded`）与工具栏（排序下拉 + 列表/网格切换）统一图标权重与间距。
- 列表/网格切换加入轻微 `UIView` 淡入过渡；网格卡片优化封面比例与留白，歌手项自动居中对齐名字；列表项清晰呈现类型与 `· Local` 标识。
- 空状态接入统一 `SCStateView`；`SCLibraryOptionsViewController` 弹窗同步采用 `#1C1C1E` / `#1DB954` Design System Token。

---

### Phase C：歌单详情页、专辑详情页、歌手详情页

#### 1) 歌单详情页 (`SCPlaylistDetailViewController`, `SCPlaylistDetailView`, `SCPlaylistHeaderView`, `SCPlaylistTrackCell`)
- **全屏通栏沉浸布局**：
  - `collectionView` 顶部直接延伸至 `self.mas_top`（状态栏下方），`SCPlaylistHeaderView` 顶部留出安全区 + 导航栏高度，彻底消除顶部死板黑条！
  - 导航栏（返回按钮 + 标题）改为透明悬浮层，返回按钮带柔和深色半透明圆形底托；随着页面向上滚动，封面平滑缩放淡出，顶栏渐变为磨砂玻璃背景并柔和淡入歌单标题。
- **异步动态封面渐变**：
  - `SCArtworkImageView` 支持图片加载完成回调（不改动下载缓存架构），拿到封面图后通过 `SCArtworkColorExtractor` 异步提取低饱和主题色，平滑动画更新 `SCPlaylistDetailView` 根部 `CAGradientLayer`（`[extractedTop, extractedMid, #121212]`）。
- **Header 排版与操作栏**：
  - 居中大封面（`220–236pt` 自适应屏幕宽度，`12pt` 圆角 + 外层阴影容器避免 `clipsToBounds` 裁剪阴影）。
  - 标题精调为 `26pt Bold`（中英文俱佳），简介 `14pt Regular`，创建者行增加小型徽标/圆形标识 + `27 songs · 27 loaded` 精致元信息行。
  - 操作栏均衡排布：左侧收藏（带弹性缩放动画）、下载、更多；右侧 Shuffle（带激活小绿点）+ 54pt `#1DB954` 圆形主播放按钮（带播放/暂停实时同步 + 微弱绿色环境投影）。
- **歌曲列表与当前播放高亮**：
  - `SCPlaylistDetailViewController` 监听 `SCPlaybackDidChangeNotification`，实时高亮当前正在播放的歌曲（绿色标题 + 封面角标/音律指示），不改变任何播放队列或分页请求逻辑。
  - 将底部悬空的 `statusButton` 改为内嵌在列表底部的紧凑 Footer 风格（或平滑贴底胶囊），避免与 TabBar 冲突。

#### 2) 专辑详情页 & 歌手详情页 (`SCCatalogDetailView`, `SCAlbumHeaderView`, `SCArtistHeaderView`, `SCNumberedTrackCell`, `SCReleaseControlsCell`)
- `SCCatalogDetailView` 全面升级为全屏通栏沉浸架构（同歌单详情），消除 `Artist.png` 顶部的纯黑断层！
- 歌手详情页大图直接从屏幕最顶部延展，配合三段自然暗角渐变过渡到 `#121212`，并支持下拉微幅拉伸视差感。
- 专辑详情页接入异步封面动态渐变背景 + 封面阴影容器 + `SCArtworkImageView` 支持远端 `artworkURL`。
- `SCNumberedTrackCell` 升级：接入 `SCArtworkImageView`；用 crisp SF Symbols（`waveform` / `pause.fill`）替换生硬 Unicode `♫` / `Ⅱ`。
- `SCReleaseControlsCell` 升级：歌手 `Follow / Following` 改为精致全胶囊按钮，主播放按钮与歌单详情页完全统一。

---

### Phase D：迷你播放器、全屏播放器、播放队列、歌词页面

#### 1) 迷你播放器 (`SCMiniPlayerView` + `SCMainTabBarController`)
- **修复远端封面**：将 `artwork` 替换为 `SCArtworkImageView`，调用 `[self.artwork showURL:state.track.artworkURL placeholderName:state.track.artworkName]`，彻底解决远端歌曲显示爱心占位图的 Bug！
- **iOS 26 液态玻璃原生融合 + `< iOS 26` 高级毛玻璃**：
  - iOS 26（运行于 `UITabAccessory` 内）：背景采用透明 + 极轻动态封面色微晕（alpha `0.18`），无双层圆角嵌套黑框，封面同心圆角，视觉如原生 Apple Music 般一体成型。
  - `< iOS 26`：采用 `UIBlurEffectStyleSystemChromeMaterialDark` 毛玻璃 + 动态色微晕 + 1px `hairline` 边框 + 柔和阴影，悬浮于 TabBar 上方 `6pt`。
- **完整控件与进度指示**：
  - 左侧 `40×40` 封面（带微描边）+ 中间双行标题/歌手（清晰层次）+ 右侧 `Play/Pause` + `Next` 按钮（直接绑定现有 `SCPlaybackManager.sharedManager skipBy:1`）。
  - 底部嵌入一条 `2pt` 超细实时进度条（监听 `SCPlaybackProgressDidChange` 平滑更新，无重建约束），采用 `#1DB954` 亮色或纯白进度填充。

#### 2) 全屏播放器 (`SCPlayerViewController`, `SCPlayerView`, `SCPlayerControlsView`, `SCPlayerProgressView`, 新增 `SCScrubberView`)
- **全屏沉浸动态氛围**：
  - 封面切换为 `SCArtworkImageView`（支持远端高清封面 + 切歌平滑淡入/缩放过渡），异步提取封面主色并平滑动画更新背景三段 `CAGradientLayer`（主色深调 -> 中间过渡 -> `#080808`）。
  - 封面包裹在独立阴影容器中，播放时尺寸 100% 舒展、暂停时微妙收缩至 `0.94`（Apple Music 标志性交互，尊重 Reduce Motion！）。
- **顶部导航与标题区**：
  - 增加精致顶部下拉指示条（Grabber）+ 左侧收起按钮 + 居中来源信息（`PLAYING FROM` 微距大写 + 来源名称）+ 右侧更多按钮。
  - 歌曲名（24pt Bold）+ 歌手名（16pt `#B3B3B3`）+ 右侧带弹簧缩放动效与触觉反馈的收藏按钮。
- **歌手与进度条之间的内联实时歌词条（点击进入歌词详情页）**：
  - 位置严格放在 `artistLabel` 下方、`progressView` 进度条上方，形成「封面 → 歌名/歌手 → 当前播放歌词 → 进度条 → 主控键」的自然听歌视觉流。
  - 直接复用现有 `SCLyricsProvider` + `SCLyricsTimeline`（带 `generation` 校验防快速切歌串行，无新增定时器，仅在歌词行索引变化时刷新，零业务接口改动）：
    - 有时间轴歌词：实时显示当前正在播放的歌词单行（`14pt Medium`, `white@86%`），切行时带 `0.2s` 柔和淡入淡出过渡（尊重 Reduce Motion），右侧附极轻量提示箭头 `chevron.right`（`white@38%`）；间奏/前奏期柔和显示首句或下一句提示。
    - 无时间轴/无歌词/加载中：低存在感展示首句或 `"Loading lyrics…"` / `"Lyrics unavailable"`（`white@38%`），保持高度稳定、不引起进度条跳动。
  - **点击交互**：点击整条内联歌词区域（按压微缩 + 轻触觉反馈），直接跳转进入全屏沉浸式歌词详情页 `SCLyricsViewController`；同时保留顶部 `...` 菜单中的 `"Lyrics"` 作为备用入口，底部工具栏保持极简对称（左侧输出设备，右侧分享 + 播放队列）。
- **自定义纤细进度条 (`SCScrubberView`)**：
  - 替换 iOS 26 上过于笨重的默认药丸 `UISlider`！用原生 `UIControl` + Masonry + Core Animation 实现纤细 `4pt` 轨道（拖动时平滑加粗至 `7pt` 并浮现小巧圆形游标 + 轻微触觉反馈），下方左右分别展示**等宽数字**已播时间（`1:24`）与剩余时间（`-2:18`）。
  - **真实音质胶囊（仅在真实解析到 `SCPlaybackManager.sharedManager.currentResource` 时显示）**：在进度条下方居中展示低调的半透明胶囊（如 `STANDARD · 128 KBPS` 或 `HIGHER · 320 KBPS` / `TRIAL`），点击可弹出音质切换菜单调用现有 `resolveCurrentResourceWithQuality:`（不涉及任何虚假音频播放宣称，本地预览曲目自动隐藏）。
- **主控区与底部工具栏**：
  - 主控 5 键（Shuffle / Previous / 68pt 白色主播放暂停圆钮 / Next / Repeat），激活态带 `#1DB954` 着色 + 底部 4pt 指示小绿点，所有按钮带按压缩放反馈。
  - 底部工具栏保持克制对称：**输出设备**（左）、**分享** + **播放队列**（右），将歌词主入口聚焦在歌手与进度条之间的内联实时歌词条上。
- **手势与转场**：支持顶部下滑交互关闭（优雅结合 `SCPlayerViewController` 现有模态展示），尊重 Reduce Motion。

#### 3) 播放队列 (`SCPlaybackQueueViewController`, `SCPlaybackQueueView`, `SCPlaybackQueueCell`)
- 接入 `SCArtworkImageView` 修复远端歌曲封面不显示问题。
- 背景改用深色毛玻璃材质 + 精致分区标题（`Now Playing` / `Next Up`），当前播放曲目卡片微弱高亮背景 + 绿色波形图标，按压交互更细腻。

#### 4) 歌词页面 (`SCLyricsViewController`, `SCLyricsView`, 新增 `SCLyricsLineCell`)
- **修复系统白底 Bug**：将翻译切换按钮改为 `UIButtonConfiguration` 胶囊样式（选中态半透明白底黑字/图标或 `#1DB954` 边框，彻底消除 `UIButtonTypeSystem` 白方块 Bug！）。
- **异步封面动态主题背景**：移除硬编码 `SCCover06..11` 字典，改为与全屏播放器一致的 `SCArtworkColorExtractor` 异步取色，支持所有本地与远端曲目！
- **Apple Music 级歌词视觉层次**：
  - 顶部显示迷你 `36×36` `SCArtworkImageView` + 歌名/歌手 + 返回/分享。
  - 自定义 `SCLyricsLineCell`（全 Masonry 布局）：当前行 `28pt Bold` 纯白 + 清晰译文（`16pt Medium`, 85% 白）；已唱行 `24pt Semibold` 30% 白；未唱行 `24pt Semibold` 48% 白；行间距舒展，长句自然折行。
  - 为歌词列表容器添加上下边缘透明度渐隐 `CAGradientLayer` mask（在 `layoutSubviews` 更新 frame，不重复创建）。
  - 底部控制区复用新纤细 `SCScrubberView` + 播放按钮 + 胶囊形态的翻译开关与 `"Back to current lyric"` 悬浮提示胶囊。

---

### Phase E：全局导航、辅助页面统一、动效精修、性能优化与回归测试

1. **TabBar & NavigationBar (`SCMainTabBarController`, `SceneDelegate`, `SCTheme`)**：统一暗色毛玻璃/Liquid Glass 外观、图标选中态、文字字号与安全区，不破坏导航层级。
2. **辅助页面视觉收敛**：侧边栏 (`SCSidebarViewController` / `SCSidebarItemCell` / `SCRootContainerViewController`)、个人主页 (`SCProfileView` / `SCProfileHeader`)、设置页 (`SCSettingsView` / `SCSettingsCell` / `SCStorageUsageView`) 统一替换为 Design System Token，消除剩余硬编码色值，优化 `Playback` 设置页滑块与侧边栏材质。
3. **全局动效与触觉反馈审核**：确保所有动画遵循 `UIAccessibilityIsReduceMotionEnabled()`，无持续空转定时器，无 Block 循环引用。
4. **UI 性能与 Masonry 红线全量扫描**：
   - 扫描全部改动 `.h/.m` 零原生约束 / 零业务 frame 布局；
   - 校验所有 Cell `prepareForReuse` 均取消异步图片/取色任务；
   - 校验所有 `CAGradientLayer` 仅创建一次且在 `layoutSubviews` 内关闭隐式动画更新 frame；
   - `clang-format --dry-run --Werror` 全通过；
   - Debug Simulator + Release 构建全通过 + iPhone 17 Pro 实机模拟器运行截图与前后对比；
   - 完善 `docs/design/UI-Redesign-Plan.md`（补齐优化后截图对比）并编写 `docs/learning/09-UIKit-Redesign-and-Animation.md`。

---

## 5. 严格遵守的业务边界（零触碰清单）

本次全阶段重构 **绝对不会修改** 以下业务与工程配置：

- `Spotify/Core/Network/SCNetworkClient.*`
- `Spotify/Common/Services/SCNeteaseMusicService.*`
- `Spotify/Common/Services/SCPlaybackResource.*`
- `Spotify/Config/*`（含 `Debug/Release/Remote/Local.xcconfig`、`Info-Local.plist`）、`Spotify/Info.plist`、ATS 及签名配置
- `Spotify/Home/Data/SCHomeDataProvider.*` & `SCRemoteHomeProvider.*`
- `Spotify/Search/Models/SCSearchDataProvider.*` & `SCSearchResultModel.*`（及搜索防抖/Request Generation/中文输入法/分页/历史逻辑）
- `Spotify/Playlist/Models/SCPlaylistDetailProvider.*` & `SCPlaylistDetailModel.*`
- `Spotify/Player/Services/SCPlaybackManager.*` & `SCPlaybackSnapshot.*`（不提前实现 Task 10 `AVPlayer`）
- `Spotify/Player/Lyrics/Services/*` & `Models/*`（不提前实现 Task 14 动态歌词系统）
- `Spotify/Library/Models/SCLibraryStore.*` & `Spotify/Common/Models/*`
- `Spotify/Podfile`（不引入任何新第三方依赖）

> 注：经排查，目前所有 UI 升级均可在现有公开 Model 属性与 `SCPlaybackManager` / `SCArtworkImageView` 能力上实现，**无需修改任何业务接口**。若后续实施中遇到必须改动业务层的情况，将暂停并先向您说明原因和影响范围。

---

## 6. 计划新增与修改的文件清单

### 新增文件（Phase A/B 落地 Design System & 通用组件）
| 文件路径 | 职责 |
|---|---|
| `Spotify/Common/DesignSystem/SCColor.h/.m` | 语义化深色音乐色板与透明度工具 |
| `Spotify/Common/DesignSystem/SCTypography.h/.m` | Dynamic Type 字体层级、等宽时间字体、标签工厂 |
| `Spotify/Common/DesignSystem/SCSpacing.h` | 4pt 网格间距常量 |
| `Spotify/Common/DesignSystem/SCCornerRadius.h` | 统一圆角阶梯常量 |
| `Spotify/Common/DesignSystem/SCIcon.h/.m` | SF Symbols 配置与图标按钮工厂 |
| `Spotify/Common/DesignSystem/SCAnimation.h/.m` | 统一动效曲线、按压缩放、收藏弹跳、触觉反馈（支持 Reduce Motion） |
| `Spotify/Common/DesignSystem/SCGradient.h/.m` | 渐变配置工具 + 后台异步封面主色提取缓存 (`SCArtworkColorExtractor`) |
| `Spotify/Common/DesignSystem/SCImagePlaceholder.h/.m` | 封面渐变占位与骨架态 |
| `Spotify/Common/DesignSystem/SCStateView.h/.m` | 统一 Loading / Empty / Error 状态视图 |
| `Spotify/Common/DesignSystem/SCTheme.h/.m` | Design System 统一导入入口与全局外观配置 |
| `Spotify/Player/Views/SCScrubberView.h/.m` | 自定义纤细音乐进度条（Phase D） |
| `Spotify/Player/Lyrics/Views/SCLyricsLineCell.h/.m` | 自定义高对比度沉浸歌词行 Cell（Phase D） |
| `docs/design/UI-Redesign-Plan.md` | UI/UX 重设计主文档（持续更新截图与验收记录） |
| `docs/learning/09-UIKit-Redesign-and-Animation.md` | UIKit/Masonry/Core Animation/CAGradientLayer/UIVisualEffectView 技术学习文档（Phase E） |

### 计划修改的现有文件
- **Phase B（Design System 接入 + Home / Search / Library）**：
  - `Spotify/Common/Views/SCMusicStyle.h`、`SCArtworkImageView.h/.m`、`SCPlaylistCardView.m`、`SCTrackCell.h/.m`、`SCMusicItemCell.h/.m`、`SCMusicBrowserView.h/.m`
  - `Spotify/Home/ViewControllers/SCHomeViewController.m`、`Views/SCHomeView.m`、`SCHomeHeaderView.m`、`SCHomeSectionHeaderView.m`、`SCHomeShortcutCell.m`、`SCHomePlaylistCell.m`
  - `Spotify/Search/ViewControllers/SCSearchViewController.m`、`Views/SCSearchView.h/.m`、`SCCategoryCell.m`
  - `Spotify/Library/ViewControllers/SCLibraryViewController.m`、`SCLibraryOptionsViewController.m`、`Views/SCLibraryView.m`
  - `Spotify/Spotify.xcodeproj/project.pbxproj`（仅注册新增 UI 文件，不修改任何签名/Build Setting/xcconfig）
- **Phase C（Playlist / Album / Artist 详情页）**：
  - `Spotify/Playlist/ViewControllers/SCPlaylistDetailViewController.m`、`Views/SCPlaylistDetailView.h/.m`、`SCPlaylistHeaderView.h/.m`、`SCPlaylistTrackCell.h/.m`
  - `Spotify/Common/Views/SCCatalogDetailView.h/.m`、`SCNumberedTrackCell.h/.m`、`SCReleaseControlsCell.m`
  - `Spotify/Album/Views/SCAlbumDetailView.m`、`SCAlbumHeaderView.m`
  - `Spotify/Artist/Views/SCArtistDetailView.m`、`SCArtistHeaderView.m`
- **Phase D（Mini Player / Full Player / Queue / Lyrics）**：
  - `Spotify/Common/ViewControllers/SCMainTabBarController.m`
  - `Spotify/Player/Views/SCMiniPlayerView.h/.m`、`SCPlayerStyle.h`、`SCPlayerView.h/.m`、`SCPlayerControlsView.m`、`SCPlayerProgressView.h/.m`
  - `Spotify/Player/ViewControllers/SCPlayerViewController.m`
  - `Spotify/Player/ViewControllers/SCPlaybackQueueViewController.m`、`Views/SCPlaybackQueueView.m`、`SCPlaybackQueueCell.m`
  - `Spotify/Player/Lyrics/ViewControllers/SCLyricsViewController.m`、`Views/SCLyricsView.m`
- **Phase E（全局导航 / 侧边栏 / 个人主页 / 设置页 / 性能与收尾）**：
  - `Spotify/SceneDelegate.m`、`Spotify/Sidebar/ViewControllers/SCRootContainerViewController.m`、`SCSidebarViewController.m`、`Views/SCSidebarItemCell.m`
  - `Spotify/Profile/Views/SCProfileView.m`、`SCProfileHeader.m`
  - `Spotify/Settings/Views/SCSettingsView.m`、`SCSettingsCell.m`、`SCStorageUsageView.m`

---

## 7. UI 性能优化与后续维护规范

1. **零主线程阻塞**：封面主色提取统一在后台并发队列以 `24×24` 缩略图计算并写入 `NSCache`；图片下载继续复用 `AFImageDownloader` 单例缓存。
2. **杜绝复用错位**：所有列表/集合 Cell 在 `prepareForReuse` 中取消图片加载与异步取色回调，并使用 token 校验回调有效性。
3. **杜绝重复创建 Layer / 约束**：`CAGradientLayer` 作为视图根层（`+layerClass`）或懒加载单实例创建，仅在 `layoutSubviews` 中包裹 `CATransaction`（关闭隐式动画）更新 `frame`；Masonry 约束仅在 `setupConstraints` 中创建一次，状态变化仅使用 `mas_updateConstraints:`。
4. **避免离屏渲染**：阴影与圆角裁剪分离（外层容器设 `shadowPath` 投射阴影，内层 `SCArtworkImageView` 设 `cornerRadius` + `clipsToBounds`），避免 `masksToBounds = YES` 与 `shadowOpacity > 0` 共存于同一 Layer。
5. **后续维护约定**：
   - 禁止在任何 ViewController / View / Cell 中直接书写 Hex 色值或硬编码字号，一律调用 `SCColor` / `SCTypography` / `SCSpacing` / `SCCornerRadius`；
   - 所有新增自定义 View 严格保持 `#pragma mark - UI Setup` (`setupUI`) 与 `#pragma mark - Constraints` (`setupConstraints`) 分离，纯 Masonry 布局；
   - 每次改动后运行 `clang-format --dry-run --Werror` 与全量构建及模拟器视觉走查。

---

## 8. 阶段推进与最终验收记录

- [x] **Phase A**：源码与模拟器实测审查完成、Design System 架构定稿、视觉设计参考图与技术文档产出。
- [x] **Phase B**：落地 `Common/DesignSystem/` 全套规范 + 升级 `SCArtworkImageView` + 重设计首页 / 搜索页 / 音乐资料库。
- [x] **Phase C**：歌单 / 专辑 / 歌手详情页全屏通栏沉浸重设计 + 后台异步封面主色提取 + 当前播放高亮。
- [x] **Phase D**：迷你播放器（远端封面 + 下一首 + 2pt 进度线 + iOS 26 玻璃融合）/ 全屏播放器（自定义纤细 `SCScrubberView` + 歌手与进度条之间的内联实时歌词条 + 真实 `currentResource` 音质胶囊 + 下滑收起）/ 播放队列 / 歌词详情页（三层对比 + 边缘渐隐 + 修复翻译白块 Bug）。
- [x] **Phase E**：全局 `SceneDelegate` 导航外观 + 侧边栏（磨砂材质与弹簧抽屉）+ 个人主页（通栏渐变与悬浮玻璃栏）+ 设置页（Design System 收敛与图标徽章）+ 全量静态规范扫描 + [UIKit / Masonry / Core Animation 实战总结](../learning/09-UIKit-Redesign-and-Animation.md)。

### 8.1 最终静态检查与验证边界

| 检查项 | 结果 | 说明 |
|---|---|---|
| Apple `clang-format 17.0.0 --dry-run --Werror` | 通过 | 覆盖全部新增与修改的 Objective-C 文件 |
| Masonry / 零原生约束 / 零业务 `CGRectMake` 扫描 | 通过 | 全 `Spotify/` 目录零违规 |
| `leading/trailing` 与 `Left/Right` 混配检查 | 通过 | 全仓库排查并修复 6 处 `mas_safeAreaLayoutGuideLeft/Right` 混配崩溃隐患 |
| `plutil -lint project.pbxproj` | 通过 | `DesignSystem` 同步组、`SCScrubberView`、`SCLyricsLineCell` 注册合法 |
| 全项目 `.m` 文件 `clang -fsyntax-only`（iOS Simulator SDK） | 通过 | `0` 编译错误 |
| 业务边界检查 | 通过 | `SCNetworkClient`、`SCNeteaseMusicService`、`SCPlaybackResource`、`SCPlaybackManager`、各业务 Provider/Model、`Config/*`、`Podfile` 均零改动 |
| 完整 Xcode 链接构建 / 模拟器与真机视觉对比截图 | 待验证 | 按约定交由 Codex 与真机/模拟器走查最终验收并补齐优化后截图 |

