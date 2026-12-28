# Changelog

## [Unreleased]

- 播放器第三次更换（2026-12-14）：改用官方 **UIVideo**（@hw-agconnect/ui-video，源码模块 vendor 到 `ui_video` + `ui_base`），自带进度/倍速/锁定/音量亮度手势/横屏全屏；删除 ijkplayer 依赖（HAP 59.6MB → 2.06MB）与 `IjkVideo`/`IjkPlayerController`。`PlayerPage` 改为组件宿主：断点续播（1s 轮询总时长后按百分比 seek）、进度回写、返回先退全屏、退出恢复系统栏与竖屏；详情页不再内联播放（组件同页限一个实例）。组件代码与 `ui-video.zip` 保持一致，**仅 `PlayPlayer.ets` 一处尺寸补丁**：官方用 `vp2px()` 拼 `'px'` 在本机被判非法尺寸（surface 宽 0、画面黑、进度正常），改为按片源比例的 vp 数值后同机正常，且横竖屏等比适配。宿主页只用官方公开 API。

- 详情页改版（参考 emos 式布局）：全幅封面 Hero + 标题压图，大「播放/继续播放」钮直达全屏页（ijkplayer，startMs 续播），收藏/复制圆钮与稍后/浏览器次级行；详情页不再内嵌播放（删除 inline IjkVideo 与 DetailHeader/DetailActionBar，元信息改为单行）；相关推荐改为横滑卡片；全屏页进度回写断点，返回详情刷新「继续播放」。

- 播放器整体切换 ijkplayer：删除 AVPlayer 链路（`player/AvPlayerController`、`view/NativeVideo`、`PlayerControlAutoHide`、`AvSessionPlayerService`），新增 `player/IjkPlayerController` + `view/IjkVideo`（@ohos/ijkplayer 多实例、XComponent ijkplayer_napi、250ms 轮询进度、缓冲百分比双层条、audioInterrupt 分流、错误重试上限 2 次）；硬解两路径本机黑帧改软解 BUFFER；HAP 含双 ABI FFmpeg 库约 59.6MB。详情内联/全屏接口不变。

- 播放器完全按官方示例 AVPlayerArkTSVideo 重构（2026-12-12）：控制器照搬示例回调全集与状态机（initialized 设 surfaceId 并 prepare、prepared 后 play+按档倍速、error 只 reset）；表面尺寸改示例 setVideoWH 口径按片源比例显式定尺寸（横屏双向 fit 防溢出裁剪），删除 videoScaleType 缩放模式；进度条改单 OutSet 直 seek；倍速改点击循环钮（1.0/1.25/1.75/2.0 枚举直传）。抹平自创实现：自动隐藏、单击显隐、双击±10s、长按2x、倍速面板、缩放三档、静音/循环钮、码率ABR、画中画、播控会话、左右竖滑音量/亮度（含音量面板与亮度 Slider 面板）、海报/加载/错误覆盖层、OSD 全部移除，PlayerControlAutoHide 与 AvSessionPlayerService 两文件删除。此前几轮的全屏按钮去重/退出按钮、音量真实下发与分区手势、按源比例显示等结论均已并入示例路线（手势类随示例无此实现一并移除），取代上一条的缩放模式三档口径。

- 播控严格对齐官方《基于 AVPlayer 基础播控实践》（2026-12-12）：缩放模式改文档三档语义并以 `SCALED_ASPECT`（保比例完整显示）为默认（旧`FIT`为拉伸变形，`fitCrop` 开关废弃，控制器改 `setScaleMode` 三档循环：比例→填充→拉伸，prepared 后应用）；倍速预设改为文档口径 1.0/1.25/1.75/2.0 并以 `media.PlaybackSpeed` 枚举直传 `setSpeed`，长按 2x 松开恢复 1.0x 并复位档位；进度条拖动改为文档实时 seek（800ms 步进防抖）；竖滑音量改文档累计位移公式（起点快照 + 总位移占屏高比例 × 满量程）并真正下发系统音量（此前只改本地假数且逐帧取整被抹平，恒显 7）、亮度同式累计。

- 沉浸光感重设计（2026-12-11）：新增光感令牌`Light`与共享件`LightChrome`（AmbientGlow 环境光晕 / GlassPanel 玻璃浮卡 / RoundBackButton）；我的、设置、隐私按光感语言重做（玻璃卡、行高 60、48×28 开关、副标 12.5）；关于从设置组内行拆为独立页（版本/构建/解析规则事实条 + 检查更新原样迁移 + 技术构成展开 + 声明卡），设置页仅留入口行。窗口沉浸补齐：EntryAbility 挖孔避让合并（四向取大下发）+ 窗口背景色与地面同色；各页顶/底避让统一走 `topAvoid/bottomAvoid`。
- 悬浮底栏与顶栏滚动模糊：底部页签改 HDS 浮动玻璃栏（`barOverlap + barFloatingStyle` 沉浸材质 IMMERSIVE/ADAPTIVE，栏宽锁定三断点，双色图标+标签），真机实测栏高 56vp，滚动末尾净空校准为 118vp（`Light.tabFloatClearance`，垫滚动末尾而非根容器，消除栏后黑片）；列表/频道/详情顶栏改自绘覆盖层滚动毛玻璃（系统 MINI 标题栏在全屏沉浸下压状态栏，两种组合实测不成立；内容以 `clip(false)` 穿透到栏下，三段切换/作者卡/频道尾行收进滚动内容）。FeedList 新增 `bottomInset/penetrateBar/onScrollY/bindScroller` 出口，骨架补至 5 行。
- 移除作者页：作者名只是站内上传者（站长账号）署名、点进作者页无实际内容（搜索恒空），故详情页作者名改纯展示不可点，删除 AuthorPage、author 路由与 AuthorParams 参数类，并拆除 FeedList 头部插槽。

- 详情页播放按华为《基于 AVPlayer 播放网络视频实践》重构：网络源 initialized 时 setPlaybackStrategy（preferredBufferDuration=20、showFirstFrameOnPrepare、起播水位线 0.3s）后 prepare；bufferingUpdate CACHED_DURATION 驱动缓冲条（与播放条双层 Slider 叠放）；AvPlayerController 改 @ObservedV2/@Trace 修复 V2 组件状态不刷新（时长/进度/中央播放键）；NativeVideo 事件改控制器回调转发（onPrepared/onProgress/onPlayingChange/onVideoSize/onEnd/onError）；修复缩放按钮未生效、底栏全屏层拦截中央播放键、换源竞态与错误无限重试。

- 移除视频页签并清理残余：底栏收敛为首页/频道/搜索/我的；删除 VideoTab、VideoStage/VideoOverlay/VideoActionRail/VideoMetaPanel/VideoTopTabs/LegacyFlowStage/VideoFeedItem/CommentSheet/ShareSheet 及官方 shortvideo 样例目录与专属媒体、InteractionStore 与未使用的 gsyvideoplayer 依赖（HAP 129MB→1.81MB）；详情内联与全屏播放（NativeVideo + player/AvPlayerController）保留。

- 短视频满屏裁切排查（第二轮）：把 videoScaleType 改到 prepared 回调里设置（日志确认 videoScaleType applied crop=true 生效），并读取 prepared 时的 player.width/height 作为 cover 尺寸依据；XComponent 改成按片源比例「cover」尺寸 + Stack clip(true) 裁切。结论：底部黑带仍在，需打印 player.width/height 与容器 boxW/boxH 定位（怀疑 SURFACE 高度被限制在片源高度而非容器高度）

- 短视频布局优化：顶部页签按状态栏高度下移（topInset = px2vp(topAvoid)+6）；右栏贴底 56、文案区贴底 18 且右侧留 88，消除中间大块留白；底部加 160vp 渐变蒙层（GradientDirection.Bottom，0x00→0x99）提升文案可读性；贴底 2vp 进度线；LegacyFlowStage 在 prepared 后设 VIDEO_SCALE_TYPE_FIT_CROP 尝试满屏裁切（仍出现底部黑带，继续排查 videoScaleType 生效时机）

- 视频 Tab 完全重构为竖向短视频流：新增 view/LegacyFlowStage（AVPlayer + XComponent，无自绘控制条，封面/缓冲/点击暂停），VideoTab 每页 Stack = 画面 + 点击层（单击暂停 / 双击点赞爆心）+ VideoOverlay（右栏 赞/评/藏/分享/作者头像+关注、左下 @作者/标题/原声、贴底 2vp 进度线）+ 当前页顶部 关注/推荐/最新 页签；Swiper 上下滑切换、prestartIndex 预热、切页暂停上一条；官方 shortvideo 样例代码保留在 ets/shortvideo/ 作为参考实现不再参与视频 Tab

- 沉浸式布局适配（短视频）：Index 的视频页保留系统栏避让（去掉顶部出血，样例按整块高度算 surface/工具条位置，出血会把覆盖层挤出画面）；VideoTab 进入时复位 isFullLandscapeScreen、同步 navBarHeight/statusBarHeight 给样例 WindowUtil；AVPlayerView 显式 100% 尺寸；样例 VideoPlayer 的 XComponent 试过 TEXTURE（便于覆盖层合成）——结论：本机上样例工具栏/行动栏在播放中仍不被合成到画面之上（详情页/全屏页不受影响），后续要么改用 AVPlayer + 自绘工具栏，要么等样例适配

- 短视频模块完全采用官方样例 avplayer-short-video：整份源码落到 ets/shortvideo/（common/component/controller/model/pages：AvPlayerController、VideoPlayer、VideoToolBar、SpeedDialog、LanguageDialog、WindowUtil/TimeUtils/Logger/CommonConstants、VideoData 等），资源（ic_video_speaker/menu_icon_*/translate/icon_pause/ic_radio 等 12 个 media + float/color/string 条目）合入 app；VideoTab 的 Swiper 每页改为渲染样例 AVPlayerView（含样例自带的 XComponent + 工具栏 + 行动栏），移除我们原有的 VideoOverlay / VideoTopTabs / 自绘手势层；EntryAbility 注入 AppStorage context/uiContext 与 WindowUtil.setWindowStage（样例控制器依赖）

- 播放器三项收尾（对齐官方样例）：①NativeVideo 迁到 ComponentV2 + Local/Param/Event，控制器 Observed/Track 直接驱动刷新（删除 250ms 轮询，换源用 Monitor(src)）；②视频流按 avplayer-short-video 的预加载模型保留 prestartIndex（Swiper onAnimationStart 预热下一条、切换即暂停上一条）；③详情页按 avplayer-online-video 补「倍速」底部面板（0.75/1/1.25/1.5/2）与「清晰度」切换（仅多码率源出现，availableBitrates → setBitrate）

- 播放器按官方样例重构：新增 `player/AvPlayerController`（对齐 `avplayer-online-video` / `avplayer-short-video` 的 AvPlayerController：@Observed + @Track 状态、init(surface,url,startMs)、stateChange/timeUpdate/durationUpdate/bufferingUpdate/audioInterrupt/error 全量回调、play/pause/seek/setSpeed/setVolume/release）；`view/NativeVideo` 改为 XComponent + 控制器 + 样例式控制条（时间 / Slider / 时长 / 全屏），替代 `Video` 组件；V1 组件用 250ms 轮询把控制器状态镜像到 @State（@Observed/@Track 在 V1 下不驱动刷新）

- 播放器 UI 打磨：详情页「全屏」入口改为右上角玻璃圆钮（30vp、0x9908080A + 1vp 描边，`sys.symbol` 图标）；全屏页加沉浸（隐藏系统栏、退页恢复）、顶部返回胶囊 3s 自动淡出 + 点画面唤出、按片源比例自动切横/竖屏；视频流叠加层去掉与系统控制栏重复的自绘进度条与播放键，只留行动栏与文案

- 播放器 UI 切换为**鸿蒙默认**：`view/NativeVideo` 改为 ArkUI `Video` 组件 + `.controls(true)`（系统内置控制栏：播放/暂停、进度、全屏），删除自绘胶囊控制条；详情内联、视频流、全屏页统一
- 全屏播放修复：系统控制栏的全屏键在页面内无效，改为视频右上角「全屏」入口 → `player` 全屏页（系统控制栏 + 画面铺满 + 顶部返回胶囊），并带上当前进度接力

- 按官方文档（ArkTS Interface AVPlayer + 视频播放开发指导）对齐播放器：`seek` 改 `SEEK_CLOSEST` 精准跳转；`prepared` 时回填 `loop`/`videoScaleType`/`setVolume`；补 `audioInterrupt`（来电暂停、恢复提示续播、STOP 停止续播）；`onVideoSize` 回传片源尺寸（竖屏视频画框自适应）；页面 `onPageHide/onPageShow` 退后台暂停、回前台续播；`create` 方法改名 `startPlayer`（@Component 保留字告警）

- 播放器补齐「成熟能力」（对标官方 AVPlayer 深度方案）：倍速循环切换（0.75/1/1.25/1.5/2）、循环开关、缩放模式（适应/裁剪）、网络缓冲提示（`bufferingUpdate` → 「缓冲中…」胶囊）、`seekDone/speedDone/volumeChange` 事件打点、错误走 `reset()` 回 idle 再重新设源；控件仍是项目胶囊（朱砂播放键 + tnum 时间 + 3vp 轨道 + 右侧 倍速/缩放/循环 胶囊 + 全屏）

- 起播问题定位：官方 `Video` 组件解析本站 HLS 只拿到 1.4s（`onPrepared dur=1387`），同源 AVPlayer 为 23:07 —— `Video` 组件吃不下带 `auth_key` 的 m3u8，直接表现为「起播不了」；`view/NativeVideo` 因此改为 **AVPlayer + XComponent** 实现（官方深度方案），自绘胶囊控件（朱砂播放键 / tnum 时间 / 3vp 轨道 / 3.5s 自动隐藏），详情、视频流、全屏页统一使用；真机点播放键后画面正常推进

- 全面改用官方 `Video` 组件（内置控制栏）：新增 `view/NativeVideo`（`Video` + `VideoController`，`controls(true)`、`autoPlay/onPrepared/onUpdate/onStart/onPause/onFinish`、断点 seek），详情内联 / 视频流 / 全屏页统一走它；删除 `AvController`、`VideoPlayer`、`DetailVideo`、`PlayerGestureLayer`、`PlayerHud` 与自绘控件链，文件数 64 → 60

- 播放器推倒重来：删除 `media/PlayerEngine` / `PlayerEngineFactory` / `PlayerSession` / vendored `gsy/**` / `MrdsAvPlayerAdapter` / `gsyplayer`+`adapterplayer` 两个试验页与设置页「播放内核」行，改为官方方案单体实现 `media/AvController`（Media Kit AVPlayer 状态机 + XComponent SURFACE）；`view/VideoPlayer` 重写为薄渲染组件（onLoad 取 surfaceId → 控制器），详情内联 / 单实例放大 / 视频流 / 全屏页全部走同一实现；arkts 检查文件数从 80 降到 64，构建与真机复验通过

- 详情页「单实例放大」：播放器从内联占位框放大到整页再缩回，同一个 VideoPlayer / surface / AVPlayer，全程不 prepare、不黑屏、进度连续（实测放大中 00:08 → 退出后 05:23 连续）；放大态 `全屏` 变 `退出`，返回键先缩回，放大期间页面滚动锁定
- 放大态沉浸：进入时 `setWindowLayoutFullScreen(true)` + `setWindowSystemBarEnable([])` 隐藏系统栏，缩回时恢复 `status/navigation`（真机验证：放大无状态栏、返回后状态栏复原）；`applyImmersive` 在页面退出时也会兜底恢复
- 已知限制：详情页强制转横屏会重建 XComponent surface 导致画面变黑，故放大态固定竖屏 + 沉浸；需要横屏请走全屏播放页（`player`，它有独立的转屏逻辑）
- AVPlayer 状态机加固（对照官方 AVPlayer + XComponent 方案）：`prepare()`、`surfaceId` 赋值、`setBitrate`、`setVolume` 全部加状态守卫与异常接住；其中 `availableBitrates` 回调里未守卫的 `setBitrate` 会在非可控状态下触发 `Operate Not Permit` 并弹「视频暂时无法播放」，已修复（真机复验：起播、拖动、放大/缩回都正常）

### UI v5（ARENA / NIGHT EDITION）
- 按设计稿重铺设计令牌：近黑三层底（#0A0A0C / #141418 / #1C1C21）+ 暖白 #F4F0E8 + 单一朱砂橙 #F4502F；圆角 16/22/999、页边距 20、行高 54–64
- 首页：刊头 + 圆形搜索键 + 频道胶囊（真实筛选）+ 16:9 头条卡 + 64 缩略图行卡 + 骨架/空/错三态
- 频道：汇总条（全部频道 / 我的收藏 / 离线缓存）+ 双列频道卡 + 筛选胶囊 + 完整度尾行
- 搜索：54 高胶囊搜索框 + 热门榜热度条 + 历史胶囊 + 按频道浏览入口
- 我的：档案卡 + 事实行 + 分组卡三行 + 18+ 页脚
- 详情：自绘顶栏 + 16:9 画框（原生控制条关闭、单击暂停）+ 行动条 + 图集横滑 + 继续阅读
- 设置：五组 54 行 + 「检测」胶囊 + 离线明细默认收起（管理/收起）
- 视频流：顶部三页签 + 右栏（头像/赞/评论/分享/收藏/唱片）+ 双行文案（#话题高亮）+ 进度条
- 底栏改为 首页 / 频道 / 视频 / 搜索 / 我的，选中态为朱砂 + 顶部 18×2 短线
- 次级页面（收藏/历史列表、作者、隐私、横屏播放器）对齐同一套令牌与行卡语言
- 频道页：去掉汇总条与频道筛选框，只保留刊头 + 双列频道卡 + 完整度尾行
- 详情画框补全播控：内联 AVPlayer 播放（与全屏播放页同一套解码）、自绘进度条点按与拖动 seek、断点续播、全屏续播、失败重试
- 播放器层按 SweetVideo（流心播放器，MIT）结构重构：新增 `player/PlayerControlAutoHide`（空闲隐藏控制器：activity/held/generation/canHide）与 `player/PlayerGestureLayer`（单层手势：单击唤出、双击 ±10s、横向拖动 seek，固定 55% 高度不随显隐重建），`DetailVideo` 整体重写并改用两者
- 详情播控拆成单向动作：单击画面 / 点收起态进度线 = 唤出；控制条「收起」胶囊 = 手动隐藏；起播 3.5s 自动隐藏（带 600ms 显示宽限，避免陈旧计时器秒收）
- 三处播放器统一显隐模型：全屏 `PlayerPage` 的 4s 隐藏计时换成 `PlayerControlAutoHide`（锁定/倍速面板挂起）；视频流 `VideoTab` 增加 `showControls`，单击切换、3.5s 自动收起、翻页重置，`VideoOverlay` / `VideoTopTabs` 一起淡出并停止接收点击，叠加层新增播放/暂停圆钮
- 详情内联播放器改版：控制条换成全屏页同款胶囊（surface 底 + 1vp 描边 + 朱砂圆播放键 + 收起/全屏胶囊），补进度拇指与 200ms 高度过渡；双击 ±10s / 长按 2x / 横滑 seek 都带中央胶囊反馈；seek 后短 loading；进度条画缓冲段
- 内联画框改为跟随片源比例（0.66–2.2 夹取），竖屏视频不再被压成 16:9 黑边
- 内核收敛：移除 ijk（`IjkEngine` 与依赖），只保留 AVPlayer（默认）与 mpv 路线；`PlayerEngine.attach` 扩展为 `(surfaceId, componentId?, context?)` 以便 mpv surface 模式接入
- 播放器交接（goal 1）：新增 `media/PlayerSession` + `VideoPlayer.sessionKey/handoffOnDetach`，进全屏复用同一个 AVPlayer 引擎（日志 `handoff → take hit`，实测 6s→17s 续播不重开）；回程因 AVPlayer 换 surface 后位置错乱，改为**同步断点**（`playerLastId/playerLastPos` 写 AppStorage，`inlineStartMs()` 优先取用），返回后进度不再归零
- 设置页新增「播放内核」行：系统 AVPlayer / mpv 切换，mpv 未接入时置灰并提示，预留 `PlayerCore.MPV` 接入位
- 修掉内联播放器「播放状态回灌 paused → pause 反馈循环」导致 AVPlayer 报 `Operate Not Permit` 的问题；`PlayerEngine.play/pause` 加 rejected 兜底
- 删除被 AVPlayer 方案取代的 `SystemVideo`（系统 Video 组件对本项目的 HLS 无法起播）
- 文档：`DESIGN.md` 重写为 v5 设计规范（令牌 / 七屏 / 状态 / 实现映射 / 有意偏差）

- 新增共享 player/PlayerHud（0xCC08080A 胶囊 + 1vp 描边）：详情内联的目标时间气泡、双击/长按反馈统一用它；全屏页 OSD 同步成同一套材质

- 视频流进度条补缓冲段：VideoStage.onBuffered → VideoTab.bufferedPct → VideoOverlay，三处播放器的进度条统一为「轨道 / 缓冲 / 进度」三层

- 新增 player/MrdsAvPlayerAdapter：把 AvPlayerEngine 包成 GSY 的 IVideoPlayer（setUp/play/pause/seek/位置时长/监听注入齐全，截图与 GIF 返回失败码），为「GSY 成熟控件 + 我们验证过的解码」铺好适配层

- MrdsAvPlayerAdapter 跑通真机链路：新增 pages/AdapterPlayerPage（路由 dapterplayer）作为适配器宿主，真机上通过 IVideoPlayer 接口完成 setUp → 播放 → 位置/时长读取（ 0:00 / 23:07，播放中）；正式全屏仍走 player，该页保留作 GSY 控件接入前的验证台

- Vendor GSY 控件层到 entry/src/main/ets/gsy/：StandardGSYVideoPlayer + BaseVideoPlayer（裁掉 video-cache / mp4parser）+ AvVideoPlayer（宿主换成 MrdsAvPlayerAdapter）+ 模型/枚举/工具；GSY 的 media 与 color 资源合入 app resources，79 文件 0 error
- dapterplayer 路由改为 GSY 控件宿主页：控件已挂载（返回胶囊 + GSY 播放键），起播链路仍在调试

- GSY 控件宿主打通：MrdsAvPlayerAdapter 按 GSY 的 emitter 协议同步播放态（eventId 1 播放 / 3 暂停），adapterplayer 页真机验证「GSY 控件 UI + 我们的 AvPlayerEngine」可正常起播、画面推进；正式全屏仍走 player，待交互逐项验收后替换

- GSY 控件层验收：adapterplayer 真机跑通起播、底部控制条（时间 + 进度 + 全屏键）、断点续播（GlobalContext.startMs → 适配器 prepared 后 seek）；但 GSY 默认控件用的是蓝色进度与裸底栏，与项目朱砂胶囊语言不一致，**正式全屏仍保留自绘 player**，GSY 控件待样式重做后再评估替换

- GSY 控件按项目令牌重做：底部控制条改为 0xE6141418 胶囊 + 1vp 描边 + 12 边距，进度条 C.flame / 轨道 0x2DFFFFFF / 拇指 C.paper 12、时间 11/700 tnum，全屏键换成项目胶囊（sys.symbol 图标）；adapterplayer 可作 A/B，正式全屏仍用自绘 player

## [1.6.11]

### 验收
- 架构重构收口：服务/组件拆分、评论懒加载、版本一致性测试

### 服务拆分
- 抽出 InteractionStore，点赞/关注从 Store 独立并保持持久化

### 清理
- 移除 Store 中已被 CommentService 取代的本地评论方法

### 我的页
- 继续观看直达详情，不再绕历史列表

### 我的页重设计
- 读者档案 2.0：身份卡/统计/继续观看/设置/书架
- 收藏子页加入收藏/历史/稍后三栏切换
- 设置页顶部改为编号分节导航

### 组件清理
- 删除无引用的 PostCard 兼容包装组件

### 服务拆分
- 抽出 FeedService，首页/分类/搜索与列表解析独立

### 视频流重构
- 抽出 VideoOverlay，右栏/底部信息/进度条独立组件

### 视频流重构
- 抽出 VideoStage 与 VideoFeedItem 模型；修复头像节点缺失

### 详情清理
- 移除已迁入组件的 imageOrdinal/isLeadText/indexOfImage 死代码

### 详情重构
- 抽出 DetailGalleryStrip，图集缩略条与标签独立组件

### 详情重构
- 抽出 DetailBody，正文文本/图片 blocks 与分批加载独立组件

### 详情重构
- 抽出 DetailActionBar，收藏/复制/浏览器/稍后独立组件

### 详情重构
- 抽出 DetailHeader，频道/作者/图数/标题独立组件

### 详情重构
- 抽出 DetailVideo，内联视频与全屏入口独立组件

### 详情重构
- 抽出 DetailComments，详情页评论区独立组件

### 详情重构
- 抽出 DetailRelated，详情页相关推荐独立组件

### 规范优化
- SettingsPage 探测结果改为一次性回填，消除循环内状态读取
- startIcon 缩到 256×256，符合启动图标规范

### 组件复用
- CommentRow/PostRow 加 @Reusable，长列表复用节点

### 架构收口
- 移除播放器高频日志；Lint Errors 0，Warnings 16

### 代码质量
- 修复 CodeLinter 4 个 await-thenable 错误，Errors 归零

### 详情评论
- 评论列表高度按条数自适应，空态不再占 520vp

### 可观测性
- 评论加载/提交失败写入 Diag 计数并在诊断摘要展示
- 评论加载失败向用户 toast，不再静默空白

### 无障碍与测试
- 右栏按钮、评论关闭补 accessibilityText
- 新增评论 JSON 契约测试（136 顶层/17 楼中楼）

### 评论长列表
- CommentList 改为 List + LazyForEach + cachedCount(4)，移除手动分页

### 组件拆分
- 抽出 VideoTopTabs，关注/推荐/搜索独立组件

### 组件拆分
- 抽出 CommentSheet / ShareSheet，VideoTab 只负责状态与回调

### 组件拆分
- 抽出 VideoMetaPanel，底部作者/文案/音乐独立组件

### 组件拆分
- 抽出 VideoActionRail，视频流右栏独立组件

### 评论服务拆分
- CommentService 独立负责评论拉取/提交/解析
- SiteService 提供 fetchText，移除评论耦合

### 评论组件
- 抽出 CommentList，详情页/视频流共用分页渲染

### 架构优化
- 评论长列表首屏 20 条，分页加载，避免 139 条一次性渲染
- 新增架构与性能审计文档

### 站点评论打通
- 详情页新增评论区：读取 /comment/{id}.json 并渲染楼中楼
- 提交 /archives/{id}/comment（Referer + author/text），status=1 视为成功

### 站点评论
- 评论 JSON 按 coid/text/author/date 解析，滚动列表+数量标题
- 提交走 /archives/{id}/comment 表单

### 站点评论
- GET /comment/{id}.json 拉取评论；POST /archives/{id}/comment 提交
- 评论区展示作者与内容（接口返回为空时仍显示占位）

### 旧短视频模式
- 双击点赞爱心改为出现在点击位置；底部进度条上移

### 关注流
- 关注流为空时显示空状态与「去推荐看看」按钮

### 评论
- 评论发送统一为 sendComment，键盘回车也可提交

### 评论持久化
- 评论按视频 ID 存入偏好，切视频重新加载

### 关注流
- 修复顶部 Tab 重复块/点击失效；关注/推荐可切换并过滤关注作者内容

### 旧短视频模式
- 顶部 Tab 移至最上层；关注流过滤代码接入（点击仍被全屏手势层拦截，待修）

### 旧短视频模式
- 关注作者热区扩大；关注流按钮改为可点击容器；评论按视频持久化

### 旧短视频模式
- 关注作者持久化，头像 + / ✓ 切换；点赞文案改为「赞/已赞」
- 评论发送写入当前会话列表；评论数改为真实标题

### 旧短视频模式
- 顶部关注/推荐改为居中，搜索靠右；底部进度条上移

### 旧短视频模式
- 双击点赞增加爱心爆闪动画；进度条上移避开导航区

### 旧短视频模式迭代
- 点赞改为持久化（liked 偏好）
- 评论面板、分享面板；
- 操作栏评论/分享入口接通

### 旧短视频模式
- 全屏视频流 UI 重做：关注/推荐、右侧头像+点赞/评论/收藏/分享、底部作者文案音乐、进度条
- 单击暂停、双击点赞、上下滑切换；横屏视频模糊背景；隐藏内联播控

### 播控标准化
- 全屏底部播控改为 44vp 圆形按钮：播放/暂停、倍速、适配、旋转
- 视频流预取页不再自动播放，避免下一两条同时出声

### 系统播放器控件
- 详情内联改用官方 Video 组件 + controls(true)，使用系统标准播控
- 保留自定义全屏入口与续播 startMs

### 长视频码率
- 起播先选最低可用码率，缓冲≥8s 后逐级升码率
- HLS 缓冲 20MB + 自适应码率，兼顾起播与中途卡顿

### 长视频缓冲
- 按官方在线视频卡顿优化，setMediaSource + preferredBufferDuration=20（约20MB）
- preferredWidth/Height 1920x1080，失败回退 url

### 播放器收尾
- 关闭全屏后通过 playerClosed 事件重建详情内联播放器，修复返回详情视频消失

### 播放器实例
- 进入全屏前销毁详情内联播放器，返回详情再重建，避免同时存在 2 个 AVPlayer

### 播放器内存
- 切走视频 Tab 时清空 Swiper 数据源，释放 AVPlayer/Surface；回来重新加载
- 增加 players active 计数日志用于回归

### 播放器续播
- 改在 onPlaying 后执行一次续播 seek，确保播放器已进入 playing 状态

### 播放器Seek
- 按官方 SeekMode 使用 SEEK_CLOSEST，真机 seekDone 已确认生效

### 播放器排查
- 确认 startMs 参数与 Store 进度读取正确；短视频末尾不续播属预期
- 中段进度 seek 仍未生效，待定位 AVPlayer seek 调用

### 播放器续播
- PlayerParams 增加 startMs，详情打开全屏时携带历史进度
- prepared 后 500ms 再 seek 一次，规避 prepared 早于 seek 可用

### 播放器续播
- 清理诊断日志；duration 为 0 时也允许按历史进度 seek

### 播放器续播
- 暂停后再次点播放，若位置为 0 且有历史进度，先 seek 到上次位置

### 播放器诊断
- 增加 engine.position() 与 2s 定时保存，后台进度已能写入
- 前台恢复仍待定位（页面重建/生命周期监听未触发）

### 播放器续播（排查中）
- 进度保存频率 10s -> 2s，pause 事件也保存
- 后台进度仍未恢复，待下一轮定位 timeUpdate/生命周期

### 播放器续播
- 短视频续播阈值从 duration-5s 改为 duration-1.5s
- 后台暂停时保存当前位置

### 播放器状态机
- AVPlayer 增加状态守卫，禁止跨状态 play/pause/seek
- 网络错误自动 reset + 重新 prepare，最多 2 次退避重试
- 释放时补充解绑 videoSizeChange

### 播放器生命周期
- Surface 重建时重绑 AVPlayer，不重建实例
- 全屏播放器支持后台自动暂停/回前台恢复

### 旋转按钮修复
- 播控底部栏改为透明命中，旋转图标/文字各自绑定点击，解决点旋转无反应

### 首屏预算修正
- 首轮单 seed 总预算 4 秒（含内部重试），不再出现两次 4 秒
- 重试轮跳过已失败的自定义线路；自定义线路增加「清除」按钮

### 首屏预算
- 首轮请求每 seed 最多 4 秒，一次超时即转入等待解析
- 日志记录 first screen ok / resolve wait 耗时

### 首屏并行
- 首屏请求不再等待线路解析：先用缓存/自定义/内置线路，解析后台并行
- 首轮失败后等待解析结果自动重试一次

### 优化
- 线路探测先跑前 8 个候选，命中即不再探测剩余，减少首屏等待
- 图片解码宽度归一为 160/320/480/720/1080，减少同图多尺寸重复缓存
- 视频 Tab 异步窗口/自动跳过增加销毁保护

### 视频常亮
- 视频 Tab 激活时保持屏幕常亮，切走/后台/退出自动恢复系统息屏

### 巡检修复 16
- 详情全屏按视频比例决定横屏参数；模块方向改为 auto_rotation_restricted，兼顾系统旋转锁定

### 巡检修复 14
- 详情内联视频按上次进度续播，退出全屏后不再从头开始

### 巡检修复 13
- 全屏播放器进入沉浸模式（隐藏状态栏/导航条），退出恢复系统栏

### 巡检修复 12
- 代理保存增加地址/端口校验，非法输入不再静默保存

### 巡检修复 11
- 站点健康检查换线后立即刷新设置页当前线路显示

### 巡检修复 10
- 离线详情隐藏「视频 1/2」切换，避免点击无反应的死控件

### 巡检修复 9
- 离线缓存行显示实际条数与体积；列表前显示「已缓存 N 条」

### 巡检修复 8
- 数据页新增「缓存全部收藏」，把历史收藏补进离线队列（此前只在新收藏时缓存）

### 巡检修复 7
- 设置页标题/当前线路/备用线路高亮统一使用 activeBase，不再显示已过时的 baseUrl

### 巡检修复 5
- 我的页启动时读取真实 Bundle 版本，不再显示过时的 v1.6.2

### 巡检修复 4
- 视频流遇到图集/无视频条目自动跳到下一条（最多 5 条），不再停在 NO SOURCE

### 巡检修复 3
- 作者页只展示该作者的条目，过滤站点模糊搜索结果

### 巡检修复 2
- 搜索提交/点联想后收起键盘，避免遮挡结果列表

### 巡检修复
- 锁定内容卡不再显示「未命名内容」，按视频/图集显示；无 datePublished 时回退 dateModified

### 列表删除
- 收藏/历史/稍后再看支持左滑单条移除，不再误走收藏删除

### 频道
- 频道页新增筛选框，可按名称/slug 过滤频道

### 线路探测
- 线路状态新增「测试当前线路」，显示内容站探测耗时/失败

### 稍后再看
- 详情页新增「稍后」按钮；我的页书架新增「稍后再看」，支持列表查看与清空

### 弱网恢复
- 信息流错误态新增「重新解析线路」，强制刷新线路后自动重试

### 作者页
- 详情页作者名可点击，进入该作者的内容列表（按作者名搜索）

### 搜索
- 输入时展示历史/热门联想，点击直接搜索；无联想时提示回车搜索

### 线路状态
- 设置页新增线路状态：当前 activeBase、缓存条数、缓存时间
- 支持「重新解析」「清空缓存」；旧 parser 缓存自动升级到新发布页

### 线路重构
- 线路解析改为并行抓发布页/网关 + 并发探测，成功结果持久化 10 分钟
- 新增自定义线路优先级；网关随机内容地址自动发现
- 冷启动不再串行等待 homeway 超时

### 国内线路
- 新增发布页 breast.txapgzcyw.cc/ybml.html 与国内网关 mrdsv7.com
- 网关随机下发的 3 条内容地址改为「探测全部链接 + 内容校验」，不再依赖固定单词表
- 后缀兜底加入 txapgzcyw.cc / kgkwmqvvs.cc

### 网络
- 设置页新增「自定义线路」：可填入浏览器可访问的域名，优先于内置线路
- 解决国内网络下浏览器能开、应用内置域名超时的问题

### 图片与相关推荐
- ImageLoader 内存缓存键加入目标宽度，修复缩略图先加载后正文图模糊
- 相关推荐标签搜索无结果时回退首页同频道/同作者，保证详情底部有内容

### 内容发现
- 详情页底部新增「相关推荐」：按首个标签搜索，展示 4 条同类内容，可直接跳转

### 离线管理
- 设置页数据区列出已缓存图文（标题/体积），支持单条删除；保留一键清空

### 线路
- 内置网关更新为 mrdsy9/v5/v6/v4/mrdst1，canonical 不再混入 GATEWAYS
- 后缀兜底与 parser.json routes 更新为 baabfkmxe.cc / fybiksgop.cc / fhnyrdkb.cc
- isGateway 只认真正的网关，activeBase 不再可能钉在 canonical

### 视频流 P1
- 横屏视频手势层收窄到 42%，避免遮挡 16:9 控制条
- 恢复 onAnimationStart 预接力（只启动目标播放器，不改数据源）
- 播放页控制条 hitTest 改为 Block，避免点击透传关闭控制条

### 分发
- 移除 GitHub/GitLab 更新与发布依赖，改为手动频道分发；CHANNEL_UPDATE_URL 默认空，应用只提示手动更新
- 删除 GitHub 发布脚本与分发仓库 README，重写 docs/distribution.md - 2026-11-12

### 修复
- 恢复详情页视频与「全屏」入口（1.6.10 下载开关误伤）
- 收藏/取消收藏重新广播 `storeRev`
- 播放器退出使用硬竖屏 `PORTRAIT`，不再跟随传感器
- 视频底部信息层不再遮挡播放器控制条
- 详情请求禁用 HttpCache 回退，断网走本地离线图文
- 详情图片按请求后的 base 绝对化


## [1.6.9] - 2026-11-10

### 视频流
- 新增「视频」Tab：Swiper + LazyForEach + cachedCount(1)，相邻页预热、滑动预接力
- 全屏手势层修复上下滑不切页；横屏视频「全屏观看」进入横屏播放器

### 线路
- `parser.json` 新增 `routes` 段：homeway / canonical / suffixes 可远程更新
- 设置页线路备注改为「备用线路 N」，不再全部显示「备用线路 2」
- `module.json5` 声明 `orientation: auto_rotation`，横屏播放退出后恢复自动旋转
- canonical 优先（www.mrds66.com / mrds.com），支持「回家的路」发布页解析
- 4xx/5xx 立即失败、按错误码快切、请求预算上限

### 修复
- 设置页 `latency` 数组越界闪退修复

### 界面改版
- 首页 / 搜索 / 我的 三页重排：统一页边距与分节头，字号阶梯收敛（新增 `fsMicro` / `fsBodySm`，masthead 32 / stat 32 / sub 12）
- 我的页改为 PROFILE 版式：收藏 / 历史 / 设置入口与统计合并，底部保留 18+ 声明与版本行
- 封面与正文图按原始比例展示（`ImageFit.Contain` + 只锁宽度），不再出现上下黑边；加载失败显示「点击重试」
- 详情页图片点按反馈改用 `vibrator` 短振动（12 ms），`module.json5` 增加 `ohos.permission.VIBRATE`

### 站点自愈
- 新增 `parser.json` 远程解析规则 + `ParserConfig`（本地缓存、校验、失败回退）
- 设置页「更新解析规则」；`SiteService` 列表/详情/搜索规则改为可配置
- 新增 `SiteHealth` 站点健康检查与自动换线
- 新增 `tools/scrapling/regress.py` 与 `tests/parser_rules.test.mjs`

### 离线与弱网
- 新增 `OfflineService`：收藏时缓存详情 JSON + 图文，断网详情页回退离线内容
- **离线图片独立存储**：图片写入 `offline/<id>/img/`，加载时映射 `file://`，不再依赖共享缓存淘汰
- `ImageLoader.saveTo()/loadLocal()`；设置页「离线缓存管理」统计包含图片
- 离线缓存队列：持久化 `queue.json`、单 worker 串行、逐图进度、重启续跑
- 设置页进度条与「取消离线队列」
- 限制：HLS 视频不缓存

- 版本 1.6.9（versionCode 1000020）

## [1.6.8] - 2026-11-04

### 兼容与体验
- 废弃 API 迁移：页面内 `promptAction.*` 改为 `this.getUIContext().getPromptAction().*`，`getContext(this)` 改为 `getUIContext().getHostContext()`（Settings/List/Detail/Index/Player/Feedback）
- 详情正文图片：滚动到底自动追加下一批（仍保留手动「继续加载」），避免必须点按钮
- 列表分类：多个分类用 ` / ` 合并展示，不再只取最后一个 span
- 版本 1.6.8（versionCode 1000019）

## [1.6.7] - 2026-11-04

### P2 清理（第二批）
- HttpCache：读/写改为 fileIo 异步 API，避免主线程同步 I/O；仍保留临时文件 + rename 原子写
- 解析兜底：列表封面支持 `<img src>`；正文在 `articleBody` 缺失时回退 `class="post-content"`；详情图已支持 data-src/src
- 版本 1.6.7（versionCode 1000018）

## [1.6.6] - 2026-11-04

### P2 清理
- 列表：无 h2/日期的卡片用封面 alt 兜底标题，只要还有封面就保留（站点首页约 3/30 曾静默丢失）
- 正文：扩展 `isNoise()`，过滤「关键词：#…」「QQ群/群号」「扫码/点击加入」「商务合作」「防失联」
- 内容判定：404 模板虽含 post-card-container，但标题区命中 404/不存在且无 articleBody 时判负
- HttpCache：64 位双路 FNV 哈希降低碰撞；总量超过 80MB 自动清理
- 兜底后缀更新为当前 `ghvygkjn.cc` / `uufzubkdt.cc`
- 版本 1.6.6（versionCode 1000017）

## [1.6.5] - 2026-11-04

### P1 收尾
- 页面销毁保护：DetailPage / NetImage / PlayerPage / VideoPlayer 增加 disposed 检查，异步回调不再写已销毁组件
- 播放器退出清理：清除自动隐藏/OSD 定时器，重试链检查 disposed 后才重建；engine 加载完成时若页面已退出则立即 release
- 返回拦截：详情图集打开时按返回先关图集；播放器锁定态按返回先解锁
- HttpCache：改为临时文件 + rename 原子写，避免半写坏档
- 隐私：`backup_config.allowToBackupRestore` 改为 false，与「不上传、不备份」文案一致
- 版本 1.6.5（versionCode 1000016）

## [1.6.4] - 2026-11-04

### P1 修复（依据 docs/review 审查）
- 更新检查：解析并展示 `sha256`；下载地址仅允许 HTTPS 公网（拒绝 localhost/内网/明文）
- 网络：activeBase 不再锁定官方网关/镜像；新增 `SiteService.resetSession()`，切换线路时清空会话线路缓存
- 播放器：音频焦点按 `hintType` 处理 PAUSE/RESUME/DUCK/UNDUCK，打断结束后自动恢复
- 搜索：关键词小写化 + 去空格归一化；下一页优先读取站点 `class="next"` 链接
- 详情：解析全部 `div.dplayer[data-config]`（JSON.parse），支持 1–2 段视频切换；`VideoPlayer` 监听 url 变化重建
- 版本 1.6.4（versionCode 1000015）

## [1.6.3] - 2026-11-04

### P0 修复（依据 docs/review 审查）
- FeedList：reload 期间旧请求不再锁死 loading（token 化加载态，切频道/改词可自愈）
- ImageLoader：64MB 字节预算 + 36 条上限，淘汰时释放 PixelMap；并发下载限制 4；ImageSource 用后 release
- DetailPage：正文图片分批渲染（首批 8 张 + 「继续加载图片」），单图宽度 1080→720，避免一次性创建上百个 NetImage
- HiAppEvent：watcher 增加 `triggerCondition: { row: 1 }`，崩溃/卡顿回调真正生效
- 版本 1.6.3（versionCode 1000014）

## [1.6.2] - 2026-11-04

- 更新检查默认源切换到 GitHub Releases（lujih/mrds-harmony），保留 raw / jsDelivr / GitLab 回退
- 发布 v1.6.2 公开源码与安装包
- 版本 1.6.2（versionCode 1000013）

## [1.6.1] - 2026-11-04

### GitHub 发布与多源更新
- `SiteConfig.updateUrls()`：GitHub Release latest → raw → jsDelivr → GitLab 兜底，逐个尝试
- `UpdateService` 改为多源检查（短超时），任一成功即返回
- 新增 `scripts/publish_github.ps1`：写入仓库地址、构建、上传 HAP/version.json/download.html，并生成 `mrds-latest.hap`
- `dist/` 增加固定名 `mrds-latest.hap`，配合 `releases/latest/download/` 稳定链接
- 文档补充 GitHub 发布的前提、镜像与合规风险
- 版本 1.6.1（versionCode 1000012）

## [1.6.0] - 2026-11-03

### 分发与合规（P3）
- 新增「设置 → 隐私与合规」离线页（数据范围、权限、代理、第三方请求、内容声明、投诉、删除方式）
- 发布链路：`scripts/release.sh` + `scripts/gen_dist.mjs`，产出 HAP / version.json / download.html / SHA256SUMS
- `docs/distribution.md`：渠道选择、release 签名、更新通道、安装引导、合规清单与发布检查表
- 诊断新增冷启动耗时；版本 1.6.0（versionCode 1000011）
- 新增 `tests/release.test.mjs`：版本号、隐私路由、发布脚本与 dist 产物一致性

## [1.5.1] - 2026-11-03

### P2 收尾
- `SiteConfig`：域名/镜像/种子/网关/通配单词/图床 key-iv/更新地址集中管理，`Store`、`DomainResolver`、`ImageLoader` 统一引用
- `VideoPlayer`（详情页内嵌播放器）迁移到 `PlayerEngine`，与全屏播放器共用 `AvPlayerEngine`
- 新增 `UpdateService` + 设置页「检查更新」：读取 version.json 比较 versionCode，弹窗跳转下载
- 仓库新增 `version.json` 模板（部署后生效）
- 版本 1.5.1（versionCode 1000010）

## [1.5.0] - 2026-11-02

### 导航迁移
- 全面迁移到官方 UI Design Kit 的 `HdsNavigation` / `HdsNavDestination`，路由表 `router_map.json` + 全局 `Nav` 栈句柄
- 详情/设置/播放器/列表页改为 `NavDestination`，移除 `router.pushUrl/getParams/back`
- 底部导航避让手势条，修复首页内容与导航栏之间的黑条
- 版本 1.5.0（versionCode 1000009）

## [1.4.0] - 2026-11-02

### 架构收尾（P2）
- 新增 `DomainResolver`：3 条线路解析 + 30 分钟 TTL + 连续失败 3 次冷却 60 秒 + 单词×后缀兜底；`SiteService` 只负责请求编排
- 新增 `HttpCache`：按路径缓存页面（跨域名复用），支持 ETag / Last-Modified 条件 GET、列表 5 分钟 / 详情 30 分钟新鲜度、断网 24h 回退
- 新增 `PlayerEngine` 接口 + `AvPlayerEngine` 实现，`PlayerPage` 改为依赖引擎接口，为接入 mpv 留出替换点
- 设置页新增「清除页面缓存」，显示清理文件数与体积
- 应用版本 1.4.0（versionCode 1000008）

### 待办
- 内嵌播放器 `VideoPlayer` 仍直连 AVPlayer，后续统一到 PlayerEngine
- 应用内更新检查（UpdateService）与 SiteConfig 远程配置未实现

## [1.3.3] - 2026-10-30

### 工程化（P0）
- 初始化 Git 仓库，`.gitignore` 排除构建产物与本地签名配置；基线打 tag `v1.3.2`
- 签名配置从版本库剥离：仓库内只保留 `MrdsApp/build-profile.example.json5`，本地 `build-profile.json5` 不提交
- CI 入口 `scripts/ci.sh`：解析回归测试 → `devecocli check arkts` → `devecocli build`
- GitHub Actions 流水线：解析测试在托管 runner 跑；HarmonyOS 构建留自建 Windows runner 占位
- 解析回归测试：`tests/fixtures/` 5 份页面快照（首页/频道/搜索/详情/线路页），16 项断言，`npm test` 可跑
- 诊断能力：`Diag` 按错误码分类统计网络失败（重置/超时/其他）、解析空页、播放失败；`HiAppEvent` 监听崩溃/卡顿；设置页新增「诊断信息」
- 应用版本 1.3.3（versionCode 1000007）

### 修复
- 解析测试暴露图床域名轮换（`pic.sugfew.cn` → `pic.nihmcl.cn`），确认 AES-128-CBC 密钥未变，客户端无需改动

## [1.3.2] - 2026-10-29

- 解析官方入口的「3 条线路」中转页（Base64 脚本），动态提取 `lineAry` / `backupLine` 后缀
- 线路优先级：activeBase → 3 条动态线路 → 用户线路 → 固定种子 → 单词×后缀兜底
- 设置页「立即同步」优先使用动态 3 条线路

## [1.3.1] - 2026-10-29

- 网络层支持 HTTP 代理（`usingProxy`），设置页新增「网络代理」
- 强制 IPv4 解析，规避 IPv6 到 CloudFront 的握手失败
- 网络被拦截时快速失败并提示配置代理，不再无限加载

## [1.3.0] - 2026-10-29

- 全屏播放页：手势（双击 ±10s、横滑进度、竖滑亮度/音量、长按 2x）、倍速、画面适配、旋转、锁定
- 断点续播、HLS 失败自动重试、播放完成重播、常亮与音频焦点打断

## [1.2.1] - 2026-10-28

- 修复首页内容未铺到底：Tabs 只承载内容（barHeight=0），底部胶囊页签改为 Stack 叠加 + backdropBlur

## [1.2.0] - 2026-10-28

- 沉浸式布局：窗口全屏、透明系统栏、避让区动态计算
- 沉浸光感：应用级 UIMaterial 开关 + 弹窗/控件材质；底部悬浮胶囊页签

## [1.1.0] - 2026-10-27

- 升级 targetSdkVersion 26.0.0（API 26 / HarmonyOS 7.0）
- 域名轮换适配：网关跳转、内容页校验、种子与线路切换

## [1.0.0] - 2026-10-26

- 首个版本：首页/频道/搜索/详情/收藏/历史/设置
- 原生解析站点 HTML、图床 AES-128-CBC 解密、AVPlayer 播放 HLS