# Task 7.5：网易云音乐 API 本地部署与多环境配置

日期：2026-11-27。

后续真机配置已补充于 [07-iPhone-API-Environment.md](07-iPhone-API-Environment.md)：Debug 模拟器现为 127.0.0.1，设备使用忽略的 Local.xcconfig，并采用单 IP ATS 例外。下文初次部署中的 localhost 与真机建议属于当时记录，以补充文档为准。
范围：服务部署和客户端环境配置；不进入 Task 8，不新增搜索、播放器、缓存业务。

## 选型与真实部署

用户提供的 [CSDN 文章](https://blog.csdn.net/2401_86200358/article/details/155243421) 展示 Node 服务与 JSON 调用思路。实际命令以上游当前文件为准，不能照抄过时仓库地址。

选择 [NeteaseCloudMusicApi Enhanced](https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced)。已实际克隆并阅读 README.MD、package.json、LICENSE、public/docs/home.md、app.js 和 server.js。README 说明原 Binaryify 项目 npm 仍有维护，不宜声称原项目完全停止；本次优先采用仍有活动的 Enhanced，未对所有分支做安全背书。

- 独立目录：`/Users/macbookair/Desktop/SpotifyBackend/api`。
- 版本：4.41.1；commit `23d9e9d7ee5dfeccfc3b15916ccd9da1f76d3ea4`。
- MIT 许可证要求分发时保留版权和许可声明；不授予音乐版权或账号访问权限。
- Node v24.12.0、npm 11.6.2。README 要求 Node 22+，package.json engines 为 >=12，采用更严格要求。
- README 推荐 pnpm；本次按用户现有 npm 环境执行 `npm install --omit=dev --ignore-scripts`，生成独立 package-lock.json。禁用 prepare/husky 安装钩子，生产运行已验证。
- package.json 的 start 是 `node app.js`，dev 才使用 nodemon；没有引入 Redis、数据库、WebSocket 或 PM2。
- 初始 3000 无占用；5000、7000 已由系统服务监听，未停止这些进程。
- GitHub 直连超时，经本机已有 HTTP 代理 127.0.0.1:7890 克隆和安装成功，未修改全局代理配置。服务本身直接访问上游。
- 上游含解灰功能，启动脚本显式设置 `ENABLE_GENERAL_UNBLOCK=false`、`ENABLE_PROXY=false`、`ENABLE_RANDOM_CN_IP=false`；没有调用解锁端点或传入伪造地区参数。源码启动仍会生成随机 IP 变量，但本次 IPv4 回环请求未进入 `::1` 的自动 IP 替换分支。

## 启动、停止与排错

前台启动（首次初始化会注册匿名访客 token 并获取密钥，需要联网）：

```sh
cd ~/Desktop/SpotifyBackend
./start.sh
```

默认 HOST=127.0.0.1、PORT=3000。脚本最终 exec node app.js，终端 Ctrl-C 停止。此次常驻启动使用：

```sh
cd ~/Desktop/SpotifyBackend
nohup ./start.sh > run/api.log 2>&1 < /dev/null &
echo $! > run/api.pid
```

停止前核对 PID 和命令，避免 PID 被重用后误杀：

```sh
cat ~/Desktop/SpotifyBackend/run/api.pid
ps -p "$(cat ~/Desktop/SpotifyBackend/run/api.pid)" -o pid,command
# 确认是本服务的 node app.js 后执行
kill -TERM "$(cat ~/Desktop/SpotifyBackend/run/api.pid)"
```

排错顺序：`lsof -nP -iTCP:3000 -sTCP:LISTEN` 确认监听；`curl --max-time 20 'http://localhost:3000/personalized?limit=1'`；查看 run/api.log；检查上游 DNS、网络和系统时间。EADDRINUSE 表示端口冲突；ECONNREFUSED 表示未监听或地址不对；进程存在但无监听可能仍在初始化。不要反复启动多个实例。Mac 睡眠或重启后需重新检查服务。日志和系统临时目录可能含匿名访客标识，不提交或分享完整日志。当前仅监听回环，不设置开机自启。

npm audit 默认镜像不支持审计接口；已通过官方 registry 重试，得到 3 项 high：basic-ftp、get-uri、pac-proxy-agent。建议上游升级后在独立后端回归；修复建议涉及 pac-proxy-agent major 变更，本轮未直接执行 audit fix --force。服务不要暴露公网或用作多人网关。

## Client-Server 与 HTTP 完整链路

App 是 Client，本地 Node 是 Server；Node 同时又是网易云上游服务器的 Client。API 服务适配参数、签名/加密与响应，不拥有音乐资源，也不能决定版权或登录授权。自建只减少公共第三方部署依赖，仍依赖网易云及媒体 CDN。

实际路径：点击首页 → SCHomeViewController 协调 → SCRemoteHomeProvider → SCNeteaseMusicService → SCNetworkClient → AFHTTPSessionManager → NSURLSession → TCP 连接 Mac 3000 → Express 路由 → Node 异步请求网易云 → JSON 经本地服务返回 → AFJSONResponseSerializer → Service 检查业务 code → YYModel DTO/Mapper → SCPlaylist/SCTrack → Provider 主线程交付 → UIKit 显示。封面另走图片请求；播放地址返回后媒体仍可能直接来自 CDN。

远程环境需要解析 msapi.awup.cn、建立 TCP 和 TLS、验证证书，再发送 HTTP。回环 HTTP 没有 TLS，ATS 的本地开发例外也不提供加密。GET 参数由 AFNetworking 编码，HTTP 200 只表示 HTTP 层成功；JSON 顶层 code、条目 code、空数组、空 URL、试听权限仍需分别检查。一次成功不保证永久可用。

## localhost、127.0.0.1 与监听

localhost 是本机名称，可解析到 IPv4 127.0.0.1 或 IPv6 ::1；127.0.0.1 是明确的 IPv4 回环地址。二者都不是 Mac 的局域网 IP。端口用于区分同一主机上的服务，3000 必须与 BaseURL 保持一致。本服务明确 HOST=127.0.0.1；0.0.0.0 表示监听所有 IPv4 网卡，会扩大可访问范围，不能当作客户端目标地址。

本次 localhost 从模拟器成功访问 IPv4 服务，实际验收解决了可能的 IPv6 解析差异；其他主机遇到问题应核对解析与监听，而不是放开 ATS 全局限制。

## 模拟器、真机与 ATS

iOS Simulator 运行在 Mac，能访问 Mac 回环服务；真机的 localhost 指手机自己，不能直接使用该 BaseURL。真机需与 Mac 同可信 Wi-Fi，用 Mac 局域网地址或 Bonjour `.local` 主机名，服务改为局域网监听，例如：

```sh
HOST=0.0.0.0 ~/Desktop/SpotifyBackend/start.sh
```

这会扩大监听范围，先停止回环实例、确认防火墙和可信网络，调试结束恢复默认。Debug 的 SC_API_BASE_URL 可改为 `http:/$()/你的Mac主机名.local:3000/`；不提交个人地址。手机需允许“本地网络”，检查 VPN/AP 隔离及 Mac 防火墙。真机未接入，本次未声称通过真机测试。

ATS 是 NSURLSession 的传输安全策略。Debug 使用 Config/Info-Local.plist，仅设置 NSAllowsLocalNetworking，允许本地主机开发；没有 NSAllowsArbitraryLoads，没有放宽远程域名 TLS。局域网调试优先使用 `.local` 名称，不假设数字 IP 在各 iOS 版本上有相同 ATS 行为。Debug 带 NSLocalNetworkUsageDescription，权限描述并不等于权限已授予。Release 使用 Info.plist，不含 ATS 例外和本地网络用途说明，已检查编译产物。

## BaseURL、xcconfig 与单例生命周期

SCNetworkClient 原来硬编码公共地址，现在从 Bundle 的 SCAPIBaseURL 读取。Info.plist 中 `$(SC_API_BASE_URL)` 由构建展开；Debug.xcconfig 为 localhost，Release.xcconfig 为原 HTTPS 公共地址。xcconfig 用 `/$()/` 避免 `//` 被当成注释，实际产物已确认展开为正确 URL。BaseURL 末尾保留 `/`，Service 的路由保持无前导斜杠的相对路径。

目标的 baseConfigurationReference 指向自有配置文件，再 include 对应 CocoaPods xcconfig，保留 inherited 依赖设置。继续使用既有 Debug/Release Build Configuration，避免复制 Pods 配置造成漂移。调试远程服务可在 Xcode Debug 的 SC_API_BASE_URL 用户设置覆盖，或命令行：

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -workspace Spotify/Spotify.xcworkspace -scheme Spotify -configuration Debug \
  -xcconfig Spotify/Config/Remote.xcconfig -sdk iphonesimulator \
  -derivedDataPath /tmp/SpotifyRemote build CODE_SIGNING_ALLOWED=NO
```

命令行 xcconfig 覆盖仅用于本次构建，Remote.xcconfig 不替代工程中的 Pods include。改环境后重新构建并退出重启 App。不要只改配置文件后期待运行中的 manager 自动变化。

`dispatch_once` 每个进程只初始化一次 AFHTTPSessionManager；本阶段不销毁重建 singleton，不在请求期间改变 baseURL，因此不会发生旧任务回调落到新环境的问题。取消请求、Cookie 禁用、15 秒超时和主线程 completionQueue 保持原样。NSAssert 检查 host 与尾斜杠用于开发期发现配置错误；发布构建配置由产物检查保证。没有增加运行时切换菜单。

## DTO、Mapper、Provider 兼容性

详见 [接口报告](../qa/Task-7.5-LocalAPI.md)。SCNeteaseMusicService 内私有 DTO 使用 YYModel；推荐 result.id/name/picUrl、详情 playlist、列表 songs 均符合本地样本。ID 保持字符串业务身份，不能转 32 位 int；歌曲 ar/al/dt 映射到歌手、专辑和秒，`dt / 1000.0` 保持不变。SCArtworkURL 继续只输出 HTTPS，未因为 API 本地 HTTP 而放宽封面安全。

SCRemoteHomeProvider 保留取消及 generation 迟到回调保护，SCPlaylistDetailProvider 保留 trackIds 顺序前缀复用及分页 offset，未更改 MVC 分工。当前 Search Provider 和 Lyrics Provider 使用本地数据，播放链路仍以现有实现为准；本次接口验证不等于已新增远程搜索、远程歌词或 AVPlayer 实播。

## 本地部署与缓存、代理与网关

本地部署是把 API 适配程序放在 Mac 运行，断网后上游歌曲、歌单和资源仍可能不可用。离线缓存需要客户端或服务端保存有授权的数据，设计有效期、容量、淘汰和一致性；本次没有实现。NSURLSession 或上游现有短期缓存也不等于业务离线能力。

正向代理替客户端选择外部出口；本次 127.0.0.1:7890 仅帮助 clone/npm/公共服务探测。反向代理提供固定入口并把请求转给后端，客户端无需了解后端位置；本地 API 在角色上是上游的适配/转发服务，同时存在业务协议转换，不只是透明代理。API 网关通常集中做认证、限流、路由、监控等。本次 Node 服务不是具备生产认证隔离的网关，不应直接暴露公网。后续缓存和并发优化必须基于真实测量与合法授权，不能用绕权机制换取成功率。
