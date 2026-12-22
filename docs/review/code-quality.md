# MrdsApp 代码质量深度审查

> 审查对象：`E:\workspace\mrds`（HarmonyOS ArkTS 客户端 MrdsApp，target API 26 / compatible 23）
> 审查日期：2026-11-03
> 审查方式：**逐文件实读**（31 个 `.ets` + 4 个构建/CI/测试脚本 + 3 份配置），所有结论带 `文件:行` 证据；不做任何 App 源码/配置/测试改动。

## 0. 方法与基线

| 项 | 命令 | 结果 |
| --- | --- | --- |
| 解析回归 | `node tests/parse.test.mjs` | 15 项 **ALL PASS** |
| 发布一致性 | `node tests/release.test.mjs` | 11 项 **ALL PASS** |
| ArkTS 静态检查 | `devecocli check arkts --project MrdsApp` | **0 error / 76 warning**（50× "Function may throw exceptions"、14× `showToast` deprecated、5× `showDialog` deprecated、4× `getContext` deprecated、3× 误报权限） |
| 官方口径核对 | `devecocli docs read "…/@ohos.net.http_(数据请求)"` | `maxRedirects` **默认 30 次，设 0 才是关闭重定向**（API 23+） |

覆盖文件：`SiteService / DomainResolver / HttpCache / ImageLoader / HttpClient / Store / Diag / UpdateService / Nav(×2) / Feedback / PlayerEngine / VideoPlayer / NetImage / FeedList / PostCard / HomeTab / CategoryTab / SearchTab / MineTab / ActionPill / HtmlUtil / Theme / SiteConfig / Models / Index / DetailPage / ListPage / CategoryPage / PlayerPage / SettingsPage / PrivacyPage / EntryAbility / EntryBackupAbility` + `build-profile×2 / module.json5 / app.json5 / router_map.json / backup_config.json / code-linter.json5 / hvigor-config.json5 / ci.yml / gen_dist.mjs / parse.test.mjs / release.test.mjs`。

### 结论摘要

| 级别 | 数量 | 一句话 |
| --- | --- | --- |
| **P0** | **3** | 1 处永久性 UI 卡死（加载态锁死）+ 2 处图像内存/并发风暴（PixelMap 从不释放、详情页一次性起 120 路图片请求）→ 都会表现为"用着用着崩/卡死" |
| **P1** | **15** | 网络重定向与 `activeBase` 逻辑互斥、更新链路零完整性校验、切换线路不生效、缓存同步 I/O 与半写坏档、播放器/定时器在页面销毁后继续跑、CI 无有效门禁、测试与实现已漂移 |
| **P2** | **31** | 分层倒挂与重复代码、死代码、错误分类过粗、选择器脆弱点、日志噪声、版本/签名/混淆配置 |

**没有发现**：明文 `http://` 硬编码残留、`127.0.0.1`/内网测试地址残留、`console.log`/`TODO`/`as any`/`@ts-ignore`、模块级循环 import（详见 §5「明确不建议改的部分」与 §4 说明）。

---

## 1. P0（会导致崩溃 / 数据错误 / 卡死）

### P0-1 `FeedList` 在请求在途时 `reload()` → `loading` 永久为 `true`，信息流卡死在骨架屏

- **证据**
  - `MrdsApp/entry/src/main/ets/view/FeedList.ets:41-53`：`reload()` 先 `seq++`、`items = []`，再 `await this.fetchNext(this.seq, true)`
  - `…/FeedList.ets:62-67`：`fetchNext()` 开头 `if (this.loading) return;` → 因为旧请求还在途，**新请求直接放弃**
  - `…/FeedList.ets:77-79`：旧请求回来时 `if (token !== this.seq) return;` → 提前退出
  - `…/FeedList.ets:97-103`：`finally` 里只有 `if (token === this.seq)` 才 `this.loading = false` → **旧请求的 token 已过期，`loading` 永远不会被复位**
  - `…/FeedList.ets:112-115`：`items.length === 0 && loading` → 一直渲染 `skeleton()`
- **影响 / 复现**
  1. 首页 → 「全部」→ 频道 A → 频道 B：第一次 `HomeTab.ets:92-96` 的 `if/else` 换分支会重建组件，**但 A→B 落在同一分支**，复用同一个 `FeedList` 实例、只改 `slug`，`@Watch` 触发 `reload()`；
  2. 或搜索页在结果还没回来时改关键词再提交（`SearchTab.ets:19-30`）；
  3. 或列表正在 `加载更多` 时下拉刷新（`…/FeedList.ets:165-171`）。
  复现后：骨架屏静止不动、下拉圈一直转、`loadMore` 与底部「重试」全部 `return`，**只有退出页面重建组件才能恢复**。弱网下命中率极高。
- **修复建议**：把「加载态」和「数据态」都做成 token 私有——`loading` 改为 `inFlightToken: number`；`reload()` 里先 `this.loading = false` 再发起；`finally` 无条件 `this.loading = false`（仅用 token 决定是否写 `items/error`）。
- **工作量**：S

### P0-2 `ImageLoader` 从不 `release()` PixelMap，LRU 只丢引用 → 原生内存单调增长，长时间浏览/图集必 OOM

- **证据**
  - `MrdsApp/entry/src/main/ets/service/ImageLoader.ets:17`：`MAX_MEM = 36` —— 上限是**条数**不是字节
  - `…/ImageLoader.ets:202-213`：`putMem()` 淘汰时只做 `this.mem.delete(old)`，**没有 `pm.release()`**
  - `…/ImageLoader.ets:130-140`：`decode()` 里 `createPixelMap()` 后从未 `release()`；`ImageSource` 也没有 `release()`
  - `…/ImageLoader.ets:27-37`：`init()` 只建目录，无内存预算/低内存回调（`onMemoryLevel` 未接入）
- **影响 / 复现**
  - `DetailPage` 以 `targetWidth: 1080` 请求（`DetailPage.ets:331`），按 4:5 封面比例 ARGB_8888 ≈ 1080×1350×4 ≈ **5.6 MB/张**；36 张上限 ≈ **200 MB**，`gallery` 用 1440 宽（`DetailPage.ets:533`）≈ **10 MB/张 → 360 MB**。
  - 被淘汰的 36 张之外还有所有历史 decode 的 PixelMap 都无人释放（靠 GC 回收 native 内存并不可靠），→ 浏览 3–5 个图集后 `OOM` / 被系统杀。
- **修复建议**：① 淘汰时 `pm.release()`（注意：仍被 `Image` 引用的图不能立即释放，建议改成「引用计数 + 页签级 clear」或改用 `Image` 组件自带的 `syncLoad`/`cachePolicy`）；② 预算改为字节（如 64 MB）而非条数；③ `ImageSource` 用完 `release()`；④ 在 `EntryAbility` 接 `onMemoryLevel` 触发 `ImageLoader.trim()`。
- **工作量**：M

### P0-3 详情页一次性实例化最多 120 个 `NetImage` → 120 路并发下载 + 120 次解码，内存/流量尖峰

- **证据**
  - `…/SiteService.ets:408-411`：`blocks` 上限 **120** 条
  - `…/DetailPage.ets:327-347`：`Column({ space: 18 })` + `ForEach(this.detail.blocks, … NetImage({ targetWidth: 1080 }))` —— `Column` **不是懒加载容器**，全部子组件立即创建
  - `…/view/NetImage.ets:21-23`：`aboutToAppear()` 立刻 `this.load()`
  - `…/service/ImageLoader.ets:47-63`：`load()` 只按 URL 去重，**没有任何并发闸门**
- **影响 / 复现**：打开任意多图内容（站点图集常见 30–120 张）→ 一次性发起几十上百个 HTTP 请求并同时 `createPixelMap`；弱网下首屏 10s+ 无内容，强网下与 P0-2 叠加直接 OOM。这也是"打开长图集就闪退"的最可能根因。
- **修复建议**：① 正文改用 `List + LazyForEach`（或 `LazyForEach` + 视口外回收）；② `ImageLoader` 加 3–4 的并发信号量；③ 首帧用 `targetWidth: 360` 占位，进入图集再换 1080/1440；④ 与 P0-2 一起改。
- **工作量**：M

---

## 2. P1（明显缺陷 / 高风险）

### P1-1 手动重定向与 `maxRedirects` 互斥：`Fetched.url` 记录的是**种子 URL**，`activeBase` 会锁到官方入口而不是真实内容域

- **证据**
  - `…/net/HttpClient.ets:180`：`maxRedirects: 5`（注释说"关闭自动重定向"，但官方 API 26 文档明确 `maxRedirects` 默认 30、**设 0 才是关闭**，见 §0 核对记录）
  - `…/HttpClient.ets:65-73`：手动处理 3xx 分支——在自动跟随生效时是**死代码**
  - `…/HttpClient.ets:87-88` + `:229-236`：返回 `new Fetched(current, …)`，`current` 始终是种子
  - `…/SiteService.ets:113-118`：`originOf(r.url)` 的结果直接写入 `activeBase` 并 `console.info`
  - `…/SiteService.ets:78-80`：下次请求把 `activeBase` 放在第一个 seed
- **影响 / 复现**：官方入口 301 → 真实内容域时，http 栈已跟随到内容域，但 `current` 仍是 `https://mrdsv4.com` → `activeBase` 错锁入口域；后果是**每次加载多一跳**、`HttpCache` 的 `meta.url` 记错（`HttpCache.ets:76`）、相对链接按入口域解析（当前图床是绝对地址所以没爆，站点一改相对地址就全裂）。复现：抓包看第一条 `/` 请求的 `redirectCount > 0`，再看 `console.info('active base -> …')` 打印的是入口域。
- **修复建议**：二选一——① `maxRedirects: 0` + 保留现有手动 3xx 逻辑（推荐，与注释一致）；② 保留自动跟随，但改用 `resp.redirectCount > 0` 时**不要**把 `originOf(current)` 当真实域，改从页面 `<link rel=canonical>`/`og:url` 或网关页解析结果取 origin。无论哪种，都要给 `activeBase` 加 scheme 校验（见 P1-2）。
- **工作量**：S

### P1-2 跟随任意 `Location` / 网关 `href`，无 host 白名单、允许 `http://` → 可被导向内网或明文通道

- **证据**
  - `…/HttpClient.ets:238-247`：`abs()` 接受 `http://` 与任意绝对地址/`//`
  - `…/HttpClient.ets:65-73`（3xx）、`:78-83`（网关页）、`:225`（`href="(https?://…)"`）
  - `…/SiteService.ets:113-119`：拿到 origin 后无任何后缀/方案校验就写入 `activeBase`
  - `…/module.json5:21-28`：仅申请 `INTERNET` + `GET_NETWORK_INFO`（即：可达任意地址）
- **影响 / 复现**：站点被接管、DNS 污染或网关页被注入时，一次 302 即可把客户端导向 `http://…`（明文）或 `127.0.0.1:xxxx` / 局域网地址（成为内网探测与 SSRF 的跳板），并把该 origin 固化成后续所有请求的 base。这不是理论风险：域名轮换机制本身就是"信任页面给的地址"。
- **修复建议**：把 `SiteConfig` 里已有的 `FALLBACK_SUFFIXES` / `SEEDS` 后缀集合升级为**允许清单**（host 必须以 `.coeeyore.cc` 等结尾），拒绝私网/回环 IP、拒绝非 443/80 端口，`http://` 一律升级为 `https://`；更新链路的 URL 同理（见 P1-3）。
- **工作量**：S

### P1-3 更新链路零完整性校验：不校验 SHA-256、不校验包名/签名，远端 URL 直接交给系统浏览器

- **证据**
  - `…/service/UpdateService.ets:5-10`：`UpdateInfo` 只有 `versionCode/versionName/url/notes` —— **没有 sha256 字段**
  - `…/UpdateService.ets:62-73`：只做 `info.versionCode > current` 比较
  - `…/pages/SettingsPage.ets:358-364`：`const want: Want = { action: 'ohos.want.action.viewData', uri: result.url }` → 任意 URI 直接 `startAbility`
  - `…/common/SiteConfig.ets:61-71`：4 个更新源（GitHub Release / raw / jsDelivr / **GitLab raw 兜底**），全部是"谁改谁生效"
  - `scripts/gen_dist.mjs:40-50`：产物**确实**写了 `sha256`，但客户端从不读取 —— 校验能力已具备、链路未闭合
- **影响 / 复现**：任一仓库/raw/CDN 账号被拿 → `version.json` 改成 `versionCode: 99999999` + 任意 HAP/任意 URI，全量用户走"检查更新 → 去下载"。中间人也可替换 `version.json`（`HttpClient` 只校验证书链，不校验内容签名）。
- **修复建议**：① `version.json` 增加 `sha256` + `size` + 对整包内容的**离线私钥签名**（客户端内置公钥验签）；② 下载到 `cacheDir` 后本地算 `sha256`/`size` 再校验，通过才引导安装；③ `url` 白名单（`https` + `github.com`/`gitlab.com` 域名 + `.hap` 后缀）；④ 移除 `FALLBACK_UPDATE_URL` 这种无签名兜底，或把它也纳入验签。
- **工作量**：M

### P1-4 隐私声明与备份配置冲突：`allowToBackupRestore: true`，隐私页却写"不上传、不备份"

- **证据**
  - `MrdsApp/entry/src/main/resources/base/profile/backup_config.json:2`：`"allowToBackupRestore": true`
  - `…/pages/PrivacyPage.ets:20`：「收藏、浏览历史、搜索记录、线路选择、**代理地址**、播放进度、诊断计数仅保存在本机应用沙箱…**不上传、不备份**这些数据」
  - `…/entrybackupability/EntryBackupAbility.ets:23-31`：模板实现，`onBackup/onRestore` 均为空 —— 没有做任何数据过滤
- **影响 / 复现**：开启系统云备份的设备上，`preferences`（收藏/历史/代理地址/播放进度）会被纳入备份，与隐私文本直接矛盾（合规风险，也是"代理配置泄漏到云端"的实际通道）。
- **修复建议**：`allowToBackupRestore` 改 `false`；若坚持备份，则隐私页如实描述，并在 `onBackup` 里用 `BackupExtensionAbility` 的 include/exclude 只放行必要项（图片/页面缓存本来就在 `cacheDir`，不会被备份）。
- **工作量**：S

### P1-5 「切换线路」实际不生效：只改 `Store.baseUrl`，不动 `SiteService.activeBase` 与缓存

- **证据**
  - `…/pages/SettingsPage.ets:54-57`：`switchLine()` 仅 `await Store.setBase(url)`
  - `…/SettingsPage.ets:38-41`：`autoDiscover()` 同样只 `setBase`
  - `…/SiteService.ets:66-70` + `:78-80`：`resolvedBase()` 与 `seeds[0]` **优先 `activeBase`**
  - `…/HttpCache.ets:41`：缓存 key 只有 path（跨域名复用）
- **影响 / 复现**：本会话内已经解析出 `activeBase` 后，用户点"备用线路 1" → 后续请求仍先打旧域；即使旧域不通，`getPageCached` 也可能直接回旧缓存 → 用户观感是"点了没反应/还是旧站"。必须杀进程重开才生效。
- **修复建议**：`Store.setBase()` 后调用新增的 `SiteService.resetActiveBase()`；`switchLine` 里可选 `HttpCache.clear()`（换站后旧页面的 ETag 无意义）；`SettingsPage` 给个"已切换，正在验证"的即时反馈（现在只说"返回首页下拉刷新"）。
- **工作量**：S

### P1-6 `HttpCache` 在 UI 线程做同步文件 I/O，且先写 meta 后写 body → 主线程卡顿 + 半写坏档

- **证据**
  - `…/service/HttpCache.ets:41-69`：`fs.accessSync` ×2、`fs.readTextSync`（meta）、`JSON.parse`、`fs.readTextSync`（body，页面可达数百 KB）
  - `…/HttpCache.ets:71-88`：`openSync/writeSync/closeSync` ×2，**先写 meta（含新 `savedAt`/`etag`）再写 body**
  - `…/net/HttpClient.ets:113`：`getPageCached()` 每次进入都先 `HttpCache.read()`
- **影响 / 复现**：每翻一页都在主线程做两次同步读（首屏更明显）；写入时若 body 写失败/进程被杀，meta 已是"新 ETag + 新时间"，body 却是**被 TRUNC 后的半截内容** → 下次条件请求 304 命中，返回半截 HTML → `parseList` 得到 0 条 → 触发 `Diag.parseEmptyPage`，用户看到"内容加载失败"。
- **修复建议**：① 改用 `fs.readText`/异步 API，或整体挪到 `TaskPool`；② 写入顺序：body 写 `*.tmp` → `rename` → 最后写 meta（原子提交）；③ 读时校验 body 含预期标记（如 `</html>`）与长度下限（现在是 `< 100` 就直接丢弃，太宽松）。
- **工作量**：M

### P1-7 缓存无上限/无淘汰，key 只有 path（跨域名复用）+ 32 位 FNV → 体积膨胀与串页风险

- **证据**
  - `…/HttpCache.ets:27`：只有 `MAX_FALLBACK_MS`（24h 回退）常量，**没有容量上限**
  - `…/HttpCache.ets:91-122`：只有手动 `clear()` / `size()`，无 LRU、无过期清理任务
  - `…/HttpCache.ets:124-131`、`:133-139`：32 位 FNV-1a 当文件名 → 理论上不同 path 可撞同一文件
  - `…/SiteService.ets:107`：`cacheKey = path`（如 `/archives/123/`），**不含域名/站点代际**
  - `…/ImageLoader.ets:233-235`、`:260-272`：图片磁盘缓存同样无上限、无淘汰（`init` 里也不清理）
- **影响 / 复现**：长期使用后 `cacheDir` 无界增长（图片是主要项）；域名轮换/换站后，同 path 命中旧站内容并按 24h 回退策略返回（`HttpClient.ets:140-145`），用户看到"已下架"的旧页面；hash 碰撞概率虽低但表现为"打开 A 详情显示 B 内容"。
- **修复建议**：① 记录 `cacheDir` 总量上限（如页面 20 MB / 图片 100 MB）+ 启动时按 `savedAt` 淘汰；② key 改为「站点代际 id + path」（换线路/换站时自增代际，自然隔离）；③ 文件名改用 64 位 hash 或 `encodeURIComponent(path)` 截断；④ 设置页补「清除图片缓存」（`ImageLoader` 目前根本没有 `clear()`）。
- **工作量**：M

### P1-8 `ImageLoader` 的 inflight/内存缓存键只有 URL，不含目标宽度 → 大图拿到小图，永久模糊

- **证据**
  - `…/ImageLoader.ets:47-63`：`inflight.set(url, task)`、键是 `url`
  - `…/ImageLoader.ets:202-213`：`mem` / `lru` 键也是 `url`
  - `…/ImageLoader.ets:130-140`：解码尺寸由**首次**调用方的 `targetWidth` 决定
- **影响 / 复现**：列表行卡先以 `targetWidth: 360` 加载封面（`PostCard.ets:148`），随后详情页以 1080 请求**同一 URL**（`DetailPage.ets:331`）→ 直接命中 360 宽 PixelMap → 详情大图糊；图集 1440（`DetailPage.ets:533`）同样退化。属稳定复现的视觉缺陷。
- **修复建议**：key 用 `url + '@' + 档位`（档位取 {360, 720, 1080, 1440}），或只缓存原始解码结果、按需 `scale`；配合 P0-2 的字节预算。
- **工作量**：S

### P1-9 播放器定时器与重试链在页面销毁后继续执行：`setState` 打到已销毁组件、`AVPlayer` 在失效 surface 上重建

- **证据**
  - `…/pages/PlayerPage.ets:56-57`：`hideTimer` / `osdTimer`
  - `…/PlayerPage.ets:82-93`：`aboutToDisappear()` 只做 `persistPosition/teardown/关常亮/竖屏`，**没有 `clearTimeout`**
  - `…/PlayerPage.ets:177-184`：`onError` 里 `this.teardown().then(() => setTimeout(() => this.setup(), 400))` —— 定时器 id 未保存、不可取消
  - `…/view/VideoPlayer.ets:33-43`：`teardown()` 是 async 但 `aboutToDisappear` 不 await
- **影响 / 复现**：播放出错 → 立刻返回上一页 → 400 ms 后在已销毁组件上 `setup()`：`surfaceId` 已失效、`AVPlayer` 重建后无人 release（叠加 P1-10）→ 黑屏/报错/解码器泄漏；`hideTimer` 4 s 后触发 `this.showCtrl = false` → ArkUI 报"组件已不在树上"。
- **修复建议**：`private retryTimer: number = -1` 并保存 id；`aboutToDisappear` 里统一 `clearTimeout(hideTimer/osdTimer/retryTimer)`；`setup()` 首行加 `if (this.destroyed) return;`（`destroyed` 在 `aboutToDisappear` 置位）；`teardown()` 用 `void` 显式丢弃并确保 `release()` 完成。
- **工作量**：S

### P1-10 `AvPlayerEngine` 失败路径不释放：`load()` 抛错时 player 已创建却无人 `release()`，回调还能打到已释放实例

- **证据**
  - `…/media/PlayerEngine.ets:47-52`：`this.player = p` 在 `p.url = url` **之前**；后续任一 `on(...)` 抛错都会留下已创建的 player
  - `…/PlayerEngine.ets:53-66`：`stateChange` 回调里 `p.prepare()` 无 `catch`；页面销毁后回调仍可能触发 `prepare`
  - `…/media/PlayerEngine.ets:142-158`：`release()` 只在正常路径被调用
  - `…/view/VideoPlayer.ets:95-100`、`…/pages/PlayerPage.ets:198-202`：`catch` 里只 `this.engine = null`，**不调用 `engine.release()`**
- **影响 / 复现**：HLS 源 523/解密失败时连续重试（README 说明会重试 2 次）→ 每次失败泄漏一个 `AVPlayer`；硬件解码器实例数有限，多次失败后**后续所有视频黑屏**且只能杀进程。另外 `prepare()` 的 rejection 未被捕获（未处理 Promise）。
- **修复建议**：`load()` 整体 `try/catch`，失败时 `await this.release()` 再抛；页面 `catch` 里 `engine.release()`；`prepare()` 加 `.catch()`；`release()` 前先 `off` 已在做（`:146-152`），但 `release()` 后要把 `surfaceId` 清空。
- **工作量**：S

### P1-11 页面销毁后写 `@State`：`DetailPage.load()` / `NetImage.load()` 无取消信号

- **证据**
  - `…/pages/DetailPage.ets:66-83`：`await SiteService.loadDetail()` 之后直接 `this.detail = d; this.loading = false;`
  - `…/view/NetImage.ets:25-41`：`await ImageLoader.load()` 之后 `this.pm = pm` / `this.failed = true`
  - 全仓无 `aboutToReuse`/销毁标志/取消令牌（`grep onBackPressed|onWillPop|aboutToReuse` → 0 命中）
- **影响 / 复现**：弱网下进入详情后立即返回 → 请求仍在跑，返回后写已销毁组件的状态（ArkUI 会打印组件树告警，偶发状态错乱）；图片仍继续下载/解码，浪费带宽与内存并加剧 P0-2。
- **修复建议**：组件内 `private alive: boolean = true`，`aboutToDisappear()` 置 `false`，`await` 后判空再写；`ImageLoader.load()` 增加 `cancel(url)` 或返回可取消句柄（弱引用回调）。
- **工作量**：S

### P1-12 图集覆盖层与播放器锁定态没有返回拦截：系统返回手势直接退到上一页

- **证据**
  - `…/pages/DetailPage.ets:388-390`：`if (this.showGallery) { this.galleryView() }` —— 只是页面内 `Stack` 覆盖
  - `…/pages/DetailPage.ets:433-456`：`onReady/onShown/onHidden` 都有，**唯独没有 `onBackPressed`**
  - `…/pages/PlayerPage.ets:553-572`：锁定态只有解锁按钮，无返回拦截
  - `docs/hds-navigation-migration.md:82`：文档已写明"播放器页需要拦截时再实现"（未实现）
- **影响 / 复现**：全屏看图中侧滑/返回 → 整页退出回到列表（而非关闭图集），用户丢失阅读位置；播放器锁定防误触的意义也被返回键绕过。
- **修复建议**：`DetailPage` 的 `HdsNavDestination` 加 `.onBackPressed(() => { if (this.showGallery) { this.showGallery = false; return true; } return false; })`；`PlayerPage` 同理（`locked` 时先解锁并 `return true`，横屏时先转竖屏）。
- **工作量**：S

### P1-13 `Store.init()` 未 await 就 `loadContent`：首帧读到默认值 → 18+ 门闪烁、首屏走错线路

- **证据**
  - `…/entryability/EntryAbility.ets:58-75`：`Store.init(this.context).then(...)` **没有 await**，紧接着 `windowStage.loadContent('pages/Index', ...)`
  - `…/service/Store.ets:32-44`：`blurCover/autoPlay/ageAccepted/baseUrl/proxy*` 全部在异步初始化完成后才写 `AppStorage`
  - `…/pages/Index.ets:19`、`:95-97`：`@StorageProp('ageAccepted')` 初值 `false` → 直接用 `ageGate()` 覆盖整屏
  - `…/entryability/EntryAbility.ets:22`：`onCreate` 里只预置了 `baseUrl = DEFAULT_BASE`
- **影响 / 复现**：已同意过年龄声明的用户每次冷启动都会看到 18+ 门闪一下（且此时用户点"我已满 18"会重复写盘）；首屏 `FeedList.aboutToAppear → reload()` 在 `Store` 就绪前发出，用的是 `DEFAULT_BASE` 而不是用户选择的线路；`blurCover` 也可能先渲染成"未打码"再变模糊（隐私相关，封面闪现）。
- **修复建议**：`onWindowStageCreate` 改为 `await Store.init(...)`（与 `Diag.init`）完成后再 `loadContent`；或在 `Index` 增加 `@StorageProp('storeReady')`，未就绪时渲染同一张启动占位而不是 18+ 门。
- **工作量**：S

### P1-14 CI 无有效门禁：`harmony-build` 作业只 `Write-Host`，**ArkTS 检查与构建全被注释**

- **证据**
  - `…/.github/workflows/ci.yml:24-36`：runner 为 `[self-hosted, windows, harmonyos]`，步骤里 `# cd MrdsApp` / `# devecocli check arkts` / `# devecocli build` 全部注释，只剩一句 echo
  - `…/ci.yml:5-22`：`parser-tests` 只跑两个 node 脚本
  - `…/MrdsApp/code-linter.json5:1-29`：配置了 `@security/*` 规则，但**没有任何 job 执行 lint**
- **影响 / 复现**：ArkTS 编译错误、ArkUI 破坏性改动（如 `HdsNavDestination.titleBar` 结构）无法被 CI 拦住；自建 runner 在 fork/PR 上会永久排队，PR 检查卡死。
- **修复建议**：把 `check arkts` 落在可获取的 runner（容器镜像或带 SDK 的 self-hosted + `if:` 条件收窄到主仓）；至少让 `parser-tests` + `release.test.mjs` 成为分支保护必需检查；构建作业加 `if: github.repository == 'lujih/mrds-harmony'` 并显式 `continue-on-error` 说明，避免 PR 悬挂。
- **工作量**：S

### P1-15 解析测试与真实实现已漂移，"等价实现"不成立 → 站点改版时测试照绿、App 白屏

- **证据**（测试自称等价，实际不同）
  - `tests/parse.test.mjs:50-78` vs `…/service/SiteService.ets:233-313`：测试**缺少** `data-bg` 封面兜底（`SiteService.ets:268-270`）、缺少 `title.length === 0 && dateIso.length === 0` 跳过（`:287-289`）、缺少 `items.length >= 60` 与 `HtmlUtil.abs` 绝对化
  - `tests/parse.test.mjs:81-96` vs `…/SiteService.ets:347-411`：测试用 `pick(html,'itemprop="articleBody"([\s\S]*)')` 一把梭；实现是 `sliceFrom` + 广告/iframe/style 剔除 + `img`/`p` **按位置排序合并** + 40000 截断 —— 两者对"正文顺序、图片过滤、噪声段落"的结论完全不同
  - `tests/parse.test.mjs:99-108` vs `…/DomainResolver.ets:110-157`：测试只验后缀提取，未覆盖候选拼装（`actual./adviser./bear.`）、`probeContent`、TTL/冷却
- **影响 / 复现**：站点把封面从 `loadBannerDirect` 换成 `data-bg`（实现支持、测试不覆盖）时用例不会变红；正文加了 `content-tabs` 分割（实现会截断、测试不会）时也不会变红。README §13.3 承诺的"测试先红"不成立。
- **修复建议**：把纯解析函数抽到不依赖 ArkTS 的模块（`parser/*.mjs` 或 `.ets` + 编译产物），测试**直接 import 同一份实现**；补齐 `data-config` 双引号、空页、`hasMore` 分页、跨页去重用例。注意保持 `datasource/parser` 与 UI 解耦。
- **工作量**：M

---

## 3. P2（改进项）

### 3.1 架构分层与耦合

| # | 问题 | 证据 | 建议 | 量 |
| --- | --- | --- | --- | --- |
| P2-1 | **网络层反向依赖业务层**：`HttpClient` 引 `Store`（读 baseUrl/proxy）与 `Diag`；`ImageLoader` 也引 `Store`。代理构造代码重复 3 处 | `net/HttpClient.ets:4`、`:184-191`、`:269-276`；`service/ImageLoader.ets:8`、`:166-173` | 抽出 `service/NetEnv.ets`（`baseUrl/proxy/ua/ipv4`），由 `EntryAbility` 注入；`HttpClient` 只依赖 NetEnv 与 `HttpCache` | M |
| P2-2 | **service 层依赖 UI 主题**：`SiteService` 为了 `Fmt.duration` 引入 `common/Theme` | `service/SiteService.ets:7`、`:432` | 把 `Fmt.duration` 挪到 `common/Format.ets`（纯函数），Theme 只管视觉令牌 | S |
| P2-3 | **两个同名 `Nav` 模块**（`model/Nav.ets` 放参数、`service/Nav.ets` 放栈），易误 import；路由栈是进程级静态 | `model/Nav.ets:1-26`、`service/Nav.ets:7-17` | 参数改名 `model/RouteParams.ets`；`Nav.stack` 改为由 `Index` 经 `@Provide` 传递，避免多窗口/多实例串栈 | S |
| P2-4 | 详情页参数注入有**两条路径**（`aboutToAppear` + `onReady`），字段赋值重复 6 行 | `pages/DetailPage.ets:42-51`、`:435-450` | 收敛到一个 `applyParams(p: DetailParams)`，两条路径都调它 | S |
| P2-5 | 死代码：`SiteService.checkContentHost` / `categoryName`、`Models.emptyItem`、`Fmt.compact/dayOnly`、`DomainResolver.inCooldown`、`Nav.size`、`FeedList.refreshAll`、`MineTab.loadVersion`、`Theme` 中 `blockGap/listBottom/tabBarH/cardGap/radiusS/accentSoft/kickerTrack` 均无引用 | `SiteService.ets:179`、`:191`；`Models.ets:58`；`Theme.ets:54/58/60/61/66/44/81`、`:127`、`:104`；`DomainResolver.ets:99`；`Nav.ets:25`；`FeedList.ets:37`；`MineTab.ets:26` | 删除或接入；`loadVersion` 应真正调用（见 P2-10） | S |
| P2-6 | 未使用 import；`SettingsPage` 自带 `Fmt2.pad` 重复实现 `Fmt.pad2` | `view/PostCard.ets:1`（`router`）；`pages/SettingsPage.ets:453-457` | 清 import；统一用 `Fmt.pad2` | S |

### 3.2 并发与生命周期

| # | 问题 | 证据 | 建议 | 量 |
| --- | --- | --- | --- | --- |
| P2-7 | 图片下载对 **404/403 也重试 3 次**，且每次失败后 `sleep`；叠加 `NetImage` 的"点击重试"→ 单图最多 6 次请求 | `ImageLoader.ets:148-190`、`NetImage.ets:103-108` | 只对网络类错误重试；4xx 直接失败并标记 | S |
| P2-8 | 播放器三个"退出副作用"未复位：亮度手势改了窗口亮度但退出不还原；退出强制 `PORTRAIT`（覆盖应用级 `AUTO_ROTATION`）；进后台不停播 | `PlayerPage.ets:413-421`、`:89-91`、`:95-115`；`EntryAbility.ets` 无 `onBackground` 暂停 | 记录进入时亮度并在 `aboutToDisappear` 还原；退出时恢复 `AUTO_ROTATION`；`onBackground` 里 `pause()` | S |
| P2-9 | 分页合并**无跨页去重**，`ForEach` 用 `item.id` 作 key → 站点重复条目会产生重复 key | `FeedList.ets:84-89`、`:142-146`；`SiteService.ets:236-252`（`seen` 仅本页） | 合并时按 id 去重 | S |
| P2-10 | 版本号**硬编码且 `loadVersion()` 从未调用** → 发版忘记改字符串就显示旧版本 | `MineTab.ets:20`、`:26-33`（无调用点） | `aboutToAppear` 里调 `loadVersion()`，去掉硬编码兜底 | S |
| P2-11 | 历史列表左滑「移除」是空操作（只弹"可在右上角一键清空"） | `pages/ListPage.ets:252-266` | 要么实现单条删除（`Store.removeHistory(id)`），要么去掉左滑按钮 | S |
| P2-12 | `NetImage` 的 `@Prop src` 变化不重新加载；详情 `ForEach` key 用 `index+kind` → 重试/换内容后复用旧图 | `NetImage.ets:21-23`（无 `@Watch('src')`）；`DetailPage.ets:346` | 加 `@Watch` 重新 `load()`；key 改用 `src` 或 `src+index` | S |

### 3.3 缓存

| # | 问题 | 证据 | 建议 | 量 |
| --- | --- | --- | --- | --- |
| P2-13 | 设置页「清除页面缓存」只清 `HttpCache`，**不清图片缓存**，且 `ImageLoader` 无 `clear()` | `SettingsPage.ets:255-262`；`ImageLoader.ets` 全文无 clear | 补 `ImageLoader.clear()` 并在同一入口清理，提示里分开显示两类体积 | S |
| P2-14 | `HttpCache.size()` 在 UI 线程 `listFileSync` + 逐文件 `statSync` | `HttpCache.ets:108-122`；调用点 `SettingsPage.ets:256` | 缓存总字节数到内存（写时累加），或异步统计 | S |
| P2-15 | 24h 离线回退**不校验内容仍是内容页**，可能是早期的 SEO 门页/已下线页 | `HttpClient.ets:140-145`；`HttpCache.ets:41-69` | 回退前跑 `accept()` 校验，并在 UI 标「离线缓存」 | S |

### 3.4 网络

| # | 问题 | 证据 | 建议 | 量 |
| --- | --- | --- | --- | --- |
| P2-16 | 错误分类过粗：非 2xx 统一 `'HTTP ' + code`，无网络不可用/证书错误/超时区分，UI 只能原样展示 | `HttpClient.ets:74-76`；`SiteService.ets:120-131` | 建立 `NetError{kind, code, message}`（offline/tls/http/parse），UI 按 kind 给不同文案与动作 | M |
| P2-17 | 用英文字符串子串判断 TLS 重置：`lastError.indexOf('Internal error')`、`indexOf('imeout')` —— 系统文案本地化/改版即失效 | `HttpClient.ets:95`；`SiteService.ets:123-124` | 改用 `err.code`（2300999/2300060/2300047/2300028，`Diag.ets:37-41` 已有分类表） | S |
| P2-18 | 代理不支持用户名/密码（API 22+ 的 `HttpProxy.username/password` 未用），且无"测试代理"按钮；host 不做合法性校验 | `HttpClient.ets:185-189`；`ImageLoader.ets:166-173`；`SettingsPage.ets:185-230` | 增加可选凭据（存 preferences 时可考虑加密）、host 正则校验、一键连通性测试 | M |
| P2-19 | 无请求合并：多个页面/组件同时请求同一 URL 会重复下载（`DomainResolver.routes()` 有 inflight 去重，`HttpClient` 没有） | `HttpClient.ets:40-43`、`:111-148`；对比 `DomainResolver.ets:48-58` | 在 `HttpClient.getPageCached` 加 `Map<url, Promise<Fetched>>` 去重 | S |

### 3.5 解析健壮性

| # | 问题 | 证据 | 建议 | 量 |
| --- | --- | --- | --- | --- |
| P2-20 | `hasMore` 用 `html.indexOf(nextPath) >= 0`：站点换翻页链接格式（绝对地址/`?p=2`）就"提前 END" | `SiteService.ets:310`（nextPath 由 `:206/:216/:228` 拼） | 解析 `a[rel=next]`/`link rel=next`，回退到现有判断 | S |
| P2-21 | 分类与角标选择器高度依赖模板细节：`cats[cats.length-1]`、`<span class="wraps">`、`title` 按 `<div class="wrap"` 截断 | `SiteService.ets:282-284`、`:258-261` | 优先取 `itemprop="articleSection"`/`category`；选择器加"取不到就空"的降级并计数（已有 `Diag.parseEmptyPage`，可扩展为"字段缺失率"） | M |
| P2-22 | 视频 `data-config` **只匹配单引号**；站点改双引号或转义 `&quot;` 即无视频 | `SiteService.ets:337` | 同时尝试 `data-config="…"` 并先做实体反转义 | S |
| P2-23 | `sliceFrom` 找不到结束标记时**直接返回整段尾部**（含 `<footer>` 之后的全部脚本/推荐），只靠 40000 截断兜底 | `HtmlUtil.ets:91-103`；`SiteService.ets:347-353` | 结束标记缺失时退化为"取到 `</article>` 或 `</body>`"，并记录诊断 | S |
| P2-24 | `strip()` 的 `TAG = '<[^>]+>'` 会吃掉正文中形如 `a < b` 的文本片段 | `HtmlUtil.ets:8`、`:44` | 改成只匹配已知标签名或要求 `<` 后紧跟字母/`/` | S |
| P2-25 | `Fmt.shortDate` 直接截取 ISO 字符串，**不做时区换算** → 非 UTC+0 用户看到的时间偏移 | `Theme.ets:94-101` | 用 `new Date(iso)` + `getHours()` 本地化，保留纯字符串兜底 | S |
| P2-26 | 正文 40000 字符截断 + `blocks` 120 上限：长图集尾部图片被静默丢弃，且无提示 | `SiteService.ets:351-353`、`:408-411` | 上限改为可配置并在 UI 提示"仅显示前 N 张 / 查看原页" | S |

### 3.6 安全、日志与工程

| # | 问题 | 证据 | 建议 | 量 |
| --- | --- | --- | --- | --- |
| P2-27 | 日志噪声：每跳失败都 `console.warn` 完整 URL，`Diag.netFail` 再打一遍；`Diag` 的计数会把一次用户操作放大成十余次"失败" | `HttpClient.ets:92-94`；`Diag.ets:36-46`；`ImageLoader.ets:183` | 日志降为 debug 且在 release 关闭；`Diag` 按"请求"而非"hop"计数 | S |
| P2-28 | release 未开混淆/压缩；无 release 签名配置（`products[0].signingConfig = 'default'` 仍是 debugKey）；`package.json` 版本 1.6.0 落后 App 1.6.2 | `entry/build-profile.json5:13-22`（`enable: false`）；`build-profile.json5:18-31`；`package.json:4` | 打开 obfuscation；加 release 签名（或至少在分发文档里明确"debug 证书仅限内测"）；同步 `package.json` 并纳入 `release.test.mjs` | M |
| P2-29 | 无 lint 门禁；`hvigor-config.json5` 的 `typeCheck` 保持注释 | `code-linter.json5:19-28`；`hvigor/hvigor-config.json5:10` | CI 增 `devecocli check lint`；开发期开 `typeCheck` | S |
| P2-30 | `Store` 写放大：播放中每 10 s 一次 `flush()`（闪存写），收藏/历史每次操作都 flush；`favorites()/history()` 直接返回内部数组引用 | `PlayerPage.ets:156-159`、`Store.ets:246-252`、`Store.ets:117-151`、`Store.ets:104-106`、`Store.ets:154-156` | 播放进度用节流（30–60 s）或退出时一次性写；`saveResume` 只 `put` 不 `flush`；getter 返回副本 | S |
| P2-31 | `SettingsPage.latency` 固定 3 元素与 `Store.MIRRORS` 长度强耦合，镜像增减即越界 | `SettingsPage.ets:23`、`:64-73`、`:135-139` | 改为 `Map<string,string>` 或按 `MIRRORS.length` 初始化 | S |

---

## 4. 建议优先修复的 Top 5

| 顺序 | 条目 | 理由 | 工作量 | 风险 |
| --- | --- | --- | --- | --- |
| 1 | **P0-1** `FeedList` 加载态锁死 | 唯一**必现且不可自愈**的交互死锁，触发路径多（切频道/改关键词/下拉刷新），改动只有十几行 | S | 低（局部状态机） |
| 2 | **P0-2** PixelMap 不释放 | 直接决定长时间使用是否会 OOM；所有图片路径共享此模块，改一次收益全局 | M | 中（需处理"仍被 Image 引用"的释放时机） |
| 3 | **P0-3** 详情页 120 图并发 | 大图集场景必现卡顿/闪退；与 P0-2 同源，建议同批修（懒加载 + 并发闸门） | M | 中（改正文渲染容器，需回归滚动位置） |
| 4 | **P1-3** 更新链路完整性 | 唯一"全量用户可被投毒"的入口，且 `gen_dist.mjs` 已经产出 `sha256`，补客户端校验成本低于预估 | M | 中（需与分发脚本一起改 `version.json` 结构） |
| 5 | **P1-1** 重定向/`activeBase` 错锁 | 影响**每一次**页面加载（多一次跳转 + 缓存键记错 + 相对链接解析错域），一行 `maxRedirects: 0` 即可验证假设 | S | 低 |

**顺手可做的快速项**（合计约 1 天）：`P1-13`（await `Store.init`）、`P1-9` + `P1-10`（播放器定时器/泄漏）、`P1-12`（返回拦截）、`P1-4`（备份开关）、`P0-1` 的回归用例（`FeedList` 状态机单测）。

---

## 5. 明确不建议改的部分

以下实现虽然"不够优雅"，但**当前形态是正确的工程取舍**，重构收益低于回归风险：

1. **解析层用正则而非 DOM 解析库**：`SiteService` + `HtmlUtil` 全部集中在两处、零第三方依赖、启动无解析器开销。站点是服务端渲染的固定模板，正则足够；应该做的是抽出纯函数以便复用测试（P1-15），**不是**引入 `parse5`/`htmlparser2`。
2. **`static class` + `AppStorage` 的轻量全局状态**（`Store/Diag/HttpCache/ImageLoader/SiteConfig`）：应用规模（31 个文件）不需要 DI 容器或状态管理框架，当前写法与 ArkUI 的 `@StorageProp` 契合。修 P2-1 只需抽一层 `NetEnv`，不必引入框架。
3. **图床 AES-128-CBC 的固定 KEY/IV**：这是站点前端协议（`/usr/plugins/tbxw/js/zzz.js`）的镜像实现，不是密钥管理缺陷。**不要**改成随机 IV / 动态协商，否则解码全挂。
4. **网关页识别 + 多线路 seeds 的"暴力试探"策略**：站点靠域名轮换防风控，这套 `gatewayTarget` + `SEEDS/MIRRORS/generatedSeeds` 是必需的抗封锁能力，保留；需要修正的只是 3xx 那条与 `maxRedirects` 冲突的路径（P1-1）。
5. **强制 IPv4（`addressFamily: ONLY_V4`）**：注释与 README 都有真机 TLS reset 依据，属经验性规避，保留。可在设置里加开关，但不要默认改回 `DEFAULT`。
6. **24h 离线回退**：产品价值明确（断网可读已读内容），保留；只需补 P2-15 的内容校验与 UI 上的"离线"标识。
7. **`ImageLoader.MAX_MEM = 36` 的"条数上限"思路**：方向对（限制缓存规模），只把度量从"条数"换成"字节"（P0-2）。不要换成第三方图片库。
8. **`routerMap` + `Nav` 单例的路由模型**：符合官方 `HdsNavigation` 推荐用法（`docs/hds-navigation-migration.md` 的迁移结论正确），保留；只补 `onBackPressed`（P1-12）。
9. **视觉令牌集中（`C/T/Fmt`）+ 全站 0 圆角**：设计系统层面的一致性好，`C` 的兼容别名虽有冗余但让旧页面平滑落地，**不要**为了"去重"动它。
10. **`desiredSize` 缩放解码**：`ImageLoader.decode()` 的 `Math.min(targetWidth, info.size.width)` 是正确的省内存手段，保留（问题是缓存键没有档位，见 P1-8）。
11. **`console.info/warn` 直接输出**：当前日志量对调试有价值，P2-27 建议的是"降级 + release 关闭"，不是引入日志框架。
12. **fixtures 快照回归测试的方法论**：用真实页面快照锁行为是对的，保留；问题只在"重新实现了一份解析器"（P1-15）。

---

## 附录 A：ArkTS 检查输出分布（0 error / 76 warning）

```
50  Function may throw exceptions. Special handling is required.   （主要在 Store/SettingsPage/Diag 的 await 调用处）
14  'showToast' has been deprecated.                              （SettingsPage 10 处、Feedback 1 处等）
 5  'showDialog' has been deprecated.                             （SettingsPage 4 处、ListPage 1 处）
 4  'getContext' has been deprecated.                             （SettingsPage/DetailPage/Index/PlayerPage）
 3  To use this API, you need to apply for the permissions: ohos.permission.INTERNET（静态检查误报，权限已在 module.json5 声明）
```
> 建议：`promptAction.showToast/showDialog` 与 `getContext` 的替代 API（`UIContext` 系列）在 API 26 已是主推写法，顺手在 P2-27 的日志/提示整理里一并迁移。

## 附录 B：测试覆盖缺口（对照 §2 P1-15）

| 模块 | 现有覆盖 | 缺口 |
| --- | --- | --- |
| `SiteService.parseList` | fixtures 断言条数/字段 | `data-bg` 兜底、空页、跨页去重、`hasMore` |
| `SiteService.loadDetail` | 标题/m3u8/图集/段落 | `data-config` 双引号、正文排序合并、40000/120 截断、`cover` 回退 |
| `DomainResolver` | 后缀提取 | 候选拼装、TTL/冷却、`probeContent` 失败回退 |
| `HttpClient` | 无 | 重定向/网关页、304、24h 回退、错误分类、代理 |
| `HttpCache` | 无 | key/hash、半写恢复、容量淘汰 |
| `ImageLoader` | 无 | LRU/尺寸档位/失败重试/AES 分支 |
| `FeedList` 状态机 | 无 | reload/loadMore/refresh 竞态（P0-1 回归） |
| `UpdateService` | 无 | 版本比较、字段缺失、URL 白名单 |

## 附录 C：复现清单（供 QA 直接执行）

1. **P0-1**：弱网（限速 100 kbps）→ 首页连点两个频道页签 → 观察骨架屏永久停留。
2. **P0-2/P0-3**：打开 60 张以上图集的内容 → 连续进出 3 次 → 观察内存曲线与是否闪退（`hdc shell hidumper -s 1903 -a xxx` 或 DevEco Profiler）。
3. **P1-1**：抓包第一条 `GET https://mrdsv4.com/` → 应看到 http 栈自行跟随（`redirectCount > 0`），同时 `console.info('active base -> …')` 打印的是入口域。
4. **P1-5**：设置 → 点「备用线路 1」→ 返回首页下拉刷新 → 抓包仍是旧域。
5. **P1-9**：制造播放失败（飞行模式进详情播放）→ 立刻返回 → 观察 400 ms 后是否出现初始化日志/黑屏。
6. **P1-12**：详情打开图集 → 侧滑返回 → 应关闭图集（当前会退出详情）。
7. **P1-13**：已同意年龄声明的设备冷启动 → 观察 18+ 门闪现帧。
