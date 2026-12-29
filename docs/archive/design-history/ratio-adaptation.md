> **后续（2026-12-14）：现行播放为官方 UIVideo 组件（零改动引入），画面尺寸由组件内部按片源比例计算；本文的 `NativeVideo`/`PlayerEngine` 记录仅作追溯。**

> **后续（2026-12-12）：本文记录的 `PlayerEngine.onVideoSize` / `VideoPlayer.boxRatio` 实现已删除，现行实现是 `NativeVideo` 的 `onVideoSize` 回调 → 详情页 `playerAspect` 钳制（0.66–2.2）与全屏页方向适配。以下为 v2.8 时期记录，仅作追溯。**

# 每日大赛 · 比例适配与图集避让（v2.9）

## 1. 详情页视频（内联）
- `PlayerEngine` 新增 `onVideoSize`，监听 AVPlayer `videoSizeChange`；`VideoPlayer` 用 `boxRatio` 决定容器比例（默认 1.78），竖屏视频满宽显示，横屏保持 16:9。

## 2. 详情页正文图片
- 原实现按解码出的 `h/w` 设 `aspectRatio`，实测容器比例与图片比例不一致时会左右/上下留黑边。
- 改为「只锁宽度」：`Image(pm).width('100%')` + `objectFit(Contain)`，高度由图片自身比例决定；加载中给 140–520 的占位高度。
- `ImageLoader` 增加 `ratioOf/rememberRatio` 的比例缓存，占位阶段即可使用上次解码比例，减少跳动。

## 3. 图集（bindContentCover）
- 每页改为「模糊背景 + 原比例前景」：背景同图 `cover` 铺满并 `blur(28)`、`opacity 0.8`，替代纯黑边。
- 顶部 chrome（`01 / 11` 与关闭键）按 `topAvoid` 下移，**不再压状态栏**。

## 4. 全屏播放器
- `fitMode` 改为 `@StorageLink('playerFit')`，默认 1（填充裁切，铺满无黑边），用户切换后记忆；仍可在 适应 / 填充 / 拉伸 间切换。

## 5. 并行改动备注
- 期间 `OfflineService` / `DetailPage` 有并行重构（离线缓存队列）：详情页调用 `OfflineService.cache/remove`，服务端提供 `enqueue/cancel`。已补 `cache()` 薄封装让工程可编译，未改动重构意图；`remove` 使用其已有实现。
