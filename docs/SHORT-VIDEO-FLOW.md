# 短视频流（竖向全屏短视频流）

> v1.9.0 新增（基于 v1.8.9 分支开发并合入 v1.8.11 之后的 main）。新增在底栏中间的「视频」页签，不改变既有详情/播放器行为。

## 1. 入口与导航

- `HdsTabs` 五个页签：首页 / 频道 / **视频** / 搜索 / 我的，视频位于中间（索引 2，`tabBarStyle('视频', play_round_rectangle_fill)`）。
- `Index` 在 `AppStorage` 写入 `mainTabIndex`（当前主 Tab）与 `mainNavBarVisible`（HdsNavigation 根内容是否可见，`onNavBarStateChange` 同步）；`ShortVideoTab` 以 `@StorageProp` 监听，`isActive() = mainTabIndex === 2 && mainNavBarVisible`。切走 Tab 或进入详情等上层路由时卡片暂停；返回后自动恢复播放。
- HomeTab 搜索入口改为 `switchTo(3)` 以匹配新的页签索引；其他既有跳转不变。

## 2. 数据加载（`view/ShortVideoTab.ets`）

- 候选来源：`FeedService.loadHome(page)` 分页 → 按 id 去重进入候选队列；逐条调用 `SiteService.loadVideoUrls(candidate.url)`（轻量请求详情并只解析视频地址，不解析整篇正文；HLS 地址带时效签名）。
- 无视频的帖子跳过，单页连续扫描上限 `SHORT_VIDEO_SCAN_CAP = 24`；有视频的构造 `ShortVideoItem`（`Models.ets`）追加进 `ShortVideoSource`（`IDataSource` + `LazyForEach`）。
- 缓冲预取：`SHORT_VIDEO_AHEAD = 3`，当前项之后至少 3 条可播；候选低位时提前加载下一页。加载失败保留进度并给出“重试”（首屏错误卡 / 顶部“下一条加载失败 · 点击重试”胶囊）。
- `pump()` 以 generation 防竞态；`!isActive()` 时立即停止补货。

## 3. 播放与预加载（`view/ShortVideoCard.ets` + `player/PlayerEngine.ets`）

- 竖向 `Swiper`：`.vertical(true)` + `LazyForEach` + `.cachedCount(1)`；`.onAnimationStart` 在动效开始即按 `targetIndex` 调用 `applySwiperIndex`（`.onChange` 兜底）。
- 每张卡片独立 `XComponent(SURFACE)` + 独立 `PlayerEngine`：`aboutToAppear` 时 `setLoop(true)`、`setVolume(muted?0:1)`、`start(videoUrl, 0, '', false)` 静默预加载（`PlayerEngine.start` 新增可选 `autoPlay: boolean = true`，PlayerPage 旧调用不变；prepared 后无意图播放则停在 PAUSED）。
- `shouldPlay()` = `index === curIndex && active && !privacyMask && !userPaused && phase !== ERROR`；`applyPlaybackState()` 只在应当播放时 `play()`，其余（离开当前项 / 切 Tab / 进详情 / 后台隐私遮罩 / 用户暂停）一律 `pause()`。相邻缓存卡只 prepared 不播放。
- 循环：`PlayerEngine.setLoop/setLoop` 在 prepared 后应用 `p.loop`。

## 4. 画面适配

- HarmonyOS 7 真机上 AVPlayer `VIDEO_SCALE_TYPE_FIT_CROP` 对竖屏 surface 上的横屏片源会裁成方形；因此引擎固定 `setScaleByIndex(0)`（SCALED_ASPECT），播放面尺寸由卡片自算（`stageWidth()/stageHeight()`，根据 AVPlayer 上报的片源宽高）：
  - 横屏片源：宽度撑满卡片、按比例算高，上下区域用同封面 `NetImage(blur 28, dim 0.7)` 作虚化背景。非弹层时整帧上移到操作栏上方——底边对齐到「底部信息/操作栏顶沿上方 `STAGE_OVERLAY_GAP = 12vp`」，顶边不高于「标题区底沿（`topInset() + TOP_BAR_BLOCK(40vp)`）」，接近方形的横屏片源再按 `landscapeStageMaxHeight()` 等比缩小；底部操作栏高度由 `onAreaChange` 实测（未量到前用默认字号兜底 `BOTTOM_ROW_FALLBACK_H = 258vp`），因此头像/收藏/评论/复制链接不会压到视频画面，字号放大时也能正确避让。暂停播放键、加载/缓冲提示通过 `stateOffsetY()` 跟随片上中心，不落在虚化底上。评论弹层打开时改为按可用高度等比缩小并水平居中，保证整帧不被弹层或状态栏遮挡。
  - 竖屏/方形片源：按 cover 放大（`max(cardW/vw, cardH/vh)`），超出卡片部分由根 `Stack.clip(true)` 裁剪。
  - 比例未知时按整张卡片创建 surface，保证缓存卡先建立 surface 完成 prepare。
- **无上下黑幕**：不再渲染任何渐变遮罩（旧 `scrims()` 已删除）。画面文字用 90% 黑投影（`Light.videoTextShadowColor`，radius 8）加右侧按钮玻璃圆底保证可读；加载/缓冲态（「正在准备视频… / 缓冲中…」）另加 `Light.videoTextScrim`（黑 70%）圆角底衬（`C.radiusXL`），纯缓冲转圈加 52vp 圆形深色底；播放器重播标签同样用该底衬。封面虚化背景仅用于横屏片源留白，不是黑色渐层。
- **平板舞台**：`ShortVideoTab` 在内容区宽度 ≥720vp 时把竖向 Swiper 收进 `Layout.shortVideoWidth`（600vp）居中竖列，两侧留黑，不再把 9:16 内容裁成满屏；手机仍 100% 满屏。`ShortVideoCard` 首帧尺寸按窗口口径（`windowWidthVp`、`wideLayout`、扣除 96vp 侧栏）播种并封顶 600vp，避免首帧按整屏宽建立 surface。侧栏模式无底部悬浮栏，操作栏底部 = `bottomAvoid + Layout.railBottomClearance(24vp)`（手机为 `bottomAvoid + 56 + 14`）。

## 5. 交互

- 手势层（卡片内、控件之下）：单击暂停/继续（300ms 防抖）；双击在点击位置播放爱心爆闪动画并收藏（已收藏则只动画 + 触感）。
- 右侧操作列：作者首字头像（进详情）、收藏、评论、复制链接；顶部右侧静音钮（跨卡片共享 `muted`，`@Prop` 下发到卡片引擎音量）。
- **操作按钮命中**：静音、头像、查看详情、收藏、评论、复制链接均加 `hitTestBehavior(HitTestMode.Block)`——按钮自己消费点击，不穿透到底层手势层，避免点击按钮时误触发暂停。
- **收藏态刷新**：`@Builder favButton()` 无值参、内联读取 `@State isFav`（值参 `@Builder` 不会随状态刷新，是“收藏后心不变红”的根因）；收藏成功 `isFav = added` 后切换 `sys.symbol.heart_fill` + `C.flame` 并显示“已收藏”，同时 `Store.toggleFavorite` 持久化并 Toast。
- 底部信息：`@作者`、标题（2 行）、分类·日期、`FLOW xx / yy`、进度条与“查看详情”。手势提示随状态切换：播放中“轻点暂停 · 双击收藏”，暂停后“轻点继续 · 双击收藏”；“查看详情”触控热区高度固定 `DETAIL_TOUCH_HEIGHT = 48vp` 并带朗读语义。

## 6. 评论弹层（半屏）

- `bindSheet`：`height = commentsSheetHeight()`（卡片高度 × 0.70，vp；上方保留约 30% 画面）、`maskColor: Color.Transparent`（不压暗视频）、`dragBar: true`、`showClose: false`、背景 `0xFF0A0A0C`。
- 结构：标题行（加载时“评论”，完成后“N 条评论” + 视频标题 + 关闭钮）→ 评论列表（`List` + `LazyForEach` + `CommentRow`，加载/空/错/重试四态）→ **底部固定输入栏**（`TextInput` + 发送；提交成功清空草稿，失败保留；发送中禁用并显示“发送中”）。评论加载用请求代次防竞态，提交走 `CommentService.post` 后重新拉取。
- 打开弹层时隐藏卡片顶部/底部覆盖层（标题、静音、作者信息、操作栏），避免压住上方视频；横屏片源在弹层打开时由 `stageTopInset()`（`topAvoid + 10vp`）把顶沿让到状态栏下方，再按 `sheetStageMaxHeight()`（弹层顶沿 − 顶部安全区 − 12vp 间距）等比缩小并水平居中，整帧完整显示在状态栏与弹层之间；竖屏片源保持 cover，上方自然露出画面。
- 视频播放不受 `sheetOpen` 影响（`shouldPlay()` 不包含该条件），打开评论时继续播放；弹层关闭后覆盖层与视频位置恢复。

## 7. 构建/检查

- `devecocli check arkts`：0 error（仅既有权限/API 版本 warning，新增仅 `VIBRATE` 权限静态提示，权限已在 `module.json5` 声明）。
- `devecocli build`：BUILD SUCCESSFUL（产物 `MrdsApp/entry/build/default/outputs/default/entry-default-signed.hap`）。
- `node tools/lint_ui.mjs`：PASS（新增违规 0）。
- `node tests/source_contracts.test.mjs`：PASS（11 条短视频流契约：中间入口/AppStorage、Swiper 索引与补货、静默预加载/循环/自适应面、无黑幕 + Block 命中、评论弹层与状态栏避让、横屏避让操作栏与状态提示跟随、手势提示与详情热区、收藏变色、PlayerEngine 扩展、SiteService.loadVideoUrls、错误态中文提示与重试）。

## 8. 真机验证（HUAWEI Mate 60 Pro / HarmonyOS 7.0.0.130）

截图均在 `MrdsApp/screenshots/shortvideo/`（gitignored，仅本机证据）：

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 中间“视频”页签入口，5 页签 | PASS | `round2.png`、`round20_feed.png` |
| 首屏竖向流、横屏片源完整显示 + 虚化封面、操作栏和信息栏（早先垂直居中版本） | PASS | `round20_feed.png` |
| 去掉上下黑幕（无渐变遮罩） | PASS | `round20_feed.png`（与旧 `round12_play.png` 对比） |
| 相邻卡片静默预加载、仅当前项播放 | PASS | 日志 `prepared` 两路、只有卡 0 `state=playing` |
| 竖滑换片、横竖片源自适应、循环与预取续页 | PASS | `round13_swipe.png`、`round15_swipe_preloaded.png`、`round9_adaptive.png` |
| 单击暂停/继续 | PASS | `round16_paused.png`；日志 `state=paused` → `state=playing` |
| 收藏后心变红 + “已收藏” + Toast | PASS | `round21_fav.png`、`round31_fav.png` |
| 评论弹层约 70% 高、上方视频可见、底部输入栏固定 | PASS | `round26_comments.png`、`round28_comments.png` |
| 评论弹层打开时横屏片源避让状态栏且整帧可见 | PASS | `r52_comments.png`：状态栏在虚化底上，视频完整落在状态栏下方与弹层上方之间、水平居中；`r52_comments_b.png` 视频区平均差 25.31 证明持续播放；`r52_closed.png` 关闭后恢复满宽 |
| 评论打开期间视频继续播放 | PASS | `round28_comments.png` 与 `round28_comments_b.png` 上方画面变化（平均差 18.41），日志无 `state=paused` |
| 关闭弹层后恢复覆盖层；点画面仍可暂停/继续 | PASS | 09:12:21 `paused` → 09:12:27 `playing` |
| 静音按钮只切 volume 不触发暂停 | PASS | 日志 `volume=0.000` → `volume=1.000`，无 `paused` |
| 切换 Tab 暂停/恢复（AppStorage `mainTabIndex`） | PASS | 日志 09:15:22 `paused` → 09:15:24 `playing` |
| 进入详情页 → 返回后恢复播放（`mainNavBarVisible`） | PASS | `round32_detail.png`、`round33_back.png`/`round37_back_fav.png`；日志 09:15:37 `paused` → 09:15:44 `playing` |
| 收藏状态跨 Tab / 详情返回保持 | PASS | 截图采样 `s1_fav`0.499 → `s2_tab`0.499 → `s3_detail`0.581 → `s4_back`0.499（红色占比） |
| 双击收藏并播放爱心动画 | PASS | `double_tap_anim.jpeg`（大爱心 + 收藏钮变红“已收藏”） |
| 评论发送、后台隐私遮罩、连续滑动多页与预加载时延 ≤230ms | 未在最新构建复测 | 逻辑已实现并编译通过；未向站点提交真实评论 |

> 设备为多工作区共享（`192.168.3.198:39477`），另一 worktree 会反复卸载安装 1.8.11，导致部分验证在旧/新构建间切换；`devecocli run` 偶发 `FAIL_CRASH` 是拉到了 2026-12-22 的旧 appfreeze 日志误报，真实判断看前台 App 与截图/`hilog`。

## 8.1 模拟器验证（Mate 60 Pro 模拟器 / `127.0.0.1:5557` / API 26 / 1260×2720）

截图均在 `MrdsApp/screenshots/emulator/`（gitignored，仅本机证据）。分两阶段：

**阶段一：线路超时期间的加载态/错误态 UX**（`hilog` 为 `code=2300028 Operation timeout`）

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 首启年龄门 → 首页 → 中间「视频」页签进入加载态 | PASS | `e01_launch.png`、`e02_home.png`、`e08_loading.png`（「短视频 / 正在准备短视频… / 正在选择可用线路并解析视频，网络较慢时请稍候 / SHORT VIDEO」） |
| 线路超时后进入友好错误态：图标徽标 + 中文提示 + 错误详情 + 线路建议 + 48vp 重试按钮 | PASS | `e09_error.png`（「网络连接超时，请检查网络后重试」+「错误详情：Operation timeout」） |
| 点击「重新加载」回到加载态，超时后再次进入错误态（重试可循环） | PASS | `e10_retry_loading.png`、`e12_retry_error.png`；`hilog` 再次出现 `route fail` |

**阶段二：线路修复后（main `2920ee0` 签名远程线路配置）完整走查**——模拟器已可正常加载站点内容，播放链路与布局改动均在此实测：

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 首屏加载并自动播放（16:9 横屏 1280×720） | PASS | `f02_feed.png`；`hilog` `prepared duration=302037 size=1280x720`、`state=playing` |
| 单击暂停/继续，暂停播放键落在画面中心 | PASS | `f03_paused.png`、`g04_paused.png`；`hilog` `state=paused` → `state=playing` |
| 暂停后底部提示切换为「轻点继续 · 双击收藏」 | PASS | `h02_paused.png` |
| 双击收藏：心形变红「已收藏」+ 爱心 + Toast | PASS | `f04_doubletap.png`、`f04_doubletap_b.png` |
| 评论弹层（16:9 与 4:3 片源）：整帧缩小居中落在状态栏与弹层之间、底部输入栏固定 | PASS | `f05_comments.png`、`g06_comments43.png`；两帧上方视频区变化证明持续播放 |
| 静音按钮只切音量不暂停，静音跨片保持 | PASS | `f07_muted.png`；`hilog` `volume=0.000` 无 `paused` |
| 竖滑换片（4:3 `1440x1080`、竖屏 `720x1280`）、预加载、`FLOW xx / yy` 更新 | PASS | `f08_swiped.png`、`f14_portrait.png`；`hilog` 多路 `prepared`，滑后 `paused` → `playing` |
| 连续滑动多页（滑至 `FLOW 04 / 07`） | PASS | `k_swipe1..3.png` |
| 复制链接：Toast「链接已复制」+ 剪贴板变更 | PASS | `f12_copied.png`；`hilog` `PBS OnPasteboardChangedStub` |
| 进入详情暂停、返回恢复播放 | PASS | `f10_detail.png`、`f11_back.png`；`hilog` `state=paused` → `state=playing` |
| 切换 Tab 暂停/恢复（首页 ↔ 视频） | PASS | `f13_home.png`；`hilog` `state=paused` → `state=playing` |
| **横屏避让右侧操作栏（新）**：16:9 与 4:3 片源整帧上移，操作栏落在画面下方虚化区 | PASS | `g03_feed.png`（16:9）、`g05_swiped43.png`（4:3）；布局树：4:3 视频 `XComponent y=[580..1523]`，操作栏顶沿 `y=1562`，间距 39px = 12vp，头像/收藏/评论/复制零重叠 |
| **横屏评论弹层（4:3，新）**：按可用高度等比缩小、水平居中、整帧在弹层上方 | PASS | `g06_comments43.png`、`g06_comments43_b.png` |
| **「查看详情」48vp 热区（新）**：布局树 `Row [65,2246][222,2402]` 高 156px = 48vp，点击进入详情 | PASS | `tmp/layout3.json`、`h03_detail.png`、`h04_back.png` |
| 评论发送、后台隐私遮罩、预加载时延 ≤230ms | 未在本轮复测 | 未向站点提交真实评论；时延需真机连续采样 |

## 9. 已知限制

- 横屏片源在竖屏卡片里按 16:9 完整显示（上下为虚化封面，不是视频铺满）；这是为了避开 HarmonyOS 7 的 `FIT_CROP` 方形裁切缺陷。
- 短视频流每次从视频开头播放并循环，不接续详情页播放进度；不涉及离线缓存/下载。
- `PlayerEngine.setScaleByIndex(0)` + 自算播放面是当前设备实测方案；其他比例片源的极端宽高比可能仍有 1–2vp 取整误差。
- 真机 UI 自动化受设备并行占用干扰较大，部分交互项待独立设备复测。
- 横屏片源（非弹层）不再垂直居中，而是整体上移到操作栏上方并保留顶部标题区；竖屏片源仍按 cover 铺满卡片——手机满屏，平板（内容区 ≥720vp）居中 600vp 舞台、两侧留黑。

## 10. 关键文件

- `MrdsApp/entry/src/main/ets/view/ShortVideoTab.ets`（页签容器、数据泵、Swiper）
- `MrdsApp/entry/src/main/ets/view/ShortVideoCard.ets`（单卡：播放、画面、手势、评论弹层、收藏）
- `MrdsApp/entry/src/main/ets/player/PlayerEngine.ets`（`start(..., autoPlay)`、`setLoop`）
- `MrdsApp/entry/src/main/ets/service/SiteService.ets`（`loadVideoUrls`）
- `MrdsApp/entry/src/main/ets/model/Models.ets`（`ShortVideoItem`）
- `MrdsApp/entry/src/main/ets/pages/Index.ets`（中间页签、AppStorage 状态）
- `tests/source_contracts.test.mjs`（短视频流契约）
