# MrdsApp 性能优化计划

- 日期：2026-12-27
- 状态：执行中；M0 已收口（2026-12-28），M1 待启动。
- 适用版本：v1.9.0 起；M0 冷启动样本采自 v1.8.11 release，v1.9.0 的 UIUX/短视频合入未改变 M0 采样口径。
- 设备与系统：HUAWEI Mate 60 Pro，HarmonyOS API 26。
- 目标：在不破坏站点访问稳定性、缓存正确性、播放状态机和内存预算的前提下，缩短首屏可见时间、减少图片白块和播放缓冲，并建立可持续比较的性能基线。
- M0 收口基线与门槛依据：[PERF-M0-BASELINE-2026-12-27.md](PERF-M0-BASELINE-2026-12-27.md)。

> M0 收口结果：v1.8.11 release 的 12 个冷进程样本中，首内容 P50 `212.5 ms` / P95 `1291 ms`，Feed 取数 P50 `27 ms` / P95 `1071 ms`，解析 P50 `15 ms` / P95 `24 ms`。Profiler、release 多视频播放和弱网采样仍是已登记缺口，不阻塞 M1，但 M2/M3 前必须补齐；详见基线文档。

---

## 1. 结论先行

按投入产出和风险排序，建议执行顺序：

1. **M0：先测准。** 扩展现有 `Diag` 聚合指标，使用 DevEco Studio Profiler 采集首屏、网络五阶段、图片、列表、播放和内存基线。没有基线不开始阈值调参。
2. **M1：首屏网络与解析缓存。** 新增列表首屏缓存和仓库层，先在 `EntryAbility` 侧预取首页，页面先展示已有解析结果，再后台刷新；预取与页面请求合并，避免重复请求。这是最可能直接缩短首屏可见时间的一项。
3. **M2：图片与列表。** 在已有 `LazyForEach + @Reusable + LRU` 之上，补“下载级去重 + 可见范围附近的限量预取”，再用 `cachedCount` 做 2/3/4 的 A/B。**不重复造组件复用，不提高 64 MB 图片内存或 128 MB 磁盘上限。**
4. **M3：在线播放。** 先记录准备、首播和缓冲指标；再对在线源做“默认 / 10 秒 / 20 秒缓冲策略”的单变量实验。暂不做码率自适应。
5. **M4：仅按证据触发。** HTML 解析 TaskPool、`BasicPrefetcher` 动态预加载、RCP 预建连接、在线 ABR，只有 M0/M1 的数据证明其必要且 API 与架构成本可控时才立项。

历史遗留的 `205816` 离线视频内存峰值（约 408.4 MB 离线文件，RSS 峰值约 1.19–1.21 GB）是**独立内存专题**，见 `docs/PERF-FINDINGS-2026-12-22.md`。不能用“继续加大全局缓冲”处理；本计划的播放实验必须把它作为回归观察项，而不是主要优化目标。

---

## 2. 当前实现与真实缺口

### 2.1 首屏与网络

| 当前事实 | 位置 | 性能含义 |
| --- | --- | --- |
| 首页列表的网络请求由 `FeedList.aboutToAppear()` 触发，随后 `reload() → fetchNext()` 调 `FeedService.loadHome(1)`。 | `view/FeedList.ets`、`service/FeedService.ets` | UI 构建和子组件生命周期在前，请求发起在后。官方指出“在页面子组件中发起网络请求”和“在异步函数中发起请求”都可能延后起点。 |
| `EntryAbility.bootstrap()` 完成 Store / 线路 / 域解析等初始化后才 `loadContent`，目前没有首页数据预取。 | `entryability/EntryAbility.ets`、`pages/Index.ets` | 有可用的空档提前发起唯一一次首页请求，但必须等必要配置水合完成。 |
| `FeedService.loadHome/loadCategory/loadSearch` 每次都是 `SiteService.fetchHtml + parseList`。 | `service/FeedService.ets` | 没有“解析后的列表结果”缓存；即使 HTTP 层有缓存，也要再次读盘、解析并等页面请求链走到。 |
| 站点非详情路径经 `HttpClient.getPageCached` 走 HTTP 页面缓存，带 5 分钟级别的 `maxAgeMs`；有 `ETag/Last-Modified` 时仍要条件请求，网络失败且允许时可回退旧 HTML。 | `service/SiteService.ets`、`net/HttpClient.ets`、`net/HttpCache.ets` | 已有“HTML 级”缓存，不是“解析模型级”缓存；不能把它当作首屏缓存已实现。 |
| `FeedList.reload()` 一开始就清空 `rows` / `items` / `seenIds`，再等网络。 | `view/FeedList.ets` | 已有可用旧内容也会先消失；弱网下更容易出现整页空白。 |
| `/archives/` 详情页和视频页为防签名 URL 过期而绕过旧 HTML 缓存。 | `service/SiteService.ets` | 这是正确行为。新的缓存层不得覆盖详情、播放地址或任何带签名的资源。 |
| 线路解析已有 `DomainResolver.warm()`，请求层会轮询候选线路。 | `service/DomainResolver.ets`、`service/SiteService.ets` | 不新增并发抓取；预取必须复用现有单请求、挑战处理和超时预算。 |

### 2.2 列表与图片

| 当前事实 | 位置 | 性能含义 |
| --- | --- | --- |
| 信息流已使用 `LazyForEach`，行组件 `PostRow` 已有 `@Reusable` 和 `aboutToReuse`，并设置 `.reuseId('post-row')`；`NetImage` 也有复用代际保护。 | `view/FeedList.ets`、`view/PostCard.ets`、`view/NetImage.ets` | **懒加载和组件复用已经存在，不再列为待办。** |
| 信息流 `List` 没有显式 `cachedCount`。 | `view/FeedList.ets` | 默认缓存屏内外节点数，官方建议结合业务实测；不应凭感觉直接改成大值。 |
| 页面没有根据可见区预取封面；`ImageLoader.preload()` 主要服务离线图片缓存。 | `view/FeedList.ets`、`service/ImageLoader.ets` | 首屏图片通常等 `NetImage` 创建后才开始下载。 |
| 图片内存缓存上限为 36 张 / 64 MB，磁盘缓存约 128 MB；内存命中立即 `apply`，同 `url + targetWidth 桶`的 `load()` 用 `inflight` 去重。 | `service/ImageLoader.ets` | 这些能力应复用，不需要新缓存系统。 |
| 磁盘缓存文件名只按 URL 哈希；`preload(url)` 只下载、解密、写盘，不解码，也不进入 `load()` 的 `inflight`。 | `service/ImageLoader.ets` | 如果直接拿它做可见区预取，可能与正在渲染的同一图片重复下载。**先补下载级合并，再预取。** |
| `preload()` 写盘、`load()` 读盘是同一 URL 磁盘键，但预取后仍需组件解码。 | `service/ImageLoader.ets`、`view/NetImage.ets` | 预取主要减少“下载 + 解密 + 写盘”，不会消除全部解码开销。不要把它说成完整消除白块。 |

### 2.3 播放器

| 当前事实 | 位置 | 性能含义 |
| --- | --- | --- |
| 在线源直接 `p.url = this.url`；离线 m3u8 才用 `createMediaSourceWithUrl` + `setMediaSource` 和 `preferredBufferDuration: 10`；离线目录用 `createMediaSourceWithDirectory`。 | `player/PlayerEngine.ets` | 在线播放没有可调策略，也没有和离线一致的实验开关。 |
| 已监听 `stateChange`、`bufferingUpdate`、`error`、`audioInterrupt` 等回调；播放失败会进 `Diag.playerError`。 | `player/PlayerEngine.ets`、`service/Diag.ets` | 有接入指标的良好基础，但缺 `prepare`、首播、缓冲次数和累计时长。 |
| 背景音中断、前后台、surface 重建、续播 seek、本地回环限速等状态机较复杂。 | `player/PlayerEngine.ets` | 调整源设置方式必须做完整回归，不能只验证“能播”。 |

### 2.4 现有诊断底座

- `Diag` 已有：最近 200 条环形事件、`coldStart`、`firstContentReady`、网络 `request/challenge` 阶段耗时、失败分类持久化、评论失败、播放失败。
- `DiagPage` 已有概览、事件列表、复制和清空入口。
- 缺口：没有 feed 取数/解析/缓存命中、图片命中/预取/失败聚合、播放准备/首播/缓冲统计。
- 暂未测出解析耗时，**不能先验地认定 `parseList` 需要 TaskPool**。

---

## 3. 官方文档依据

以下均在本轮通过 `devecocli docs search` / `devecocli docs read` 查阅。官方示例数字只用于理解机制，不作为 MrdsApp 收益承诺。

### 3.1 首屏请求时机与缓存二次刷新

1. **《点击完成时延分析》**
   - docId：`best-practices/best-practices/应用质量/性能/性能分析/点击完成时延分析/bpta-click-to-complete-delay-analysis`
   - 要点：避免在异步函数中发起网络请求、避免在页面子组件中发起网络请求；请求发得太晚时，应提前发起或先缓存数据、再二次刷新；网络本身慢则需预连接/预解析或 CDN，并先区分“请求本身慢”与“发起太晚”。
   - 对本项目：`FeedList` 子组件内起请求是“发起晚”的结构性问题。首屏缓存和预取优先级高于更换网络库。

2. **《资源提前加载》**
   - docId：`best-practices/best-practices/应用质量/性能/性能优化/资源提前加载/bpta-preloading-resources`
   - 要点：带网络请求的页面跳转，完成时延主要受 HTTP 请求影响；网络本身难优化时应提前发起或缓存；图片可在组件创建前预下载到应用沙箱。
   - 对本项目：支持“首页预取不阻塞 UI”和“封面按可见范围提前落盘”；Web 组件的预连接/预加载/预渲染**不适用**，当前应用没有依赖 WebView 的页面。

3. **《应用冷启动时延优化》**
   - docId：`best-practices/best-practices/应用质量/性能/性能场景优化案例/应用启动与响应优化/应用冷启动时延优化/bpta-application-cold-start-optimization`
   - 要点：冷启动包含首页首帧渲染与数据展示；可在 `AbilityStage/UIAbility onCreate` 提前发起网络预处理但不要等待结果；本地持久化首页数据可减少首帧白屏；生命周期回调中避免同步重活。
   - 对本项目：`EntryAbility.bootstrap()` 在必要配置就绪后、`loadContent` 前启动首页预取；本地缓存仅放轻量列表模型，读取不能同步阻塞首帧。

4. **《网络性能问题定位指导》**
   - docId：`best-practices/best-practices/应用质量/性能/性能分析/网络性能问题定位指导/bpta-network-performance-issue-localization`
   - 要点：用 Profiler 的 Network 模板把“感觉慢”拆成“哪段慢”，而不是直接改业务逻辑。
   - 对本项目：作为 M0 的定位流程。

5. **《网络诊断：Network分析》**
   - docId：`guides/harmonyos-guides/开发工具/DevEco_Studio_Windows_macOS版/优化应用性能/网络诊断_Network分析/ide-profiler-network`
   - 要点：请求分为 DNS 解析、TCP 连接、TLS 连接、请求等待、接收响应五阶段；Network 模板含 Network Traffic、Network Request、User Trace、ArkTS Callstack、Callstack 泳道；受隐私策略限制，已上架应用不能录制 Network，本地调测包可尝试。
   - 对本项目：网络五阶段用 debug 本地包录制，端到端首屏时延用 release 包记录，两类数据不混用。当前本机 `devecocli profiler` 返回“需要 Command Line Tools”；M0 默认走 DevEco Studio Profiler GUI，配置 `DEVECO_CLI_CLT_PATH` 后再补 CLI 自动采集。

### 3.2 图片与长列表

6. **《Image白块解决方案》**
   - docId：`best-practices/best-practices/应用质量/性能/性能场景优化案例/专项问题解决方案/Image白块解决方案/bpta-image-white-lump-solution`
   - 要点：Image 分组件创建、下载、解码、刷新四阶段；可在组件创建前预下载并缓存到沙箱，让 Image 首次读取缓存。官方示例白块 `1300 ms → 32.6 ms` 仅为示例程序结果。
   - 对本项目：`ImageLoader` 有磁盘缓存和按 URL 的预取落盘，具备复用条件；但现有预取只写盘不解码，因此按“减少下载/解密等待”评估，不承诺官方数字。

7. **《长列表加载丢帧优化》**
   - docId：`best-practices/best-practices/应用质量/性能/性能场景优化案例/界面渲染性能优化/长列表加载丢帧优化/bpta-best-practices-long-list`
   - 要点：懒加载、缓存列表项、动态预加载、组件复用、布局优化五类手段；`cachedCount` 不显式设置时默认是屏幕内节点数（最大 16）；官方 6 条/屏实验里 `cachedCount=3` 丢帧率最低（3.7%，默认 6.6%），继续增大不再显著改善。`BasicPrefetcher/IDataSourcePrefetching` 可用于动态预取/取消，但需先核对 API 版本与接入成本。
   - 对本项目：维持已有懒加载与复用；`cachedCount` 只做 A/B，不照搬 3；动态预取先用手动限量队列，`BasicPrefetcher` 留在条件项。

### 3.3 媒体播放

8. **《在线视频播放卡顿优化》**
   - docId：`guides/harmonyos-guides/指南/媒体/Media_Kit_媒体服务/媒体开发指导_ArkTS/媒体开发实践/在线视频播放卡顿优化/online-video-playback-lags-optimize`
   - 要点：弱网/高码率下可合理增大 `preferredBufferDuration`，或对支持的流媒体用 `setBitrate()` 调码率；缓冲区有起播、止播、下载启动、下载暂停水位线。官方给出的自定义缓冲区范围约 5–20 MB、`preferredBufferDuration` 以秒计。HLS 开启手动 `setBitrate()` 后，AVPlayer 默认自适应失效，需要业务自己管理。官方弱网测试的卡顿率变化是示例数据。
   - 对本项目：先做 10 秒 / 20 秒策略 A/B，不超官方示例上限；ABR 需完整自管策略，放条件项。

9. **《基于AVPlayer播放网络视频实践》**
   - docId：`guides/harmonyos-guides/指南/媒体/Media_Kit_媒体服务/媒体开发指导_ArkTS/媒体开发实践/基于AVPlayer播放网络视频实践/avplayer-network-video`
   - 要点：简单场景可直接设置 `url`；需要额外策略时可用 `createMediaSourceWithUrl` + `setMediaSource` + `PlaybackStrategy`（示例包含 `preferredBufferDuration: 20`、`showFirstFrameOnPrepare: true`）；`bufferingUpdate` 的 `CACHED_DURATION` 是预估，不能当作精确事实。
   - 对本项目：在线源切换到显式 `MediaSource + PlaybackStrategy` 有官方路径可循；把 `showFirstFrameOnPrepare` 当作独立变量验证，不与缓冲时长同时下结论。

10. **《TaskPool指定任务并发度场景》**
    - docId：`guides/harmonyos-guides/指南/应用框架/ArkTS_方舟编程语言/ArkTS并发/应用多线程开发实践/应用多线程开发实践案例/TaskPool指定任务并发度场景/taskpool-async-task-guide`
    - 要点：TaskPool 的异步队列可以控制并发度，避免资源过载；适合网络、视频流、数据库等耗时任务。
    - 对本项目：仅当 `parseList` 被证明占用首屏关键路径且影响帧/首内容时，才评估纯数据解析迁出主线程。**不是默认优化项。**

---

## 4. 指标体系与基线方案（M0）

### 4.1 指标定义

所有耗时以同一单调时间源记录，诊断详情不保存带签名 query/token 的 URL。沿用 `Diag.record` 的事件格式，但新增 feed/image/player 的**内存聚合统计**；不要把每张图片、每次缓冲水位都塞进 200 条环形事件，以免诊断本身造成开销。

| 层级 | 指标 | 口径 | 采集来源 |
| --- | --- | --- | --- |
| 启动 | `coldStart` / 窗口加载 | 现有 `Diag` 口径，保持可比 | `EntryAbility`、`Diag` |
| 首屏 | `firstContentReady`、缓存可见耗时 | 现有首页第 1 页成功口径；新增缓存快照显示耗时 | `FeedList` / 新仓库层 |
| 网络 | 请求耗时、挑战耗时、失败分类 | 现有 `request` / `challenge` / `netFail`；另记首页逻辑请求次数 | `Diag`、网络层 |
| 网络细分 | DNS / TCP / TLS / 请求等待 / 接收响应 | Profiler Network 五阶段，按域名/请求查看 | DevEco Studio Profiler |
| Feed | fetch 耗时、parse 耗时、缓存命中、stale 展示、in-flight 合并、条数 | 从仓库发起取数到 HTML 返回、解析完成；缓存来源分内存/磁盘 | 新增 feed 聚合 |
| 图片 | 内存/磁盘/网络命中、下载+解密+写盘耗时、解码耗时、prefetch 完成/取消/失败、同 URL 下载次数 | 聚合计数与 P95；不要每个图片事件都持久化 | `ImageLoader` 新增聚合 |
| 列表 | 匀速滚动丢帧率/丢帧数、可见项数、`cachedCount` | 固定路径、固定速度、固定 60 秒 | Profiler Frame/Time 或 `devecocli profiler performance lost-frames`（若可用） |
| 在线播放 | source 赋值到 initialized/prepared 的耗时、首次 playing/timeUpdate 耗时、起播后 buffering 次数与累计时长、error code、在线/离线 | 首播与后续缓冲分开；`CACHED_DURATION` 只作辅助参考 | `PlayerEngine` + `Diag` |
| 内存 | 进程 RSS（以及 Profiler 可得的 native 内存） | 在固定场景结束后采样，记录进程版本与场景 | Profiler Memory / 设备侧工具 |
| 稳定性 | `netFail`、`playerError`、空白/重试次数 | 每轮样本全量记录，不丢离群值 | `Diag` |

说明：

- “首帧”以工程可观测口径记录为 `sourceStart → prepared` 和 `sourceStart → 首次 playing/首个 timeUpdate`；如果 `showFirstFrameOnPrepare` 在 playing 前已显示画面，再结合录屏或 Profiler 佐证。不要用 `CACHED_DURATION` 冒充真实首帧。
- Feed 的 `parseMs` 必须先单独量出来，才谈 TaskPool。
- 所有指标保留构建类型、冷/温启动、网络类型、缓存状态和视频样本，避免“优化前后环境不同”的假结论。

### 4.2 测试环境与角色

- 主设备：HUAWEI Mate 60 Pro，API 26；固定屏幕亮度、刷新率和后台应用状态，避免边充电/高温降频时采集。
- 构建：
  - **release 构建**：端到端首屏、滚动、播放、内存的主口径。
  - **debug 本地构建**：Network Profiler 五阶段与组件级定位；debug 开销不用于和 release 比较绝对耗时。
  - 当前本机 `devecocli profiler` 受 Command Line Tools 缺失限制，先用 DevEco Studio Profiler GUI。若后续配置 `DEVECO_CLI_CLT_PATH`，再把 CLI 结果与 GUI 结果做同环境校验。
- 网络：普通 Wi-Fi 为默认；弱网用 `devecocli device network-sim` 的自定义带宽/延迟场景（API 20+，若设备不支持则改用路由器限速），每轮记录实际模拟参数。
- 站点：只在同一线路、同一时段对比，记录站点可用性；CloudFront 挑战、CDN 和站点内容变化属于外部变量。不得用“多并发抓取”来压测或改善站点耗时。
- 重复：时序指标每场景至少 10 个有效样本，弱网/视频至少 5 个；报告中位数 P50、P95、最大值和失败数。保留离群样本并备注原因。
- 首轮流程：
  1. 每次安装/清数据前记录版本与测试场景。
  2. release 采基线；debug 单独录 Network 五阶段与主线程调用栈。
  3. 固定脚本做冷启动、缓存启动、切频道、搜索、下拉刷新、滚动、进详情、在线播放、离线内存回归。
  4. 保存原始结果，并在本计划或独立结果文档中更新“优化前/变化/优化后”。

### 4.3 基线场景

| 编号 | 场景 | 前置条件 | 重点指标 |
| --- | --- | --- | --- |
| S1 | 首次冷启动首页 | 清除应用数据，无 Feed 缓存；普通 Wi-Fi | 窗口加载、`firstContentReady`、网络五阶段、首页逻辑请求次数 |
| S2 | 有缓存冷启动 | 先成功加载一次，force-stop 进程后重启，保留应用数据 | 缓存可见耗时、后台刷新耗时、无白屏、应用请求数 |
| S3 | 温启动 | 系统最近任务恢复应用 | 首内容/恢复时间、是否重复请求 |
| S4 | 频道切换 | 连续切换 5 个频道，每次等首屏稳定 | 首内容、请求/解析耗时、是否存在旧响应串台 |
| S5 | 搜索 | 固定关键词，冷、热各一轮 | 首内容、缓存命中（仅内存）、旧请求取消 |
| S6 | 下拉刷新 | 有缓存状态下拉 | 强刷开始到新结果、失败时是否保留旧列表 |
| S7 | 长列表滚动 | 60 秒匀速滚动，清空图片缓存和保留图片缓存各一轮 | 丢帧、内存、图片命中、预取队列 |
| S8 | 详情往返 | 首页→详情→返回，重复 5 次 | 返回时列表位置/内容是否闪烁、主线程耗时 |
| S9 | 在线视频正常网络 | 固定一组视频样本，起播并播放至少 60 秒 | prepare、首次 playing、缓冲次数/时长、RSS |
| S10 | 在线视频弱网 | 同一视频样本，加入固定带宽/延迟模拟 | 起播、缓冲、错误码、策略差异 |
| S11 | 离线大文件回归 | `205816` 或其他可复现大文件样本（有则测，无则记录缺样） | RSS/native 内存曲线；只作安全回归，不用来评价在线缓冲策略 |
| S12 | 每次迭代后的功能回归 | 新缓存/预取/策略开关开启和关闭 | 列表顺序、去重、搜索语义、刷新、续播、前后台与 surface 重建 |

### 4.4 验收门槛（M0 已冻结）

以下门槛在 2026-12-28 M0 收口时冻结。M1/M2/M3 均以**同一候选构建的控制组/实验组 A/B** 为准；M0 绝对值作为参考基线，不直接替代同构建对照。Profiler、帧率与 release 播放样本缺口须在对应阶段启动前补齐。

| 方向 | 冻结验收标准 |
| --- | --- |
| 首屏网络/缓存 | 同一候选构建 A/B：有 Feed 缓存时首内容 P95 ≤ 无缓存对照组的 75%（≥25% 改善）；无缓存路径 P95 不劣于同构建对照组 5%；首页逻辑请求（不含 CloudFront 挑战/重试）双发为 0。M0 v1.8.11 release 参考：首内容 P50/P95 `212.5/1291 ms`、取数 `27/1071 ms`、解析 `15/24 ms`。 |
| 弱网/离线正确性 | 有缓存时先能看到内容；刷新失败不清空旧列表；下拉刷新确实绕缓存；查询切换不显示上一查询的行。 |
| 图片预取 | 同一构建下，同一 URL 的预取与渲染重复下载为 0；首屏/回访封面缓存命中提升；RSS P95 增幅 ≤10%，且维持 64 MB 内存 LRU / 128 MB 磁盘预算不增。M0 清图试点参考：11 张封面全走网络、下载平均 482 ms、加载平均 496 ms。 |
| 长列表 | 60 秒滚动丢帧不劣于同构建基线；`cachedCount` 在 2/3/4 候选中按“丢帧 → 内存 → 首屏”顺序择优。Frame/Profiler 工具缺口须在 M2 签收前补齐。 |
| 在线播放 | 同一候选构建于正常/弱网做对照：弱网起播后总缓冲时长 P95 降低 ≥20%；首播 P95 不劣化超过 10%；RSS P95 增幅 ≤10%；无新增 OOM/播放错误。release 播放基线因站点超时未取得，M3 必须自带 A/B 对照；M0 仅有 debug 试点（准备 `1693 ms`、首播 `1752 ms`）。 |
| 稳定性 | `netFail`、`playerError` 不高于同构建对照组；无新增白屏、列表重复/漏项、播放状态机回归。 |

M0 已确认解析耗时仅 14–24 ms，首屏主要受网络取数支配，因此 TaskPool 不在 M1 范围；M2/M3 启动前必须补齐 Profiler/帧率/播放基线缺口。

---

## 5. 分阶段实施计划

### M0：基线、指标与诊断完善（已完成，2026-12-28）

**目的**：让每个后续改动都有可重复的前后对比，并定位真正耗时。

工作包：

- **M0-1 诊断聚合**
  - 在现有 `Diag` 基础上新增 feed、image、player 的聚合计数器/摘要；环形事件仍只保留关键失败、冷启动、首内容、阶段耗时和少量缓冲边界事件。
  - 新增阶段耗时与统计的持久化/复制输出；沿用诊断页，不另建日志系统。
  - 不在事件 detail 中记录完整 URL、签名参数、Cookie 或 token；沿用 `host + 路径扩展名` 的脱敏方式。
- **M0-2 Feed 拆点**
  - 在 `FeedService` 附近给 `fetchHtml`、`parseList`、整体 `load*` 记录耗时，能区分 HTML 返回与解析完成的边界；记录首页逻辑请求次数和缓存状态占位。
  - 缓存层尚未实现时，先记录 `cache=miss`，为 M1 的命中率留出字段。
- **M0-3 图片拆点**
  - 在 `ImageLoader.loadInternal` / `preload` 记录内存命中、磁盘命中、网络下载、解密/写盘、解码等分段耗时和失败原因。
  - 区分 `load` 与 `preload`；记录当前同 URL 并发下载是否可观测，但此阶段不改变下载行为。
- **M0-4 播放拆点**
  - 在 `PlayerEngine.setSource` 记录源类型（online/offline/local）、开始时间；在 `initialized`、`prepared`、首次 `playing`/`timeUpdate` 记里程碑。
  - 基于已有 `bufferingUpdate`/`stateChange` 统计**起播后**缓冲开始次数、结束次数、累计等待时间；把首次准备等待与起播后卡顿分开。
  - 保留既有 `playerError`，补策略名/缓冲配置版本，便于 A/B 归因。
- **M0-5 Profiler 基线与结果**
  - 跑完第 4.3 节场景；Network 五阶段用 debug 本地包，端到端指标用 release。
  - 另给 `parseList` 和图片解码留 ArkTS Callstack/Time 采样，确认主线程是否被它们占用。
- **M0-6 冻结目标**
  - 输出真实 P50/P95、失败数、环境记录；据此修订 4.4 的候选门槛，再进入 M1。

涉及文件（计划）：`service/Diag.ets`、`pages/DiagPage.ets`、`view/FeedList.ets`、`service/FeedService.ets`、`service/ImageLoader.ets`、`player/PlayerEngine.ets`，以及对应合同测试。

验收：

- 采样功能不影响现有功能；反馈正常、无状态机回归。
- 诊断增加后，release 首内容/滚动 P95 相对 M0 前的波动不超过测量噪声；若诊断本身引起可测退化，改为聚合/采样。
- 能回答：首屏耗时中，网络、挑战、解析、页面构建、图片下载/解码各占多少。

风险与回滚：仅埋点层改动，按文件回退即可；聚合数据只驻留内存，关键摘要沿用已有持久化机制，避免频繁同步写盘。

**执行结果（2026-12-28）**：M0-1 至 M0-4 已实现并随 v1.8.11 / v1.9.0 发布；M0-6 已基于 v1.8.11 release 的 12 个冷进程样本冻结第 4.4 节门槛。M0-5 受工具与站点限制仍有缺口：`devecocli profiler` 缺少 Command Line Tools，DevEco Studio GUI 访问未获授权；Network 五阶段、Time/Frame、release 多视频/弱网播放与内存采样未完成，已在 [PERF-M0-BASELINE-2026-12-27.md](PERF-M0-BASELINE-2026-12-27.md) 第 4–6 节登记，M2/M3 启动前补齐。

---

### M1：首页预取 + 解析结果缓存 + 先展示后刷新（核心收益项）

**目的**：让“请求更早出发”和“已有内容先出现”，同时保证不重复请求、不展示错误内容。

#### 5.1 新增仓库与缓存模型

建议新增：

- `service/FeedCache.ets`：解析后首屏结果的序列化、内存 LRU 和磁盘缓存。
- `service/FeedRepository.ets`：列表首屏的统一取数入口，处理缓存、网络刷新、in-flight 合并和请求代次。

首版范围刻意收窄：

- 仅缓存首页/分类/搜索的**第 1 页**。后续分页仍走原网络路径，避免一次引入复杂分页补丁。
- 搜索关键词只在**内存**中短时缓存，不落盘；空关键词不请求、不缓存。
- 磁盘只保存首页与最近若干分类首屏，放在应用沙箱的 `filesDir` 下独立目录（建议 `filesDir/feedcache/`，不放 `cacheDir`，避免系统清理后丢失启动缓存）；初始上限建议 16 条、总量 4 MB，超限按 LRU 清理，单条损坏或结构版本不匹配直接丢弃并回源。上限可在 M1 实测后调整。
- 缓存键至少包含：`mode | slug | trimmedKeyword | page=1 | parserVersion | resolvedBase`。解析规则版本或线路基址变化时，旧条目自然失配，不能拿旧解析结构或旧主机资源硬套新配置。
- 缓存只保存公开列表模型（标题、链接、封面、作者、摘要等既有字段）和 `savedAt/hasMore` 等；**不保存 `/archives/` 详情 HTML、m3u8、播放地址、带签名参数 URL、Cookie、诊断事件或用户隐私信息。**
- 不缓存失败响应。空列表只有“请求成功且确实解析为空”才可保存，且按短 TTL 处理；不能把超时/挑战失败/空页面当成空结果长期缓存。

缓存策略建议（初始值，M1 基线后调整）：

- `fresh`：5 分钟；同一次应用会话中，已校验过的键在 fresh 内不重复自动刷新。
- 可展示的 `stale` 上限：24 小时；超过上限按 miss 处理。
- 冷启动首次命中磁盘缓存：先展示（即使还在 fresh 内），本会话第一次进入该键发一次后台刷新；同一会话再次进入且仍 fresh 时不再自动请求。
- 下拉刷新、用户手动重试明确强制回源；旧缓存不参与强制刷新请求的合并。
- 后台刷新失败：保留当前行和 `savedAt`，以非阻塞提示说明“显示缓存内容/刷新失败”，不要用整页错误覆盖已有内容。

#### 5.2 请求提前与合并

流程建议：

1. `EntryAbility.bootstrap()` 在 Store、解析规则、线路/域解析等必要配置完成之后、`loadContent` 之前，调用 `FeedRepository.prefetchHome()`；**不 await 网络结果**，只启动一次首页首屏请求并立即继续加载页面。
2. `FeedList.aboutToAppear()` 不再先清空后直接 `loadHome`，而是：
   - 先向仓库同步读取内存快照（如有），立即渲染；无内存快照时由仓库异步读盘，读盘完成后再无闪烁更新；
   - 同时加入/发起该键的仓库请求。若 `prefetchHome` 已在途，直接合并到同一个 Promise，不能再发第二次；若本会话已校验且有 fresh 快照，直接使用，不重复请求；若需要后台刷新，则请求完成后更新 UI。
3. 同一缓存键的在途请求去重；不同查询不得互相覆盖。仓库层维护键内代次，页面保留现有 `seq` 作为第二道保护。切换查询时，旧查询可以继续完成并写入自己的缓存，但绝不能写入新查询的行。
4. 后台刷新回来时：
   - 用户仍在列表顶部且无手势：可以更新数据，但不要先清空列表；尽量按稳定 ID 替换/合并，保持列表位置。
   - 用户已经滚动阅读：不强行重排当前列表，可保留新结果供下次进入或用户手动刷新使用，避免跳位。
   - 新结果加载更多前，必须先确认首屏刷新完成；不能在旧缓存尚未校验时用其 `hasMore` 直接预取第 2 页。
5. 下拉刷新：不清空当前列表，网络成功后再替换并回到顶部；失败保留旧内容。切换频道/关键词时旧行不属于新查询，只允许展示新键自己的缓存或占位/加载态，不能展示旧分类的行。
6. 保持现有网络预算、CloudFront 挑战重试和单请求模型。预取只提前**一个首页请求**，不预取频道列表、不预取第 2 页、不增加并发站点抓取。

#### 5.3 页面改造与兼容

- 仓库返回只包含现有 `PostItem` 所需字段；反序列化后校验必要字段，非法条目丢弃。
- 保持现有去重（`seenIds`）、`next` 分页、搜索空关键词、布局、滚动位置恢复和骨架/错误 UI；首屏缓存命中时走已就绪状态，不显示误导性的全屏加载。
- 记录 `firstContentReady` 时确保只在正确查询的首屏内容真正渲染后打点，不把缓存读取成功误记为首内容可见；新增独立的 `cachedShownMs` 便于归因。
- 不把列表接口的缓存逻辑塞进 `PlayerPage` 或 `/archives/` 详情路径。

#### 5.4 测试与验收

必须覆盖以下场景（补 source contract 和可执行的纯逻辑测试；真机执行关键 UI 场景）：

- 无缓存首次启动：首页逻辑请求只有 1 次；预取与 FeedList 不双发。
- 有缓存冷启动：先显示，再后台刷新；无全屏加载遮挡；新结果替换不闪回空白。
- 弱网/断网：有未过期 stale 缓存时仍可显示，错误非阻塞；无缓存时保持原错误 UI。
- 下拉刷新强制网络；失败保留旧行；成功后内容更新并回到顶部。
- 连续切换分类/搜索：旧响应不串台；新查询不显示旧查询内容；分页不会抢跑。
- 缓存失效：解析规则版本/线路基址变化、缓存损坏、超 TTL 都回源；搜索不落盘。
- `/archives/`、m3u8、播放地址绝不进入 Feed 缓存。

验收按 4.4 首屏/正确性项执行。若 M1 未达到目标，先定位是网络慢、发起仍晚、缓存读写慢还是解析慢，不把 M2/M3 一起堆进同一版本追进度。

涉及文件：新增 `service/FeedCache.ets`、`service/FeedRepository.ets`；修改 `service/FeedService.ets`、`view/FeedList.ets`、`entryability/EntryAbility.ets`、`service/Diag.ets`、`pages/DiagPage.ets`、测试合同文件。回滚方式：保留仓库开关；关闭后走原“清空后取网络”路径，独立缓存目录可直接删除，不影响其他模块。

---

### M2：图片限量预取与列表参数调优

**目的**：减少滚动时的封面白块，不增加不必要的流量、并发或内存。

#### 6.1 先统一图片下载去重

- 当前 `load()` 的 `inflight` 键含宽度桶，值为 `PixelMap`；`preload()` 只下载原始字节并写盘，未共用下载请求。先抽出一个“按 URL 合并原始下载”的层（或等价机制），让 `loadInternal` 与新的预取路径共享下载 Promise，再各自做解密/解码/写盘。
- 保持磁盘键为 URL、内存键为 `url@宽度桶`，不新增第二套缓存目录，不提高 64 MB 内存 / 128 MB 磁盘预算。
- 预取只下载、解密、写盘，**不预解码**。内存中只保留正常可见加载所需 PixelMap；不要把所有预取图放进 LRU。这样控制内存，但也意味着白块改善只覆盖下载/解密/写盘部分，解码成本仍需 M0 Profiler 验证。
- 确保预取后 `NetImage` 的 `load()` 命中同一磁盘文件；验证预取与同时渲染不会出现两次网络下载。

#### 6.2 可见范围预取队列

- 在 `FeedList` 的 `List` 上使用 `onScrollIndex`（或能稳定映射到帖子下标的等价可见区回调）获取当前可见帖子范围；注意 List 中还有 `PostHero`、`SectionHead`、footer 等非帖子 `ListItem`，需要维护下标映射，不能把头部项当封面。
- 只预取可见区之后少量封面的原始资源，初始候选为 6 条、并发上限 2、队列上限 12；快速滑动或查询切换时取消旧队列，用新可见区重新排序，避免队列堆积。
- 首屏数据可用后，可在行组件创建前尽量调度首屏封面的预取；与行组件加载共用下载去重，不改变图片最终显示逻辑。
- 不预取整页列表、不预取下一整页、不新增视频封面大图预取。蜂窝网络下是否暂停预取涉及 Network Kit 检测与用户设置，首轮不引入；先用小队列控制流量和功耗，M2 后再根据数据决定。
- 取消/页面消失时清理队列和回调；预取失败不影响占位和点击重试，不写入错误缓存。

#### 6.3 `cachedCount` 与组件复用

- 保留现有 `LazyForEach`、`@Reusable`、`aboutToReuse`、`NetImage` 代际保护，不重复实现。
- 在信息流 List 上分别测 `cachedCount` 2、3、4（以及不设置的现状作为 M0 基线），固定设备、固定滚动脚本，记录丢帧、首屏时间、图片内存和总 RSS。
- 只有在 `cachedCount` 明显改善滚动且不造成内存/首屏回退时采用；不能因为官方 6 条/屏实验得到 3，就在本应用盲目固定为 3。
- 不直接接入 `BasicPrefetcher`/`IDataSourcePrefetching` 或切换 ScrollComponents。若手动队列在快速滑动场景仍不够，再核对目标 API 版本、运行时兼容与源码改动成本，单独评估。

#### 6.4 验收与回滚

- 对比 M0 与 M2：预取队列指标、图片命中率、首屏图片完成耗时/白块观察、S7 滚动丢帧、RSS；同 URL 下载重复次数应为 0。
- 无新增图片失败、OOM、错图/复用串图；`aboutToRecycle`/`aboutToReuse` 行为保持正确。
- 预取开关可独立关闭；关闭后回到当前按需加载路径，缓存格式不变，不需要迁移。

涉及文件：`service/ImageLoader.ets`、`view/FeedList.ets`、`view/NetImage.ets`（仅在去重/预取接入需要时）、`service/Diag.ets` 和测试合同。

---

### M3：在线视频缓冲策略与播放指标 A/B

**目的**：在弱网或高码率片源下降低起播后卡顿，同时确认内存与播放状态机没有退化。

#### 7.1 沿用 M0 指标，先统一策略入口

- 只给在线源增加显式策略；离线 m3u8 的 10 秒策略和目录源保持不变，避免同时改多条播放路径。
- 在线源尝试使用 `media.createMediaSourceWithUrl(url, {})` + `p.setMediaSource(source, strategy)`，策略中只改需要验证的 `preferredBufferDuration`；保留当前 `p.url` 路径作为开关关闭时的回退。
- 在 `setSource` 的同一处记录策略名称/缓冲秒数，确保 `Diag` 的播放样本能按策略分组。不要在失败诊断中写入带签名的播放 URL。
- 若 `setMediaSource` 失败，记录错误并按预定义开关回退到原路径；不要静默吞错或重复 `prepare`。

#### 7.2 单变量实验矩阵

| 实验组 | 在线源 | 变量 | 目的 |
| --- | --- | --- | --- |
| A（对照） | 当前 `p.url` | 默认行为 | M0 基线 |
| B | `MediaSource + PlaybackStrategy` | `preferredBufferDuration: 10` | 与离线一致的最小策略候选 |
| C | `MediaSource + PlaybackStrategy` | `preferredBufferDuration: 20` | 弱网缓冲增强候选（官方示例上限） |
| D（条件） | 在 B 或 C 胜出基础上 | `showFirstFrameOnPrepare: true` | 单独评估感知首帧，不与 B/C 混合归因 |

- 组 D 只有在 B/C 确定后再做；`showFirstFrameOnPrepare` 可能影响续播/首次画面行为，需单独验证。
- 超过 20 秒不在本轮尝试；是否继续增大以后要看内存上限与官方支持范围，不能靠试探性无限加大。
- 先不改 `setBitrate()`。若之后仍需 ABR：必须读取可用码率列表、`bitrateDone`/`videoSizeChange` 等信息，结合 `getPlaybackInfo` 的近期平均下载速率及 `bufferingUpdate` 的 `CACHED_DURATION`（仅作估计）制定阈值，并意识到手动 `setBitrate()` 后 AVPlayer 默认自适应失效，需要自管升降码率和切换频率。该工作放入 M4 独立设计。
- 不新增视频预加载队列或视频磁盘缓存；在线播放地址由站点签名，不能持久缓存。

#### 7.3 验收与回滚

- 在 S9/S10 用同一组视频样本对比 A/B/C（必要时 D）：准备耗时、首次 playing、起播后缓冲次数/累计时长、错误码、RSS。
- 至少覆盖：起播、暂停/继续、拖动 seek、续播定位、前后台切换、音频中断、surface 重建、离线播放、`205816` 内存回归。
- 选择策略时以弱网缓冲改善和内存上限共同决定；若 B/C/D 没有稳定收益，保留当前 `p.url`。不能只因 20 秒缓冲在弱网看起来更“稳”就全局启用。
- 开关关闭即退回原 `p.url` 路径；不涉及数据迁移。

涉及文件：`player/PlayerEngine.ets`、`service/Diag.ets`、`pages/DiagPage.ets`（仅展示/复制需要时）、测试合同。

---

### M4：条件评估项（M0-M3 数据触发，不默认排期）

| 项目 | 触发条件 | 先要做什么 | 默认决策 |
| --- | --- | --- | --- |
| `parseList` 迁 TaskPool | Time/ArkTS Callstack 显示解析明显占首屏关键路径，或解析单次长任务造成可感知丢帧；且 fetch/缓存优化后它仍占主要比例 | 评估纯字符串输入/纯数据输出、ArkTS 线程规则、TaskPool 并发上限、任务取消/代次、解析错误回退；先做影子计时再灰度切换 | 证据不足不做 |
| `BasicPrefetcher` / `IDataSourcePrefetching` | 手动可见区预取后，快速滑动仍明显丢帧或出现白块；且目标 API 在兼容范围内可用 | 核对 API 起始版本与运行时可降级方式；评估对现有 `LazyForEach` 数据源和复用池的改造量 | 手动队列已达标则不做 |
| RCP 预建连接 | Network 五阶段显示 DNS/TCP/TLS 占主要耗时、请求本身经常较快；且站点线路允许持久连接 | 评估当前 Network Kit `http` 到 RCP 的迁移范围、代理/线路/挑战/超时语义、API 版本兼容与回滚 | 不因“官方有预连接”直接迁移 |
| 在线 ABR | 10/20 秒缓冲仍无法控制弱网卡顿，且片源/播放器支持多码率 | 设计完整码率状态机、抖动/切换阈值和回退策略，感知测试联动 | 单独立项 |
| 冷启动导入/模块拆分 | Launch Profiler 显示初始化模块/import 是主要瓶颈，而非网络和首屏构建 | 按需导入、延迟非关键初始化；逐项验证包体和功能 | 不在本轮做全量重构 |

---

## 6. 工作顺序、依赖与估算

| 批次 | 交付物 | 依赖 | 粗略工作量（开发+验证） | 退出条件 |
| --- | --- | --- | --- | --- |
| M0 | 指标、诊断页摘要、Profiler 基线 | 无 | 1–2 人日 | 基线报告与冻结目标 |
| M1 | FeedCache/FeedRepository、EntryAbility 预取、FeedList 缓存优先 | M0 | 2–4 人日 | 双发为 0，缓存/弱网/切查询回归通过，首屏目标达成或明确未达成原因 |
| M2 | 下载级合并、可见区预取、cachedCount A/B | M0；可并行准备，但与 M1 改 `FeedList` 时需串行合并 | 2–3 人日 | 无重复下载，滚动/内存不退化，择优值落定 |
| M3 | 播放指标沿用、在线缓冲策略开关与 A/B | M0；与 M2 文件不相交，可并行实现 | 2–3 人日 | 推荐策略或明确保留现状，完整播放回归通过 |
| M4 | 仅达到触发条件的专项 | 对应前置数据 | 2–5 人日以上，另评 | 单独立项与验收，不阻塞 M0–M3 |

建议先发布/落地 M0+M1 的诊断与首屏收益，再单独验证 M2 和 M3。不要打包成一次“性能大改版”：否则一旦收益不成立或出现回归，很难归因，也不符合单变量实验的要求。

---

## 7. 风险、边界与回滚

| 风险 | 控制措施 |
| --- | --- |
| 提前预取加重站点挑战/限流，或启动期即出现 CloudFront 挑战 | 只提前一个首页请求；不增加并发、不预取分页/频道；复用现有挑战与超时逻辑；若 S1 的挑战次数/失败率上升，先关闭预取或延后到首帧后，不硬顶。 |
| 缓存展示旧内容、切频道串台、分页错位 | 缓存键带查询/解析版本/线路；旧查询可写自己的缓存但受代次隔离；后台刷新不改变阅读位置；刷新失败保留旧内容；分页必须等首屏确认。 |
| 系统签名 URL 过期或被持久化泄露 | Feed 缓存仅列出公开信息字段；排除 `/archives/`、视频、m3u8、签名 query、Cookie/token；诊断只用脱敏主机/扩展名。 |
| 预取造成重复下载、流量与功耗上升 | 先做下载级合并；队列并发 2、上限 12、前瞻 6；不提高图片内存/磁盘上限；快速滑动/页面退出取消；仅在 M0 证明有效后保留。 |
| 播放策略增加内存或触发状态机问题 | 只改在线源，10/20 秒候选，不超 20；单独回归暂停/seek/续播/前后台/音频中断/surface 重建；保留 `p.url` 回退开关；不把 `205816` 当普通样本。 |
| 诊断埋点本身导致卡顿 | 聚合统计驻留内存，环形事件只记关键路径；不在每帧/每图写盘或打印签名字符串；M0 比较埋点前后开销。 |
| 测量结论被 debug/release 或网络环境混淆 | release 看端到端，debug 看 Network/调用栈；固定设备、网络、样本和时段；报告中位数/P95、失败数与环境。 |
| API 兼容性 | 第一轮不依赖 `BasicPrefetcher`、RCP 预连接等新/可选能力；涉及 API 增强时必须先核对起始版本并提供降级路径。 |

### 明确不做 / 不再做

- 不重复实现 `LazyForEach`、`@Reusable`、`PostRow` 复用或 `ImageLoader` 的 36 张/64 MB + 128 MB 缓存底座。
- 不为“提升性能”全局增大 AVPlayer 缓冲区或提高图片缓存上限。
- 不缓存详情页、签名视频地址、m3u8；不把旧 HTML 缓存策略照搬到签名资源上。
- 不引入 WebView/Web 预加载/预渲染（当前页面结构不适用）。
- 不把 `FeedService.parseList` 先验迁到 TaskPool；不因官方文档提到 RCP 预连接就迁移网络栈。
- 不在首页预取中抓取第 2 页或整批频道；不通过增加并发抓取来对抗站点慢。
- 不在本轮做播放器码率自适应；没有完整 ABR 设计不调用 `setBitrate()`。
- 不把官方示例的白块 `1300 ms → 32.6 ms`、缓冲卡顿率或 `cachedCount` 丢帧率当作 MrdsApp 的预期收益。

---

## 8. 本轮交付与下一步

- 本文档是**计划稿**，没有改动生产代码，也没有提交、推送或发布 v1.8.11。
- 下一步按顺序执行：
  1. 先做 M0：补聚合指标和诊断页摘要，完成 release 基线 + debug Network/调用栈采样；
  2. 用真实基线冻结第 4.4 节门槛；
  3. 优先实现 M1（`FeedRepository` + 首屏缓存 + `EntryAbility` 预取 + 缓存优先展示）；
  4. 以 M1 的实测结果决定 M2/M3 的具体参数，再逐个 A/B。
- M0 完成后应留存原始测量记录，并在本文件追加“基线结果 / 改动 / 结果 / 是否保留”的对比，避免只留下“感觉变快”的结论。
