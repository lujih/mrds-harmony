# 未完成任务与执行计划

## 已完成

- 评论服务拆分 `CommentService`
- 评论列表 `List + LazyForEach + cachedCount(4)`
- `CommentRow/PostRow @Reusable`
- 评论/分享/顶部/右栏/底部信息组件化
- 评论失败 Diag + toast
- 无障碍标签
- 启动图标 256px
- CodeLinter Errors 0

## 剩余问题（当前 Lint 15 项）

| 位置 | 规则 | 计划 |
|---|---|---|
| FeedList 259 | reuseId | 为条件分支组件补 reuseId |
| PostCard 25/239/249 | @Builder 建议 | 评估改为 Builder，保留复用 |
| PostCard 182 | 嵌套复用组件 | 拆 Builder |
| ShareSheet/SymIcon/ActionRail/MetaPanel/TopTabs | 自定义组件建议 | 保留（复用/职责清晰优先） |
| FeedList 218 | Grid cachedCount | 当前 List 已用 cachedCount，确认规则误报 |
| NetImage 146/179 | effectKit blur | 评估替换系统模糊 |
| CommentList 57 | reuseId | 条件结构补 reuseId |

## 大块重构

1. `DetailPage` 拆为：
   - `DetailMedia`（内联视频/图集）
   - `DetailBody`（正文 blocks）
   - `DetailRelated`
   - `DetailComments`
2. （已完成且整体移除，见文末追加）`VideoTab` 拆为：
   - `VideoStage`（Swiper/手势）
   - `VideoOverlay`（Tab/右栏/底部/进度）
3. `SiteService` 继续拆：
   - `FeedService`（列表/分页）
   - `DetailService`（详情解析）
   - `RouteService`（保留 DomainResolver）
4. `Store` 按领域拆：
   - `Store` 按域收敛（点赞/关注用的 `InteractionStore` 已随视频页签移除）

## 测试

- 评论契约测试已存在；
- 增加：
  - 评论分页/复用行为；
  - 点赞/关注持久化；
  - 线路解析优先级；
  - 详情 JSON 解析 fixture。

## 验收

- `devecocli check arkts` 0 error；
- `devecocli check lint` errors 0，warnings 尽量 ≤ 8；
- `node tests/*.mjs` 全通过；
- 真机冷启动 ≤ 200ms，评论列表 100+ 条滚动不卡；
- HAP 1.6.11 构建并安装。


## 追加完成

- 我的页重设计：身份卡/统计/继续观看/设置/书架
- 收藏子页三栏切换
- 设置页编号分节导航
- 继续观看直达详情


## 验收结果（2026-11-29）

- ArkTS check：0 error / 62 文件
- CodeLinter：0 Error / 19 Warning / 3 Suggestion
- npm test：全部通过（解析、发布、评论契约、版本一致性）
- HAP：1.6.11 / 1000022，2.02 MB
- 真机：冷启动首屏 450ms（网络线路命中），点赞重启持久化通过
- 组件：DetailVideo/Header/ActionBar/Body/GalleryStrip/Related/Comments（DetailVideo 后续合并进 NativeVideo）；CommentRow/PostRow @Reusable
- 服务：FeedService/CommentService 已拆分；InteractionStore 后随视频页签移除


## 追加：视频页签移除（2026-12-10）

- 删除 VideoTab 及 VideoStage/VideoOverlay/VideoActionRail/VideoMetaPanel/VideoTopTabs/LegacyFlowStage/VideoFeedItem/CommentSheet/ShareSheet。
- 删除 shortvideo 官方样例目录与仅供其使用的媒体资源、InteractionStore。
- 底栏收敛为首页/频道/搜索/我的四页签；详情内联与全屏播放（NativeVideo + player/AvPlayerController）保留。


## 追加：文档维护（2026-12-12）

- 现行文档已全量对齐 1.6.11 最终状态（四页签、AVPlayer 官方四篇实践、评论对接、我的页 2.0）；过时描述逐份修正，历史审查（audit/review-*）保留为归档并在 docs/README.md 标注。
- 播放器待办收口为：全屏 PiP/播控中心/竖滑手势真机手测清单；截图与后台播放待拍板（见 next-steps.md）。


## 追加：ijkplayer 切换（2026-12-13）

- AVPlayer 播放链路已彻底移除，详情/全屏改用 ijkplayer（`IjkPlayerController` + `IjkVideo`），接口与宿主调用不变。
- 硬解在本机黑帧，当前为软解 BUFFER；PiP/AVSession/竖滑手势在切换中未保留（需要时在 IjkVideo 上重加）。
- HAP 因双 ABI FFmpeg 库约 59.6MB，abiFilters 不裁 HAR 预编译库。


## 追加：UIVideo 切换（2026-12-14）

- 删除 ijkplayer 依赖与 `IjkVideo`/`IjkPlayerController`，HAP 从 59.6MB 回到 2.06MB。
- 播放改为官方 UIVideo 源码模块（`ui_video` + `ui_base`），宿主为 `pages/PlayerPage.ets`。
- 详情页不内联播放（组件同页限一个实例）；续播条与播放按钮都跳全屏页。
- 待办：横屏下气泡/控件与挖孔避让的实机细校；多段视频（选集）时是否改传多条 videoData 以启用组件「下一条」。
