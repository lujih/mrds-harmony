# 测试与质量门禁（当前口径）

> 适用基线：HarmonyOS 7 / API 26.0.0。这里只写当前真实可运行的检查；未运行的项目不记作通过。

## 入口

```powershell
cd mrds-harmony
npm test
npm run check
bash scripts/ci.sh            # 本地/CI 统一入口；需 devecocli
cd MrdsApp
devecocli check arkts
devecocli check lint --format json --output-path ..\tmp\lint.json --limit 20
devecocli build clean
devecocli build
```

- `npm test`：Node 合成 fixtures 解析回归、release 元数据、parser rules、comments contract、version consistency、**UpdateService 22 项行为测试**、**PlayerOptions 6 项行为测试**、**来源契约守卫**、**发布门禁守卫**。
- `npm run check`：`tools/lint_ui.mjs` + `npm test`。
- `tools/lint_ui.mjs`：扫描 entry 的 `pages/`、`view/`、`common/Theme.ets`。历史令牌债登记在 `tools/lint_ui_baseline.json`；门禁阻断**新增**违规，输出历史债数量。基线不是“零违规”宣传，清理旧债后应收缩基线；新增/修改 UI 不应增加基线条目。`--write-baseline` 仅在明确评审后使用。
- `scripts/ci.sh`：缺 `devecocli` 直接失败；跑 Node 守卫 + ArkTS 检查 + UI 门禁 + `devecocli build`，不自动修改源码；本地 Node fixtures 使用确定性合成数据（`tests/fixture_factory.mjs`）。
- 解析 fixtures 仍在 Node 里保留一份 JS 实现用于历史回归，不能证明 ArkTS 生产解析逻辑已逐分支通过；后续应把纯解析算法抽成共享包或补 Hypium/真机测试（见审查报告 R-15）。
- `tests/update-check.test.mjs`：通过 `DevEco SDK TypeScript` 转译**实际** `UpdateService.ets`，mock `bundleManager`、RCP、HTTP 后执行。覆盖 SemVer 比较/非法版本、latest/new、HAP 资产与摘要、draft/prerelease/缺资产拒绝、RCP→HTTP 兜底、自定义代理不绕过、RCP/HTTP 资源释放、超时、限流冷却、404/403/500/畸形响应；设置 `DEVECO_SDK_HOME`/`DEVECO_TS_PATH` 可定位 SDK。
- `tests/player-options.test.mjs`：经 DevEco SDK TypeScript 转译**实际** `PlayerOptions.ets`，仅替换 MediaKit 枚举，执行 6 项测试：时间格式化边界（00:00/分钟/小时）、clamp 与 seek ± 边界、进度/轨比换算、横向手势窗口 30–120s 与非法几何、8 档 `PlaybackSpeed` 映射、3 种 `VideoScaleType` 映射。
- `source_contracts.test.mjs` 是静态结构守卫（**26 项**：AVPlayer/XComponent SURFACE、完整事件回调、seekDone 恢复、归属释放、无旧 vendor、自绘 onTouch 进度条/Block 命中、防抖、手势/倍速/比例/锁/横屏/返回/续播；上下轻遮罩尺寸、紧凑 HUD、中心/重播尺寸；v1.8.3 新增/更新 AVVolumePanel 绑定+AVPlayer增益的复合无级音量、只读系统音量监视器无 setter、AVPlayer增益连续浮点、亮度 HUD 用实际 observed 且不回写请求目标、窗口节流尾值/回读/退页等待；Store 先 await、NetImage 复用/监听等），不等于运行时行为测试。架构与真机验收见 [PLAYER-1.8.0.md](PLAYER-1.8.0.md)、[PLAYER-1.8.1.md](PLAYER-1.8.1.md)、[PLAYER-1.8.2.md](PLAYER-1.8.2.md)、[PLAYER-1.8.3.md](PLAYER-1.8.3.md)。

> **v1.8.5 / 1000030 已发布（2026-12-18 Asia/Shanghai）**：最终 `devecocli check arkts` exit0，52文件，0 error / 9 warning（仅已声明 INTERNET×8/VIBRATE×1 权限静态提醒）；source contracts 33项；release clean build 23s299ms，HAP 997,370 bytes，SHA-256 `9c35e733b7a50b5951767069d1ca38c5d2a5238635c671e3ade57133894631c7`，验签通过；Mate 60 Pro release实测增量步进6→7/15 `updateUi=false`、长按2.0×→1.0× `speedDone` 确认，静音/恢复与缓存亮度在debug实测通过。旧本地验证记录中的“未发布/未提交”均指发布前阶段，现已由本发布替代。详见各 1.8.5 文档。

## 当前已知基线（v1.8.3 已发布，2026-12-17 实际输出）

> **v1.8.4 / 1000029 已发布（2026-12-17）**：撤回手势驱动 AVVolumePanel，音量契约改为“跟手只更新本地 UI、结束时一次 AVPlayer.setVolume、底部面板由用户独立操作”；挂载即 `setWindowKeepScreenOn(true)`、退页固定 `setWindowBrightness(-1)`；修复详情续播条滚动隐藏及我的/设置页按压后持续泛白。`devecocli check arkts` 0 error / 71 warning（52文件，warning清理后续处理）；`npm run check` exit0，source contracts 30项。最终 release 构建37s044ms，HAP 992,638 bytes，SHA-256 `0b9557b7567cfcc968c7f08639ace44a9c849980e64a13a0bcf9e26cdbe1596e`，验签通过；Mate 60 Pro 安装最终release复测：`keepScreenOn=true mounted`、`brightness init window=-1 target=0.0431 display=0.0431`、右侧下滑一条 `app volume committed=0.598 systemVolumeUntouched=true` / `volume=0.598` 无系统音量事件、返回后 `window restored brightness=-1 keepScreenOn=false`；debug阶段另验证续播胶囊滑动中隐藏/停止重现、我的页设置返回无白膜、设置页展开备用线路/切换封面隐私后恢复暗色。已推送 tag `v1.8.4` 并发布单资产 GitHub Release；`scripts/gen_dist.mjs` 生成 `dist/Mrds-HarmonyOS-1.8.4.hap` 与根 `version.json`。细节见 [PLAYER-1.8.4.md](PLAYER-1.8.4.md)、[UI-1.8.4.md](UI-1.8.4.md)；下方为更早版本历史基线。

- `devecocli check arkts`：当前 **0 error / 71 warning / 52 个源文件**（59 条异常处理提示、3 条 deprecated、8 条 INTERNET 静态提示、1 条 VIBRATE 提示）。v1.8.3 的只读监视器、AVVolumePanel 与亮度实际读数代码无新增 warning；无 ACCESS_NOTIFICATION_POLICY 提示。
- `devecocli check lint`：历史版本 0 error / 26 warning / 4 suggestion（19 files 被检查）。warning 是债务不是通过证明。
- `npm run check`：**exit 0**；`tools/lint_ui.mjs` 扫描 52 个 `.ets`，新增违规 0，历史令牌债 167 条已登记；Node 全通过（UpdateService 22/22、PlayerOptions 6/6、source contracts 26 项、release guards PASS）。
- Node 测试含 `source_contracts.test.mjs`、`release_guards.test.mjs`、`update-check.test.mjs`、`player-options.test.mjs`；`version_consistency` 对已发布版本严格校验根 `version.json`、`dist/version.json`、`dist/Mrds-HarmonyOS-1.8.3.hap` 的 SHA-256 与版本化下载 URL。当前 **1.8.3 (1000028) d8f3bf768dd2 — released PASS**。
- **公开发布验证**：v1.7.1 release 模式 clean build + `devecocli build --build-mode release` 成功（23s 116ms，49 tasks / 49 executed）；HAP 1,016,697 bytes，sha256 `abf85dbd…a41d8`，`debug=false/buildMode=release`，`hap-sign-tool verify-app` 成功。v1.7.0 首次 release 构建 47s 150ms / 1,017,229 bytes / `6d26f04c…736bf`。`scripts/gen_dist.mjs` 校验 manifest 并生成 dist/根 version.json。签名 profile 为调试类型，实机安装范围有限，见 RELEASE.md。
- **v1.8.3 公开发布构建**：debug 构建与真机功能测试通过；最终包 `devecocli build clean` + `devecocli build --build-mode release` 成功（21s 686ms，33 tasks / 33 executed / 0 up-to-date），HAP manifest `1.8.3 / 1000028 / debug=false / buildMode=release`，993,384 bytes，SHA-256 `d8f3bf768dd2ef58b8b1bfda9bc1224b9c8d9050e8d754276a56e02161fe39f8`，`hap-sign-tool verify-app` 通过，debug 证书签名。已覆盖安装 Mate 60 Pro：release 监视器 `level=9 min=0 max=15`、真实亮度 init `target=0.1059 display=0.1059`；右侧复合手势382次更新，overall0.584→0.199，appGain连续细调，系统真实事件 level8→3/15 `updateUi=true`；左侧上滑 applied目标0.4493、实际 brightness actual0.3647（153次读数）。已推送 tag `v1.8.3` 并发布 GitHub Release。`scripts/gen_dist.mjs` 生成 `dist/Mrds-HarmonyOS-1.8.3.hap` 与根 `version.json`；Release 参考 Bika v1.5.4 **只上传这一个 HAP**。
- `dist/` 中其他历史 HAP/旧下载页属于被 `.gitignore` 忽略的本地历史文件，不是当前源码验证或公开 Release 证据；当前公开发行资产为 `dist/Mrds-HarmonyOS-1.8.3.hap` 且 GitHub Release 页面只有同名一个附件。历史 v1.8.2（`93cfd9f5…`）、v1.8.1（`f5b9354d…`）、v1.8.0（`9ab5f112…`）、v1.7.0/v1.7.1 各保留一个归档 HAP；旧应用内独立音量/目标值HUD由 v1.8.3 完善。

## 必跑真机/模拟器回归（首轮部分完成，完整矩阵仍需执行）

> 已执行：HUAWEI Mate 60 Pro / API 26 Release 的升级安装、保留数据冷启动、首页与长列表滚动、详情、播放器续播/实际画面、横屏全屏、返回退全屏、退页沉浸基线、后台系统暂停、我的与设置页检查；证据与未覆盖清单见 [deep-review-2026-12-14/DEVICE-TEST-1.7.0.md](deep-review-2026-12-14/DEVICE-TEST-1.7.0.md)。
> **v1.8.0 自研播放器追加实测**：同一设备 debug HAP 覆盖安装，实测新引擎起播/续播、加载/暂停/重播、双击±10s/防抖、横滑 seek HUD、音量/亮度 HUD、自绘进度条点击/拖动时间气泡、8档倍速面板、适应/铺满/拉伸、锁定、横竖屏设置面板、返回优先级、后台暂停、完播重播；详细日志/布局与未独立覆盖项见 [PLAYER-1.8.0.md](PLAYER-1.8.0.md)。以下旧清单中 `onSurfaceCreated → firstPlay` 等 vendor 专有事件已不适用，当前等价检查为 `surface attached/source assigned/prepare requested/prepared/seekDone/state=playing`。

### 播放器（重点）
- 进入播放页：日志出现 `surface attached changed=1` → `source assigned` → `prepare requested` → `prepared duration=… size=…` → `scale=…` → `speed=…` →（续播）`resume seek to …ms` → `seekDone` → `state=playing`；画面与控件可见；无状态卡死。
- 竖屏/横屏切换、退出全屏、系统返回/手势返回；退出后首页/详情仍保持沉浸全屏（状态栏透明、不重新占位），方向恢复进入前策略。
- 快速进入/返回 10–20 次、旋转/分屏（声明支持 tablet）无窗口错乱、无残留音频/黑屏/崩溃。
- 来电/其他媒体抢占音频/退后台/回前台：按 `audioInterrupt` 暂停；不后台意外出声；返回后可手动继续。
- 网络断开/错误/重试；当前为手动“重试”按钮触发 reset/recreate，不自动循环重试，失败保持错误卡可返回。
- 续播：看到 20s 退出→重进从约 20s 继续；播放中 5s 节流落盘；暂停/退出立即交接；看完→重进从头而非 99%。

### 数据/UI
- 冷启动年龄门不闪；收藏/历史/搜索词/代理在重启后保留；启动后立即操作不丢写。
- Feed 快速滚动、翻页、筛选后标题与封面不串图；收藏/历史/我的计数即时一致；自动播放开关已移除、线路状态不伪造。
- 评论发表失败保留草稿；断网加载显示错误/空态区分；退出页面后不弹旧错误 Toast。
- 离线缓存断网/取消/立即重选/清空并发/磁盘满：部分失败不被标完整；重新入队可执行。
- 系统字号 1.3/1.6/2.0、320vp 窄屏、横屏/平板/分屏；顶栏模糊只在滚动后出现；隐私页章节随手动滚动变化。
- **应用内更新实机（已执行）**：Mate 60 Pro 安装 v1.7.0 公开 release HAP → 关于 → 检查更新，实际弹出“当前已是最新版本 v1.7.0”。随后发布不可变 v1.7.1，同机再次检查弹出“发现新版本 1.7.1”，显示更新说明、HAP 名称/大小/摘要；点击「查看发布页」由系统浏览器打开对应 GitHub Release 页面；结果副标题与右侧动作随状态刷新（v1.7.0 初始版副标题不刷新，已在 v1.7.1 修正）。证据截图/布局在本地 `tmp/audit-2026-12-14/device/`，不随公开仓库分发。限流/超时/代理等分支仍由 22 项 mock 行为测试覆盖。

## 新增后仍需补的自动化

- ArkTS/Hypium 单测覆盖纯控制器状态机（播放、Store 写队列、Offline job state、Parser/HTTP fake transport）。
- 真机/模拟器脚本化 smoke 与截图基线随版本存档；当前仓库没有 CI 托管配置，`ci.sh` 需由发布人/外部流水线调用。
