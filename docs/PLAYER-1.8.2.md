# v1.8.2 音量无级调节与亮度真实值修复

> **历史版本说明（已被 v1.8.3 完善）**：v1.8.2 的应用内 AVPlayer 连续增益、真实亮度初始读取与尾值写入队列仍保留；但其只改应用内音量没有联动系统媒体音量，且 HUD 显示的是窗口请求目标而非屏幕实际 `brightnessPosition`。当前最终方案为 [AVVolumePanel 复合无级音量 + 实际亮度显示](PLAYER-1.8.3.md)。

> 版本：v1.8.2 / versionCode 1000027（已发布 GitHub Release，单资产 `Mrds-HarmonyOS-1.8.2.hap`）
> 环境：HUAWEI Mate 60 Pro / HarmonyOS 7 / API 26 Release；DevEco SDK 26.0.1.120。
> 历史：v1.8.1 首次收紧遮罩/紧凑 HUD 并尝试系统媒体音量；v1.8.2 纠正音量方向并修复亮度显示值与真实亮度不一致。v1.8.0 架构见 [PLAYER-1.8.0.md](PLAYER-1.8.0.md)。

## 1. 反馈与根因

### 1.1 亮度调节值与实际亮度不符

- **v1.8.1 根因**：进入播放页读取 `window.getWindowProperties().brightness`，当窗口尚未单独设亮时该值为 `-1`（跟随系统）。旧代码把 `-1` 当成任意起点 `0.5`，HUD 却显示 50%；真实系统亮度可能是 24% 或 52%，因此首次滑动时数值与实际显示不一致。另外旧实现节流时可能丢掉最后一次写入，缺少最终值确认。
- **修复**：
  1. 当窗口 `brightness >= 0`：该值即当前窗口实际亮度，直接作为 HUD/手势起点。
  2. 当窗口 `brightness == -1`（跟随系统）：调用 `display.getDefaultDisplaySync()` + `display.getBrightnessInfo(defaultDisplay.id).brightnessPosition`（API 22+，`brightnessPosition` API 26.0.0，范围 0.0–1.0）读取**屏幕真实亮度条位置**，用它初始化 HUD/手势基线。真机日志示例：`brightness init window=-1 display=0.2392`、`display=0.5216`，随设备真实状态变化，不再是虚构 0.5。
  3. 监听 `display.on('brightnessInfoChange', cb)`：当窗口仍跟随系统时，控制中心/系统调整的真实亮度会更新内部起点；页面退出 `display.off` 注销。一旦本页第一次调用 `setWindowBrightness`，窗口亮度接管完成，后续仅以窗口 promise 的最终目标为准，忽略 DMS 延迟回放的旧中间事件，避免旧事件把目标回写成较早亮度。
  4. 亮度手势 `target = clamp(start + dy / (-height * 0.62), 0.01, 1)` 全程连续浮点，不取整、不按档位；`BrightnessInfo.brightnessPosition` 仅用于读实际初始值。
  5. 写入改为节流合并 + 在途串行 + 尾值必达：约 70ms 节流合并中间值；`setWindowBrightness(target)` 未完成时仅挂起最新 target，完成后若 target 变化立即补写；手势结束 `onPanEnd → flushBrightness()` 强制下发最终值；Promise 成功后回读 `win.getWindowProperties().brightness`，日志同时打印 `applied=目标 window=实际窗口值`，两者实测一致（例如 `0.5683/0.5683`、`0.6410/0.6410`）。
  6. 退页 `restoreWindowBaseline()` 先等待 `brightnessApplyPromise` 在途写入完成，再 `setWindowBrightness(baselineBrightness)`（原值为 -1 则交还系统控制）；不会出现应用退出后最后一次亮度在恢复基线之后才落地。

### 1.2 音量必须是无级应用内播放音量

- **v1.8.1 问题**：为“关联系统音量”调用了 deprecated 的 `AudioManager.setVolume(MEDIA, level)`，按设备整数档位（本机15档）写入，导致音量只能一档一档跳，并引入旧 API 告警；方向不符合应用内播放器需求。
- **v1.8.2 修复**：
  - 删除 `player/PlayerSystemVolume.ets` 及其全部系统音量写入/监听代码。
  - 右侧上下滑改为 `PlayerEngine.setVolume(next)` → `AVPlayer.setVolume(clamp(next, 0, 1))`，连续浮点 `[0.00, 1.00]` 无级调节；不再请求/修改系统媒体音量，不调用 `AudioManager.setVolume`。
  - 手势累计使用连续浮点：仅当与当前值差异 ≥0.0005 才写入；HUD 百分比用该浮点乘 100 后四舍五入显示，底层增益保持小数精度。日志按三位小数打印实际写入值。
  - 底部静音走 `PlayerEngine.toggleMute()`：静音保存当前浮点音量并对 AVPlayer 设 0.0；恢复时恢复保存值（若为0/过低则恢复0.5）；不影响系统音量。
  - `PlayerPage` 不再持有/初始化系统音量控制器；`syncFromEngine()` 继续从引擎读取真实 `volume/muted`。
- **验证**：真机慢速下滑日志出现逐帧连续值 `volume=0.607, 0.606, 0.605, 0.604, 0.602, 0.601, 0.600, 0.599 …`（三位小数，单次变化约0.001），release 包同样输出连续浮点；未出现 `MrdsVolume`/系统档位事件。

## 2. 代码变更

| 文件 | 变更 |
| --- | --- |
| `player/PlayerSystemVolume.ets` | **删除**（系统整数音量方案撤回） |
| `player/PlayerEngine.ets` | AVPlayer 增益保持连续浮点；日志阈值0.0005、三位小数输出便于确认无级调节 |
| `pages/PlayerPage.ets` | 移除系统音量桥接；恢复引擎音量/静音；新增真实亮度初始化（display.getBrightnessInfo/brightnessInfoChange）、跟随系统 vs 窗口接管状态、尾值必达串行队列、窗口回读确认、退页等待在途写入、监听注销 |
| `tests/source_contracts.test.mjs` | 删除旧系统音量守卫，新增：无系统音量 API 调用、AVPlayer连续浮点、brightnessPosition真实起点/监听、节流/尾值/回读/退页等待；共 **25 项** |
| 版本 | `1.8.2 / versionCode 1000027`，SiteConfig/package/version.json/tests/README/docs 同步 |

## 3. 自动化与构建

| 检查 | 结果 |
| --- | --- |
| `npm run check` | **exit 0**；UI 令牌门禁 PASS（新增违规 0，历史令牌债 167） |
| PlayerOptions / UpdateService | 6/6、22/22 PASS |
| source contracts | **25 项 PASS**（含 v1.8.2 新契约） |
| `devecocli check arkts` | **0 error / 71 warning**（59 异常处理、3 deprecated、8 INTERNET、1 VIBRATE）；删除旧系统音量 setter 后恢复至 v1.8.0 基线，无 `ACCESS_NOTIFICATION_POLICY` 新告警；PlayerPage/Engine 无新增 warning |
| release 构建 | `devecocli build clean` + `devecocli build --build-mode release` 成功（21s 530ms，33 tasks / 32 executed / 1 up-to-date）；HAP `1.8.2 / 1000027 / debug=false / buildMode=release`，**987,100 bytes**，SHA-256 `93cfd9f59795bde18db945ec2beb165fd86a3e9162796f57e40c081e911f1330`，`hap-sign-tool verify-app` 成功 |

## 4. 真机验证（Mate 60 Pro / API 26 Release）

| 场景 | 观测证据 | 状态 |
| --- | --- | --- |
| 亮度实际值初始化 | debug 新进程：`brightness init window=-1 display=0.2392`；另一进程系统亮度变化后：`display=0.5216`；release 包：`display=0.5216`。值来自 `display.getBrightnessInfo().brightnessPosition`，不再固定0.5 | PASS |
| 亮度连续上升 | 左侧上滑日志从 `applied=0.2552/0.2622/0.2701 …` 连续递增到 `0.7602`，每步约0.07s、小数连续；并发截图 HUD 为紧凑胶囊“亮度 43%”（滑动中段），屏幕同步变亮 | PASS |
| 亮度窗口实际回读 | 改进后每条 `brightness applied=目标 window=实际`，实测全部相等（如 `0.5683/0.5683`、`0.5957/0.5957`、`0.6410/0.6410`）；release 包下滑日志 `0.2090/0.2090 … 0.1798/0.1798` 连续递减且窗口回读一致 | PASS |
| 防止延迟事件回写 | 首次真机实验发现 DMS `brightness actual` 事件会滞后回放较早值；修复为窗口接管后忽略旧实际事件，再次长滑日志69/70个 applied 单调递增至最终 `0.7602`，无旧值回写；只有跟随系统时使用 actual 更新起点 | PASS |
| 退页恢复基线 | 代码等待在途 `brightnessApplyPromise` 后恢复 baseline（-1归还系统）；重新进入进程日志 `window=-1` 并读取当前真实 display 值 | PASS（代码+重进观测） |
| 音量无级调节（debug） | 右侧慢速下滑日志逐帧 `volume=0.569,0.568,0.567,…0.539`（三位小数连续，单次步进约0.001），HUD/代码走 AVPlayer.setVolume | PASS |
| 音量无级调节（release） | 最终 release HAP 右侧下滑日志 `volume=0.607,0.606,0.605,0.604,0.602,0.601,0.600,0.599 …` 连续浮点；无系统音量档位/`MrdsVolume` 日志；不修改系统媒体音量 | PASS |
| 不再依赖系统音量 | `oh-package` 无额外权限；源码无 `PlayerSystemVolume`/`AudioVolumeManager`/`AudioVolumeType.MEDIA` 调用；`AudioManager.setVolume` 告警消失；`PlayerEngine.volume` 仍由 AVPlayer 内部增益承担，静音按钮只影响本应用播放音量 | PASS |
| 保留 v1.8.1 改进 | 紧凑单行 HUD、中央播放视觉56vp、重播56vp、顶部108vp/底部152vp轻遮罩代码与契约保持；release 包起播/续播正常 | PASS |

## 5. 已知边界

- 应用调节的是**窗口亮度**（`setWindowBrightness`，当前前台窗口实际亮度），不修改系统全局亮度设置；退出/恢复到 baseline=-1 后交还系统亮度控制。系统控制中心后续如何与窗口亮度交互取决于设备系统版本行为。
- `display.BrightnessInfo.brightnessPosition` 文档有约0.01误差；读取只作为跟随系统时的起始值，实际窗口写入值以 `setWindowBrightness` 成功与 `getWindowProperties().brightness` 回读为准。
- 应用内音量是 AVPlayer 播放增益；系统媒体音量仍由用户通过硬件音量键/控制中心/系统音量面板调节，应用不再越权写系统档位，也未嵌入 `AVVolumePanel`。
- 其它 v1.8.0 边界（错误注入、真实来电抢占、平板/折叠等）未变。
