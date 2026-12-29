# 第四轮代码审查：视频手势/方向/线路/离线/下载搁置/1.6.10 发布

- 审查对象：`E:\workspace\mrds`，HarmonyOS ArkTS 客户端 `MrdsApp`（API 26 / target 26.0.0 / compatible 6.1.0(23) / `phone,tablet`）
- 代码基线：HEAD `f9094b0`（`style(type): 字距收敛为 3 档令牌`，2026-11-12 00:16:57）。**本轮工作区是干净的**（`git status --porcelain` 无输出）——上一轮那些「未提交改动」已全部提交，本轮不再需要按会话拆分归属，改为按提交归属（§0.2）。
- 版本：`app.json5` / `SiteConfig.APP_VERSION` / `version.json` / `dist/*` 全为 **1.6.10 / 1000021**；`dist/mrds-1.6.10.hap` = `mrds-latest.hap`，SHA-256 `518bc871…dff6`，1.45 MB。
- 证据方式：逐文件实读（39 个 `.ets` 全量过、重点文件逐行）、`node tests/*.mjs` 实跑、`devecocli check arkts` 实跑、`dist` 实际 SHA-256 复算 + HAP 内 `module.json`/`pack.info`/`ets/modules.abc` 字符串表解包核对、官方文档 `devecocli docs read` 取证、SDK `.d.ts` 直读核对枚举语义。
- 约束遵守：未改 App 源码、`tests/`、配置与 CI；本报告是本次唯一写入的文件。

## 0. 实跑结果

```
$ node tests/parse.test.mjs          → 15 项 ✓ ALL PASS
$ node tests/parser_rules.test.mjs   →  5 项 ✓ ALL PASS
$ node tests/release.test.mjs        → 11 项 ✓ ALL PASS
$ cd MrdsApp && devecocli check arkts
  No errors found in 39 file(s). Warnings (93). exit code 0
```

`check arkts` 的 93 条 warning 中，与本轮结论直接相关的新增部分：

| 位置 | 内容 | 对应条目 |
| --- | --- | --- |
| `PlayerEngine.ets:56/66/68/72` | `createAVPlayer` / `createMediaSourceWithDirectory` / `setMediaSource` may throw | P2-11 |
| `PlayerEngine.ets:144/150` | `play/pause` may throw | P2-11 |
| `VideoDownloadService.ets:34-35/168-170/318-330/349/467-478` | 同步文件 IO 与 `statSync` may throw（17 条） | P2-20 |
| `PlayerPage.ets:397/401` | `display.getDefaultDisplaySync()` may throw（沿用第三轮 391/395） | P2-15 |
| `SettingsPage.ets:44…354`（14 条） | `getPromptAction()`/`showDialog` may throw（含 `showDialog` 已废弃） | P2-22 |
| `DetailPage.ets:90/94/110` | `showToast` may throw | P0-1 / P2-12 附带 |

`devecocli build` 未执行（纯只读审查；`check arkts` 已覆盖 ArkTS 门禁；完整 build 会重写 `entry/build` 与 `dist/` 签名产物）。建议合并前由实现方跑一次 `bash scripts/ci.sh`。

## 0.1 结论摘要

| 等级 | 数量 | 说明 |
| --- | --- | --- |
| **P0** | **1** | 下载功能「搁置」时把**详情页内联播放器 + 「全屏」入口**一起用 `DOWNLOAD_ENABLED=false` 关掉了：详情页彻底不能看视频，只用视频流 Tab 的「全屏观看」还能进播放器。**该逻辑已随 1.6.10 发布包发出**（HAP 的 `modules.abc` 里能查到 `DOWNLOAD_ENABLED` 字符串）。 |
| **P1** | **7** | 1 条为本轮新引入的存储广播断链（`Store.bump()` 写在 `return` 之后，不可达）；1 条方向策略（退出播放器后全 App 反而变成跟随传感器）；1 条「72% 放行」未真正放行播放器底部控件；4 条为第三轮遗留（离线缓存回退未接线、`activeBase` 网关污染、`loadDetail` base 顺序、无 CI 门禁）。 |
| **P2** | **33** | 沿用 24 条、本轮新增 9 条（含下载搁置残留 4 条、发布文档 2 条、提交流程 1 条）。 |

**一句话结论**：这一轮把第三轮的 3 条 P1 真正修掉了（`VideoTab.active` 接线、`clearQueue` 取消、`initWindow` 竞态），`dist` 也恢复了自洽；但**「搁置下载」这一刀切到了详情页的视频播放**（P0-1），且「收藏后跨页刷新」的修复因为一行位置错误而失效（P1-1）。这两条都必须在 1.6.11 之前处理。

## 0.2 提交归属（本轮工作区干净，按提交划分）

| 提交 | 类型 | 与本轮结论的关系 |
| --- | --- | --- |
| `de0d8a2` 顺序读分片 / `9354879` 下载时抓 key、拷贝合并文件 / `3b7a911` `storeRev` / `29170b2` 暂停兜底+控件可点 | 功能 | 下载链路（已搁置）、P1-1、P2-1/P2-10 |
| `76154cb` shelve offline video download behind feature flag | 功能（搁置） | **P0-1 的引入提交**、P2-20 |
| `4e77a6b` 信息流 LazyForEach / `5bde320` 增量追加·线路检测并发·INDEX 锚点 | 性能 | P2-22（并发探测）、P2-24（FeedList 新增数据源） |
| `079e87d` 官方 300ms ease、滑动期间不再做数据操作 | 性能 | P2-1、P2-3（`onAnimationStart` 被移除） |
| `0eeeb73` 标为 `docs(baseline)` 却改了 `VideoTab` 布局（`height('72%')` 由它引入） | 流程问题 | P2-24（提交信息与内容不符） |
| `fdc1152` 标为「restrict swipe layer to top 72%」，实际只改了 `letterSpacing` 令牌（`git show` 可证：10 行里 8 行是 `T.track*`） | 流程问题 | 同上 |
| `16b47b8`/`0eeeb73` 基线截图、`0f08d64`/`f9094b0` 令牌、`078dec2` 清理脚本 | 文档/样式 | 无功能影响 |
| `f7b0ccc` `fix(orientation): lock app portrait and respect system rotation lock` | 方向 | P1-2 |

> 说明：`fdc1152` 的提交信息与内容不符不属于代码缺陷，但它导致「底部控件放行」这件事在评审时被误认为已完成——实际放行只做了一半（P1-3），记录在此以备追溯。

## 1. P0

### P0-1 详情页视频播放器 + 「全屏」入口被 `DOWNLOAD_ENABLED=false` 一起关掉（已随 1.6.10 发布）

**证据**

- `MrdsApp/entry/src/main/ets/common/SiteConfig.ets:9-10`：
  ```ts
  /** 离线视频下载暂时搁置：关闭入口与后台任务 */
  static readonly DOWNLOAD_ENABLED: boolean = false;
  ```
- `MrdsApp/entry/src/main/ets/pages/DetailPage.ets:334`（**这一行是内联播放器 + 「全屏」按钮的整块条件**）：
  ```ts
  if (SiteConfig.DOWNLOAD_ENABLED && this.detail.videoUrl.length > 0 && !this.offline) {
    Stack({ alignContent: Alignment.TopEnd }) {
      VideoPlayer({ url: …, poster: …, autoStart: Store.autoPlay(), paused: this.inlinePaused })
      Row() { … Text('全屏') … }.onClick(() => { this.openPlayer(); })   // :356-358
  ```
  同一个 patch（`git show 76154cb -- MrdsApp/.../DetailPage.ets`）把 `:334` 与 `:487`（下载按钮块）**两处**都加上了 `SiteConfig.DOWNLOAD_ENABLED &&`，但只有 `:487` 该加。
- `DetailPage.ets:107-121` `openPlayer()` 的**唯一**调用点是 `:357`（`grep -n "openPlayer("` 仅两处：定义 + 这一处），因此 `openPlayer` 与「全屏」入口一起变成不可达。
- `DetailPage.ets:528` 仍保留文案「本条内容以视频为主，可直接播放上方视频。」→ 指向一个不存在的播放器。
- `DetailPage.ets:362-378` 多视频选择条（`视频 1 / 视频 2`）**没有**被门控 → 点它只改 `activeVideo`，界面上什么都不会发生（死控件）。
- 发布包核对：`dist/mrds-latest.hap`（SHA-256 `518bc871…`，构建于 2026-11-12 00:15）的 `ets/modules.abc` 字符串表里存在 `DOWNLOAD_ENABLED`（偏移 176002）、`下载视频`（54298）、`导出视频到文件`（180923）→ **该门控确实在已发布的 1.6.10 里生效**。

**复现**

1. 安装 `dist/mrds-latest.hap`（1.6.10）。
2. 首页任意一条内容 → 进详情。
3. 现象：详情页顶部**没有播放器、没有「全屏」按钮**；正文第一条若是视频条目，只显示「本条内容以视频为主，可直接播放上方视频」；`videoUrls.length > 1` 时「视频 2」可点但无反应。
4. 唯一能看视频的路径只剩「视频」Tab（`VideoTab.openLandscape` → `Nav.push('player')`，`VideoTab.ets:279`），而它要求该条目在视频流列表里出现过。

**影响**：详情页视频能力（1.6.0 起的核心功能之一）在 1.6.10 上整体消失；对外文案还在提示「可直接播放」；对用户是「更新后详情页不会播了」。这是本轮唯一 P0。

**修复建议**（1 行）

```ts
// DetailPage.ets:334 —— 恢复内联播放器与「全屏」入口，只保留下载按钮的门控
if (this.detail.videoUrl.length > 0 && !this.offline) {
```
`:487` 的下载按钮块保持 `SiteConfig.DOWNLOAD_ENABLED &&` 不变。修完请顺带确认 `openPlayer()` 的 `videoDir` 分支（见 P2-11）在关闭态下不会取到空目录。

**置信度**：高（代码路径确定 + 发布包字符串核对）。

## 2. P1

### P1-1 `Store.toggleFavorite()` 的 `Store.bump()` 在 `return` 之后：收藏/取消收藏永远不广播（3b7a911 的目标未达成）

**证据**

- `MrdsApp/entry/src/main/ets/service/Store.ets:103-110`：`rev` + `bump()` → `AppStorage.setOrCreate('storeRev', rev)`。
- `Store.ets:125-146` `toggleFavorite()`：
  ```ts
  140:    if (Store.pref !== null) { … await Store.pref.flush(); }
  143:    }
  144:    return !existed;
  145:      Store.bump();      // ← 不可达
  146:  }
  ```
  其余 5 处 bump（`:160/182/191/215/224`）都在函数尾部、可达，但缩进多两格——是同一个脚本化 patch 插入的，只有 `toggleFavorite` 这一处插错了位置。
- 消费方只有 2 个：`MineTab.ets:25` `@StorageProp('storeRev') @Watch('onStoreChanged')`、`SearchTab.ets:13` 同款；`MineTab.onStoreChanged()` → `sync()` 重算 `favCount/histCount/favCovers/histCovers`（`MineTab.ets:32-52`）。
- 提交信息：`3b7a911 fix(store): 数据变更版本号，修复跨页清除后不刷新`。

**复现**

1. 我的页记下「收藏 N」。
2. 进任意详情点「收藏」（提示已收藏）。
3. 返回「我的」→ 数字与书架缩略图**不变**；点「清除浏览历史」却会立即刷新（因为 `clearHistory` 的 bump 可达）。

**影响**：收藏数/书架缩略图跨页不刷新，用户以为没收藏成功（或反过来：取消收藏后仍显示）；`storeRev` 机制形同虚设一半。

**修复建议**：把 `Store.bump();` 移到 `return !existed;` 之前；顺手把另外 5 处多两格的缩进改回，避免下次再被同名 patch 插错。建议加一行防呆：`check arkts` 不报不可达代码，可考虑在 `scripts/ci.sh` 里加 `grep -n "return .*;\s*$" -A1 | grep "Store.bump"` 之类的粗糙检查，或干脆把 bump 放进 `finally`。

**置信度**：高。

### P1-2 退出播放器后用 `USER_ROTATION_PORTRAIT`：之后全 App 变成「跟随传感器旋转」，与锁定竖屏的意图相反

**证据**

- `MrdsApp/entry/src/main/module.json5:39`：`"orientation": "portrait"`（`f7b0ccc fix(orientation): lock app portrait and respect system rotation lock`）。
- `pages/PlayerPage.ets:99-106`（`aboutToDisappear`）：
  ```ts
  103: this.win.setPreferredOrientation(window.Orientation.USER_ROTATION_PORTRAIT)
  ```
- 官方文档 `best-practices/best-practices/场景化开发/行业场景解决方案/影音娱乐/视频类应用横竖屏切换/视频类应用横竖屏切换` 的枚举表明确写：
  | 枚举 | 效果 |
  | --- | --- |
  | `USER_ROTATION_PORTRAIT`(13) | 调用时**临时旋转到竖屏，之后跟随传感器自动旋转**，受旋转锁定开关控制 |
  | `USER_ROTATION_LANDSCAPE`(14) | 调用时临时旋转到横屏，**之后跟随传感器自动旋转** |
  并补充「修改窗口显示方向时，窗口将保持最后一次设置的方向。即使页面跳转，窗口显示方向也不会改变」。
- `PlayerPage.ets:120-121` 进入时非横屏分支也用 `USER_ROTATION_PORTRAIT`；`toggleOrientation()`（`:325-332`，`setPreferredOrientation` 在 `:330`）同样用 `USER_ROTATION_*`。

**复现**

1. 冷启动 App（`orientation: portrait`，锁竖屏）→ 列表页转手机，界面不转。
2. 进播放器（竖屏入口）→ 返回。
3. 现象：此后**整个 App 跟随传感器旋转**（列表页、详情页都会横过来），直到杀进程；平板上更明显。若用户在播放器里点过「旋转」按钮再退出，同样进入这个状态。

**影响**：`f7b0ccc` 想实现的「锁定竖屏」只在首次进播放器之前成立；之后 App 变成可旋转应用，详情页/首页横屏布局没有专门适配（`FeedList` 只在 ≥720vp 时加侧边留白，见 `FeedList.ets:86-94`），会出现大面积留白与错位。

**修复建议**：退出时改用**固定方向**语义 `window.Orientation.PORTRAIT`（官方枚举：固定竖屏，不随传感器），与 `module.json5` 的 `portrait` 保持一致；播放器内「旋转」按钮切回竖屏时同理。若产品希望平板可旋转，则应把 `module.json5` 改成 `auto_rotation_restricted` 并用 `AUTO_ROTATION_RESTRICTED` 恢复，**不要**混用 `USER_ROTATION_*` 当恢复值。

**置信度**：高（官方文档枚举语义 + `setPreferredOrientation` 保持最后一次设置的说明）。

### P1-3 「手势层只覆盖上方 72%」没有真正放行播放器底部控件：底部信息覆盖层的命中区一直盖到屏幕底

**证据**

- 手势层：`view/VideoTab.ets:365-384`，`Row().width('100%').height('72%').position({x:0,y:0})` + `PanGesture(distance:20)`，松手 `|dy|>60` 才翻页。
- 当前页播放器：`VideoTab.ets:328` `.hitTestBehavior(i === this.index ? HitTestMode.Default : HitTestMode.None)`（`29170b2` 引入，意图是「让内建控件可点」）。
- 但 `VideoTab.ets:453-473` 的「底部信息」是**在手势层之后渲染的兄弟节点**（z 序在上），`.width('100%')` + `.padding({ left:18, right:18, bottom:96 })`，高度 ≈ 标题两行 + 作者 + 提示 + 96vp 内边距 ≈ 190vp，未设任何 `hitTestBehavior` → 按 ArkUI 默认命中语义（自身响应测试、阻塞兄弟节点），它在屏幕底部形成一条约 190vp 的**阻挡带**。
- 播放器自己的控制条在**屏幕最底部 40vp**：`view/VideoPlayer.ets:269-310`（`Column(){ Blank(); Row(…).height(40) }` 贴底）。这段正好落在上述阻挡带里。
- 也就是说：`height('72%')` 只让出了 72%~100% 这条区域给**Swiper/播放器**，但「底部信息」这层又把它盖回去了；真正能点到播放器控件的只有 72%~(100%-190vp) 之间那一条窄带——而播放器控件恰恰不在那儿。

**复现**

1. 视频 Tab 播放中，点屏幕右下角的播放/暂停图标、或拖动底部进度条。
2. 现象（预期）：点击被「底部信息」吞掉，控件无响应；上下滑动也起不了作用（手势层已不在该区域）。
3. 对照：点「暂停」按钮（左上 8%）与「全屏观看」（66%）都正常——它们在底部信息带之外。

**影响**：提交 `fdc1152`/`29170b2` 声称的「底部播放控件可用」实际没有达成；用户在视频页既不能拖进度也不能点播放器上的播放键，只能靠左上角按钮（可用但位置反直觉）。

**修复建议**：给「底部信息」Column 加 `.hitTestBehavior(HitTestMode.None)`（自身不参与命中、子节点仍可点，文字区照常），或在列上再抬 40vp（`bottom:96 → 136`）。若要把播放器控件也纳入手势体系，更彻底的做法见「不建议改」第 3 条。**必须在真机上点按确认后再关本条**（不同 API 版本的空白区命中策略有差异）。

**置信度**：中高（布局与 z 序确定；ArkUI 空白容器阻挡命中是该工程已经在手势层上踩过的坑，见 `DEV-PITFALLS.md` 与 `VideoTab.ets:369` 的 `0x01000000` 透明层写法）。

### P1-4 详情页仍然会回退 24h 缓存：`allowCacheFallback` 已透传，但没有任何调用方传 `false`

**证据**

- `service/SiteService.ets:83-84` 形参 `allowCacheFallback: boolean = true`；`:124-125` **已经把形参作为第 6 个实参传给 `HttpClient.getPageCached`**（第三轮的「死参数」问题修掉了）。
- 但四个调用点仍全部使用默认值：`:227`（loadHome）、`:236`（loadCategory）、`:251`（loadSearch）、**:386**（loadDetail，`SiteService.request(SiteService.pathOf(url))` 单参）。全仓库 `grep -n "allowCacheFallback"` 只命中声明与被透传那一行，**没有一处传 `false`**。
- `net/HttpClient.ets:147-152`：`cached !== null && allowFallback` 时返回缓存并伪装 200；`service/HttpCache.ets:27,42,53` 的回退窗口是 **24h**。
- `pages/DetailPage.ets:135-158`：只有 `SiteService.loadDetail` **抛异常**才走 `OfflineService.load(itemId)`。
- 文档仍在承诺：`docs/notes/features-and-compliance.md:72`「详情请求禁用 HttpCache 的 24h 回退，断网直接走 OfflineService 本地图文」。

**复现**：收藏一条内容（离线图片已落盘）→ 24h 内开飞行模式 → 从收藏进详情 → 命中 24h 旧 HTML → `loadDetail` 成功 → `offline=false` → 没有「离线内容」提示，正文图全部指向网络地址 → 满屏「点击重试」。与第三轮 P1-1 现象完全一致。

**影响**：离线图文作为 1.6.9 起的主打功能，主路径仍不通；`file://` 图片只有缓存过期/被清掉后才用到。

**修复建议**（1 行）：`SiteService.ets:386` 改为 `await SiteService.request(SiteService.pathOf(url), true, false)`；或让 `loadDetail` 先读 `OfflineService.has(id)` 渲染本地、再后台刷新。**同时**把 `docs/notes/features-and-compliance.md:72` 改成与实现一致的描述，避免下一轮再按文档验收。

**置信度**：高。

### P1-5 `activeBase` 仍可被官方网关钉住：`isGateway()` 白名单与 `GATEWAYS` 继续自相矛盾

**证据**

- `common/SiteConfig.ets:11-20`（MIRRORS）与 `:23-32`（SEEDS）是同一份 8 条；`:35-43`（GATEWAYS）**同样包含** `https://www.mrds66.com`、`https://mrds.com`。
- `service/DomainResolver.ets:31-48`：`isGateway()` 第 34 行对这两个 host 直接 `return false`（注释：「这些是直接内容站，不是网关」）。
- `service/SiteService.ets:130-135`：成功即 `origin !== activeBase` 时写 `activeBase`；`net/HttpClient.ets:187-189` 注释自证「`maxRedirects=0` 实测抛 2300047，保留 5 跳由系统跟随」→ `Fetched.url` 停留在请求时的种子。
- 结论链与第三轮一致：首屏从 `www.mrds66.com/` 成功后 `activeBase = https://www.mrds66.com`（网关）→ 之后每个请求先吃一跳。
- `DomainResolver.ets` 自 `2026-11-10 0:51` 起未再改动（mtime 可证），本轮没有触碰。

**影响**：换线策略退化为「每次先撞网关」；与 `CHANGELOG.md` 1.6.4「activeBase 不再锁定官方网关/镜像」相反。

**建议**：`isGateway()` 删除第 34 行的三个特判（或把这两条从 `SiteConfig.GATEWAYS` 移除），并让 `ulnvathjr` 不再被视为内容站（它是公告站，见 P2-19）。

**置信度**：高（矛盾在常量表里，可静态判定）。

### P1-6 `loadDetail()` 仍用「请求前」的 base 绝对化图片：换线成功后正文图仍指向旧域

**证据**：`service/SiteService.ets:383-386`
```ts
const base: string = SiteService.resolvedBase();                          // 384 先取
const html: string = await SiteService.request(SiteService.pathOf(url));  // 386 后请求（可能改 activeBase）
```
用到 base 的地方：`:440`（正文图 `HtmlUtil.abs`）、`:497`（cover）。对照 `parseList` 是**请求之后**才取 base（`:289`，请求在 `:227`）——同文件两种顺序，384 是漏改。

**影响**：旧线路 A 失效、detail 经种子 B 成功后，本次详情所有相对图片仍是 `https://A/...` → 正文图全挂；与 P1-4 的「满屏点击重试」外观一致，排障时互相掩盖。

**建议**：把 `const base` 移到 `await request(...)` 之后，或让 `request()` 返回 `{ html, base }`。

**置信度**：高（执行顺序确定）。

### P1-7 仍然没有任何门禁：`.github` 不存在，39 个文件 0 error / 93 warning 全靠人工看；本轮新增的 3 套逻辑零测试

**证据**

- `Test-Path .github` → false（第三轮报告已记录 `667461c` 删除 CI，本轮仍未恢复）。唯一门禁是 `scripts/ci.sh`（本机手动）。
- `tests/` 三个文件仍是第三轮的 15/5/11 项断言，`fixtures/` 仍是 5 份快照（`home/category/search/detail/route.html`，全部 2026-10-30）；**没有** `routes.test.mjs`、`offline.test.mjs`、视频流/手势/续播任何测试。
- 本轮新增/改写的逻辑全部无测试：`FeedRowsSource`（`view/FeedList.ets:13-60`，含 `syncRows` 的首条跳过规则 `:180-195`）、`Store.storeRev`（`service/Store.ets:104-110`）、`VideoDownloadService` 632 行（`service/VideoDownloadService.ets`）、`probeAll` 并发（`pages/SettingsPage.ets:72-101`）。
- 反过来，`parse.test.mjs:100-115` 仍在守护 `README`/`docs` 早已宣布下线的「3 条线路」中转页。

**影响**：P0-1 与 P1-1 都是「1 分钟就能被一个 Node 单测抓住」的类别（一个是条件表达式写错、一个是不可达语句）；纯人工评审已连续两轮漏掉同类问题。

**建议**（按性价比）：① 把 `scripts/ci.sh` 挂进 `pre-push`；② 新增 3 个 Node 单测（见 §7）；③ `release.test.mjs` 增加「源码里不得出现 `if (…ENABLED && <核心 UI 条件>)`」这类结构性断言不现实，改为**对 `dist` HAP 做字符串抽查**：断言 `DOWNLOAD_ENABLED` 相关 UI 块存在/不存在符合预期。

**置信度**：高。

## 3. P2

### 视频流 / 播放器

**P2-1 【沿用 R3-P2-2，且本轮语义更复杂】暂停信号在 `prepared` 之前无效：`onPrepared`/`onAutoStartChanged` 不看 `paused`/`globalPaused`**
- 证据：`view/VideoPlayer.ets:72-81` `applyPause()` 只在 `shouldPause && this.playing` 时才 `engine.pause()`；`:115-121` `onPrepared` 里 `if ((this.autoStart || this.wantPlay) …) engineRef.play()`；`:56-60` `onAutoStartChanged` 同样只判 `autoStart`。
- 影响：进入视频 Tab 后 1–2 秒内（HLS 还在 prepare）点「暂停」，`playing` 仍为 false → 不 pause；随后 `onPrepared` 照常起播，按钮文案已是「播放」→ 用户看到「按了暂停却开始播」。
- 建议：`onPrepared` 里改为 `if (!this.paused && !(this.bindGlobalPause && this.globalPaused) && this.autoStart) engineRef.play(); else this.pausedByProp = true;`，并让 `applyPause` 把 `pausedByProp` 置位不依赖 `playing`。

**P2-2 【沿用 R3-P2-1】`loadMore()` 无 token 守卫 + 任何失败都 `hasMore=false`**
- 证据：`view/VideoTab.ets:220-238`（`:226` 直接 `this.page++`，`:234-236` catch 里 `this.hasMore = false`）；对照 `view/FeedList.ets:131-177` 已有 `token !== this.seq` 的正确写法。
- 影响：刷新与翻页并发时页码错位；一次弱网失败后视频流永远停在第 1 页且无提示。
- 建议：进 token，`await` 后 `if (token !== this.seq) return;`；失败不写 `hasMore`。

**P2-3 【新增回归】`onAnimationStart` 被移除后，`moveBy()` 又回到「依赖 onChange 回写 index」**
- 证据：`view/VideoTab.ets:260-265`（`const target = this.index + delta`）；`Swiper` 现在只有 `.onChange(:357-359)`，没有 `onAnimationStart`（`079e87d` 移除，注释「滑动期间不做数据操作」）。
- 影响：在 300ms 动画期间连点「↑」，第二次仍以旧 `index` 计算 → 同一目标 → 第二次被吞（第三轮曾因 `onAnimationStart` 提前更新 index 而缓解，本轮回归）。
- 建议：`moveBy` 里先 `this.index = target` 再 `changeIndex(target)`，或在动画期间禁用箭头（`@State animating`）。

**P2-4 【沿用 R3-P2-3】预取与当前页加载无去重：同一详情会并发抓 2–3 次**
- 证据：`view/VideoTab.ets:190-191`（预取 +1/+2）与 `:176`（`prepare` 同 URL）、`:201-218`（`prefetch` 只看 `entry.loaded`）；`SiteService` 无 inflight 表（`DomainResolver.ets:77-79` 有同款写法可抄）。
- 建议：`SiteService` 加 `inflight: Map<path, Promise<string>>`。

**P2-5 【沿用 R3-P2-4】视频流封面仍绕过「封面隐私模糊」**
- 证据：`view/VideoTab.ets:335` `NetImage({ src, cover: true, targetWidth: 480 })` 未传 `privateBlur`；`view/VideoPlayer.ets:219` 的 poster 同样未传；`NetImage.ets:14,146,178` 依赖该参数，`PostCard.ets` 已传 `true`。
- 建议：两处补 `privateBlur: true`。

**P2-6 【沿用 R3-P2-6】同屏最多 3 个 AVPlayer + 3 个 Surface，无降级**
- 证据：`view/VideoTab.ets:354` `cachedCount(1)` + `:311-324`（只要有 URL 就建 `VideoPlayer`）+ `:209-218`/`VideoPlayer.ets:212-215`（`onLoad` 立即 `setup`）。
- 影响：低端机 3 路解码器常驻；`createAVPlayer` 失败只设 `failed`，不会退回「只给当前页建」。
- 建议：邻居页只预取详情、不预建播放器（按 `deviceInfo.memorySize` 决定 `cachedCount` 0/1）。需真机内存曲线，勿盲调。

**P2-7 【沿用 R3-P2-7 剩余部分】手势层无跟手位移、20vp 识别 + 60vp 阈值；底部约 190vp 不可起滑**
- 证据：`view/VideoTab.ets:370-383`；起滑盲区见 P1-3。
- 建议：阈值按屏高比例（如 12%）调，或交给 `Swiper` 自身手势（见「不建议改」3）。

**P2-8 【沿用 R3-P2-8，仍未闭环】「刷新」后 `this.index=0` 但没 `changeIndex(0)`**
- 证据：`view/VideoTab.ets:117-126`（`this.index = 0` + `ds.setItems([])`，无 `swiperCtl.changeIndex(0)`）。
- 说明：清空数据源大概率会把 Swiper 内部索引复位到 0，因此真实风险取决于实现；建议真机在第 3 条时点「刷新」验证一次再决定是否补。

**P2-9 【沿用 R3-P2-9】`onUrlChanged` 的 teardown/setup 可重叠（多视频切换）**
- 证据：`view/VideoPlayer.ets:42-54`（`teardown().then(() => this.setup())`，无 generation token）；`DetailPage.ets:362-378` 点「视频 N」只改 `activeVideo`。
- 建议：`const g = ++this.gen`，`teardown` 后 `if (g !== this.gen) return;`。

**P2-10 【新增】切回视频 Tab 会自动恢复播放（用户没点播放）**
- 证据：`view/VideoTab.ets:112-115` `onActiveChanged(){ this.paused = !this.active; }` → 回到 Tab 时 `paused=false` → `VideoPlayer.applyPause()`（`:77-80`）在 `pausedByProp` 为真时 `engine.play()`。
- 影响：手动暂停 → 切到首页 → 切回视频 Tab，声音自己响起来；与「尊重用户暂停」的直觉冲突。
- 建议：`onActiveChanged` 只处理 `active===false`（暂停），`active===true` 时保持原 `paused` 状态。

**P2-11 【新增，下载搁置残留 ①】`sourceDir`/`videoDir`/`loadDirectory` 整条离线播放链路是死代码，且 `VideoPlayer` 会「假加载」**
- 证据：`view/VideoPlayer.ets:16` `@Prop sourceDir`、`:43-45`/`:101-104` 都允许 `sourceDir` 非空即 `setup()`，但 `:156` 只 `await engine.load(this.url)` —— **从不使用 `sourceDir`**，URL 为空时 `AvPlayerEngine.load('')` 直接 return（`media/PlayerEngine.ets:52-55`）→ 无条件等不到 `prepared`，界面停在上传/转圈状态且无错误。
- `media/PlayerEngine.ets:29,61-73` `loadDirectory()` + `createMediaSourceWithDirectory` 全仓库**无调用方**（`grep` 只有定义与注释）；`pages/PlayerPage.ets:46,85,137` 的 `videoDir` 参数也**无人赋值**（`model/Nav.ets:28` 只有定义，`DetailPage.openPlayer` 没传）。
- 影响：三处「看起来支持离线视频」的入口全是空的；一旦有人把 `sourceDir` 接上，会得到「黑屏 + 无错误」而不是可诊断的失败。
- 建议：要么删除 `sourceDir`/`videoDir`/`loadDirectory`，要么在 `setup()` 里显式 `sourceDir.length > 0 ? engine.loadDirectory(sourceDir) : engine.load(url)`，并在两条路径都失败时设 `failed`。

**P2-12 【沿用 R3-P2-12】缓冲事件清空错误文案**
- 证据：`view/VideoPlayer.ets:141-143` `onBuffering: (active) => { this.failed = ''; }`（不看 `active`、不看是否已有错误）。
- 建议：`if (!active && this.failed.length === 0) return;` 或删除该行。

**P2-13 【沿用 R3-P2-18】`release()` 未 `off('videoSizeChange')`**
- 证据：`media/PlayerEngine.ets:91-95` 注册；`:196-207` 的 `off` 列了 `stateChange/timeUpdate/durationUpdate/bufferingUpdate/audioInterrupt/error`，独缺 `videoSizeChange`。
- 影响：释放后若再回调一次，会写已销毁组件的 `@State`（`VideoPlayer.ets:107-113`）。
- 建议：补一行 `p.off('videoSizeChange')`。

**P2-14 【沿用 R3-P2-11】`PlayerPage.setup()` 失败路径不释放已创建 engine**
- 证据：`pages/PlayerPage.ets:212-226`：`this.engine = engine` 后 `attach/load` 抛异常 → catch 只 `this.error=…; this.engine = null`，无 release（`VideoPlayer.ets:161-171` 已是对的写法，可对照）。
- 建议：catch 里 `const e2 = this.engine; this.engine = null; await e2?.release()`。

**P2-15 【沿用 R3-P2-14】手势回调里同步取屏幕尺寸**
- 证据：`pages/PlayerPage.ets:396-402`（`display.getDefaultDisplaySync()`），在 `onPanUpdate` 中被调用 2–3 次；`check arkts` 对 `:397/:401` 报警。
- 建议：`aboutToAppear` 缓存 `screenW/H`，`toggleOrientation` 时刷新。

**P2-16 【沿用 R3-P2-15】每 10 秒 `preferences.flush()` + `resume_<id>` 键无限增长**
- 证据：`pages/PlayerPage.ets:174-180`（`ms - lastSaved > 10000`）+ `service/Store.ets:260-266`；`resumeOf` 只读不删（`:253-258`）。
- 建议：只保留 `onPause/aboutToDisappear`（已有 `persistPosition`），播放中最多 60s 一次；键按最近 50 条淘汰。

**P2-17 【沿用 R3-P2-16】`playerFit` 只活在 AppStorage，文档写的「默认 1 / 记忆」两处都不对**
- 证据：`pages/PlayerPage.ets:39` `@StorageLink('playerFit') fitMode: number = 2`；全仓库仅此一处；无 `PersistentStorage`；`docs/ratio-adaptation.md:16` 仍写「默认 1……用户切换后记忆」。
- 建议：文档改「本次会话内记忆」，或 `PersistentStorage.persistProp('playerFit', 2)`。

**P2-18 【沿用 R3-P2-13】控制条 `HitTestMode.Transparent` 让「点控件」同时触发「收起控制条」**
- 证据：`pages/PlayerPage.ets:563` 与 `:572`（上下控制条均 `.hitTestBehavior(HitTestMode.Transparent)`）与 `:510-511`（手势层 `Row().onClick(() => this.toggleCtrl())`）；`toggleCtrl()` 在 `:336-346`。
- 建议：控制条改默认（`Block`/`BLOCK_DESCENDANTS`），「点空白收起」只给背景层。

### 线路 / 网络

**P2-19 【沿用 R3-P2-24 + 新增】`SEEDS` 与 `MIRRORS` 是同一份 8 条，且公告站 `anxiety.ulnvathjr.cc` 被当成可切换线路**
- 证据：`common/SiteConfig.ets:11-20` vs `:23-32` 逐项相同；`:14` 含 `https://anxiety.ulnvathjr.cc`；`pages/SettingsPage.ets:66-70` `switchLine()` 直接 `Store.setBase(url)`（不校验内容页）；`DomainResolver.ets:34` 又把它判为「非网关」。
- 影响：用户点「备用线路 2」会把 `baseUrl` 切到公告页（表现为「切了线路但没变化」）；`ImageLoader` 的 Referer 也跟着变（`ImageLoader.ets:264`）。
- 建议：`SEEDS` 引用 `MIRRORS`；把公告站从线路列表摘出，只留在 `routes.homeway`；`switchLine` 前 `probeContent` 一次。

**P2-20 【新增，下载搁置残留 ②】`VideoDownloadService` 632 行仍编进包体，且关闭后不会清理历史任务**
- 证据：`service/VideoDownloadService.ets` 全文仍被 `DetailPage.ets:3` import（`dlLabel/downloadVideo` 仍编译）；`entryability/EntryAbility.ets:70-72` `if (SiteConfig.DOWNLOAD_ENABLED) init(...)` → 关闭态下 `tasks.json`（`VideoDownloadService.ets:597-611`）与 `filesDir/videos/*` 不会被读取/清理；已注册到 `AVDownloaderManager` 的系统任务也不会被 `removeDownloadTask`（`:414-416` 只在 `remove()` 里）。
- 影响：包体 + 攻击面（含 `picker`/`cryptoFramework`/`http` 直连 key/分片下载逻辑）；从「曾开启」的构建升级上来的用户，磁盘/后台任务残留无人回收。
- 建议：关掉功能时把 `VideoDownloadService` 从 `DetailPage` 的 import 与调用点整段移除（而不是只跳过 init），并在 `init` 的第 0 步做一次「disabled 清理」：删 `tasks.json`、删 `videos/`、对残留 `taskId` 调 `removeDownloadTask`。

**P2-21 【沿用 R3-P2-19】种子预算有上限但没有「时间」预算；`blocked` 仍按英文串计数**
- 证据：`service/SiteService.ets:107-121`（`attempts > 10` 即断，无 deadline）；`:145-150`（`'Internal error' | 'imeout'` 子串）；`net/HttpClient.ets:42` 默认 10s/18s。
- 影响：对「连得上但不返回」的坏种子，单种子 ≈56s × 10 ≈ 9 分钟首屏。
- 建议：循环顶部 `if (Date.now() > deadline) break;`（15s），`blocked` 改判 `err.code`（与 `HttpClient.ets:98-104` 同一组码）。

**P2-22 【沿用 R3-P2-20】404/410 被计入 `reportFailure`，连续 3 条已删内容触发 60s 冷却**
- 证据：`service/SiteService.ets:138-144`；`service/DomainResolver.ets:121-128`。
- 建议：`HttpClient` 抛出带 `status` 的错误，`SiteService` 只对网络类计数。

**P2-23 【沿用 R3-P2-21/22/23】网关识别与候选收集仍脆弱**
- `net/HttpClient.ets:227-236` `gatewayTarget`：实测单引号 `href` → 空、>4000 字节 → 空（第三轮已复现，本轮代码未变）。
- `service/DomainResolver.ets:156-166` `probeLinks` 仍按 host 关键字（`mrds`/`ulnvathjr`）过滤 → `actual.*` 类内容域被丢。
- `DomainResolver.ets:197-255` `fetchRoutes` 失败不写 `resolvedAt`（无负缓存），网关循环仍串行。
- 建议：单/双引号 + `location.replace` 一起匹配、体积上限 20KB；按 `hostRank` 排序后前 5 个并发探测；失败写 30s 负缓存。

**P2-24 【沿用 R3-P2-26/27/28】远程配置与死代码**
- `service/ParserConfig.ets:71-75` 的 `detail.videoConfig`/`detail.videoUrl`、`search.next` 仍无调用方（`SiteService.videoUrlsOf` 用硬编码正则 `:265,:278`；搜索下一页硬编码 `:255`）→ 远程下发改不动视频与搜索分页。
- `ParserConfig.ets:206-228` `checkRoutes` 只校验 `startsWith('https://')`，`:131-152` `refresh()` 不比较 `version` 单调 → 远程 `routes` 可指向任意域。
- `SiteService.ets:290/310` `listRules` 取两次（内层遮蔽）；`:201-211` `checkContentHost` 仍无调用。
- 建议：视频/搜索规则接到 `ParserConfig`；`version` 严格递增才应用 + host allowlist；删死代码。

### 离线图文

**P2-25 【沿用 R3-P2-30】队列持久化非原子 + 同步 IO + 单图最坏 90s**
- 证据：`service/OfflineService.ets:254`（`writeText(tmp)`）与 `:250` 区段的 `unlinkSync(queue.json)` → `renameSync(tmp)`；`:396-400` 同步 `openSync/writeSync/closeSync`（`check arkts` 397-399 报警）；`service/ImageLoader.ets:258-300` 3 次重试 × 10s/20s。
- 建议：`renameSync(tmp, queue.json)` 覆盖（对齐 `HttpCache.ets:89-90` 的写法）；离线单图 1 次重试 + 8s 总超时，失败即跳过并在结尾提示「N 张未缓存」。

**P2-26 【沿用 R3-P2-29】`count()` 把「只有 `img/` 没有 `detail.json`」的半成品目录算成一条；`enqueue` 仍不拦 `file://` 源**
- 证据：`service/OfflineService.ets:316-323`（只跳 `queue.json`）；`:204-209`（`map` 为空也先写 `detail.json` 再 `return false`）；`:216-228` `collectImages` 无条件 push `detail.cover`（`:219`）。
- 说明：`clearQueue()` 现在会给运行中任务打取消标记（`:109-121`，本轮已修），但取消后留下的 `offline/<id>/img/*` 目录仍会被 `count()` 计入。
- 建议：`count()` 以 `detail.json` 是否存在为准；`enqueue` 拒绝 `file://` 源（或反查 `images[].src` 还原网络地址）；`map.length===0 && images.length>0` 时不写 `detail.json`。

**P2-27 【沿用 R3-P2-31/32】图片层两处老问题**
- `service/ImageLoader.ets:62-78` 内存缓存 key 只用 `url`，忽略 `targetWidth`（`:233-243` 按 targetWidth 解码）→ 同一封面先 480 后 900 会拿到小图。
- `ImageLoader.ets:264` `Referer` 用 `Store.baseUrl()` 而非 `SiteService.resolvedBase()` → base 失效/是网关/是公告站时图床可能 403。
- 建议：mem key 改 `url + '@' + targetWidth`；Referer 改 `SiteService.resolvedBase()`（无循环依赖）。

**P2-28 【沿用 R3-P2-33】`HttpCache` 超 80MB 全量清空，且 body/meta 重命名顺序仍为 body 先**
- 证据：`service/HttpCache.ets:89-93`（先 rename body/meta，再 `size()` 判断 → `clear()`）、`:27-28`。
- 建议：按最旧优先删到 80MB×0.8；`clear()` 保留 24h 内条目。

### 设置页 / 信息流

**P2-29 【本轮部分修复，剩余】线路检测已并发，但无「销毁保护」与耗时展示**
- 证据：`pages/SettingsPage.ets:72-101`（`Promise.all` + 每条回填 `可用/超时`）——**第三轮 P2-34 的串行问题已修**；但页面被 pop 后仍会写 `this.latency`（无 `disposed`），且只显示可用/超时、不显示 ms（`:86-96`）。
- 建议：`aboutToDisappear` 置 `disposed`，回调里跳过状态写入；需要排障时再回填耗时。

**P2-30 【新增，信息流 LazyForEach 的边界】`syncRows` 的首条剔除依赖「总数 == 本页条数」**
- 证据：`view/FeedList.ets:180-195`：追加分支 `this.rows.appendRows(this.items.length === added.length ? rows.slice(1) : rows)`；`this.items` 在 `:152-161` 已先合并，因此该等式只在「首屏」成立（而首屏走 `reset` 分支）。逻辑当前正确，但条件写得绕，后续若改成「先 syncRows 后合并 items」会静默把头条重复塞进懒加载行。
- 建议：把「是否首屏」作为显式参数传入（`syncRows(reset, added, firstPage)`），或用 `this.rows.totalCount() === 0` 判断。
- 另：`docs/feed-lazy.md` 的「后续」一节建议的 `onDataAdd` 已经实现（`FeedRowsSource.appendRows`），文档可更新。

### 发布 / 文档

**P2-31 【新增】1.6.10 的发布元数据整体是上一版的**：`CHANGELOG.md` **没有 1.6.10 条目**（`grep '1.6.10' CHANGELOG.md` 无命中，顶部仍是 `[1.6.9]`）；`version.json.notes` 与 `dist/release-notes.txt` 仍是 1.6.9/v2.10 的视觉改版文案（「图标全部改用系统符号…搜索改用官方 Search 组件」），完全没有本轮内容（视频流手势层、信息流 LazyForEach、线路检测并发、下载搁置、`storeRev`）；`version.json.releasedAt` 仍为 `2026-11-10`，而 HAP 实际构建于 `2026-11-12 00:15`。
- 影响：用户看到「1.6.10 = 上一版的说明」；出问题时无法按版本回溯。
- 建议：补 1.6.10 条目与 notes，并把 `releasedAt` 与构建日期对齐；`release.test.mjs` 增加「CHANGELOG 顶部版本 == `app.json5.versionName`」断言。

**P2-32 【新增/沿用】`docs/notes` 与实现不一致（3 处）**
- `docs/notes/features-and-compliance.md:72`「详情请求禁用 HttpCache 的 24h 回退」→ 与 P1-4 相反。
- 同文件 `:84`「视频层不接收触摸（`HitTestMode.None`）以保证滑动手势」→ 代码是当前页 `HitTestMode.Default`（`VideoTab.ets:328`），且 `FilterMode` 已由「不接收」改为「接收」。
- `docs/ratio-adaptation.md:16`「`playerFit` 默认 1……记忆」→ 代码默认 2 且不持久化（P2-17）。
- 建议：把这三处改到与代码一致；长期可把「文档承诺」纳入 `release.test.mjs`。

**P2-33 【新增，流程】两个提交信息与内容不符**
- `0eeeb73 docs(baseline): 复核视频页自动起播，更新基线说明` —— 实际引入了 `VideoTab.ets` 的 `height('72%')` 手势层（`git log -S"height('72%')"` 唯一命中）。
- `fdc1152 fix(video): restrict swipe layer to top 72% so bottom player controls work` —— 实际 10 行改动里 8 行是 `letterSpacing` 令牌替换（`git show fdc1152`），72% 在此前已存在。
- 影响：评审与回溯会被提交信息误导（本轮 P1-3 就是这么被「看起来已修」掩盖的）。
- 建议：改动与提交信息一一对应；样式令牌与布局逻辑分开提交。

## 4. 与第三轮对比

### 4.1 已修（确认）

| 第三轮 | 结论 | 证据 |
| --- | --- | --- |
| **P1-2** 视频 Tab 切走不停播（`active` 未接线） | **已修** | `VideoTab.ets:88` `@Prop @Watch('onActiveChanged') active`；`:112-115` 暂停；另加 `AppStorage('videoTabPaused')` + `VideoPlayer.ets:23,66-70` 兜底。残余：切回来会自动恢复播放（新增 P2-10） |
| **P1-3** `clearQueue` 不中断运行中任务 | **已修** | `OfflineService.ets:109-121` 清空前把每个 id 推入 `cancelled` |
| **P1-8** `PlayerPage.initWindow` 销毁后仍写窗口状态 | **已修** | `PlayerPage.ets:113-115` `if (this.disposed) return;` |
| **P1-7** `dist` 版本/文件名/hash 三方不一致 | **已修** | `dist/mrds-1.6.10.hap` = `mrds-latest.hap` = `SHA256SUMS` = `version.json` = `518bc871…`（实测）；HAP 内 `versionName 1.6.10/1000021`。残余：notes/CHANGELOG/releasedAt（P2-31） |
| **R2-P1-1** 退出播放器方向 | **按官方写法修好了一半** | `module.json5:39 orientation: portrait` + `setPreferredOrientation(USER_ROTATION_LANDSCAPE)` 正是官方《视频类应用横竖屏切换》的推荐组合；但恢复值选错（P1-2） |
| **P2-34**（R3）线路检测串行 | **已修** | `SettingsPage.ets:83-99` `Promise.all` |
| **R3-P2-17** `fitMode` 0/2 与 `VideoScaleType` 疑似对调 | **第三轮误判，撤回** | 见 §6 更正 |

### 4.2 未修（沿用）

| 第三轮 | 本轮编号 |
| --- | --- |
| P1-1 离线缓存回退未接线（`allowCacheFallback`） | **P1-4**（透传已修、传 `false` 未修） |
| P1-4 `activeBase` 网关污染 | P1-5 |
| P1-5 `loadDetail` base 顺序 | P1-6 |
| P1-6 无 CI 门禁 / 零测试 | P1-7 |
| P2-1 `loadMore` 无 token | P2-2 |
| P2-2 `onPrepared` 不判 `paused` | P2-1 |
| P2-3 预取无去重 | P2-4 |
| P2-4 封面无 `privateBlur` | P2-5 |
| P2-6 3 播放器并存 | P2-6 |
| P2-7 手势层阈值/起滑区 | P2-7 + **P1-3** |
| P2-8 刷新后 index | P2-8 |
| P2-9 `onUrlChanged` 无 token | P2-9 |
| P2-11 `PlayerPage.setup` 泄漏 | P2-14 |
| P2-12 缓冲清 error | P2-12 |
| P2-13 控制条 Transparent | P2-18 |
| P2-14 手势内同步 display | P2-15 |
| P2-15 resume 频率 | P2-16 |
| P2-16 `playerFit` | P2-17 |
| P2-18 `videoSizeChange` 未 off | P2-13 |
| P2-19 无时间预算 | P2-21 |
| P2-20 404 计入冷却 | P2-22 |
| P2-21/22/23 网关识别/候选/负缓存 | P2-23 |
| P2-24 线路表重复 | P2-19 |
| P2-26/27/28 死配置 + 远程面 + 死代码 | P2-24 |
| P2-29 离线半成品/enqueue 防御 | P2-26 |
| P2-30 队列原子性/单图超时 | P2-25 |
| P2-31/32 图片 mem key / Referer | P2-27 |
| P2-33 HttpCache 全清 | P2-28 |
| P2-35 文档漂移 | P2-32 |

### 4.3 本轮新引入 / 新发现

`P0-1`（下载搁置误伤详情页播放器）、`P1-1`（`Store.bump()` 不可达）、`P1-2`（恢复方向语义）、`P1-3`（底部覆盖层挡住控件）、`P2-3`（`onAnimationStart` 移除带来的连点丢步回归）、`P2-10`（切回 Tab 自动恢复播放）、`P2-11`/`P2-20`（下载搁置残留）、`P2-29`（设置页无销毁保护）、`P2-30`（`syncRows` 条件脆弱）、`P2-31`（1.6.10 发布元数据缺失）、`P2-32`（`docs/notes` 三处与实现相反）、`P2-33`（提交信息与内容不符）。

## 5. Top 5

| # | 项 | 改动量 | 理由 |
| --- | --- | --- | --- |
| 1 | **P0-1** 去掉 `DetailPage.ets:334` 上的 `SiteConfig.DOWNLOAD_ENABLED &&`（`:487` 保留） | **1 行** | 详情页视频 + 「全屏」入口已随 1.6.10 消失；一句条件就能恢复，且修复后需重出 1.6.11 |
| 2 | **P1-1** 把 `Store.bump()` 挪到 `return` 之前 | **1 行** | 收藏数/书架跨页不刷新，3b7a911 的目标完全没达成 |
| 3 | **P1-2** 退出/切竖屏改用 `window.Orientation.PORTRAIT` | 2 行 | 一次播放器访问后全 App 变可旋转，与 `f7b0ccc` 锁竖屏的意图相反（官方枚举语义已取证） |
| 4 | **P1-4** `SiteService.ets:386` 传 `allowCacheFallback=false`（并改文档） | 1–2 行 | 离线图文主路径至今不通，且文档/CHANGELOG 两处承诺已发两版 |
| 5 | **P1-3** 给「底部信息」Column 加 `hitTestBehavior(HitTestMode.None)` | 1 行 + 真机确认 | 「底部控件放行」只做了一半，播放器进度条/播放键仍点不到 |

紧随其后：**P1-5**（`isGateway` 白名单一致性，2 行）、**P1-6**（`base` 取值顺序，1 行）、**P1-7**（把 `scripts/ci.sh` 挂 pre-push + 补 3 个 Node 单测）；P2 里优先 **P2-1**（`onPrepared` 判 `paused`）、**P2-13**（`off('videoSizeChange')`）、**P2-31**（补 1.6.10 发布说明）。

## 6. 更正：第三轮 P2-17（`VideoScaleType` 语义）为误判，撤回

- 第三轮我按「FIT=保持比例适应 / SCALED_ASPECT=拉伸」推断 `fitMode` 的 0/2 与标签对调。**这是错的**。本机 SDK 定义（`D:\DevEco Studio\sdk\default\openharmony\ets\api\@ohos.multimedia.media.d.ts`，`enum VideoScaleType`）原文为：
  - `VIDEO_SCALE_TYPE_FIT = 0`：*Default mode. The video will be **stretched** to fit the window.*（拉伸铺满，不保比例）
  - `VIDEO_SCALE_TYPE_FIT_CROP = 1`：*Maintains the video's aspect ratio … longer side cropped.*（保比例填充+裁切）
  - `VIDEO_SCALE_TYPE_SCALED_ASPECT = 2`：*Maintains the video's aspect ratio … shorter side centered and unfilled parts left black.*（保比例适应，留黑边）
- 对照 `media/PlayerEngine.ets:179-190`：`1→FIT_CROP`、`0→FIT`、其它(2)→`SCALED_ASPECT`，与 `PlayerPage.ets:745` 的「2=适应 / 1=填充 / 0=拉伸」**完全一致**。
- 结论：**实现正确**，`docs/audit/BACKLOG.md:9` 当时以「SDK 核对为误判」关闭 MED-02 是对的；`docs/DEV-PITFALLS.md` §7 的记载也正确。第三轮报告 P2-17 建议「对调 0/2」请勿采纳。

## 7. 明确不建议改（本轮及近期）

1. **不要把 `module.json5` 的 `orientation` 改回 `auto_rotation`**：官方《视频类应用横竖屏切换》就是「启动时 `portrait` + 播放页 `setPreferredOrientation(USER_ROTATION_LANDSCAPE)`」的组合；要修的是恢复值（P1-2），不是启动策略。
2. **不要为 P2-7 把整页手势推翻重写**：先修 P1-3（覆盖层）与阈值，再考虑交给 `Swiper` 自身手势；`VideoPlayer` 的 `HitTestMode.Default`（`:328`）是「内建控件可点」的前提，改回 `BLOCK_DESCENDANTS` 会让播放器控件彻底不可点。
3. **不要在视频流里恢复播放器的完整控制条 + 手势**：那是详情页/横屏播放器的职责；feed 里保留「暂停 + 全屏 + 详情」三个按钮即可（与第三轮结论一致）。
4. **不要把 `VideoDownloadService` 直接删库**：离线视频方案（`AVDownloaderManager` + `loadDirectory`）已经跑通过，删掉等于重做；本轮只需按 P2-20 做「关闭态清理 + 摘掉 import」，保留实现等下一个版本开启。
5. **不要给 `VideoPlayer` 强行接 `sourceDir` 而不改 `setup()`**：P2-11 的根因是 `setup()` 只读 `url`；只传 `sourceDir` 会得到「黑屏无错误」，比现在更难排障。
6. **不要移除 `addressFamily: ONLY_V4`**（`HttpClient.ets:191`）：为 CloudFront IPv6 TLS 重置留的规避，需要真机对照数据才能动。
7. **不要改 `HttpCache` 的「以 path 为 key」**：跨域轮换复用同一份内容是设计核心；只改淘汰策略（P2-28）。
8. **不要把 `OfflineService` 改成并发 worker**：串行是有意的（避免几十张图同时打图床）；提速走「单图超时 + 跳过失败 + 进度可见」（P2-25）。
9. **不要在 `ImageLoader.trim()` 里 release PixelMap**：可见组件仍持有引用，强释放会白屏（历史结论）。
10. **不要在没有真机内存曲线前调 `cachedCount`/预启动策略**（P2-6）：改 0 会回到「切页黑屏等首帧」，改 2 更糟。
11. **不要马上给 `parser.json` 上强签名**：没有密钥分发体系，强签名会让「远程修复」整条失效；先做版本单调 + host allowlist（P2-24）。
12. **不要动 `dist/` 里历史 HAP**（1.6.0–1.6.9）：它们是回滚资产，本轮只需保证 1.6.10 的四件套一致（已一致）。

## 8. 建议的验证补丁（供实现方自测，不写入 App）

1. **P0-1 回归**：真机安装 1.6.11 后打开任一带视频的详情，断言「页面出现播放器 + 全屏牌」；再断言下载按钮与导出按钮**不出现**（`DOWNLOAD_ENABLED=false` 仍生效）。
2. **P1-1**：`toggleFavorite` 后断言 `AppStorage.get('storeRev')` 递增（把 `Store` 的 `pref` 注入成 stub 即可，无需真机）。
3. **P1-2**：进出播放器前后读 `win.getWindowProperties().orientation`；退出后在列表页旋转设备，断言窗口方向不变（用 `devecocli ui layout` 或截图比对）。
4. **P1-3**：`devecocli ui layout --format json` 取底部播放键节点的 bounds，断言与「底部信息」Column 的 bounds 不重叠；再点一次播放键，断言 `paused` 状态翻转。
5. **P1-4**：mock `HttpClient.once` 全失败 + 预置 `HttpCache` 记录，断言 `loadDetail` **抛错**（当前会返回缓存），`DetailPage` 走 `OfflineService.load`。
6. **P2-25**：`enqueue` 后 300ms `clearQueue()`，断言 500ms 内不再有 `writeText`、且 `offline/<id>` 被删。
7. **P2-31**：`release.test.mjs` 增加「CHANGELOG 顶部 `## [x]` == `versionName`」「`dist/<versionName>.hap` 真实 SHA == `version.json.sha256`」两条。
8. **P2-24**：遍历 `SiteConfig.GATEWAYS`，断言 `DomainResolver.isGateway(x) === true`（当前 `www.mrds66.com`/`mrds.com` 为 false）。

---

**审查者**：code-audit3（Team code reviewer, round 4）
**日期**：2026-11-12
**只读声明**：本轮未修改 `MrdsApp/entry/src`、`tests/`、任何配置、CI 与 `dist/`；工作区在审查前后均为干净（`git status --porcelain` 无输出）。本报告的唯一写入路径是 `docs/review-round4/code-quality.md`。
