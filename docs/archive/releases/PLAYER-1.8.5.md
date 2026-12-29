# v1.8.5 播放器：华为视频式系统音量手势与窗口亮度缓存（已发布）

> 状态：**1.8.5 / versionCode 1000030 已发布。**用户明确指定采用华为视频体验：右侧手势真实调系统媒体音量，亮度手势调窗口亮度并在退出时归还系统。v1.8.4 已发布归档保持不变。

## 1. 右侧上下滑：系统音量路线（AVVolumePanel + PanGesture）

- 撤回 v1.8.4 的“右侧手势只调应用内 AVPlayer 音量”；右侧手势现在更新系统媒体音量档位。
- `PlayerSystemVolumeMonitor` 通过 `AudioVolumeManager.getVolumeByStream/getMinVolumeByStream/getMaxVolumeByStream` 获取真实档位（Mate 60 Pro：min0/max15），并监听 `streamVolumeChange` 同步硬件键/系统面板变化；无任何系统音量 setter。
- 手势开始时读取当前实际档位 `panStartVolume = systemVolumeLevel` 并挂载 `AVVolumePanel({ volumeLevel: this.systemVolumeLevel, volumeParameter: { position: { x: -1, y: -1 } } }).height(1)`：把系统默认音量条移到屏幕外隐藏，组件仍由系统写入媒体音量。
- **增量步进算法**：每个手势开始 `appliedVolumeSteps=0`；自适应步长 `volumeStepLength = max(20vp, viewHeight / (max-min+1))`（无有效高度时回退60vp）。滑动时 `rawSteps = trunc((-dy) / volumeStepLength)`，只有累计位移跨过一个完整步长才变化。若 `rawSteps !== appliedVolumeSteps`，`delta = rawSteps - appliedVolumeSteps`，在当前系统档位上 `nextLevel = clamp(systemVolumeLevel + delta, min, max)` 并推进 `appliedVolumeSteps`。到最大档后继续上滑的外溢不会累积；从最大档反向跨一步立即降一档。更新 `@State systemVolumeLevel` 绑定给 `AVVolumePanel.volumeLevel`，由系统组件真实写入媒体音量；系统默认音量条已隐藏，只显示应用自己的紧凑胶囊 HUD“系统音量 xx%”。
- **不再调用 AVPlayer.setVolume 叠加增益**：应用内 `PlayerEngine` 保持默认增益；所有音量均由系统媒体音量承担。HUD 显示“系统音量 xx%”（到最小值显示“已静音”），原生音量条同时显示。
- 手势结束记录 `system volume gesture level=档位/最大值`，约1.4秒后收起 `AVVolumePanel`；底部扬声器按钮显示当前系统音量自定义 HUD，不再弹出可见系统条。
- `PlayerSystemVolumeMonitor` 把 `streamVolumeChange.updateUi` 传给页面：系统报告 `updateUi=true`（如物理音量键，系统将显示原生条）时隐藏自定义音量 HUD，避免双条叠加；隐藏 AVVolumePanel 后的手势事件真机为 `updateUi=false`，由 `onPanUpdate` 自己显示 HUD。达到最小档位显示“已静音”。
- 本地 debug 真机实测（无线 Mate 60 Pro）：
  - 进入页 `system media volume monitor ready level=0 min=0 max=15`（随后系统实际档位同步）；
  - 隐藏面板阶段 debug 复测：右侧上滑 `AVVolumePanel volumechange volumeLevel = 6,7,8,9,10,11`，对应系统事件 `level=6/15…11/15 updateUi=false`，`updateUi=false` 表明原生条被隐藏，由自定义 HUD 承担反馈。
  - 并发真机截图：画面右侧没有系统原生竖向音量条，只显示居中紧凑胶囊“系统音量 47%”；系统档位仍真实变化。
  - 全程无 `MrdsPlayer: volume=`、无 `app volume committed`，确认没有叠加应用增益、没有直接调用已废弃系统 setter。
  - **步进算法最终真机实测**（debug）：
    - 首次进入 `volume step length=52.31vp levels=16`（自适应屏高/16档，下限20vp）；从系统4档上滑，依次 `rawSteps=1 delta=1 target=5/15`、`rawSteps=2 delta=1 target=6/15`、…、`rawSteps=4 … target=8/15`，每次跨完整52.31vp才出现一条日志/一次系统写入，无中间重复写。
    - 继续大幅上滑：`rawSteps=8,9,10,11 … delta=1 target=15/15`，达到最大档后的外溢只推进已生效步数、不累计档位；手势结束 `level=15/15`。
    - 从最大档反向一个步长：`rawSteps=-1 delta=-1 target=14/15`，系统立即 `AVVolumePanel volumechange volumeLevel = 14`、`system volume event level=14/15 updateUi=false`，结束 `level=14/15`，确认边界回滑立即响应。

## 2. 左侧上下滑：窗口亮度 setWindowBrightness + HUD 窗口值 + 缓存恢复

- 删除 `brightnessInfoChange` 实际读数组件状态回写（v1.8.2~v1.8.4 的 `brightness actual` 显示口径撤回），改为华为视频口径：**HUD 显示当前窗口亮度值**，标签改为“屏幕亮度”。
- 应用仍是普通手机应用，不修改系统全局亮度；`setWindowBrightness` 只对当前播放页窗口生效，平台不允许第三方直接写系统全局亮度。HUD 的百分比与系统设置里的全局亮度可以不同，这是窗口亮度/系统亮度两层设计。
- 进入播放页 `prepareWindow()`：
  1. `AppStorage.get<number>('videoBrightness')` 若有有效缓存，则 `await win.setWindowBrightness(saved)` 恢复上次播放页亮度，日志 `brightness restored cached=0.6424`；HUD/手势基线使用该值。
  2. 无缓存且宿主已有显式窗口亮度（`props.brightness∈[0,1]`）则沿用。
  3. 无缓存且窗口跟随系统（`-1`）：读取一次 `display.getBrightnessInfo().brightnessPosition` 作为起点，并 `setWindowBrightness(start)` 将窗口显式设为该值，使窗口实际生效值与 HUD 一致；日志 `brightness init from system display=0.1216`。
- 手势：跟手队列 `applyBrightness` 更新 `brightnessTarget/brightnessLevel`，70ms节流合并、在途串行、尾值必达；`setWindowBrightness(target)` 成功后回读 `getWindowProperties().brightness`，日志 `applied=目标 window=窗口回读`，两者一致。HUD 显示 `屏幕亮度 target*100%`。
- 手势结束：`AppStorage.setOrCreate<number>('videoBrightness', brightnessLevel)` 缓存最终窗口值并 `flushBrightness()` 强制最后目标落地。
- 退出播放页：`aboutToDisappear → restoreWindowBaseline()` 等待在途亮度与窗口操作，固定 `await win.setWindowBrightness(-1)` 归还系统亮度，并恢复进入前的常亮基线、方向/系统栏；日志 `window restored brightness=-1 keepScreenOn=false`。
- 本地 debug 真机实测：
  - 进入：`brightness init from system display=0.1216`；`keepScreenOn=true mounted`；`state=playing`；
  - 左侧上滑：连续 `brightness applied=… window=…` 递增到最终 `0.6424/0.6424`，HUD 使用窗口值；
  - 返回：`window restored brightness=-1 keepScreenOn=false`；
  - 同一进程再次进入同一播放页：`brightness restored cached=0.6424`、`state=playing`；再次返回恢复 `-1`。缓存为当前应用进程内 AppStorage；进程被系统杀死后重新冷启动则回到跟随系统起点并重新读取实际显示亮度。

## 3. 本地验证与边界

- `devecocli check arkts`：exit0，52文件，0 error / 9 warning（仅剩已声明 INTERNET×8/VIBRATE×1 的权限静态提醒，见 [WARNINGS-1.8.5.md](WARNINGS-1.8.5.md)）。
- `npm run check`：exit0；source contracts 30项 PASS（音量契约更新为华为视频式系统档位驱动且禁用 AVPlayer.setVolume；亮度契约更新为缓存/窗口值/无 brightnessInfoChange 监听）。
- `npm run check` version：`1.8.5 (1000030) — unreleased`。
- 仅 debug 构建真机验证；未 release 构建、未更新 dist/version 发布元数据、未提交、未推送、未发新包。已由用户明确发布。
- 系统音量是整数档位，无级跟手与系统联动不可兼得；本版按用户选定路线走系统档位。2in1 设备的窗口亮度/系统亮度一致性及 `-1` 行为差异本版未单独处理，仅对手机路线验证。
