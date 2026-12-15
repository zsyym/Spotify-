# Task 7.5 补充：iPhone 真机 API 环境与诊断

本次只处理环境、真机准备和网络诊断，未进入 Task 8。个人校园网 IP 仅存在被忽略的 Local.xcconfig 和本机临时构建产物中，不在本文记录。

## 实际改动与配置链

修改 `.gitignore`、`Spotify/Config/Debug.xcconfig`、`Spotify/Config/Info-Local.plist`、`Spotify/Core/Network/SCNetworkClient.m`；新增 `Spotify/Config/Local.xcconfig.example` 和本机 `Local.xcconfig`。另更新 Task 7.5 验收、路线图和学习文档。SCNetworkClient.h、Release.xcconfig、Remote.xcconfig、Info.plist、project.pbxproj、Scheme、Podfile 本轮检查后无需改动；工作区中上阶段未提交修改仍保留，不能把整个 git diff 都归为本轮。

Debug.xcconfig 保留 CocoaPods include，先定义缺省设备主机 `configure-local-api.invalid`，用 `#include? "Local.xcconfig"` 可选覆盖 SC_DEVICE_API_HOST。缺少文件时 Xcode 不报 include 错误，构建仍可进行；发起请求时 NetworkClient 明确提示并通过主线程 failure 返回配置错误，不发送网络请求、不静默切远程。

```xcconfig
SC_DEVICE_API_HOST = configure-local-api.invalid
#include? "Local.xcconfig"
SC_API_HTTP_HOST[sdk=iphonesimulator*] = 127.0.0.1
SC_API_HTTP_HOST[sdk=iphoneos*] = $(SC_DEVICE_API_HOST)
SC_API_BASE_URL = http:/$()/$(SC_API_HTTP_HOST):3000/
INFOPLIST_PREPROCESS = YES
INFOPLIST_PREPROCESSOR_DEFINITIONS = $(inherited) SC_LOCAL_ATS_HOST=$(SC_API_HTTP_HOST)
```

Local.xcconfig 只填写 `SC_DEVICE_API_HOST = Mac的IPv4地址`，不能填写协议、端口或路径。模板用示例地址，不包含个人 IP。IP 变化只改这一个文件，重新 Build 并启动进程，BaseURL 和 ATS 例外同步改变。`/$()/` 借助空变量保留 URL 的双斜杠，避免 xcconfig 的 `//` 注释截断。

Release 不 include Local.xcconfig，继续 `https:/$()/msapi.awup.cn/`。NetworkClient 增加 Release HTTPS 检查，误配置为 HTTP 时明确拒绝初始化，而非访问本地服务。命令行和 Xcode 手动高优先级覆盖仍可能改变任何构建设置，交付前应检查产物。

## xcconfig、Build Settings 和变量展开

xcconfig 是构建设置的文本来源，不是 App 启动后读取的配置文件。SDK 条件 `sdk=iphoneos*` 和 `sdk=iphonesimulator*` 匹配所选 SDK，而不是根据 Mac CPU 判断。Apple Silicon 上模拟器和真机都可能是 arm64，不能用 arm64 来识别真机。

常见设置优先级从高到低为：xcodebuild 显式参数、target Build Settings、target 的 xcconfig、project Build Settings、project 的 xcconfig、系统默认值。同级 include 按文本顺序处理；带 SDK 条件的值适用于匹配环境。列表设置覆盖时要保留 `$(inherited)`，否则可能丢失 Pods 的搜索路径或链接标志。可在 Xcode Build Settings → Levels 查看 Resolved，或用 `xcodebuild -showBuildSettings -json` 查实际结果。[Apple 设置层级](https://developer.apple.com/documentation/xcode/configuring-the-build-settings-of-a-target/)、[条件配置](https://developer.apple.com/documentation/xcode/adding-a-build-configuration-file-to-your-project)。

Info.plist 中 SCAPIBaseURL 的 `$(SC_API_BASE_URL)` 在构建阶段展开为字符串，安装后 Bundle 读取的是结果。实际验证发现 **字典 key 不会按同样方式展开**：最初 ATS key 残留 `$(SC_API_HTTP_HOST)`，因此不能只检查源码。现在 Debug 使用 Info.plist 预处理宏 `SC_LOCAL_ATS_HOST` 替换 key，再正常展开值；最终模拟器 key 为 127.0.0.1，设备 key 为 Local.xcconfig 中主机。不生成第二份个人 IP，不需要脚本改写源 plist。

Debug 定义 DEBUG=1、优化较少并保留开发入口；Release 用于分发、优化且不输出本轮日志。Scheme 的 Run=Debug、Archive=Release 已核查。构建配置与目标 SDK 是两个独立维度。iphoneos 使用真机 SDK 与设备 ABI；iphonesimulator 使用模拟器运行时与 ABI。TARGET_OS_SIMULATOR 来自 TargetConditionals.h，本项目只用它标记诊断目标，地址选择由 xcconfig 完成。

## 单例与日志

SCNetworkClient 仍由 dispatch_once 创建 AFHTTPSessionManager，从 Bundle 读取一次 BaseURL；没有增加运行时环境管理器或销毁单例。编译期决定环境，运行时只消费已经确定的配置。切换 Xcode 运行目标会触发对应 SDK 构建，修改地址后需重启 App，旧进程不会重新执行 once。

仅 DEBUG 下记录当前环境、Simulator/Device 和 BaseURL 的 scheme/host/port，成功/失败的 HTTP 状态码以及错误 domain/code 与固定原因文本。不记录 path、query、parameters、Cookie、Token、JSON 正文、localizedDescription 或 userInfo；后两者可能包含完整失败 URL。HTTP 状态 0 表示没有拿到 HTTP 响应，并不表示服务器返回了 0。原 NSError 完整交给调用者，日志脱敏不改变业务错误处理。

## ATS 和本地网络权限

ATS 是 URL Loading System 的传输安全策略；本地网络权限决定 App 能否访问局域网，两者独立。Safari 有自己的进程、权限和网络行为，Safari 成功不能证明 App 已获权限或满足 ATS。

Apple 当前文档说明 iOS 17 起数字 IP 不再默认放行，并支持在 NSExceptionDomains 中指定单个 IP/CIDR。本项目仅在 Debug 对当前 API 主机设置 NSExceptionAllowsInsecureHTTPLoads=true，保留 NSAllowsLocalNetworking 声明；不设置 NSAllowsArbitraryLoads、不降 TLS 版本、不放宽远程域名。例外无法按端口收窄，因此允许的是该 IP 的 HTTP，不仅是 3000。Release plist 无 ATS 例外。iOS 15/16 对 IP 的行为与新版不同，本轮未实际运行这些旧版本。[Apple 数字 IP 规则](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsallowslocalnetworking)、[单主机例外](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsexceptiondomains)。

Debug 具有 NSLocalNetworkUsageDescription，首次访问真机局域网时需用户授权。拒绝后到 iPhone 设置 → 隐私与安全性 → 本地网络打开本 App（也可在 App 设置页查找）。未增加 Bonjour 服务发现、组播能力或 multicast entitlement；数字 IP 单播不需要这些功能。不要为普通 HTTP 请求添加不必要的签名能力。[Apple 本地网络隐私说明 TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)。

| 现象 | 排查层次 |
|---|---|
| NSURLError -1022 | ATS 拒绝；检查已安装 App 的最终 plist，而非 Safari |
| -1003/-1006 | DNS 解析失败；本次数字 IPv4 不依赖 mDNS |
| -1004 | TCP 连接失败；核对地址、端口、服务监听、防火墙；不能仅凭此断定权限 |
| -1009 | 网络不可用，也可能与本地网络权限有关；在设备设置确认 |
| -1001 | 超时；检查校园网路由、隔离、服务和上游 |
| HTTP 非 2xx | 已到 HTTP 层，检查服务器日志和状态 |
| HTTP 200、业务 code 非 200 | Service 业务层错误，不用修改 ATS 解决 |

不从一个错误码武断认定权限被拒绝。本轮日志给出排查方向，不声称准确检测本地网络授权状态。

## 地址、Bonjour 和校园网

localhost/127.0.0.1 指当前运行主机。模拟器可访问 Mac 回环，iPhone 的回环指 iPhone 自己。Mac 局域网 IP 是手机可路由的目的地址；0.0.0.0 是服务端监听所有 IPv4 网卡的地址，不能作为手机 BaseURL。TCP 3000 必须与服务 PORT 一致；服务端 `HOST=0.0.0.0 ~/Desktop/SpotifyBackend/start.sh` 已由用户配置，本轮实测监听为 `*:3000`，未改后端。

Bonjour 是 Apple 的零配置发现体系，mDNS 负责常见 `.local` 名称解析，多播 DNS 通常使用 UDP 5353。它们与 HTTP 的 TCP 3000 不是同一层，校园网可能过滤多播，导致数字 IP 可访问而 `.local` 失败。项目当前不使用 Bonjour，仅作为对比讲解。

AP Isolation 可让同 Wi-Fi 客户端互相不可达；同 SSID 也不保证同网段或双向路由。用户已从手机 Safari 成功访问，说明当时该路径可达，不保证换 AP、IP 或 VPN 后仍成立。用同一个数字 IP 和端口验证，检查 Mac 防火墙，不为调试全局关闭防火墙。

## 真机签名与手动操作

已检查 Automatic Signing、既有 Team 和 Bundle Identifier，均未修改。Deployment Target=15.0，iPhoneOS SDK=26.2，Debug 真机 ARCHS=arm64。AFNetworking、YYModel、Masonry、LookinServer 的真机链接随实际未签名构建通过；Pods 仍有最低部署目标过旧警告，本轮未升级依赖。

开发签名通过证书和私钥证明开发者身份，provisioning profile 将 App ID、Team、允许设备和 entitlements 关联；未签名编译证明源码与链接可完成，不代表可安装。当前 devicectl 中 iPhone 状态 unavailable，因此没有执行实体安装或运行，也没有修改账号、证书、Team 或 Bundle ID。

请手动：

1. 用 Xcode 打开 Spotify/Spotify.xcworkspace，USB 连接并解锁 iPhone，在手机和 Mac 上接受设备信任。
2. 在 iPhone 设置 → 隐私与安全性开启开发者模式，按系统要求重启确认。
3. Xcode → Window → Devices and Simulators，等待设备准备完成，选择该 iPhone 作为运行目标。
4. Spotify target → Signing & Capabilities，核对现有 Team 与 Automatically manage signing。若缺账号/证书/profile，由本人登录 Apple Account 并处理；不要随意更换 Bundle ID。
5. Edit Scheme → Run 使用 Debug，确认 Build Settings Resolved 的 SC_API_BASE_URL 与 Local.xcconfig 对应。启动局域网服务后 Run。
6. 首次本地网络弹窗允许；必要时在设置恢复授权。若出现开发者 App 信任提示，在设置 → 通用 → VPN 与设备管理按系统引导处理。
7. 用现有开发入口进入首页，查看真实推荐、打开歌单并确认歌曲行；Xcode Console 应显示 Debug Local / iPhone Device 和 HTTP 状态。

## 验证记录与边界

实际执行 Debug Simulator、Debug iPhoneOS、Release iPhoneOS 三次 build，均 BUILD SUCCEEDED。真机两次均 CODE_SIGNING_ALLOWED=NO，为编译/链接验证。最终 plist 已用 plistlib 读取确认 URL 完整、ATS key 宏已展开；Release 不含 ATS 和本地网络描述。缺失 Local 文件的 showBuildSettings 验证成功并解析为 configure-local-api.invalid；测试后已恢复个人文件。

临时证据在 /tmp/sc-device-check/、/tmp/sc-device-check-simulator.log、/tmp/sc-device-check-device.log、/tmp/sc-device-check-release.log；其中可含本机地址，不提交。git check-ignore 命中 Local.xcconfig，git ls-files 无该文件。格式 dry-run 与 diff --check 通过，修改范围无原生约束或 frame 布局。业务 Service、DTO、Mapper、Provider 未改动。

模拟器本轮重新安装启动并进入首页；完整联网状态及回归边界见 Task 7.5 验收补充，不能将其等同真机通过。实体仍需上述手动操作后验收。校园网 IP 变化、App 网络权限、Mac 防火墙、旧系统版本行为、既有 Node 依赖 high 风险仍需关注；HTTP 明文只用于可信开发网络。

## 面试题与参考答案

1. **为什么不能用 arm64 判断真机？** Apple Silicon 模拟器也可用 arm64；使用 SDK 条件或 TARGET_OS_SIMULATOR。
2. **修改 xcconfig 后 App 为何仍访问旧地址？** 配置在编译阶段进入 Bundle，旧进程和 dispatch_once manager 不会自动更新；重建并重启。
3. **为什么 URL 写成 http:/$()/？** xcconfig 将 // 视为注释，空变量避免源码出现连续双斜杠，展开后才得到合法 URL。
4. **为什么 ATS 例外不能只写 $(HOST) 作 key？** 本次产物验证发现 key 未展开；用 Debug plist 预处理宏，最终检查产物。
5. **Safari 能访问为何 App 失败？** App 独立受 ATS、本地网络权限及自身地址配置约束，应逐层排查。
6. **ATS 和本地网络权限有何不同？** 前者约束传输安全，后者约束局域网访问授权，互不替代。
7. **0.0.0.0 能否作为客户端地址？** 它用于监听所有 IPv4 网卡；客户端用可达的具体地址。
8. **为什么不运行时重建网络单例？** 本阶段环境与构建目标一致，构建期确定可避免在途请求与旧会话生命周期问题。
9. **gitignore 能否移除已跟踪秘密？** 不能；本地配置从未被跟踪。若已提交需另行处理索引和泄露，不靠 ignore 隐藏。
10. **未签名 build 成功代表真机验收吗？** 不代表；还需签名、设备安装、开发者模式、权限与实际业务联网验证。
11. **如何排查 Build Settings 不符合 xcconfig？** 查 Levels/Resolved 和命令行覆盖，target 显式设置可能盖过配置文件。
12. **数字 IP 比 Bonjour 少了什么依赖？** 不依赖 mDNS 名称解析和发现，但仍依赖 IP 路由、TCP 监听和权限。

实际应用：SDK 条件、xcconfig include、预处理、Bundle 配置、Debug 日志、现有 GCD 单例与 AFNetworking。对比讲解而未新增实现：Bonjour/mDNS、运行时环境切换、组播 entitlement。UIKit/Masonry、YYModel、AVPlayer 和业务流程保持原有实现。
