# 第三轮代码审查：视频流 / 线路远程配置 / 离线队列 / 发布回归

- 审查对象：`E:\workspace\mrds`，HarmonyOS ArkTS 客户端 `MrdsApp`（API 26 / target 26.0.0 / compatible 6.1.0(23) / deviceTypes `phone,tablet`）
- 版本基线：**工作区是 1.6.10（versionCode 1000021）**，不是任务描述里的 1.6.9。`MrdsApp/AppScope/app.json5`、`SiteConfig.APP_VERSION`、`version.json` 三处已是 1.6.10，但**这三处改动都还没提交**（`git status` 显示 `M`），`CHANGELOG.md` 顶部仍是 `[1.6.9]`，`dist/` 里同时躺着两份都自称 1.6.10 的 HAP（见 P1-7）。
- 代码基线：HEAD `b579ee7`（`feat(p1): remote route config, orientation, line labels, routes tests`）+ 工作区未提交改动。**行号一律按 2026-11-10 22:30 的工作区现状**。
- 证据方式：逐文件实读（38 个 `.ets` 全量过、重点文件逐行读）、`node tests/*.mjs` 实跑、`cd MrdsApp && devecocli check arkts` 实跑、对关键判定用 Node 复现（`node -e`，不落盘）、HAP 内部 `module.json`/`pack.info` 解包核对、`dist` 实际 SHA-256 复算。
- 约束遵守：未改 App 源码、`tests/`、配置与 CI；本报告是本次唯一写入的文件。

## 0. 实跑结果（本轮结论不靠推测）

```
$ node tests/parse.test.mjs          → 15 项 ✓ ALL PASS
$ node tests/parser_rules.test.mjs   →  5 项 ✓ ALL PASS
$ node tests/release.test.mjs        → 11 项 ✓ ALL PASS（含 dist 3 项）
$ cd MrdsApp && devecocli check arkts
  No errors found in 38 file(s). Warnings (69). exit code 0
```

`check arkts` 里与本轮结论直接相关的 warning：

| 位置 | 内容 | 对应条目 |
| --- | --- | --- |
| `PlayerPage.ets:391/395` | `display.getDefaultDisplaySync()` may throw | P2-14 |
| `OfflineService.ets:391-393` | `openSync/writeSync/closeSync` may throw | P2-30 |
| `NetImage.ets:112` | `getImageInfoSync()` may throw | P2-31（沿用 R2-32） |
| `SettingsPage.ets:43/60/68/456…557` | `getPromptAction()/showDialog()` may throw | P2-34 |
| `PlayerEngine.ets:55/109/113/125/131` | AVPlayer 调用 may throw | P2-11 |

`devecocli build` **没有跑**：本轮是纯只读审查，`check arkts` 已覆盖 ArkTS 类型/语法门禁，而完整 build 会重新生成 `entry/build` 与签名产物，正撞上另一会话仍在改 UI 的时刻（且 `dist/` 正在被这些构建污染，见 P1-7）。建议由实现方在合并前自己跑一次 `bash scripts/ci.sh`。

## 0.1 工作区归属：哪些改动属于另一会话

`git status` 有 47 个 tracked 修改 + 大量 untracked。按 `git diff -w` 逐条核对，**另一会话（视觉/设计改版 v2.10）** 的改动是：

| 类别 | 文件 | 说明 |
| --- | --- | --- |
| 纯视觉（不在本报告结论内） | `Theme.ets`、`HomeTab/SearchTab/MineTab/CategoryTab/PostCard/FeedList/ListPage/Index/PrivacyPage.ets`、删除 24 个 `resources/base/media/ic_*.svg`、新增 `view/SymIcon.ets`、`design/*`、`tools/make_board*.mjs`、`docs/audit/*` | 字体令牌、`borderRadius` 归零、PNG→`sys.symbol`、`maxFontScale` |
| 视觉里夹带的功能改动（**本报告要审**） | `DetailPage.ets` | 收藏按钮加 `if (this.offline) 提示并 return`（`:403-409`）；图集 `inlinePaused` 联动（`:475`、`:600-602`、`:674-679`）；`topAvoid` 避让（`:33-34`、`:808`） |
| 同上 | `VideoPlayer.ets` | `boxRatio` 下限 0.62（`:93`）；图标尺寸换令牌 |
| 同上 | `PlayerEngine.ets` | 新增 `onVideoSize` 事件 + `videoSizeChange` 监听（`:17-18`、`:71-75`）——**这是新监听的出处，见 P2-18** |
| 同上 | `SiteService.ets` | 仅两个分类 accent 色 `#FF3D6E → #E4442E`（`:31`、`:35`） |
| 同上 | `AppScope/app.json5`、`SiteConfig.ets` | 版本号 1.6.9 → 1.6.10（**未提交**） |
| 发布/文档 | `scripts/gen_dist.mjs`（安装步骤文案）、`docs/distribution.md`、`docs/dist-repo-readme.md`、`design/*` | 与 P1-7 相关 |
| 其它会话产物（不入代码审查） | `MrdsApp/screenshots/*`（约 130 张）、`tools/patch_*.mjs`（18 个一次性补丁脚本）、`CON`、`tmp/`、`design/renders|verify`、`tools/scrapling/samples-round2/` | 均为本机临时物 |

**归属判断依据**：`git diff -w` 里除上表「功能改动」外，全部是 `fontSize`/`borderRadius`/`Image→SymIcon` 一类无行为差异的替换；`VideoTab.ets` 的 1078 行差异是 CRLF→LF 重写，语义上只多了全屏手势层与 `aspect` 判定（这批已随 `cdebdc2`/`a903961` 提交）。

另一会话的改动里，我只把**影响播放/离线/发布结论**的部分写进本报告（P1-2、P1-7、P2-17、P2-18、P2-29 的 UI 保护项、P2-35 文档漂移），其余视觉结论不在本报告范围。

## 1. 结论摘要

| 等级 | 数量 | 说明 |
| --- | --- | --- |
| **P0** | **0** | 没有发现「必崩 / 必丢数据 / 功能整体不可用」级别的问题。第二轮 P0-1（重试风暴）的修复在本轮**确认生效**：4xx/5xx 立即抛（`HttpClient.ets:74-76,95-97`）+ 种子预算 10（`SiteService.ets:119`）。但**时间预算仍缺**，弱网下最坏仍是分钟级首屏（P2-19），故列 P2 而非关闭。 |
| **P1** | **8** | 3 条本轮新引入、5 条沿用第二轮。其中 **P1-1 最危险**：1.6.9/1.6.10 对外宣称的「详情禁用 HttpCache 回退，断网走离线」在代码里**根本没接线**，README 与 CHANGELOG 都在说反话。 |
| **P2** | **35** | 沿用 22 条、本轮新增 13 条（含 3 条由另一会话改动引出）。 |

一句话结论：**P1 的「接线类」问题比「算法类」问题更值得先修**——三条 P1（P1-1/P1-2/P1-3）都是「参数/属性/标记已经加好了，但没人调用/没人读」，改动量合计不到 20 行，却直接决定 1.6.9 主打功能（离线优先、视频流、可取消队列）是否真的成立。

## 2. P1

### P1-1 【沿用 R2-P1-4，且「声称已修但未接线」】`allowCacheFallback` 是死参数：断网打开已收藏详情仍拿到旧 HTML，离线图片永远不被使用

**证据**

- `MrdsApp/entry/src/main/ets/service/SiteService.ets:83-84`：`request(path, requireContent = true, allowCacheFallback = true)` —— 形参存在。
- `SiteService.ets:124-125`：真正发请求时**只传了 5 个实参**，第 6 个 `allowFallback` 走默认 `true`：
  ```ts
  const r: Fetched = await HttpClient.getPageCached(seed + path, seed + '/', path, ttl,
    (html: string) => !requireContent || DomainResolver.isContent(html));
  ```
- 全仓库唯一传 `false` 的地方**不存在**：`grep -rn "allowCacheFallback"` 仅命中 `SiteService.ets:84`（声明处）；`grep -rn "allowFallback"` 仅命中 `HttpClient.ets:119/148`（`getPageCached` 自身）。
- `HttpClient.ets:147-152`：网络失败且 `allowFallback` 为真时**返回缓存并伪装 200**，不抛。
- `HttpCache.ets:42,53`：`read()` 默认 `MAX_FALLBACK_MS = 24h`（`:27`），详情页请求 TTL 只是「无验证器时的 maxAge」（`SiteService.ets:123` 1 小时→15 分钟），**不影响** 24h 回退。
- `DetailPage.ets:94,103-116`：只有 `loadDetail()` **抛异常**才走 `OfflineService.load(itemId)`。
- 承诺在文档里已经写死了：`README.md:633`「详情请求禁用 HttpCache 的 24h 回退，断网直接走 OfflineService 本地图文」；`CHANGELOG.md` 1.6.9「离线与弱网…断网详情页回退离线内容」；提交 `c26bd18 fix(offline): disable detail HTML cache fallback so local offline wins`。

**复现**

1. 收藏一条内容（离线图片已落盘，`offline/<id>/detail.json` 存在）。
2. 24 小时内开飞行模式 → 从收藏进入详情。
3. `SiteService.request()` 的 10 条种子全部失败 → `HttpClient.getPageCached` catch 分支 `cached !== null && allowFallback(true)` → 返回 24h 内的旧 HTML → `loadDetail` 成功返回 → `DetailPage.ets:99` `this.offline = false`。
4. 现象：没有「离线内容 · 图片来自本地缓存」提示；正文 `src` 全是网络地址，`ImageLoader.download` 全部失败 → 满屏「点击重试」；`offline/<id>/img/*.img` 一次都没被读。

**影响**：1.6.9 两个主打功能里「离线收藏」在主路径上不成立（只有等缓存超 24h 或被清理后才走离线分支）；用户看到的是「收藏了但断网打不开」。这是本轮最该先修的一条。

**修复建议**（3 行）

```ts
// SiteService.ets:124 —— 把形参真正透传下去
const r: Fetched = await HttpClient.getPageCached(seed + path, seed + '/', path, ttl,
  (html: string) => !requireContent || DomainResolver.isContent(html), allowCacheFallback);
// SiteService.ets:386 —— 详情页明确禁止缓存回退
const html: string = await SiteService.request(SiteService.pathOf(url), true, false);
```
配套：`Fetched` 增加 `fromCache: boolean`，`DetailPage.load()` 先 `OfflineService.has(id)` 渲染离线态、再后台刷新（成功替换、失败保留），避免「缓存 HTML 成功但图片全失败」的半离线态。

**置信度**：高（参数链在代码内闭合，`grep` 可验证无人传 `false`）。

### P1-2 【新增】视频 Tab 切走后不停播：`active` 属性声明了、传了，但从来没被读

**证据**

- `MrdsApp/entry/src/main/ets/pages/Index.ets:68`：`VideoTab({ active: this.currentIndex === 1 })`。
- `MrdsApp/entry/src/main/ets/view/VideoTab.ets:88`：`@Prop active: boolean = true;` —— 全文件**再无第二处引用**（`grep -rn "this.active"` 在 `view/` 下 0 命中）。
- `VideoTab.ets:108-110`：`aboutToAppear() { this.reload(); }`，没有 `@Watch('active')`，也没有 `onPageHide`/`onHidden`/`onVisibleAreaChange` 之类的钩子。
- `Index.ets:32-35`：`switchTo()` 只改 `currentIndex` + `tabs.changeIndex()`，不停播。
- 播放器生命周期只在三处被打断：滑动切页（`VideoTab.ets:241` `paused=false`）、进详情（`:274`）、进横屏（`:262`）。

**复现**

1. 打开「视频」Tab，等首条起播（有声音）。
2. 点底部「首页」或「我的」。
3. 现象：画面随 Tab 隐藏，但 **AVPlayer 继续出声**，`VideoPlayer` 的 `paused` 仍是 `false`。

**影响**：切 Tab 后背景音继续播放（用户第一反应是「关不掉」）；与「进详情会停（P1-3 已修）」形成不一致，说明这条路径被漏掉了。另外 `active` 是死状态，会让后续维护者误以为已经处理。

**修复建议**

```ts
// VideoTab.ets
@Prop @Watch('onActiveChanged') active: boolean = true;

private onActiveChanged(): void {
  if (!this.active) {
    this.paused = true;               // 传给当前页 VideoPlayer，触发 onPausedFlag → engine.pause()
  }
  // 回到本 Tab 不自动起播（避免用户从设置页返回就被声音吓到），由用户点「播放」
}
```
并把「回前台」也一起处理：`EntryAbility.onBackground` 只 `Diag.flush()`（`EntryAbility.ets:121-124`），建议向 `AppStorage` 写 `appForeground=false`，`VideoTab` 读它暂停（切后台 + 切 Tab 用同一开关）。

**置信度**：高（属性未接线是事实；「TabContent 内容在首次显示后保持挂载」是 ArkUI 常规行为，声音继续这一点建议真机复核一次即闭环）。

### P1-3 【沿用 R2-P1-5 残余】「取消离线队列」仍然不中断正在跑的任务：取消后继续下载并写 `detail.json`

**证据**

- `OfflineService.ets:95-107` `cancel(id)`：会往 `cancelled` 里打标记（`:96-98`），`cacheJob` 在 `:175/181/195` 三处检查 —— **这条路径已修**。
- `OfflineService.ets:109-115` `clearQueue()`：**只做 `queue = []` + persist + publish**，**没有**给正在跑的 job 打 `cancelled` 标记，也没删半成品目录。
- `OfflineService.ets:138-157`：`run()` 用局部 `job` 引用继续 `await cacheJob(job)`；`clearQueue` 把数组清空后，`job` 对象仍然活着。
- `OfflineService.ets:198-200`：`cacheJob` 在 `cancelled` 未命中时会**照常写** `detail.json` + `meta.json`。
- 入口：`SettingsPage.ets:339-345`「取消离线队列（N）」→ `OfflineService.clearQueue()` → toast「已取消 N 个缓存任务」；文档承诺在 `README.md:636`「设置 → 数据 显示进度条，可取消队列」。

**复现**

1. 收藏 3 条内容（每条约几十张图）→ 设置页看到「离线缓存中 x/y」。
2. 点「取消离线队列」→ toast「已取消 N 个缓存任务」，进度条消失。
3. 现象：网络/磁盘继续跑；`offline/<当前条目>/` 陆续出现，最终写入 `detail.json`。
4. 再进「离线缓存管理」：条数变多了 —— 用户以为取消掉的内容其实完整缓存了。

**影响**：取消语义失效（流量/电量仍被消耗）；队列状态与磁盘不一致；配合 P2-29 还会留下只有 `img/` 没有 `detail.json` 的半成品目录，被 `count()` 统计成「缓存了 1 项」。

**修复建议**：`clearQueue()` 里在清空数组前，把正在 `running` 的 job 的 id 推进 `cancelled`，并在 `cacheJob` 返回 false 后 `removeDir(offline/<id>)`；`run()` 收尾时若 `job.cancelled` 成立则不写盘。三处改动约 10 行。**不要**改成「清空时 kill 线程」，串行 worker 用标记位足够。

**置信度**：高。

### P1-4 【沿用 R2-P1-7】`activeBase` 仍可被网关覆盖：`isGateway()` 的白名单继续和 `GATEWAYS` 自相矛盾

**证据**

- `common/SiteConfig.ets:8-17`（MIRRORS）、`:20-29`（SEEDS）都是同一份 8 条；`:32-40`（GATEWAYS）**同样包含** `https://www.mrds66.com` 与 `https://mrds.com`。
- `service/DomainResolver.ets:31-48`：`isGateway()` 第 34 行对 `www.mrds66.com` / `mrds.com` / 含 `ulnvathjr` 的 host **直接 `return false`**（注释：「这些是直接内容站，不是网关」）。
- `net/HttpClient.ets:187-189`：注释写明「`maxRedirects=0` 实测抛 2300047，故保留 5 跳由系统跟随」→ 系统跟随重定向后，`fetchInternal` 返回的 `Fetched.url` 仍是**请求时的种子**（`current` 只在手动 3xx 分支 `:70` 更新，而该分支基本不触发）。
- `SiteService.ets:130-135`：成功后 `origin = HttpClient.originOf(r.url)`，条件 `!DomainResolver.isGateway(origin)` 成立即写 `activeBase`。
- 于是 `activeBase = https://www.mrds66.com`（网关）成立，之后每个请求都先吃一跳重定向 —— 正是 1.6.4 想修掉的问题（`CHANGELOG.md` 1.6.4「activeBase 不再锁定官方网关/镜像」）。

**复现**（抓包可证）

1. 清空 App 数据 → 首屏从 `www.mrds66.com/` 成功（系统跟随到真实内容域）。
2. `originOf(r.url)` = `https://www.mrds66.com` → `isGateway` 返回 false → `activeBase` 被钉在网关。
3. 之后每个列表/详情请求都多一跳 301/JS 跳转；网关抖动时更容易超时，`Diag` 里 `netFail` 计数上升。

**影响**：换线策略整体退化为「每次都先撞网关」；与 CHANGELOG/README 的对外承诺相反；也是 P2-19 里「10 条种子预算被一跳白白吃掉」的一半原因。

**修复建议**：二选一并统一口径 —— (a) `isGateway()` 删掉第 34 行的三个白名单特判，改为「凡是出现在 `GATEWAYS` 里的 host 一律 true」；(b) 若要保留「mrds66/mrds.com 是内容站」的判断，就把它们从 `SiteConfig.GATEWAYS` 里移除（`DomainResolver.fetchRoutes` 用的是 `GATEWAYS` 列表，不需要它们）。同时把 `ulnvathjr` 从「内容站」里摘出去：**它是公告发布站，不是内容域**（见 P2-24）。

**置信度**：矛盾本身=高；「系统是否真的自动跟随」建议抓包确认（代码注释已自证一次实测）。

### P1-5 【沿用 R2-P1-9】`loadDetail` 仍用「请求前」的 base 绝对化图片：换线成功后图片仍指向旧域

**证据**

- `SiteService.ets:383-386`：
  ```ts
  static async loadDetail(url: string): Promise<PostDetail> {
    const base: string = SiteService.resolvedBase();      // 384 先取
    const detailRules: DetailRules = ParserConfig.get().detail;
    const html: string = await SiteService.request(SiteService.pathOf(url)); // 386 后请求，可能改 activeBase
  ```
- `SiteService.ets:440`（`HtmlUtil.abs(base, src)`）、`:497`（`cover`）都用这个旧 `base`；`SiteService.ets:130-135` 请求成功时**可能**更新 `activeBase`。
- 反证：`parseList` 是**请求之后**才取 base（`SiteService.ets:289`，`request` 在 `:227/236/251` 调用）—— 同一文件里两种顺序，说明 384 是漏改。

**复现**：旧线路 A 失效、detail 请求经种子 B 成功 → `activeBase` A→B，但本次详情的图仍是 `https://A/...` → 正文图 404（`og:image` 因为是绝对地址反而正常，表现为「封面在、正文空」）。

**影响**：换线成功后详情图全挂，且与 P1-1 的「满屏点击重试」外观相同，排障时极易互相掩盖。

**修复建议**：把 `const base = ...` 挪到 `await SiteService.request(...)` 之后（或让 `request()` 返回 `{ html, base }`）。

**置信度**：高（执行顺序确定）。

### P1-6 【沿用 R2-P1-10，且**恶化**】ArkTS/构建没有任何门禁，新功能零自动化覆盖

**证据**

- `.github/` 目录**已不存在**（提交 `667461c chore(release): … drop distribution-repo CI` 删除了 `.github/workflows/ci.yml` 33 行）。`ls .github` → no such directory。
- 唯一门禁是本机脚本 `scripts/ci.sh`：`node tests/parse.test.mjs && release && parser_rules` + `devecocli check arkts` + `devecocli build`，**只在开发者本机手动执行**（`README.md:337-346` 也是这么写的）。
- 三个测试文件的断言分布（实跑计数）：`parse.test.mjs` 15 项（列表 7 + 详情 4 + **旧「3 条线路」中转页 4**）、`parser_rules.test.mjs` 5 项（结构 + 正则可编译）、`release.test.mjs` 11 项（版本/路由/文档存在 + dist 字符串比对）。
- **零覆盖的正是本轮全部高风险面**：`DomainResolver.probeLinks/fetchRoutes`（canonical/回家的路）、`SiteService.request` 的种子预算与缓存回退、`HttpClient` 重试/跳转决策、`OfflineService` 队列状态机（enqueue/cancel/clearQueue/续跑）、`VideoTab` 分页与 `paused` 语义、`parser.json` 的 `routes` 实际生效性。
- `parse.test.mjs` 的线路用例仍然只测旧「3 条线路」中转页（`tests/fixtures/route.html`），而 `README.md:621` 自己写着「2026-11 起旧『3 条线路』页已下线」—— 测试在守护一段死代码，新路径无人守。

**影响**：本轮 8 条 P1 里至少 5 条（P1-1/P1-2/P1-3/P1-4/P1-5）都能被一个 30 行的 Node 单测抓住（纯函数镜像，不需要真机）；现在全靠人工审查发现，而人工已经连漏两轮。

**修复建议**（按性价比）

1. 把 `scripts/ci.sh` 挂回 `pre-push`（`.git/hooks/pre-push` 或 husky/`core.hooksPath`），别再依赖记忆；
2. 新增 `tests/routes.test.mjs`：把 `probeLinks` 的过滤/排序、`isGateway` 白名单、`generatedSeeds` 的单词×后缀展开抽成纯函数（或直接在 Node 里 `import` 一份镜像实现）断言；fixtures 补 3 份：canonical 跳转页、「回家的路」发布页、404 详情页；
3. 新增 `tests/offline.test.mjs`：`enqueue→clearQueue` 后断言「不再产生写盘意图」（把 `writeText` 注入成可记录的空函数即可，无需文件系统）；
4. `release.test.mjs` 增加真实 HAP 校验（见 P1-7）。

**置信度**：高。

### P1-7 【新增】发布产物三方不一致：`dist/` 里有两份不同的「1.6.10」，而文档要求的上传命令会传错那一份

**证据**（`dist/` 被 `.gitignore` 忽略，属于本机待发布目录，但正是它被上传）

| 事实 | 数据 |
| --- | --- |
| `version.json`（仓库根与 `dist/` 完全相同） | `versionCode 1000021 / versionName 1.6.10 / sha256 7d807d41…4b59` |
| `dist/mrds-latest.hap` | 1406536 B，SHA-256 **7d807d41…4b59** ✅ 与 version.json 一致 |
| `dist/mrds-1.6.9.hap` | 1406536 B，SHA-256 **7d807d41…4b59**（同 `mrds-latest.hap`），mtime 0:54:24 |
| `dist/mrds-1.6.10.hap` | 1408282 B，SHA-256 **15426cb8…5f12** ❌ 完全不同的二进制，mtime 0:20:35 |
| `dist/SHA256SUMS` | `7d807d41…  mrds-1.6.9.hap`（文件名与版本号不符） |
| `dist/download.html:37-38,59` | `<code>mrds-1.6.10.hap</code>` + `7d807d41…`，并提示用户 `sha256sum mrds-1.6.10.hap` |
| HAP 内部 `module.json`/`pack.info` | `mrds-1.6.9.hap` 与 `mrds-latest.hap` 都是 `versionName 1.6.10 / versionCode 1000021`（**文件名是旧的，包是新的**） |

- `scripts/publish_release.mjs:3-10,205`（`docs/dist-repo-readme.md:205` 同）：上传命令写成 `--assets dist/mrds-<version>.hap dist/mrds-latest.hap …` → 按字面执行就是 **`dist/mrds-1.6.10.hap`（那份 0:20 的旧二进制）**。
- `scripts/gen_dist.mjs:36-38`：文件名取自 `app.json5` 的 `versionName`，所以「同一目录出现 1.6.9 名 + 1.6.10 内容」说明这次 `gen_dist` 跑的时候 `app.json5` 还是 1.6.9，之后版本号被改成 1.6.10（**未提交**）而 HAP 名没跟着重出。
- `docs/dist-repo-readme.md:104` 要求「SHA256SUMS / GitHub 资产摘要 / version.json 的 sha256 三处完全一致」，但当前 `SHA256SUMS` 里的**文件名**与下载页声明的文件名不一致。

**复现/影响**

1. 维护者按文档执行发布命令 → 上传 `mrds-1.6.10.hap`（旧二进制，SHA 15426cb8…）。
2. `version.json` 与 `SHA256SUMS` 描述的却是 7d807d41… → 用户按下载页提示 `sha256sum mrds-1.6.10.hap` 得到 **不匹配**，第一反应是「包被篡改」。
3. 更糟的分支：Release 资产 `mrds-latest.hap` 与 tag 里的 `mrds-1.6.10.hap` 内容不同 → 同一版本号两个不同二进制，后续问题无法复现。
4. `tests/release.test.mjs` **看不见**：它只比对 `version.json.sha256` 与 `SHA256SUMS` 的**字符串**（`:61-65`），从不打开 HAP 算哈希，也不校验文件名与版本号是否一致。

**修复建议**

1. 删除 `dist/mrds-1.6.10.hap` 这份旧构建，用**同一次** `devecocli build` 的产物重跑 `node scripts/gen_dist.mjs <signed.hap>`，让 `mrds-<version>.hap`、`mrds-latest.hap`、`SHA256SUMS`、`version.json`、`download.html` 出自同一次执行；
2. `gen_dist.mjs` 增加自检：若 `dist/` 下已存在同名不同哈希的文件直接 `exit 1`；`SHA256SUMS` 与 `download.html` 的 `hapName` 必须来自同一个变量（现在是一个 `hapName`，但旧的 SHA256SUMS 残留说明有人手工改过 `version.json`）；
3. `release.test.mjs` 增加：`assert sha256(dist/<最新 hap>) === version.json.sha256`、`assert basename in SHA256SUMS === versionName`（`dist/` 不存在时跳过）；
4. 发布前 `git status` 必须是干净的（当前版本号三处改动都未提交，等于「已发布但未入库」）。

**置信度**：高（文件名/尺寸/哈希均为实测，HAP 内部版本号已解包核对）。

### P1-8 【新增】`PlayerPage` 在页面已销毁后仍写窗口状态：可能把整个 App 钉在横屏 + 常亮

**证据**

- `pages/PlayerPage.ets:74-86`：`aboutToAppear()` 里 `this.initWindow()`（**不 await**）。
- `PlayerPage.ets:107-129`：`initWindow()` 依次 `await window.getLastWindow(ctx)` → `this.win = win` → `win.setWindowKeepScreenOn(true)`（`:112`）→ `win.setPreferredOrientation(...)`（`:115-119`）→ `props.brightness` → 音量。**整段没有 `this.disposed` 检查**。
- `PlayerPage.ets:88-105`：`aboutToDisappear()` 恢复状态，但前提是 `this.win !== null`（`:97`）。若销毁发生在 `getLastWindow` 返回之前，`win` 仍是 null → **恢复分支整段跳过**；随后 `initWindow` 继续把常亮和横屏写上窗口。
- 同类模式在同文件已有正确写法：`setup()` 在 `await engine.load()` 之后检查 `if (this.disposed) { await engine.release(); }`（`:140-143`）——说明作者知道这个坑，只是 `initWindow` 漏了。

**复现**

1. 从视频流点「全屏观看」（`landscape=true`）进入播放器，**立刻**返回（或快速双击返回键）。
2. 若 `getLastWindow` 的 Promise 在 `aboutToDisappear` 之后才 resolve（冷窗口/低端机常见 100ms 级）。
3. 现象：退到列表页后窗口仍是 `USER_ROTATION_LANDSCAPE`，屏幕常亮不灭；直到杀进程或再进一次播放器才恢复。

**影响**：全局方向策略与屏幕常亮被泄漏（耗电 + 页面错乱）；且因为 `module.json5` 已声明 `orientation: auto_rotation`（`:abilities[0].orientation`），这个泄漏会覆盖系统自动旋转。

**修复建议**：`initWindow()` 里每个 `await` 之后加 `if (this.disposed) { return; }`；更稳的写法是先取窗口、再在 `aboutToAppear` 同步置一个 `pendingWindowRestore = true` 标记，由 `aboutToDisappear` 依据标记补一次恢复。

**置信度**：中高（竞态窗口窄，但代码路径确定；与 P2-11 的 `setup()` catch 泄漏同源）。

## 3. P2（按主题分组）

> 每条给证据、影响、建议；不再展开完整复现步骤。「沿用」指第二轮已登记、本轮复核仍未修。

### 视频流 / 播放器

**P2-1 【沿用 R2-P2-2】`loadMore()` 没有 token 守卫，且任何一次失败就把 `hasMore` 钉死**
- 证据：`VideoTab.ets:215-233`（无 `seq` 比较，`:222` 直接 `this.page++`，`:230` catch 里 `this.hasMore = false`）；对照同仓库 `FeedList.ets:27,96,109-117` 已经用 `token !== this.seq` 的正确写法。
- 影响：刷新/重试与翻页并发时页码错位、旧响应并进新列表；一次弱网失败后视频流永远只停在第 1 页（20 条），无提示。
- 建议：进入时 `const token = this.seq`，`await` 后 `if (token !== this.seq) return;`；失败只 `retry`，不写 `hasMore=false`（保留 `hasMore` 由 `res.hasMore` 单向赋值）。

**P2-2 【沿用 R2-P2-2′】`onPrepared` 仍不判 `paused`：预启动的相邻页会「先出声再被暂停」**
- 证据：`VideoPlayer.ets:98-104` `if ((this.autoStart || this.wantPlay) && engineRef !== null) engineRef.play();`；`onPausedFlag`（`:57-65`）只在**属性变化**时触发，挂载时就 `paused=true` 的实例不会收到暂停指令。
- 影响：当前只被 `VideoTab` 的「滑走即重置 paused」掩盖；一旦有调用方以 `paused=true, autoStart=true` 挂载（如未来 feed 内静音预加载），必然先起音。
- 建议：`if (this.autoStart && !this.paused && engineRef !== null) engineRef.play();`（1 行）。

**P2-3 【沿用 R2-P2-1】预取与当前页加载没有去重：同一详情会被并发抓 2–3 次**
- 证据：`VideoTab.ets:185-186` 预取 `index+1/+2`，`:171` `prepare(index)` 又对同一 URL `loadDetail`；`prefetch`（`:196-213`）只判断 `entry.loaded`，无 inflight 表；`SiteService` 无 inflight 去重（`DomainResolver.ets:77-79` 有同款写法可抄）。
- 影响：滑动时重复请求，放大弱网下的失败率与站点风控暴露面。
- 建议：`SiteService` 加 `inflight: Map<path, Promise<string>>`，或在 `VideoTab` 维护 `prefetched: Set<string>`。

**P2-4 【沿用 R2-P2-5】视频流封面绕过「封面隐私模糊」**
- 证据：`VideoTab.ets:325` `NetImage({ src, cover: true, targetWidth: 480 })` 未传 `privateBlur`；`VideoPlayer.ets:200-203` 的 poster 同样未传；而 `NetImage.ets:14,146,178` 依赖该参数、`PostCard.ets:34,151` 都传了 `true`。
- 影响：用户开了模糊后，首页/搜索被模糊，**视频流这个最大展示面仍是清晰图**。
- 建议：两处补 `privateBlur: true`。

**P2-5 【沿用 R2-P2-9 残余】HLS 播放失败在 feed 内没有重试入口**
- 证据：`VideoPlayer.ets:213-227` 失败面板纯展示；`VideoTab.ets:402-428` 的错误卡片只在 `loadDetail` 失败时出现（`error` 由 `prepare` 的 catch 设置），**播放器自己的 `failed` 状态不联动**；`:318` 又把整页设为 `BLOCK_DESCENDANTS`（自身与后代都不参与触摸测试），面板点不动。
- 影响：`auth_key` 过期/瞬时 403 时用户只能靠上下滑重建组件，文案「视频暂时无法播放」不给下一步。
- 建议：把 `VideoPlayer` 的失败状态通过回调上抛给 `VideoTab`（或在 `VideoTab` 叠加层按 `index` 显示「重试」→ `prepare(index)` 并强制刷新该详情缓存）。

**P2-6 【新增】相邻页「预启动」导致同屏最多 3 个 AVPlayer + 3 个 Surface，无降级路径**
- 证据：`VideoTab.ets:344` `cachedCount(1)` + `:302` 只要 `entry.videoUrl` 非空就创建 `VideoPlayer` → `XComponent.onLoad` → `setup()`（`VideoPlayer.ets:195-198`）立即 `attach+load`；`:185-186` 又把 `+1/+2` 的详情都预取成有 URL 的条目。
- 影响：低端机上 3 路解码器/3 个 Surface 常驻（内存 + 首次起播抢占带宽）；`media.createAVPlayer()` 失败时 `setup()` 只设 `failed`，**不会降级成「离开当前页才建播放器」**。
- 建议：邻居页只预取详情**不预建播放器**（`videoPage` 里 `if (i === this.index || entry.loaded已超过N秒)` 才挂 `VideoPlayer`），或给 `cachedCount(1)` 改为按内存等级（`deviceInfo.memorySize`）动态取 0/1。需要真机内存曲线再定，别盲调。

**P2-7 【新增】全屏手势层的阈值与「起滑区」问题**
- 证据：`VideoTab.ets:356-374`：全屏 `Row` + `PanGesture({ distance: 20 })`，松手时 `|dy| > 60` 才翻页（`:368-371`），**没有跟手位移**。而 `:469-488` 的「底部信息」`Column().width('100%')`、`:455-466` 的暂停按钮都是默认命中测试（会阻塞兄弟节点），叠在手势层**之上**，因此从底部标题区/暂停按钮起滑不会翻页。
- 影响：(a) 20vp 的识别距离 + 60vp 的翻转阈值，轻扫即翻页，误触概率高；(b) 手指完全不出画面位移，缺少「拖到一半松手回弹」的反馈；(c) 底部约 150vp 高度 + 左上角按钮区无法起滑，与「全屏任意处上下滑」的预期不符。
- 建议：只给「底部信息」「暂停按钮」的**容器**加 `hitTestBehavior(HitTestMode.Transparent)`（保留子节点点击），并把 `moveBy` 改成「手势期间记录 `offsetY`、松手按位移比例决定翻页」；若要跟手，改用 `Swiper` 自身手势 + `VideoPlayer` 的 `BLOCK_DESCENDANTS`（官方推荐组合），删掉这层。

**P2-8 【新增】「刷新」后 `this.index` 与 Swiper 实际位置可能脱钩**
- 证据：`VideoTab.ets:112-121` `reload()` 里 `this.index = 0` 但**没有** `swiperCtl.changeIndex(0)`；`:121` `ds.setItems([])` 触发 `onDataReloaded`，随后 `:131` 换成新列表。
- 影响：在第 3 条时点「刷新」，若 Swiper 内部索引仍停在 3（`onDataReloaded` 后框架是否回 0 取决于实现），`build()` 会按 `i === this.index(0)` 给第 0 页 `autoStart=true` → **播的是第 0 条的声音，画面却是第 3 条**；`applyEntry(0)` 也会把标题换成第 0 条。
- 建议：`setItems` 后显式 `this.swiperCtl.changeIndex(0)`（或 `Swiper.index` 双向绑定），并给 `onSwiperChange` 加「目标 index 与 entry 一致性」断言日志。建议真机复现一次再改。

**P2-9 【沿用 R2-P2-11】`onUrlChanged` 的 teardown/setup 可重叠（多视频切换）**
- 证据：`VideoPlayer.ets:38-49` `teardown().then(() => this.setup())`，无 generation token；`DetailPage.ets:320-336` 点「视频 2」只改 `activeVideo`。
- 影响：快速连点两段视频时两次 `setup` 可能并发，最坏两个 AVPlayer 争同一 surface。
- 建议：`const g = ++this.gen`，`teardown` 后 `if (g !== this.gen) return;`。

**P2-10 【沿用 R2-P2-4 + 新增】`aboutToAppear` 无条件 `reload()`，`active` 又不参与懒加载**
- 证据：`VideoTab.ets:108-110`；`Index.ets:67-70`。若 `HdsTabs` 在首屏就构建 `VideoTab`（`TabContent` 的懒构建语义需按官方文档确认，`HdsTabs` 是封装件，不能直接照搬 `Tabs`），冷启动会多出「首页 + 详情 0 + 预取 1/2」共 4~5 个请求，并且可能创建播放器。
- 建议：与 P1-2 一起改——`@Watch('active')`，`active` 首次为 true 时才 `reload()`；首屏只保留首页请求。

### 播放器页

**P2-11 【沿用 R2-P2-7 的 PlayerPage 一半】`setup()` 失败不释放已创建的 engine**
- 证据：`PlayerPage.ets:206-220`：`this.engine = engine` 后 `attach/load` 抛异常 → catch 只 `this.error=…; this.engine = null`，**没有 release**（`VideoPlayer.ets:144-154` 已经是对的写法，可对照）。
- 影响：`p.url = url`（`PlayerEngine.ets:98`）抛异常时 AVPlayer 已创建且绑了 surface，引用丢失 → 原生播放器/surface 泄漏，反复失败会累积。
- 建议：catch 里 `const e2 = this.engine; this.engine = null; await e2?.release()`。

**P2-12 【沿用 R2-P2-8】缓冲事件清空错误文案**
- 证据：`VideoPlayer.ets:124-126` `onBuffering: (active) => { this.failed = ''; }`（不看 `active`，也不看是否已有错误）。
- 影响：播放失败后只要来一次 buffering，错误面板消失且无重试入口。
- 建议：`if (!active && this.failed.length === 0) return;` 或干脆删掉这行。

**P2-13 【沿用 R2-P2-12】控制条 `HitTestMode.Transparent` 让「点控件」同时触发「收起控制条」**
- 证据：`PlayerPage.ets:549-569`（上下控制条 `.hitTestBehavior(HitTestMode.Transparent)`）与 `:484-506`（手势层 `Row().onClick(toggleCtrl)`）；`toggleCtrl()`（`:330-340`）会翻转 `showCtrl`。
- 影响：点倍速/画面/旋转/进度条时控制条同时被判为一次「点空白」→ 界面闪一下消失。
- 建议：控制条保持默认（`BLOCK_DESCENDANTS` 或 `Block`）；需要「点空白收起」只把**背景区**做成独立透明层。

**P2-14 【沿用 R2-P2-13】手势回调里同步取屏幕尺寸**
- 证据：`PlayerPage.ets:390-396` `display.getDefaultDisplaySync()`，在 `onPanUpdate` 里被调用 2–3 次（`:421,426,432/441`）；`check arkts` 对 `:391/:395` 报 may throw。
- 影响：每个 move 事件一次系统调用，低端机掉帧；未捕获异常会中断手势。
- 建议：`aboutToAppear` 缓存 `screenW/screenH`，横竖屏切换（`toggleOrientation`）时刷新。

**P2-15 【沿用 R2-P2-14】每 10 秒 `preferences.flush()` + `resume_<id>` 键无限增长**
- 证据：`PlayerPage.ets:168-174`（`ms - lastSaved > 10000` → `Store.saveResume`）；`Store.ets:246-252` 每次 `put + flush`；`:239-244` 只读不删。
- 影响：长视频期间频繁落盘；每看一条新内容多一个键，永不清理。
- 建议：只保留 `onPause/onBackground/aboutToDisappear`（已有 `persistPosition`），播放中最多 60s 一次；`resume_` 键按条数（如最近 50 条）淘汰或并入单一 JSON。

**P2-16 【沿用 R2-P2-15】`playerFit` 只活在 AppStorage，文档写的「默认 1 / 记忆」两处都不对**
- 证据：`PlayerPage.ets:39` `@StorageLink('playerFit') fitMode: number = 2`；全仓库仅此一处（`grep -rn playerFit` 1 条）；无 `PersistentStorage`；`docs/ratio-adaptation.md:16` 写「默认 1……用户切换后记忆」。
- 影响：杀进程回默认 2，「记忆」不成立；文档默认值与实现相反。
- 建议：文档改「本次会话内记忆」，或 `PersistentStorage.persistProp('playerFit', 2)` 并保证全仓库唯一声明。

**P2-17 【新增，复核项】`fitMode` 的 0/2 与 `VideoScaleType` 语义疑似对调（`BACKLOG.md` 已按「误判」关闭，建议重开一次 4:3 实测）**
- 证据：UI 文案 `PlayerPage.ets:745`「2=适应 / 1=填充 / 0=拉伸」，`:311` 循环 `2→1→0→2`；引擎 `PlayerEngine.ets:160-171`：`1 → FIT_CROP`（填充裁切）、`0 → VIDEO_SCALE_TYPE_FIT`（**保持比例适应**）、其它（2）→ `VIDEO_SCALE_TYPE_SCALED_ASPECT`（**不保持比例拉伸**）。
- 影响：默认 `fitMode=2` 文案写「适应」，实际下发 `SCALED_ASPECT`（拉伸）。在 `VideoPlayer` 里因为容器 `aspectRatio` = 视频比例（`VideoPlayer.ets:297`）看不出差别；在 `PlayerPage` 全屏（`XComponent` 铺满 16:9 屏幕、视频 2.39:1）会明显变形。
- 建议：把 `0/2` 的映射对调（`0 → SCALED_ASPECT`，`2 → FIT`），或反过来改文案；用一条 4:3 素材在 `PlayerPage` 三种模式下截图确认后再改。`docs/audit/BACKLOG.md:9` 当时以「SDK 核对为误判」关闭，但那里的对照没有覆盖 `PlayerPage` 全屏拉伸场景。

**P2-18 【新增，本轮新监听引出】`release()` 没有 `off('videoSizeChange')`**
- 证据：`PlayerEngine.ets:71-75` 新增监听；`:177-185` 的 release 只 `off` 了 `stateChange/timeUpdate/durationUpdate/bufferingUpdate/audioInterrupt/error`——**唯独漏了 `videoSizeChange`**。
- 影响：release 之后若底层仍回调一次，会进到已销毁组件的 `@State` 赋值（`VideoPlayer.ets:90-97` 设 `boxRatio`/`onRatio`），触发框架告警并可能把父层 `aspect` 写脏。
- 建议：补 `p.off('videoSizeChange')`（1 行）。

### 线路 / 网络

**P2-19 【沿用 R2-P1-8 残余 + 新增】种子预算有上限，但没有「时间」预算；`blocked` 仍按英文串计数**
- 证据：`SiteService.ets:107-121`（`attempts > 10` 就断，**没有 `Date.now()` deadline**）；`:145-150` 仍用 `last.indexOf('Internal error') | 'imeout'` 决定 `blocked` 与提前 `break`；`HttpClient` 单跳 timeout 为 10s/18s（`:42`），快速失败只在 `hop >= 1` 生效（`:102`）。
- 影响：对「连得上但一直不返回」的坏种子，单种子 2 次 × 28s ≈ 56s，10 个种子最坏 ≈ **9 分钟**首屏（第二轮预算建议里的 `maxTotalMs=15s` 未实现）；中文/本地化错误串下 `blocked` 永不累加。
- 建议：`const deadline = Date.now() + 15000;` 循环顶部 `if (Date.now() > deadline) break;`；`blocked` 改判 `err.code`（与 `HttpClient.ets:99-101` 用同一组码）。

**P2-20 【沿用 R2-P2-21】404/410 被计入 `reportFailure`，连续打开 3 条已删内容触发 60s 冷却**
- 证据：`SiteService.ets:138-144`（任何异常都 `reportFailure(seed)`）；`DomainResolver.ets:121-128`（3 次 → 60s）。`HttpClient.ets:74-76` 抛的 `HTTP 404` 就是普通 `Error`，没有可分类字段。
- 影响：内容被删 → 换线能力被「误伤」冷却，随后 60s 内所有请求都走最后备选。
- 建议：`HttpClient` 抛带 `status` 的错误对象；`SiteService` 只对网络类错误计数，4xx 单独统计并直接向 UI 返回「内容不存在」。

**P2-21 【沿用 R2-P2-19】`gatewayTarget` 只认双引号 `href`，且 >4000 字节直接放弃**
- 证据：`HttpClient.ets:227-236`。实测（Node 复现）：`href='https://a/'`（单引号）→ `''`；含跳转的 4100 字节页 → `''`；双引号正常页 → 命中。
- 影响：网关模板一变就识别失败，直接落到「10 条种子 × 每跳重试」的重试路径。
- 建议：同时匹配 `href="…"`/`href='…'`/`location.replace('…')`，体积上限放宽到 20KB（先用 `content-length` 判断）。

**P2-22 【沿用 R2-P2-20】`probeLinks` 用 host 关键字过滤：当前 canonical 内容域（`actual.*`）会被丢掉**
- 证据：`DomainResolver.ets:156-166`（`host.indexOf('mrds') >= 0 || host.indexOf('ulnvathjr') >= 0`）；实测（Node 复现）对 `[www.mrds66.com, actual.coeeyore.cc, anxiety.ulnvathjr.cc/ybml.html]` 只保留 mrds66 与 ulnvathjr，`actual.coeeyore.cc` 被丢弃。
- 影响：「回家的路 → canonical」这条新路径只在发布页恰好给出 mrds 系域名时成立；给出通配内容域时直接退化成旧网关循环（更慢）。
- 建议：改为「收集页面全部 https 链接 → 去重 → 按 `hostRank` 排序 → 并发 `probeContent` 前 5 个」，不要按关键字白名单过滤。

**P2-23 【沿用 R2-P2-22 残余】`fetchRoutes` 全部失败时不写 `resolvedAt`（无负缓存），且网关仍串行**
- 证据：`DomainResolver.ets:197-255`：`homeway` 失败后进入 `for (g…)` 串行 `getText`（`:210-253`，7 个网关 × 10s/18s）；`:254` 失败时 `return DomainResolver.routeList`（可能为空）**且不写 `resolvedAt`**。
- 影响：失败态下**每次** `request()` 都会重新跑一遍 `fetchRoutes`（`routes()` 的 `cachedRoutes()` 返回空 → 不命中缓存，`cooldownUntil` 只有 `reportFailure` 3 次才置），最坏等于每屏都撞一遍全部网关。
- 建议：失败也写一个短负缓存（`resolvedAt = now`，`routeList = []`，30s TTL）；网关探测改 `Promise.all` 限并发 3（`probeLinks` 已经是并发写法，可复用）。

**P2-24 【沿用 R2-P2-23，并新增「公告站被当线路」】`SEEDS`/`MIRRORS` 是同一份 8 条，其中 `anxiety.ulnvathjr.cc` 是公告站不是内容站**
- 证据：`SiteConfig.ets:8-17` 与 `:20-29` 逐项相同（8 条）；`:11` `https://anxiety.ulnvathjr.cc` 同时在 MIRRORS/SEEDS 里；`SettingsPage.ets:148-195` 把它渲染成「备用线路 2」并允许一键 `switchLine`（`:65-69` → `Store.setBase`）；`DomainResolver.ets:34` 又把它判为「非网关」。
- 影响：(a) 两张表维护两份，改一处即漂移；(b) 用户点「备用线路 2」会把 `baseUrl` 切到公告页 → 请求全部落到公告页（内容判定失败后再兜底），表现为「切了线路但没变化」；(c) `ImageLoader` 的 Referer 也跟着变成公告站（`ImageLoader.ets:264`）。
- 建议：`SEEDS` 直接引用 `MIRRORS`（或删 SEEDS）；把公告站从「线路」列表里摘出来，只在 `routes.homeway` 里出现；`switchLine()` 切之前先 `probeContent` 一次（或至少拒绝非 `isContent` 的 host）。

**P2-25 【沿用 R2-P2-25，范围收窄】`hasMore` 依赖 `html.indexOf(nextPath)`，站点换成分页参数即断流**
- 证据：`SiteService.ets:376`；实测：`href="/page/2/"` 与 `href="https://…/page/2/?a=1"` 都能命中；但 `?page=2` 或 `/page/2`（无尾斜杠）会返回 `false`。
- 影响：一旦站点分页形式一变，视频流/列表只加载 20 条后不再增长且无提示（搜索分支已经在读 `class="next"`，列表分支没跟上）。
- 建议：统一抽 `nextHrefOf(html)`（先 `class="next"`，再 `rel="next"`，最后才用 `indexOf(nextPath)`）。

**P2-26 【新增，重要】远程 `parser.json` 的 `videoConfig` / `videoUrl` / `search.next` 三处是**死配置**
- 证据：`ParserConfig.ets:71-75` 定义了这三条规则并通过 `checkDetail/checkSearch` 校验（`:198-199,202-204`）；但 `SiteService.videoUrlsOf()` 用的是**硬编码** `data-config='([\s\S]*?)'`（`:265`）与 `"url"\s*:\s*"(https?:[^"]+\.m3u8[^"]*)"`（`:278`），搜索下一页也是硬编码（`:255`）。
- 影响：站点把 `data-config` 改成双引号、或播放器字段改名时，**远程下发 parser.json 修不好**——而这正是「远程解析规则」这个功能存在的唯一理由。CHANGELOG 1.6.9「`SiteService` 列表/详情/搜索规则改为可配置」只对列表与详情正文成立，视频与搜索分页没接。
- 建议：`videoUrlsOf(html, rules)` 用 `rules.videoConfig`/`rules.videoUrl`；`loadSearch` 用 `ParserConfig.get().search.next`；`tests/parser_rules.test.mjs` 增加「这三条规则被代码引用」的静态断言（`grep` 式检查即可）。

**P2-27 【沿用 R2-P2-29 的扩展】`routes` 段把「可远程配置的抓取目标」扩大到任意 https 域，且无版本单调**
- 证据：`ParserConfig.ets:206-228` 的 `checkRoutes` 只校验 `startsWith('https://')` 与长度；`ParserConfig.ets:131-152` 的 `refresh()` 成功即套用，**不比较 `version` 是否大于当前值**；`DomainResolver.ets:200-206` 直接用 `homeway[0]` 去 `fetchPageQuick`，`:224-227` 用远程 `suffixes` 拼种子。
- 影响：(a) 仓库/镜像被改 → 客户端会去请求任意域（可观测/可画像）、种子被导向攻击者域；(b) jsDelivr/GitHub 缓存回退时旧规则覆盖新规则；(c) 正则仍无回溯风险限制（`checkPattern` 只判长度 ≤500 与可编译，`(a+)+$` 这类能过）。
- 建议：`version` 必须严格大于当前才应用；`homeway/canonical` 的 host 加 allowlist（`^[a-z0-9.-]+\.(cc|com|net)$` 且拒绝 IP/端口/路径穿越）；正则加「嵌套量词」黑名单。签名校验等有密钥体系再说（当前没有，强签名会让远程修复整条失效）。

**P2-28 【沿用 R2-P2-24】`parseList` 里 `listRules` 取两次（内层遮蔽），`checkContentHost` 仍是死代码**
- 证据：`SiteService.ets:290` 与 `:310`（循环内重取并遮蔽）；`:201-211` `checkContentHost` 全仓库无调用（`grep` 仅定义处）。
- 影响：每张卡片多一次配置读取；死代码与 `DomainResolver.probeContent` 重复，误导后续维护。
- 建议：删外层变量与 `checkContentHost`，`ParserConfig.get()` 提到循环外。

### 离线队列

**P2-29 【新增，R2-P2-16 的延伸】`count()` 会把「只有 `img/` 没有 `detail.json`」的半成品目录算成一条缓存；`enqueue` 仍不拦 `file://` 源**
- 证据：`OfflineService.ets:310-323` 只跳过 `queue.json`（连 `queue.json.tmp` 与半成品目录都算）；`:198-203` 即使 `map` 为空也会先写 `detail.json` 再 `return false`；`:210-221` `collectImages` 无条件把 `detail.cover` 推进列表（`:213`），所以离线详情（`cover` 已是 `file://`）再次入队时一定会进一个 `file://` 项 → `ImageLoader.saveTo` 必失败（`ImageLoader.ets:106-136`：`readDisk('file://…')` 哈希不命中 → `download('file://…')` 抛 → `false`）。
- 影响：「离线缓存管理」条数虚高且点开是空的；若别处再调 `enqueue`，R2-P1-6 的坏记录会复现（当前只有 `DetailPage.ets:403-409` 一处 UI 层防御：`if (this.offline) { toast; return; }`）。
- 建议：`count()` 以 `detail.json` 是否存在为准；`enqueue()` 入口拒绝 `cover/blocks[].src` 以 `file://` 开头的 detail（或反查 `images[].src` 还原网络地址）；`cacheJob` 里 `map.length === 0 && images.length > 0` 时不写 `detail.json`。

**P2-30 【沿用 R2-P2-17 / R2-P2-18】队列持久化仍非原子 + 同步 I/O；单图最坏 90 秒**
- 证据：`OfflineService.ets:249-252` 先 `unlinkSync(queue.json)` 再 `renameSync(tmp)`（中间崩溃即丢队列）；`:390-394` 同步 `openSync/writeSync/closeSync`（`check arkts` 391-393 报警）；`ImageLoader.ets:258-300` 3 次重试 × 10s/20s，失败无类别判断。
- 影响：收藏的离线任务可能整体丢失；一条坏图卡 1.5 分钟，队列长尾不可控（叠加 P1-3 无法取消）。
- 建议：`renameSync(tmp, queue.json)`（POSIX 覆盖，`HttpCache.ets:63-88` 就是这么写的）；队列只存 `{id,url,title,cover,total,status,done}`；离线场景单图 1 次重试 + 8s 总超时，失败即跳过并在结尾提示「N 张未缓存」。

### 图片 / 缓存

**P2-31 【沿用 R2-P2-26】`ImageLoader` 内存缓存 key 忽略 `targetWidth`**
- 证据：`ImageLoader.ets:62-78`（mem/inflight 都以 `url` 为 key）vs `:233-243`（`decode` 用 `targetWidth` 算 `desiredSize`，但 `putMem(url, pm)`）。
- 影响：同一封面先 480 宽（视频流，`VideoTab.ets:325`）解码、再 900 宽（播放器 poster，`VideoPlayer.ets:202`）请求时直接拿到 480 位图 → 海报发虚；先大后小则浪费内存。
- 建议：mem key 用 `url + '@' + targetWidth`（磁盘仍按 url 存原始字节，现状正确）。

**P2-32 【沿用 R2-P2-27】图片下载的 `Referer` 用 `Store.baseUrl()` 而不是当前解析出的站点**
- 证据：`ImageLoader.ets:264` `'Referer': Store.baseUrl() + '/'`；而真实内容域是 `SiteService.activeBase`（`SiteService.ets:67,75-77,130-135`）。
- 影响：`baseUrl` 已失效/是网关/是公告站（见 P2-24）时，图床防盗链可能 403 → 正文图全挂；`OfflineService.init` 早于 `Store.init`（`EntryAbility.ets:64-70`，`Store.init` 未 await）时还会用默认 base。
- 建议：改用 `SiteService.resolvedBase()`（`ImageLoader` ← `Store`/`SiteConfig` 已有依赖，`SiteService` 不依赖 `ImageLoader`，直接 import 安全），或由 `SiteService` 更新 `activeBase` 时写一份到 `AppStorage`。

**P2-33 【沿用 R2-P2-28，不在本轮改动面】`HttpCache` 超 80MB 全量清空**
- 证据：`HttpCache.ets:27-28`（`MAX_TOTAL_BYTES = 80MB`）、`:91-93` 超限直接 `HttpCache.clear()`（`:101-116` 删掉目录内全部文件）；`:89-90` 仍是「先 rename body 再 rename meta」，两次 rename 之间崩溃会留下「新 body + 旧 meta」的校验器错配。
- 影响：会连带删掉仍新鲜的页面（离线回退依赖它）；错配后条件请求会带着旧 ETag 去比新内容，命中 304 就返回了旧 body（罕见但会静默错内容）。
- 建议：按最旧优先删到 80MB×0.8，至少保留 24h 内条目；rename 顺序改成 meta 先、body 后（或整体写进同一临时目录再换）。

### 设置页

**P2-34 【新增】线路检测串行 8 路、无取消、无销毁保护**
- 证据：`SettingsPage.ets:71-90`：`for` 8 次 `await HttpClient.probe`（HEAD，6s/8s，`HttpClient.ets:268-294`）→ 最坏 80s+；`probing` 只防止重复点（`:72-75`），页面被 pop 后仍会 `this.latency = arr` 写状态（无 `disposed`）。
- 影响：菜单显示「检测中」期间只能干等（`titleBar` menu `isEnabled: !this.probing`，`:423-431`）；退出页面后仍有 8 个请求在跑。
- 建议：`Promise.all` 并发（或在 UI 上做成逐项刷新），加 `private disposed` 并在 `aboutToDisappear` 置位后跳过状态写入。
- 已修项（阳性确认）：`latency` 越界闪退确实修好了——`:76-80` 按 `Store.MIRRORS.length` 建数组，`:171` 又做 `index < this.latency.length` 双重保护；8 路 MIRRORS、5 个 Tab（`secY = [0,0,0,0,0]`，`:36`，页签 `:96-100`）与 ≤5 个 `onAreaChange` 一一对应。

### 测试 / 文档 / 发布

**P2-35 【沿用 R2-P2-30 / R2-P2-32 / 新增】文档与实现漂移（含 3 处「说反了」）**
- `README.md:350`「断言 16 项」—— 实跑 **15**（7 列表 + 4 详情 + 4 旧线路页）。
- `README.md:633`「详情请求禁用 HttpCache 的 24h 回退」—— **与实现相反**（P1-1）。
- `README.md:636`「可取消队列」—— 只对 `cancel(id)` 成立，`clearQueue` 不成立（P1-3）。
- `README.md:621`「旧『3 条线』页已下线」—— `tests/parse.test.mjs:100-115` 仍在测它，新路径无测试。
- `CHANGELOG.md:3` 顶部条目是 `[1.6.9] … 版本 1.6.9（versionCode 1000020）`，而工作区已是 **1.6.10 / 1000021** → 缺 1.6.10 条目（且版本号改动本身也没提交）。
- `docs/ratio-adaptation.md:16`「`playerFit` 默认 1……记忆」—— 代码默认 2 且不持久化（P2-16）。
- `docs/audit/BACKLOG.md:9` 把 MED-02（适应/拉伸文案颠倒）判为「SDK 核对为误判」，与 `PlayerEngine.ets:160-171` 的枚举映射不符（P2-17）。
- `tests/release.test.mjs:51-65` 只做字符串比对，不校验真实 HAP（P1-7）。
- 建议：把「文档承诺」纳入测试（README 的版本/入口/断言数与代码对齐），发布前跑一次 `scripts/ci.sh`。

## 4. 与第二轮对比

### 4.1 P0 / P1

| 第二轮编号 | 结论 | 本轮状态 | 证据 |
| --- | --- | --- | --- |
| P0-1 非 2xx 不短路 → 重试风暴 | 已修 | **已修（确认）** | `HttpClient.ets:74-76,95-97` 4xx/5xx 立即抛；`SiteService.ets:119` 种子 ≤10；实测 404 不再放大。残余转 P2-19（无时间预算） |
| P1-1 退出锁竖屏 | 已修 | **已修** | `PlayerPage.ets:101-103` 恢复 `AUTO_ROTATION`；`module.json5` 补 `orientation: auto_rotation` |
| P1-3 进详情不停播 + XComponent 同 id | 已修 | **已修** | `VideoTab.ets:274` `openDetail()` 先 `paused=true`；`VideoPlayer.ets:33` `mrds_video_<seq>` 实例级唯一；`DetailPage.ets:298-299,674-679` 内联 `inlinePaused` 联动 |
| P1-4 离线回退被 HttpCache 遮蔽 | 已修（当时判断） | **实际未修 → 本轮 P1-1** | `allowCacheFallback` 从未透传/从未传 false |
| P1-5 取消不中断运行中任务 | 部分 | **部分（`cancel` 已修、`clearQueue` 未修）→ 本轮 P1-3** | `OfflineService.ets:95-107` vs `:109-115` |
| P1-6 离线再次收藏写坏记录 | 未修 | **UI 层已挡、服务层未挡** | `DetailPage.ets:403-409` 挡住；`OfflineService.enqueue` 仍无防御 → P2-29 |
| P1-7 activeBase 被网关覆盖 | 未修 | **未修 → 本轮 P1-4** | `DomainResolver.ets:34` + `SiteConfig.ets:32-40` |
| P1-8 快速失败依赖英文串 | 主体已修 | **主体已修、残余在别处** | `HttpClient.ets:98-104` 按 `err.code`；`SiteService.ets:145` 仍按英文串 → P2-19 |
| P1-9 loadDetail 用请求前 base | 未修 | **未修 → 本轮 P1-5** | `SiteService.ets:384` vs `:386` |
| P1-10 CI 无 ArkTS 门禁 | 未修 | **恶化 → 本轮 P1-6** | `.github/` 整个被删；仅剩本机 `scripts/ci.sh` |

### 4.2 P2（沿用 / 已修 / 新引入）

| 第二轮 | 状态 | 本轮编号 |
| --- | --- | --- |
| P2-1 预取无去重 | 沿用 | P2-3 |
| P2-2 `loadMore` 无 token | 沿用 | P2-1 |
| P2-2′ `onPrepared` 不判 `paused` | 沿用 | P2-2 |
| P2-3 `aspect` 死状态 | **已修** | —（`VideoTab.ets:431` 已用） |
| P2-4 冷启动预取 | 部分（`active` 仍是死属性） | P1-2 + P2-10 |
| P2-5 封面绕过隐私模糊 | 沿用 | P2-4 |
| P2-6 `moveBy` 依赖 onChange | **已缓解** | —（`onAnimationStart` 提前更新 `index`，双击不再被吞） |
| P2-7 `setup()` 失败不释放 | 半修（VideoPlayer 已修） | P2-11 |
| P2-8 缓冲清错误 | 沿用 | P2-12 |
| P2-9 feed 内无重试 | 沿用 | P2-5 |
| P2-10 letterbox 观感 | 未动 | —（另一会话已用 `boxRatio` 0.62 + 模糊铺底处理竖屏，本轮不评价产品取舍） |
| P2-11 `onUrlChanged` 无 token | 沿用 | P2-9 |
| P2-12 控制条 Transparent | 沿用 | P2-13 |
| P2-13 手势内同步 display | 沿用 | P2-14 |
| P2-14 10s flush / `resume_` 膨胀 | 沿用 | P2-15 |
| P2-15 `playerFit` 无持久化 | 沿用 | P2-16 |
| P2-16 `count()` 多算 1 | 已修，但衍生新问题 | P2-29 |
| P2-17 队列非原子/同步写 | 沿用 | P2-30 |
| P2-18 单图 90s | 沿用 | P2-30 |
| P2-19 `gatewayTarget` 脆弱 | 沿用（已复现） | P2-21 |
| P2-20 `probeLinks` 关键字过滤 | 沿用（已复现） | P2-22 |
| P2-21 404 计入冷却 | 沿用 | P2-20 |
| P2-22 候选串行 | 半修（`probeLinks` 已并发，网关循环仍串行） | P2-23 |
| P2-23 SEEDS==MIRRORS | 沿用 + 新增「公告站当线路」 | P2-24 |
| P2-24 `listRules` 重复 / 死代码 | 沿用 | P2-28 |
| P2-25 `hasMore` 依赖 indexOf | 沿用（范围收窄） | P2-25 |
| P2-26 mem key 忽略 targetWidth | 沿用 | P2-31 |
| P2-27 图片 Referer 用 baseUrl | 沿用 | P2-32 |
| P2-28 HttpCache 80MB 全清 | 沿用 | P2-33 |
| P2-29 parser.json 无签名/无版本单调 | 沿用 + `routes` 扩大攻击面 | P2-27 |
| P2-30 文档漂移 | 沿用 + 新增 1.6.10 缺条目 | P2-35 |
| P2-31 死代码清单 | 部分（新增 `VideoTab.active` 死属性） | P1-2 |
| P2-32 `getImageInfoSync` 未捕获 | 沿用（`check arkts` 仍警告 `NetImage.ets:112`） | P2-31 附带 |

**本轮新引入 / 新发现**：P1-2（`active` 未接线）、P1-7（dist 三方不一致）、P1-8（`initWindow` 竞态）、P2-6（3 路播放器无降级）、P2-7（手势层阈值/起滑区）、P2-8（刷新后 index 脱钩）、P2-17（`fitMode` 枚举对调复核）、P2-18（`videoSizeChange` 未 off）、P2-26（parser.json 三处死配置）、P2-34（线路检测串行/无销毁保护）。

## 5. Top 5（按「收益 / 成本」排序）

| # | 项 | 改动量 | 理由 |
| --- | --- | --- | --- |
| 1 | **P1-1** 把 `allowCacheFallback` 接通（`SiteService.request` 透传给 `getPageCached`，`loadDetail` 传 `false`），并给 `Fetched` 加 `fromCache` | 3–6 行 | 1.6.9/1.6.10 对外承诺的「断网读离线」目前完全不成立；README/CHANGELOG 两处都在说反话，属于「已宣布修好但没修」 |
| 2 | **P1-2** 给 `VideoTab.active` 接 `@Watch` → 切 Tab/切后台暂停 | 5–8 行 | 用户切到首页后视频继续出声，第一观感级 bug；顺手让 `active` 不再是死属性 |
| 3 | **P1-3** `clearQueue()` 打取消标记 + 清理半成品目录 | ~10 行 | 「取消」现在等于「继续下完」，既烧流量又把用户以为取消的内容缓存上 |
| 4 | **P1-7** 用同一次构建重出 `dist/`，`release.test` 增加真实 HAP 哈希/文件名断言，发布前要求干净工作树 | 脚本 + 10 行测试 | 现在 `dist/` 里两份不同的「1.6.10」，而文档的上传命令指向错的那份；用户按页面提示校验会得到「不匹配」 |
| 5 | **P1-8 + P2-11** `initWindow()` 加 `disposed` 检查；`setup()` catch 里 release engine | 10 行 | 一次改掉「退回列表后整机横屏 + 常亮」和「反复起播失败泄漏原生播放器」两个生命周期坑 |

紧随其后：**P1-4**（`isGateway` 白名单一致性，2 行）、**P1-6**（把 `scripts/ci.sh` 挂 pre-push + 补 3 个 Node 单测）、**P1-5**（`loadDetail` 的 `base` 挪到请求后，1 行）；P2 里优先 **P2-2**（`onPrepared` 判 `paused`，1 行）、**P2-18**（`off('videoSizeChange')`，1 行）、**P2-4**（封面 `privateBlur`，2 行）。

## 6. 明确不建议改（本轮及近期）

1. **不要为了「跟手滑动」把整页推翻重写**：P2-7 的跟手化要么交给 `Swiper` 自身手势（配 `VideoPlayer` 的 `BLOCK_DESCENDANTS`），要么保持现在的手势层只调阈值（20→30、60→屏幕高度 12%）。先把 P1-2 修掉再谈手感。
2. **不要复用单个 AVPlayer 循环换源**（第二轮结论仍成立）：现在「邻居页预启动」已经是 3 实例，改成复用会引入 `setURL` 状态机 + surface 复用 + 解码器释放三件事，风险远大于收益。
3. **不要在 `VideoTab` 里恢复 `VideoPlayer` 的控制条**：`BLOCK_DESCENDANTS`（官方语义：自身与全部后代都不参与触摸测试）正是让全屏手势层工作的前提；暂停/详情/全屏已有独立按钮，横屏播放器页保留完整控制。
4. **不要移除 `addressFamily: ONLY_V4`**（`HttpClient.ets:191`）：这是为 CloudFront IPv6 TLS 重置留的规避，改动要先有真机对照数据。
5. **不要改 `HttpCache` 的「以 path 为 key」**：跨域轮换复用同一份内容是设计核心；换成 origin+path 会让换域即全失效。修 P2-33 时也只动淘汰策略。
6. **不要把 `OfflineService` 改成并发多 worker**：串行是有意的（避免几十张图同时打图床）；提速应做「单图超时 + 跳过失败 + 进度可见」（P2-30）。
7. **不要在 `ImageLoader.trim()` 里 release PixelMap**：注释已说明可见组件仍持有引用，强释放会白屏；要省内存走页面级 `releaseAll()`（目前仍是死代码，接线前先确认页面切换时机）。
8. **不要在 `VideoPlayer` 里彻底删掉「点击暂停」**：`VideoTab` 里它是死的（被 `BLOCK_DESCENDANTS` 屏蔽），但 `DetailPage.ets:292-300` 的内联播放器依赖它；要改就加 `interactive: boolean` 开关，别一刀切。
9. **不要顺手统一 `SEEDS` 与 `MIRRORS` 的顺序**：两者被 `tests/release.test.mjs`、`SiteHealth`、`SiteService` 多处依赖；只做「引用同一常量」这件事（P2-24），不要调顺序。
10. **不要立刻给 `parser.json` 上强签名**：现在没有密钥分发体系，强签名会让「远程修复」在签名缺失时整条回退链失效；先做版本单调 + host allowlist + 正则回溯黑名单（P2-27）。
11. **不要在没有真机内存曲线前调 `cachedCount`/预启动策略**（P2-6）：改成 0 会让切页回到「黑屏等首帧」，改成 2 会更糟；先测 3 台设备再定。
12. **不要动另一会话在途的视觉文件**（`Theme.ets`、`SymIcon.ets`、`HomeTab/SearchTab/MineTab/CategoryTab/PostCard/FeedList/ListPage`、`design/*`）：本报告只对其中 4 处功能改动（`DetailPage` 离线保护/inlinePaused、`VideoPlayer.boxRatio`、`PlayerEngine.onVideoSize`、版本号）给出结论，其余交叉修改只会制造冲突。

## 7. 建议的验证补丁（供实现方自测，不写入 App）

1. **缓存回退**：mock `HttpClient.once` 返回 200 一次、然后全部抛错；断言 `loadDetail` 在 `allowCacheFallback=false` 时**抛错**（当前会静默返回缓存），`DetailPage` 走 `OfflineService.load`。
2. **切 Tab 停播**：`VideoTab` 挂载 → 起播 → `active=false` → 断言 `paused===true` 且 `PlayerEngine.pause` 被调用 1 次（把 engine 换成可记录的 fake）。
3. **取消语义**：`enqueue` 后 300ms `clearQueue()`，断言 500ms 内不再有 `writeText` 调用、且 `offline/<id>` 被删除。
4. **种子预算**：把 `HttpClient.getPageCached` 注入「每次 sleep 2s 才失败」，断言 `request()` 在 15s 内抛错（当前最坏 9 分钟）。
5. **`isGateway` 一致性**：遍历 `SiteConfig.GATEWAYS`，断言 `isGateway(x) === true`（当前 mrds66/mrds.com 为 false）。
6. **发布一致性**：`assert sha256(dist/<versionName>.hap) === version.json.sha256`，并断言 `SHA256SUMS` 里的文件名以 `versionName` 结尾。
7. **方向恢复**：进入播放器前后各读一次 `window.getWindowProperties().orientation`（或断 `setPreferredOrientation` 调用序列），断言退出后与进入前一致；再测一次「进入后 50ms 内返回」。

---

**审查者**：code-audit3（Team code reviewer, round 3）
**日期**：2026-11-10
**只读声明**：本轮未修改 `MrdsApp/entry/src`、`tests/`、任何配置、CI 与 `dist/`；`git status` 中的其它改动均非本会话产生（归属见 §0.1）。本报告的写入路径仅有 `docs/review-round3/code-quality.md`。
