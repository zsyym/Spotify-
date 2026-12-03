# Task 7.5 本地 API 部署与兼容性验收

日期：2026-11-27。Task 7.5 实施完成，有下列验证边界；停在 Task 8 之前。

## 接口实测

均为匿名只读 GET，无账号 Cookie、无解锁请求、未下载音频，数组分页 limit=1。公共服务探测经已有本机代理；本地服务直接访问上游。原始字段摘要见 [interfaces.json](task-7.5/interfaces.json)，不保存临时播放地址或歌词全文。

| 请求 | 本地 HTTP / code | 公共 HTTP / code | 字段与兼容性 |
|---|---|---|---|
| `personalized?limit=1` | 200 / 200 | 200 / 200 | result 数组，id/name/picUrl；推荐 DTO 可复用 |
| `playlist/detail?id=24381616` | 200 / 200 | 200 / 200（重试） | playlist 对象，id/name/coverImgUrl/tracks/trackIds；详情 Mapper 可复用 |
| `playlist/track/all?id=24381616&limit=1&offset=0` | 200 / 200 | 200 / 200 | songs 数组，ar/al/dt；列表 Mapper 可复用 |
| `cloudsearch?keywords=Blue&type=1&limit=1&offset=0` | 200 / 200 | 200 / 200 | result.songs/songCount；仅验证接口，未接入 Search Provider |
| `song/detail?ids=347230` | 200 / 200 | 200 / 200 | songs 数组，id/ar/al/dt；保持毫秒转秒 |
| `song/url/v1?id=347230&level=standard` | 200 / 200 | 200 / 200 | data 数组；同时检查条目 code、url、freeTrialInfo、time、expi |
| `lyric?id=347230` | 200 / 200 | 200 / 200 | lrc.lyric；仅验证字段，当前 Lyrics Provider 仍读取 Bundle |

公共歌单详情首次 25 秒响应读取未完成，产生 JSON 字符串截断错误；保留初次错误记录，不把 HTTP 200 当作业务通过。重试结果以 JSON 中 retry 为准。

同参播放地址两端均给出条目 code 200 和非空 URL，但本地 45035ms、公共 35030ms，且都有 freeTrialInfo。本地 end=45、公共 end=35，说明同 ID 的试听长度可能受部署版本、上游策略或匿名会话影响，不能把非空 URL 当作完整版授权。两端 expi 均 1200，不能持久化播放地址。未验证付费登录、会员权益、地域、403/301、地址过期或媒体实播，不伪造错误码结果。

兼容结论：已使用的推荐、详情、歌曲列表契约可复用；无需更改 Service、DTO、Mapper 或 Provider。HTTP 传输/JSON 错误由 NetworkClient failure 交付，Service 仍要求顶层 numeric code=200。未发现必须增加兼容分支的证据。接口数据不要求完全相同，推荐和权限结果具有动态性。

## 构建与运行

- Xcode 通过 DEVELOPER_DIR 显式指定，不更改系统 xcode-select。
- Debug 本地与 Release 远程：实际 xcodebuild build 均 `BUILD SUCCEEDED`；日志位于 /tmp/spotify75-build.log、/tmp/spotify75-release.log。
- Debug 产物 SCAPIBaseURL=http://localhost:3000/，Release=https://msapi.awup.cn/；Release 无 NSAppTransportSecurity。
- 仍有 Pods 最低部署目标过旧警告，未在本阶段改动依赖。
- iPhone 17 Pro / iOS 26.3：安装、启动、Log in → Enter App (Dev Only) → 首页，下滚看到真实推荐。打开“茶禅一味 · 古琴养心曲集”，标题、作者、说明和歌曲行可见，显示 `27 songs · 27 loaded`。服务日志记录 personalized?limit=6 与 playlist/detail?id=13887767163。
- [详情截图](task-7.5/LocalPlaylist.png)。该歌单完整前缀由详情复用，因此 UI 未另发分页请求；独立只读探测已验证 playlist/track/all。未声称验收多页滚动和真机。
- Apple clang-format 17.0.0：修改的 SCNetworkClient.m 已格式化，--dry-run --Werror 通过；git diff --check 通过。修改范围 .h/.m 未检出原生约束创建或 frame 布局；无 UI 布局改动。
- 实际审查 diff：改动局限配置与网络 BaseURL，保留单例、取消、超时、Cookie 策略、回调线程和业务层。没有提交或推送。

## 剩余风险与操作说明

生产 npm audit 官方源报告 basic-ftp、get-uri、pac-proxy-agent 三项 high，未强制跨 major 升级；服务限制为 127.0.0.1。审计原始报告在独立后端 run/audit-official.json。启动有匿名 token 初始化外部访问，Mac 睡眠、上游策略变化、端口冲突均可能导致不可用。本地部署不提供离线能力。

[完整部署、停止、故障排查、真机调试和技术学习](../learning/06-LocalAPI-MultiEnvironment.md)。不进入 Task 8。


## 真机环境补充验收

复用原配置机制完成 SDK 自动区分；个人设备主机仅保存在忽略的 Config/Local.xcconfig，本文不保存校园网 IP。技术细节、手动步骤及面试题见 [真机配置学习文档](../learning/07-iPhone-API-Environment.md)。

| 配置 | 最终 BaseURL | 构建与 plist |
|---|---|---|
| Debug Simulator | http://127.0.0.1:3000/ | BUILD SUCCEEDED；ATS 例外 key=127.0.0.1 |
| Debug iPhoneOS | http://本机Local配置的IPv4:3000/ | BUILD SUCCEEDED，arm64，CODE_SIGNING_ALLOWED=NO；ATS key 与该地址主机一致 |
| Release iPhoneOS | https://msapi.awup.cn/ | BUILD SUCCEEDED，CODE_SIGNING_ALLOWED=NO；无 ATS 例外、无本地网络描述 |

三个最终产物均已读取检查，URL 未截断。字典 key 的普通变量替换经实测不会生效，已用 Debug Info.plist 预处理修正并重建确认。保留 NSAllowsLocalNetworking，仅单个主机允许 HTTP，无 NSAllowsArbitraryLoads、无 TLS 降级。

缺少 Local.xcconfig 的 -showBuildSettings 实测成功，解析为 configure-local-api.invalid；代码会明确失败而不发送请求。个人文件已恢复，git check-ignore 命中且 git ls-files 无该文件。可提交源码、文档扫描未包含个人 IP。

模拟器重新安装启动；当前进程运行日志记录 Debug Local / Simulator / 回环 BaseURL，HTTP status=200；额外只读推荐探测业务 code=200。UI 工具进入首页后未能完成下滚确认，后续窗口不可用（noWindowsAvailable），因此本轮未重新宣称详情 UI 回归通过。上一阶段详情与列表截图/验收保留，Service、DTO、Mapper、Provider 本轮未改。

当前 API 监听 *:3000。devicectl 列出既有 iPhone 为 unavailable，未进行实体安装、联网或本地网络授权验收；用户此前 Safari 成功只作为网络环境输入。未改变 Apple Account、Team、证书、Bundle ID、签名策略或 Capabilities。Pods 的旧部署目标警告保留，三种构建均无阻塞。原上游依赖 high 风险仍存在。

新增或修改：.gitignore、Config/Debug.xcconfig、Config/Local.xcconfig.example、Config/Local.xcconfig（忽略）、Config/Info-Local.plist、SCNetworkClient.m、真机学习文档及本报告/路线图/旧学习文档说明。未改业务，未进入 Task 8，未 commit/push。
