# 每日大赛 · HarmonyOS 原生客户端（Mrds HarmonyOS）

<p align="center">
  <img src="https://img.shields.io/badge/HarmonyOS-API%2026-0D8BFF?logo=harmonyos&logoColor=white" alt="HarmonyOS API 26">
  <img src="https://img.shields.io/badge/ArkTS-Native-0D8BFF" alt="ArkTS">
  <img src="https://img.shields.io/badge/ArkUI-Native-0D8BFF" alt="ArkUI">
  <img src="https://img.shields.io/badge/license-GPL--3.0-FF7CA2" alt="GPL-3.0">
</p>

<p align="center"><b>简体中文</b> · <a href="https://github.com/lujih/mrds-harmony/releases/tag/v1.8.5">GitHub Releases</a> · <a href="#源码运行">源码运行</a> · <a href="#license">License</a></p>

## 声明

- 本项目为个人学习 ArkTS / ArkUI / HarmonyOS 原生开发的第三方客户端，与内容站点及其运营方无隶属或合作关系；客户端不提供、不托管任何站点内容。
- 仓库仅包含工程源码、合成测试数据与发布脚本，**不包含**站点抓取快照、用户截图或个人签名材料。应用运行时访问的第三方站点内容、商标与版权归各自权利人所有。
- 应用面向 18 周岁以上成年人，包含成人向内容的浏览入口；请遵守所在地法律法规。如认为仓库中的代码或名称侵犯了你的权益，请通过 [Issues](https://github.com/lujih/mrds-harmony/issues) 联系处理。

## 简介

使用 **ArkTS / ArkUI** 原生构建的 HarmonyOS 7 客户端（`com.mrds.app`），目标 **API 26.0.0**，支持 `phone` / `tablet`。界面不套 WebView：列表与详情解析站点服务端渲染的 HTML，图床通过 ImageKit 解密解码；v1.8.0 起播放页由**自研 AVPlayer + XComponent 播放器**驱动，拥有独立播控界面、手势层与设置面板，不再依赖 vendored UIVideo。

仓库自 **v1.7.0** 起全量开源（GPL-3.0），同时作为安装包发布仓库。历史分发仅包含发布说明与安装包；新的 `main` 是干净的源码起点。

> **Releases 风格**：参考 [Bika-HarmonyOS v1.5.4](https://github.com/LoMoCatAp/Bika-HarmonyOS/releases/tag/v1.5.4)，每个公开 Release 页面**只上传一个版本化 HAP**，正文是简短纯文本更新要点；不再附 `mrds-latest.hap`、`version.json`、`SHA256SUMS` 等额外资产。源码、GPL-3.0 许可与第三方声明随仓库/tag 提供；应用内更新检查直接从唯一 HAP 资产读取名称、大小与 GitHub SHA-256 digest。

## 版本说明

### v1.8.4 · 上一公开版本（两条独立音量路线、窗口生命周期与 UI 修复）

- **右侧手势只调应用内音量**：撤回 v1.8.3 的复合音量/手势程序化驱动 AVVolumePanel。`onPanUpdate` 只更新本地 `volumeValue`/HUD，`onPanEnd → commitGestureVolume → AVPlayer.setVolume([0,1])` 一次性提交；真机 release 滑动手势只有一条 `app volume committed=0.598 systemVolumeUntouched=true` 与一条 `MrdsPlayer: volume=0.598`，无系统音量事件。
- **系统音量由用户亲自操作**：底部扬声器按钮打开 `AVVolumePanel({})`，不传/不绑定 `volumeLevel`；只读 `PlayerSystemVolumeMonitor` 仅监听状态，不写系统音量也不回写 AVPlayer。亮度 HUD 继续显示真实 `brightnessPosition` actual，目标只由手势队列写入。
- **窗口生命周期**：挂载立即 `setWindowKeepScreenOn(true)` 保持播放页常亮；退出 `aboutToDisappear` 等待在途写入后固定 `setWindowBrightness(-1)` 交还系统亮度，并恢复宿主常亮基线/方向。release 日志 `keepScreenOn=true mounted`、`brightness init window=-1 target=0.0431 display=0.0431`、`window restored brightness=-1 keepScreenOn=false`。
- **UI 修复**：详情续播迷你条在拖动/惯性滚动时隐藏、停止后恢复；我的页四行与设置页普通/开关/关于行移除滞留的 `stateStyles.pressed`，改用触摸显式清零，点击导航/展开/开关后不再持续泛白。详见 [UI-1.8.4.md](docs/UI-1.8.4.md)。
- **发布验证**：ArkTS 0 error / 71 warning（warning 清理另行处理）；source contracts 30项、PlayerOptions6/6、UpdateService22/22；release 构建 37s044ms，HAP **992,638 bytes**，SHA-256 `0b9557b7567cfcc968c7f08639ace44a9c849980e64a13a0bcf9e26cdbe1596e`，验签成功并安装 Mate 60 Pro 复测。详见 [PLAYER-1.8.4.md](docs/PLAYER-1.8.4.md)。

**下载 v1.8.4**：[Mrds-HarmonyOS-1.8.4.hap](https://github.com/lujih/mrds-harmony/releases/download/v1.8.4/Mrds-HarmonyOS-1.8.4.hap) · [GitHub 发布页](https://github.com/lujih/mrds-harmony/releases/tag/v1.8.4)

**下载 v1.8.5**：[Mrds-HarmonyOS-1.8.5.hap](https://github.com/lujih/mrds-harmony/releases/download/v1.8.5/Mrds-HarmonyOS-1.8.5.hap) · [GitHub 发布页](https://github.com/lujih/mrds-harmony/releases/tag/v1.8.5)

> **本地未发布 v1.8.6 / 1000031（沉浸光感适配 + 向下兼容API20 + 下载中心重构）**：沉浸光感应用级 metadata `enable` + target26；`MaterialPolicy` 按 `deviceInfo.sdkApiVersion` 分级，API26+ 设置页原生 Toggle 接入 `systemMaterial`、真机 `immersiveSupported=true globalLevel=1`，旧系统保留品牌色自绘回退；HDS页签 API23+ 保持 IMMERSIVE+ADAPTIVE，API20~22 降级基础HdsTabs；AVDownloader/亮度读取同样版本守卫。按用户决定向下兼容基线为 **HarmonyOS 6.0.0(20)**，debug manifest实测 `minAPI=60000020 / targetAPI=260000026`；不进商店，不申请正式证书/profile，继续使用调试证书签名的自发行HAP；旧系统分支尚未在API20~25真机实测，工具链Beta/alpha升级在现有环境受阻。**下载中心**：启用`DOWNLOAD_ENABLED`，以系统AVDownloaderManager为API26后端重构为应用内离线库：默认仅Wi-Fi可切换、串行队列、20条/2GB软上限、事件+轮询、速度/已缓存量、暂停/继续/失败重试/删除/清完成、重启迁移、完成后持久复制并释放系统缓存；详情页状态化操作，设置页独立离线视频管理；移除对外导出。真机定位并修复缺失的 `GET_NETWORK_INFO` 权限与详情页缓存导致的过期签名地址；离线播放改由 `LocalMediaServer` 回环提供本地分片和 AES-128 密钥，真机完成 408.4MB/657.5MB 两条视频的下载与连续播放。详见 [DOWNLOAD-REDESIGN-1.8.6.md](docs/DOWNLOAD-REDESIGN-1.8.6.md)、[COMPAT-API20-1.8.6.md](docs/COMPAT-API20-1.8.6.md)、[IMMERSIVE-MATERIAL-1.8.6.md](docs/IMMERSIVE-MATERIAL-1.8.6.md)。未提交、未推送、未发包。

### v1.8.5 · 当前公开版本（增量步进系统音量、无黑膜播控、静音与长按倍速）

已发布。ArkTS warnings 71→9：异常处理59→0、deprecated onScroll 3→0；剩余9条均为 `module.json5` 已声明的 INTERNET×8/VIBRATE×1 权限静态提醒（[WARNINGS-1.8.5.md](docs/WARNINGS-1.8.5.md)）。播放器右侧手势采用**增量步进**：自适应步长 `max(20vp, 屏高/档位数)`，真机 `52.31vp/档`、16档，`rawSteps=trunc(-dy/step)` 每跨完整步长才 `delta=rawSteps-appliedSteps` 并在当前档位增减；实测4→5→…→8逐档、≥15溢出档位不累积、最大档反向一步立即14/15。`AVVolumePanel.volumeLevel` 真实写系统音量，`position {-1,-1}` + `height(1)` 常驻挂载隐藏原生条，仅显示自定义胶囊；`updateUi=true` 隐藏自定义 HUD。不叠加 AVPlayer.setVolume。左侧窗口亮度 HUD/缓存/退出-1保持。**播控全屏旁扬声器已修为真实系统静音切换**：常驻隐藏 AVVolumePanel 写入，真机4/15→0/15→4/15并收到系统事件。**UI 最终版**：彻底移除上下黑色渐变蒙层，控件直接悬浮在画面上；进度行40vp+操作行42vp，底距6vp、底栏预留84vp，移除深色胶囊底与锁钮圆底，竖屏/横屏原生快照确认无黑膜且更紧凑（[UI-1.8.5.md](docs/UI-1.8.5.md)）。**长按临时2.0×倍速**：LongPressGesture 500ms 触发，`onActionEnd` 与 `onActionCancel` 共用恢复用户原选倍速；`speedDone` 真机确认 1.5×→2.0×→1.5×，HUD显示“2.0× 长按倍速中”（[PLAYER-LONGPRESS-1.8.5.md](docs/PLAYER-LONGPRESS-1.8.5.md)）。已通过 release 构建、签名校验与 Mate 60 Pro release 真机复测（[PLAYER-1.8.5.md](docs/PLAYER-1.8.5.md)）。

### v1.8.3 · 上一已发布版本（复合音量联动系统 + 真实亮度显示；音量路线已由 v1.8.4 纠正）

- **系统音量真正联动**：新增只读 `PlayerSystemVolumeMonitor`（仅 `getVolumeByStream`/`streamVolumeChange`），使用官方 `AVVolumePanel` 组件显示并驱动系统媒体音量档位；**不调用任何系统音量 setter**。右侧手势通过 `volumeLevel` 让系统面板真实改变媒体音量档位（真机日志 `AVVolumePanel volumechange 9→3`、系统事件 `level=9/15…3/15 updateUi=true`）。
- **整体音量仍然无级**：`applyCompositeVolume(T)` 以系统档位向上取整做粗调 `L=ceil(T×15)`，再以 `AVPlayer.setVolume(appGain)` 连续浮点细调补足余量，`appGain×L/15≈T`。release 日志382次更新 `overall 0.584→0.199`，appGain每帧连续变化，跨档时系统4→3、appGain0.751→0.996，整体输出连续无台阶。底部扬声器按钮呼出原生系统音量面板供用户直接拖动。
- **亮度 HUD 改为真实屏幕读数**：实测发现窗口回读目标0.5046/1.0时，实际 `display.brightnessPosition` 只到0.4118/0.8078，因此 v1.8.2 显示 target 会与系统实际不符。v1.8.3 将请求目标 `brightnessTarget` 与真实显示 `brightnessLevel` 分离：HUD 和下一手势起点始终用 `brightnessInfoChange` 的实际 observed；只有系统跟随态才同步 target，窗口接管后 observed 只展示不回写目标。写入仍保留尾值必达队列/窗口回读/退页等待恢复。
- **验证与发布**：[docs/PLAYER-1.8.3.md](docs/PLAYER-1.8.3.md)；source contracts 26项、PlayerOptions6/6、UpdateService22/22；ArkTS 0 error/71 warning；release 模式构建 993,384 bytes，SHA-256 `d8f3bf768dd2ef58b8b1bfda9bc1224b9c8d9050e8d754276a56e02161fe39f8`，验签并在 Mate 60 Pro release 包复测复合音量与真实亮度。

**下载 v1.8.3**：[Mrds-HarmonyOS-1.8.3.hap](https://github.com/lujih/mrds-harmony/releases/download/v1.8.3/Mrds-HarmonyOS-1.8.3.hap) · [GitHub 发布页](https://github.com/lujih/mrds-harmony/releases/tag/v1.8.3)

### v1.8.2 · 上一公开版本（AVPlayer连续增益与真实亮度起点；系统联动已由v1.8.3完善）

- **应用内播放音量恢复为无级调节**：撤回 v1.8.1 写入系统整数档位的 `AudioManager.setVolume` 方案，删除 `PlayerSystemVolume`；右侧手势和静音按钮改走 `AVPlayer.setVolume()` 连续浮点 `[0.00,1.00]`，只影响本应用播放增益，不修改系统媒体音量。真机日志逐帧 `volume=0.607,0.606,0.605,0.604…`。
- **亮度值与实际显示一致**：进入播放页时若窗口跟随系统，读取 `display.getBrightnessInfo().brightnessPosition` 的真实屏幕亮度作为 HUD/手势起点（实测0.2392、0.5216，不再假设0.5）；监听 `brightnessInfoChange` 仅在跟随系统时同步。窗口接管后以连续 `setWindowBrightness(target)` 为准，约70ms节流合并、在途串行、手势结束 flush 最后目标，并回读 `getWindowProperties().brightness` 确认 `applied==window`；退页等待在途写入后恢复系统基线。
- **保留紧凑体验**：顶部108vp/底部152vp轻遮罩、中央播放/重播56vp、单行小胶囊 HUD 全部保持。v1.8.2 恢复 ArkTS 0 error / 71 warning（移除 deprecated 系统音量 setter 的2条告警）。
- **验证与发布**：[docs/PLAYER-1.8.2.md](docs/PLAYER-1.8.2.md)；source contracts 25项、PlayerOptions 6/6、UpdateService 22/22；release 模式构建 987,100 bytes，SHA-256 `93cfd9f59795bde18db945ec2beb165fd86a3e9162796f57e40c081e911f1330`，验签成功并在 Mate 60 Pro 安装复测连续窗口亮度回读与 AVPlayer 连续音量。

**下载 v1.8.2**：[Mrds-HarmonyOS-1.8.2.hap](https://github.com/lujih/mrds-harmony/releases/download/v1.8.2/Mrds-HarmonyOS-1.8.2.hap) · [GitHub 发布页](https://github.com/lujih/mrds-harmony/releases/tag/v1.8.2)

### v1.8.1 · 历史版本（遮罩收紧与紧凑 HUD；音量方案已被取代）

- **减少上下黑色遮挡**：控件渐隐遮罩顶部 170vp→108vp、底部 230vp→152vp，峰值透明度同步降低；播控隐藏时全屏无遮罩，暂停/显示控制时也不再出现两块大黑幕。
- **音量接入系统媒体音量**：新增 `player/PlayerSystemVolume.ets`，右侧上下滑与底部静音按钮直接读写系统媒体音量档位（Mate 60 Pro 实测 `min=0/max=15`），并监听 `streamVolumeChange` 同步硬件音量键/控制中心变化；HUD 百分比使用系统实际档位，静音后恢复上次非零档位。系统 API 不可用时才回退 AVPlayer 音量。
- **播控组件更紧凑**：中央播放/暂停视觉 76→56vp（热区72vp）、重播 72→56vp；快进/快退、音量、亮度、横滑 seek 的 HUD 从大卡片改为单行小胶囊（如 `音量 20%`、`亮度 66%`、`快进 10 秒`）。
- **验证与发布**：[docs/PLAYER-1.8.1.md](docs/PLAYER-1.8.1.md)；`source_contracts` 23项、PlayerOptions 6/6、UpdateService 22/22；release 模式构建 984,931 bytes，SHA-256 `f5b9354d6e73edf4a6db7f9d101d1242b727a7ed477a6ea8fdd15e6d845cd86d`，验签成功并在 Mate 60 Pro 安装复测系统音量。

**下载 v1.8.1**：[Mrds-HarmonyOS-1.8.1.hap](https://github.com/lujih/mrds-harmony/releases/download/v1.8.1/Mrds-HarmonyOS-1.8.1.hap) · [GitHub 发布页](https://github.com/lujih/mrds-harmony/releases/tag/v1.8.1)

### v1.8.0 · 自研 AVPlayer + XComponent 播放器初版

- **彻底替换老旧播控**：删除 `ui_video` / `ui_base` vendor 模块与依赖，新增 `entry/src/main/ets/player/`（`PlayerEngine`、`PlayerOptions`）及 `view/player/`（`PlayerHud`、`PlayerSettingsSheet`），全屏 `PlayerPage` 重写。
- **AVPlayer 引擎**：唯一实例持有与归属校验、安全 prepare/play/pause/seek/reset/release、`timeUpdate`/`durationUpdate`/`seekDone`/`bufferingUpdate`/`videoSizeChange`/`error`/`audioInterrupt` 全量回调、surface 先到/后到与重建重绑、seekDone 后回写实际 `currentTime`、缓冲双轨、错误重试重建、退后台暂停、节流续播落盘。
- **现代播控 UI**：暖白/朱砂玻璃质感；顶部标题/返回，中央播放/暂停/重播/加载/错误卡，底部自绘双轨进度条与时间；单击显隐、播放中 3.5 秒自动隐藏，暂停/拖动/设置时保持可见；底部倍速与比例胶囊、静音与全屏按钮。
- **完整手势**：双击左/右两侧 ±10 秒并显示 HUD、双击中央播放/暂停（350ms 防抖）；左侧上下滑调宿主窗口亮度、右侧上下滑调 AVPlayer 音量，带图标/百分比/进度条 HUD；横向滑动预览目标时间并松手精确 seek；进度条支持点击定位、按住拖动、放大拇指与时间预览气泡，`seekDone` 后按拖动前状态恢复播放。
- **播放设置与窗口**：0.5×/0.75×/1.0×/1.25×/1.5×/1.75×/2.0×/3.0×（`media.PlaybackSpeed` 枚举）；适应/铺满/拉伸（`media.VideoScaleType`）即时切换；底部抽屉在横竖屏均可用；锁定屏幕只保留解锁按钮；横屏/竖屏切换由宿主窗口管理，返回键依次关闭设置、退出横屏、再退出页面；退出恢复方向/系统栏/亮度/常亮基线。
- **验证**：`tests/player-options.test.mjs` 6 项纯函数/枚举映射测试；来源契约与 UI 令牌门禁；真机 Mate 60 Pro 覆盖播放/续播、双击、横滑、亮度/音量、进度拖拽气泡、倍速、三种比例、锁定、横屏面板与返回、后台暂停、完播与重播。详见 [docs/PLAYER-1.8.0.md](docs/PLAYER-1.8.0.md)。
- **发布事实**：[Mrds-HarmonyOS-1.8.0.hap](https://github.com/lujih/mrds-harmony/releases/download/v1.8.0/Mrds-HarmonyOS-1.8.0.hap) 是 Release 页面唯一附件；versionCode `1000025`，release 模式，**982,649 bytes / 0.94 MB**，SHA-256 `9ab5f1122c63c3e9aea00e83e997177a6bd801f93ffe482f71f786398a5f5b99`；`hap-sign-tool verify-app` 通过，使用维护者调试证书签名。

**下载 v1.8.0**：[Mrds-HarmonyOS-1.8.0.hap](https://github.com/lujih/mrds-harmony/releases/download/v1.8.0/Mrds-HarmonyOS-1.8.0.hap) · [GitHub 发布页](https://github.com/lujih/mrds-harmony/releases/tag/v1.8.0)

### v1.7.1 · 上一公开版本（更新检查状态刷新修复）

- 修复「关于 → 检查更新」的结果副标题/右侧动作文案不随检查状态实时刷新（`@Builder` 改为读取响应式状态的回调）。
- 真机验证：v1.7.0 公开包检查 GitHub API 返回“当前已是最新版本 v1.7.0”；随后发布 v1.7.1，旧包再次检查成功弹出“发现新版本 1.7.1”，展示发布说明、HAP 名称/大小与 SHA-256 摘要，点击「查看发布页」打开 GitHub Release 页面。
- 包含 v1.7.0 的全部功能与修复；HAP versionCode `1000024`，release 模式，0.97 MB，SHA-256 `abf85dbd3df43e62e09dfa6f8e42237a938e69aaa40364c9ad04d8155f3a41d8`。

**下载 v1.7.1**：[mrds-1.7.1.hap](https://github.com/lujih/mrds-harmony/releases/download/v1.7.1/mrds-1.7.1.hap) · [GitHub 发布页](https://github.com/lujih/mrds-harmony/releases/tag/v1.7.1)

### v1.7.0 · 首个公开开源版本

- 全量公开 ArkTS / ArkUI 源码、构建配置模板、测试与发布脚本；采用 GPL-3.0。
- **应用内检查更新接入 GitHub Releases**：独立访问 `api.github.com/repos/lujih/mrds-harmony/releases/latest`，数字比较 SemVer，忽略草稿/预发布，读取 HAP 资产名/大小/SHA-256 摘要，提示后打开规范化的 Release 页面；不会静默下载或安装。
- API 26 播放器修复：`XComponentController.onSurfaceCreated` 起播、宿主统一接管窗口/横竖屏/沉浸基线恢复、AVPlayer 幂等释放、`audioInterrupt`、错误恢复、毫秒续播与节流落盘。
- 数据与 UI 修复：启动先水合本地存储、Store 串行写、NetImage 复用防串图、图片/页面缓存、离线重试/取消、评论草稿、跨页去重、设置与隐私页状态。

**历史下载**：[mrds-1.7.0.hap](https://github.com/lujih/mrds-harmony/releases/download/v1.7.0/mrds-1.7.0.hap)（0.97 MB，SHA-256 `6d26f04cbd0879438ff0be9cd7985a752c1a31678fb1a392921c719fdbc736bf`）· [GitHub 发布页](https://github.com/lujih/mrds-harmony/releases/tag/v1.7.0)

| Release 资产 | 说明 |
| --- | --- |
| `Mrds-HarmonyOS-1.8.5.hap` | 当前版本唯一附件：release 模式构建的归档 HAP |

> 从 v1.8.0 起不再上传 `mrds-latest.hap` 别名、`version.json`、`SHA256SUMS`、`release-notes.txt`、`LICENSE`、`THIRD-PARTY-NOTICES.md` 等附件；这些内容保留在源码仓库/tag 或由 `scripts/gen_dist.mjs` 在本地生成校验。v1.7.0/v1.7.1 发布页也已清理为各保留一个归档 `mrds-1.7.x.hap`；旧的 `/releases/latest/download/mrds-latest.hap` 与 release 内 `version.json` 固定 URL 不再提供，请使用本页版本化下载链接或 GitHub Releases API（应用内更新即走 API）。

> **签名说明**：公开 HAP 是 `debug=false / buildMode=release` 的 release 模式构建，由维护者本地**调试证书**签名（与参考项目类似的公开侧载形态）。它只适用于 UDID 已注册的调试设备；其他设备请在 DevEco Studio 中用自己的证书签名，或对本包重签后再安装。升级时需保持相同签名；签名不同请先备份并卸载旧版。仓库不保存私钥/密码。

## 应用内检查更新

入口：**我的 → 设置 → 关于 → 检查更新**（`pages/AboutPage.ets` → `service/UpdateService.ets`）。

- 更新源是公开仓库的 GitHub Releases API，不依赖站点域名、镜像线路或 `version.json` 托管地址。
- 版本比较只接受严格 `vMAJOR.MINOR.PATCH` 数字版本；`1.7.10 > 1.7.9`、旧版本不会误报更新，无效版本/数组/HTML/非正式发布（draft/prerelease）均拒绝。
- 必须存在可用的 `.hap` 资产才提示更新；优先展示 GitHub API 返回的资产大小与 `sha256:` digest 摘要。
- 网络：优先 `@kit.RemoteCommunicationKit`（8s 连接/10s 传输，不跟随重定向），失败后改用独立 `@kit.NetworkKit` HTTP 兜底并正确释放请求/会话；默认显式不走系统代理，启用自定义代理时只经该代理，不绕过用户设置。
- 限流：429 或带 `x-ratelimit-remaining: 0` 的 403 会进入冷却期并提示稍后再试；普通 403、404、500、超时、断网分别给出明确错误。
- 用户点「查看发布页」后在系统浏览器打开 `https://github.com/lujih/mrds-harmony/releases/tag/vX.Y.Z`；应用不直接下载、不静默安装 HAP。

行为测试：`tests/update-check.test.mjs` 将实际 `UpdateService.ets` 经 DevEco SDK TypeScript 转译后运行，模拟 RCP/HTTP/系统版本，共 22 项（SemVer、草稿拒绝、HAP 资产、代理、限流、超时、资源释放等）。详见 [docs/TESTING.md](docs/TESTING.md)。

## 当前功能（与实际 UI 入口一致）

| 模块 | 现状 |
| --- | --- |
| 首页 / 频道 / 搜索 | 分页信息流、下拉刷新、搜索历史、频道切换；Feed 使用 LazyForEach + 请求代次 + 跨页去重；搜索仍只支持提交关键词后的列表，无自动补全接口 |
| 详情 | 标题/元信息/正文图文按原顺序渲染、图集全屏、相关推荐、站点评论（拉取/提交/楼中楼，提交需站点审核）；视频不在详情内联播放 |
| 播放 | v1.8.4 自研 `PlayerEngine`（Media Kit AVPlayer）+ `XComponentType.SURFACE` + 现代播控 UI：播放/暂停/重播、缓冲双轨进度条与拖动预览气泡、自动隐藏、单击显隐/双击两侧 ±10s/中央播放暂停、横滑 seek、左亮度（HUD/起点为屏幕真实 `brightnessPosition`）、右侧 **只调 AVPlayer 的连续无级应用内音量**（跟手仅本地 UI、手势结束一次 setVolume）、底部扬声器独立打开 `AVVolumePanel` 由用户调系统音量、单行紧凑 HUD、0.5×–3.0× 倍速、适应/铺满/拉伸、锁屏、横竖屏/退出全屏、音频焦点、错误重试、毫秒续播；页面存续保持常亮、退页固定 `setWindowBrightness(-1)` 交还系统；视频离线库可播；仍**没有**画中画、后台/锁屏播放、播控中心会话；单条视频无“下一集”实际对象 |
| 收藏 / 稍后再看 / 历史 | preferences 持久化 + 串行写队列；收藏会自动加入图文离线队列；取消收藏不再删除已离线文件 |
| 离线缓存 | 封面+正文图片本机落盘；部分失败会有限重试并在未完整时不标完成；图文离线缓存之外，视频离线库已启用（`SiteConfig.DOWNLOAD_ENABLED=true`，系统 AVDownloaderManager 下载，完成后由本机回环服务播放） |
| 设置 | 线路切换/自定义线路/自动同步/健康检查、HTTP 代理、封面隐私模糊、离线视频入口、缓存/历史/搜索清理、诊断信息；关于入口在我的页；无“自动播放”开关、无伪造线路正常状态 |
| 关于 / 隐私 | 版本/构建号取 bundleManager；检查更新对接 GitHub Releases；首次 18+ 确认；封面隐私模糊；备份关闭；清单权限仅 `INTERNET` 和 `VIBRATE`（收藏/复制 12ms 触感） |
| 主题 / 语言 | ARENA v5 夜间赛场 + 沉浸光感，强制深色；界面仅简体中文，不随系统语言切换 |

### 已知限制

- 真机首轮测试在 HUAWEI Mate 60 Pro（API 26 Release）覆盖安装升级、保留数据冷启动、首页/列表、详情、播放/续播、全屏旋转、退页沉浸恢复、后台暂停、我的/设置；另在 v1.7.0 公开 release HAP 实测 GitHub 更新检查（最新版提示），发布 v1.7.1 后实测“发现新版本”、HAP 摘要展示与打开 Release 页面。完整矩阵与未覆盖项见 [DEVICE-TEST-1.7.0.md](docs/deep-review-2026-12-14/DEVICE-TEST-1.7.0.md)。
- 公开 HAP 使用开发者调试证书签名，不是应用市场正式发布证书；`entry` 的 release 混淆开关仍关闭（详见 [docs/RELEASE.md](docs/RELEASE.md)）。
- Node 解析 fixtures 是**合成数据**，测试通过不替代真机站点/播放器行为测试；生产 ArkTS 解析器的直接单测仍待补。
- UI 仍有历史令牌硬编码债务（`tools/lint_ui_baseline.json` 登记，门禁只阻断新增）。
- 远端解析规则（`CHANNEL_PARSER_URL`）默认关闭；视频下载仅在本机离线库内使用；权限/隐私与第三方来源详见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。

## 源码运行

### 环境

- DevEco Studio 26（HarmonyOS SDK API 26）；目标/最低兼容均为 `26.0.0`，`phone`/`tablet`。
- 命令行工具：`devecocli`（本次构建环境为 1.3.14-alpha）；实际 release HAP 由 `compileSdkVersion 26.0.1.120` 工具链构建。
- Node.js ≥ 18（跑 Node 测试；解析/发布守卫不需要安装 npm 依赖）。

### 首次准备

```powershell
git clone https://github.com/lujih/mrds-harmony.git
cd mrds-harmony/MrdsApp
Copy-Item build-profile.example.json5 build-profile.json5
# 用 DevEco Studio 打开 MrdsApp，按提示配置你自己的调试/发布签名；
# build-profile.json5 已被 .gitignore 忽略，不要把签名材料提交进仓库。
```

v1.8.0 起构建仅包含 `entry` 模块，`entry/build-profile.json5` 已随仓库提供；工程根 `MrdsApp/build-profile.json5` 仅包含非敏感产品与模块结构模板，签名证书/口令由本地或受保护发布环境注入。历史 tag `v1.7.1` 仍保留当时的 vendor 模块。

### 构建与运行

```powershell
# 仓库根：全部 Node 测试（含更新检查行为测试）
npm test
npm run check          # UI 令牌基线与全部 Node 测试

cd MrdsApp
devecocli check arkts  # 0 error
devecocli build        # 调试构建
# 或：devecocli build --build-mode release --signing-config <你的签名配置>
devecocli run          # 连接调试设备/模拟器后安装运行
devecocli ui screenshot --device <serial> --path shot.png
```

Windows PowerShell 直接调用 `hdc` 安装：

```powershell
hdc install -r dist\Mrds-HarmonyOS-1.8.5.hap
hdc shell aa start -a EntryAbility -b com.mrds.app
```

### 发布

- 当前公开发行包：v1.8.5 / versionCode 1000030；唯一附件 `Mrds-HarmonyOS-1.8.5.hap`；SHA-256 `9c35e733b7a50b5951767069d1ca38c5d2a5238635c671e3ade57133894631c7`；大小 997,370 bytes（0.95 MB）。
- 每个 Release 只上传一个版本化 HAP（Bika 单资产风格）；本地 `dist/version.json`、`SHA256SUMS` 等仅用于校验/存档，不作为 Release 附件。根 `version.json` 的 `url` 指向实际 tag 的版本化 HAP。
- 正式发布步骤、版本不可变策略、签名/混淆边界与 Release 资产清单见 [docs/RELEASE.md](docs/RELEASE.md)；门禁见 [docs/TESTING.md](docs/TESTING.md)。

## 隐私与数据

- 无账号、无第三方统计/埋点；收藏、历史、搜索词、线路/代理设置、续播进度、诊断计数保存在本机应用沙箱（Preferences / cacheDir / filesDir）。
- `ohos.permission.INTERNET` 用于站点、图床、视频流与 GitHub 更新检查；`ohos.permission.VIBRATE` 用于收藏/复制时轻触感。不申请通讯录、相册、位置、麦克风、摄像头等权限。
- 应用备份关闭（`allowToBackupRestore=false`）；卸载或清除应用数据会移除本机记录。
- 网络代理由用户主动填写并保存在本机；默认不使用系统代理（站点请求与更新检查均遵循设置）。
- 图床 AES key/IV 是站点前端已公开的兼容协议参数，不是用户机密；不要复用为本地隐私加密密钥。

## 项目结构

```text
.
├── MrdsApp/
│   ├── AppScope/                 应用级配置与图标
│   ├── entry/src/main/ets/
│   │   ├── common/               Theme 设计令牌、SiteConfig、HtmlUtil
│   │   ├── entryability/         启动初始化、窗口基线与避让区
│   │   ├── model/                Post/Detail/Comment/路由参数模型
│   │   ├── net/                  HttpClient（缓存预算/代理/重定向）
│   │   ├── pages/                Index、Detail、Player、Settings、About 等
│   │   ├── player/               自研 PlayerEngine（AVPlayer/XComponent）、PlayerOptions（倍速/比例/纯函数）
│   │   ├── service/              解析、线路、缓存、图片、离线、Store、UpdateService
│   │   └── view/                 FeedList、PostCard、NetImage、player/PlayerHud、player/PlayerSettingsSheet 等
│   ├── entry/src/main/resources/ 资源、路由表、权限/备份配置
│   ├── hvigor/                   构建配置
│   └── build-profile.example.json5
├── scripts/                      release/gen_dist、CI 辅助
├── tests/                        Node 解析/发布/更新检查测试 + 合成 fixtures
├── tools/                        lint_ui 与基线
├── docs/                         设计/测试/发布/审查记录
├── LICENSE                       GPL-3.0
├── THIRD-PARTY-NOTICES.md
├── parser.json                   默认解析规则（与源码常量对齐）
├── version.json                  当前发行元数据
└── package.json
```

## 质量基线

- `npm test`：Node 回归 + 版本一致性 + **22 项 UpdateService 行为测试** + **6 项 PlayerOptions 行为测试** + 来源契约/发布守卫。
- `npm run check`：UI 令牌门禁（新增违规 0；历史债务登记在基线）+ 全部 Node 测试。
- `devecocli check arkts`：0 error；warning 基线与剩余情况见 [docs/TESTING.md](docs/TESTING.md)。
- `devecocli build --build-mode release`：当前发布 HAP 的构建方式；manifest `debug=false, buildMode=release`，签名验签通过（`hap-sign-tool verify-app`）。

## 致谢

- [LoMoCatAp/Bika-HarmonyOS](https://github.com/LoMoCatAp/Bika-HarmonyOS)：应用内检查更新的 GitHub Release 口径、RCP/HTTP 兜底与发布仓库呈现方式参考；同为 GPL-3.0 开源项目。
- HarmonyOS Media Kit `AVPlayer` / `XComponent` 与 System Symbol：新播放器的原生播放、渲染、音频焦点与图标能力；v1.8.0 源码树不再包含旧 `ui_video`/`ui_base` 第三方代码。
- HarmonyOS / ArkTS / ArkUI 社区与官方文档。

## 反馈与贡献

- 问题与建议：[GitHub Issues](https://github.com/lujih/mrds-harmony/issues)
- 提交代码前请先跑 `npm run check` 与 `devecocli check arkts`；更新设计/行为时同步 README、CHANGELOG 与对应文档；不要提交签名材料、真实抓取快照或个人截图。
- 过程与审查记录：见 [docs/README.md](docs/README.md)；主审查报告 [docs/deep-review-2026-12-14/README.md](docs/deep-review-2026-12-14/README.md)、修复清单 [FIXES-1.7.0.md](docs/deep-review-2026-12-14/FIXES-1.7.0.md)、真机记录 [DEVICE-TEST-1.7.0.md](docs/deep-review-2026-12-14/DEVICE-TEST-1.7.0.md)。

## License

本项目基于 **[GNU General Public License v3.0](LICENSE)** 开源。你可以在 GPL-3.0 条款下使用、研究、修改与再分发；分发二进制时须随附许可文本并提供对应源码。第三方组件许可见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。
