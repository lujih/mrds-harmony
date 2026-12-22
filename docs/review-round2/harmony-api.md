# MrdsApp 第二轮 HarmonyOS 官方口径审查（API 26 / 1.6.8）

- 审查对象：`MrdsApp/entry/src/main/ets`（target 26.0.0，compatible 6.1.0(23)，module 未声明 `orientation`）
- 审查方式：只读源码 + `devecocli docs search/read` 查官方文档与最佳实践（本地 HarmonyOS 知识库），未修改任何 App 文件，仅新增本报告
- 关注面：视频流 Tab（纵向 Swiper / VideoPlayer / 手势让出 / 5 页签）、全屏横屏、VideoPlayer 回调、DomainResolver 线路解析、OfflineService 离线队列、HttpClient 快速失败
- 统计：**P0 = 2，P1 = 7，P2 = 12**
- 文档 ID 约定：`docs search/read` 的目录式 ID 原样引用；官方链接取自文档正文中出现过的 developer.huawei.com 地址

---

## P0（正确性/主流程失效，建议本轮修）

### P0-1 `maxRedirects: 5` 与「手动跟随 3xx」互相矛盾，导致 `activeBase` 落回入口域、线路锁定失效

- 位置：
  - `MrdsApp/entry/src/main/ets/net/HttpClient.ets:56-104`（手写 hop 循环 + `code >= 300 && code < 400` 分支）
  - `MrdsApp/entry/src/main/ets/net/HttpClient.ets:181`（`maxRedirects: 5`）
  - `MrdsApp/entry/src/main/ets/service/SiteService.ets:120-125`（用 `r.url` 推导 `activeBase`）
  - `MrdsApp/entry/src/main/ets/service/DomainResolver.ets:31-47`（`isGateway` 特判放行 `www.mrds66.com` / `mrds.com`）
- 官方要求/示例：
  - 文档 `harmonyos-references/harmonyos-references/API参考/系统/网络/Network_Kit（网络服务）/ArkTS_API/@ohos.net.http_(数据请求)/@ohos.net.http_(数据请求)`：`maxRedirects^23+^`「支持针对 HttpRequest 指定最大跳转次数。默认值为 30 次。取值范围是 [0，2147483647]，**设置 0 即为关闭重定向**，当服务器的重定向次数超过设置的最大重定向次数时会返回错误码 2300047。」同一文档错误码表：`2300047 The number of redirections reaches the maximum allowed.`
  - 参考 API 页：https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/js-apis-http.md
- 问题：文件头注释写的是「关闭自动重定向，手动跟随 3xx 与网关页」，但实际传了 `maxRedirects: 5`，即**系统仍在自动跟随 ≤5 跳**。后果有三：
  1. `code >= 300 && code < 400` 的手写分支基本成死代码（只有当重定向超过 5 次、系统抛 2300047 时才会走到 catch，且被当成普通网络错误重试同一 URL）；
  2. 自动跟随后 `resp` 里拿不到最终 URL，`Fetched.url = current` 仍是**入口种子域**，`SiteService` 用它算 `activeBase` → 对 `www.mrds66.com`／`mrds.com` 生成 `activeBase = 入口域`（`isGateway` 特判放行），于是「锁定真实内容 origin、后续少一跳」的设计不成立，每次请求仍走入口域再被 302；
  3. 本轮新增的「canonical 链接探测」判定依据（`DomainResolver.probeContent` → `HttpClient.originOf(r.url)`）在 302 场景下同样失真，只能识别 JS 网关页（`gatewayTarget` 分支会改 `current`）。
- 建议：
  - 需要手写重定向时显式 `maxRedirects: 0`（官方语义 = 关闭重定向），保留 `Location` 手写跟随；或
  - 保留自动跟随，但不要再用 `Fetched.url` 当「最终 origin」：改为探测 `rel="canonical"`／站点自身输出（DomainResolver 已经在解析 HTML），或对 302 目标自行发一次 HEAD 取 `Location` 后落 `activeBase`；
  - `2300047` 单列分支：不重试、直接判定该 seed 不可用并换线路（现在会白等一次 `readTimeout`）。
- 置信度：高（`maxRedirects` 语义与 2300047 在官方文档里写得明确）。

### P0-2 `HitTestMode.None` 只屏蔽自身，无法让出 VideoPlayer 内部控件的手势，纵向 Swiper 会被内部控件吃掉

- 位置：
  - `MrdsApp/entry/src/main/ets/view/VideoTab.ets:209-222`（`Stack(){ VideoPlayer(...) }.hitTestBehavior(HitTestMode.None)`）
  - 对照 `MrdsApp/entry/src/main/ets/view/VideoPlayer.ets:212-235`（中央播放按钮，`prepared` 后为整块 74vp 点击区）、`:238-277`（贴底 40vp 控制条，含 `Slider`）、`:285-287`（根 `Stack` 的 `onClick` 切换播放）
- 官方要求/示例：
  - 文档 `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/公共定义/枚举说明/枚举说明`（`HitTestMode`）：
    - `None = 3`「**自身**不响应触摸测试，不会阻塞**子节点**、兄弟节点和祖先节点的触摸测试。」
    - `BLOCK_DESCENDANTS^20+^ = 5`「自身不响应触摸测试，并且**所有的后代**（孩子、孙子等）也不响应触摸测试，不会影响祖先节点的触摸测试。」
  - 文档 `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/通用属性/交互属性/触摸交互控制/触摸测试控制/触摸测试控制`：`hitTestBehavior` 影响点击/触摸/拖拽/手势事件的分发。
  - 参考 API 页：https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ts-appendix-enums.md 、 https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ts-universal-attributes-hit-test-behavior.md
- 问题：用例意图是「视频层不接收触摸，滑动交给 Swiper」，但 `None` 仅作用于被设置的 `Stack` 自身，`VideoPlayer` 的后代节点依旧参与触摸测试：
  - 手指落在底部 40vp 控制条（`Slider` 有 pan 手势）或中央播放按钮上时，起点会被内部控件收集，Swiper 的纵向滑动收不到完整手势 → 「视频中间能滑、底部一条滑不动」的偶发卡滑；
  - 点击视频区域会命中 `VideoPlayer` 根节点的 `onClick`（`VideoPlayer.ets:285-287`）触发播放/暂停，与 `VideoTab` 注释「视频层不接收触摸，交给 Swiper 滑动手势」的行为相反。
- 建议：把包装层改为 `.hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)`（API 20+，本工程 target 26 可用）；更干净的做法是给 `VideoPlayer` 增加 `interactive: boolean`（默认 true，视频流内传 false），内部不渲染控制条/中央按钮/根 `onClick`，横屏播放器页保持原交互。
- 置信度：高（枚举语义在官方文档中逐字定义）。

---

## P1（体验/资源/官方推荐写法偏离）

### P1-1 横屏方向用 `LANDSCAPE`/`PORTRAIT` 硬锁，未用官方推荐的「临时旋转」枚举，且会把整个应用永久锁竖屏

- 位置：`MrdsApp/entry/src/main/ets/pages/PlayerPage.ets:114-118`（进入：`initialLandscape ? LANDSCAPE : AUTO_ROTATION`）、`:100-103`（退出：`setPreferredOrientation(PORTRAIT)`）、`:320-325`（旋转按钮：`LANDSCAPE`/`PORTRAIT`）、`MrdsApp/entry/src/main/ets/view/VideoTab.ets:169-175`（`params.landscape = true`）；`MrdsApp/entry/src/main/module.json5:32-56`（abilities 未配置 `orientation`）
- 官方要求/示例：
  - 文档 `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS_API/窗口管理/@ohos.window_(窗口)/Enums/Enums`：
    - `PORTRAIT = 1`「表示**竖屏显示模式**」；`LANDSCAPE = 2`「表示**横屏显示模式**」；
    - `USER_ROTATION_LANDSCAPE^12+^ = 14`「调用时**临时旋转**到横屏，之后跟随传感器自动旋转，受控制中心的旋转开关控制…」
  - 文档 `best-practices/best-practices/场景化开发/行业场景解决方案/影音娱乐/视频类应用横竖屏切换/视频类应用横竖屏切换`：「点击全屏按钮时…**应使用 USER_ROTATION_LANDSCAPE**」「设置为竖屏时…**USER_ROTATION_PORTRAIT**」「如果在进入视频播放页时手动调用此接口…**退出页面时也应调用此接口**，将窗口恢复为竖屏」「使用 setPreferredOrientation() 修改窗口显示方向时，**窗口将保持最后一次设置的方向。即使页面跳转，窗口显示方向也不会改变**」。
  - 参考 API 页：https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-window-window.md
- 问题：
  1. 进入播放器用 `LANDSCAPE`（固定横屏，不跟随传感器、不受旋转锁控制），用户在横屏下把手机转成反横屏不会跟随；
  2. 退出时写死 `PORTRAIT`：`PORTRAIT` 是「竖屏显示模式」而非「临时转回竖屏」，且 module.json5 未声明 `orientation`（默认由系统判定），这等于播放一次视频后**把整个应用永久锁成竖屏**（平板/折叠屏展开态、用户已开旋转锁的场景都会被打断）；
  3. 非横屏入口（详情页进播放器）设 `AUTO_ROTATION`（不受旋转锁控制），与「跟随系统旋转策略」的默认行为不一致。
- 建议：进入全屏改为 `USER_ROTATION_LANDSCAPE`；退出按「应用默认策略」恢复——最省事是恢复 `USER_ROTATION_PORTRAIT`，或读取 module.json5 里配置的 `orientation` 对应枚举（建议显式在 module.json5 配 `follow_desktop` 或 `auto_rotation_restricted` 作为基线）；旋转按钮同样换成 `USER_ROTATION_*` 两值。若产品要求「全屏锁定横屏」，才保留 `LANDSCAPE`，但退出仍应恢复基线策略而不是 `PORTRAIT`。
- 置信度：高（枚举语义 + 官方横竖屏最佳实践案例逐条对应）。

### P1-2 竖屏短视频按「等比留黑」渲染，偏离官方短视频沉浸规则（9:16 应铺满/微裁切）

- 位置：`MrdsApp/entry/src/main/ets/view/VideoPlayer.ets:20`（`boxRatio` 默认 1.78）、`:80-86`（`onVideoSize` 用 `w/h` 赋值并回调）、`:282`（`.aspectRatio(this.boxRatio)`）；`MrdsApp/entry/src/main/ets/view/VideoTab.ets:207-235`（整页 `Stack` 内居中放播放器）
- 官方要求/示例：
  - 文档 `best-practices/best-practices/场景化开发/行业场景解决方案/影音娱乐/全屏短视频自适应缩放和沉浸/全屏短视频自适应缩放和沉浸`：
    - 「**9:16 竖向视频优先上下沉浸**：…尽可能让其上下方向延伸到屏幕边缘沉浸显示，最大化利用屏幕空间，**避免上下留黑**」
    - 「视频裁剪率控制在 **13% 以下**」「窗口宽高比 x >= 9:18 → FULL_IMMERSION（全屏幕沉浸）」
    - 填充模式表：`CONTAIN 等比留黑` / `COVER 铺满裁切` / `OVERSCAN 微溢裁切`；9:16 区间在 320<=w<600 且 x>=9:18 时应 `COVER`
    - 推荐组件级沉浸：`NavDestination(){}.ignoreLayoutSafeArea().height(LayoutPolicy.matchParent)`，并提供官方样例库 `HarmonyOS_Samples/MultiDeviceLibrary`（`AdaptiveShortVideoScene` / `AdaptiveVideoSurface`）
  - 文档 `best-practices/.../视频类应用横竖屏切换`：「横屏时，视频播放组件的宽高应与窗口的宽高一致，并进入全屏状态」；「对于视频全屏效果，建议采用沉浸式开发」
- 问题：`aspectRatio = w/h` 会让播放容器按视频原始比例在满屏 `Stack` 中居中，9:16 视频在 9:19.5~9:21 的手机上必然上下留黑（正是官方要求避免的形态）；同时 `VideoTab` 里 `@State aspect`（`VideoTab.ets:32`）在 `onRatio`（`:215-217`）里写入但**从未参与布局**，说明「按比例撑满」这条链路只做了一半。
- 建议：视频流场景固定容器为页面尺寸、XComponent `100%x100%`，用 `media.VideoScaleType.VIDEO_SCALE_TYPE_FIT_CROP`（等价 COVER）或引入官方 `AdaptiveVideoSurface` 规则（9:16 → COVER/OVERSCAN，其余 CONTAIN），把 `boxRatio` 限制在横屏播放器页使用；删除未使用的 `aspect` 或让它真正驱动容器尺寸。
- 置信度：中高（规则明确，具体裁剪比例需产品确认；`MultiDeviceLibrary` 未在本仓库引入）。

### P1-3 `setup()` 失败分支未 release 播放器实例；`release()` 漏 unregister `videoSizeChange`

- 位置：`MrdsApp/entry/src/main/ets/view/VideoPlayer.ets:123-138`（catch 里只 `this.engine = null`，未 release）、`MrdsApp/entry/src/main/ets/pages/PlayerPage.ets:205-219`（同型）；`MrdsApp/entry/src/main/ets/media/PlayerEngine.ets:71-75`（注册 `videoSizeChange`）、`:173-190`（`release()` 中 `off` 了 stateChange/timeUpdate/durationUpdate/bufferingUpdate/audioInterrupt/error，**唯独没有 videoSizeChange**）
- 官方要求/示例：文档 `guides/harmonyos-guides/指南/媒体/Media_Kit（媒体服务）/媒体开发指导(ArkTS)/播放/使用AVPlayer播放视频(ArkTS)/使用AVPlayer播放视频(ArkTS)`：「当播放处于 **prepared / playing / paused / completed 状态时，播放引擎处于工作状态，这需要占用系统较多的运行内存。当客户端暂时不使用播放器时，调用 reset() 或 release() 回收内存资源**，做好资源释放。」步骤 7/8 给出 `reset()`→换源、`release()`→销毁的标准流程。参考 API 页：https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-media-avplayer.md
- 问题：
  - `AvPlayerEngine` 在 `attach/load` 之间抛错（HLS 401、m3u8 解析失败、surfaceId 为空等）时，`this.engine` 被置空但底层 `media.AVPlayer` 已经 `createAVPlayer()` 成功且可能已进 `initialized/prepared`，**没有 release** → 播放器实例泄漏（内存占用 + 音频焦点持有）；
  - `VideoPlayer.onUrlChanged`（`:34-45`）与 `aboutToDisappear`（`:61-64`）并发时，`teardown().then(setup)` 里的 `setup` 可能在 `disposed=true` 之后执行——`setup` 有 `disposed` 兜底 release（`:129-132`），但 `engineRef` 抛错路径没有；
  - `release()` 未 `p.off('videoSizeChange')`，属于官方「销毁前解注册」的遗漏（若 player 对象被复用/复用池，会回调到已销毁的页面）。
- 建议：`setup()` 的 catch 中显式 `await engineRef.release()`；`PlayerEngine.release()` 补齐 `p.off('videoSizeChange')`；把「create → attach → load」包成可回滚的事务（失败即 release）。
- 置信度：高（官方对 release 的表述明确，代码路径可静态确认）。

### P1-4 首帧衔接用 `stateChange='playing'` 清封面，未用官方 `startRenderFrame`

- 位置：`MrdsApp/entry/src/main/ets/view/VideoPlayer.ets:94-97`（`onPlaying` 里 `firstFrame = true`）、`:184-195`（`!firstFrame && poster` 显示封面）、`MrdsApp/entry/src/main/ets/media/PlayerEngine.ets:57-70`（stateChange 分发，无 `startRenderFrame`）
- 官方要求/示例：文档 `.../使用AVPlayer播放视频(ArkTS)` 回调表：`startRenderFrame`「用于视频播放，监听视频播放首帧渲染时间。当 AVPlayer **首次起播进入 playing 状态后，等到首帧视频画面被渲染到显示画面时**，将上报该事件。应用通常可以利用此事件上报，**进行视频封面移除，达成封面与视频画面的顺利衔接**。」同表 `videoSizeChange`「用于视频播放，监听视频播放的宽高信息，可用于调整窗口大小、比例」。
- 问题：`playing` 状态在首帧渲染**之前**就可能上报（尤其网络 HLS，`playing` 后还要等首个 TS 分片解码上屏），此时 `firstFrame=true` 立刻移除封面 → 视频流每次切换都会有一次黑帧闪烁；`VideoPlayer` 里 `onVideoSize` 与 `onRatio` 也只在 `videoSizeChange` 时更新，首帧前容器比例是默认 1.78，切换瞬间会有一次尺寸跳变。
- 建议：`PlayerEvents` 增加 `onFirstFrame?: () => void`，`PlayerEngine.load()` 里 `p.on('startRenderFrame', ...)`；`VideoPlayer` 用 `onFirstFrame` 清封面，`onPlaying` 只更新 `playing`。
- 置信度：中高（文档明确建议该用途；实际黑帧时长依赖片源）。

### P1-5 离线队列与本地图片走主线程同步文件 IO（整队列序列化 + 整文件读）

- 位置：
  - `MrdsApp/entry/src/main/ets/service/OfflineService.ets:225-239`（`persist()`：`JSON.stringify(整个 queue)` → `openSync/writeSync/renameSync`）
  - `MrdsApp/entry/src/main/ets/service/OfflineService.ets:177-179`（每 3 张图片 persist 一次）、`:246`（`fs.readTextSync` 读队列）、`:262`（`readTextSync` 读 detail.json）
  - `MrdsApp/entry/src/main/ets/service/ImageLoader.ets:139-162`（`loadLocal`：`statSync` + `readSync` 整读图片字节）
- 官方要求/示例：
  - 文档 `best-practices/best-practices/功能开发/应用框架/数据和文件/多线程操作密集型关系型数据库和文件读写/多线程操作密集型关系型数据库和文件读写`：「在主线程中执行耗时操作将会引起 UI 绘制卡顿，因此…应当尽量避免将耗时的操作放在主线程中执行。」
  - 文档 `best-practices/best-practices/应用质量/功耗/应用功耗优化/前台任务低功耗/前台资源合理使用/视频场景ROM低功耗建议/视频场景ROM低功耗建议`：「**推荐使用异步接口 fileIo.write() 写文件到 ROM**」
  - 文档 `best-practices/best-practices/应用质量/稳定性/稳定性分析/稳定性故障模式说明/应用冻屏故障模式说明/应用主线程阻塞故障模式说明/应用主线程阻塞故障模式说明`：把「同步耗时 I/O 操作」列为 AppFreeze 根因之一。
- 问题：
  - `queue.json` 里存的是**完整 `OfflineJob`（含 `detail.blocks` 全文 + item）**，队列 10 条时每次 `persist()` 都要 stringify + 同步写几百 KB～MB 级 JSON，且发生在 UI 线程（每 3 张图一次）→ 批量离线收藏时明显掉帧，极端情况触发主线程超时；
  - `loadLocal` 在渲染路径（`NetImage.load` → `ImageLoader.loadLocal`）里 `readSync` 整张原图，图集页首屏多图会串行阻塞；
  - 与官方「write 用异步接口」的建议相反。
- 建议：队列**只持久化调度元数据**（`{id,url,status,done,total,title}`），`detail` 依赖已有 `HttpCache`/详情缓存恢复；`persist()` 改 `fs.write`（异步）+ 防抖（如 500ms 合并）；`loadLocal` 改 `fs.read` 异步或直接交给 `Image('file://...')`/`ImageSource.createImageSource(fd)`；重 IO 任务可交 `taskpool`。
- 置信度：高（官方三处均指向同一结论）。

### P1-6 快速失败按 `message` 字符串匹配，而非 `BusinessError.code`；DNS/TLS 失败不触发快切

- 位置：`MrdsApp/entry/src/main/ets/net/HttpClient.ets:89-101`（`lastError.indexOf('Internal error')` / `indexOf('imeout')`）、`:103`（`throw new Error(lastError)` 丢掉 code）；`MrdsApp/entry/src/main/ets/service/SiteService.ets:135-140`（同样的字符串匹配 + `blocked>=2` 中断）
- 官方要求/示例：文档 `@ohos.net.http (数据请求)` 错误码表：`2300003 Invalid URL format`、`2300006 Failed to resolve the host name`、`2300007 Failed to connect to the server`、`2300028 Operation timeout`、`2300047 The number of redirections reaches the maximum allowed`、`2300052 The server returned nothing`、`2300060 Invalid SSL peer certificate or SSH remote key`。参考：https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/js-apis-http.md
- 问题：
  - 依赖英文文案（`Internal error`、`timeout`），系统文案一变即失效；且 `throw new Error(message)` 把 `code` 丢掉，上层再想分类已无信息；
  - DNS 失败（2300006）、连接失败（2300007）、空响应（2300052）、证书/TLS（2300060）都不在快速失败名单里 → 每个不可用 seed 都要吃满 `connectTimeout(10s)+readTimeout(18s)`（`fetchPageQuick` 为 5s+7s），而 `SiteService.request` 的种子列表有 10+ 条（activeBase/routes/baseUrl/SEEDS/generated/MIRRORS），首屏在站点换域时可能串行等数分钟。
- 建议：在 `HttpClient` 内部构造带 `code` 的错误（自定义 `NetError { code, message, url }`），按官方错误码表分类：2300006/2300007/2300028/2300052/2300060/2300047 → **不可达**（立即换线，不重试）；2300003 → 直接判废；其余才重试。`SiteService` 同步改用 code 判 `blocked`。
- 置信度：高（错误码是官方稳定契约）。

### P1-7 `Swiper + ForEach`：`cachedCount` 不生效，且键值掺入当前索引导致每次翻页重建整棵子树

- 位置：`MrdsApp/entry/src/main/ets/view/VideoTab.ets:205-244`（`Swiper` + `ForEach`），`:241`（`.cachedCount(1)`），`:236`（`(item, i) => item.id + (i === this.index ? '_c' : '_p')`）
- 官方要求/示例：
  - 文档 `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/滚动与滑动/Swiper/Swiper`：`cachedCount^8+^`「设置预加载子组件个数…**只在 LazyForEach 和开启了 virtualScroll 开关的 Repeat 中生效**，生效后超出显示及缓存范围的子节点会被释放。」（同表建议「一屏显示一个子组件时 cachedCount 设为 1 或 2」）
  - 文档 `guides/harmonyos-guides/指南/应用框架/ArkUI（方舟UI框架）/UI开发_(ArkTS声明式开发范式)/学习UI范式渲染控制/ForEach_循环渲染/ForEach_循环渲染`「键值生成规则」：「系统会为每个数组元素生成一个**唯一且持久**的键值…**当键值变化时**，ArkUI 框架会视为该数组元素已被替换或修改，并会**基于新的键值创建一个新的组件**」「**不建议在键值中包含数据项索引 index**，这可能会导致渲染结果非预期和渲染性能降低」。
  - 参考：https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-rendering-control-lazyforeach.md
- 问题：
  - `ForEach` 下 `cachedCount(1)` 是空操作：首页 20 条一次性全部构建，每页都创建一个 `NetImage`（含解码与 LRU 占位）→ 视频流首屏内存与构建时间随分页线性增长；
  - 键值由 `this.index` 派生，**每次翻页都有两个条目键值变化**（新当前项 `_p→_c`、旧当前项 `_c→_p`）→ 框架销毁并重建这两棵子树，连带重建 `XComponent`（新 surfaceId）与 `NetImage`（重新走 `ImageLoader`），滑动过程中更容易出现黑帧/丢帧，也让 `VideoPlayer` 的销毁-创建时序更难保证（与 P1-3 叠加）。
- 建议：改用 `LazyForEach` + `IDataSource`（键只取 `item.id`），让 `cachedCount` 真正生效；`VideoPlayer` 不要放在 Swiper 子项里，而是按 `this.index` 绝对定位叠在 Swiper 同层（Swiper 子项只留 `NetImage` 封面），翻页时只切视频源不重建容器。
- 置信度：高（两条官方文档逐字支持）。

---

## P2（可优化 / 健壮性 / 一致性）

### P2-1 `OfflineService.count()` 把 `queue.json` 当成一条离线内容
- 位置：`MrdsApp/entry/src/main/ets/service/OfflineService.ets:293-299`（`fs.listFileSync(dir).length`），对照 `:309-324`（`clear()` 里显式跳过 `queue.json`）、`:221-239`（`queue.json` 首次入队即创建且永不删除）。
- 官方要求：文件目录遍历 API `fs.listFileSync` 返回目录下所有条目（含普通文件）；官方文件管理示例均先判 `stat.isDirectory()` 再计数。
- 问题：只要队列文件存在，「离线 N 条」恒比实际多 1；`size()`（`:301-303`）也把队列文件算进占用。
- 建议：过滤 `queue.json`/`*.tmp` 或只统计 `has(id)` 为真的子目录。
- 置信度：高。

### P2-2 `cancel()` / `clearQueue()` 无法中断正在执行的 job，会留下半成品目录
- 位置：`OfflineService.ets:94-111`（按 id 从数组移除）、`:140-149`（`await cacheJob(job)` 后按 id 找回落点，找不到就跳过清理）、`:157-191`（`cacheJob` 中途失败只 return false）。
- 官方要求：`fs.rmdirSync` 需空目录；官方「删除目录」示例均先递归清理（本文件 `removeDir` 已实现，但成功路径未复用）。
- 问题：运行中取消后，`img/` 已落盘的图片与半成品目录留在 `offline/<id>/`，没有 `detail.json`；`count()` 会计入，`clear()` 才能清掉；`run()` 里「失败也移除队列项」的注释（`:141`）与「保留半成品」的实际行为不一致。
- 建议：`OfflineJob` 增加 `cancelled` 标记，`cacheJob` 每张图前检查；任务结束（成功/失败/取消）统一 `removeDir` 未完成目录，或写入 `state=partial` 供重试。
- 置信度：高。

### P2-3 `DomainResolver` 候选探测串行 await，3 个候选最坏 ~36s
- 位置：`MrdsApp/entry/src/main/ets/service/DomainResolver.ets:211-225`（`for` 循环里逐个 `await DomainResolver.probeContent(...)`），对照 `:150-154`（`probeLinks` 已用 `Promise.all`）。
- 官方要求：`@ohos.net.http` 每个 `HttpRequest` 独立任务、`priority` 可调；官方并发实践建议并发发起而非串行等待（文档 `guides/.../ArkTS并发/应用多线程开发实践/应用多线程开发概述/应用多线程开发概述`：耗时 I/O 型任务应交由并发能力）。
- 问题：`probeContent` 用 `fetchPageQuick`（5s 连接 + 7s 读取），三个候选串行 → 冷启动换线最坏等待约 36s，且 `SiteService.request` 在 `await DomainResolver.routes()` 上是阻塞的。
- 建议：候选改用 `Promise.all` + 整体超时预算（如 8s），任一成功即可 `accept`；或先 `Promise.race` 取最快可用 origin。
- 置信度：高。

### P2-4 `isGateway()` 与 `GATEWAYS` 常量语义冲突（同一域名既当网关又当内容站）
- 位置：`DomainResolver.ets:31-47`（`www.mrds66.com`、`mrds.com`、`ulnvathjr` 被特判为**非**网关），`MrdsApp/entry/src/main/ets/common/SiteConfig.ets:36-43`（`GATEWAYS` 同时包含 `www.mrds66.com`、`mrds.com`）。
- 官方要求：（架构一致性，无直接文档条款）官方「应用架构」建议同一概念只保留一份配置源（`best-practices/.../应用架构`）。
- 问题：同一域名在两个列表里含义相反，`SiteService.ets:120-125` 会把入口域写成 `activeBase`（叠加 P0-1）；后续换域时判断分支容易再次分叉。
- 建议：拆成 `ENTRY_HOSTS`（入口/镜像）与 `GATEWAY_HOSTS`（JS 跳转页）两张表，`isGateway` 只查后者；`activeBase` 只用「探测到内容页的 origin」。
- 置信度：中高。

### P2-5 「回家的路」发布页硬编码且无缓存/超时预算
- 位置：`DomainResolver.ets:17-18`（`HOME_WAY = 'https://anxiety.ulnvathjr.cc/ybml.html'`）、`:175-185`（每次 `fetchRoutes()` 先打它，失败才走网关）。
- 官方要求：`@ohos.net.http` 建议显式设置 `connectTimeout/readTimeout`（本处依赖 `fetchPageQuick` 的 5s/7s）；官方不建议把可变业务地址写死在代码里（应用配置管理实践）。
- 问题：该页是第三方域名，失效时每次冷启动都先付一次 5~12s；地址变更需发版；与 `SiteConfig` 的常量集中原则不符。
- 建议：挪进 `SiteConfig` 并允许远程 `parser.json` 覆盖；成功结果与 `routeList` 同 TTL 缓存，失败记入冷却（复用 `reportFailure`）。
- 置信度：中。

### P2-6 离线目录用远端 id 直接拼路径，缺少字符白名单
- 位置：`OfflineService.ets:159`（`dir + '/' + job.item.id`）、`:258`、`:306`。
- 官方要求：官方文件管理文档建议对来自外部的路径片段做校验，避免越出应用沙箱目录（`guides/.../应用文件访问`）。
- 问题：`item.id` 来自站点 HTML，若出现 `../` 或 `/` 会写到 `offline` 之外（沙箱内仍受限，但目录语义被破坏，`remove`/`clear` 也会误删）。
- 建议：`/^[A-Za-z0-9_-]{1,64}$/` 校验，不合法直接拒绝入队。
- 置信度：中高。

### P2-7 `file://` 路径靠 `substring(7)` 硬切，依赖「三斜杠」写法
- 位置：`MrdsApp/entry/src/main/ets/view/NetImage.ets:63-68`（`loadLocal(this.src.substring(7))`），对照 `OfflineService.ets:269`（`'file://' + images[i].file`，`file` 为 `/data/...`）。
- 官方要求：URI 解析应使用 `@ohos.uri`（`fileUri.getPathFromUri`）等标准接口，而非字符串截断（文档 `harmonyos-references/.../Core_File_Kit/ArkTS_API/@ohos.file.fileuri`）。
- 问题：`file://` 之后必须是 `/` 才等价；一旦某处写成 `file://data/...` 或 `file:/data/...`，`substring(7)` 得到的是相对路径，`accessSync` 直接失败 → 离线图片全白，且失败会被 `NetImage` 吞成「点击重试」。
- 建议：统一存绝对路径，展示层用 `fileUri.getPathFromUri(src)` 解析；或在 `OfflineService.load` 里只写绝对路径（不加 scheme），由 `NetImage` 显式区分「本地绝对路径 / http(s)」。
- 置信度：中高。

### P2-8 进横屏播放器后返回，视频流停在暂停态
- 位置：`MrdsApp/entry/src/main/ets/view/VideoTab.ets:163-176`（`openLandscape()` 里 `this.paused = true` 后 push，无恢复路径）、`:348-357`（`paused` 只由按钮切换）。
- 官方要求：`Swiper`/页面可见性回调语义（`onPageShow`/`onVisibleAreaChange`）用于恢复播放；官方长视频实践同样强调返回页面恢复播放（文档 `best-practices/.../基于AVPlayer播放视频系列开发实践/基于AVPlayer播放视频系列开发实践`）。
- 问题：从横屏播放器返回后，内嵌播放器保持暂停且用户看不到明显原因。
- 建议：`Nav` push 回调/`onPageShow` 里 `paused = false`；或改成「push 前记录，返回后恢复」的一次性标记。
- 置信度：高。

### P2-9 `VideoTab.aspect` 为死状态
- 位置：`VideoTab.ets:32`（声明）、`:215-217`（唯一写入处），全文件无读取。
- 官方要求：ArkTS Code Linter 性能/规范规则建议删除未使用状态变量（文档 `guides/.../Code_Linter代码检查规则/...`），避免每个视频尺寸变更都触发一次无意义 UI 刷新。
- 建议：删除，或按 P1-2 让它真正驱动容器尺寸。
- 置信度：高。

### P2-10 手势 seek/亮度/音量用 `display` 尺寸而非窗口尺寸
- 位置：`MrdsApp/entry/src/main/ets/pages/PlayerPage.ets:389-395`（`display.getDefaultDisplaySync().width/height`）、`:425`、`:431`、`:440`（按其换算位移）。
- 官方要求：文档 `best-practices/.../视频类应用横竖屏切换`：「应使用窗口尺寸对布局进行适配…通过 `window.on('windowSizeChange')` 监听窗口尺寸的变化，建议在 aboutToAppear() 中执行」，并在 `aboutToDisappear()` 里 `off`。
- 问题：分屏/自由窗口/折叠屏展开态下窗口尺寸 ≠ display 尺寸，横滑 seek 的比例换算会偏；旋转后 display 尺寸是屏幕的长短边互换，小窗场景不成立。
- 建议：`aboutToAppear` 里 `on('windowSizeChange')` 缓存 `winW/winH`，`aboutToDisappear` 里 `off`；手势换算统一用这两个值。
- 置信度：中高。

### P2-11 播放失败重试固定 400ms、无错误分类、不区分可重试性
- 位置：`PlayerPage.ets:186-203`（`retries < 2` → `teardown()` → `setTimeout 400ms` → `setup()`）。
- 官方要求：`使用AVPlayer播放视频(ArkTS)`：「如果应用在视频播放器处于**错误状态**时执行操作，系统可能会抛出异常或生成其他未定义的行为」；`error` 回调需在 `url` 之前注册（本工程已满足），重试前应走 `reset()`/`release()` 回到 idle。
- 问题：400ms 固定间隔对网络型错误太短（同一 CDN 抖动会在 800ms 内重试两次后彻底失败）；对「片源 404/鉴权过期」这类不可重试错误白跑两轮；`error` 面板只在 `retries>=2` 后出现。
- 建议：按 `BusinessError.code`（媒体错误码）区分可重试/不可重试；退避 800ms→2000ms；重试前 `Diag` 记录 url 与 code。
- 置信度：中。

### P2-12 `PlayerEngine` 的 async API 全部丢弃 Promise 拒绝；`prepare()` 在 stateChange 回调里裸调
- 位置：`MrdsApp/entry/src/main/ets/media/PlayerEngine.ets:57-69`（`p.surfaceId = ...; p.prepare();` 无 then/catch）、`:123-158`（`play/pause/seek/setSpeed` 均忽略返回的 Promise）。
- 官方要求：`使用AVPlayer播放视频(ArkTS)` 的每个示例都带错误处理：`avPlayer.prepare((err) => {...})`、`avPlayer.play().then(..., (err: BusinessError) => ...)`、`avPlayer.pause((err) => ...)`。
- 问题：`prepare()` 失败（surfaceId 无效、编码不支持）会产生**未捕获的 Promise 拒绝**，页面侧收不到 `onError`，表现为「一直转圈」；`seek` 失败无日志，`PlayerPage` 的进度条会与实际位置不一致。
- 建议：`prepare/play/pause/seek/setSpeed` 全部 `.catch((e: BusinessError) => this.events.onError(...))`；`prepare` 失败时切到 error 事件让页面走重试面板。
- 置信度：高。

---

## 与官方对齐的部分（无需改动，可作为后续回归基线）

1. **每请求一实例 + 用完销毁**：`HttpClient.ets:157-198` 每次 `http.createHttp()`，`finally { request.destroy() }`，符合官方示例的 HttpRequest 使用模式（文档 `@ohos.net.http (数据请求)`）。
2. **显式超时与 IPv4 限定**：`HttpClient.ets:174-184` 设 `connectTimeout/readTimeout/usingCache:false/addressFamily: ON_V4`；`AddressFamily^15+^` 官方定义「仅解析 IPv4，忽略 IPv6」与注释「设备侧 IPv6 到 CloudFront 偶发 TLS 重置」的动机一致。
3. **代理配置形态正确**：`usingProxy` 传 `connection.HttpProxy{host,port,exclusionList}`（`HttpClient.ets:185-192`、`ImageLoader.ets:276-283`），符合官方 `usingProxy^10+^` 支持 `boolean | HttpProxy` 的定义（API 22+ 才支持用户名密码，本工程未使用，无兼容问题）。
4. **条件请求与 304 复用**：`HttpClient.ets:112-149` 用 `If-None-Match`/`If-Modified-Since` + 304 回用本地内容 + 失败 24h 回退，符合 HTTP 缓存语义与官方 HTTP 缓存实践。
5. **AVPlayer 监听注册顺序**：`PlayerEngine.ets:57-98` 先 `on('stateChange')`/`on('error')` 等再设 `p.url`，与官方「必要事件需在 idle 状态下、未调用设置资源接口前完成设置监听」完全一致。
6. **surfaceId 在 `initialized` 状态设置后 `prepare()`**：`PlayerEngine.ets:58-60`，与官方步骤 3→4→5 的顺序一致。
7. **prepared 后设缩放/音量/倍速**：`PlayerPage.ets:136-151`（`applyFit()` 在 `onPrepared`）、`PlayerEngine.setScaleMode` 用 `media.VideoScaleType`，符合「prepared 状态可设置缩放模式」。
8. **音频焦点处理**：`PlayerEngine.ets:91-121` 监听 `audioInterrupt` 并对 PAUSE/RESUME/DUCK/UNDUCK 分别处理，符合官方「建议主动监听音频打断事件」。
9. **XComponent 不在 SURFACE 上绑手势**：`PlayerPage.ets:474-526` 把手势放在同级 `Row`，避开官方列出的 SURFACE 不支持属性清单（`gesture/parallelGesture/priorityGesture/background/animation/clip/...`）。
10. **沉浸式全屏**：`PlayerPage.ets:472-597` 用 `HdsNavDestination().hideTitleBar(true).ignoreLayoutSafeArea([SYSTEM],[TOP,BOTTOM])` + 内容 100%，与官方「组件级沉浸方案：`.ignoreLayoutSafeArea().height(LayoutPolicy.matchParent)`」一致。
11. **退出播放器恢复方向 + 关常亮**：`PlayerPage.ets:87-104` 在 `aboutToDisappear` 里 `setWindowKeepScreenOn(false)` 并恢复方向，方向恢复本身是官方明确要求的动作（枚举选择问题见 P1-1）。
12. **只有当前页创建 AVPlayer**：`VideoTab.ets:208` 用 `i === this.index && active` 收敛，符合「不在用的播放器应 release/不创建」的资源建议。
13. **文件原子写**：`OfflineService.ets:230-235`、`ImageLoader.ets:124-131` 先写 `.tmp` 再 `renameSync`，符合官方「先写临时文件再改名保证完整性」的示例写法。
14. **目录先建后用**：`OfflineService.ets:38-41`、`:161-166` 逐级 `accessSync`+`mkdirSync`，与官方 `fs.mkdirSync` 示例一致。
15. **Swiper 基本参数**：`VideoTab.ets:238-244` `vertical(true)/loop(false)/indicator(false)/onChange`，与官方「一屏一子组件」短视频轮播用法一致（缓存与键值问题见 P1-7）。

---

## 不建议改（避免引入新风险）

1. **不要**为了「让 Swiper 收到滑动」而在 `XComponent(SURFACE)` 上绑 `gesture/parallelGesture`：官方明确 SURFACE 类型不支持 `gesture/priorityGesture/parallelGesture`（以及 `background/clip/animation/renderGroup/...`），加了不生效还会误判为失效原因。
2. **不要**把 `VideoPlayer` 换回 `Video` 组件：本项目需要 m3u8(AES-128 HLS) + 自定义手势 + 倍速/续播，`Video` 组件扩展能力不足，官方文档也把两者定位为「AVPlayer 功能完善 / Video 扩展弱」。
3. **不要**用 module.json5 全局 `"orientation": "portrait"` 来修「返回后仍横屏」：那会把平板/折叠屏/桌面模式的横屏体验一起锁死；应按 P1-1 在页面级用 `USER_ROTATION_*` 处理。
4. **不要**给 `XComponent` 的 `id` 改成随 `index` 变化：`id` 官方定义为「组件的唯一标识」（≤128 字符），频繁变化会让日志/trace 与 `getXComponentSurfaceId` 的对应关系失效；按 P1-7 把播放器移出 Swiper 子项才是根因解法。
5. **不要**把 `usingCache` 打开去替代 `HttpCache`：官方 `usingCache` 是「跟随当前进程生效、新缓存替换旧缓存」的进程级缓存，没有 ETag 校验与 24h 离线回退能力，替换会丢掉离线可读。
6. **不要**把 `ImageLoader` 的 AES 解密搬进 `taskpool`：`cryptoFramework` 的 `SymKey/Cipher` 对象不可跨线程传递，跨线程序列化开销大于解密本身；慢的是 IO，按 P1-5 改成异步 IO 即可。
7. **不要**在 `Swiper` 里保留 `SwiperController.changeIndex()` 的同时再给 `Swiper` 绑 `index` 双向同步：`changeIndex` 与 `@State index` 已能覆盖需求，双通道会在 `onChange` 与按钮切换之间产生竞争（`VideoTab.ets:156-161/242-244` 现有组合是可用的）。
8. **不要**为 `PlayerPage` 的 `HdsNavDestination` 打开系统标题栏/安全区：`ignoreLayoutSafeArea` 是官方沉浸方案的前提，打开会破坏全屏观感。

---

## 文档索引（本次引用）

| 用途 | 文档 ID（`devecocli docs read` 可直接打开） | 官方链接 |
| --- | --- | --- |
| AVPlayer 播视频全流程/回调表 | `guides/harmonyos-guides/指南/媒体/Media_Kit（媒体服务）/媒体开发指导(ArkTS)/播放/使用AVPlayer播放视频(ArkTS)/使用AVPlayer播放视频(ArkTS)` | https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-media-avplayer.md |
| http 选项与错误码 | `harmonyos-references/harmonyos-references/API参考/系统/网络/Network_Kit（网络服务）/ArkTS_API/@ohos.net.http_(数据请求)/@ohos.net.http_(数据请求)` | https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/js-apis-http.md |
| window Orientation 枚举 | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS_API/窗口管理/@ohos.window_(窗口)/Enums/Enums` | https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/arkts-apis-window-window.md |
| 横竖屏切换最佳实践 | `best-practices/best-practices/场景化开发/行业场景解决方案/影音娱乐/视频类应用横竖屏切换/视频类应用横竖屏切换` | https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-develop-apply-immersive-effects.md |
| 短视频沉浸/自适应缩放 | `best-practices/best-practices/场景化开发/行业场景解决方案/影音娱乐/全屏短视频自适应缩放和沉浸/全屏短视频自适应缩放和沉浸` | https://gitcode.com/HarmonyOS_Samples/MultiDeviceLibrary |
| HitTestMode 枚举 | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/公共定义/枚举说明/枚举说明` | https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ts-appendix-enums.md |
| hitTestBehavior 属性 | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/通用属性/交互属性/触摸交互控制/触摸测试控制/触摸测试控制` | https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ts-universal-attributes-hit-test-behavior.md |
| Swiper/`cachedCount` | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/滚动与滑动/Swiper/Swiper` | https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-rendering-control-lazyforeach.md |
| ForEach 键值规则 | `guides/harmonyos-guides/指南/应用框架/ArkUI（方舟UI框架）/UI开发_(ArkTS声明式开发范式)/学习UI范式渲染控制/ForEach_循环渲染/ForEach_循环渲染` | https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-rendering-control-foreach.md |
| XComponent 回调/属性限制 | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/渲染绘制/XComponent/XComponent` | https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ts-basic-components-xcomponent.md |
| XComponent 渲染问题定位 | `best-practices/best-practices/场景化开发/行业场景解决方案/拍摄美化/XComponent图形渲染常见问题定位指导/XComponent图形渲染常见问题定位指导` | https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/napi-xcomponent-guidelines.md |
| 主线程文件/数据库并发 | `best-practices/best-practices/功能开发/应用框架/数据和文件/多线程操作密集型关系型数据库和文件读写/多线程操作密集型关系型数据库和文件读写` | — |
| 视频场景 ROM 写盘建议 | `best-practices/best-practices/应用质量/功耗/应用功耗优化/前台任务低功耗/前台资源合理使用/视频场景ROM低功耗建议/视频场景ROM低功耗建议` | — |
| 主线程阻塞（AppFreeze） | `best-practices/best-practices/应用质量/稳定性/稳定性分析/稳定性故障模式说明/应用冻屏故障模式说明/应用主线程阻塞故障模式说明/应用主线程阻塞故障模式说明` | — |
| AppStorage 使用与限制 | `guides/harmonyos-guides/指南/应用框架/ArkUI（方舟UI框架）/UI开发_(ArkTS声明式开发范式)/学习UI范式状态管理/状态管理（V1）/管理应用拥有的状态/AppStorage_应用全局的UI状态存储/AppStorage_应用全局的UI状态存储` | https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/arkts-appstorage.md |

> 备注：`devecocli docs` 提示本地知识库有新版本（1.3.10）。本报告的结论基于当前已安装版本；如需复核 API 26.0.0 新增项（例如 `http.reuseConnections/inactivityMs/usingSocks5Proxy`、`OrientationExecutionResult`），可先 `devecocli docs update` 再复读上表文档。另：`OrientationExecutionResult`（26.0.0）可用于校验 `setPreferredOrientation` 是否真正生效，P1-1 修复时可一并接入。

---

## 复现与验证建议（不改代码即可做）

1. **P0-1**：把 `HttpClient.fetchPage` 指向一个 302 到其它域的地址（如 `https://mrdsy9.com/`），打印 `r.url` 与 `resp.header['location']`，可看到 `r.url` 仍是入口域而 html 已是目标内容。
2. **P0-2**：真机上从视频底部控制条区域起手快速上滑，对比从画面中部起手；若底部区域不翻页，即验证 `None` 未阻断后代命中。
3. **P1-1**：进入横屏播放器→返回→旋转设备，观察首页是否不再跟随传感器（`PORTRAIT` 已锁死整个应用窗口）。
4. **P1-5**：一次入队 10 条含 30 张图的详情，用 DevEco Profiler 抓主线程帧，观察 `persist()` 同步写期间的掉帧与 `Parse JSON` 热点。
5. **P1-7**：在 `VideoTab` 的 `ForEach` itemGenerator 首行加日志，翻页时可见旧/新当前项均被重新创建（键值 `_c/_p` 变化）。
