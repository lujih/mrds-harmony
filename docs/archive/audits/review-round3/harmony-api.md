# 第三轮官方口径审查：方向 / 手势 / 短视频预接力 / 离线视频 / 画中画 / routes

- 项目：MrdsApp（`E:\workspace\mrds`），API 26（compatible 23），任务口径版本 **1.6.9**
- 审查时间：2026-11-10
- 审查人：harmony-docs3（Team / task-8）
- 取证方式：`devecocli docs search … / docs read <documentId>`（本地 HarmonyOS 知识库，docs 1.3.12 可升级；本次使用 1.3.10 基线 + 检索结果）。**每条结论均附 documentId**，正文给出文档原文摘录。
- 范围：只读源码，不改 App 源码；只写本文件。**未执行任何 git 提交**。
- 工作区状态说明：当前工作区有另一会话未提交的 UI/主题/SiteService 改动（`git status` 显示 20+ 文件 M），下文引用的是**工作区当前内容**，行号按工作区实测。

---

## 0. 结论摘要

| 级别 | 数量 | 说明 |
|---|---|---|
| **P0** | **2** | 均属「离线视频开工阻断项」：按当前设想实现会直接失败，官方口径明确给了另一条路 |
| **P1** | **9** | 本轮 P1 改动（方向/手势/预接力）与官方推荐写法偏离，含 2 处语义用反（触控）与 1 处前后台硬约束 |
| **P2** | **8** | 健壮性/合规展示/版本漂移/文档依据缺失 |

一句话结论：

1. **方向**：`module.json5` 用 `auto_rotation` 不在官方推荐清单内（官方对可旋转应用推荐 `auto_rotation_restricted`，竖屏应用推荐 `portrait`）；进入横屏用 `USER_ROTATION_LANDSCAPE` 是对的，但**退出/切回竖屏用 `AUTO_ROTATION` 不符合官方"退出时恢复为竖屏"的要求**。
2. **短视频预接力**：结构（Swiper + LazyForEach + cachedCount + 每页独立 AVPlayer + onAnimationStart 起播）与官方方案一致，但 **缺 `curve(Curve.Ease)` + `duration(300)`**（官方明确"不要使用默认弹簧曲线"），且**在 onAnimationStart 里操作数据源**（官方："不建议在组件动画过程中对数据源进行操作"）。
3. **手势**：透明手势层用默认 `hitTestBehavior` 会**阻塞下层 Swiper**（官方语义：Default 阻塞兄弟节点，只有 Transparent 才放行下层）；`BLOCK_DESCENDANTS` 的语义被理解反了（它让**自身和全部后代**都不响应触摸）；控制条上的 `Transparent` 会把点击**同时透传给下层手势层**（该层有 `onClick→toggleCtrl`），点任意控件会顺手关掉控制条。
4. **离线视频**：官方 AVPlayer 的 `url` 支持路径枚举里**没有 `file://`**，本地播放必须是 `fdSrc` 或 `fd://`；本地 m3u8 也走 `fd://…` + `setMimeType(APPLICATION_M3U8)`，且官方场景是"本地 m3u8 → 在线分片"。后台下载官方要求"**使用系统服务，不要申请长时任务**"，API 26 已提供 **AVDownloaderManager** 专门做流媒体离线下载。
5. **画中画**：官方只支持 `XComponent(SURFACE)`（已满足），但 Navigation 必须设 `id` 并传给 `PiPConfiguration.navigationId`（当前根导航 `HdsNavigation` 没设 id）；且画中画的后台/音频必须与 AVSession + 长时任务一起设计。
6. **routes 远程配置**：官方文档中**不存在**针对"运行时下发解析/路由配置"的通用安全约束（检索无结果）；能引用的只有"安装包完整性由签名保证（不含运行时下发配置）""网络请求需声明 INTERNET""存储生命周期规范"三条间接依据。据此**不下结论**，只给依据与自保建议。

---

## 1. P0（离线视频开工阻断项，必须先定方案再写代码）

### P0-1 本地视频不能走 `file://`，必须 `fdSrc` / `fd://`（否则离线视频做不出来）

**位置**
- `MrdsApp/entry/src/main/ets/service/OfflineService.ets:286`：`const local: string = 'file://' + images[i].file;`（图片改写为 file://）
- `MrdsApp/entry/src/main/ets/service/OfflineService.ets:272-300`：`load()` 只处理图片映射，**没有任何视频落盘**
- `MrdsApp/entry/src/main/ets/media/PlayerEngine.ets:98`：`p.url = url;`（唯一加载入口，URL 原样透传给 AVPlayer）
- `MrdsApp/entry/src/main/ets/pages/DetailPage.ets:286`：离线态文案「图片来自本地缓存，**视频不可播放**」
- `MrdsApp/entry/src/main/ets/pages/DetailPage.ets:292`：`if (this.detail.videoUrl.length > 0 && !this.offline)`（离线时直接不渲染播放器）

**现象**：离线能力目前只覆盖图片；若离线视频沿用「`file://` + 本地 m3u8」的直觉方案，播放器会初始化失败。

**官方要求**
- `harmonyos-references/…/媒体/Media_Kit（媒体服务）/ArkTS_API/@ohos.multimedia.media_(媒体服务)/Interface_(AVPlayer)/Interface_(AVPlayer)`
  - `url` 字段原文：「媒体URL，只允许在 **idle** 状态下设置。**支持的视频格式：mp4、mpeg-ts、mkv**。**支持路径示例**：1. fd类型播放：`fd://xx`。2. http网络播放：`http://xx`。3. https网络播放：`https://xx`。4. HLS网络播放路径：`http://xx` 或者 `https://xx`。」
  - 即：**枚举里没有 `file://`**；本地文件只能 `fd://` 或 `fdSrc`。
- `guides/harmonyos-guides/指南/媒体/Media_Kit（媒体服务）/媒体开发指导(ArkTS)/播放/使用AVPlayer设置播放URL(ArkTS)/使用AVPlayer设置播放URL(ArkTS)`
  - 「本地raw文件播放场景下设置URL · 情况一：应用沙箱文件播放」：`fileIo.open(path)` → `fd://<fd>` → `avPlayer.url = fdPath`。
  - 「情况二：本地文件播放」：`resourceManager.getRawFd()` → `media.AVFileDescriptor{fd,offset,length}` → `avPlayer.fdSrc = …`；并注明「**当使用AVPlayer播放本地资源时，AVPlayer会独占此fd**」。
  - 「流媒体播放场景 · 情况五：通过应用沙箱中的m3u8文件播放在线流媒体资源」：`fileIo.openSync` → `fdUrl = "fd://" + fd + "?offset=0&size=0"` → `createMediaSourceWithUrl(fdUrl, headers)` → `mediaSource.setMimeType(media.AVMimeTypes.APPLICATION_M3U8)` → `setMediaSource(...)`。
  - 注意该节标题限定为「**播放在线**流媒体资源」：本地 m3u8 是被当作**播放列表**解析，分片仍来自网络；官方**没有**给出"本地 m3u8 指向本地分片"的支持声明。
- 官方**没有**任何文档声明 AVPlayer 支持 `file://`（`devecocli docs search "file:// 本地文件 AVPlayer 播放路径"` 无命中）。

**建议**
1. 播放层新增「本地源」分支，**不要**复用 `url` 字符串协议：
   - 单文件（合并后的 `mp4`/`mpeg-ts`）：`fileIo.open(path, READ_ONLY)` → `fd://<fd>`（或 `resourceManager.getRawFd` + `fdSrc`）。
   - 若要「本地 m3u8 + 在线分片」：`fd://` + `setMimeType(APPLICATION_M3U8)` + `setMediaSource`。
2. `PlayerEngine` 接口加 `loadLocal(path: string)`（内部 fd 化），`VideoPlayer` / `PlayerPage` 根据 `OfflineService.hasVideo(id)` 选择加载方式；**不要把 `file://` 传进 `p.url`**。
3. fd 生命周期要跟着 engine 走：`release()` 时 `fileIo.closeSync`（官方注明 AVPlayer 会独占 fd，重复使用同一 fd 会异常）。
4. 离线详情页文案（`DetailPage.ets:286`）在视频落盘成功后应改为「离线视频 · 本地播放」，否则用户会以为功能没做。

**置信度**：高（文档对 `url` 支持路径是**枚举式**表述，且本地播放专门给了 fd 路径；无 `file://` 声明）。

---

### P0-2 后台下载不能靠进程内 http：官方要求「用系统服务，不要申请长时任务」，API 26 有 AVDownloaderManager

**位置**
- `MrdsApp/entry/src/main/ets/service/OfflineService.ets:121-163`：单 worker 串行 `cacheJob`
- `MrdsApp/entry/src/main/ets/service/OfflineService.ets:178-200`：逐张 `ImageLoader.saveTo`
- `MrdsApp/entry/src/main/ets/service/ImageLoader.ets:258-269`：`const req = http.createHttp();`（进程内下载）
- `MrdsApp/entry/src/main/ets/service/OfflineService.ets:39`：`ctx.filesDir + '/offline'`
- `MrdsApp/entry/src/main/module.json5:21-31`：只声明 `INTERNET` / `GET_NETWORK_INFO` / `VIBRATE`

**现象**：离线队列是**应用进程内**的 http 下载。退到后台后进程会被挂起/冻结，队列停摆；视频文件（几十 MB 起）几乎必然跨越前后台切换。

**官方要求**
- `best-practices/best-practices/应用质量/功耗/应用功耗优化/后台任务低功耗/后台软件资源合理使用/后台上传下载合理使用/后台上传下载合理使用`：「**应用上传下载时，应使用系统服务，不要申请长时任务。**」示例即 `request.downloadFile(context, {url, filePath})`。
- `guides/harmonyos-guides/指南/应用框架/Background_Tasks_Kit（后台任务开发服务）/长时任务(ArkTS)/长时任务(ArkTS)`：DATA_TRANSFER 说明「在数据传输时，若应用使用 `@ohos.request` 托管给系统，即使申请 DATA_TRANSFER 的后台任务，应用退后台时还是会被挂起」——即**托管给系统才是不被挂起的那条路**；且长时任务「仅支持 UIAbility 申请」。
- `harmonyos-references/…/媒体/Media_Kit（媒体服务）/ArkTS_API/@ohos.multimedia.media_(媒体服务)/Interface_(AVDownloaderManager)/Interface_(AVDownloaderManager)`（**26.0.0 起**）：
  - 「离线下载任务管理接口…适用于需要在应用内支持**流媒体资源离线缓存、实现无网络环境下播放**等场景」
  - 「**离线下载任务的缓存路径由系统分配，不支持开发者自定义**」
  - 「该缓存路径与应用的缓存目录相对应，**可能因配额超限、系统空间不足或用户操作等问题被系统清理**…建议开发者在下载任务完成后，**及时将缓存数据移动到应用的持久化目录**」
  - `allowsCellularAccess`「默认情况下**仅在Wi-Fi环境下**进行下载」；`pauseDownloadTask`/`resumeDownloadTask`「已下载的部分数据将保留，恢复后可从断点继续」；`getTaskCacheDirectory` / `getTaskStatus` / `onStatusChange`。
- 功耗规范 `guides/harmonyos-guides/方案设计/应用体验建议/应用功耗体验建议/后台场景/后台软件资源使用/后台软件资源使用`：「应用需要上传下载时，应使用系统上传下载服务，不要申请长时任务。」

**建议（离线视频的下载层选型，按官方优先级）**
1. **首选**：`media.createAVDownloaderManager()` → `addAVDownloadTask(createMediaSourceWithUrl(m3u8, headers))` → `onStatusChange`/进度 → 完成后 `getTaskCacheDirectory(taskId)` 拿到目录，**移动到 `filesDir`**（官方要求），再删除任务缓存。
   - 注意默认仅 Wi-Fi：需要蜂窝时显式 `allowsCellularAccess(true)`；是否默认放开要产品决策。
   - 任务缓存**不被当持久化存储**：必须搬走，否则可能被系统清理。
2. **次选**（需要自己控制分片/并发/重试时）：`@ohos.request` 的 `request.agent.create`/`downloadFile` 托管下载（官方推荐入口，见 `guides/…/上传下载/应用文件上传下载/应用文件上传下载`）。
3. **不要**为了下载去申请 `DATA_TRANSFER` 长时任务（官方明文否掉）。
4. 图片队列若继续用进程内 http，至少在 `onBackground` 停表、回前台续跑（当前 `EntryAbility.onBackground` 只 `Diag.flush()`，`EntryAbility.ets:121-124`），并接受"后台不下载"的产品口径。

**置信度**：高（两条官方规范 + 一个 26.0.0 专属接口，方向唯一）。

---

## 2. P1（官方推荐写法偏离）

### P1-1 `orientation: "auto_rotation"` 不在官方推荐清单；可旋转应用应为 `auto_rotation_restricted`

**位置**：`MrdsApp/entry/src/main/module.json5:39` `"orientation": "auto_rotation",`

**官方要求**
- `best-practices/best-practices/场景化开发/行业场景解决方案/影音娱乐/视频类应用横竖屏切换/视频类应用横竖屏切换` 的配置建议原文：
  - 「如果应用是竖屏应用，建议配置 **portrait** 为默认旋转策略。」
  - 「如果应用是可旋转应用，建议配置 **auto_rotation_restricted** 为默认旋转策略。」
  - 「如果…在平板和折叠屏展开态默认为可旋转应用，建议配置 **follow_desktop**。」
- `harmonyos-references/…/窗口管理/@ohos.window_(窗口)/Enums/Enums`：`AUTO_ROTATION(5)` = 「跟随传感器自动旋转，可以旋转到竖屏、横屏、**反向竖屏**、反向横屏四个方向，且**不受控制中心的旋转开关控制**」；`AUTO_ROTATION_RESTRICTED(8)` = 「…**受控制中心的旋转开关控制**」。
- `best-practices/…/基于Video组件播放短视频/基于Video组件播放短视频`「横竖屏切换与旋转感知 · 实现原理」：「配置 'orientation' 字段，设置自动旋转方向类型为 **AUTO_ROTATION_RESTRICTED**」。

**问题**：`auto_rotation` 会让**整个应用**（含首页/列表/详情/设置）四向旋转，并且**用户控制中心的旋转锁定对它无效**；本项目列表与详情是按竖屏设计的（`Index.ets` 的 Tabs + 竖排信息流），四个方向都会出现反向竖屏布局。

**建议**：改 `"orientation": "auto_rotation_restricted"`（保留用户锁定语义），列表页保持竖屏体验；如产品要"首页永远竖屏"，则 `portrait` + 播放页 `USER_ROTATION_LANDSCAPE` 临时旋转（这也是官方两条主路径之一）。

**置信度**：高。

---

### P1-2 退出播放页 / 切回竖屏用 `AUTO_ROTATION`，官方要求"恢复为竖屏"（应 `USER_ROTATION_PORTRAIT`）

**位置**
- `MrdsApp/entry/src/main/ets/pages/PlayerPage.ets:101-103`：`aboutToDisappear` → `setPreferredOrientation(window.Orientation.AUTO_ROTATION)`
- `MrdsApp/entry/src/main/ets/pages/PlayerPage.ets:317-328`：`toggleOrientation()` → 非横屏时同样设 `AUTO_ROTATION`

**官方要求**
- `…/视频类应用横竖屏切换/视频类应用横竖屏切换`：
  - 「调用 `setPreferredOrientation()` 接口会改变窗口的显示方向。因此，如果在进入视频播放页时手动调用此接口，将窗口旋转至横屏，那么**在退出页面时也应调用此接口，将窗口恢复为竖屏**。」
  - 「设置为竖屏时，对应窗口显示方向设置为 **USER_ROTATION_PORTRAIT** 模式，将窗口临时旋转到竖屏。例如在返回竖屏状态时，进行横屏 -> 竖屏切换。」
  - 表 1：`USER_ROTATION_LANDSCAPE(14)`「调用时临时旋转到横屏，之后跟随传感器自动旋转，**受控制中心的旋转开关控制**」。
- `…/基于Video组件播放短视频`：手动切换只列 `USER_ROTATION_LANDSCAPE` / `USER_ROTATION_PORTRAIT`。

**问题**：退出时设 `AUTO_ROTATION`，若用户此刻横握手机，返回后的列表页会**停在横屏**（列表是竖屏布局）；页面内的"旋转"按钮也永远回不到确定的竖屏态。

**建议**
- 进横屏：`USER_ROTATION_LANDSCAPE`（保持，正确）。
- 退出 / 切回竖屏：`USER_ROTATION_PORTRAIT`（若按 P1-1 改成 `auto_rotation_restricted`，退出后可再设为 `AUTO_ROTATION_RESTRICTED` 让列表页跟随传感器，但**不能**是 `AUTO_ROTATION`）。
- `initialLandscape === false` 时不要调用 `setPreferredOrientation(AUTO_ROTATION)`（与 module 默认值重复，且会把用户锁定语义顶掉）。

**置信度**：高。

---

### P1-3 Swiper 未设 `curve`/`duration`：官方明确"不要用默认弹簧曲线"，预接力窗口对不上

**位置**：`MrdsApp/entry/src/main/ets/view/VideoTab.ets:336-353`（`.vertical(true) .loop(false) .indicator(false) .cachedCount(1) .onAnimationStart(...) .onChange(...)`，**无 `.curve()` / `.duration()`**）

**官方要求**
- `best-practices/…/在线短视频流畅切换/在线短视频流畅切换`「视频播放预启动接力」：
  - 「（1）**在收到AnimationStart回调时开始播放**，而不是在动效结束后再播放。」
  - 「（2）**不要使用默认的弹簧曲线**（弹簧动效持续 **560 毫秒**，而视频窗口在 400 毫秒左右已完全展开，最后 150 毫秒的位移变化较小）。可以将曲线改为 **Curve.Ease**，并将持续时间设置为 **300 毫秒**。」
  - 示例代码：`.curve(Curve.Ease)`、`.duration(DURATION_MS)`、`.cachedCount(this.firstFlag ? COUNT_0 : COUNT_2)`、`onAnimationStart → this.curIndex = targetIndex`。
  - 指标：「在动画开始时使用预先准备的播放器起播，起播时延不超过 **230ms**」。
- `harmonyos-references/…/滚动与滑动/Swiper/Swiper`：`duration(value)`「**duration 需要和 curve 一起使用**。curve 默认曲线为 interpolatingSpring，此时**动画时长只受曲线自身参数影响，不再受 duration 的控制**。」

**问题**：默认弹簧曲线 ≈560ms，而 `onAnimationStart` 里已经把目标页 `autoStart=true` 起播；画面在 300~400ms 就位后还有 150ms+ 的余动，观感是"视频先动、页面后停"。

**建议**：加 `.curve(Curve.Ease).duration(300)`。**注意陷阱**：官方 `onAnimationStart` 说明「当翻页动画时长为 0 时，只有以下场景会触发该回调：滑动翻页、自动轮播、`showNext()`/`showPrevious()`、点击导航点翻页」——**没有 `changeIndex()`**。因此 `.duration(0)` 或 `changeIndex(i, false)` 时，`moveBy()`（`VideoTab.ets:251-256` 的 ↑↓ 按钮路径）不会触发预接力，需在 `moveBy` 里补一次 `onSwiperChange(target)` 或改用 `showNext/showPrevious`。

**置信度**：高。

---

### P1-4 `onAnimationStart` 里操作数据源（`notifyChange` / `append`）：官方"不建议在组件动画过程中对数据源进行操作"

**位置**
- `MrdsApp/entry/src/main/ets/view/VideoTab.ets:345-348`：`.onAnimationStart((index, targetIndex) => { this.onSwiperChange(targetIndex); })`
- `MrdsApp/entry/src/main/ets/view/VideoTab.ets:235-249`：`onSwiperChange` 内 `this.ds.notifyChange(old); this.ds.notifyChange(index); … if (index >= totalCount-2) this.loadMore();`
- `MrdsApp/entry/src/main/ets/view/VideoTab.ets:54-71`：`setItems` → `onDataReloaded()`；`append` → 逐条 `onDataAdd(j)`

**官方要求**
- `harmonyos-references/…/滚动与滑动/Swiper/Swiper`（子组件 · 说明）：「**不建议在组件动画过程中对数据源进行操作，否则会导致布局出现异常**。」
- `best-practices/…/在线短视频流畅切换`：`onAnimationStart` 里官方只做一件事——`this.curIndex = targetIndex`；「视频切换时，在 onAnimationStart 阶段更新当前窗口索引 curIndex」。

**问题**：翻页动画一启动就 `notifyChange(index)` + `notifyChange(old)`，并在接近尾部时 `append`；在动画帧内改数据源属于官方点名的风险场景，表现为翻页抖动/布局跳变（真机需复现确认，但写法与国际口径不一致是确定的）。

**建议**：`onAnimationStart` 只更新 `index`；`notifyChange` 收敛到 `onChange`/`onAnimationEnd`；`loadMore()` 改到 `onChange` 或空闲回调（`this.getUIContext().runScopedTask`/`setTimeout(…,0)`）触发。

**置信度**：中高（官方原文明确"不建议"，具体表现需真机）。

---

### P1-5 全屏透明手势层用默认 `hitTestBehavior`，把下层 Swiper 的触摸测试整体阻塞

**位置**：`MrdsApp/entry/src/main/ets/view/VideoTab.ets:355-374`（`Row().width('100%').height('100%').backgroundColor(0x01000000).gesture(PanGesture{Vertical, distance:20})`，**未设 `hitTestBehavior`**）

**官方要求**
- `harmonyos-references/…/通用属性/交互属性/触摸交互控制/触摸测试控制/触摸测试控制` + `harmonyos-references/…/公共定义/枚举说明/枚举说明`（HitTestMode）：
  - `Default(0)`：「自身及子节点响应触摸测试，但**阻塞兄弟节点**的触摸测试，不影响祖先节点」。
  - `Transparent(2)`：「自身和子节点均响应触摸测试，**不会阻塞兄弟节点和祖先节点**的触摸测试」。
  - 说明：「当 Stack 组件中有多个节点触摸区域重叠时…**只有给显示在最上层的节点设置 hitTestBehavior 为 HitTestMode.Transparent 时，才能使显示在下层的节点触发触摸测试**。」
- `harmonyos-references/…/Swiper/Swiper`（说明）：「**Swiper 组件通过内置的 PanGesture 拖动手势实现滑动轮播效果**，将 disableSwipe 属性设为 true 时，会禁用该手势监听。」

**问题**：手势层是 Stack 的**后置子节点**（在 Swiper 之上），默认模式把 Swiper 排除在触摸测试之外 → Swiper 内置拖动失效，翻页完全由自研 `PanGesture` + `changeIndex` 驱动：没有跟手位移、没有速度判定，只有"位移 >60vp 整页翻"。这与官方"用 Swiper 自身滑动 + onAnimationStart 预接力"的方案是两套机制。

**建议**（二选一，不要混）
- A（推荐，贴官方）：删掉该层的手势与 `onClick`，让 Swiper 自己接手势；控制层单独放，且只在需要穿透处用 `Transparent`。
- B（保留现方案）：该层显式 `hitTestBehavior(HitTestMode.Transparent)` + Swiper `.disableSwipe(true)`，明确"自研翻页"，并补 `event.offsetY / 屏高` 的跟手比例与速度阈值（现在固定 60vp 无速度项）。

**置信度**：高（触控语义确定），中（手感差异需真机）。

---

### P1-6 `BLOCK_DESCENDANTS` / `None` 语义用反：当前页视频内的播放键、进度条被永久禁用

**位置**：`MrdsApp/entry/src/main/ets/view/VideoTab.ets:318`
`.hitTestBehavior(i === this.index ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.None)`

**官方要求**（`…/枚举说明/枚举说明` · HitTestMode）
- `None(3)`：「**自身不响应**触摸测试，不会阻塞**子节点**、兄弟节点和祖先节点」→ 后代仍会响应。
- `BLOCK_DESCENDANTS(20+)`：「**自身不响应**触摸测试，并且**所有的后代（孩子、孙子等）也不响应**触摸测试，不会影响祖先节点的触摸测试」。

**问题**：与注释意图（`// 视频播放器/控件不再抢触摸，统一由这里上下滑切页`）相比：
- 当前页用 `BLOCK_DESCENDANTS` → `VideoPlayer` 里的播放/暂停按钮、`Slider` 进度条（`VideoPlayer.ets:228-292`）**永远收不到触摸**，是死 UI；
- 旁页用 `None` → 其**子节点仍可响应**，即"旁页不抢触摸"的目的没达到。

**建议**：语义要按"是否要子节点响应"来选：活跃页 `Default`（或保留外层手势层，同时把内层控件显式禁用）；非活跃页 `BLOCK_DESCENDANTS`（自身与后代都静默）。若确定流内不保留内嵌控制，则删掉 `VideoPlayer` 的控制条与中央播放键，避免死代码。

**置信度**：高。

---

### P1-7 控制条 `HitTestMode.Transparent` 把点击同时透传给下层手势层（点控件会顺手关掉控制条）

**位置**
- `MrdsApp/entry/src/main/ets/pages/PlayerPage.ets:549-569`：topBar 容器 `.hitTestBehavior(HitTestMode.Transparent)`（557）、bottomBar 容器同（566）
- `MrdsApp/entry/src/main/ets/pages/PlayerPage.ets:502-506`：下层手势层 `Row(...).onClick(() => { this.toggleCtrl(); })`
- `MrdsApp/entry/src/main/ets/view/VideoTab.ets:430-452`：「全屏观看」行 `.hitTestBehavior(HitTestMode.Transparent)`（451），下方同样是带 `onClick` 的手势层（`VideoTab.ets:356-374` 无 onClick，但其父 Stack 无 onClick —— 该处影响较小）

**官方要求**：`…/触摸测试控制/触摸测试控制`：`Transparent` = 「自身和子节点均响应触摸测试，**不会阻塞兄弟节点和祖先节点**的触摸测试」——即**上层与下层都会收到事件**。要"只让上层响应、别透传"，用默认 `Default`（阻塞兄弟节点）。

**问题**：点「倍速 / 适应 / 锁 / 旋转」等按钮时，事件同时落到下层手势层的 `onClick` → `toggleCtrl()` → `showCtrl = false` → **整条控制条消失**。

**建议**：控制条容器改默认（不设或显式 `HitTestMode.Default`），只对确实要"透传手势"的空白区域保留 `Transparent`；或把 `toggleCtrl` 从手势层挪到一个只覆盖"非控件区域"的独立层。

**置信度**：中高（语义确定，需真机确认事件两跳）。

---

### P1-8 无前后台感知：切 Tab / 退后台仍在播放；官方要求暂停/恢复，后台媒体播放必须 AVSession + 长时任务

**位置**
- `MrdsApp/entry/src/main/ets/pages/Index.ets:68`：`VideoTab({ active: this.currentIndex === 1 })`
- `MrdsApp/entry/src/main/ets/view/VideoTab.ets:88`：`@Prop active: boolean = true;` —— **全文件未再使用**（`grep \bactive\b` 仅命中此声明与调用点）
- `MrdsApp/entry/src/main/ets/entryability/EntryAbility.ets:121-124`：`onBackground()` 只有 `Diag.flush()`，无播放暂停广播
- `MrdsApp/entry/src/main/ets/view/VideoTab.ets:258-271` / `273-288`：只有 `openLandscape()` / `openDetail()` 会 `paused = true`

**官方要求**
- `best-practices/…/基于Video组件播放短视频/基于Video组件播放短视频`「前后台感知 · 实现原理」：「通过 `onForeground()` 和 `onBackground()` 生命周期方法监听应用前后台状态变化，根据状态变化播放或暂停视频」；示例 `AppStorage.setOrCreate('isForeGround', …)` + 播放器侧 `pause()`/`start()`。
- `guides/harmonyos-guides/指南/媒体/AVSession_Kit（音视频播控服务）/本地媒体会话/应用接入AVSession场景介绍/应用接入AVSession场景介绍`：「AVSession 会对后台音频播放…进行约束…**当应用在没有创建接入 AVSession 的情况下进行了上述业务，那么系统会在检测到应用后台时，停止对应的音频播放**」；「当应用需要实现后台播放等功能时，需要使用 BackgroundTasks Kit…申请对应的长时任务，避免进入挂起（Suspend）状态。」
- `…/长时任务(ArkTS)/长时任务(ArkTS)`：「当应用需要在后台播放媒体类型（STREAM_USAGE_MUSIC/MOVIE/AUDIOBOOK）…**必须接入媒体会话服务（AVSession）并申请 AUDIO_PLAYBACK 类型长时任务**」「如果应用不满足上述接入规范，退至后台播放时**会被系统静音并冻结**」。

**问题**：`active` 是"死 prop"；切到首页/我的时视频继续出声（多 Tab 叠加播放）；退后台无暂停也无 AVSession → 系统侧会静音/冻结，回来状态可能不一致。

**建议**
1. 接上 `active`：`@Watch('onActiveChanged')`，`active === false` 时 `paused = true`；也覆盖 Tab 切换。
2. `EntryAbility.onForeground/onBackground` → `AppStorage.setOrCreate('isForeGround', …)`，`VideoTab` / `PlayerPage` / `VideoPlayer` 监听后暂停/恢复（官方示例写法）。
3. 若产品要"后台/锁屏继续听"，再按官方接 AVSession（type `video`）+ `AUDIO_PLAYBACK` 长时任务；否则**明确不做后台播放**，只做暂停。

**置信度**：高。

---

### P1-9 画中画前置条件未满足：Navigation 需设 `id` 并传给 `PiPConfiguration.navigationId`

**位置**
- `MrdsApp/entry/src/main/ets/pages/Index.ets:47-109`：`HdsNavigation(this.pageStack) { … }.hideTitleBar(true).mode(NavigationMode.Stack)`，**未设 `.id(...)`**
- `MrdsApp/entry/src/main/ets/pages/PlayerPage.ets:475-481`：`XComponent({ id:'player_surface', type: XComponentType.SURFACE, controller: this.xCtl })`（满足"必须是 SURFACE"）
- 全仓无 `PiPWindow` / `avSession` / `backgroundTaskManager` 引用（`grep` 已确认）

**官方要求**（`guides/harmonyos-guides/指南/应用框架/ArkUI（方舟UI框架）/窗口管理/窗口类型/画中画开发指导/使用XComponent实现画中画功能开发_(ArkTS)/使用XComponent实现画中画功能开发_(ArkTS)` · 约束与限制）
- 「仅支持以 XComponent 作为媒体流播放组件的界面进入画中画模式，**XComponent 的 type 必须为 XComponentType.SURFACE**。」
- 「UIAbility 使用 **Navigation 管理页面时，需要设置 Navigation 控件的 id 属性，并将该 id 传递给画中画控制器**，确保还原时可以正常恢复原页面。」
- 「如果应用主窗口不在前台，**不建议在画中画回调方法中执行 UI 操作**（页面 push/pop 等）。」
- 「在关闭画中画时，需要检查自定义组件节点是否释放，避免出现内存泄漏。」
- 设备：HarmonyOS 6.0.0 起支持 Phone / PC 2in1 / Tablet。

**建议**：做 PiP 前先给根导航加 `.id('mrdsNav')` 并把 id 存到静态上下文供 `PiPConfiguration.navigationId` 使用；`PiPConfiguration` 传 `componentController: this.xCtl` + `contentWidth/contentHeight`（用 `videoSizeChange` 的宽高）；关闭时释放自定义节点。同时按 P1-8 一起设计 AVSession/长时任务，否则 PiP 里一退后台就被静音。

**置信度**：高（约束逐条可核对）。

---

## 3. P2（健壮性 / 合规展示 / 文档依据缺失）

### P2-1 手势 seek/亮度/音量换算用 `display` 尺寸而非窗口尺寸
`PlayerPage.ets:390-396`（`display.getDefaultDisplaySync().width/height`）+ `421`（左半屏判断）+ `425-427`（seek span）+ `432`（亮度）+ `441`（音量）。
官方 `…/视频类应用横竖屏切换`「监听窗口变化」要求用 `window.on('windowSizeChange')` 与 `windowRect` 适配，「当应用不随传感器旋转时，如果用户手动触发 setOrientation()…窗口的宽度为竖屏状态下的高度」。
→ 平板分屏/自由窗口/折叠屏展开态下，显示尺寸 ≠ 窗口尺寸，亮度与音量灵敏度会偏。建议缓存 `windowSizeChange` 的 `size`（px2vp）做基准。
**置信度**：高。

### P2-2 离线占用展示：官方要求总占用取 `storageStatistics`，不得把自扫目录当完整占用
`SettingsPage.ets:487-500` 用 `OfflineService.count()/size()`（自扫 `filesDir/offline`，`OfflineService.ets:310-367`）。
官方 `guides/harmonyos-guides/方案设计/应用体验建议/应用系统资源管理体验建议/存储空间使用与文件生命周期管理/存储空间使用与文件生命周期管理`：【应当】「向用户展示**应用总存储占用**时，整体数值取自 `storageStatistics.getCurrentBundleStats()`」；【不得】「将自行扫描的部分目录数据展示为应用完整存储占用」。
→ 当前文案是「离线缓存 · N 项 · X MB」，**标注了范围**，可接受；若将来做"存储管理"页并自称"应用占用"，必须换 `storageStatistics`。**置信度**：高。

### P2-3 写入失败/空间不足未处理
`OfflineService.ets:390-394`（`writeText` 直接 open/write/close，无剩余空间预检、无异常上报）；`ImageLoader.ets:106-136`（同样）。
官方同文：【应当】「处理存储空间不足导致的写入失败，避免因写入失败导致异常退出」；【推荐】「执行大文件写入等空间敏感操作前检查系统剩余空间」。
→ 离线视频（几十~几百 MB）放大该风险。建议写前用 `statfs`/`storageStatistics` 预检 + 失败置 job 状态并提示。**置信度**：高。

### P2-4 离线目录无上限/无淘汰，放在 `filesDir`（选型正确，管理缺失）
`OfflineService.ets:39`（`filesDir/offline`）——官方目录语义：`files`=「存放默认长期保存的私有文件，如用户持久性文件、**媒体文件**」，`cache`=「可重新下载或重新生成的缓存文件，如**视频缓存**…缓存大小超过配额或系统存储空间紧张时，自动清理 cacheDir」。
→ 离线（用户主动收藏、要长期可用）放 `filesDir` 是对的；但缺少配额上限与【推荐】「主动清理缓存或过期文件」。建议加总量上限 + 按 `savedAt` LRU + 设置页显示占比。**置信度**：高。

### P2-5 `routes` 远程配置：**官方无对应约束**（依据清单，不出结论）
`ParserConfig.ets:206-228`（`checkRoutes`：homeway/canonical 必须 `https://`，长度/数量受限；suffixes 仅长度 4–40）、`ParserConfig.ets:131-152`（`refresh()` 拉取并落 preferences）、`SiteConfig.ets:87-96`（`parserUrls()`：`ghproxy.net` → `raw.githubusercontent.com` → `jsdelivr`）。
`DomainResolver.ets:90-102/156-184/197-255` 会拿远程 `homeway/canonical/suffixes` 生成候选并**改写全局线路**。
检索结论：`devecocli docs search "远程配置 签名校验 完整性 配置文件 安全"` **未命中任何"运行时远程配置安全规范"**。可引用的间接依据只有：
- `…/应用安装与更新一致性校验/应用安装与更新一致性校验`：完整性/一致性校验针对**安装包（签名/versionCode/证书）**，不覆盖运行期下发的 JSON；
- `…/声明权限` / `Network Kit`：网络访问只需 `ohos.permission.INTERNET`（已声明，`module.json5:21-25`）；
- `…/存储空间使用与文件生命周期管理`：落盘配置属应用数据，由应用自管。
**建议（自保，不是官方要求）**：`routes` 走固定域名 + HTTPS + 内容白名单（只允许已知 TLD 形式）+ 规则版本单调递增 + 与 App 内置公钥做签名校验（HUKS/`cryptoFramework`），避免第三方 CDN/代理（ghproxy）成为线路劫持入口。**置信度**：中（结论部分为"无官方依据"）。

### P2-6 版本漂移：任务口径 1.6.9，工作区已到 1.6.10
`MrdsApp/entry/src/main/ets/common/SiteConfig.ets:98` `APP_VERSION = '1.6.10'`；`version.json` `versionName: "1.6.10"`（`releasedAt 2026-11-10`）；HEAD 提交为 `feat(p1): remote route config, orientation, line labels, routes tests`（1.6.9 之后）。
→ 该改动属另一会话未提交工作（`git status` 中 `SiteConfig.ets` 为 M）。发布/回收审查结论时需先统一版本口径，否则 `release.test`/dist hash 与本报告不一致。**置信度**：高（文件可查）。

### P2-7 `USER_ROTATION_LANDSCAPE` 依赖 `SystemCapability.Window.SessionManager`，官方要求先 `canIUse`
`PlayerPage.ets:115-119`。
`…/窗口管理/@ohos.window_(窗口)/Enums/Enums` 开头说明：「针对系统能力 `SystemCapability.Window.SessionManager`，请先使用 `canIUse()` 接口判断当前设备是否支持此 syscap 及对应接口」；`USER_ROTATION_LANDSCAPE(12+)` 属该 syscap，而 `AUTO_ROTATION` 属 `WindowManager.Core`。
→ phone/tablet 均支持，风险低；`deviceTypes` 若将来加 `2in1/wearable` 需加 `canIUse` 兜底。**置信度**：高。

### P2-8 `VideoPlayer` 内嵌控制条在视频流里是死代码（与 P1-6 同源）
`VideoPlayer.ets:228-292`（中央播放键 + 底部 Slider/时间）在 `VideoTab` 中被 `BLOCK_DESCENDANTS` 屏蔽；同一组件在 `DetailPage.ets:294-300` 内嵌使用时又是可用的。
→ 建议给 `VideoPlayer` 加 `interactive: boolean = true` 参数，流内传 `false` 直接不渲染控制条（省一层命中测试与状态），详情页保持可用。**置信度**：高。

---

## 4. 与官方对齐、本轮无需改（可作回归基线）

| 项 | 现状 | 官方依据 |
|---|---|---|
| `Swiper + LazyForEach + cachedCount(1)` | `VideoTab.ets:336-344` | `…/在线短视频流畅切换`（LazyForEach + cachedCount + 组件复用）；`…/基于Video组件播放短视频`「设置 cachedCount 为 **1**，预加载当前、上一个和下一个视频」；`…/Swiper/Swiper` cachedCount「以当前页面为基准，加载当前显示页面的前后个数」→ 1 即前后各一，**符合** |
| 每页独立 `SurfaceID` + 独立 `AVPlayer`，不共享 | `VideoPlayer.ets:33`（`xid` 自增）、`VideoPlayer.ets:84-155` | `…/在线短视频流畅切换`：「每次都会创建新的 SurfaceID 和 AVPlayer，**不共用**已有的 SurfaceID 和 AVPlayer」 |
| `onAnimationStart` 阶段切索引并起播（预接力时机） | `VideoTab.ets:345-348` | 同上：「在收到 AnimationStart 回调时开始播放，而不是在动效结束后」 |
| `XComponent(SURFACE)` 渲染 | `VideoPlayer.ets:192`、`PlayerPage.ets:475` | `…/在线短视频流畅切换`；`…/使用XComponent实现画中画功能开发` |
| 进播放页 `USER_ROTATION_LANDSCAPE` 临时旋转 | `PlayerPage.ets:115-119` | `…/视频类应用横竖屏切换` 表 1 |
| `setWindowKeepScreenOn(true)` + 退出复位 | `PlayerPage.ets:112-114`、`98-100` | `…/基于AVPlayer基础播控实践`（播放器页常亮） |
| 离线图片用 `fileIo` 读 + `image.createImageSource(buffer)` 解码（不依赖 Image 的 `file://`） | `ImageLoader.ets:139-162`、`NetImage.ets:73-79` | `Image` 的本地路径能力与 AVPlayer 不是同一套；此处走 buffer 解码**避开了协议不确定性**（详见 P0-1，视频不要照搬 `file://` 字符串） |
| 离线存 `filesDir`（长期/媒体语义） | `OfflineService.ets:39` | `…/存储空间使用与文件生命周期管理` 目录用途表 |
| 应用内清理入口 + 二次确认 | `SettingsPage.ets:487-500` | 同上【应当】「提供应用内存储清理入口」 |

---

## 5. 与第二轮报告（`docs/review-round2/harmony-api.md`）对比

| 第二轮编号 | 结论 | 本轮核对 |
|---|---|---|
| P1-1 横屏用 `LANDSCAPE`/`PORTRAIT` 硬锁 | 已修 | ✅ 改为 `USER_ROTATION_LANDSCAPE`（`PlayerPage.ets:115-119`）；但**新增** P1-2（退出用 `AUTO_ROTATION`） |
| P0-2 `HitTestMode.None` 无法让出内部控件手势 | 部分修 | ⚠️ 现改为活跃页 `BLOCK_DESCENDANTS` + 旁页 `None`，语义**仍然用反** → P1-6 |
| P1-7 `Swiper + ForEach`、`cachedCount` 不生效、key 掺索引 | 已修 | ✅ 改 `LazyForEach` + 稳定 key `entry.item.id`（`VideoTab.ets:337-339`）+ `cachedCount(1)`；**新增** P1-3/P1-4（curve/duration、动画中改数据源） |
| P2-7 `file://` 靠 `substring(7)` 硬切 | 仍在 | `NetImage.ets:76`（图片侧可接受）；**视频侧不要沿用它** → P0-1 |
| P2-9 `VideoTab.aspect` 死状态 | 已修 | ✅ 用于「全屏观看」显示判定（`VideoTab.ets:431`） |
| P2-10 手势用 display 尺寸 | 仍在 | → P2-1 |
| P2-11 重试固定 400ms / 无错误分类 | 仍在 | `PlayerPage.ets:187-204`（本轮未展开，归 code-quality 线） |
| — | 新引入 | P1-5（透明层阻塞 Swiper）、P1-7（控制条 Transparent 双触发）、P1-8（`active` 死 prop / 无前后台感知）、P1-9（PiP 前置） |

---

## 6. 离线视频实施建议（按官方能力排序，供下一步排期）

1. **先定"要不要真离线"**：官方 HLS 方案里"本地 m3u8"只被描述为「播放在线流媒体资源」（分片仍联网），**完全离线必须**：
   - A. `AVDownloaderManager`（26.0.0，系统托管、断点、Wi-Fi 默认、系统分配缓存目录 → 完成后搬到 `filesDir`）；
   - B. 自研：分片下载 → AES-128 解密（`cryptoFramework`，站点 key/iv 已知，`SiteConfig.ets:52-59`）→ 合并为 `mpeg-ts`/`mp4` → `fdSrc` 播放（官方支持 `mpeg-ts`）；
   - C. 折中：只缓存**播放列表 + 少量前缀分片**（"边下边看"），走 `AVDataSrcDescriptor`（`dataSrc`，官方"边播边缓存"路径）。
   官方**没有**"HLS 分片下载 + 合并"的推荐做法文档（检索无命中），B 的自研成本与风险要计入排期。
2. **下载层用系统服务**（P0-2），不要进程内 http，不要 `DATA_TRANSFER` 长时任务。
3. **播放层加 fd 分支**（P0-1），`PlayerEngine` 增加 `loadLocal`，fd 随 engine 释放。
4. **存储**：`filesDir` + 总量上限 + LRU + 设置页展示（最好用 `storageStatistics`）+ 写入前余量预检（P2-2/P2-3/P2-4）。
5. **auth_key 时效**：站点 m3u8 带 `auth_key` 且会过期（site-crawl 线在核）；离线播放**不能**依赖原始 URL，必须落盘解密后的媒体数据，否则过期即废。
6. **画中画/后台**：若与离线同批做，先补 P1-8（前后台暂停）→ 再 AVSession + `AUDIO_PLAYBACK` → 再 PiP（P1-9 的 `navigationId`）。

---

## 7. 尚未验证 / 需真机确认

1. P1-7 的"事件两跳"（控制条点击是否真的同时触发下层 `toggleCtrl`）——语义确定，需真机日志确认。
2. P1-4 的动画期数据源操作是否产生可见抖动——需真机 + DevEco Profiler 帧率。
3. `changeIndex()` 在 `.duration(300)` 下是否稳定触发 `onAnimationStart`（官方 duration=0 白名单里不含 changeIndex；非 0 时应触发，需实测）。
4. `USER_ROTATION_LANDSCAPE` 与 `auto_rotation_restricted` 组合下，退出后列表页是否会保持横屏（P1-2 修复后复测）。
5. `AVDownloaderManager` 对本站 `m3u8 + AES-128` 的实际兼容性（是否支持 `EXT-X-KEY` 加密流），需在 API 26 真机跑一次最小用例——**这是离线视频是否要自研的决定性实验**。

---

## 8. 文档索引（本次引用，均可用 `devecocli docs read <documentId>` 复现）

| # | 文档 | documentId |
|---|---|---|
| D1 | 在线短视频流畅切换 | `best-practices/best-practices/场景化开发/行业场景解决方案/影音娱乐/在线短视频流畅切换/在线短视频流畅切换` |
| D2 | 视频类应用横竖屏切换 | `best-practices/best-practices/场景化开发/行业场景解决方案/影音娱乐/视频类应用横竖屏切换/视频类应用横竖屏切换` |
| D3 | 基于Video组件播放短视频 | `best-practices/best-practices/功能开发/媒体/音频和视频/基于Video播放视频系列开发实践/基于Video组件播放短视频/基于Video组件播放短视频` |
| D4 | Swiper（组件参考） | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/滚动与滑动/Swiper/Swiper` |
| D5 | 触摸测试控制 | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/通用属性/交互属性/触摸交互控制/触摸测试控制/触摸测试控制` |
| D6 | 枚举说明（HitTestMode） | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/公共定义/枚举说明/枚举说明` |
| D7 | LazyForEach | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/状态管理与渲染控制/LazyForEach/LazyForEach` |
| D8 | Interface (AVPlayer) | `harmonyos-references/harmonyos-references/API参考/媒体/Media_Kit（媒体服务）/ArkTS_API/@ohos.multimedia.media_(媒体服务)/Interface_(AVPlayer)/Interface_(AVPlayer)` |
| D9 | 使用AVPlayer设置播放URL(ArkTS) | `guides/harmonyos-guides/指南/媒体/Media_Kit（媒体服务）/媒体开发指导(ArkTS)/播放/使用AVPlayer设置播放URL(ArkTS)/使用AVPlayer设置播放URL(ArkTS)` |
| D10 | Interface (AVDownloaderManager) | `harmonyos-references/harmonyos-references/API参考/媒体/Media_Kit（媒体服务）/ArkTS_API/@ohos.multimedia.media_(媒体服务)/Interface_(AVDownloaderManager)/Interface_(AVDownloaderManager)` |
| D11 | 长时任务(ArkTS) | `guides/harmonyos-guides/指南/应用框架/Background_Tasks_Kit（后台任务开发服务）/长时任务(ArkTS)/长时任务(ArkTS)` |
| D12 | 后台上传下载合理使用 | `best-practices/best-practices/应用质量/功耗/应用功耗优化/后台任务低功耗/后台软件资源合理使用/后台上传下载合理使用/后台上传下载合理使用` |
| D13 | 存储空间使用与文件生命周期管理 | `guides/harmonyos-guides/方案设计/应用体验建议/应用系统资源管理体验建议/存储空间使用与文件生命周期管理/存储空间使用与文件生命周期管理` |
| D14 | 使用XComponent实现画中画功能开发 (ArkTS) | `guides/harmonyos-guides/指南/应用框架/ArkUI（方舟UI框架）/窗口管理/窗口类型/画中画开发指导/使用XComponent实现画中画功能开发_(ArkTS)/使用XComponent实现画中画功能开发_(ArkTS)` |
| D15 | 应用接入AVSession场景介绍 | `guides/harmonyos-guides/指南/媒体/AVSession_Kit（音视频播控服务）/本地媒体会话/应用接入AVSession场景介绍/应用接入AVSession场景介绍` |
| D16 | Enums（@ohos.window Orientation） | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS_API/窗口管理/@ohos.window_(窗口)/Enums/Enums` |
| D17 | 应用文件上传下载 | `guides/harmonyos-guides/指南/系统/基础功能/Basic_Services_Kit（基础服务）/上传下载/应用文件上传下载/应用文件上传下载` |
| D18 | 后台软件资源使用（功耗规范） | `guides/harmonyos-guides/方案设计/应用体验建议/应用功耗体验建议/后台场景/后台软件资源使用/后台软件资源使用` |
| D19 | 应用安装与更新一致性校验 | `guides/harmonyos-guides/入门与准备/基础入门/开发基础知识/应用程序包基础知识/应用程序包安装卸载与更新/应用安装与更新一致性校验/应用安装与更新一致性校验` |

> 说明：上述 documentId 均为 `devecocli docs read` 可直接读取的本地知识库键；未给出 developer.huawei.com 绝对 URL，是因为本地库未保存稳定 slug，避免给出猜测链接。若需要网页链接，可按标题在 developer.huawei.com 检索同名文档（标题与上表一致）。

---

## 9. 不建议改（避免引入新风险）

1. **不要把 `Swiper` 换成 `ForEach`**：`cachedCount` 只在 `LazyForEach`/`Repeat(virtualScroll)` 生效（D4），回退会直接毁掉预接力。
2. **不要在 `VideoTab` 里改成"全局单例 AVPlayer 复用 SurfaceId"**：D1 明确要求每页独立 SurfaceID + AVPlayer。
3. **不要为离线视频去申请 `DATA_TRANSFER` 长时任务**：D11/D12/D18 三处都指向上系统下载服务，申请长时任务在托管场景反而会被挂起，且增加审核风险。
4. **不要用 `file://` 硬试 AVPlayer**：即使某些版本"碰巧能播"，也不是文档口径，升级/换机型即回归（P0-1）。
5. **不要移除 `setWindowKeepScreenOn` / 退出复位**：播放页常亮是官方基础播控要求。
6. **不要动 `cachedCount(1)`**：与 D3 的官方短视频列表配置一致，改 2 只会增加内存与功耗。
