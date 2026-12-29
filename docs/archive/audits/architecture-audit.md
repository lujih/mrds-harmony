# 架构与性能审计（第一轮）

参考：

- HarmonyOS《懒加载优化性能》《长列表加载丢帧优化》《Swiper 组件加载丢帧优化》；
- 官方建议：LazyForEach 稳定 key、cachedCount 预加载、避免 keyGenerator 中 stringify、`@Reusable` 组件复用。

## 现状

| 文件 | 行数级别 | 问题 |
|---|---|---|
| `view/VideoTab.ets` | 900+ | UI、评论、分享、关注、播放器状态集中在一个组件 |
| `pages/DetailPage.ets` | 900+ | 正文、视频、相关推荐、评论全部内联 |
| `service/SiteService.ets` | 600+ | 请求、解析、评论、详情、分页混合 |
| `service/Store.ets` | 400+ | 收藏/历史/稍后/点赞/关注/评论偏好集中 |

## 已确认的规范符合项

- 视频流使用 `LazyForEach + Swiper + cachedCount(1)`；
- key 使用 `item.id`，未使用 stringify；
- 图片按宽度分桶缓存；
- 离开视频 Tab 释放 AVPlayer。

## 本轮修复

- 站点评论 139 条一次性 `ForEach` 渲染，长列表节点过多；
- 详情页与视频流评论均改为分页显示：
  - 首屏 20 条；
  - 「查看更多评论」每次 +20；
  - 切换视频重置为 20。

## 待重构（优先级）

1. 评论列表改 `List + LazyForEach`，替代分页；
2. 抽出 `CommentSection` 组件，详情/视频流共用；
3. `SiteService` 拆分 `CommentService` / `FeedService` / `DetailService`；
4. `Store` 按领域拆分，避免单例膨胀；
5. `VideoTab` 拆出 `VideoActionRail`、`VideoMetaPanel`、`CommentSheet`；
6. 为评论解析/分页/点赞持久化补单元测试；
7. 评估 `@Reusable` 在 Feed 卡片与评论项上的收益。

## 验收指标

- 139 条评论首屏渲染节点 ≤ 20；
- 详情页打开评论不卡顿；
- 评论分页切换无重复/丢失；
- 后续 LazyForEach 改造后滚动帧率稳定。


## 第 13 轮基线（真机）

- cold start: 103ms
- active base: 启动后约 0.1s 锁定
- first screen ok: 26ms
- 评论组件：List + LazyForEach + cachedCount(4)
- 详情评论高度：0 条 80vp，最多 520vp，自适应


## 15 轮收口

- 评论：CommentService / CommentList(List+LazyForEach) / CommentSheet / ShareSheet
- 视频流：VideoActionRail / VideoMetaPanel / VideoTopTabs
- 评论分页 -> LazyForEach cachedCount(4)
- CodeLinter Errors 0；Warnings 16（多为 @Reusable/循环状态建议）
- 启动基线：cold start 103ms，首屏请求 26ms
- 评论契约测试：136 顶层 / 17 含楼中楼


## 2026-12-12 当前状态（覆盖上文旧快照）

- 视频流已整体移除：删除 `VideoTab` 及其 Stage/Overlay/右栏/顶部页签/LegacyFlowStage、点赞关注 `InteractionStore`、官方 shortvideo 样例与 gsy 依赖；底栏收敛为 首页/频道/搜索/我的。
- 服务分工：`Store`（收藏/历史/稍后/线路/偏好）、`FeedService`（列表流）、`CommentService`（站点评论）、`SiteService`（详情/线路会话）、`DomainResolver`。
- 播放器：官方 **UIVideo**（`ui_video` 源码模块，AVPlayer 内核）+ `pages/PlayerPage.ets` 宿主（续播/进度回写/返回与沉浸恢复）。对照表见 [avplayer-checklist.md](../design-history/avplayer-checklist.md)。
- 详情页已组件化：DetailVideo/Header/ActionBar/Body/GalleryStrip/Related/Comments；评论 List+LazyForEach+@Reusable。
- 质量门禁：`npm test`（解析/发布/评论契约/版本一致性）+ `devecocli check lint`（0 Error）。
