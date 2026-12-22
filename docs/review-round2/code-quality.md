# 第二轮代码审查：视频流 / 线路解析 / 离线队列 / 生命周期

- 审查对象：`E:\workspace\mrds`，HarmonyOS ArkTS 客户端 `MrdsApp`（API 26 / target 26.0.0 / compatible 23，`SiteConfig.APP_VERSION = 1.6.9`，HEAD 提交 `4a0b4a3`）
- 审查范围（最近 6 个功能提交 + 相关支撑模块）：`VideoTab.ets`、`VideoPlayer.ets`、`PlayerPage.ets`、`DomainResolver.ets`、`SiteConfig.ets`、`SiteService.ets`、`HttpClient.ets`、`OfflineService.ets`、`ImageLoader.ets`、`PlayerEngine.ets`、`HomeTab/NetImage/PostCard` 的被调用面、`tests/*`、`.github/workflows/ci.yml`、`README.md`、`CHANGELOG.md`、`docs/ratio-adaptation.md`
- 证据方式：逐文件实读（行号为当前工作区行号）；`node tests/*.mjs` 实跑；`devecocli check arkts` 实跑；对关键正则/判定用 Node 复现（只读，不落盘）
- 约束遵守：未修改 App 源码、tests、配置；本报告是唯一写入的文件

## 0. 审查基线、工作区状态与边界

**基线**：HEAD `4a0b4a3`，代码行号以 **2026-11-08 00:30 的工作区快照**为准（已计入当时已存在、且与本次功能交叉的未提交改动）。审查过程中工作区仍在被并行修改，见 §0.2；如无特别说明，本报告的结论针对 00:30 快照，并在受影响条目上标注并发改动带来的状态变化。

### 0.1 未纳入本轮审查的改动（另一会话的视觉改版）

`Theme.ets`、`HomeTab/SearchTab/MineTab/CategoryTab/PostCard/NetImage/FeedList`、`SymIcon.ets`、`DetailPage` 振动与图集背景、`module.json5` 的 `VIBRATE`、`version.json`/`app.json5` 1.6.9 版本号、`design/board.html`、`tools/make_board.mjs`。这些不是本轮审查对象，除非与本次功能交叉。唯一需要交叉审查的是：

| 文件 | 未提交改动 | 与本次功能的关系 |
| --- | --- | --- |
| `MrdsApp/entry/src/main/ets/pages/PlayerPage.ets:38` | `@State fitMode: number = 2` → `@StorageLink('playerFit')`（默认值在 00:25 一度改为 1，00:50 又改回 2，见 §0.3） | 画面适配从组件内状态变成全局 AppStorage 双向同步；与本轮 `VideoPlayer` 比例逻辑同屏出现，见 P2-15 |

`git diff -w` 确认 `PlayerPage.ets` 的语义改动**只有这一行**（其余 1618 行差异是 CRLF→LF 换行重写）。

### 0.2 审查期间发生的并发改动（00:20 / 00:25，未提交）

审查开始后，`VideoTab.ets`、`OfflineService.ets`、`DomainResolver.ets`、`DetailPage.ets` 被并行修改。逐条核对结果：

| 文件（mtime） | 并发改动 | 对本报告的影响 |
| --- | --- | --- |
| `VideoTab.ets`（00:25:59） | `prepare()` 新增 `this.paused = false`（`:80`）；`onSwiperChange()` 新增 `this.paused = false`（`:151`）；「全屏观看」按钮加条件 `this.aspect === 0 \|\| this.aspect > 1.05`（`:325`） | **原 P1-2 的「按钮状态反转」已消除** → 降级为 P2-2′（残余：`onPrepared` 仍不校验 `paused`）；**原 P2-3（`aspect` 死状态）已修复**；全文 VideoTab 行号按当前文件更新 |
| `OfflineService.ets`（00:25:59） | `count()` 改为排除 `queue.json`（`:293-301`） | **原 P2-16（条数多 1）已修复** |
| `DomainResolver.ets`（00:25:59） | 仅 CRLF→LF（`git diff --numstat` = 232/232，无语义变化） | 无影响 |
| `DetailPage.ets`（00:20:12） | 图集增加模糊背景（`:743-748`）、`topAvoid` 避让（`:785`） | 行号：`250-263`/`402-415`/`664-669` 为当前值；与结论无关 |

因此本报告仍以 00:30 快照为准；若上述并发改动被回退，P1-2 恢复为 P1、P2-3/P2-16 恢复为有效缺陷。

### 0.3 审查后（00:31–00:51）的并发修复（未提交，需验证）

报告初稿完成后，工作区继续被修改，且**正好落在本报告的高优先项**上。逐条核对（`git diff -w`）：

| 文件（mtime） | 改动 | 对应本报告 |
| --- | --- | --- |
| `SiteService.ets`（00:31:55） | `request()` 增加 `attempts` 计数与 `if (attempts > 10) break;` | P0-1 的「种子轮询无上限」被限流（≤10 条） |
| `VideoPlayer.ets`（00:31:55） | `setup()` 的 catch 里对已创建 engine 执行 `release()` 后再置空 | P2-7 的 `VideoPlayer` 一半已修；`PlayerPage` 同构问题仍在 |
| `HttpClient.ets`（00:44:26） | ① `HTTP 4xx/5xx` 立即 `throw`（不再重试）；② 快速失败改为 `err.code` ∈ {2300006,2300007,2300028,2300060,2300999} + 原英文子串；③ 注释说明 `maxRedirects=0` 实测会抛 2300047，故保留 5 跳由系统跟随 | **P0-1 主体已修；P1-8 已修；P1-7 的 `maxRedirects` 分支已由注释「定案」**（`isGateway` 白名单问题仍独立存在） |
| `PlayerPage.ets`（00:50:54） | ① `PORTRAIT/LANDSCAPE` → `USER_ROTATION_PORTRAIT/USER_ROTATION_LANDSCAPE`；② `fitMode` 默认值从 1 改回 2（仍为 `@StorageLink`） | P1-1 部分缓释（但仍未恢复 `AUTO_ROTATION`，见该条状态）；P2-15 的默认值口径再次变化 |

**结论（截至 00:55 工作区）**：P0 待办 0（P0-1 已修，需抓包/真机复验）；P1 待办 8（P1-8 已修；P1-7 缩小为 `isGateway` 白名单）；其余 P2 除 P2-3/P2-16 外均未动。以上修复均为**未提交**改动，`git status` 可见，不能视为已交付。

审查边界：不评价视觉改版的结论，只评价与播放/线路/离线/网络交叉的部分。

## 1. 结论摘要

| 等级 | HEAD 基线 | 当前工作区（00:55，含未提交修复） | 说明 |
| --- | --- | --- | --- |
| P0 | 1 | **0** | P0-1「非 2xx 不短路 + 全种子轮询」已在 00:31/00:44 的并发改动中修掉主体（4xx/5xx 立即抛、种子 ≤10），仍建议抓包复验 |
| P1 | 9 | **8** | P1-8（快速失败依赖英文串）已改为按 `err.code` 分类；P1-7 缩小为 `isGateway` 白名单问题；其余 7 条未动（P1-1 仅换用 `USER_ROTATION_*`，未恢复 `AUTO_ROTATION`） |
| P2 | 33 | **31** | P2-3、P2-16 已被并发改动修复；P2-7 的 `VideoPlayer` 一半已修、`PlayerPage` 一半仍在；P2-2′、P2-15 口径有变化（见各条） |

已实跑验证（本轮结论不靠猜测）：

```
$ node tests/parse.test.mjs && node tests/parser_rules.test.mjs && node tests/release.test.mjs
list parsing        ✓ 7 项
detail parsing      ✓ 4 项
route (3 lines)     ✓ 4 项
parser rules        ✓ 4 项
release consistency ✓ 8 项 + dist artifacts ✓ 3 项（含 version.json==app.json5、SHA256SUMS）
ALL PASS

$ cd MrdsApp && devecocli check arkts        # 首轮（00:30 快照）与复跑（00:55，含并发修复）
exit code 0（两次一致），无 error，仅 warning
其中与本次相关（首轮行号）：PlayerPage.ets:390/394（display 同步调用可能抛异常）、
ImageLoader.ets:284 / HttpClient.ets:279（INTERNET 权限提示，模块已声明）、
OfflineService.ets:367-369（改前；现为 374-376，openSync/writeSync/closeSync 可能抛异常）
```

注意：CI 的 `harmony-build` 任务并没有真正执行上面这条命令（见 P1-10），也就是说这些 warning/error 目前**不构成合并门禁**。

## 2. P0

### P0-1 非 2xx 不短路：单条坏链接 → 约百次请求，可触发站点风控（HEAD 基线；工作区已修）

> **状态（00:55）**：`HttpClient.ets:95-100` 已改为 4xx/5xx 立即抛、快速失败按 `err.code`；`SiteService.ets:106-112` 已加 `attempts > 10` 上限。HEAD 上仍是 P0，当前工作区降为「待复验」。下方为 HEAD 证据与修复要求，保留用于复验与回归。

**证据**

- `MrdsApp/entry/src/main/ets/net/HttpClient.ets:56`：`for (let hop = 0; hop < 6; hop++)` —— 重试与「跳转跳数」共用同一个 6 次预算。
- `HttpClient.ets:74-76`：`if (code < 200 || code >= 300) { throw new Error('HTTP ' + code); }` —— 4xx/5xx 被当成**可重试错误**抛出。
- `HttpClient.ets:89-101`：`catch` 里只有 `Internal error` / `imeout`（英文子串）才快速失败，其余错误 `await HttpClient.sleep(150 + hop * 220); ` 后 `continue`，即**同一 URL 最多 6 次**。
- `MrdsApp/entry/src/main/ets/service/SiteService.ets:106-142`：`request()` 对一个 path 依次尝试 `activeBase → routes → base → SEEDS(8) → generatedSeeds(8) → MIRRORS(8)`（`SEEDS` 与 `MIRRORS` 内容完全相同，见 SiteConfig 8-17 / 20-29，重复项被 `tried` 去重），**每条种子失败后继续下一条**，没有任何请求总量预算。
- `SiteService.ets:134`：每次失败都 `DomainResolver.reportFailure(seed)`，3 次即 60 秒冷却（`DomainResolver.ets:118-125`）。

**复现（静态可推演，可抓包验证）**

1. 打开一条已被站点删除的详情（`/archives/<id>/` 返回 404），且该路径没有 HttpCache 记录。
2. `HttpClient.once` 得到 404 → `fetchInternal:74` 抛 `HTTP 404` → 89-101 未被快速失败命中 → 睡眠后重试，直到 `hop=6`。
3. 6 次全失败后 `request()` 换下一条种子（约 17-21 条唯一种子：1 条 activeBase + ≤3 条动态线路 + 8 条 SEEDS + 8 条 generated）。
4. 结果：**单次页面打开 ≈ 6×种子上限 ≈ 100+ 次 HTTP 请求**，其间 `Diag.netFail` 每次都累加并每 5 次落盘（`Diag.ets:39-51,88-94`），首屏一直转圈。

**影响**

- 站点本身用「域名轮换 + 网关」做风控，这种放大式重试极易让客户端 IP 进入黑名单，之后连正常线路也打不开（**功能整体不可用**，而不是单条目失败）。
- 移动网络下耗电/耗流量明显；`VideoTab` 的预取还会把同类失败叠加（见 P2-1）。
- 真正需要「快速换线」的超时/TLS 重置场景反而不一定命中（P1-8）。

**修复建议**

1. `HttpClient.fetchInternal` 区分错误类别：`status >= 400 && status < 500`（除 408/429）**立即抛终态错误**，不重试；5xx 最多 1 次重试；`3xx` 只消耗跳数预算、不消耗重试预算（拆成 `redirectHops` 与 `retries` 两个计数器）。
2. 用 `BusinessError.code` 分类（2300028 超时、2300006 DNS、2300005 无网络、2300060/2300999 连接重置），不要匹配 `err.message` 文本。
3. `SiteService.request()` 增加**总预算**：例如 `maxSeeds = 4` + `maxTotalMs = 15000`（可用 `Date.now()` 截止），并对 `requireContent` 的「非内容页」单独计数（非内容页不重试、不计入网络失败）。
4. 404/410 直接返回一个可识别的「内容不存在」错误码给 UI（详情页显示「内容已删除」），不发散到换线。

**置信度**：高（逻辑链在代码内闭合；实际请求数可用抓包核对）。

## 3. P1

### P1-1 播放器退出无条件锁竖屏，破坏全局自动旋转（含平板）

> **状态（00:55）**：`PlayerPage.ets` 已把 `PORTRAIT/LANDSCAPE` 换成 `USER_ROTATION_PORTRAIT/USER_ROTATION_LANDSCAPE`（00:50:54），**仍未恢复进入前的 `AUTO_ROTATION`**。若 `USER_ROTATION_PORTRAIT` 的语义是「按用户旋转方向设为竖屏」而非「恢复自动旋转」，问题依旧；需真机确认后再决定是否关闭本条。

**证据**

- `MrdsApp/entry/src/main/ets/pages/PlayerPage.ets:114-118`：进入播放器时，横屏入口 `initialLandscape=true` 用 `LANDSCAPE`，否则用 `AUTO_ROTATION`。
- `PlayerPage.ets:100-102`：`aboutToDisappear` 里**无条件** `setPreferredOrientation(window.Orientation.PORTRAIT)`。
- `MrdsApp/entry/src/main/module.json5` 的 ability 未声明 `orientation`（默认跟随系统），`deviceTypes` 含 `tablet`。

**复现**

1. 任意页面进入播放器（非横屏入口）→ 播放器内可随设备旋转（`AUTO_ROTATION`）。
2. 返回上一页 → 窗口被永久设成 `PORTRAIT`；此后旋转设备，整个 App 不再旋转；平板上尤其明显。
3. 再从视频流「全屏观看」进入横屏 → 退出仍回 `PORTRAIT`，与 App 初始的自动旋转语义不一致。

**影响**：用户显式设置的系统旋转能力被 App 单方面关闭，直到进程重启；平板横屏使用场景被破坏。

**修复建议**：记录进入前的窗口方向策略（`win.getWindowProperties()` 或自己维护 `prevOrientation`），退出时恢复原值而不是写死 `PORTRAIT`；横屏入口退出时恢复 `AUTO_ROTATION`（若业务要求竖屏，则在 `Index` 级别统一声明，而不是播放器私改全局窗口）。

**置信度**：高。

> **P1-2（编号保留、已降级）**：原「`VideoPlayer` 挂载忽略 `paused` → 暂停后滑动出现按钮状态反转」在审查期间被 00:25 的并发改动缓解（`VideoTab.prepare():80` 与 `onSwiperChange():151` 重置 `paused=false`），降级为 **P2-2′**。若该并发改动被回退，本条恢复为 P1。

### P1-3 从视频流进入详情/内联播放不停播：双路音频 + 复用的 `XComponent` id

**证据**

- `MrdsApp/entry/src/main/ets/view/VideoTab.ets:180-194`：`openDetail()` 只做 `Nav.push('detail', params)`，**没有** `this.paused = true`（对比 `openLandscape()` 在 169 行有 `this.paused = true`）。
- `HdsNavigation` 为 Stack 模式（`pages/Index.ets:106-107`），push 后 `Index`/`VideoTab` 仍挂载，`VideoPlayer` 继续持有 AVPlayer。
- `MrdsApp/entry/src/main/ets/pages/DetailPage.ets:295-301`：详情页会再挂一个 `VideoPlayer`（`autoStart: Store.autoPlay()`），且 `VideoPlayer.ets:176` 两处都用**硬编码** `XComponent({ id: 'mrds_video', ... })`；播放器页用另一个 id（`PlayerPage.ets:474` `player_surface`）。

**复现**

1. 设置里打开「进入详情自动播放」。
2. 视频流播放中 → 点右侧「详情」。
3. 现象：视频流的音频**继续播放**；详情页内联播放器同时起播 → 两路声音；同一窗口内出现两个 `id='mrds_video'` 的 `XComponent`（`getXComponentSurfaceId()` 的归属依赖实现，存在串流/黑屏风险）。

**影响**：音画错位、双声道叠加耗电；`XComponent` 同 id 在部分版本会取到错误 surface（中等置信）。

**修复建议**：`openDetail()` 与 `openLandscape()` 同样先 `paused=true`（或给 `VideoPlayer` 暴露 `stop()`）；`XComponent` 的 `id` 改为实例级唯一（例如 `mrds_video_${this.instanceId}`，或改成不依赖 id 的 `XComponentController` 用法）；详情页挂载时若检测到底层视频页存在，先全局暂停（可在 `Nav.push` 封装里做统一「路由前暂停」钩子）。

**置信度**：音频叠加=高；同 id surface=中。

### P1-4 离线回退被 HttpCache 回退遮蔽：断网时「离线阅读」实际不可达

**证据**

- `MrdsApp/entry/src/main/ets/pages/DetailPage.ets:86-124`：只有 `SiteService.loadDetail()` **抛异常**才走 `OfflineService.load(this.itemId)`（`:108`）。
- `MrdsApp/entry/src/main/ets/net/HttpClient.ets:141-148`：网络失败且存在缓存时**返回缓存**（伪装成 200），不抛。
- `MrdsApp/entry/src/main/ets/service/HttpCache.ets:27,42`：`read()` 默认 `maxAgeMs = 24h`，即 24 小时内的详情页 HTML 会被当作可用内容返回。

**复现**

1. 收藏一条内容（离线图片已落盘）→ 24 小时内开飞行模式 → 从收藏进入详情。
2. `getPageCached('/archives/<id>/')` 命中缓存并返回 → `loadDetail` 成功 → `this.offline=false`。
3. 现象：**没有**「离线内容 · 视频不可播放」提示；正文 `src` 仍是网络地址，`ImageLoader.download` 全部失败，NetImage 显示「点击重试」；`offline/<id>/img/*` 里的图片从未被使用。
4. 只有缓存超过 24h 或被清理后，才会真正走 `OfflineService.load`。

**影响**：README 631 承诺的「断网回退离线内容」在主路径上不生效，用户看到的是满屏加载失败；离线缓存功能的价值被抵消。

**修复建议**：先判离线再判网络——例如 `DetailPage.load()` 先 `OfflineService.load(id)` 拿本地记录，再用 `SiteService.loadDetail` 后台刷新（成功则替换并更新缓存、失败则保留离线态）；或让 `Fetched` 增加 `fromCache: boolean`，详情页据此切到离线态并用 `file://` 图片。二者都要避免「缓存 HTML 成功但图片全失败」的半离线状态。

**置信度**：高。

### P1-5 「取消离线队列」不中断正在执行的任务：取消后仍继续下载并落盘

**证据**

- `MrdsApp/entry/src/main/ets/service/OfflineService.ets:94-103`：`cancel(id)` 只是 `queue.splice(i,1)`；`105-111`：`clearQueue()` 只是把数组置空。
- `OfflineService.ets:117-155`：`run()` 在 `await OfflineService.cacheJob(job)` 期间持有 `job` 对象引用，取消不会打断它。
- `OfflineService.ets:157-191`：`cacheJob` 继续逐张下载、写 `detail.json`/`meta.json`（`181-183`）。
- `OfflineService.ets:142-147`：完成后按 id 从队列移除——此时队列里已无该项，删除是空操作，**但文件已经写好了**。
- `MrdsApp/entry/src/main/ets/pages/SettingsPage.ets:332-338`：按钮文案「已取消 N 个缓存任务」。

**复现**

1. 收藏 3 条内容（每条约几十张图）→ 设置页看到「离线缓存中 x/y」。
2. 点「取消离线队列」→ toast 显示已取消。
3. 观察：网络/磁盘仍在跑；`offline/<id>/` 陆续出现；`AppStorage` 的 `offlineDone/offlineTotal` 在取消后归 0（`publish()` 找不到 running 项），但随后 `cacheJob` 结束又写一次 `persist()`。
4. 重新进入设置页，「离线缓存管理」里条数增加了——用户认为已取消的内容其实被缓存了。

**影响**：取消语义失效（用户无法阻止流量消耗）；队列与磁盘状态不一致；单条详情页「取消收藏」也受同样影响（`DetailPage.ets:411`）。

**修复建议**：引入取消令牌：`job.cancelRequested = true`，`cacheJob` 每张图片前检查；`cancel/clearQueue` 时对**运行中的 job** 打标记并（可选）`deleteDir(offline/<id>)` 清理半成品；`run()` 在 `await cacheJob` 返回后若发现 `job.cancelled`，跳过写盘/删除目录。另建议 `clearQueue` 保留「当前项」状态，让 UI 立即停止进度显示。

**置信度**：高。

### P1-6 离线详情再次收藏会写入坏记录（`file://` 源 + 空图片映射）

**证据**

- `MrdsApp/entry/src/main/ets/service/OfflineService.ets:256-283`：`load()` 返回的是**被就地改写**的 `detail`，`cover` 与 `blocks[].src` 已替换为 `file://` 本地路径。
- `MrdsApp/entry/src/main/ets/pages/DetailPage.ets:250-263`：`currentItem()` 直接用 `this.detail.cover`——离线态下就是 `file://`。
- `DetailPage.ets:402-415`：取消收藏时 `OfflineService.cancel + remove`；再收藏时 `OfflineService.enqueue(this.currentItem(), this.detail)`，`this.detail` 仍是离线版本。
- `OfflineService.ets:193-205`：`collectImages` 收集到 `file://` 路径；`ImageLoader.saveTo('file://...')`（`ImageLoader.ets:106-136`）先 `readDisk('file://...')`（哈希键不匹配）再 `download('file://...')`（`http.request` 必失败）→ 全部 `false`。
- `OfflineService.ets:181-183`：仍然写 `detail.json`（`images: []`，且 blocks 里是已删除的 `file://` 路径）与 `meta.json`。

**复现**

1. 收藏一条内容并等离线图片落盘 → 断网进入详情（`offline=true`）→ 取消收藏（目录被 `remove` 删除）。
2. 在同一页面再次收藏。
3. 现象：队列短暂出现后消失；`offline/<id>/detail.json` 已重写为「`file://` 源 + 空 images」；下次断网打开该条目：`has()` 为真 → 走离线分支 → 图片全部指向不存在文件 → 空白。

**影响**：离线记录被破坏且无法自愈（除非清空缓存重新收藏），用户丢失已缓存内容；收藏列表封面也可能变成失效的 `file://`。

**修复建议**：`OfflineService.enqueue` 入口做防御：若 `detail.cover`/`blocks[].src` 以 `file://` 开头，要么拒绝入队并返回明确原因，要么先把 src 反查回原始网络地址（`OfflineRecord.images` 里有 `src → file` 映射，可建立反向表）。`load()` 不要就地修改缓存对象，改为返回深拷贝；`DetailPage` 在 `remove` 后把 `this.offline` 复位并重新 `load()`。

**置信度**：高。

### P1-7 `activeBase` 仍可能被网关覆盖：`isGateway` 白名单与 `GATEWAYS` 自相矛盾

> **状态（00:55）**：`HttpClient.ets` 已加注释说明「`maxRedirects=0` 实测抛 2300047，故保留 5 跳由系统跟随」，本条的 `maxRedirects` 分支按「系统跟随」定案，**`isGateway` 白名单问题仍独立存在**（`www.mrds66.com`/`mrds.com` 同时在 GATEWAYS 与 isGateway 的 false 列表里）。修复范围缩小为：白名单一致性 + `activeBase` 过滤。

**证据**

- `MrdsApp/entry/src/main/ets/common/SiteConfig.ets:8-17`（MIRRORS）、`20-29`（SEEDS）、`32-40`（GATEWAYS）三张表都包含 `https://www.mrds66.com` 与 `https://mrds.com`。
- `MrdsApp/entry/src/main/ets/service/DomainResolver.ets:30-47`：`isGateway()` 对 `www.mrds66.com`、`mrds.com`、含 `ulnvathjr` 的 host **直接 `return false`**（注释写「这些是直接内容站，不是网关」）；其余再与 GATEWAYS/MIRRORS 比对。
- `MrdsApp/entry/src/main/ets/net/HttpClient.ets:181`：`maxRedirects: 5`；而同文件 32 行的注释与 65-73 行的手动 3xx 处理都假设「关闭自动重定向」。
- `MrdsApp/entry/src/main/ets/service/SiteService.ets:120-125`：成功后用 `HttpClient.originOf(r.url)` 写 `activeBase`，条件是 `!DomainResolver.isGateway(origin)`。

**推导**

- 若系统 `http` 按 `maxRedirects: 5` 自动跟随 301/302，则 `fetchInternal` 拿到的已经是终态 200，`current`（即 `Fetched.url`）仍是**请求时的种子**；于是 `r.url` = 网关地址。
- 对 `www.mrds66.com` / `mrds.com`：`isGateway()` 返回 false → `activeBase = https://www.mrds66.com`（网关）→ 之后每个请求都先吃一跳重定向，正是 1.6.4 想修掉的问题（`CHANGELOG.md` 1.6.4「activeBase 不再锁定官方网关/镜像」）。

**影响**：回到「每个请求多一跳」的状态；网关频繁轮换时更容易超时；与 CHANGELOG/README 的承诺不一致。若系统实际不自动跟随（按 `maxRedirects` 语义应当跟随），则 `HttpClient` 的手动 3xx 分支是死代码、`locationOf()` 永不命中——两种可能都说明这段设计需要统一。

**修复建议**：二选一，不要混用——(a) `maxRedirects: 0` + 保留手动跟随（需要 `resp.header.location` 与最终 URL 记账），(b) 依赖系统跟随并删除手动 3xx 分支，同时改从 `resp` 无法拿到终态 URL，就用「手动 1 跳」拿到新 origin。另把 `www.mrds66.com`/`mrds.com` 从 GATEWAYS 中移除，或在 `isGateway` 里不要特判它们；`ulnvathjr` 是「回家的路」发布站，也不该被当成内容站写进 `activeBase`。

**置信度**：矛盾本身=高；具体运行时表现取决于 `maxRedirects` 实际语义，建议抓包确认（中）。

### P1-8 「快速失败」依赖英文错误串：中文设备/离线/DNS 失败时完全不生效

> **状态（00:55）**：`HttpClient.ets:95-100` 已改为 `err.code ∈ {2300006,2300007,2300028,2300060,2300999}` 优先判定（保留英文子串兜底），本条**主体已修**。残余：`SiteService.ets:135-139` 的 `blocked` 计数仍用英文子串，`Diag` 的错误码分类也未覆盖 DNS；建议同步改这两处后关闭本条，并补一条离线启动的计时回归。

**证据**

- `HttpClient.ets:95-99`：`lastError.indexOf('Internal error') >= 0 || lastError.indexOf('imeout') >= 0`。
- `MrdsApp/entry/src/main/ets/service/SiteService.ets:135-139`：同样的子串判断决定是否 `blocked++` 并在 2 次后 `break`。
- `MrdsApp/entry/src/main/ets/service/Diag.ets:39-51`：只把 2300999/2300060/2300047 归为「连接被重置」、2300028 归为超时，**DNS 解析失败/无网络不在任何快速失败类别里**。
- `DomainResolver.ets:186-193`：网关探测用 `getText`（默认 10s connect / 18s read），7 个网关**串行**。
- `DomainResolver.ets:175-229`：`fetchRoutes()` 全部失败时返回 `routeList`（可能为空），不写 `resolvedAt`，也没有「本轮全失败」的短 TTL 负缓存（只有 `reportFailure` 3 次触发的 60s 冷却）。

**复现**

1. 首次安装 + 飞行模式启动（无任何 HttpCache）→ 打开首页。
2. `SiteService.request()` 先 `await DomainResolver.routes()`：`HOME_WAY` 5s 超时 → 7 个网关各走 `getText` → 再 17-21 条种子各重试。
3. 中文系统下 `err.message` 不是 `Internal error`/`imeout`（例如 DNS 失败为 `Couldn't resolve host name` 或本地化文案）→ 快速失败不触发，`blocked` 永不累加。
4. 现象：首屏可持续数分钟转圈（按 18s read × 6 次 × 20 条种子估算，最坏远超 5 分钟）；`devecocli`/日志只能看到 `http hop N fail ...`。

**影响**：弱网/离线/被墙时首屏体验极差；`README 621`「超时/TLS 重置最多重试 2 次后快速换线」与实现不符。

**修复建议**：按 `BusinessError.code` + 状态码分类，禁止匹配文案；为 `routes()` 增加「全失败短负缓存」（例如 30-60s 内直接返回空并让上层用种子），并给 `fetchRoutes` 整体加 deadline；网关探测改并发（≤3）且用 `fetchPageQuick`。

**置信度**：高。

### P1-9 `loadDetail` 用「请求前」的 base 绝对化图片：域名轮换后图片指向旧域

**证据**

- `MrdsApp/entry/src/main/ets/service/SiteService.ets:373-376`：
  ```ts
  static async loadDetail(url: string): Promise<PostDetail> {
    const base: string = SiteService.resolvedBase();   // 374 先取
    ...
    const html: string = await SiteService.request(SiteService.pathOf(url)); // 376 后请求
  ```
- `SiteService.ets:430, 462, 487` 用这个 `base` 做 `HtmlUtil.abs(base, src)`。
- `SiteService.ets:120-125`：`request()` 成功后**可能更新** `activeBase`（换域成功）。

**复现**：旧线路 A 失效、detail 请求经种子 B 成功 → `activeBase` 从 A 变为 B，但本次详情的所有图片/封面仍拼成 `https://A/...` → 图片 404（封面可能因 `og:image` 绝对地址而正常，正文图大面积失败）。

**影响**：换线成功后详情图仍然全挂，表现为「文字正常、图片空白」，与 P1-4 叠加时很难区分。

**修复建议**：把 `const base = SiteService.resolvedBase()` 移到 `await request(...)` 之后；或让 `request()` 返回 `{ html, base }`，避免调用方各自缓存。`parseList` 在请求后取 base（`SiteService.ets:279`）已经是对的，可对照统一。

**置信度**：高（执行顺序确定）。

### P1-10 CI 不给 ArkTS 任何门禁，新功能零自动化覆盖

**证据**

- `.github/workflows/ci.yml:21-33`：`harmony-build` 任务 `runs-on: [self-hosted, windows, harmonyos]`，脚本只打印一句提示，`devecocli check arkts` 与 `devecocli build` **被注释掉**。若没有该自建 runner，job 会一直 pending；有 runner 也不会检查任何东西。
- `scripts/ci.sh:15-21` 才会真正跑 `devecocli check arkts && devecocli build`，但依赖本机安装，没有接进 GitHub Actions。
- `tests/parse.test.mjs:100-115` 的线路测试只覆盖**旧的「3 条线路」中转页**（`tests/fixtures/route.html`），没有覆盖本轮新增的：`canonical` 直链探测（`DomainResolver.probeLinks`）、「回家的路」页面、`HttpClient` 重定向/超时/缓存回退、`OfflineService` 队列、`VideoTab` 分页竞态。
- `tests/fixtures/` 只有 5 份快照：`home/category/search/detail/route`（见 `ls tests/fixtures`）。

**影响**：本轮 P0/P1 中的绝大多数（重试放大、缓存回退、暂停语义）都无法被现有 CI 发现；类型错误/编译错误要到打包时才发现。

**修复建议**：把 `devecocli check arkts` 变成合并门禁（自建 runner 或本地 pre-push）；为纯逻辑模块（`HttpClient.fetchInternal` 的重试/跳转决策、`DomainResolver.probeLinks`、`OfflineService` 队列状态机）抽出可在 Node 下测的纯函数镜像测试，至少覆盖：404 不重试、3xx 只吃跳数、`paused` 挂载、取消令牌、`file://` 入队防御。新增 fixtures：canonical 网关页、「回家的路」页、404 详情页。

**置信度**：高。

## 4. P2

> 编号 P2-1…P2-18。每条给证据、影响、建议，不再展开完整复现步骤。

### 视频流 Tab

**P2-1 预取与预取/加载之间没有去重，同一详情会被并发抓 2-3 次**
- 证据：`VideoTab.ets:100-101`（prepare 后 `prefetch(index+1)/(index+2)`）、`110-115`（`prefetch` 只丢结果不考虑在途）、`72-108`（`prepare` 再 `loadDetail` 同一 URL）；`SiteService.request`（`SiteService.ets:83-144`）与 `HttpCache` 均无 inflight 表；`HttpCache.ets:112-149` 命中缓存且有校验器时仍发条件 GET。
- 影响：滑动时重复请求、放大 P0-1 的请求量；弱网下预取反而挤占当前页带宽。
- 建议：在 `SiteService` 增加 `inflight: Map<path, Promise<string>>`（`DomainResolver` 已有同款写法可抄：`DomainResolver.ets:76-86`），或在 `VideoTab` 里维护 `prefetched: Set<string>`。

**P2-2 `loadMore` 没有 token/seq 保护，刷新会把旧分页结果并进新列表**
- 证据：`VideoTab.ets:41-49`（reload 重置 `page=0`、`seq++`）vs `117-144`（`loadMore` 不校验 token，`this.page++` 与 `merged` 都基于旧状态）。
- 影响：刷新/重试与翻页并发时，`page` 前进错位、`hasMore` 被旧响应覆盖，可能出现「少一页」或重复请求同一页（id 去重能挡住重复卡片，但挡不住跳页）。
- 建议：`loadMore` 进入时记 `token = this.seq`，`await` 后 `if (token !== this.seq) return;`。

**P2-2′（原 P1-2，已降级）`VideoPlayer` 的 `onPrepared` 仍不校验 `paused`**
- 证据：`VideoPlayer.ets:87-93` `if ((this.autoStart || this.wantPlay) && engineRef !== null) engineRef.play();`；`VideoPlayer.ets:47-55` 的 `onPausedFlag` 只在 `playing=true` 时生效。当前 `VideoTab` 在 `prepare():80` / `onSwiperChange():151` 重置 `paused=false`，所以「暂停后滑动 → 按钮反转」的路径已被消除。
- 残余风险：任何以 `paused=true` 挂载、且 `autoStart=true` 的调用方仍会先出声再等父层事件（例如未来把播放器复用到其它页面、或父层在挂载瞬间就传 `paused=true` 的场景）。`onPrepared` 一次判定 `autoStart && !paused` 即可根治，成本 1 行。
- 置信度：高（逻辑确定，触发场景目前较窄）。

**P2-3（已被并发改动修复）`aspect` 曾是死状态**
- 现状：`VideoTab.ets:325` 已用 `this.aspect === 0 || this.aspect > 1.05` 控制「全屏观看」按钮，`aspect` 不再是死状态；`VideoPlayer.ets:80-86` 的 `onRatio(w/h)` 口径与之一致（横屏视频才显示全屏入口）。
- 保留说明：HEAD 版本（`4a0b4a3`）尚无该判断，因此本项只作为「已修复」登记，不再计为待办。

**P2-4 冷启动即预取视频流首条 + 下两条详情，且不区分是否激活**
- 证据：`VideoTab.ets:37-39`（`aboutToAppear` 无条件 `reload`）、`Index.ets:67-70`（`TabContent` 里 `VideoTab` 在首屏就构建，默认 `currentIndex=0`）；`SiteService.loadHome` 与 `HomeTab` 共用同一缓存（`HttpCache` path key）。
- 影响：冷启动瞬间多出 1 次首页 + 3 次详情请求，与首屏内容竞争带宽；对 P0-1 的重试放大更敏感。
- 建议：`if (this.active) reload()`，并在 `active` 变 true 时惰性加载（`@Watch('active')`）。

**P2-5 视频流封面绕过「封面隐私模糊」**
- 证据：`VideoTab.ets:231` `NetImage({ src: item.cover, cover: true, targetWidth: 480 })` 未传 `privateBlur`；`NetImage.ets:13,136,170` 依赖该参数；`PostCard.ets:34,151` 都传了 `privateBlur: true`。
- 影响：用户在设置里开启模糊后，首页/搜索被模糊，视频流全屏封面却是清晰的——隐私开关在最大的展示面上失效。
- 建议：补 `privateBlur: true`（`VideoPlayer` 的 poster 同理，`VideoPlayer.ets:186`）。

**P2-6 `moveBy` 依赖 `onChange` 回写且无边界钳制**
- 证据：`VideoTab.ets:158-163`（target 用 `this.index`，只有 `onChange` 才更新 `index`）；`244-246`（onChange）。
- 影响：连点两次时第二次仍以旧 `index` 计算，第二次点击被吞；`changeIndex` 动画期间的行为依赖 Swiper 实现。
- 建议：本地维护 `pendingIndex` 或直接 `this.index = target` 后再 `changeIndex`（onChange 里保留一致性校验）。

### 播放器

**P2-7 `setup()` 失败路径不释放已创建的 engine（`VideoPlayer` 与 `PlayerPage` 同病）**
- 状态（00:55）：`VideoPlayer.ets:134-143` 已补 `failedEngine.release()`；**`PlayerPage.ets:215-219` 仍是 `this.engine = null` 了事**，本条只保留 `PlayerPage` 一半。
- 证据：`VideoPlayer.ets:123-138`（HEAD）、`PlayerPage.ets:205-219` 同构。
- 影响：若 `load()` 在 `p.url = url`（`PlayerEngine.ets:98`）抛异常，`AVPlayer` 已创建且绑定了 surface，但引用丢失 → 原生播放器/surface 泄漏，反复失败会累积。
- 建议：catch 里 `await engine.release()` 后再置空；`PlayerEngine.load` 内部对 `p.url` 赋值加 try 并在失败时 `p.release()`。

**P2-8 缓冲事件会清空错误文案**
- 证据：`VideoPlayer.ets:113-115` `onBuffering: (active) => { this.failed = ''; }`。
- 影响：播放失败后只要来一次 buffering 事件，错误面板消失，用户看不到原因且没有重试入口。
- 建议：只在 `active === false` 且 `!failed` 时清理；错误态需要显式重试按钮。

**P2-9 视频流内播放失败没有重试入口**
- 证据：`VideoPlayer.ets:197-211`（失败面板无 `onClick`）；`VideoTab.ets:224`（`HitTestMode.None` 让整个播放器不接触摸）。
- 影响：HLS `auth_key` 过期/瞬时 403 时只能靠上下滑重建组件，错误文案 `'视频暂时无法播放'` 不提示下一步。
- 建议：失败时在 `VideoTab` 叠加层提供「重试」按钮（重新 `prepare(index)`，必要时强制刷新详情页缓存）。

**P2-10 `VideoPlayer` 根节点 `aspectRatio` 与 feed「全屏」预期不一致**
- 证据：`VideoPlayer.ets:282` `.aspectRatio(this.boxRatio)`；`VideoTab.ets:210-224` 外层 `Stack` 为 `100%×100%` 居中。
- 影响：竖屏视频在长屏手机上上下留黑边、横屏视频上下大片留黑，与「仿抖音全屏」的观感不符（是否算 bug 取决于产品预期）。
- 建议：feed 场景传入 `fill: true` 之类的模式，用 `VIDEO_SCALE_TYPE_FIT_CROP` 铺满；详情页保持 FIT。需要真机确认后再改，不要盲调。

**P2-11 多视频切换时 `onUrlChanged` 的 teardown/setup 可重叠**
- 证据：`VideoPlayer.ets:34-45`（`teardown().then(() => this.setup())`，无 generation token）；`DetailPage.ets:322-335`（点「视频 2」只改 `activeVideo`）。
- 影响：快速连点两段视频时可能两次 `setup` 并发，`if (this.engine !== null)` 只能挡住一部分；最坏情况两个 AVPlayer 争同一 surface。
- 建议：加 `private gen = 0`，`onUrlChanged` 里 `const g = ++this.gen`，`teardown` 后若 `g !== this.gen` 直接放弃。

### 播放器页

**P2-12 控制条 `HitTestMode.Transparent` 让「点控件」同时触发「切控制条」**
- 证据：`PlayerPage.ets:548-568`（上下控制条均 `.hitTestBehavior(HitTestMode.Transparent)`）与 `483-505`（手势层 `Row().onClick(toggleCtrl)`）。
- 影响：点返回/倍速/画面/进度条时，控制条同时被判定为一次空白点击而隐藏，操作后界面闪一下。
- 建议：控制条用 `HitTestMode.Block`（默认）即可；需要「点空白处收起」时，只把背景区域做成独立透明层。

**P2-13 手势回调里同步取屏幕尺寸**
- 证据：`PlayerPage.ets:389-395`（`display.getDefaultDisplaySync()`），在 `410-449` 的 `onPanUpdate` 内被调用 3 次；`devecocli check arkts` 对 390/394 报 "Function may throw exceptions"。
- 影响：每个 move 事件一次系统调用，低端机掉帧；异常未捕获会中断手势。
- 建议：`aboutToAppear` 里算一次缓存成字段，横竖屏切换时（`toggleOrientation`）刷新。

**P2-14 每 10 秒 `preferences.flush()` + `resume_<id>` 键无限增长**
- 证据：`PlayerPage.ets:167-173`（`ms - lastSaved > 10000` → `Store.saveResume`）；`Store.ets:246-252`（每次 `put + flush`）。
- 影响：长视频播放期间频繁落盘；每看一条新内容就多一个键，永不清理（`Store.ets:239-244` 只读不删）。
- 建议：改为 `onPause/onBackground/aboutToDisappear` 落盘（已有 `persistPosition`），播放中最多 60s 一次；`resume_` 键按条数上限（如最近 50 条）淘汰，或并入单一 JSON 记录。

**P2-15 `playerFit` 的交叉风险（另一会话改动，仅提示）**
- 证据：`PlayerPage.ets:38` `@StorageLink('playerFit')`（00:50 后默认值回到 2）；全仓库仅此一处引用（`grep -rn "playerFit"` 结果 1 条）；仓库无 `PersistentStorage`（`grep -rn "PersistentStorage|persistProp"` 无结果）；`docs/ratio-adaptation.md:16` 写「默认 1……用户切换后记忆」——默认值与「记忆」两处都与当前代码不符。
- 影响：(a) 只在内存生效，杀进程后回到默认 2，「记忆」不成立；(b) 若另一处再加 `@StorageLink('playerFit')`，两处默认值不同会互相覆盖，且难以定位；(c) 文档写的默认值 1 会让实现方误判首帧裁切行为。
- 建议：文档改为「本次会话内记忆」；若要真持久化，用 `PersistentStorage.persistProp('playerFit', 1)` 并保证全仓库唯一声明。

### 离线队列

**P2-16（已被并发改动修复）`count()` 曾把 `queue.json` 算成一条缓存**
- 现状：`OfflineService.ets:293-301` 已改为遍历并跳过 `queue.json`（`git diff -w` 可见），与 `clear():309-324` 口径一致，本条不再计为待办。
- HEAD 版本（`4a0b4a3`）仍是 `fs.listFileSync(dir).length`，若该并发改动被回退则本条恢复。

**P2-17 队列持久化非原子 + 同步写 + 携带完整 detail**
- 证据：`OfflineService.ets:230-235` 先 `unlinkSync(queue.json)` 再 `renameSync(tmp)`（中间崩溃即丢队列）；`373-377` 同步 `openSync/writeSync/closeSync`（`devecocli` 374-376 报警）；`181-183`/`229-238` 每次写整个 `detail`（最多 120 个 block）。
- 影响：队列文件可能丢失（用户收藏的离线任务不续跑）；每 3 张图一次同步全量序列化，主线程抖动。
- 建议：直接 `renameSync(tmp, queue.json)`（POSIX 覆盖语义，`HttpCache.ets:63-88` 就是先写 tmp 再 rename 且不 unlink，可对齐）；队列只存 `{id, url, title, cover, total, status, done}`，detail 单独存到 `offline/<id>/pending.json`；写盘前 `setTimeout(0)` 或拆分到小文件。

**P2-18 单张图片最坏 90 秒，队列长尾不可控**
- 证据：`ImageLoader.ets:258-300`（3 次重试 × connect 10s + read 20s，失败无类别判断）；`OfflineService.ets:169-180` 串行等待每张。
- 影响：一条坏图就能让整条详情卡住 1.5 分钟，队列后面的任务长时间不开始；结合 P1-5 无法取消。
- 建议：离线场景单图 1 次重试 + 8s 总超时；失败即跳过并记录 `failed` 数量，结尾给用户「N 张未缓存」的提示；不要因为单图失败丢弃整条记录。

## 5. 其它（网络/解析/存储/文档）

**P2-19 `HttpClient.gatewayTarget` 只认双引号 href 且 >4000 字节直接放弃**
- 证据：`HttpClient.ets:219-228`。实测（Node 复现）：`href='https://a.example/x'`（单引号）返回空；5000 字节页面即使含 `加载中` 也返回空。
- 影响：网关页模板一变（单引号 / 体积变大）就识别失败，落回 P0-1 的重试风暴。
- 建议：同时匹配单/双引号与 `location.replace('...')`；页面上限放宽到 20KB 并先做 `content-length` 判断。

**P2-20 `probeLinks` 只认含 `mrds`/`ulnvathjr` 的 host，与 README「支持 canonical」不符**
- 证据：`DomainResolver.ets:139-149`（过滤条件 + `origins.length < 3`）；README 620 写「解析器已同时支持 3 条线路与 canonical 链接」。
- 实测（Node 复现）：`["https://www.mrds66.com/","https://actual.coeeyore.cc/","https://anxiety.ulnvathjr.cc/ybml.html","https://mrdsy9.com/"]` 只保留 3 个含关键字的，`actual.coeeyore.cc` 被丢弃。
- 影响：新版网关直接给 canonical 内容域时，`home-way` 分支拿不到可用内容域，只能退回旧网关循环（更慢）。
- 建议：不要按 host 关键字过滤，改为「收集页面全部 https 链接 → 去重 → 并发 `probeContent` 前 3 个」，并用 `isGateway` 排除网关；或从 `<link rel="canonical">` 精确提取。

**P2-21 `reportFailure` 把「内容不存在」当网络失败，3 次即触发线路冷却**
- 证据：`SiteService.ets:128-140`（任何异常都 `reportFailure`）；`DomainResolver.ets:118-125`（3 次 → 60s 冷却）。
- 影响：连续打开 3 条已删除内容（404）就会把域名解析器打进冷却，换线自愈延后 60 秒。
- 建议：只有网络类错误（超时/连接重置/DNS）计数；HTTP 4xx 单独统计，不参与冷却。

**P2-22 `DomainResolver` 候选串行探测**
- 证据：`DomainResolver.ets:217-222`（3 个候选 `await` 串行，每个 `probeContent` 5s/7s）。
- 影响：最坏多等 21 秒才拿到第一条可用线路。
- 建议：`Promise.all` 三个候选（`probeLinks` 已经是并发写法，可复用）。

**P2-23 `SEEDS` 与 `MIRRORS` 内容完全相同，`SiteService` 里重复遍历**
- 证据：`SiteConfig.ets:8-17` vs `20-29` 逐项相同；`SiteService.ets:92-102` 两轮都 push。
- 影响：种子表维护两份，改动其一即漂移；去重后实际种子数不变，纯冗余。
- 建议：`SEEDS` 引用 `MIRRORS`（或反之），本轮不改顺序（见「不建议改」）。

**P2-24 `SiteService` 的 `listRules` 重复获取 + `checkContentHost` 死代码**
- 证据：`SiteService.ets:280` 取一次 `listRules`，`300` 在循环内又取一次并遮蔽前一个；`191-201` 的 `checkContentHost` 全仓库无调用（`grep -rn checkContentHost` 仅定义处）。
- 影响：每张卡片多做一次配置读取；死代码误导后续维护（与 `DomainResolver.probeContent` 逻辑重复）。
- 建议：删掉 280 行的外层变量与 `checkContentHost`；`ParserConfig.get()` 提到循环外。

**P2-25 `hasMore` 依赖 `html.indexOf(nextPath)`，站点分页 URL 变形即断流**
- 证据：`SiteService.ets:218-219, 366`；`VideoTab.ets:122-124` 直接依赖 `hasMore` 决定是否继续翻页。
- 影响：站点把 `<a class="next">` 改成绝对地址/参数式分页时，`hasMore=false`，视频流只加载第一页（20 条左右）后不再增长，且没有任何提示。
- 建议：`hasMore` 优先用 `class="next"` 链接（搜索分支已这么做，`SiteService.ets:245-248`），无链接时再看 `nextPath`；为「已有 next 链接但 parse 到 0 条」加诊断。

**P2-26 `ImageLoader` 内存缓存 key 忽略 `targetWidth`**
- 证据：`ImageLoader.ets:62-78`（inflight/mem 都以 `url` 为 key）vs `233-243`（`decode` 用 `targetWidth` 算 `desiredSize`，但 `putMem(url, pm)` 仍只按 url 存）。
- 影响：同一封面先以 480 宽（视频流）解码，再以 900 宽（播放器 poster）请求时直接拿到 480 的位图 → 海报发虚；先大后小则浪费内存。
- 建议：mem key 用 `url + '@' + targetWidth`（或分档位 480/720/1080），磁盘缓存仍按 url 存原始字节（现状正确）。

**P2-27 图片下载的 Referer 用 `Store.baseUrl()` 而非当前实际站点**
- 证据：`ImageLoader.ets:264` `'Referer': Store.baseUrl() + '/'`；`SiteService.activeBase` 是解析出的真实内容域（`SiteService.ets:67,75-77`）。
- 影响：用户配置的 base 已失效/是网关时，图床的防盗链校验可能 403，正文图全挂；离线队列续跑发生在 `Store.init` 之前（`EntryAbility.ets:63-71`，`Store.init` 未 await）时也会用默认 base。
- 建议：改用 `SiteService.resolvedBase()`（注意循环依赖：`ImageLoader` 已被 `OfflineService` 依赖，`SiteService` 不依赖 `ImageLoader`，直接 import 安全）；或由 `SiteService` 在更新 `activeBase` 时写 `AppStorage('activeBase')` 供图片层读取。

**P2-28 `HttpCache` 超 80MB 全量清空 + body/meta 重命名顺序**
- 证据：`HttpCache.ets:91-93`（超限直接 `clear()`）、`89-90`（先 rename body 再 rename meta）。
- 影响：清空会连带删掉仍新鲜的页面（离线回退依赖它）；两次 rename 之间崩溃会留下「新 body + 旧 meta」的错配（校验器与内容不一致）。
- 建议：按 LRU/最旧优先删到 80MB×0.8；先写 meta 后写 body 或使用同一临时目录整体替换；`clear()` 至少保留 24h 内条目。

**P2-29 远端 `parser.json` 没有签名/单调版本校验，正则只限长度**
- 证据：`ParserConfig.ets:115-136`（依次尝试 3 个 URL，成功即应用并落盘）、`139-160`（校验结构）、`187-205`（只校验长度 ≤500 且能编译）。
- 影响：(a) 供应链：仓库或镜像被篡改即可下发任意解析规则（可构造灾难性回溯正则让 UI 卡死，例如 `(a+)+$` 对长文本）；(b) 旧版本规则可能覆盖新版本（jsDelivr/ghproxy 缓存）。
- 建议：要求 `version` 严格大于当前值才应用；对正则做「回溯风险」白名单/黑名单（拒绝嵌套量词）；有条件时对 `parser.json` 做 ed25519 签名校验（公钥内置），至少加 SHA256 白名单。

**P2-30 版本/文档漂移**
- `README.md:3`：「官方入口 `https://mrdsv4.com`」——代码默认是 `https://www.mrds66.com`（`SiteConfig.ets:7`）。
- `README.md:350`：「断言 16 项」——实跑为 7（列表）+4（详情）+4（线路）=**15** 项。
- `README.md:620`：canonical 支持被高估（见 P2-20）。
- `README.md:631/633`：离线回退与「可取消队列」均与实现不符（P1-4/P1-5）。
- `CHANGELOG.md:1-24` 已写 `[1.6.9]`，而 HEAD 的 `AppScope/app.json5` 仍是 `1000019 / 1.6.8`（工作区未提交的版本号提升会修掉，但提交态是漂移的）。
- `docs/ratio-adaptation.md:16`：`playerFit`「记忆」实为内存态（P2-15）。
- 建议：把「文档承诺」纳入 `tests/release.test.mjs` 的断言范围（例如 README 中的版本/入口与 `SiteConfig` 对齐），减少人工漂移。

**P2-31 死代码清单（本轮确认无调用）**
- `DomainResolver.inCooldown()`（`DomainResolver.ets:127-129`）
- `OfflineService.has()`（`OfflineService.ets:285-291`）、`OfflineService.cache()`（`89-92`）
- `ImageLoader.preload()`（`ImageLoader.ets:81-103`）、`ImageLoader.releaseAll()`（`355-366`）
- `SiteService.checkContentHost()`（`SiteService.ets:191-201`）
- 影响：`releaseAll()` 无人调用意味着离开详情页后位图只能靠 LRU 淘汰（`trim()` 还刻意不 release，`ImageLoader.ets:337-352`），内存峰值依赖 GC；死代码也增加阅读成本。
- 建议：删除或接线（`releaseAll` 可在 `Index` 切 Tab 或低内存回调里调用；注意会清空可见图，需先确认）。

**P2-32 `NetImage.apply()` 内 `getImageInfoSync()` 未捕获**
- 证据：`NetImage.ets:99-108`（`pm.getImageInfoSync()`，`devecocli` 对 `NetImage.ets:102` 报 "Function may throw exceptions"）。
- 影响：异常会从 `load()` 的 async 链冒出成未处理拒绝，图片停在上一次状态。
- 建议：包 try/catch，失败时用默认 ratio。

## 6. Top 5 优先修复（按「收益/成本」排序）

| # | 项 | 改动量 | 理由 |
| --- | --- | --- | --- |
| 1 | **复验 P0-1 修复**（4xx/5xx 立即抛 + 种子 ≤10） | 验证为主（抓包/离线启动计时） | 修复已在工作区，但未提交、无测试；必须确认「单条 404 ≤ 10 次请求、离线首屏不再数分钟」 |
| 2 | **P1-3** `openDetail` 先暂停 + `XComponent` id 唯一化 | 小（3-5 行） | 消除双路音频；顺带解决详情内联与 feed 同时持有 surface 的隐患 |
| 3 | **P1-5** 队列取消令牌（`cancel/clearQueue` 真正中断 + 清理半成品） | 中（OfflineService 状态机 + 20 行） | 用户可见的「取消无效/流量白烧」，且修好后才敢谈离线体验 |
| 4 | **P1-4** 离线优先/缓存来源标记（先 `OfflineService.load` 再后台刷新） | 中（DetailPage 加载顺序 + `Fetched.fromCache`） | 离线收藏是 1.6.9 的主打功能之一，当前主路径不可达 |
| 5 | **P1-1** 退出播放器恢复进入前的方向策略（勿写死 `PORTRAIT`/`USER_ROTATION_PORTRAIT`） | 小（5 行，需真机确认） | 一次改动修掉「看完视频后全 App 不再旋转」，平板体验硬伤 |

紧随其后：P1-9（base 取值顺序）、P1-7（`isGateway` 白名单）、P1-6（离线记录防御）、P1-10（CI 门禁）；P2 里优先做 P2-2′（`onPrepared` 判 `paused`，1 行）、P2-2（`loadMore` token）、P2-7 的 `PlayerPage` 一半。

## 7. 明确不建议改（本轮及近期）

1. **不要为了「复用播放器」把 `VideoTab` 改成单实例 AVPlayer 循环换源**：当前「只给当前页建播放器 + 每页重建」虽然切页有 1 次重建成本，但内存/解码最稳；改成复用需要处理 `setURL` 状态机、surface 复用与解码器释放，风险远大于收益。
2. **不要在 `VideoTab` 里给 `VideoPlayer` 恢复触摸控制条**（`HitTestMode.None` 保留）：纵向 Swiper 与播放器手势会互相抢；暂停/进度已经在左侧按钮、详情页、全屏页覆盖。
3. **不要引第三方 HTML/DOM 解析库**：现状是正则 + 状态机，包体与 ArkTS 兼容性都受控；站点结构变化靠 `parser.json` 远程规则修复，这个方向是对的。
4. **不要移除 `HttpClient` 的 `addressFamily: ONLY_V4`**（`HttpClient.ets:183`）：这是为 CloudFront IPv6 TLS 重置留的规避，改动需要先有真机对照数据。
5. **不要改 `HttpCache` 的「以 path 为 key」**（`HttpCache.ets:112-149`）：跨域名轮换复用同一份内容是这个设计的关键，换成 origin+path 会让换域即全失效。
6. **不要把 `OfflineService` 改成并发多 worker**：串行是有意的（避免同时几十张图 + 风控）；要提速应做「单图超时 + 跳过失败」而不是并发。
7. **不要在 `ImageLoader.trim()` 里 release PixelMap**（`ImageLoader.ets:337-352`）：注释已说明可见组件仍持有引用，强释放会白屏；要省内存应在页面级统一 `releaseAll()` 或换 `PixelMap` 引用计数方案（需真机验证）。
8. **不要顺手改 `SiteConfig.SEEDS`/`MIRRORS` 的重复与顺序**：两者被 `tests/release.test.mjs`、`SiteHealth`、`SiteService` 多处依赖，本轮只登记冗余（P2-23），等下个版本一起收。
9. **不要在没有真机对比数据前调 `VideoPlayer` 的 `aspectRatio`/`boxRatio` 策略**（P2-10）：feed 是否 letterbox 属于产品取舍，盲改会把详情页比例一起带偏（`docs/ratio-adaptation.md` 记录过一轮返工）。
10. **不要立刻给 `parser.json` 上强签名校验**：现阶段没有密钥分发体系，强校验会让「远程修复」在签名缺失时整条回退链失效；先做版本单调 + 正则回溯黑名单（P2-29）。
11. **不要把 `PlayerPage` 的手势/倍速/亮度音量整套推倒重写**：`onPanUpdate` 的同步 display 调用是局部问题（P2-13），缓存尺寸即可，不建议重构手势状态机。
12. **不要改动本轮未触及的视觉/主题文件**（`Theme.ets`、`SymIcon.ets`、`HomeTab/SearchTab/MineTab` 等）：属于另一会话在途改动，交叉修改会制造冲突（仅 P2-15 的 `playerFit` 需要与该会话对齐口径）。

## 8. 建议的验证补丁（供实现方自测，不写入 App）

1. 404 短路：Mock `HttpClient.once` 返回 404，断言 `request` 只发 1 次/种子且 4 种子内失败（当前为 6 次/种子）。
2. 暂停语义（P2-2′）：单测 `VideoPlayer` 的纯逻辑（把 `onPrepared` 的判定抽成 `shouldAutoPlay(autoStart, paused, wantPlay)`）。
3. 离线优先：`DetailPage.load()` 在 `OfflineService.has(id)` 时先渲染离线详情，再后台刷新（真机飞行模式验证不再出现满屏「点击重试」）。
4. 取消：`enqueue` 后立刻 `cancel`，断言 500ms 内不再增长 `offlineDone`，且 `offline/<id>` 被清理。
5. `file://` 防御：`enqueue(item, offlineDetail)` 返回 false（当前会写入坏记录）。
6. 方向恢复：进入播放器前后读取 `window.getWindowProperties().orientation`（或 `setPreferredOrientation` 调用序列），断言退出后与进入前一致。

---

**审查者**：code-audit2（Team code reviewer, round 2）
**日期**：2026-11-08
**只读声明**：本轮未修改 `MrdsApp/entry/src`、`tests/`、任何配置与 CI 文件；`git status` 中的其它改动均非本会话产生。
