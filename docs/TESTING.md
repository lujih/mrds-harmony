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

- `npm test`：Node 合成 fixtures 解析回归、release 元数据、parser rules、comments contract、version consistency、**UpdateService 22 项行为测试**、**来源契约守卫**、**发布门禁守卫**。
- `npm run check`：`tools/lint_ui.mjs` + `npm test`。
- `tools/lint_ui.mjs`：扫描 entry 的 `pages/`、`view/`、`common/Theme.ets`。历史令牌债登记在 `tools/lint_ui_baseline.json`；门禁阻断**新增**违规，输出历史债数量。基线不是“零违规”宣传，清理旧债后应收缩基线；新增/修改 UI 不应增加基线条目。`--write-baseline` 仅在明确评审后使用。
- `scripts/ci.sh`：缺 `devecocli` 直接失败；跑 Node 守卫 + ArkTS 检查 + UI 门禁 + `devecocli build`，不自动修改源码；本地 Node fixtures 使用确定性合成数据（`tests/fixture_factory.mjs`）。
- 解析 fixtures 仍在 Node 里保留一份 JS 实现用于历史回归，不能证明 ArkTS 生产解析逻辑已逐分支通过；后续应把纯解析算法抽成共享包或补 Hypium/真机测试（见审查报告 R-15）。
- `tests/update-check.test.mjs`：通过 `DevEco SDK TypeScript` 转译**实际** `UpdateService.ets`，mock `bundleManager`、RCP、HTTP 后执行。覆盖 SemVer 比较/非法版本、latest/new、HAP 资产与摘要、draft/prerelease/缺资产拒绝、RCP→HTTP 兜底、自定义代理不绕过、RCP/HTTP 资源释放、超时、限流冷却、404/403/500/畸形响应；设置 `DEVECO_SDK_HOME`/`DEVECO_TS_PATH` 可定位 SDK。
- `source_contracts.test.mjs` 是静态结构守卫（如 onSurfaceCreated、Store 先 await、NetImage 复用/监听、毫秒进度、发布守卫），不等于运行时行为测试。

## 当前已知基线（2026-12-15 修复后以实际输出为准）

- `devecocli check arkts`：当前 0 error / 90 warning（63 条异常处理提示、18 条 deprecated、8 条 INTERNET 权限提示、1 条 VIBRATE 提示）。修复前为 153 warning；新增更新检查代码引入少量异常提示，未新增 deprecated。
- `devecocli check lint`：历史版本 0 error / 26 warning / 4 suggestion（19 files 被检查）。warning 是债务不是通过证明。
- Node 测试含 `source_contracts.test.mjs`、`release_guards.test.mjs`、`update-check.test.mjs`；`version_consistency` 对未发布版本不强制比对旧 dist，当前 v1.7.1 已发布，会严格校验同名/latest HAP 与 dist 元数据。
- **公开发布验证**：v1.7.1 release 模式 clean build + `devecocli build --build-mode release` 成功（23s 116ms，49 tasks / 49 executed）；HAP 1,016,697 bytes，sha256 `abf85dbd…a41d8`，`debug=false/buildMode=release`，`hap-sign-tool verify-app` 成功。v1.7.0 首次 release 构建 47s 150ms / 1,017,229 bytes / `6d26f04c…736bf`。`scripts/gen_dist.mjs` 校验 manifest 并生成 dist/根 version.json。签名 profile 为调试类型，实机安装范围有限，见 RELEASE.md。
- 任何 `dist/` 旧文件都属于历史快照（被 `.gitignore` 忽略）；不能作为当前源码验证证据。

## 必跑真机/模拟器回归（首轮部分完成，完整矩阵仍需执行）

> 已执行：HUAWEI Mate 60 Pro / API 26 Release 的升级安装、保留数据冷启动、首页与长列表滚动、详情、播放器续播/实际画面、横屏全屏、返回退全屏、退页沉浸基线、后台系统暂停、我的与设置页检查；证据与未覆盖清单见 [deep-review-2026-12-14/DEVICE-TEST-1.7.0.md](deep-review-2026-12-14/DEVICE-TEST-1.7.0.md)。以下清单中其余项仍需继续执行。

### 播放器（重点）
- 进入播放页：日志出现 `onSurfaceCreated` → `firstPlay` → `initialized/prepared/playing`；画面与控件可见；无状态卡死。
- 竖屏/横屏切换、退出全屏、系统返回/手势返回；退出后首页/详情仍保持沉浸全屏（状态栏透明、不重新占位），方向恢复进入前策略。
- 快速进入/返回 10–20 次、旋转/分屏（声明支持 tablet）无窗口错乱、无残留音频/黑屏/崩溃。
- 来电/其他媒体抢占音频/退后台/回前台：按 `audioInterrupt` 暂停；不后台意外出声；返回后可手动继续。
- 网络断开/错误/重试；`error` 只自动 reset 一次，再失败保持停止态。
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
