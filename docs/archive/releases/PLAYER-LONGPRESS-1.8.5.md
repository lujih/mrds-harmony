# v1.8.5 播放器长按临时倍速（已发布）

> 状态：**1.8.5 / 1000030 已发布。**v1.8.4 已发布归档不变。

## 1. 交互设计

- 使用 `LongPressGesture({ fingers: 1, repeat: true, duration: 500 })`，默认按住不动 500ms 触发；repeat 连续回调通过 `temporaryBoostActive` 幂等，仅首次切倍速。
- 与当前 `GestureGroup(GestureMode.Exclusive, ...)` 手势组整合，位于双击/单击 Tap 之后、PanGesture 之前：
  - 先滑动：PanGesture 赢得识别，走亮度/音量/seek，不触发长按；
  - 按住不动500ms：LongPress 触发临时2.0×并显示紧凑 HUD“2.0× 长按倍速中”；
  - 长按触发后小幅移动不再误触发拖动。
- 触发条件：页面未销毁、未锁屏、未打开设置面板、未处于临时倍速、当前 `phase===PLAYING`、不在缓冲、未结束、AVPlayer 状态为 prepared/playing/paused/completed之一。
- 触发后隐藏控制层与顶部/底部控件，保留单行轻量 HUD，减少对画面遮挡。
- 正常抬手 `onActionEnd` 与被打断 `onActionCancel`（退后台、旋转、输入源切换等）共用 `endTemporarySpeedBoost()`；同时页面 `syncFromEngine` 检测到 phase 离开 PLAYING、进入缓冲或 ended，以及 `aboutToDisappear` 销毁前都会兜底恢复，避免倍速卡在2.0×。

## 2. AVPlayer 倍速实现

`PlayerEngine.ets`：

- 新增 `speedDone` 监听：`p.on('speedDone', (speed: number) => this.onSpeedDone(speed))`，注销时 `p.off('speedDone')`。
- 用户选择倍速仍保存在 `speedIndex`（默认1.0×，可由设置面板选择0.5×~3.0×）；临时倍速不修改该字段。
- `setTemporarySpeedByIndex(index)`：仅对受支持的枚举选项调用 `p.setSpeed(option.speed)`；当前固定查找标签为 `2.0×` 的选项，对应 `media.PlaybackSpeed.SPEED_FORWARD_2_00_X`。日志 `temporarySpeed request=2.0× userSpeed=…`。
- `restoreUserSpeed()`：临时倍速结束后调用原来的 `applyStoredSpeed(p)`，即 `setSpeed(PLAYER_SPEED_OPTIONS[this.speedIndex].speed)`，恢复用户原选倍速而非固定1.0×。
- `onSpeedDone` 以枚举值映射标签并记录 `speedDone value=… label=… temporary=…`，确认每次请求实际生效。
- 用户在面板重新选倍速时若恰处于临时态，先结束临时态再设置新用户倍速。
- 页面 HUD：使用现有 `PlayerHud(kind='speed')`，标题`2.0×`、副标`长按倍速中`，单行胶囊不参与命中；结束时隐藏。

## 3. Mate 60 Pro 真机验证

### 默认用户倍速1.0×

```text
MrdsPlayer: temporarySpeed request=2.0× userSpeed=1.0×
AVPlayerCallback: OnSpeedDoneCb is called, speedMode: 4
MrdsPlayer: speedDone value=4 label=2.0× temporary=true
…长按约3秒后抬手…
MrdsPlayer: temporarySpeed restore userSpeed=1.0×
MrdsPlayer: speed=1.0×
AVPlayerCallback: OnSpeedDoneCb is called, speedMode: 1
MrdsPlayer: speedDone value=1 label=1.0× temporary=false
```

`hdc snapshot_display` 在长按保持期间截到居中紧凑胶囊：计时图标 + `2.0× 长按倍速中`，控制层已隐藏。

### 用户先在设置面板选择1.5×

真机通过设置抽屉点击1.5×后日志：

```text
MrdsPlayer: speed=1.5×
speedDone value=6 label=1.5× temporary=false
```

随后长按：

```text
MrdsPlayer: temporarySpeed request=2.0× userSpeed=1.5×
speedDone value=4 label=2.0× temporary=true
…约2.36秒后抬手…
MrdsPlayer: temporarySpeed restore userSpeed=1.5×
MrdsPlayer: speed=1.5×
AVPlayerCallback: OnSpeedDoneCb is called, speedMode: 6
MrdsPlayer: speedDone value=6 label=1.5× temporary=false
```

确认恢复的是用户之前选择的 **1.5×**，不是固定1.0×；临时2.0×与恢复1.5×均有 `speedDone` 实际确认。

## 4. 本地检查与状态

- `devecocli check arkts`：exit0，52文件，0 error / 9 warning（仅已声明权限静态提醒）。
- `npm run check`：exit0；source contracts 共 **33 项**（新增长按手势/取消恢复契约、AVPlayer临时倍速/恢复用户倍速/speedDone契约）。
- 仅 debug 构建真机验证；已提交、打 tag、推送并发布，已完成发布。
