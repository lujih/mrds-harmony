# 第四轮官方口径审查：短视频/手势/方向/离线/下载/发布

- 项目：MrdsApp（`E:\workspace\mrds`）
- 审查快照：**commit `c38e6eb` fix(1.6.11)**，工作区干净；`versionName 1.6.11` / `versionCode 1000022`（`version.json:2-3`、`SiteConfig.ets:101`）
- 构建：`targetSdkVersion 26.0.0` / `compatibleSdkVersion 6.1.0(23)`（`build-profile.json5:22-23`）
- 审查人：harmony-docs3（Team / task-11），2026-11-12
- 取证：`devecocli docs search / docs read <documentId>`，每条附 documentId；索引见 §7（D1–D31）。**只读源码，只写本文件，未 git commit。**

> **审查期间工作区发生并发变更（重要）**
> 开始时 HEAD 为 `f9094b0`、工作区干净；审查中途另一会话连续提交，落到 `c38e6eb`（1.6.11，提交信息：restore detail video / store bump / **portrait exit** / **bg pause** / **offline fallback**），并新增了已跟踪的 `VideoDownloadService.ets`（AVDownloaderManager 离线视频）。**本报告全部结论基于 `c38e6eb` 快照**，并据此撤回了审查早期针对 `f9094b0` 的两条判断：
> - `SiteService.loadDetail` 已改为 `request(path, true, false)`（`:386`）→ 早期"HttpCache 回退顶掉离线副本"已修，不再列为 P0；
> - `EntryAbility` 已加 `onBackground/onForeground` 广播（`:126-134`）→ "退后台不暂停"已修，不再列为 P1。
>
> **注意**：`c38e6eb` 已把本文件的**早期草稿**（基于 `f9094b0`、含已失效的"HttpCache 回退"P0）扫进了提交；**工作区当前版本才是基于 `c38e6eb` 的修订版**，请以工作区为准合并/再提交（本次审查不执行 git commit）。

---

## 0. 结论摘要

| 级别 | 数量 |
|---|---|
| **P0** | **1** |
| **P1** | **7** |
| **P2** | **8** |

**一句话**：1.6.11 把离线视频"下载"做完了（AVDownloaderManager，符合 API 26 官方能力），但**播放侧没接线**——下载完成后应用内无法播放、只能导出；同时 `finish()` 在 UI 线程同步复制整个视频目录，下载完成瞬间必卡。方向与手势侧，本轮把 `USER_ROTATION_PORTRAIT` 退成了固定 `PORTRAIT`（官方口径是前者），预接力仍是 `onChange`-only，72% 遮挡层与自适应比例耦合导致横屏视频控件不可点。

---

## 1. P0

### P0-1 离线视频"下载得到、应用内播不了"：`videoDir` 从未传入，`PlayerEngine.loadDirectory()` 无任何调用者

**位置（`c38e6eb`）**
- `MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets:432-464` `finish()`：下载完成后把系统缓存目录复制到 `filesDir/videos/<itemId>`，写 `t.dir`、`t.status`/`progress`
- `MrdsApp/entry/src/main/ets/media/PlayerEngine.ets:29`、`:61-73`：新增 `loadDirectory(dir)`（`media.createMediaSourceWithDirectory(dir)`）——**全仓无调用者**（`grep loadDirectory` 只命中定义处）
- `MrdsApp/entry/src/main/ets/pages/PlayerPage.ets:46`、`:85`、`:137`：`videoDir` 只参与**空值判断**；`:217` 仍是 `await engine.load(this.url);`，**没有 `videoDir` 分支**
- `MrdsApp/entry/src/main/ets/model/Nav.ets:28`：`PlayerParams.videoDir` 字段存在，但调用方从不赋值
- `MrdsApp/entry/src/main/ets/pages/DetailPage.ets:110`：`showToast('离线内容不支持视频播放')` 直接 return；`:114-120` 构造 `PlayerParams` 时**未设置 `videoDir`**
- `MrdsApp/entry/src/main/ets/service/VideoDownloadService.ets:388-407` `exportVideo()`：唯一的"消费"路径是导出到用户选择的目录

**现象**：用户下载一条视频 → 任务完成（`completed`）→ 回到详情页点播放 → 走 `DetailPage:110` 的"不支持"提示；`PlayerPage` 即使拿到空 `videoDir`，`setup()` 前置检查通过（`url==='' && videoDir!==''` 才放行），随后 `engine.load('')` 在 `PlayerEngine.load` 里因 `url.length===0` 直接 return（`:52-55`）→ **永远没有 prepared，永久转圈**。

**官方要求**
- D10 `Interface (AVDownloaderManager)`：离线下载的用途是「适用于需要在应用内支持**流媒体资源离线缓存、实现无网络环境下播放**等场景」。
- D9 `使用AVPlayer设置播放URL(ArkTS)`：本地/沙箱媒体必须走 `fdSrc`、`fd://` 或（26.0.0 起）目录媒体源；`url` 只支持 `fd:// / http / https / HLS(http|https)`。
- D32 `Functions`：`media.createMediaSourceWithDirectory(path: string): Promise<MediaSource | undefined>`（26.0.0+）——**官方就是为"把下载目录交给播放器"设计的**（示例路径在 `…/media/cache/` 下），本仓库已正确调用它，但没有接到 UI 上。
- D11/D15：离线播放同样受"前台/后台"与媒体会话规范约束（本地播放不涉及 AVSession，但退后台仍需暂停，已由 `EntryAbility:126-134` 处理）。

**建议（最小改动，当天可完成）**
1. `DetailPage.openPlayer()`：`params.videoDir = VideoDownloadService.dirOf(this.itemId);`（`dirOf` 已存在，`:106-114`），并删掉 `:110` 的"不支持"早退，改为"本地播放"角标。
2. `PlayerPage.setup()`：按 `videoDir` 分支
   ```ts
   if (this.videoDir.length > 0) { await engine.loadDirectory(this.videoDir); }
   else { await engine.load(this.url); }
   ```
   并让 `teardown()`/错误重试走同一分支（现在 `:197-204` 的 retry 只重调 `setup()`，分支化后自然覆盖）。
3. `VideoPlayer` 内嵌播放器（详情页顶部）如需支持离线，同理加 `sourceDir`（该 prop 目前是死参数，见 P2-7）。
4. 回归用例：飞行模式 → 打开已下载条目 → 应直接本地起播（`firstFrame` 置 true）。

**置信度**：高（调用链断点明确：`grep loadDirectory` 零调用 + `DetailPage:110` 显式拒绝）。

---

## 2. P1

### P1-1 `finish()` 在 UI 线程同步递归复制整棵视频目录（在线程上搬几十~几百 MB）

**位置**：`VideoDownloadService.ets:432-464`（`finish`）→ `:466-481`（`copyDir`，逐文件 `fs.copyFileSync`）→ `:483-499`（`removeDir` 同步删）；触发点在 `onStatusChange` 回调（`:58-77`，主线程）与 2s 轮询 `poll()`（`:506-557`）。
另外 `onProgressChange` 回调里每 500ms 级触发 `persist()`（`:41-57`、`:615-624`，同步写整份 `tasks.json`）。

**官方要求**
- D23 `主线程耗时操作优化`：「有效避免主线程执行冗余与易耗时操作…防止阻塞 UI 渲染，引发界面卡顿」。
- D24 `多线程操作密集型关系型数据库和文件读写`：「**在主线程中执行耗时操作将会引起 UI 绘制卡顿，因此…尽量避免将耗时的操作放在主线程中执行**」。
- D25 `应用主线程阻塞故障模式说明`：把「**同步耗时 I/O 操作**」列为 AppFreeze 根因之一（另有"执行耗时操作"）。

**影响**：一条 5–10 分钟 720p 视频 ≈50–150MB、多分片文件 → 完成瞬间主线程连续 `copyFileSync`，UI 必冻；弱机可能触发 AppFreeze 弹窗。官方 26.0.0 也提供了"完成后搬到持久目录"的建议（D10），但**没有**要求同步搬。

**建议**：`finish()` 改为异步任务（`taskpool`/`@ohos.taskpool` 或 `fs.copyDir` 异步 API + `await`），复制期间 UI 显示"整理中"；`persist()` 做 500ms 去抖 + 异步写；`poll()` 仅在状态真正变化时写盘。

**置信度**：高。

---

### P1-2 自研"缓存目录 ts 合并 + AES 解密"依赖未文档化的系统缓存布局，且可能二次解密

**位置**：`VideoDownloadService.ets:154-193`（`mergedPath`：递归找 `.ts`、按文件名尾号排序、累加密文体积判断"已合并"）、`:195-235`（`readKey`：从缓存里的 m3u8 抓 `URI=`/`IV=`，读 `key.bin` 或联网取 key）、`:317-351`（`appendDecrypted`：对每个分片做 `AES128|CBC|PKCS7` 解密后拼接）、`:361-385`（`collectTs`/`tsIndex`）。

**官方要求**
- D10 `Interface (AVDownloaderManager)` 说明：「离线下载任务的**缓存路径由系统分配，不支持开发者自定义**」——文档**未承诺**缓存目录内部是 `.m3u8 + .ts` 结构、也未承诺分片保持 HLS 原始加密态。
- D32 `Functions`：官方给出的"本地目录播放"唯一入口是 `createMediaSourceWithDirectory(path)`（把目录直接交给 AVPlayer，由系统解封装/解密）。
- 上一轮 D9 已确认：AVPlayer 自身支持 HLS/AES-128 网络播放；本地 HLS 只给了"本地 m3u8 → **在线**分片"的场景。

**风险**
1. 若系统缓存已是解密后的数据（AVPlayer 能直接播 → 说明它解得开），`appendDecrypted` 再解一次会**破坏数据**（当前 catch 分支 `:347-350` 会把密文原样写入，产生"看起来成功但播放花屏/无时长"的假产物）。
2. 分片命名依赖"尾部数字"排序（`tsIndex`），系统若改成哈希名/单文件封装，合并顺序全错。
3. `mergedPath` 用 `out.size > expected*0.9` 判断"是否已合并"（`:166-173`），`expected` 是**密文**总长；加密与明文体积差、PKCS7 填充都会让该启发式误判。
4. `readKey` 通过 `fs.readTextSync` 读缓存 m3u8（`key.bin` 也是自造文件名），这些文件是否存在于系统缓存目录**完全取决于实现细节**。

**建议**：导出/合并功能要么**去掉**（官方口径下"离线播放"已由 `createMediaSourceWithDirectory` 满足，用户不需要 .ts），要么改成"下载前自己抓 m3u8 + 分片 + key 自己保存"的**应用自管目录**（那时布局由自己定义，才谈得上合并）。不要在系统缓存目录上做结构假设。

**置信度**：高（"未文档化"可证；"是否已解密"需真机验证）。

---

### P1-3 竖屏侧用固定 `PORTRAIT` 替代官方 `USER_ROTATION_PORTRAIT`：退出全屏后应用被**永久锁竖屏**（平板同样锁死）

**位置**
- `PlayerPage.ets:103`（`aboutToDisappear` 恢复）→ `window.Orientation.PORTRAIT`
- `PlayerPage.ets:120-121`（进入播放页，非横屏分支）→ `PORTRAIT`
- `PlayerPage.ets:329`（页内"旋转"按钮回到竖屏）→ `PORTRAIT`
（`c38e6eb` 提交信息称 "portrait exit"，即有意为之）

**官方要求**
- D2 `视频类应用横竖屏切换`「设置为竖屏时」：「对应窗口显示方向设置为 **USER_ROTATION_PORTRAIT** 模式，将窗口临时旋转到竖屏」，并强调「如果在进入视频播放页时手动调用此接口，将窗口旋转至横屏，那么**在退出页面时也应调用此接口，将窗口恢复为竖屏**」。
- D20 `窗口旋转`：方向类型分四类 —— **固定方向类型**（`PORTRAIT` 等）「通常用于设置应用固定在设备的一个方向显示，如游戏类应用。**不论用户如何握持设备，应用的显示方向均不会变化**」；**临时方向类型**（`USER_ROTATION_*`）「调用时临时旋转到竖屏/横屏，之后**跟随传感器**自动旋转，受控制中心的旋转开关控制」；并明确「如果应用希望在直板机上支持自动旋转，且可以锁定到当前方向，则**推荐优先使用 USER_ROTATION 类型的旋转策略**」。
- D21 `module.json5配置文件`：`orientation` 字段语义是「UIAbility 组件**启动时**的方向」，运行时可被 `setPreferredOrientation` 覆盖。

**影响**：从全屏返回后（以及页内点"竖屏"后），应用被设为**固定竖屏**：用户横握手机不再有任何响应、平板/折叠展开态也被锁在竖屏（叠加重 P2-4）。同时 `PORTRAIT` 不受控制中心旋转锁定语义约束，与 `USER_ROTATION_LANDSCAPE`（临时+受控）形成不对称。

**建议**：三处统一改为 `window.Orientation.USER_ROTATION_PORTRAIT`。若要"退出后彻底固定竖屏"，官方做法是 `module.json5` 的 `orientation: "portrait"` 作为**启动默认**（已配置，`:39`），而不是在运行时把窗口钉成 `PORTRAIT`。

**置信度**：高。

---

### P1-4 官方"播放预接力"仍未恢复：只有 `onChange`，没有 `onAnimationStart`

**位置**：`VideoTab.ets:360-363`（`.curve(Curve.Ease).duration(300).onChange(...)`），`this.index` 只在 `onSwiperChange` 里更新（`:244-249`），而目标页起播条件 `autoStart: i === this.index`（`:321`）。

**官方要求**
- D1 `在线短视频流畅切换`：「**在收到 AnimationStart 回调时开始播放**，而不是在动效结束后再播放」「在 onAnimationStart 阶段更新当前窗口索引 curIndex，开始播放下一个视频，实现预接力播放」；指标「以用户滑动屏幕后**抬手**为起点…起播时延**不超过 230ms**」。
- D3 `基于Video组件播放短视频`「自动连播」第 2 条：同样要求「在 Swiper 的 **onAnimationStart()** 回调中更新视频索引值」。

**影响**：起播被推迟到 300ms 动画**结束**之后，官方 230ms 指标不可能达成；`cachedCount(1)` 预先 prepared 的播放器只在"最后一刻"才 `play()`。

**建议**：`onAnimationStart` 只做索引（不动数据源），`onChange` 保留 `notifyChange/prepare/loadMore`：
```ts
.onAnimationStart((index: number, targetIndex: number) => { this.index = targetIndex; })
.onChange((index: number) => { this.onSwiperChange(index); })
```
`onSwiperChange` 已有 `index === this.index` 幂等早退（`:245`），双触发安全。

**置信度**：高。

---

### P1-5 72% 遮挡层与"视频按 `aspectRatio` 自适应高度"耦合：横屏（16:9）视频的控制条落在遮挡区内不可点，且同屏两套翻页

**位置**
- `VideoTab.ets:369-389`：`Row().height('72%').position({x:0,y:0}).gesture(PanGesture{Vertical,distance:20})`，**未设 `hitTestBehavior`**（默认 `Default`）
- `VideoTab.ets:313-347`：`videoPage` 用 `Stack({alignContent: Center})` 居中视频；`VideoPlayer.ets:314-320`：`.width('100%').aspectRatio(this.boxRatio)`；`VideoPlayer.ets:110`：横屏 `boxRatio≈1.78`、竖屏钳到 `0.62`
- `VideoPlayer.ets:268-312`：控制条贴视频容器底部（40vp）

**官方要求**
- D5/D6（hitTestMode）：`Default` = 「自身及子节点响应触摸测试，但**阻塞兄弟节点**的触摸测试」；`Transparent` = 不阻塞兄弟节点；「只有给显示在最上层的节点设置 `Transparent` 时，才能使显示在下层的节点触发触摸测试」。
- D22 `多层级手势事件`：「在未显式声明的情况下…**同一时间只会有一个手势响应**」；可通过 **`responseRegion`（触摸热区）**、`hitTestBehavior`、`priorityGesture`/`parallelGesture` **显式声明**竞争关系。
- D4 `Swiper`：「Swiper 组件**通过内置的 PanGesture** 拖动手势实现滑动轮播效果」「`disableSwipe` 设为 true 时禁用该手势监听」。

**几何核算（360×800vp 直板机）**：竖屏视频 `boxRatio=0.62` → 视频高≈581vp、底边≈690vp（86%），控制条 81%–86% → **在 72% 之外，可点**；横屏视频 `boxRatio=1.78` → 视频高≈202vp、底边≈501vp（62.6%），控制条 57.6%–62.6% → **落在 72% 遮挡区内**，被 `Default` 层阻塞 → 播放键/进度条全失效。
另：72% 内是自研 Pan（阈值 60vp、无跟手/无速度），28% 内是 Swiper 原生拖动（跟手 + 官方 300ms Ease）→ 同屏两种手感。

**建议**
- 首选：删掉该层的 `PanGesture`，让 Swiper 接手势（官方方案），顶层控件用 `Default` 拦住即可；若担心视频内控件吃滑动，用 `responseRegion` 把控制条热区与滑动手势分开（D22 的官方手段）。
- 次选（保留自研）：该层设 `hitTestBehavior(HitTestMode.Transparent)` + Swiper `.disableSwipe(true)`，区域改为按 `VideoPlayer` 实际布局矩形（`onAreaChange` 取 y/height）动态计算，而不是固定 72%。

**置信度**：高（几何 + 语义）；中（真机手感）。

---

### P1-6 播放页控制条 `hitTestBehavior.Transparent` 把点击透传给下层手势层（点控件顺手关掉控制条）——第三轮 P1-7 仍未修

**位置**
- `PlayerPage.ets:555-575`：top/bottom 控制条容器都是 **100% 全屏**，且都 `hitTestBehavior(HitTestMode.Transparent)`（`:563`、`:572`）
- `PlayerPage.ets:490-533`：下层手势层 `Row(...)` 带 `.onClick(() => { this.toggleCtrl(); })`（`:510-511`）
- `PlayerPage.ets:336` `toggleCtrl()`：`this.showCtrl = !this.showCtrl`

**官方要求**：D5/D22 —— `Transparent` = 「自身和子节点均响应触摸测试，**不会阻塞兄弟节点和祖先节点**」；要"上层响应、不透传下层"应使用默认 `Default`（阻塞兄弟节点）。

**影响**：点「倍速/适应/锁/旋转/播放」任一控件，事件同时命中下层 `onClick` → `toggleCtrl()` → 控制条整条消失。

**建议**：控制条容器去掉 `Transparent`；"点空白收起/展开"改用一个位于控制条**之下**的独立全屏点击层。

**置信度**：中高。

---

### P1-7 release 构建仍是**自动/调试签名**（`debugKey` + 默认 `.p7b`），无法上架且会与市场包冲突

**位置**：`MrdsApp/build-profile.json5:3-16`（`signingConfigs[0].material.keyAlias: 'debugKey'`、`profile: …/default_MrdsApp_*.p7b`）；`:19-23`（`products[0].signingConfig: 'default'`）；`:36-41`（`buildModeSet` 含 release，但无 release 签名配置）。

**官方要求**
- D26 `发布应用（DevEco Windows 版）`：「…应用/元服务**上架到 AppGallery Connect（AGC）必须通过签名校验**。因此，您需要使用**发布证书和 Profile 文件**对应用/元服务进行签名后才能发布。」
- D27 `安装应用时提示"安装失败，请重试"`：「**调试证书**：用于调试场景；**发布证书**：用于发布场景…本地存在包名相同但签名不同的应用（含**自动签名**）会导致安装失败。」
- D29 `编译HAP时签名过期问题如何解决`：「**自动签名仅适用于部分调试场景**…跨设备调试、跨应用调试、断网调试、申请 ACL 权限、多用户共享密钥时**必须使用手动签名**。」
- D28 `使用发布证书打release包未成功的解决方案`：选 release mode 但产物是 debug 包 → 检查 `signingConfigs` 是否切到发布证书。

**建议**：`devecocli signature generate --type release`（写入 `<product>_release`），发布前把 `products[*].signingConfig` 指向 release 配置；`scripts/gen_dist.mjs` 增加"产物签名类型"校验，避免 dist 里混入 debug 包。

**置信度**：高。

---

## 3. P2

### P2-1 离线/下载链路仍在 UI 线程做同步 IO（非复制类）
`VideoDownloadService.ets:605`（`load()` `readTextSync`，启动时）、`:615-624`（`persist()` 同步写，被 `onProgressChange`/`poll` 每 500ms–2s 调用）、`:202`（`readKey` `readTextSync`）；`OfflineService.ets:285`（`load()`）、`:248-262`（`persist()`）、`:396-401`（`writeText`，被 `DetailPage.ets:149` 在 UI 线程的失败分支调用）。
官方：D23/D24/D25（同上 P1-1）。建议统一异步 + 去抖。**置信度**：高。

### P2-2 `allowsCellularAccess(true)` 无条件放开蜂窝下载
`VideoDownloadService.ets:78`。官方 D10：`allowsCellularAccess` 说明「**默认情况下仅在 Wi-Fi 环境下进行下载**。如果设置不允许在蜂窝网络下载，但网络环境为蜂窝网络时，下载任务将暂停等待 Wi-Fi 环境可用」。
→ 建议默认保持 Wi-Fi（不调用即默认），设置页给"允许蜂窝下载"开关，并在 `enqueue` 前提示流量。**置信度**：高。

### P2-3 下载任务生命周期：无 `release()`、无参数 `removeDownloadTask()` 清残留、重启后无恢复策略
`VideoDownloadService.ets:32-86`（`init` 只 `load()` 本地 `tasks.json`，不清理不存在的 taskId）、`:409-430`（`remove` 只删单条）、全仓无 `release()` 调用；`pauseDownloadTask`/`resumeDownloadTask` 未使用。
官方 D10：`release()`「调用此方法后，**所有下载任务将被停止并移除**」；任务状态仅在本 manager 实例内可查；缓存目录「**可能因配额超限、系统空间不足或用户操作被系统清理**」。
→ 建议：`init` 里先 `removeDownloadTask()`（无参=全部）再重建；把 `queued/running` 的旧任务标为 `stale` 并提供"重新下载"；退出/低内存时 `release()` 并把已完成的目录留在 `filesDir`。**置信度**：高。

### P2-4 `progress` 单位混用
`getTaskProgress`（`:527`）与 `onProgressChange`（`:41-46`）给的进度与 `finish()` 里 `t.progress = 1`（`:446`）不是同一量纲；`publish()` 直接透给 UI（`:588`）。
官方 D10 `onProgressChange`：「当下载进度相比上次变化**超过 1%**…触发」→ 语义是百分比。建议统一归一化（0–1 或 0–100）并在设置页按同一量纲渲染。**置信度**：中高（需真机打印实际值）。

### P2-5 `deviceTypes` 含 tablet，但 `orientation: "portrait"` 会把平板/折叠展开态一起锁竖屏
`module.json5:7-10`、`:39`。官方 D20：`UNSPECIFIED` 时「**平板上支持旋转到四个方向**」；D2：「在平板和折叠屏展开态默认为可旋转应用，建议配置 **follow_desktop**」。
→ 若产品接受平板也竖屏，请在 CHANGELOG 写明；否则改用 `follow_desktop`。**置信度**：高。

### P2-6 `window.getLastWindow()` 可能返回**非主窗口**，此时旋转策略"不生效且不报错"
`PlayerPage.ets:112`。官方 D20：「**仅主窗口支持设置旋转策略**，对非主窗口设置旋转策略**不生效不报错**」。
→ 建议 `ctx.windowStage.getMainWindowSync()`（D2 官方示例即此法）。**置信度**：中高。

### P2-7 分屏/悬浮窗/自由多窗/后台时系统**忽略**旋转策略，UI 无降级提示
`PlayerPage.ets:323-333`（`toggleOrientation` 只发调用）。官方 D20「旋转接口的行为限制」：「智慧多窗悬浮窗、分屏、多任务、应用后台、自由多窗等场景…**系统忽略此旋转策略**，接口可正常调用，但应用显示方向并不会改变」；「自由多窗模式下…均不会触发旋转」。
→ 调完用 `windowSizeChange`/`windowRect` 校验是否真的横过来，否则提示"当前小窗/分屏模式不支持全屏"。**置信度**：高。

### P2-8 `VideoPlayer.sourceDir` 仍是死参数（只参与空值判断，从不参与加载）
`VideoPlayer.ets:16`、`:44`、`:102`、`:156`（只 `engine.load(this.url)`）。与 P0-1 同源：一旦有人把本地目录塞进来，`setup()` 通过前置检查却永不 `load` → 永久 loading。
→ 要么接 `loadDirectory`，要么删掉。**置信度**：高。

---

## 4. 与官方对齐（回归基线）

| 项 | 现状 | 官方依据 |
|---|---|---|
| `orientation: "portrait"` 作为启动默认 | `module.json5:39` | D2 示例即 `portrait`；D21 该字段只决定"启动时"方向 |
| `portrait` 不阻止运行时横屏 | `PlayerPage.ets:120-121` | D20「旋转接口的行为限制」场景 1：PORTRAIT 下改为 LANDSCAPE「应用显示方向会**立刻**旋转到横屏，即使用户仍然竖屏握持」 |
| 进全屏用 `USER_ROTATION_LANDSCAPE` | `PlayerPage.ets:121/329` | D20 临时方向类型；D2 表 1 |
| `curve(Curve.Ease)+duration(300)` | `VideoTab.ets:360-361` | D1「不要使用默认弹簧曲线（560ms）…改为 Curve.Ease + 300ms」；D4「duration 需和 curve 一起使用」 |
| `cachedCount(1)`+`LazyForEach`+稳定 key | `VideoTab.ets:352-359` | D3「cachedCount 设为 1，预加载当前/上一条/下一条」；D4 cachedCount 语义；D7 key 不变不重建 |
| 切 Tab / 退后台暂停 | `VideoTab.ets:88/112-114`、`EntryAbility.ets:126-134` | D3「前后台感知」：`onForeground/onBackground` + `AppStorage` 状态 |
| 详情页不被 HttpCache 回退顶掉 | `SiteService.ets:386`（`allowCacheFallback=false`） | D13 目录语义（cache 可再生 / files 长期）+ 离线语义自洽 |
| 离线下载用 `AVDownloaderManager` | `VideoDownloadService.ets:39/133-134` | D10（26.0.0 官方离线下载）；D12「上传下载用系统服务，不要申请长时任务」 |
| 用 `createMediaSourceWithDirectory` 播放目录 | `PlayerEngine.ets:68` | D32 `Functions`（26.0.0） |
| 下载目录搬 `filesDir` | `VideoDownloadService.ets:33/439-445` | D10「建议完成后把缓存数据移动到持久化目录」 |
| `XComponent(SURFACE)` + 每页独立 AVPlayer | `VideoPlayer.ets:192`、`:33` | D1「每次创建新的 SurfaceID 和 AVPlayer，不共用」 |

---

## 5. 第三轮 → 第四轮对比

| 第三轮结论 | 第四轮状态 |
|---|---|
| P0-1 `file://` 不能播本地视频 | ✅ **已按官方实现**（`createMediaSourceWithDirectory` + AVDownloaderManager）；但**播放侧未接线** → 新 P0-1 |
| P0-2 后台下载走进程内 http | ✅ 改为系统 AVDownloaderManager（D10/D12）；遗留 P1-1/P1-2/P2-3 |
| P1-1 `auto_rotation` | ✅ `portrait`；遗留 P2-5（平板） |
| P1-2 退出用 `AUTO_ROTATION` | ⚠️ 修过又退：`USER_ROTATION_PORTRAIT` → **`PORTRAIT`**（P1-3） |
| P1-3 缺 curve/duration | ✅ 已加；P1-4（预接力）仍未恢复 |
| P1-4 动画中改数据源 | ✅ 已改（`onChange` 才动数据源） |
| P1-5 透明层阻塞 Swiper | ⚠️ 72% 遮挡；横屏视频控件不可点（P1-5） |
| P1-6 `BLOCK_DESCENDANTS` | ✅ 改 `Default/None`（旁页 `None` 语义仍不精确，无害） |
| P1-7 控制条 `Transparent` 双触发 | ❌ 未修（P1-6） |
| P1-8 无前后台感知 | ✅ `onBackground/onForeground` + `videoTabPaused` |
| P1-9 PiP 前置 `Navigation.id` | 未做（未接 PiP） |
| P2-1 display 尺寸做手势换算 | 未修（本轮未展开） |
| P2-2 离线占用展示 | 未改（文案已标"离线缓存"） |
| P2-3/P2-4 存储不足/配额 | 未改；新增 P2-3（下载任务生命周期） |

---

## 6. 需真机/IDE 复核（本轮无法定论）

1. **P0-1**：确认 `DetailPage:110` 的"离线内容不支持视频播放"是否只是临时开关（若产品定义"只导出不内播"，则 P0 降级为 P1 并需改文案）。
2. **P1-2**：真机 `getTaskCacheDirectory()` 打印目录树（是否有 `.m3u8/.ts`、分片是否已解密）——决定"合并导出"是删还是重写。
3. **P1-5**：真机点 16:9 视频的底部进度条（几何推算需实测分辨率复核）。
4. **P1-6**：真机点"倍速"看是否控制条整条消失（`devecocli ui layout --format json` + 点击日志）。
5. **P2-4**：`getTaskProgress` / `onProgressChange` 实际量纲（打印 0–1 还是 0–100）。
6. **P2-8**：`devecocli check compat` 对 `HarmonyOS_26.0.0_Release` 组合报"target 不晚于 source"（CLI 版本序缺陷），API 26 差异清单需在 DevEco IDE 侧 API Check 复核。

---

## 7. 文档索引（`devecocli docs read <documentId>` 可复现）

| # | 文档 | documentId |
|---|---|---|
| D1 | 在线短视频流畅切换 | `best-practices/best-practices/场景化开发/行业场景解决方案/影音娱乐/在线短视频流畅切换/在线短视频流畅切换` |
| D2 | 视频类应用横竖屏切换 | `best-practices/best-practices/场景化开发/行业场景解决方案/影音娱乐/视频类应用横竖屏切换/视频类应用横竖屏切换` |
| D3 | 基于Video组件播放短视频 | `best-practices/best-practices/功能开发/媒体/音频和视频/基于Video播放视频系列开发实践/基于Video组件播放短视频/基于Video组件播放短视频` |
| D4 | Swiper（组件参考） | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/滚动与滑动/Swiper/Swiper` |
| D5 | 触摸测试控制 | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/通用属性/交互属性/触摸交互控制/触摸测试控制/触摸测试控制` |
| D6 | 枚举说明（HitTestMode） | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/公共定义/枚举说明/枚举说明` |
| D7 | LazyForEach | `harmonyos-references/harmonyos-references/API参考/应用框架/ArkUI（方舟UI框架）/ArkTS组件/状态管理与渲染控制/LazyForEach/LazyForEach` |
| D9 | 使用AVPlayer设置播放URL(ArkTS) | `guides/harmonyos-guides/指南/媒体/Media_Kit（媒体服务）/媒体开发指导(ArkTS)/播放/使用AVPlayer设置播放URL(ArkTS)/使用AVPlayer设置播放URL(ArkTS)` |
| D10 | Interface (AVDownloaderManager) | `harmonyos-references/harmonyos-references/API参考/媒体/Media_Kit（媒体服务）/ArkTS_API/@ohos.multimedia.media_(媒体服务)/Interface_(AVDownloaderManager)/Interface_(AVDownloaderManager)` |
| D11 | 长时任务(ArkTS) | `guides/harmonyos-guides/指南/应用框架/Background_Tasks_Kit（后台任务开发服务）/长时任务(ArkTS)/长时任务(ArkTS)` |
| D12 | 后台上传下载合理使用 | `best-practices/best-practices/应用质量/功耗/应用功耗优化/后台任务低功耗/后台软件资源合理使用/后台上传下载合理使用/后台上传下载合理使用` |
| D13 | 存储空间使用与文件生命周期管理 | `guides/harmonyos-guides/方案设计/应用体验建议/应用系统资源管理体验建议/存储空间使用与文件生命周期管理/存储空间使用与文件生命周期管理` |
| D15 | 应用接入AVSession场景介绍 | `guides/harmonyos-guides/指南/媒体/AVSession_Kit（音视频播控服务）/本地媒体会话/应用接入AVSession场景介绍/应用接入AVSession场景介绍` |
| D20 | 窗口旋转 | `guides/harmonyos-guides/指南/应用框架/ArkUI（方舟UI框架）/窗口管理/窗口基础能力/窗口旋转与实践案例/窗口旋转/窗口旋转` |
| D21 | module.json5配置文件 | `guides/harmonyos-guides/入门与准备/基础入门/开发基础知识/应用配置文件/module.json5配置文件/module.json5配置文件` |
| D22 | 多层级手势事件 | `guides/harmonyos-guides/指南/应用框架/ArkUI（方舟UI框架）/UI开发_(ArkTS声明式开发范式)/添加交互响应/添加手势响应/多层级手势事件/多层级手势事件` |
| D23 | 主线程耗时操作优化 | `best-practices/best-practices/应用质量/性能/性能场景优化案例/界面渲染性能优化/主线程耗时操作优化/主线程耗时操作优化` |
| D24 | 多线程操作密集型关系型数据库和文件读写 | `best-practices/best-practices/功能开发/应用框架/数据和文件/多线程操作密集型关系型数据库和文件读写/多线程操作密集型关系型数据库和文件读写` |
| D25 | 应用主线程阻塞故障模式说明 | `best-practices/best-practices/应用质量/稳定性/稳定性分析/稳定性故障模式说明/应用冻屏故障模式说明/应用主线程阻塞故障模式说明/应用主线程阻塞故障模式说明` |
| D26 | 发布应用（DevEco Windows 版） | `guides/harmonyos-guides/开发工具/DevEco_Studio（Windows_macOS版）/发布应用/发布应用/发布应用` |
| D27 | 安装应用时提示"安装失败，请重试" | `faq/faq/工具问题/DevEco_Studio/签名服务/安装应用时提示“安装失败，请重试”/安装应用时提示“安装失败，请重试”` |
| D28 | 使用发布证书打release包未成功的解决方案 | `faq/faq/工具问题/DevEco_Studio/工程管理/使用发布证书打release包未成功的解决方案/使用发布证书打release包未成功的解决方案` |
| D29 | 编译HAP时签名过期问题如何解决 | `faq/faq/工具问题/DevEco_Studio/签名服务/编译HAP时签名过期问题如何解决/编译HAP时签名过期问题如何解决` |
| D32 | Functions（media.createMediaSourceWithDirectory 等） | `harmonyos-references/harmonyos-references/API参考/媒体/Media_Kit（媒体服务）/ArkTS_API/@ohos.multimedia.media_(媒体服务)/Functions/Functions` |

> 未给 developer.huawei.com 绝对 URL：本地知识库未保存稳定 slug，避免猜测链接；上表 documentId 与官网文章标题一一对应，可按标题检索。

---

## 8. 其他观察（未单列条目）

- `HttpCache.ets:91-93` 超 80MB 直接 `clear()` 全清（官方 D13 只要求"主动清理过期文件"），会把 TTL 内页面一起丢；建议按 `savedAt` LRU。
- `VideoDownloadService.ets:506-556` 2s 轮询为"部分设备回调不稳定"的兜底，但日志每轮 `console.info`（`:536`）+ `persist()` 同步写 → release 包建议降级日志、仅在变更时写盘。
- `exportVideo()` 用 `fs.copyFileSync(src, uris[0])` 写 picker 返回的 URI（`:401`）：官方 picker 示例多用 `fs.openSync(uri, READ_WRITE)` + `fs.write`，`copyFile` 对 URI 的支持建议真机验证一次。
- `captureKey()` 在下载开始就抓 key 落盘（`:257-295`），思路正确（规避 token 过期），但只取第一个 `URI=`，多码率/多 key 播放列表会漏。

---

## 9. 不建议改（避免再次反复）

1. **不要删除 `curve(Curve.Ease)` / `duration(300)` / `cachedCount(1)`**：这是与官方短视频指标唯一直接对齐的三项。
2. **不要把数据源操作搬回 `onAnimationStart`**：只搬"索引"。
3. **不要用 `PORTRAIT` 做运行时恢复**：官方口径是 `USER_ROTATION_PORTRAIT`；启动默认用 `module.json5` 的 `portrait`。
4. **不要在系统下载缓存目录上做结构假设**（找 `.ts`/`m3u8`/自造 `key.bin`）：官方只承诺 `createMediaSourceWithDirectory` 能播。
5. **不要为下载申请 `DATA_TRANSFER` 长时任务**（D12/D11）。
6. **不要用 `HitTestMode.Transparent` 包整屏控件层**（会双触发下层）；也**不要**用 `BLOCK_DESCENDANTS` 抑制视频内控件（连手势层一起废）。
7. **不要为了让某次 release 通过而临时改 `compatibleSdkVersion`**：官方 D31 明确"同一 APP 包只能有一个 target/compatible，直接降会导致闪退"。
