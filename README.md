<h1 align="center">Mrds HarmonyOS</h1>

<p align="center">
  <img src="docs/assets/readme-banner.png" alt="Mrds HarmonyOS · 每日大赛鸿蒙原生客户端" width="100%">
</p>

<p align="center"><b>每日大赛的 HarmonyOS 原生客户端</b> · ArkTS / ArkUI · 不套 WebView</p>

<p align="center">
  <img src="https://img.shields.io/badge/HarmonyOS-7%20%2F%20API%2026-0D8BFF?logo=harmonyos&logoColor=white" alt="HarmonyOS 7 / API 26">
  <img src="https://img.shields.io/badge/ArkTS-Native-0D8BFF" alt="ArkTS">
  <img src="https://img.shields.io/badge/ArkUI-Native-0D8BFF" alt="ArkUI">
  <img src="https://img.shields.io/github/v/release/lujih/mrds-harmony?label=release&color=FF4D2E" alt="Release">
  <img src="https://img.shields.io/github/license/lujih/mrds-harmony?color=FF7CA2" alt="GPL-3.0">
  <a href="https://github.com/deepseek-ai/deepseek-harness"><img src="https://img.shields.io/badge/powered_by-dsh-4D6BFE?style=flat-square&logo=deepseek&logoColor=white" alt="powered by dsh"></a>
</p>

<p align="center">
  <a href="https://github.com/lujih/mrds-harmony/releases/latest">下载</a> ·
  <a href="#功能">功能</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#隐私与权限">隐私</a> ·
  <a href="#license">License</a>
</p>

## 简介

Mrds HarmonyOS（`com.mrds.app`）是一个使用 **ArkTS / ArkUI** 原生构建的 HarmonyOS 客户端，支持 `phone` / `tablet`。界面不套 WebView：列表与详情解析站点服务端渲染的 HTML，图床图片在端内解密解码，播放页由**自研 `PlayerEngine`（Media Kit `AVPlayer` + `XComponent`）**驱动。

本项目是个人学习 ArkTS / ArkUI / HarmonyOS 原生开发的第三方客户端，与内容站点及其运营方**无隶属或合作关系**；客户端不提供、不托管任何站点内容。仓库只包含工程源码、合成测试数据与发布脚本，不包含站点快照、用户截图或个人签名材料。

## 功能

- **浏览**：首页信息流、20 个频道、关键词搜索、下拉刷新、分页加载与跨页去重。
- **平板 / 手机自适应**：窗口宽 ≥1080vp 时主导航切换为左侧 96vp 侧边栏（单一 `HdsTabs` 实例只切布局属性，跨断点不重建页签状态）；首页横向头条卡、频道 4 列、搜索推荐双列、我的双栏、短视频 600vp 居中舞台；浏览类内容宽 800/1040vp，阅读与设置类固定 800vp 行宽。手机端详情页封面为顶栏之下的 4:3 圆角版画，标题/元信息落在图下。详见 [docs/TABLET-UIUX.md](docs/TABLET-UIUX.md) 与 [docs/PHONE-UIUX-2026-12-29.md](docs/PHONE-UIUX-2026-12-29.md)。
- **详情**：标题/元信息/正文图文按原顺序渲染，正文内链可跳转站内文章或系统浏览器，图集懒加载全屏浏览，相关推荐，站点评论（拉取、提交、楼中楼分段展开）。
- **播放**：自研播控与手势层；0.5×–3.0× 倍速、适应/铺满/拉伸、双击 ±10s、横滑 seek、左侧亮度、右侧系统音量、长按 2× 临时倍速、锁定、横竖屏切换、毫秒级续播。
- **短视频流**：底栏中间「视频」页签进入竖向视频流（平板端舞台收进 600vp 居中竖列、两侧留黑）；Swiper 索引驱动仅当前播放、相邻卡片静默预加载、循环播放；单击暂停/继续、双击收藏并播放爱心动画、顶部静音、右侧收藏/评论/复制链接/查看详情；评论以约 70% 高度的半屏弹层展示，上方保留视频画面（横屏片源自动避让状态栏）并继续播放。详见 [docs/SHORT-VIDEO-FLOW.md](docs/SHORT-VIDEO-FLOW.md)。
- **离线**：图文离线缓存；视频下载中心（默认仅 Wi-Fi、串行队列、暂停/继续/重试/删除、软容量上限），多视频帖可按视频序号分别缓存与续播，完成后由本机回环 HLS 服务离线播放。
- **本机数据**：收藏、稍后再看、历史、搜索记录、播放进度、代理与线路设置，全部保存在应用沙箱。
- **线路**：人工只维护发布页种子；GitHub Actions 自动发现并验证国内/海外候选池、签名发布到独立数据分支；客户端本地并发探测选最快，保留最后可用快照并支持内置发布页应急解析。详见 [线路控制面设计](docs/ROUTE-CONFIG.md)。
- **更新**：应用内直接读取 GitHub Releases，展示版本说明与 HAP 名称/大小/摘要；不静默下载、不静默安装。

## 兼容性

| 项目 | 说明 |
| --- | --- |
| 目标平台 | HarmonyOS 7，`targetSdkVersion 26.0.0`（API 26） |
| 最低兼容 | HarmonyOS 6.0.0（API 20，`compatibleSdkVersion 6.0.0(20)`） |
| 设备类型 | `phone` / `tablet` |
| 构建工具链 | DevEco Studio 26 / `devecocli`，`compileSdkVersion 26.0.1.120` |

API 20–25 的旧系统分支有版本守卫与编译验证，但尚未在对应设备上实跑；音频、下载、亮度等能力在不支持时会降级或禁用。

## 快速开始

### 环境

- DevEco Studio 26 与 HarmonyOS SDK（API 26）
- 命令行构建工具 `devecocli`
- Node.js ≥ 18（只用于仓库测试，解析/发布守卫不依赖 npm 依赖）

### 准备与构建

```powershell
git clone https://github.com/lujih/mrds-harmony.git
cd mrds-harmony/MrdsApp

# 本地签名配置：从模板复制，用自己的证书信息填写；该文件已被 .gitignore 忽略
Copy-Item build-profile.example.json5 build-profile.json5

devecocli check arkts
devecocli build                      # 调试构建
# devecocli build --build-mode release --signing-config <你的签名配置>
devecocli run --device <serial>       # 连接设备后安装并启动
```

### 测试

```powershell
# 仓库根目录
npm run check    # UI 令牌门禁 + 全部 Node 测试
npm test
```

## 项目结构

```text
.
├── MrdsApp/
│   ├── AppScope/                 应用级配置与图标
│   ├── entry/src/main/ets/
│   │   ├── common/               Theme 令牌、SiteConfig、HtmlUtil、MaterialPolicy
│   │   ├── entryability/         启动初始化、窗口基线与避让区
│   │   ├── model/               Post / Detail / Comment / 路由参数
│   │   ├── net/                 HttpClient（缓存、预算、代理、跳转）
│   │   ├── pages/               首页、详情、播放、设置、离线视频、关于、隐私
│   │   ├── player/              PlayerEngine、PlayerOptions、系统音量监听
│   │   ├── service/             解析、线路、缓存、图片、下载、Store、更新检查
│   │   └── view/                FeedList、NetImage、DetailBody、播放器组件
│   └── entry/src/main/resources/ 资源、路由表、权限与备份配置
├── scripts/                      发布构建、dist 生成与 CI 辅助
├── tests/                        Node 解析/发布/更新检查测试与合成 fixtures
├── tools/                        UI 令牌门禁与爬虫辅助
├── docs/                         设计、测试、发布与审查记录
├── parser.json                   页面解析规则（列表/详情/搜索，与源码常量对齐；不含线路）
├── route-seeds.json              人工维护的发布页种子（只在发布页失效时修改）
├── .github/workflows/route-control.yml  Actions 每 10 分钟生成签名快照到 route-data 分支
├── version.json                  当前发行元数据
└── package.json
```

## 隐私与权限

- 无账号体系，无第三方统计或埋点。收藏、历史、搜索词、线路/代理设置、续播进度与下载内容只保存在本机应用沙箱。
- 清单权限四项：
  - `ohos.permission.INTERNET`：访问站点、图床、视频流与 GitHub 更新检查；
  - `ohos.permission.GET_NETWORK_INFO`：供系统下载器识别当前网络类型，用于「仅 Wi-Fi 下载」策略，避免消耗蜂窝流量；
  - `ohos.permission.VIBRATE`：收藏/复制时的 12ms 轻触感；
  - `ohos.permission.PRIVACY_WINDOW`：仅在直接上滑进入多任务或切到后台时临时开启系统隐私保护，避免最近任务卡片显示页面内容；回到前台立即关闭，不阻断前台截屏、录屏。
- 不申请通讯录、相册、位置、麦克风、摄像头等权限；应用备份关闭（`allowToBackupRestore=false`）。
- 网络代理由用户主动填写并保存在本机；默认不使用系统代理。
- 公开 HAP 为 `debug=false / buildMode=release` 的 release 构建，由维护者本地**调试证书**签名，只适用于已注册调试设备；其他设备请在 DevEco Studio 中用自己的证书重签。升级需保持相同签名。发布与历史版本见 [GitHub Releases](https://github.com/lujih/mrds-harmony/releases) 与 [docs/RELEASE.md](docs/RELEASE.md)。
- 应用面向 **18 周岁以上成年人**，包含成人向内容的浏览入口；请遵守所在地法律法规。

## 文档

- [CHANGELOG.md](CHANGELOG.md)：版本变更
- [docs/README.md](docs/README.md)：文档索引
- [docs/RELEASE.md](docs/RELEASE.md)：发布流程与资产策略
- [docs/TESTING.md](docs/TESTING.md)：当前测试入口、ArkTS/真机门禁与已知缺口
- [docs/ROUTE-CONFIG.md](docs/ROUTE-CONFIG.md)：线路远程配置、签名、同步自愈与自动监测
- [docs/TABLET-UIUX.md](docs/TABLET-UIUX.md)：平板端 UI/UX 设计规范（窗口级断点、侧栏、各页蓝图与模拟器验证）
- [docs/PHONE-UIUX-2026-12-29.md](docs/PHONE-UIUX-2026-12-29.md)：手机端 UI/UX 审查与打磨记录（Mate 60 Pro 模拟器）
- [docs/PERF-OPTIMIZATION-PLAN-2026-12-27.md](docs/PERF-OPTIMIZATION-PLAN-2026-12-27.md)：性能优化计划与冻结门槛
- [docs/archive/README.md](docs/archive/README.md)：历史版本、旧审查、历史计划与设计调研归档

## 致谢

- 每日大赛：内容来源站点。
- HarmonyOS Media Kit（`AVPlayer` / `XComponent`）、System Symbol 与 ArkUI 官方文档。
- HarmonyOS / ArkTS / ArkUI 社区。

## 反馈与贡献

- 问题与建议：[GitHub Issues](https://github.com/lujih/mrds-harmony/issues)
- 提交前请跑 `npm run check` 与 `devecocli check arkts`；更新行为时同步 README、CHANGELOG 与对应文档。
- 不要提交签名材料、真实抓取快照或个人截图。

## License

本项目基于 **[GNU General Public License v3.0](LICENSE)** 开源（`GPL-3.0-only`）。你可以使用、研究、修改与再分发；分发二进制时须随附许可文本并提供对应源码。第三方组件许可见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。
