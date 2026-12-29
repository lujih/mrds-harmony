# v1.8.3 复合音量与真实屏幕亮度显示修复

> 版本：v1.8.3 / versionCode 1000028（已发布 GitHub Release，单资产 `Mrds-HarmonyOS-1.8.3.hap`）
> 环境：HUAWEI Mate 60 Pro / HarmonyOS 7 / API 26 Release；DevEco SDK 26.0.1.120。
> 背景：v1.8.2 已做到 AVPlayer 无级应用内音量，但用户真机反馈“应用音量调节未关联系统音量，应用调节亮度值与系统亮度不符”。v1.8.3 在官方能力边界内同时解决两者。

## 1. 音量：应用级连续 + 系统音量联动（AVVolumePanel）

### 1.1 问题与 API 边界

- v1.8.2 只调 `AVPlayer.setVolume()`，应用内增益连续，但系统媒体音量不变，用户看到系统音量未联动。
- HarmonyOS 不允许应用直接调用 setter 连续写系统音量；`AudioManager.setVolume` 已废弃且是整数档位，不能再用。
- `@kit.AudioKit` 的 `AVVolumePanel` 是官方系统音量组件：文档说明应用无法直接调系统音量，应通过该组件让用户操作；其 `@Prop volumeLevel` 可设置当前系统档位，系统组件内部完成媒体音量写入并广播 `streamVolumeChange`。本版用该组件，**不直接调用任何系统音量 setter**。

### 1.2 只读监视器 `PlayerSystemVolumeMonitor.ets`

- `AudioVolumeManager.getVolumeByStream(STREAM_USAGE_MUSIC)` / `getMinVolumeByStream` / `getMaxVolumeByStream` 读取真实媒体档位（Mate 60 Pro：min0/max15）。
- `on('streamVolumeChange', STREAM_USAGE_MUSIC, cb)` 监听系统组件/硬件键/控制中心变化；`release()` 时 `off` 注销。
- **无任何 setter**：不调用 `AudioManager.setVolume`、`AudioVolumeGroupManager.setVolume`、`setAppVolumePercentage` 或 `mute`。仅监视系统实际档位并通知页面。

### 1.3 复合音量算法（整体无级 + 系统联动）

页面 `applyCompositeVolume(target)` 接收手指映射的连续总体音量 `T∈[0,1]`：

```text
L = clamp(ceil(T * (maxLevel - minLevel)) + minLevel, minLevel, maxLevel)
systemRatio = L / maxLevel
appGain = clamp(T / systemRatio, 0, 1)     // T>0；T=0 时 L=0、appGain=1
最终输出 ≈ systemRatio × appGain = T
```

- `L` 写入 `@State systemVolumeLevel` → 绑定 `AVVolumePanel({ volumeLevel: this.systemVolumeLevel })` → 系统组件真实改变系统媒体音量档位（粗调）。
- `appGain` 写入 `AVPlayer.setVolume(appGain)` → 连续浮点 `[0,1]`，补偿系统档位向上取整的余量（细调）。
- 以 max=15 为例：`T=0.50 → L=8 (53.33%)、appGain=0.9375`，总体仍0.50；T跨过8/15后系统升到9档，appGain从1回落到约0.889，总体输出连续无台阶。
- 整体 HUD 显示 `overall` 连续百分比，日志同时记录 `volume overall=… appGain=… systemLevel=…/15`。
- 原生 `AVVolumePanel` 自动显示右侧系统音量条；自身紧凑细长，不形成大块遮挡；页面手势结束后约1.4秒自动撤回组件，手指继续停留/硬件变化后系统与监视器仍同步。
- 底部扬声器按钮改为**呼出系统 AVVolumePanel 4秒**，用户可直接拖动原生面板调系统音量；图标显示总体静音/声波状态。应用内音量0/系统音量0均显示静音。
- 当外部硬件音量键/控制中心/用户在面板手动改变系统音量时，监视器事件将总体音量对齐到新的系统百分比，appGain回到1.0；本应用手势写面板期间用 `volumeProgrammaticUntil` 窗口避免迟到的档位事件把连续 overall 覆盖成整档值。

### 1.4 真机实测

| 场景 | 证据 | 结果 |
| --- | --- | --- |
| 调试包右侧下滑 | 连续497次页面更新：`overall 0.651→0.146`；`appGain` 每帧变化约0.001；`systemLevel` 10→9→…→3 | PASS |
| 系统实际变化 | `AVVolumePanel volumechange volumeLevel = 9,8,7,6,5,4,3`；`MrdsVolume: system volume event level=9/15 updateUi=true … level=3/15 updateUi=true` | PASS |
| 调试包右侧上滑 | overall `0.162→0.578`（382次更新），系统档位3→4→…→9；最终 appGain0.963 × 9/15 = 0.5778≈overall0.578 | PASS |
| release包右侧下滑 | 382次更新 `overall 0.584→0.199`；系统真实事件 `level=8/15,7/15,…,3/15 updateUi=true`；每帧满足 `overall≈appGain×level/15`，最大误差仅三位小数舍入级（<0.002） | PASS |
| 档位边界连续 | 系统从4档降3档时：`overall 0.200→0.199`，appGain从0.751→0.996，乘积0.20027→0.1992，无听觉台阶 | PASS |
| 底部扬声器 | 点击后 `AVVolumePanel onRemoteReady callback` 日志出现；原生面板组件挂载成功；此前右侧手势期间截图可见右侧细长系统音量条 + 居中紧凑“音量 46%”胶囊，总体 HUD 与系统档位/应用增益对应 | PASS |
| 无系统 setter | `PlayerSystemVolumeMonitor.ets` 仅 getter/监听；源码契约断言无 `.setVolume(`；全局无 `AudioManager.setVolume`；ArkTS 71 warning，无 deprecated/新权限告警 | PASS |

## 2. 亮度：HUD 显示真实屏幕亮度而不是窗口请求目标

### 2.1 v1.8.2 测量根因

v1.8.2 已读取初始 `brightnessPosition`，但手势中/结束后 HUD 显示的是写入 `setWindowBrightness(target)` 的目标值，`getWindowProperties().brightness` 也立即返回该目标。真机观察 `display.getBrightnessInfo().brightnessPosition`（屏幕真实亮度的位置）发现系统硬件亮度动画会滞后、且实际读数并不等于请求目标：

- 诊断一：起始实际0.1020，连续写目标0.1181→0.5046；窗口回读0.5046，但真实 `brightnessPosition` 升至0.4118后停止。
- 诊断二：目标继续升至1.0000；窗口回读1.0000，真实 `brightnessPosition` 最大0.8078。
- 释放包复测：目标0.4493，真实 `brightnessPosition` 最终0.3647。
- 因此“HUD=目标值”必然与用户/系统实际看到的亮度值不一致；只读窗口属性无法代表实际显示亮度。

### 2.2 修复：target 与 actual 分离

- `brightnessTarget`：仅表示要写给宿主窗口的连续请求值，只由亮度手势队列修改。
- `brightnessLevel`：表示**屏幕实际亮度**，来源为 `display.getBrightnessInfo().brightnessPosition` 初始值及 `brightnessInfoChange` 的持续读数。
- 初始化：无论窗口基线是 -1 还是显式值，都读取真实 display 起点；HUD/手势基线使用真实 `brightnessLevel`。日志 `brightness init window=-1 target=0.1059 display=0.1059`。
- 监听回调始终用真实 `observed` 更新 `brightnessLevel`；只要亮度 HUD 可见且 kind=brightness，即同步 `hudPercent=observed*100`，不再显示 target。
- 仅当 `brightnessFollowsSystem===true`（窗口尚未接管）时，observed 才同步到 `brightnessTarget`；窗口接管后 observed **只用于显示/下一手势起点，不回写请求目标**，避免滞后的硬件动画把 target 拉低。
- 写入仍保留 v1.8.2 队列：约70ms节流合并、在途串行只保留最新 target、手势结束 `flushBrightness()` 尾值必达；每个成功 promise 记录 `applied=目标 window=窗口回读`；退页等待 `brightnessApplyPromise` 后恢复 baseline（-1 交还系统）。
- HUD 百分比用真实 observed 四舍五入显示，例如诊断二最终 actual0.4588→显示约46%，目标0.5676仅用于写窗口；若设备实际最大只能到0.8078，HUD 就如实显示约81%，不虚报100%。

### 2.3 真机验证

| 场景 | 日志/截图 | 结果 |
| --- | --- | --- |
| 初始化 | debug：`brightness init window=-1 target=0.1059 display=0.1059`；release：`target=0.1059 display=0.1059`；之前系统不同状态时 `display=0.2392/0.5216` | PASS |
| 手势中 HUD 实际值 | 左侧上滑，并发截图 HUD 胶囊“亮度 32%”；该时刻真实 `brightness actual` 递增经过0.30–0.34，target更高；HUD 跟实际而非目标 | PASS |
| target/actual 分离 | debug 一次上滑：target（window）最大0.5676；observed actual最终0.4588，期间204个实际读数，HUD随 actual 更新；无 actual 回写 target（applied保持单调到终值） | PASS |
| release 复测 | `brightness applied` 最大/末值0.4493；`brightness actual` 153次更新，最终0.3647；HUD以actual为准 | PASS |
| 窗口写入确认 | `applied=0.x window=0.x` 相等，说明窗口属性确为目标；同时明确窗口属性≠显示硬件实际，因此展示层采用display实际 | PASS |

## 3. 代码变更与测试

| 文件 | 变更 |
| --- | --- |
| `player/PlayerSystemVolumeMonitor.ets` | **新增**只读系统媒体音量监视器（getter + streamVolumeChange，无 setter） |
| `pages/PlayerPage.ets` | 引入 `AVVolumePanel` 与只读监视器；复合音量 `applyCompositeVolume`；底部扬声器呼出系统面板；实际亮度 `brightnessLevel` 与请求目标 `brightnessTarget` 分离；HUD/手势基线改实际 observed；保留窗口写入尾值队列与恢复 |
| `player/PlayerEngine.ets` | `AVPlayer.setVolume` 连续浮点细调，保留三位小数日志；无系统音量调用 |
| `tests/source_contracts.test.mjs` | 更新为 **26 项**：复合音量/AVVolumePanel绑定/无系统setter、只读监视器、实际亮度显示不回写目标等 |
| 版本 | 1.8.3 / versionCode 1000028；SiteConfig/package/version.json/tests/README/docs同步 |

| 检查 | 结果 |
| --- | --- |
| `npm run check` | **exit 0**；UI lint 新增违规0，历史债167；PlayerOptions 6/6、UpdateService22/22、source contracts **26项 PASS**、release guards PASS |
| `devecocli check arkts` | **0 error / 71 warning**（59异常处理、3 deprecated、8 INTERNET、1 VIBRATE），无新增 warning |
| release 构建 | `build clean` + `build --build-mode release` 成功（21s686ms，33 tasks / 33 executed / 0 up-to-date）；HAP `1.8.3 / 1000028 / debug=false / buildMode=release`，**993,384 bytes**，SHA-256 `d8f3bf768dd2ef58b8b1bfda9bc1224b9c8d9050e8d754276a56e02161fe39f8`，`hap-sign-tool verify-app` 成功 |
| release 真机 | 安装最终 HAP：系统监视器 ready level9/15；亮度 init实际0.1059；右侧复合手势382次更新且系统事件8→3；左侧手势 applied0.4493 / actual0.3647，运行正常 |

## 4. 诚实边界

- 系统媒体音量由 **AVVolumePanel 组件**接收/显示并由用户主动手势经其 `volumeLevel` 驱动，档位仍为系统离散等级；应用绝不直接写系统音量 API。应用增益用于补足档位间差值，使总体听感目标连续。
- 系统档位切换瞬间是“系统档位+应用增益补偿”的复合结果；不同设备 `maxLevel` 可能不同，算法按运行时 getter 值计算。总输出为两个音量乘积，极低目标时 appGain 可能很小，听感还受设备扬声器非线性影响。
- 亮度 HUD 显示当前屏幕真实 brightnessPosition；由于厂商亮度曲线/硬件平滑，窗口请求目标与实际 brightnessPosition 可不相等，这是本版刻意区分的原因。HUD 不再宣称等于窗口请求值，而是等于实际读数。系统全局亮度设置仍由控制中心/设置拥有；退页恢复进入前窗口基线。
- 其它 v1.8.0 边界未变（无 PiP/AVSession/后台音视频/视频离线等）。
