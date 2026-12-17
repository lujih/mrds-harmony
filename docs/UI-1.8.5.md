# v1.8.5 播控 UI 华为视频化与静音按钮修复（已发布）

> 状态：**1.8.5 / 1000030 已发布。**v1.8.4 已发布归档不变。

## 1. 播控全屏旁音量/静音按钮异常修复

### 根因

- v1.8.4/v1.8.5 初版底部扬声器按钮只显示 HUD 或打开一个隐藏的 `AVVolumePanel`，没有真正把系统媒体档位切到最小，因此点击后不能静音。
- 后续尝试“点击时临时挂载隐藏 AVVolumePanel，再延迟 80ms 改 volumeLevel”：真机日志只有 `system mute toggle target=0/15`，没有 `AVVolumePanel volumechange` / 系统 `streamVolumeChange`，说明异步挂载尚未就绪时写入会丢失。

### 修复

- 隐藏的 `AVVolumePanel({ volumeLevel: systemVolumeLevel, volumeParameter:{ position:{x:-1,y:-1} } }).height(1)` 改为**页面存续期间常驻挂载**（只需 monitor ready），不再按显隐临时创建/销毁；屏幕外位置保证不可见。
- `toggleSystemMute()`：
  - 记录 `lastAudibleSystemLevel`（监听回调中任何非最小档都更新）；
  - 当前非静音：保存当前档位，把 `systemVolumeLevel` 设为最小档；
  - 当前静音：恢复到 `lastAudibleSystemLevel`；若从未有过可听档（启动即静音），取档位范围的中间档；
  - 更新 `systemVolumeMuted/systemVolumePercent`，显示自定义 HUD“已静音/系统音量”，图标随系统静音切换 speaker_slash/speaker_wave；
  - 可访问性标签同步为“取消静音/静音”。
- 不调用 AVPlayer.setVolume，也不直接写系统音量；仍由 AVVolumePanel 写入真实系统媒体音量。
- **真机验证（Mate 60 Pro debug）**：
  - 初始系统档位4/15；点击扬声器静音：
    ```text
    [MrdsPlayerUi] system mute toggle target=0/15 restoreCache=4
    AVVolumePanel volumechange volumeLevel = 0
    MrdsVolume: system volume event level=0/15 updateUi=false
    ```
  - 再次点击恢复：
    ```text
    [MrdsPlayerUi] system mute toggle target=4/15 restoreCache=4
    AVVolumePanel volumechange volumeLevel = 4
    MrdsVolume: system volume event level=4/15 updateUi=false
    ```
  - 确认不是只改图标/HUD：系统档位真实归零并恢复上次可听档4/15。

## 2. 横屏播控 UI：对齐华为视频的轻量悬浮层

### 原问题

旧横屏底栏的播放按钮、倍速、画面比例等各自带深色胶囊底，时间又占底部单独一行；上下还有黑色渐变压暗蒙层，控件块叠在画面上形成明显遮挡，风格与华为视频的无蒙层透明悬浮控件不一致。

### 改造

- **进度行**：改为华为视频式紧凑单行：左侧当前时间、中间细进度线（原有橙色已播/灰白缓冲/白色拇指/拖动气泡全部保留）、右侧总时长；时间与进度条同一基线，不再在下方重复占用一排时间。
- **操作行**：只保留轻量图标/文字，移除播放、倍速、画面比例按钮的深色胶囊背景；图标白色带轻量文字阴影：
  - 左：播放/暂停/重播图标；
  - 右：当前倍速、画面比例、扬声器静音切换、全屏/退出全屏。
- **彻底移除上下黑色渐变蒙层**：不再渲染任何 `linearGradient` 压暗层，控件直接悬浮在视频画面上，白色文字使用轻阴影保证可读性，与参考图一致。
- **进一步收紧间距**：进度行40vp、操作行42vp，总高82vp；底部安全距由10vp降为6vp，底栏定位预留由100vp降为84vp；播放钮/静音/全屏触控盒40×40~42vp，倍速/比例左右内边距7vp，操作更紧凑。
- **锁屏按钮**：去掉深色圆底和描边，只保留白色锁形图标与轻阴影，贴近华为视频左侧悬浮锁。
- 中央播放钮仍保持视觉56vp/热区72vp和重播56vp；错误重试等原有组件高度不变。
- 保留：单击显隐、双击两侧±10s、中央播放切换350ms防抖、横滑seek、锁定、设置抽屉、自动隐藏。
- **真机快照验证（hdc 原生截图，避免工具截图延迟）**：
  - 竖屏：画面从顶到底无任何黑色压暗渐变，标题/返回、锁、中央暂停仅以白字/白图标叠在画面上；底部时间“08:04 … 18:49”分列细进度线两端，下方操作行贴近底部，只显示暂停图标、1.0×、适应、扬声器、全屏轮廓，无深色胶囊底。
  - 横屏：顶栏标题与返回直接覆盖于视频/黑边，无顶部黑膜；左侧纯白轮廓锁；底部时间“08:38 … 18:49”+细线，右下纯文字/图标，底部留白明显比旧版更紧。竖屏视频内容在横屏左右留黑仍是内容比例，不属于控件黑膜。

### 说明

- 用户提供的第一张华为视频截图为横屏影片，本身画面铺满16:9；本项目测试视频为竖屏内容，横屏“适应”模式必然左右留黑，这是视频宽高比决定，不是控件遮挡。控件层本身已改为华为视频式轻量透明叠层；如需竖屏内容铺满横屏可选择“铺满”裁切模式。
- 工具栏没有加入华为视频专属的投屏/蓝光/弹幕/选集等本项目不存在的能力，只对齐现有功能的视觉层级与布局密度。

## 3. 本地验证与状态

- `devecocli check arkts`：exit0，52文件，0 error / 9 warning（仅剩已声明 INTERNET×8/VIBRATE×1 权限静态提醒）。
- `npm run check`：exit0；source contracts 共 **31 项**（新增静音切换恢复契约、无黑色渐变蒙层与紧凑底栏契约更新）。
- 仅 debug 构建真机验证；已提交、打 tag、推送并发布，已完成发布。
