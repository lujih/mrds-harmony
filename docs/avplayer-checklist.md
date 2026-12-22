# 播放组件集成对照（官方 UIVideo）

> 2026-12-14：播放内核第三次更换，定为官方 **@hw-agconnect/ui-video（UIVideo）**。
> 历史：AVPlayer 自研（NativeVideo）→ ijkplayer（软解）→ 现在 UIVideo。前两套代码与依赖均已删除。
> 库：`@hw-agconnect/ui-video@1.0.2`（AppGallery Connect 官方组件，基于 OHOS 基础组件 + AVPlayer），
> 以本地源码模块形式落在 `MrdsApp/ui_video`（依赖 `MrdsApp/ui_base`），不走 ohpm 远端。

## 代码位置

| 角色 | 文件 |
| --- | --- |
| 播放组件本体 | `ui_video/src/main/ets/components/UIVideo.ets` |
| 播放控制器 | `ui_video/src/main/ets/controller/VideoController.ets`（AVPlayer 状态机/进度/音量/亮度/倍速） |
| 组件控制器 | `ui_video/src/main/ets/controller/ComponentController.ets`（横屏退出拦截） |
| 渲染面 | `ui_video/src/main/ets/view/PlayPlayer.ets`（XComponent SURFACE） |
| 播控视图 | `PlayProgress.ets`（进度/播放键/全屏）、`PlayControl.ets`（横屏播放/下一条/退全屏）、`EasySlider.ets`/`Circle.ets`（音量亮度） |
| 依赖库 | `ui_base`（Logger 等基础能力） |
| 宿主页 | `pages/PlayerPage.ets` |

## 组件能力（开箱即用）

- 进度条拖动/点击跳转、播放暂停、上一条/下一条（多视频时）、倍速、锁定；
- 左右竖滑调亮度/音量（`CIRCLE`/`CAPSULE` 两种样式）；
- 横滑调进度、单击显隐控制条（5s 自动隐藏）、双击暂停/播放；
- 竖屏 → 点全屏钮切横屏沉浸；横屏 → 退全屏恢复竖屏与系统栏；
- 组件的窗口/方向/系统栏由自己管理（`windowSizeChange` 驱动）。

## 本项目接线方式

| 环节 | 做法 |
| --- | --- |
| 数据 | 详情页只传一条地址，`PlayerPage` 装成 `IVideoData[]`（`isLocal:false, src:url, type:'m3u8'`）——组件同页仅支持一个视频实例 |
| 自动播放 | 组件在 `prepared` 自动 `play()`，无需额外调用 |
| 断点续播 | 每秒轮询 `controller.playerModel.totalTime` 拿到总时长后，用 `setSeekTime(startMs/total*100, SliderChangeMode.Click)` 跳一次 |
| 进度回写 | 每秒按 `progressVal * totalMs / 100` 回写 `Store.saveResume`，退出时写 `playerLastId/Pos + playerClosed` |
| 返回 | 浮层返回键与系统返回都先走 `componentController.onBack()`：横屏时消费掉并退全屏，竖屏才退出本页 |
| 顶栏 | 使用组件自带顶栏（返回箭头 / 标题 / 电量），宿主不加自定义浮层 |
| 沉浸 | 组件自行管理窗口与系统栏（竖屏会保留状态栏、横屏隐藏），宿主不做干预 |
| 退出清理 | 本页退出后延时一拍恢复系统栏 + 锁竖屏（组件 aboutToDisappear 会把方向重置为 AUTO_ROTATION） |

## 组件代码：官方原样 + 一处尺寸补丁

`MrdsApp/ui_video`、`MrdsApp/ui_base` 来自 `ui-video.zip` 解压（91 个文件，含 `src/test`、`src/ohosTest`、
`.gitignore`、`byteCodeHar` 构建配置），**只有 1 个文件被改过**：

| 文件 | 改动 |
| --- | --- |
| `ui_video/src/main/ets/view/PlayPlayer.ets` | XComponent 的两处尺寸表达式：`.width(vp2px(this.videoWidth)+'px')` / `.height(this.getVideoHeight())` → `.width(this.playerWidth())` / `.height(this.playerHeight())`，新增两个按片源比例算 vp 数值的私有方法 |

改动原因与证据见 DEV-PITFALLS 第 32 条：官方用 `vp2px()` 拼 `'px'` 时是浮点串（如 `1155.9999999999998px`），
本机判为非法尺寸，surface 宽度塌成 0；表现为「进度正常、画面全黑」，`hilog` 里解码仍在出帧。
换成 vp 数值后同机正常，且横竖屏都按片源比例等比适配（contain）。

其余 90 个文件保持上游原样；宿主页 `pages/PlayerPage.ets` 只用官方公开 API。

## 已知边界

- 同页只能一个视频组件 → 详情页不再内联播放（2026-12-12 起），播放只发生在 `PlayerPage`。
- 组件内置「下一条」只在传入多条视频时可用；本项目按单条传入，按钮不显示（列表长度 1）。
- 组件未暴露进度回调，本项目用 1s 轮询 `playerModel` 读取（`progressVal/totalTime` 均为 @Trace）。
