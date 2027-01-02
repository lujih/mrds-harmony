# MrdsApp 当前设计规范（ARENA v5 + 沉浸光感）

> 版本基线：v1.9.0（当前公开最新发行）/ HarmonyOS 7 / API 26.0.0。唯一视觉真源为源码 `common/Theme.ets`、`view/` 共享组件与当前页面。本文件是**设计规范/验收基线**：已经落地的见 README/CHANGELOG；使用“必须/应/验收”表述而尚未落地的内容属于 ROADMAP 待办，不应当作已实现证明。v1.8.x 的播放器/UI 版本记录与已撤回实验统一归档在 `docs/archive/`，不属当前实现。

## 1. 原则

- 夜间赛场：近黑底色、暖白文字、单一朱砂强调色；层级靠字重、留白与面色，不靠多色装饰。
- 原生能力优先：系统 SymbolGlyph、官方 HdsNavigation/HdsTabs、系统开关语义、原生播放能力；不套 WebView。
- 所有可交互区域必须可识别、可聚焦、可朗读；视觉尺寸可小于 48vp，但热区扩展至至少 48×48vp。
- 所有颜色/字号/圆角/间距由 `Theme.ets` 的语义令牌提供；组件不散落十六进制色值（历史硬编码债务见 `tools/lint_ui_baseline.json`，新增必须走令牌）。

## 2. 令牌（`common/Theme.ets`）

### 2.1 颜色 `C`

| 令牌 | 值 | 用途 |
| --- | --- | --- |
| `ground` | `#0A0A0C` | 页面底、窗口底色 |
| `surface` / `surfaceHigh` | `#141418` / 提亮变体 | 卡片、面板、占位 |
| `raised` | `#1C1C21` | 输入框、辅助按钮底 |
| `line` / `ruleSoft` | `#2A2A30` / 弱化线 | 装饰描边、分隔（不单独承担交互识别） |
| `lineStrong` | `#6B6B76` | 输入框/可选控件的交互边界，在 ground/surface/raised 上均 ≥3:1 |
| `paper` / `paperSoft` | `#F4F0E8` / `#E7E3DA` | 主文字 / 次级暖白 |
| `muted` / `faint` | `#A8A196` / `#958E84`（含相应 token 名） | 辅助 / 三级文字；`faint` 在所有承载面上 ≥4.5:1 |
| `flame` / `flameSoft` / `onFlame` | `#F4502F` / `#FF8A6E` / `#160B08` | 唯一强调色 / 浅强调 / 其上的墨色字 |
| `ok` / `warn` | `#57B98A` / `#E0A23F` | 真实健康状态 / 警示 |

`Light` 类提供沉浸光感专用 rgba 令牌：glass/glassStrong/glassInput/glassLine/glassLineStrong/specLine、pressed、hairline、okTint*、flameTint*、warnInk、cardShadow/flameShadow、chipBg、tabFloatClearance。环境光晕 `AmbientGlow` 用低不透明度暖色大圆 blur 推至屏外，底部渐隐回 ground；不拦截触摸。

### 2.2 字体与动效

- 字阶名沿用 `C.fs*`：Masthead 30 / Display 24 / Stat 23 / Hero 21 / Lg 20 / Lead 18 / Title 17 / Body 16 / BodySm·RowTitle 15 / Sub·Caption·Meta 13–14 / Kicker·Micro 12；`fsGhost` 58 仅用于纯装饰序号。行高由 `T.*Line` 提供（含行卡 `T.rowTitleLine` 22 / 详情图下主标题 `T.displayLine` 32 / 宽屏头条 `T.heroLineWide` 36）。平板宽屏（窗口 ≥1080vp）另启用 `C.fsMastheadWide` 38 / `C.fsHeroWide` 26 / `C.fsStatWide` 28 与 `T.mastheadTrackWide` −1.7；手机字阶不变。视频覆盖文字底衬/投影走 `Light.videoTextScrim` / `Light.videoTextShadowColor`，不写裸色值。
- 正文/说明/操作文字必须允许系统字号放大到至少 1.5–2×或完整跟随系统；**禁止对功能文字使用 `maxFontScale` 低倍封顶**（UI lint R7 阻断 <1.5）。固定高度行必须改为 `constraintSize({ minHeight })` 或保证可换行/两行 ellipsis。
- 动效：按压 120ms、退场 140ms、进场 200ms、页面切换 300ms（`C.durPress/fast` 等）；自绘动画统一使用 `common/Motion.ets` 的 `Motion.duration()`，系统减弱动效开启时返回 0；不使用无限循环装饰动画。
- 形状：卡片/浮层/缩略图/胶囊使用 `C.radius*`、`C.pill`；仅 0 与显式圆形几何可裸数字，历史债务由基线管理。

### 2.3 图标与材质

- 图标统一 `SymIcon`（`sys.symbol.*`），颜色/重量来自令牌；供应商自带媒体播放图标仅作为 vendor 内部资源，不扩散到主应用。
- 顶栏/底栏：滚动后才有 `backgroundBlurStyle`（静止透明时用 `BlurStyle.NONE` 或条件材质）；HdsTabs 悬浮栏采用官方 `barOverlap(true)+barFloatingStyle`：栏高 56vp，底边距取底部避让高度（导航指示条/三键导航栏），材质用官方推荐的 `ADAPTIVE` 类型 + `ADAPTIVE` 等级，宽度与左右边距交给 HDS 断点默认值。低端设备按 `immersiveLevel()` 降级为纯色/半透明面。
- 系统栏：EntryAbility 设定透明栏与全屏沉浸；所有页面用 `topAvoid/bottomAvoid/leftAvoid/rightAvoid` 做安全区 padding。**页面不得擅自关闭全局沉浸**；播放器的临时横屏/系统栏变化由宿主恢复基线。

## 3. 页面与组件（当前）

- **底栏 / 侧栏**：五个 HdsTabs（首页/频道/视频/搜索/我的）。窄屏跟随底部悬浮光感栏；窗口宽 ≥1080vp 时同一 `HdsTabs` 实例切换为左侧 96vp 纵向页签栏（`.vertical(true)` + `barPosition(Start)` + `C.ground` 底 + 系统高亮胶囊），**不再用 if/else 换页签子树**（跨断点只改属性，避免销毁 TabContent 丢失滚动位置/搜索词/短视频索引）。选中项用朱砂色 + 语义 selected 状态；API 23+ 保留悬浮材质，API 20–22 走不调用 `barFloatingStyle` 的基础栏分支。
- **首页/频道/搜索**：统一 `FeedList`（LazyForEach + 跨页 id 去重 + 请求代次）；首条在非搜索模式为头条卡，其余行卡；空/错/加载三态均保留安全区。响应式断点由**窗口宽度**决定（Index 根列发布 `AppStorage.wideLayout` / `windowWidthVp`）：compact <720vp 内容即视口；medium 720–1079vp 浏览类内容宽 800vp 居中；wide ≥1080vp 浏览类放宽到 1040vp（扣除 96vp 侧栏后的内容区居中），横向头条卡（6/11 封面 + 5/11 文字，340 高）、行卡 84 缩略图/17 标题、频道 4 列、搜索推荐双列、我的双栏。阅读/设置/详情/列表页用 `Layout.readSidePad` 固定 800vp 行宽。页面只把实际内容区宽度用于居中（`Layout.browseSidePad / browseWidth / heroHeightFor`），不再按内容区宽度自判 wide。
- **我的**：MineTab 三枚事实数字用独立 `MineFactCell`（`@Prop count`）渲染，收藏/历史/稍后再看增删后随 Store 版本通知即时刷新；线路 pill 只显示“已配置线路/未配置线路”等真实信息，不伪造“线路正常”。设置入口唯一。
- **短视频流（中间「视频」页签，v1.9.0 新增）**：`ShortVideoTab` 竖向 `Swiper` + `LazyForEach` + `cachedCount(1)`，`onAnimationStart` 按 targetIndex 驱动 `ShortVideoCard` 的独立 XComponent/PlayerEngine：缓存卡静默 prepare，仅当前项播放并循环；卡片按片源比例自算播放面（`setScaleByIndex(0)`，避开 FIT_CROP 方形裁切缺陷），**不设上下渐变黑幕**，横屏留白用虚化封面。平板上（内容区 ≥720vp）舞台收进 600vp 居中竖列、两侧留黑；侧栏模式无底部悬浮栏，操作栏底部只留 `bottomAvoid + 24vp`。画面文字用 90% 黑投影（`Light.videoTextShadowColor`），加载/缓冲提示与播放器重播标签加深色文字底衬（`Light.videoTextScrim`）。单击暂停、双击收藏+爱心、顶部静音、右侧收藏/评论/复制/详情；操作按钮 `HitTestMode.Block` 防点击穿透到手势层。评论是 `bindSheet` 约 70% 高度、透明遮罩、列表 + 固定输入栏；横屏片源在弹层打开时上移到状态栏下方（`stageTopInset()` 避让 `topAvoid`），竖屏保持 cover，上方约 30% 继续显示并播放。前台状态经 AppStorage `mainTabIndex`/`mainNavBarVisible` 下发。详见 [docs/SHORT-VIDEO-FLOW.md](docs/SHORT-VIDEO-FLOW.md)。
- **详情**：`HdsNavDestination` 隐藏系统标题栏 + 自绘安全区顶栏（滚动阈值后显示模糊底）；滚动区顶部恒留顶栏高度（56vp + 状态栏），静止时封面/正文全部位于顶栏之下。封面为左右 20vp 页边距内的 4:3 圆角版画（16 圆角、1vp `C.line` 描边），图下依次是标题（`C.fsDisplay` 24/800、`T.displayLine` 32、最多 3 行）、元信息（13sp `C.muted`）、播放入口、视频选集与缓存按钮；正文图文（图片预算分批加载）、图集、相关推荐、评论随后。加载/错误/正文共用 `readSidePad` 800vp 行宽与顶部安全区，错误态可重试/浏览器打开。正文段落保留 `<a href>` 内链分段，站内 `/archives/` 继续以详情页压栈，站外 http(s) 交系统浏览器。一条内容含多个视频时用「视频 1/2…」切换播放、断点键和离线缓存；离线目录按 `内容 id`（视频 1）与 `内容 id-vN`（视频 2 起）隔离。**不内联视频**。取消收藏不删除离线缓存文件；离线由独立动作与设置页管理。评论失败保留草稿，加载用请求代次隔离。
- **播放器页（自研 AVPlayer + XComponent）**：`PlayerPage` 直接持有 `PlayerEngine`（AVPlayer）与 `XComponentType.SURFACE`，不再使用 vendored UIVideo。视觉延续夜间赛场：黑色画布、局部轻渐变、暖白细图标、中央暂停玻璃圆与朱砂播放键、自绘三轨进度条和朱砂高亮倍速胶囊；倍速/画面比例使用系统 `bindSheet`，竖屏底部 `FIT_CONTENT`、横屏宽度 >600vp 用右侧 `SheetType.SIDE` 单列，透明遮罩不压暗画面。当前提供播放/暂停/重播、缓冲、点击拖动与预览气泡、自动隐藏、单击显隐、双击两侧 ±10s/中央切换、横滑 seek、左侧窗口亮度/右侧应用内音量、0.5×–3.0× 倍速、适应/铺满/拉伸、锁定、横竖屏/返回优先级、安全区、错误卡与重试、音频焦点、毫秒续播。**不宣称**画中画、后台/锁屏播放、AVSession 播控中心、字幕/音轨切换。历史版本记录见 [docs/archive/releases/](docs/archive/releases/)。
- **音量/亮度现行口径（v1.8.4 起保留）**：右侧手势与底部静音只调应用内 `AVPlayer.setVolume()` `[0,1]`，跟手仅更新本地状态、手势结束一次提交；系统媒体音量只由用户亲自打开 `AVVolumePanel` 调整，应用不程序化驱动系统档位。亮度 HUD/手势起点读取 `display.getBrightnessInfo().brightnessPosition` 实际值，窗口接管后只展示实际读数、不回写请求目标；挂载常亮、退页恢复系统亮度 `-1`。v1.8.2 的系统音量整数方案与 v1.8.3 复合音量实验均已撤回，仅作历史归档。
- **设置**：当前用 `GlassPanel` 玻璃分组卡；每行固定“标题+副标+动作/值”，分隔线统一由行前内缩语义绘制，不允许 `width('100%')+margin` 溢出；已移除无功能的自动播放开关。代理/线路/缓存/诊断状态来自真实 Store/服务结果，不能静默假成功；更进一步的 `SettingsRow/ToggleRow` 组件化与系统开关语义属于 ROADMAP。
- **关于 / 隐私**：独立页面，版本/构建号读取 bundleManager；隐私章节索引随手动滚动更新（阈值相对顶栏下沿），权限披露与 module.json5 一致。

## 4. 状态与异步约定

- 页面/ViewModel 只消费 Repository 或返回 Result 的服务接口；异步请求带 generation/requestId，过期响应丢弃；页面销毁后不再改状态/弹 Toast。
- 所有持久化经 Store 串行写队列；收藏/历史/搜索/离线状态变更即时通知 UI，磁盘失败要可见可重试。
- 图片：NetImage 响应 src 变化、组件复用（`@Reusable`）与回收，旧异步结果不能覆盖新图；共享 PixelMap 不在可见期被强制 release。
- 组件复用必须实现 `aboutToReuse` 并重置旧实例状态；`@Builder` 多参数按值不会驱动动态刷新，动态数据改用 `@Component + @Prop` 或单对象引用参数。
- V1 与 V2 状态管理不混用；同一组件内只选一套装饰器；跨代通信通过显式回调/共享 Controller，不依赖进程全局单例。
- 站点页面请求统一走 `HttpClient`：CloudFront 边缘可能返回 403 + JS 工作量证明页（要求浏览器算出 nonce 写入 `mdv` Cookie 后重载），客户端须识别该挑战、在本地计算 SHA-256 前缀、按 origin 缓存 Cookie 并自动重试；线路发现用的 `fetchPageQuick` 必须带总预算，避免单次假快速探测拖成十几秒。

## 5. 可访问与多设备验收

| 维度 | 要求 |
| --- | --- |
| 控件语义 | 按钮/开关/选中/展开/禁用使用系统 Button/Toggle 或对应 accessibilityRole/State；装饰图标不朗读 |
| 触控 | 主要操作热区 ≥48×48vp；返回/更多/续播关闭/播放/搜索清空/频道芯片均覆盖 |
| 字号 | 系统字号 1.3×/1.6×/2.0× 下标题/副标/操作/说明可读；装饰 masthead 例外集中管理 |
| 响应式 | 320vp 小屏、常见手机横竖、≥720vp 平板、分屏/折叠开合；窗口尺寸/避让变化实时更新；平板最长阅读宽约 680vp |
| 播放器窗口 | 竖/横/退全屏/返回后应用仍全局沉浸；来电/其他媒体抢占暂停；退后台无残留音频 |

## 6. 不包含/已归档

旧版 v4/v5 实验中的 `IjkVideo/IjkPlayerController`、`AvPlayerController/NativeVideo`、`AvSessionPlayerService`、`PlayerControlAutoHide/PlayerGestureLayer/PlayerHud`、`VideoTab`、`AuthorPage`、本地视频下载 UI、旧 `PlayerEngine/mpv` 研究均为历史归档，不属当前实现；历史截图/打磨日志只作追溯，不作为当前验收证据。
