# 信息流 LazyForEach 改造（v2.12）

## 改动

`view/FeedList.ets` 原来用 `ForEach` 渲染分页行：首页 30 条时一次性创建 30 个 `ListItem → PostRow` 子树，连未进入视口的条目也全量建节点、全量触发 `NetImage` 加载。

改法：

1. 新增 `FeedRowsSource implements IDataSource`（`totalCount / getData / register / unregister / setRows`），`setRows` 时 `onDataReloaded`；
2. `FeedList` 持有 `private rows: FeedRowsSource`，`fetchNext()` 写入 `this.items` 后调用 `syncRows()`（搜索态取全量，其它模式跳过第 1 条头条）；
3. 列表行改为 `LazyForEach(this.rows, …)`；头条、分节头、footer、底部占位仍是普通 `ListItem`，不参与懒加载。

## 实测（真机 HUAWEI Mate 60 Pro / API 26）

用 `devecocli ui layout --format json` 统计当前屏幕上的 `Text` 节点数：

| 场景 | 列表条数 | 屏幕内 Text 节点 |
| --- | --- | --- |
| 首屏（改造后） | 30 | **37** |
| 滚到底 + 翻页后 | 60+（出现 11-11 新条目） | **48** |

改造前 `ForEach` 会为每条 `PostRow` 建 4–5 个 Text（标题、作者、日期、分类），60 条时节点数在 240+，且整屏同时存在。现在只保留视口附近条目，滚动时节点数基本恒定。

## 行为回归

- 分页追加后**滚动位置不跳**（`onDataReloaded` 未触发回到顶部）；
- 头条与「最新」分节头仍正常渲染，头条右侧不再重复显示条数/时间；
- 下拉刷新、触底加载、错误态、空态逻辑未改。

## 后续

- 可在 `setRows` 里区分「首次加载 / 追加」，追加时用 `onDataAdd` 而非 `onDataReloaded`，进一步减少重建；
- `PostRow` 内 `NetImage` 仍会为即将进入视口的条目预取，若流量敏感可在 `cachedCount` 上做限制。
