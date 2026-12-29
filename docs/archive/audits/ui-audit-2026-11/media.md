# 每日大赛 · 媒体侧 UI 审计（详情 / 内联播放器 / 全屏播放器 / 图集 / 搜索）

- 审计日期：2026-11-08
- 审计人：ui-audit-media（只读审计，未改动 `MrdsApp/**`、未动设备）
- 代码基线：`E:\workspace\mrds\MrdsApp\entry\src\main\ets\`（下文文件行号均相对此目录）
- 设计基线：`design/SPEC-v3.md`
- 截图基线：`design/audit/current/{detail,search,video}.png`

## 0. 判定口径（先说清证据是怎么量出来的）

截图 `1260×2720 px`，实测 DPR = **3.2308**，即逻辑尺寸 **390 × 844 vp**（用三个已知常量反推并互相校验：搜索框 `52vp`→168px、骨架行 `18vp`→58px、骨架行 `12vp`→38px、页边距 `20vp`→65px）。因此下表「截图 vp」列一律为 `px / 3.2308`，可直接与代码里的 vp 值对账。

量测脚本见附录 B，任何人可复现。

---

## 1. Top 5 问题（一句话结论）

1. **全屏播放器默认「填充裁切」在竖屏把 16:9 画面裁掉约 74%，而「适应 / 拉伸」两档的文案与底层 `scaleType` 又正好颠倒——两个「消灭黑边」的改动叠加成了「丢画面 + 按错档」。**（MED-01、MED-02）
2. **打开图集时内联视频不暂停，音频继续播**：用户在翻图，声音还在放，且这是 3 行代码就能修的可感知缺陷。（MED-03）
3. **占位高度全是猜的**：正文图片占位 `clamp(350×ratio, 140, 520)` 让长图少画 530vp，未命中比例缓存时按 `1.5` 画 520vp 再塌到 197vp；内联视频首帧前锁 `1.78`，竖屏视频一次跳 564vp。（MED-04、MED-05）
4. **骨架屏只画到 466vp，下面 378vp（45% 屏高）全空**，而网络层是 6 跳 ×(connect 10s + read 18s)，期间零进度、零取消——「卡住」和「慢」在 UI 上完全不可区分。（MED-06）
5. **播放器控件的自动隐藏没有和拖拽 / 锁屏仲裁**：拖进度条拖到一半控件会消失；锁屏态单击唤不出来（渲染条件 `showCtrl && !locked` 恒假）。（MED-07、MED-10）

---

## 2. 明细表

> 严重度：**P0** = 明显错误/功能语义反了；**P1** = 高影响体验缺陷；**P2** = 中等，值得排期；**P3** = 打磨与一致性。
> 「预估」为纯改码工作量（不含回归测试）。

| ID | 严重度 | 场景 | 现象 | 证据（file:line / 截图） | 建议修复（最小代码片段） | 预估 |
| --- | --- | --- | --- | --- | --- | --- |
| MED-01 | P0 | 全屏播放器 · 画面比例 | 默认 `playerFit = 1` 映射到 `VIDEO_SCALE_TYPE_FIT_CROP`。竖屏全屏窗口 390×844 里放 16:9 视频：缩放比 = max(390/16, 844/9) = 93.8 → 渲染 1500×844，**可见宽度只剩 390/1500 ≈ 26%**，即裁掉约 74% 横向画面。竖屏进入全屏是默认路径（`openPlayer()` 不传 `landscape`），所以绝大多数用户第一次全屏就被裁 | `pages/PlayerPage.ets:38`（`@StorageLink('playerFit') fitMode = 1`）、`media/PlayerEngine.ets:164-165`（1→FIT_CROP）、`docs/ratio-adaptation.md:16` | 默认值按方向决定，不写死 1：`private defFit(): number { return this.landScape ? 1 : 0; }`，`initWindow()` 末尾 `if (!(Store.pref.getSync('playerFitTouched', false) as boolean)) this.fitMode = this.defFit();`（`playerFitTouched` 为新增键，见附录 A.1）。竖屏默认「适应」，横屏默认「填充」 | 0.5h |
| MED-02 | P0 | 全屏播放器 · 切换文案 | 三档语义与文案错位：`fitMode=0` 文案「拉伸」，底层是 `VIDEO_SCALE_TYPE_FIT`（**保持比例、留黑边**，即「适应」）；`fitMode=2` 文案「适应」，底层是 `VIDEO_SCALE_TYPE_SCALED_ASPECT`（**画面变形铺满**，即「拉伸」）。toast 同步错。用户想切「适应」先看到画面变形，会判定为 bug | `pages/PlayerPage.ets:312`（toast）、`:737`（按钮文案） vs `media/PlayerEngine.ets:164-170` | 只改文案索引，`PlayerEngine` 不用动：`Text(['适应','填充','拉伸'][this.fitMode])`；toast 同表：`this.toast(['适应画面','填充裁切','拉伸铺满'][this.fitMode])` | 0.25h |
| MED-03 | P1 | 图集 | 点缩略条 / 正文图进入图集时只置 `showGallery = true`，`inlinePaused` 保持 `false`（它只在 `onHidden` 里被置真）→ **内联视频继续播放、音频继续输出**，用户在黑色背景上看图听到画外音 | `pages/DetailPage.ets:467-470`、`:527-530`；`inlinePaused` 仅在 `:667-669` 被改 | 两处 onClick 里补一行：`this.inlinePaused = true; this.showGallery = true;`；关闭处（`:642-645`、`:780-782`）补 `this.inlinePaused = false;` | 0.25h |
| MED-04 | P1 | 内联播放器 · 占位高度 | `boxRatio` 只接受 `0.4 < r < 2.6` 区间，**没有最大高度约束**：竖屏视频（1080×2340，r≈0.46）→ 容器高 = 350/0.46 ≈ **761vp**，占 844vp 屏高的 90%，标题被推到首屏外；且 `videoSizeChange` 到达前固定 `1.78`（197vp），**一次跳动 564vp** | `view/VideoPlayer.ets:20`（`boxRatio = 1.78`）、`:80-86`（区间判断）、`:282`（`aspectRatio(boxRatio)`） | 钳到 55% 屏高并平滑过渡：`const maxH = this.getUIContext().px2vp(display.getDefaultDisplaySync().height) * 0.55; const cap = 350 / maxH; animateTo({ duration: 180 }, () => { this.boxRatio = Math.max(r, cap); });` | 1h |
| MED-05 | P1 | 正文图片 · 占位高度 | 占位 = `Math.min(520, Math.max(140, 350 * ratio))`。① 长图 1:3 应为 1050vp，画 520 → **跳动 530vp**；② 首次进入（比例缓存未命中）`ratio` 默认 `1.5` → 画 520vp，16:9 真实 197vp → **回缩 323vp**；③ `350` 是 390vp 屏的巧合值，360vp 屏（318vp 内容宽）与平板侧边留白场景都会偏 | `view/NetImage.ets:24`（`@State ratio = 1.5`）、`:156-160`（占位高度）、`:30-36`（读缓存） | 占位与真实高度同阶、上限按宽度而非绝对值：`private ph(): number { const w = this.boxW > 0 ? this.boxW : 350; const r = this.ratio > 0 ? this.ratio : 0.75; return Math.min(w * 1.2, Math.max(w * 0.45, w * r)); }`，`boxW` 由 `.onAreaChange` 写入；`maxRatio` 由 8 降到 3 | 1h |
| MED-06 | P1 | 详情 · 加载骨架 | 骨架总高实测 300vp（220 块 + 18/18/12 行 + 3×10 间距，px 538→1506 = 167→466vp），**下方 466→844vp 共 378vp（45% 屏高）纯背景空**；无操作条 / 正文行 / 首图占位，内容到达后整屏重排。更关键：网络层 `fetchPage` 是 6 跳 ×(connect 10s + read 18s)，`loadDetail` 卡住时骨架无进度、无耗时、无取消入口 | `pages/DetailPage.ets:673-693`（骨架）、`:86-124`（load 无超时/中断）；`net/HttpClient.ets:41-59`、`:158`；截图 `detail.png` y=538..1506px 有内容，1506..2685px 全空 | 骨架补 3 段（44vp 操作条、3 行正文 18/18/12、1 个 4:5 首图块）；`setTimeout(5000)` 后在 LOADING 下追加 `Text('正在尝试第 ' + hop + ' 条线路 · 点击取消').onClick(() => this.cancel())`，`cancel()` 置 `seq` 使旧请求失效并切 `errorView` | 2h |
| MED-07 | P1 | 全屏播放器 · 控件自动隐藏 | `scheduleHide()` 的 4s 定时器在**拖动进度条期间不复位**：`Slider.onChange` 只写 `this.showCtrl = true`，没 `resetHide()`；若开始拖动时定时器已走了 3.9s，控件会在拖动过程中整体移除，滑动手势随之中断 | `pages/PlayerPage.ets:341-352`（scheduleHide）、`:705-713`（onChange 无 resetHide） | 在 `SliderChangeMode.Begin` 与 `onPanStart` 首行加 `this.resetHide();`，`End` 后再 `this.scheduleHide();` | 0.25h |
| MED-08 | P1 | 全屏播放器 + 详情 · 触达尺寸 | 全屏页返回键 20×20（`ic_back`）、锁定 18×18、解锁 20×20、详情页「全屏」牌 28vp 高、进度条可视带 20vp（全屏）/40vp（内联）——**全部小于 44vp** | `pages/PlayerPage.ets:602-608`、`:615-623`、`:570-589`、`:681-717`；`pages/DetailPage.ets:302-318`；`view/VideoPlayer.ets:238-277` | 统一扩响应区而不是扩视觉：`.responseRegion({ x: -12, y: -12, width: 44, height: 44 })`（图标类）；进度条 `.responseRegion({ x: 0, y: -12, width: '100%', height: 44 })` | 1h |
| MED-09 | P2 | 图集 · 缩略条 | 详情页缩略条的「当前项」写死为第 0 张：`.border({ color: idx === 0 ? C.ember : C.ruleSoft })`。从第 5 张进图集、或在图集里翻到第 7 张，缩略条仍高亮第一张 | `pages/DetailPage.ets:526`（`idx === 0`）、`:759`（`galleryIndex` 已被正确更新） | 改成 `idx === this.galleryIndex ? C.ember : C.ruleSoft`，并给缩略条加 `Scroller` 自动 `scrollToIndex(this.galleryIndex)` | 0.25h |
| MED-10 | P2 | 全屏播放器 · 锁屏态 | `toggleCtrl()` 在 `locked` 时把 `showCtrl = true` 并 `resetHide()`，但渲染条件是 `if (this.showCtrl && !this.locked)` → **锁屏后单击屏幕毫无反馈**，用户只能盲找右边 20×20 的锁图标；`resetHide()` 在 `scheduleHide()` 里又因 `this.locked` 直接 return，逻辑空转 | `pages/PlayerPage.ets:329-339` vs `:548`、`:341-344` | 锁屏态单独渲染一个 44×44 解锁徽标（`.width(44).height(44)`）+ 首次点击 toast「已锁定，点右上角解锁」；或让 `toggleCtrl()` 在 locked 时直接解锁 | 0.5h |
| MED-11 | P2 | 全屏播放器 · 手势仲裁 | 单击（父 `Row.onClick`）与双击（两个子 `Column` 的 `TapGesture({count:2})`）没有仲裁关系：双击快进时第一下 tap-up 已经触发父级 `onClick` → **每次双击必然先闪一次控件开关**；横滑 seek 与 `Slider` 拖拽是同一语义的两个入口，OSD 文案还会互相覆盖 | `pages/PlayerPage.ets:483-526`、`:503-505`、`:507-517` | 用互斥组收敛：`GestureGroup(GestureMode.Exclusive, TapGesture({count:1}).onAction(() => this.toggleCtrl()), TapGesture({count:2})...)`，Pan/LongPress 保持 Parallel 但 Pan 在 `tempSpeed === true` 时直接 return | 1h |
| MED-12 | P2 | 内联播放器 · 控件常驻 | 内联播放器的控制条**没有条件渲染**（`Column` 里 `Blank()` + 40vp 行恒定显示），起播后底部常压一条 `0xCC08080A` 黑带；与全屏播放器「4s 自动隐藏」形成同一 App 两套行为。根 `Stack.onClick` 又是「点画面 = 暂停」，用户在详情页想点画面看大图会误暂停 | `view/VideoPlayer.ets:238-277`（无 if）、`:285-287`（根 onClick） | 加 `@State showBar` + 3s `setTimeout` 淡出；单击只切 `showBar`，暂停交给左侧播放键 | 1h |
| MED-13 | P2 | 内联 ↔ 全屏 · 续播 | 内联播放器全文没有 `Store` 引用，`Store.resumeOf(videoId)` 只有全屏页读；从全屏（看到第 5 分钟）返回详情，内联从它自己的旧位置重新播 → 两个播放器位置不一致 | `view/VideoPlayer.ets`（全文件无 `import { Store }`）；`pages/PlayerPage.ets:141-147`（读续播）、`:169-173`（存续播） | `openPlayer()` 前把内联 `posMs` 写入（回调 `onProgress`），返回时 `VideoPlayer` 在 `onPrepared` 里 `if (resume > 3000) engine.seek(resume)` | 1h |
| MED-14 | P2 | 内联播放器 · 切源 | 多段视频切换（`videoUrls`）时 `onUrlChanged()` 重建引擎但**不复位 `boxRatio`**，新视频沿用上一段比例渲染，等 `videoSizeChange` 再纠正 → 一次可见的比例错跳 | `view/VideoPlayer.ets:34-45` | `onUrlChanged()` 首行 `this.boxRatio = 1.78;` | 0.1h |
| MED-15 | P2 | 详情 · 无视频内容 | 只有 `videoUrl.length > 0` 才渲染 hero；纯图集/纯文字详情**首屏没有任何图像**，连 `detail.cover` 都不用 → 从列表大图点进来落在纯文字页，产生「点错了？」的错觉 | `pages/DetailPage.ets:293-320`；`detail.cover` 仅在 `VideoPlayer.poster` 里用过（`:298`） | `else` 分支渲染 `Stack(){ NetImage({ src: cover, cover: false, autoRatio: true, targetWidth: 1080 }) }`，并在其上叠「共 N 图 · 进入图集」角标 | 0.5h |
| MED-16 | P2 | 详情 · 图片解码分辨率 | 正文图 `targetWidth: 720`，实际显示宽 = 350vp × 3.2308 = **1131px**，`ImageLoader.decode` 取 `min(targetWidth, 原宽)` 解码后再放大 → 0.64× 欠采样，大图发虚（图集前景 1440 是对的，正文图漏了） | `pages/DetailPage.ets:456`；`view/NetImage.ets:14`（默认 720）；`service/ImageLoader.ets:239` | 传 `targetWidth: 1080`（或按 `px2vp` 反算：`Math.round(contentW * display.getDefaultDisplaySync().density)`） | 0.5h |
| MED-17 | P2 | 详情 · 图片懒加载阈值 | 「图片 N 未加载 · 点击加载」一次 `imageBudget += 8`：单次插入约 8×250vp = 2000vp 内容且无滚动锚定，**阅读位置直接丢失**；文案是工程内部术语，与全站 kicker 大写体系不一致 | `pages/DetailPage.ets:471-484`（占位）、`:505-513`（一次性 +8） | 改 `+1`（或 `+3`）并把文案换成「展开第 9–11 图 · 继续」；批量展开时用 `scroller.scrollToIndex` 或 `scrollEdge` 保持锚点 | 0.5h |
| MED-18 | P2 | 图集 · 性能 | 每页 2 个 `NetImage`（720 宽模糊底 + 1440 宽前景），`Swiper` 未设 `cachedCount` → 翻页瞬间才发起下载/解码，出现「黑一帧」；全屏 28vp 高斯模糊层在中端机上与 Swiper 预载叠加易掉帧 | `pages/DetailPage.ets:743-754`、`:747`（`blurAmount 28`） | `Swiper().cachedCount(1)`；背景图 `targetWidth: 360` + `blurAmount 12`；滑动开始前 `ImageLoader.load(nextSrc, 1440)` 预取 | 1h |
| MED-19 | P2 | 图集 · 退出方式 | 唯一退出是右上角 36×36 关闭键（`SymIcon` 16 + `padding(10)`，距右缘 12vp）。大图浏览的通用退出手势（下滑关闭）缺失，大屏单手不可达 | `pages/DetailPage.ets:772-785` | 给前景 `Stack` 加 `PanGesture`：`dy > 120` 时 `this.showGallery = false`；关闭键触达扩到 44 | 1h |
| MED-20 | P2 | 搜索 · 清除键常驻 | `cancelButton({ style: CancelButtonStyle.CONSTANT })` → **空输入也显示 ×**（截图输入框右侧 x≈690px 处可见，旁边还有组件内置竖线），点击无任何效果；这条竖线在 0 圆角 / 朱砂预算体系里属于杂色 | `view/SearchTab.ets:76`；截图 `search.png` 输入框 x 65..1194px、× 位于 x≈690px | 改 `CancelButtonStyle.INPUT`（仅在有输入时出现）；提交动作已由 `searchButton` 承担，视觉上把「搜索」移出输入框右内边距 | 0.1h |
| MED-21 | P1 | 搜索 · 结果流语义 | 搜索结果复用首页信息流：**第 1 条结果被渲染成「头条 / TOP STORY」4:5 大卡 + 分节头**。搜索没有「头条」概念，且首条结果占一屏 40%，用户要滑 1.5 屏才看到第 2 条 | `view/FeedList.ets:139-152`（无条件渲染 `SectionHead('头条')` + `PostHero`）；`view/SearchTab.ets:112`（`FeedList({ mode: 'search' })`） | 在 `FeedList.build()` 里按模式分支：`if (this.mode !== 'search') { SectionHead…; PostHero… }`，search 模式首条也走 `PostRow` | 0.5h |
| MED-22 | P2 | 搜索 · 键盘不收起 | `onSubmit` 只写 `query/keyword`，没有收键盘；结果首屏被键盘遮掉约 40%，用户必须先手动收起才能确认「搜到了」 | `view/SearchTab.ets:84-86`；全工程 `inputMethod / clearFocus / stopEditing` 零调用（grep 无命中） | `onSubmit` 尾部：`this.getUIContext().getFocusController().clearFocus();`（API 12+ 可用），必要时再 `inputMethod.getController().stopInputSession()` | 0.5h |
| MED-23 | P2 | 搜索 · 历史 chips 溢出 | chip 只有 `.maxLines(1)` + ellipsis，**没有宽度约束**；一条粘贴进去的长标题（历史来自用户输入）在 `Flex(wrap)` 里会按内容宽度撑满并越过右内边距（`maxLines` 只在受约束时才省略） | `view/SearchTab.ets:187-201` | chip 加 `.constraintSize({ maxWidth: 168 })`（或 `'48%'`），保持两列节奏 | 0.25h |
| MED-24 | P2 | 搜索 · 空态 / 错误态混用 | 无结果与请求失败共用同一视图：都是 `EMPTY` + 「没有找到相关内容」（`mode==='search'` 恒真）+「重新加载」。失败时用户得读 11sp 小字才知道是网络问题；无结果时又给了个「重新加载」按钮，语义错位。SPEC §3.4 要求的「两个推荐词按钮」缺失 | `view/FeedList.ets:324-361`（`emptyView`）、`:331` | 拆两支：`this.error.length > 0` → `ERROR` + 原因 + 「设置网络代理 / 重试」；否则 → `NO RESULT` + 「“xx” 没有匹配内容」+ 两个热门词 chip | 0.5h |
| MED-25 | P3 | 全站视觉一致性（媒体侧） | ① **圆角**：SPEC §1.3 要求全局 0，播放器/图集用了 6/10/14/16/20/36/37（`PlayerPage.ets:544,578,673,732,741,783`、`VideoPlayer.ets:210,216`）；② **字号**：13 / 11 / 9.5 不在 7 档台阶上（`PlayerPage.ets:611,677`、`VideoPlayer.ets:200,249`、`DetailPage.ets:560`）；③ **朱砂预算**：详情页单屏 5 处 ember（频道名 `:347`、收藏 `:399`、视频选中 `:330`、缩略描边 `:526`、"继续加载" `:508`），超出「每屏 ≤3」 | `design/SPEC-v3.md:43-48`、`:24-34` | 新增 `MediaT` 令牌（`radiusMedia = 2`、`fsOsd = 12`、`fsOsdSm = 10.5`），播放器/图集控件改「2vp 方角 + 1px 描边」；详情页把「继续加载」降为 `C.muted`、缩略描边只在图集打开时用 ember | 2h |
| MED-26 | P3 | 图集 · SPEC 缺口 | SPEC §3.2 要求图集底部 filmstrip（6×48 缩略 + 当前 ember 描边），实现里只有正文页缩略条，图集内无；图集页码用 11 号字，SPEC 规定页码走 `micro`(9) | `design/SPEC-v3.md:83`；`pages/DetailPage.ets:772-783`（页码 11） | 复用正文缩略条 builder 挂到图集底部（`bottom: px2vp(bottomAvoid) + 12`），页码改 `C.fsMicro` | 1h |
| MED-27 | P3 | 详情 · 死代码 | `ActionPill` 被 import 但从未使用（作者改成了内联 `Row` + `SymIcon`），组件留在 view 目录里继续误导后续改动 | `pages/DetailPage.ets:15`（import）、`:382-436`（实际用的内联实现） | 删 import；或把收藏/复制/浏览器三键回收成 `ActionPill`（但它只有 11sp 字与 1px 边，需先补主行动实心态） | 0.1h |
| MED-28 | P3 | 视频 tab（内联播放器宿主） | 起播前没有封面兜底：`poster` 为空时整屏纯黑 + 左下角「加载中…」，无 spinner、无封面、无重试；`暂无 video.png` 全黑区间 y=200..1700px 即此态 | `view/VideoTab.ets:208-230`（`else` 分支才用 `NetImage(cover)`）、`:263`；截图 `video.png` | 未 `prepared` 时把 `NetImage(item.cover, cover: true)` 铺在 `Stack` 底层（`VideoPlayer` 之上 `< 0x33` 遮罩），`onPlaying` 再撤 | 0.5h |

---

## 3. 手势与安全区专项结论

### 3.1 安全区矩阵（状态栏 / 手势条）

| 区域 | 顶部避让 | 底部避让 | 结论 |
| --- | --- | --- | --- |
| 详情页标题栏 | `HdsNavDestination` 的 `enableComponentSafeArea: true` + `avoidLayoutSafeArea: true` | 内容由 `Scroll` 承托，尾部 `margin bottom 44` | **正确**。截图实测标题 `y=149..278px`（46..86vp）全部落在状态栏（`51..96px` = 16..30vp）之下，无压字 |
| 内联播放器 | 不进入系统区 | 同左 | **正确**，无需处理 |
| 图集（`bindContentCover` 全模态） | `padding top = px2vp(topAvoid) + 10` → **正确** | 无底部 chrome，`Swiper` 铺到手势条下沿 | **可接受**（沉浸式大图本就该铺满），但**关闭键 36×36、距右缘仅 12vp**，圆角屏单手难以命中（MED-08 / MED-19） |
| 全屏播放器 | `topBar` 容器 `padding top px2vp(topAvoid)` → **正确** | `bottomBar` 容器 `padding bottom px2vp(bottomAvoid)` → **正确** | **框架正确，命中区不足**：`topBar` 高 52vp 内放 20×20 返回与 18×18 锁；`bottomBar` 进度条可视带仅 20vp（MED-08） |
| 搜索 / 结果流 | `Index` 统一 `padding top/bottom = topVp/bottomVp` + `expandSafeArea(BOTTOM)` | 同左 | **正确**，但 `FeedList` 在搜索态常被键盘压住（MED-22） |

**状态栏结论**：三处都做了避让，无一处压状态栏。真正的问题不在安全区，而在安全区内的**元素尺寸**（44vp 规范）。

**手势条结论**：全屏播放器与图集都正确处理了底部 inset；`EntryAbility` 已监听 `avoidAreaChange` 并更新 `topAvoid/bottomAvoid`（`:104-113`），横竖屏切换后不会用到过期值——这点是对的，不需要改。

### 3.2 手势冲突矩阵

| 场景 | 现有手势 | 冲突 / 风险 | 建议 |
| --- | --- | --- | --- |
| 全屏播放器 | 单击 = 控件开关；双击左右半屏 = ∓/±10s；横滑 = seek；左半竖滑 = 亮度；右半竖滑 = 音量；长按 420ms = 2x 临时倍速 | ① 单击与双击**无仲裁**，双击必然先闪一次控件（MED-11）；② `PanGesture` 与 `LongPressGesture` 在 `GestureGroup(Parallel)` 里可同时激活：长按看 2x 时手指轻微上下移动会同时改亮度/音量，`osd` 被覆盖成「亮度 62%」，「2x 快进中」被吞掉；③ 拖进度条时 `hideTimer` 不复位（MED-07） | 单击/双击进 `Exclusive` 组；`Pan` 在 `tempSpeed === true` 时 `return`；`Slider.Begin`/`onPanStart` 调 `resetHide()` |
| 图集 | `Swiper` 横滑翻页（`loop: false`，`indicator: false`） | 第一页向左滑 = 系统返回手势（关闭图集）；第二页起向左滑 = 上一张。**同一个手势在两个相邻页面给出不同结果**，用户会误关图集 | 保留系统边缘手势；图集内只承诺「点关闭 / 下滑关闭」两种退出，横滑永远给 Swiper |
| 内联播放器 | 根 `Stack.onClick` = 播放/暂停（唯一手势） | 想「点画面放大/看全屏」必然先暂停；`Scroll` 的滑动不会误触（拖动不产生 click），这点没问题 | 单击只唤出控件条（MED-12），暂停交给播放键 |
| 视频 tab | 纵向 `Swiper` 接管翻页；`VideoPlayer` 层 `hitTestBehavior(HitTestMode.None)` | 方向选择是对的；但右侧 `↑/↓` 兜底按钮（40×40）与 Swiper 语义重复，看起来像调试 UI；`「暂停」` 胶囊仅 40×24 | 删除兜底按钮或收进无障碍专用入口；「暂停」胶囊补到 44×44 |
| 搜索 | `Search` 自带清除/提交；历史 chip 点击即搜 | 清除键常驻（空输入也亮）+ 内置竖线，见 MED-20 | 改 `CancelButtonStyle.INPUT` |

### 3.3 触达尺寸清单（< 44vp 的全部列出）

| 控件 | 位置 | 设定尺寸 | 差额 | 处理 |
| --- | --- | --- | --- | --- |
| 全屏返回 `ic_back` | `PlayerPage.ets:602` | 20 × 20 | −24 | `responseRegion` 扩到 44 |
| 全屏锁定 `ic_lock` | `PlayerPage.ets:615` | 18 × 18 | −26 | 同上 |
| 锁屏态解锁徽标 | `PlayerPage.ets:570-589` | 20 × 20（`padding(10)` 在固定宽高内，不增外框） | −24 | 改 44×44 圆底 |
| 详情「全屏」牌 | `DetailPage.ets:302-318` | ≈59 × 28 | −16（高） | 上下 padding 6→14 |
| 全屏进度条 | `PlayerPage.ets:692-717` | 可视带 20 高 | −24 | `responseRegion` 44 |
| 内联进度条行 | `VideoPlayer.ets:240-277` | 40 高 | −4 | `responseRegion` 44 |
| 图集关闭键 | `DetailPage.ets:778-782` | 36 × 36 | −8 | 44 |
| 视频 tab「暂停」 | `VideoTab.ets:348-357` | ≈40 × 24 | −20（高） | 44 |
| 视频 tab ↑/↓ | `VideoTab.ets:360-383` | 40 × 40 | −4 | 44 或删除 |
| 搜索清除 × | `SearchTab.ets:76` | 组件内置 16 图标 | — | 改 `INPUT` 后仅在输入态出现即可 |

### 3.4 专项结论

1. **安全区这一层不用再改**——详情、全屏、图集三处的顶部避让与全屏的底部避让都是对的，`avoidAreaChange` 也在监听。要改的是安全区**内部**的元素尺寸：媒体侧共 10 个控件 < 44vp，其中 5 个是「唯一入口」（返回、解锁、图集关闭、内联全屏、暂停）。
2. **手势优先级的唯一硬伤在全屏播放器**：单击/双击未互斥，长按 2x 与竖滑亮度并行。修完这两处，播放器手势才「可预测」。
3. **图集的手势契约要收敛成一句话**：横滑只翻页，退出只有「点关闭 / 下滑」。当前第一页与后续页横滑语义不一致，是最容易被用户记成「bug」的地方。
4. **内联播放器不该有「点画面 = 暂停」**：它在滚动流里，误触成本高于收益；把单击降级为「唤出控件条」即可。

---

## 附录 A：三条最值得先落地的补丁

### A.1 全屏播放器：默认档位 + 文案（MED-01 / MED-02，一次改完）

```ets
// pages/PlayerPage.ets —— 文案改成与 PlayerEngine 的语义一一对应
//   fitMode 0 → VIDEO_SCALE_TYPE_FIT        = 适应（留黑边）
//   fitMode 1 → VIDEO_SCALE_TYPE_FIT_CROP   = 填充裁切
//   fitMode 2 → VIDEO_SCALE_TYPE_SCALED_ASPECT = 拉伸铺满（会变形）
private fitLabel(): string {
  return ['适应', '填充', '拉伸'][this.fitMode];
}

private toggleFit(): void {
  // 循环顺序也按「适应 → 填充 → 拉伸」走，避免用户想找「适应」先撞上形变
  this.fitMode = this.fitMode === 0 ? 1 : (this.fitMode === 1 ? 2 : 0);
  this.applyFit();
  this.toast(['适应画面', '填充裁切', '拉伸铺满'][this.fitMode]);
  this.scheduleHide();
}

// 首次进入按方向取默认，用户手动切过就尊重全局记忆
// 注意：`playerFitTouched` 是**新增**偏好键（Store 现有键见 service/Store.ets:25-47），
// 在 toggleFit() 里落一次 put('playerFitTouched', true) 即可，不需要动 AppStorage。
private firstFitFix(): void {
  if (Store.pref.getSync('playerFitTouched', false) as boolean) {
    return;
  }
  this.fitMode = this.landScape ? 1 : 0; // 横屏才默认裁切
  this.applyFit();
}
```

### A.2 打开图集必须静音内联视频（MED-03）

```ets
// pages/DetailPage.ets —— 三处 showGallery = true 都要带上；关闭处复位
private openGalleryAt(index: number): void {
  this.inlinePaused = true;      // 立刻暂停内联视频（音频一起走）
  this.galleryIndex = index;
  this.showGallery = true;
}

private closeGallery(): void {
  this.showGallery = false;
  this.inlinePaused = false;     // 回到正文时恢复（onShown 也会兜一次）
}
```

`.onClick(() => this.openGalleryAt(this.indexOfImage(block.src)))` / `.onClick(() => this.openGalleryAt(idx))` / `.onClick(() => this.closeGallery())`。

### A.3 占位高度与真实高度同阶（MED-05）

```ets
// view/NetImage.ets
@State private boxW: number = 0;   // .onAreaChange 写入
@State ratio: number = 0.75;       // 默认按 4:3 横图，而不是 1.5（3:2 竖取）

private placeholderH(): number {
  const w: number = this.boxW > 0 ? this.boxW : 350;
  const r: number = this.ratio > 0 ? this.ratio : 0.75;
  // 上下限都跟着宽度走：最多 1.2 屏宽，最少 0.45 屏宽
  return Math.min(w * 1.2, Math.max(w * 0.45, w * r));
}

// build() 里的占位 Row
Row()
  .width('100%')
  .height(this.placeholderH())
  .backgroundColor(C.surfaceHigh)
  .onAreaChange((_o: Area, n: Area) => {
    this.boxW = Number(n.width);
  })
```

配套把 `@Prop maxRatio` 由 `8` 降到 `3`（10:1 的超长图不该按原比例撑开）。

---

## 附录 B：度量复现（任何人可跑）

```bash
"C:/Users/33696/.dsh/dsh-runtimes/dsh-primary-runtime/dependencies/python/python.exe" - <<'PY'
from PIL import Image
import numpy as np
DPR = 3.2308            # 由 52vp 搜索框 = 168px / 18vp 骨架行 = 58px 反推
for name in ['detail', 'search']:
    a = np.asarray(Image.open(f'design/audit/current/{name}.png').convert('RGB')).astype(int)
    diff = (np.abs(a - np.array([8, 8, 10])).sum(axis=2) > 6)   # 与页面底 #08080A 的差
    rows = diff.sum(axis=1)
    bands, start = [], None
    for y, v in enumerate(rows):
        if v and start is None: start = y
        if not v and start is not None:
            bands.append((start, y - 1)); start = None
    print(name, [(round(b[0]/DPR, 1), round(b[1]/DPR, 1)) for b in bands if b[1]-b[0] > 3])
PY
```

`detail.png` 输出（vp）：`(15.8,29.7)` 状态栏、`(46.1,86.0)` 标题栏、`(136.2,143.9)` LOADING、`(166.5,387.5)` 骨架块、`(398,416)` / `(426,444)` / `(454,466)` 三行占位——**466vp 以下到 831vp 无任何内容**，即 378vp 空窗。
`search.png` 输出（vp）：输入框 `(119.2,171.2)`（52vp，与代码一致）、热门行 `(230.3,244.2)`…间隔 44.6vp（`height(44)` 一致）。

---

## 附录 C：本次未覆盖 / 建议下一轮补

- **真机滚动帧率**：内联播放器 + 图集模糊层在 120Hz 屏上的掉帧只能实机测，本次仅从图层数（每页 2 层全屏 `NetImage`，其中 1 层 28vp 高斯模糊）推断风险。
- **横屏全屏播放器截图缺失**：MED-01 的「裁剪 74%」是按 390×844 + 16:9 推的，横屏下 FIT_CROP 恰好正确，建议补一张横屏实测图归档。
- **搜索无结果 / 请求失败两张状态截图缺失**：MED-24 目前只有代码证据，建议补 `design/audit/current/search-empty.png`、`search-error.png`。
