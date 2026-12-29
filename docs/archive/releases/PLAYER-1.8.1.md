# v1.8.1 播放器体验修复（v1.8.0 用户反馈）

> **历史版本说明**：v1.8.1 的上下遮罩收紧、紧凑 HUD/按钮继续保留；其“系统媒体音量整数档位”方案已被 **v1.8.2** 纠正为 AVPlayer 无级应用内音量，并修复真实亮度值读取。当前实现与验收以 [PLAYER-1.8.2.md](PLAYER-1.8.2.md) 为准；本文保留 v1.8.1 当时记录。

> 版本：v1.8.1 / versionCode 1000026（已发布 GitHub Release，单资产 `Mrds-HarmonyOS-1.8.1.hap`）
> 环境：HUAWEI Mate 60 Pro / HarmonyOS 7 / API 26 Release；DevEco SDK 26.0.1.120。
> v1.8.0 的播放器架构、播控矩阵见 [PLAYER-1.8.0.md](PLAYER-1.8.0.md)；本文件记录针对真机截图反馈的三项修复。

## 1. 反馈与修复

### 1.1 上下黑色块占据太多屏幕空间

- **原因**：v1.8.0 在播控显示时叠了顶部 170vp、底部 230vp 的全宽渐变，深色峰值分别为 `#CC000000` / `#E6000000`，两者合计约 400vp，超过竖屏高度四成；暂停/显示控件时像上下两块黑幕，并非视频本身的 letterbox。
- **修复**：不改 XComponent 全屏画布、不改视频比例算法，只收紧控件氛围遮罩：
  - 顶部：170vp → **108vp**，颜色 `[#A6000000,0] → [#3D000000,0.55] → [透明,1]`；
  - 底部：230vp → **152vp**，颜色 `[透明,0] → [#47000000,0.52] → [#A6000000,1]`；
  - 控件本身已有玻璃底/文字阴影，仍可读；播控自动隐藏后无任何遮罩，画面满屏。
- **效果**：暂停截图可见视频内容延伸到标题下方，底部只在进度条/按钮附近轻渐隐；黑幕覆盖高度从约 44% 降到约 29%，透明度同步降低。

### 1.2 音量调节未关联系统音量

- **原因**：v1.8.0 右侧手势与静音按钮只调用 `AVPlayer.setVolume(0..1)`，只改变播放器实例增益，系统媒体音量档位/硬件音量键/控制中心音量不受影响。
- **修复**：新增 `entry/src/main/ets/player/PlayerSystemVolume.ets`，接 Audio Kit 系统媒体音量：
  - 读取：`AudioVolumeManager.getVolumeByStream(STREAM_USAGE_MUSIC)`、`getMinVolumeByStream`、`getMaxVolumeByStream`，以设备真实整数档位（实测 Mate 60 Pro `min=0, max=15`）为准；
  - 写入：`AudioManager.setVolume(AudioVolumeType.MEDIA, level)`，每次档位变化设置后在 Promise 完成时 `getVolumeByStream` 回读校验并记录 HiLog；手势 0..1 → 系统档位取整，HUD 百分比使用实际档位对应百分比（如 9/15=60%）；
  - 同步：监听 `AudioVolumeManager.on('streamVolumeChange', STREAM_USAGE_MUSIC, cb)`，硬件按键、控制中心或其他系统路径改变媒体音量时实时更新 `volumeValue` / `muted` 状态与底部扬声器图标；`aboutToDisappear` 时 `off` 注销；
  - 静音按钮：系统媒体音量>0 → 记住上次非零档位并设 0；再次点击恢复该非零档位（不再用播放器私有静音冒充系统静音）；
  - 兜底：仅当系统 Audio API 初始化/不可用时回退原来的 `AVPlayer.setVolume`，不影响无 Audio 服务场景的播放。
- **API 说明**：公开 API 26 的 `AudioVolumeGroupManager` 只提供媒体流档位读取，没有 setter；`AudioManager.setVolume` 虽标注 deprecated since 9，但对 `AudioVolumeType.MEDIA` 仍可写，运行时实测成功并可通过系统 `streamVolumeChange` 观察。编译器对该调用提示 deprecated 与 `ACCESS_NOTIFICATION_POLICY` 权限提示；官方文档注明该权限仅在 RINGTONE 静音切换时需要，本应用不申请该权限、只调 MEDIA，真机实测正常写入 `level=1..9/15`，未申请额外权限。该已知告警计入基线，后续 SDK 若提供公开 stream setter 应迁移。

### 1.3 快进/快退、暂停/播放、音量/亮度播控显示块太大

- **中央播放/暂停**：视觉圆从 76vp → **56vp**，图标 32 → 26，热区 92 → **72vp**（仍大于 48vp 可点击标准），阴影/边框同步收敛；暂停时朱砂圆与播放状态半透明圆都更克制。
- **重播**：圆形按钮 72 → **56vp**，图标 30 → 24，阴影收敛；“重新播放”文字保留。
- **PlayerHud（倍速/快进快退/音量/亮度/横滑 seek 共用）**：从“最小宽 136vp、上下堆叠图标+标签+百分比+进度条的大圆角卡片”改为**单行紧凑胶囊**：
  - 图标 26/30 → 17/18vp；
  - 只有一行：音量/亮度为 `图标 + 标签 + 百分比`（如“音量 20%”“亮度 66%”），快退/快进为 `图标 + 快退/快进 10 秒`（不再追加目标时间第二行），横滑 seek 为 `图标 + 目标时间 + / 总时长`；
  - 内边距 18/14 → 左右 13vp、上下 8vp，圆角改全胶囊，去掉固定最小宽度和大阴影。
- **HUD 触发参数**：双击快退/快进不再传目标时间副标题，只保留动作；seek/volume/brightness 文案逻辑不变。

## 2. 代码变更

| 文件 | 变更 |
| --- | --- |
| `player/PlayerSystemVolume.ets` | **新增**：系统媒体音量读取/档位写入/回读确认/事件监听/静音恢复/release |
| `pages/PlayerPage.ets` | 接入 `PlayerSystemVolume`；右侧手势、静音按钮走系统音量（失败回退 AVPlayer）；移除引擎音量对 UI 的覆盖；上下遮罩缩小；中心/重播按钮缩小；双击快进快退 HUD 精简 |
| `view/player/PlayerHud.ets` | 重写为单行紧凑胶囊 |
| `version` 相关 | versionName `1.8.1` / versionCode `1000026`；SiteConfig/package/version.json/tests 同步 |
| `tests/source_contracts.test.mjs` | 新增 5 项回归守卫（系统音量桥接、页面优先走系统音量、遮罩尺寸/透明度、HUD 胶囊、中心/重播尺寸）；共 23 项 |

## 3. 自动化与构建

| 检查 | 结果 |
| --- | --- |
| `npm run check` | **exit 0**；UI 令牌门禁 PASS（新增违规 0，历史令牌债 167）；Node 全通过 |
| PlayerOptions | 6/6 pass |
| UpdateService | 22/22 pass |
| source contracts | **23 项 PASS**（含 v1.8.1 新增 5 项） |
| release guards / version consistency | PASS（发布时 released 严格校验） |
| `devecocli check arkts` | **0 error / 73 warning**（59 异常处理提示、4 deprecated、8 INTERNET、1 ACCESS_NOTIFICATION_POLICY、1 VIBRATE）。较 v1.8.0 的 71 增加 2 条，均来自 `PlayerSystemVolume.ets:164` 的旧式系统音量 setter（deprecated + 权限提示），已在 1.2 说明；其余新代码无 warning |
| release 构建 | `devecocli build clean` + `devecocli build --build-mode release` 成功（22s 44ms，33 tasks / 32 executed / 1 up-to-date）；HAP `1.8.1 / 1000026 / debug=false / buildMode=release`，**984,931 bytes**，SHA-256 `f5b9354d6e73edf4a6db7f9d101d1242b727a7ed477a6ea8fdd15e6d845cd86d`，`hap-sign-tool verify-app` 成功 |

## 4. 真机验证（Mate 60 Pro / API 26 Release）

调试包 `1.8.1 / 1000026` 安装后逐项验证；随后最终 release 模式 HAP 覆盖安装并复测音量。

| 场景 | 观测证据 | 状态 |
| --- | --- | --- |
| 系统音量初始化 | `MrdsVolume: system media volume ready level=0 min=0 max=15`；底部扬声器图标在系统音量为0时呈橙色斜杠静音态 | PASS |
| 右侧上滑（系统音量） | 日志 `[MrdsPlayerUi] gesture=volume`，随后系统回读确认 `system volume set level=1/15 … 2/15 … 9/15` 连续档位；同时截图 HUD 仅为一个紧凑胶囊“音量 20%”（手势中途，系统档位3/15） | PASS |
| 静音/恢复 | 点击底部扬声器：`system volume set level=0/15`，图标变橙色静音；再次点击恢复 `level=9/15`，图标恢复白色声波；HUD/手势百分比来自系统档位而非私有增益 | PASS |
| 硬件/系统音量变化同步到播放器 | 外部系统音量从档位8逐级降到0时，应用持续收到 `system volume event level=8 updateUi=true … level=0 updateUi=true`（随后系统回读 `updateUi=false` 变化也收到）；播放器 `muted` 状态即时更新，截图底部显示静音图标；证明 `streamVolumeChange` 监听生效，不只是应用自己写值 | PASS |
| 左侧上滑亮度 HUD | 日志 `gesture=brightness`，并发截图 HUD 为紧凑胶囊“亮度 66%”，不再出现大卡片/进度条块；窗口亮度即时生效 | PASS |
| 双击快进 HUD | 双击右侧后 `[MrdsPlayerUi]` 无错误，`seek request …` → `seekDone`；并发截图 HUD 仅一行“快进 10 秒”小胶囊（图标+文字），无第二行目标时间 | PASS |
| 中央暂停/播放 | 双击中央隐藏态→`state=paused` 仅一次；截图中央朱砂播放按钮明显缩小（56vp），不再占大块画面；单击恢复 `state=playing` | PASS |
| 上下遮罩 | 暂停态截图：顶部深色带只覆盖标题/状态附近，底部只覆盖进度条与按钮区域；中间与两侧视频画面明显更完整，无 v1.8.0 的两块大黑幕 | PASS |
| release 包复测 | 安装最终 release HAP（`1.8.1/1000026`）→ 启动/续播日志正常；右侧上滑在 release 包中再次出现 `system volume set level=1/15 … 9/15`，说明非 debug 混淆/构建差异导致失效 | PASS |

## 5. 已知边界

- 系统音量接口目前依赖 `AudioManager.setVolume`（deprecated），后续 SDK 若移除/变更需要切换到新的公开 setter；当前 API 26 真机可用。
- 系统音量档位是整数（本机15档），手势会出现自然阶跃，HUD 百分比按实际档位显示；不同设备 `maxLevel` 可能不同，代码按运行时读取值换算。
- 应用只改媒体流 `STREAM_USAGE_MUSIC / AudioVolumeType.MEDIA`，不修改铃声音量/通话音量，不申请 `ACCESS_NOTIFICATION_POLICY`。
- v1.8.0 中已列出的 error 注入/真实来电抢占/平板折叠等边界保持不变，不在本补丁范围。
