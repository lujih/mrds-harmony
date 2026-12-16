# v1.8.4 播放器音量路线纠正与窗口生命周期（已发布）

> 状态：**1.8.4 / versionCode 1000029 已按用户明确发布指令构建、验证并发布 GitHub Release。** 唯一资产 `Mrds-HarmonyOS-1.8.4.hap`，992,638 bytes，SHA-256 `0b9557b7567cfcc968c7f08639ace44a9c849980e64a13a0bcf9e26cdbe1596e`；其它后续改动仍须用户明确说“发”才发布。
> 依据：用户明确要求播放器音量分为两条独立可选路线；应用内手势用 AVPlayer.setVolume，系统音量只能由用户在 AVVolumePanel 上操作，应用不应把系统音量组件当作手势的自动执行器。

## 1. 对 v1.8.3 的纠正

v1.8.3 虽使系统档位真实变化，但采用“手势更新 @Prop volumeLevel 驱动 AVVolumePanel + 应用增益补偿”的复合方案，实际是应用手势程序化指挥系统音量组件，违背“由用户操作面板调系统音量”的边界；且每帧调用 AVPlayer.setVolume，不符合“跟手阶段只更新本地 UI，结束时统一提交”的推荐方式。v1.8.4 撤回这两点。已发布的 v1.8.3 归档不替换；本版尚未发布。

## 2. 两条独立的音量路线

### 2.1 右侧上下滑：仅应用内播放音量（默认手势）

- 跟手阶段 `onPanUpdate` 只更新 `@State volumeValue`、`@State muted` 与紧凑 HUD，不发任何 AVPlayer/系统音量调用。
- `syncFromEngine()` 在 `panMode==='volume'` 时跳过 volume/muted 回写，防止周期性 timeUpdate 覆盖本地手势目标。
- `onPanEnd` → `commitGestureVolume(volumeValue)` → `PlayerEngine.setVolume(clamped)` → `AVPlayer.setVolume(clamped)`，浮点 `[0,1]` 一次提交，保留无级精度。
- 不调用 `AudioManager.setVolume`，不更新 `AVVolumePanel.volumeLevel`，不在手势中显示/驱动系统面板，不改变系统媒体音量。
- 真机日志（本地 debug v1.8.4）：第一次下滑约5.6秒只出现一条 `app volume committed=0.599 systemVolumeUntouched=true` 与一条 `MrdsPlayer: volume=0.599`；上滑只提交 `0.883`。无 `system volume event`，无 `AVVolumePanel volumechange`，系统监视器保持原档位。

### 2.2 底部扬声器按钮：系统音量入口（用户亲自操作）

- 点击后显示官方 `AVVolumePanel({})`：不传 `volumeLevel`、不绑应用状态、不尝试由应用设置档位。
- 面板只存在约4秒后自动隐藏；用户直接在原生系统音量条上拖动，由系统组件真实修改媒体音量并显示系统提示。
- `PlayerSystemVolumeMonitor` 保留为**只读**观察（getter + `streamVolumeChange`），仅用于扬声器静音图标等系统状态展示，不写系统音量，也不回写 AVPlayer 增益。
- 真机日志：点击底部按钮后出现 `AVVolumePanel onRemoteReady callback`，组件挂载成功。

## 3. 保留的亮度修复

亮度沿用 v1.8.3 已真机验证的实际读数方案：`brightnessTarget` 只由手势队列写入窗口；HUD 与下一手势起点取 `display.getBrightnessInfo().brightnessPosition` / `brightnessInfoChange` 的 actual observed。窗口属性回读等于请求目标但不等于屏幕实际读数，因此 UI 以 actual 为准，实际读数不回写请求目标。保留节流合并、尾值必达、退页等待在途写入；退出恢复按下方 3.1 固定写 -1。

## 3.1 按开发参考调整常亮与退页恢复

- **挂载即常亮**：`prepareWindow()` 取得宿主窗口后立即 `await win.setWindowKeepScreenOn(true)`，不再只在 PLAYING 时开启、也不在加载/缓冲/暂停/结束/错误态提前关闭；整个播放页存续期间保持常亮，避免播放中自动熄屏。
- **设置亮度**：右侧亮度手势仍通过 `window.setWindowBrightness(target)`，连续浮点范围 `[0.01,1]`；初始化读取当前真实 display 值用于 HUD/起点。窗口接管后实际读数只展示不回写 target，保留节流尾值与窗口回读。
- **销毁固定交还系统亮度**：`aboutToDisappear` 调用 `restoreWindowBaseline()`，先等待在途亮度写入与旋转操作，再固定执行 `await win.setWindowBrightness(-1)`，不再恢复为进入前可能残留的显式窗口值；随后恢复 `baselineKeepScreenOn` 与方向/系统栏。避免退出后影响其他页面。
- **本地真机日志**：进入播放页 `keepScreenOn=true mounted`、`brightness init window=-1 target=0.0941 display=0.0941`、`state=playing`；按返回退出后 `window restored brightness=-1 keepScreenOn=false`。

## 4. 本地验证（非发布）

- `devecocli check arkts`：exit 0，52源文件无错误。
- `npm run check`：exit 0；UI lint新增违规0；source contracts 共30项 PASS（含本文件播放器/窗口生命周期契约及 [UI-1.8.4.md](UI-1.8.4.md) 所述详情续播条/我的/设置按压态3项），其中音量契约更新为“本地UI更新+手势结束一次setVolume、不驱动AVVolumePanel volumeLevel、监视器只读”，并新增挂载常亮/销毁固定恢复-1契约。
- `version consistency: 1.8.4 (1000029) — unreleased, dist not asserted PASS`。
- **最终发布事实**：`devecocli build clean` + `devecocli build --build-mode release` 成功（37s 044ms，33 tasks / 32 executed / 1 up-to-date）；HAP `1.8.4 / 1000029 / debug=false / buildMode=release`，**992,638 bytes**，SHA-256 `0b9557b7567cfcc968c7f08639ace44a9c849980e64a13a0bcf9e26cdbe1596e`，`hap-sign-tool verify-app` 通过。Mate 60 Pro 安装最终 release 包：`keepScreenOn=true mounted`、`brightness init window=-1 target=0.0431 display=0.0431`、`state=playing`；右侧下滑仅一条 `app volume committed=0.598 systemVolumeUntouched=true` 与一条 `MrdsPlayer: volume=0.598`，无系统音量事件；返回后 `window restored brightness=-1 keepScreenOn=false`。
- 已生成 `dist/Mrds-HarmonyOS-1.8.4.hap` 与根 `version.json`；GitHub Release只上传这一份HAP，归档 v1.8.3 及更早版本不改。
