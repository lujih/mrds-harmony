# 重构设计 01：应用启动、站点数据与本地状态

> 范围：`entry/src/main/ets/net`、`service`、`model`、`EntryAbility.ets`，以及页面消费这些服务的方式。
> 目标基线：HarmonyOS 7 / API 26.0.0。本文是设计文档，不改动运行代码。
> 关联发现：主报告 R-06～R-09、R-12、R-14。

## 1. 为什么必须重构

当前服务层不是“几个工具类”的问题，而是**生命周期、真源和并发边界都没有主人**：

1. **初始化是隐式的。** `EntryAbility.onWindowStageCreate` 同时调用 `ImageLoader.init`、`HttpCache.init`、`ParserConfig.init`、`DomainResolver.init`、`OfflineService.init`，又单独 `Store.init(...).then(...)`；`Diag.init`、`Store.init`、`ParserConfig.init` 都是异步的，但页面 `loadContent` 不等待它们。首帧会先读到默认值：`ageAccepted=false` 导致已确认用户每次冷启动先闪一次 18+ 门；`baseUrl`、解析规则、离线队列、Store.proxy 也可能在 ready 前被访问。失败分支还把 `ageAccepted` 重置为 false（`service/Store.ets:23-60`）。
2. **数据写入没有串行化。** `Store` 的收藏、稍后再看、历史、搜索词、线路、代理、播放进度全部共享一个 `Preferences` 实例；每次“读内存数组→生成新数组→`put`→`flush`→bump”都是独立 async 流程（`service/Store.ets:129-357`）。收藏刚触发、搜索词同时写入、历史在 next `.then` 中回写，以及每秒保存播放进度都可能并发覆盖彼此；`toggleFavorite`/`addHistory` 返回的是可变的进程内缓存（`Store.favorites()`、`Store.history()`）。`flush()` 每次全量落盘，播放时 1Hz 写盘（`pages/PlayerPage.ets:127-133`）是没有必要的 I/O。
3. **“当前用哪个站点/哪个线路”有多个真源。** `Store.baseUrl()`（AppStorage + preferences）、`Store.customLine()`（preferences）、`SiteService.activeBase`（静态内存）、`DomainResolver.cache/routes`（第二份 preferences + 10 分钟 TTL）、`@StorageProp('baseUrl')` 页面副本并存。`SiteService.request` 把 custom、activeBase、readyRoutes、baseUrl、SEEDS、generatedSeeds、MIRRORS 全部拼成候选，最多尝试 10 次，失败后还要等 `DomainResolver.routes()` 再递归一遍（`service/SiteService.ets:88-182`）。切换线路时四处不同步：`Store.setCustomLine` 不更新 AppStorage（`Store.ets:311-317`），`SettingsPage.autoDiscover` 切 base 不 `resetSession`（`SettingsPage.ets:121-149`），`SiteHealth` 写 base 也只重置了 activeBase。用户看到“已切换”，请求仍可能走旧线路。
4. **缓存键、转向和信息丢失互相矛盾。** `HttpCache` 以 path 为 key，跨 origin 复用（`service/HttpCache.ets:19-23, 134-154`）；同一路径在不同线路/登录态/内容域可能不同。写缓存用固定 `.tmp` 文件名，多个同 key 请求会互相覆盖（`HttpCache.ets:80-90`）。`HttpClient.fetchPageCached` 既然把 ETag/Last-Modified 写入缓存，又在 `fetchPageBudget` 分支只传 `{}` 丢掉条件头（`net/HttpClient.ets:118-128, 151-153`）；`Fetched.url` 未随系统自动重定向更新；`maxRedirects: 5` 与“关闭自动重定向、手工跟随 3xx”的设计说明相反（`HttpClient.ets:32, 253-257`）。加上 `HttpResponse.header` 在 SDK 类型中是 `Object`、官方文档又描述为 JSON 字符串，代码直接 `as Record<string,string>` 取值的行为必须在真机上定案，不能继续依赖“大概能取到 ETag/Location”的假设。
5. **离线缓存把“部分成功”当成功。** `OfflineService.cacheJob` 只要 `map.length > 0` 就把任务标为 done，即使 10 张图只成功 1 张（`OfflineService.ets:210-238`）；单张失败不重试、不回报缺失项；取消和运行中的 post-write 竞态可能留下半成品目录；`cacheJob` 在已取消时 `return false` 但任务已被移出队列，`run()` 的清理路径未必执行。`entries()`/`count()` 用 `listFileSync` 直接扫目录，临时目录、残留文件都算条目（`OfflineService.ets:353-409`）。
6. **解析器存在两份实现和两套规则入口。** `SiteService.parseList` 与 `FeedService.parseList` 是近 100 行复制（`SiteService.ets:267-367` / `FeedService.ets:51-151`）；`FeedService.parseList` 第 73 行还重复取 `listRules`。`ParserConfig.search.next` 通过校验却从未被 `loadSearch` 使用（后者硬编码正则，`FeedService.ets:44`）。`ParserConfig.normalizeRoutes` 若远程 `homeway` 不包含写死的 `https://breast.txapgzcyw.cc/ybml.html`，会把整个 `routes` 替换为默认值（`ParserConfig.ets:208-214`）——“远程可更新线路”实际上被自我否决。`ParserConfig.refresh` 没有版本回退/单调性/规则来源约束，正则只校验可编译不校验复杂度，存在配置驱动的 ReDoS 风险（`ParserConfig.ets:155-262`）。
7. **休眠代码仍然编译、仍可能被误启用。** `VideoDownloadService` 在 `SiteConfig.DOWNLOAD_ENABLED=false` 时不初始化（`SiteConfig.ets:10`、`EntryAbility.ets:79-81`），但 632 行完整留在主模块并被 `DetailPage` 引用；一旦打开开关就暴露：`tsIndex()` 从文件名末字符向前找数字，但 `.ts` 后缀使循环立即停止，所有分片索引都为 0（`VideoDownloadService.ets:377-385`）；只保存 taskId 不保存源地址所以重启不可恢复；解密失败后直接写回密文并仍合并成 `.ts`（`VideoDownloadService.ets:317-350`）；所有分片整块读入内存；轮询每 2 秒同步读写 tasks.json（`VideoDownloadService.ets:501-557`）；复制前删除目标目录会把 `captureKey` 预写的 `key.bin` 删除（`VideoDownloadService.ets:283-289,432-445`）；复制失败后把系统缓存路径标成 completed（`VideoDownloadService.ets:451-459`）；`error` 不是识别终态会令轮询常驻。它不应该以“编译通过”的状态继续留在主业务路径。
8. **页面与服务层的边界采用静态耦合 + AppStorage 广播。** 页面直接调用静态类、直接读写 AppStorage，服务通过 `AppStorage.setOrCreate('storeRev')` 通知 UI；没有取消令牌/请求域，`FeedList` 自己实现了 `seq` 令牌（`view/FeedList.ets:95-219`），其他页面没有。`CommentService.lastError` 是静态变量（`CommentService.ets:17,34-63`），两个详情并发加载时 A 页会读到 B 页的错误；`Diag` 把失败计数和 URL 用 `console.warn` 打出来（`Diag.ets:37-46`）。

> 结论：继续在 `SiteService`/`SettingsPage` 上打补丁会放大竞态。先建立**一个启动入口、一个站点会话真源、一个串行持久化队列、一个带取消的网络/缓存层**，再迁移页面调用。

## 2. 目标架构

```
EntryAbility ──▶ AppBootstrap.ready()（一次性、可等待、失败可诊断）
                    ├── SettingsStore（唯一配置真源，串行写）
                    ├── StorageLayout（cacheDir / filesDir 子目录版本）
                    ├── Diagnostics（内存计数 + 节流落盘）
                    └── SiteSession（唯一线路真源）
                           ├── RouteResolver（TTL、single-flight、候选探测）
                           ├── HttpTransport（纯请求：超时/取消/代理/转向策略）
                           ├── PageGateway（页面缓存、单飞、离线回退）
                           └── ContentParser（纯函数，无全局状态）
页面 / ViewModel ──▶ ContentRepository（loadHome/loadCategory/loadSearch/loadDetail）
                 ├── LibraryRepository（收藏/稍后再看/历史/搜索词）
                 ├── OfflineRepository（下载/缓存状态机）
                 └── PlayerSession（见 REFACTOR-player.md）
```

### 2.1 启动：显式阶段、单一入口

```ts
// 设计示意，不是现行 API 签名
export interface AppServices {
  settings: SettingsStore;
  site: SiteSession;
  content: ContentRepository;
  library: LibraryRepository;
  offline: OfflineRepository;
}

// EntryAbility.onWindowStageCreate 只做：
// 1) bootstrap.begin(context) 创建可等待的 Promise
// 2) loadContent('pages/Index', ...) 仅负责壳
// 3) 首屏由 Index 进入时 await bootstrap.whenReady()；ready 前显示品牌启动占位而不是业务 UI
```

要求：

- `SettingsStore.open()`（原 `Store.init`）和 `Diagnostics.open()` 必须先 await；失败要有可见错误状态和“重试初始化”，不能把年龄确认/收藏静默重置成默认值。
- 线路、规则、离线队列、图片缓存、下载器放在第二阶段异步恢复；它们不阻塞首帧年龄门和配置读取，但相关控件在未 ready 时显示加载态而不是可点击造成空写。
- `AppBootstrap` 暴露 `ready | degraded | failed` 三态与每个子系统的状态摘要，设置页“诊断信息”显示真实状态；禁止在 onWindowStageCreate 里 `void init()` 后假设成功。
- 在 `EntryAbility.onMemoryLevel` 中只调用明确的内存服务（图片缓存 trim），不通过 UI 全局变量。

### 2.2 站点会话：一个真源，候选是可解释的

```ts
export type RouteSource = 'custom' | 'cache' | 'resolved' | 'builtin';

export class SiteSession {
  private preferred: string;             // 用户在设置中选定的 base
  private custom?: string;               // 自定义线路，单独字段
  private resolved: ResolvedRoute[] = [];// {origin, checkedAt, latencyMs, source}
  // 只由这里改变线路；所有 UI/Repository 订阅同一个版本号或监听器
  async resolve(force?: boolean): Promise<readonly ResolvedRoute[]>
  getRequestOrder(): readonly string[] // custom → preferred → resolved；启动时自动发现不覆盖用户手选
  async switchPreferred(origin: string, reason: SwitchReason): Promise<void>
  invalidateSession(reason: SessionResetReason): void
}
```

规则：

- `SettingsStore.baseUrl` 是用户偏好；`SiteSession` 是运行时会话。SMS/自动发现的写入必须带来源：`autoDiscover` 不得覆盖用户手动选择（除非明确“自动切换”策略开启）；切换后发一个 `sessionChanged` 事件，列表页可选择刷新。
- `Store.setCustomLine`/`setBase`/`SiteHealth`/`SettingsPage` 全部改成调用 `SiteSession` 的方法；禁止再直接拼 seeds。
- 候选来源和尝试记录进入 `Diagnostics`（不落 URL 查询串、不打印用户搜索词）；失败上报按 origin 维度计数，`reportFailure(origin)` 使用参数，不因任意站点 5 次失败清空全部线路（现行 `DomainResolver.ets:112-120` 忽略 origin）。
- 候选探测必须校验响应，不只看长度/两个 HTML 标记：由 `RouteResolver` 注入 `looksLikeContent` 策略，并明确“最终 URL”。解析器/内容特征变化时，诊断给出 `NO_CONTENT_MARKER` 而不是无限换线路。
- `HttpClient` 的重定向策略二选一：要么完全交给系统（`maxRedirects` 合理上限）并接受 API 不提供最终 URL，使用响应中的 canonical/跳转信息另算；要么隔离出“手工跟随”适配器。不能一边声称手工跟随一边让系统先跟随。重定向落点必须限定在允许的协议/域名策略中，跨域时丢弃 Authorization/Cookie（当前站点无登录，但保留规则）。

### 2.3 HttpTransport：纯请求，不做业务判断

```ts
export interface RequestSpec {
  url: string;
  method: 'GET' | 'POST';
  headers?: Record<string, string>;
  timeoutMs: number;
  deadlineMs?: number;
  redirectPolicy: 'system' | 'manual';
  okStatus?: (code: number) => boolean;
}
export interface TransportResponse { status: number; headers: Record<string, string>; body: string | ArrayBuffer; finalUrl?: string; }
export interface Transport {
  send(spec: RequestSpec, signal?: AbortSignal): Promise<TransportResponse>;
}
```

- `headers` 统一小写规范化；`HttpResponse.header` 先判断 `typeof === 'string'` 后 JSON.parse，否则按对象读取，缺失时返回空 Map，不把 `Object` 强转当成既定结构。
- `send()` 负责 `http.createHttp` 的生命周期、`request.destroy()`、错误码归一化、取消；`fetchInternal` 现有的 `for hop<6`、gateway 检测、Status 重试全部拆到 `transport` 与 `gateway`，业务层只返回一个结果对象。
- 超时要有**真实截止时间**：不要用无法取消底层请求的 `Promise.race`（现行 `HttpClient.ets:118-128`）；`http` 支持 destroy，超时后调用 destroy 并在 promise 上使用 settled 守卫。
- 代理：明确“关闭自定义代理”是走系统代理还是直连。API 26 文档说明 `usingProxy` 不配置时使用系统代理、`false` 才是禁用代理；当前开关关闭时不赋值。若产品语义是“用户代理”，界面应改名为“自定义 HTTP 代理”，保留系统代理默认行为；若语义是“完全直连”，关闭时显式传 `false`，并对 `probe`、`ImageLoader`、`Downloader` 统一。代理凭据/返回错误不写入日志。
- 不在 transport 里写 AppStorage、不直接调 `SiteService`；`Diag` 通过注入的回调记录归一化事件。

### 2.4 PageGateway / HttpCache

- **缓存键**：`v2|path|query|locale|contentKind|origin`，至少在 origin 变化时失效；如果内容站多域名内容一致，可以显式声明 `originGroup` 后共享，而不是默认共享。把 key 计算集中到一个纯函数并加单测。
- **条件请求**：预算路径也带 `If-None-Match`/`If-Modified-Since`；只有 2xx 且 `accept(body)` 为真才写缓存；304 必须返回旧 body；无验证器的 maxAge 语义与有验证器分开；回退只在明确允许时返回，并在结果的 `source='cache'` 上暴露给 UI（可显示“离线内容”）。当前 `getPageCached` 在 `fetchPageBudget` 路径丢验证器是确定缺陷。
- **并发**：同 key 请求 single-flight；同 key 写入使用唯一临时文件（request id）`rename`；meta/body 组合以 manifest 或先 body 后 meta 的提交顺序保证读取端不会看到新 meta+旧 body。读时校验 meta 结构、body 校验和/大小；删除用内容目录而不是清空根目录。80 MB 上限改为 LRU/定期清理并留出余量，不要一到上限就清整个缓存。
- **安全边界**：缓存仅写入 app cacheDir（当前如此，保留）；任何路径均由内部 hash 生成，不接收外部文件名。

### 2.5 Store → SettingsStore + LibraryRepository

```ts
// 单一写者：串行队列 = 前一个写完成后再执行；同一 domain 合并最新快照
class PersistQueue {
  private tail: Promise<void> = Promise.resolve();
  enqueue(mutator: () => Promise<void>): Promise<void> { /* chain + catch 恢复队列 */ }
}

class SettingsStore { getSnapshot(): SettingsSnapshot; update(patch: Partial<Settings>): Promise<void>; }
class LibraryRepository {
  getFavorites(): readonly FavoriteRecord[];
  toggleFavorite(item: PostItem): Promise<boolean>;
  addHistory(item: PostItem): Promise<void>;   // 仅更新时间并截断到 200，不把 AppStorage 当事件总线
  subscribe(listener: (change: LibraryChange) => void): () => void;
}
```

- 所有变更先更新内存快照并同步通知订阅者（乐观更新），再由一个串行队列持久化；失败时发错误事件并保留可重试的脏数据，禁止吞掉 `flush` 错误。
- 收藏/历史/搜索词用**领域对象**的不可变快照，不回传内部可变数组；页面通过订阅/版本值刷新（V1 页面可保留一个 `@State` 订阅出口，但订阅在页面生命周期内注册和注销）。
- 把收藏与离线缓存解耦：收藏意图只写 `LibraryRepository`，离线缓存是独立动作/队列。现行 `DetailPage.toggleFavFromHero` 取消收藏直接 `OfflineService.cancel/remove`（`pages/DetailPage.ets:382-403`），会在无提示下删除离线文件，这不能被新模型继承。
- 对 JSON 反序列化做 schema 校验（数组长度、字段类型、id/title 上限）；旧版本迁移集中到 `migrations` 表，而不是散落初始化和条件判断。Resume 键按 `resume:<id>` 存对象或单独表，限制条目数；只在暂停、拖动结束、退后台、页面卸载时写入，不在 1Hz 循环里 flush。
- 用 `Preferences` 存轻量配置/列表可以保留；若列表超过建议规模，改用关系型存储或分片文件。敏感业务数据（历史、收藏、成人确认、代理）如需要更强静态保护，采用 HUKS 管理的密钥加密后再落盘；这属于隐私加固，不与图床解密密钥混淆。

### 2.6 解析管线：纯函数 + 单份实现

- 抽出 `ContentParser`（纯函数类/模块）：`parseList(html, baseOrigin, page, rules): PageResult`、`parseDetail(html, baseOrigin, url, rules): PostDetail`、`parseVideoConfig`、`parseNextLink`。`SiteService` 与 `FeedService` 只做取数编排；删除重复 `SiteService.parseList`。
- `FeedService` 的 `loadSearch` 用 `ParserConfig.get().search.next` 和统一 `HtmlUtil.pick`；不要 `trim().toLowerCase().replace(/\s+/g,'')` 改变用户关键词语义（`FeedService.ets:37`）；站点不区分大小写时只做首尾 trim，保留中间的 `%20`。
- `hasMore` 从解析出的 next href 判断，不用 `html.indexOf(nextPath)`；列表合并时按 `item.id` 去重（`FeedList.ets:184-203` 目前会重复插入跨页重复条目，导致 LazyForEach key 重复）。
- 规则配置：预置默认规则 + 可选远程规则。远程规则校验：schema 版本、每个正则长度/嵌套量词限制/执行时间预算、URL 仅 https 白名单、版本单调递增、来源签名或至少固定 HTTPS 信任域。解析在 worker/异步任务中执行（或提供总字符/步数预算），失败回退到上一个已接受版本。**删除 `normalizeRoutes` 强制写死 homeway 的逻辑**；若必须固定发布页，将其作为 `routes.homeway` 候选之一合并而不是覆盖整份远程规则。
- 解析回归测试共享同一份规则/算法：Node 侧可以把纯规则与解析算法抽成无 ArkTS 依赖的 TS/JS 包供两端使用，或写 Hypium 真机/模拟器单测直接导入 `ContentParser`；不要继续复制 100 行 JS 正则并在测试文件里宣称“等价”。

### 2.7 OfflineRepository（图文离线）

```ts
type OfflineState =
  | { kind: 'queued'; done: number; total: number }
  | { kind: 'running'; done: number; total: number }
  | { kind: 'complete'; dir: string; savedAt: number }
  | { kind: 'partial'; missing: number }     // 明确暴露，不把部分成功当完整
  | { kind: 'failed'; error: string };
```

- 每个 job 拥有唯一 `jobId`/`generation`；取消只增加 tombstone 并在 await 点检查，写入用 `jobDir.tmp` → 成功后 rename 到最终 `itemId` 目录，失败/取消删除 tmp。`clear()`/`remove(id)` 对正在运行的 job 走同一个取消路径，禁止一边写一边删目录。
- 封面+正文图片去重后逐张下载；失败记录具体 src/原因并重试上限内重试，若仍有缺图则进入 `partial` 或 `failed`，不得 `complete`。detail.json 只有在所有图片成功或明确允许“部分离线”时才对外可见。
- 目录列表只信 `meta.json`/状态索引，不信 `listFileSync` 数目；所有 JSON 读取 try/catch 并校验。
- 下载/合并使用异步 `fs` API、流式分片，禁止把大文件全量 `ArrayBuffer`/同步 I/O 放在 UI 线程。`VideoDownloadService` 要么删除，要么移到独立可选 feature 模块并重构为 `VideoDownloadRepository`（见下）；在未完成前保持开关关闭之外，还应从主包/详情页引用中移除，防止误启用。

### 2.8 VideoDownloadService（当前休眠）处置

推荐先**删除/移出主工程**并将该能力作为独立需求重新立项。若保留，最低要求：

- 任务模型持久化源地址、所需 HLS key 元数据、状态机版本；启动后与系统 `AVDownloaderManager.getTaskStatus/getTaskCacheDirectory` 对账；不要用 `taskId` 猜测可恢复。
- 按官方文档：`onStatusChange` 的 `state` 是 `'init'|'queued'|'running'|'completed'|'paused'|'removing'|'error'`（SDK `AVDownloadTaskState` 确认），用字符串比较可用，但还要处理 `error/init/paused` 等状态，轮询兜底只用于事件丢失而非每 2 秒全量同步写盘。
- 解密/合并严格校验 key/IV/分片顺序与长度；任何失败返回明确错误，禁止写回密文后仍当成功；复制缓存失败不得标 completed。
- 合并/导出走异步、分片、进度可取消；导出文件类型和选择器返回 URI 的写入方式按 API 26 `DocumentViewPicker`/文件 API 验证并加集成测试。

## 3. 迁移切片（小步、可回滚）

| 阶段 | 改动 | 验收 |
| --- | --- | --- |
| S0 防误伤 | 补“重入/并发/部分失败”失败用例；记录当前 build/lint 基线；冻结新功能 | CI 可重现红灯（现状并非绿灯） |
| S1 Bootstrap + Store | 引入 `AppBootstrap`、`PersistQueue`、`SettingsStore`；`EntryAbility` await；年龄门无闪烁；失效时显示可重试错误 | 冷启动竞态手工/自动化测试：初始化中触发收藏/搜索/退出仍串行；重启数据不丢；`npm run verify` 绿灯 |
| S2 会话与网络 | `SiteSession` 单真源；修 `HttpClient` 重定向/超时取消/header 解析；`HttpCache` key/single-flight/条件头 | MockTransport 单测、twice-run 缓存一致性、线路切换联动测试；真机离线回退 |
| S3 解析与列表 | `ContentParser` 单实现；去重合并；next 解析；规则校验 | 用真实 fixtures 跑 ArkTS 可直接调用的解析测试；跨页重复/空/改版 fixtures |
| S4 离线库 | 状态机、tmp 目录 + rename、取消/清理、部分失败可见 | 断网/取消/杀进程/清空并发/磁盘满注入测试 |
| S5 页面迁移 | 各页面改调 Repository；移除 `AppStorage` 业务广播；`NetImage` 订阅化 | 主要页面回归；ArkUI/ArkTS 0 error，新增 warning 不增长 |
| S6 删旧 | 删除重复解析、`SiteService` 旧入口、死下载代码或独立模块化 | 主包无未引用类/资源；lint:ui 重新定义并全绿 |

每一步保持可编译、可回滚（小步提交、旧入口先保留适配器再删）。

## 4. 验收清单（Definition of Done）

- 冷启动：已同意年龄的用户不会看到门；初始化失败可见且可重试；“初始化完成前点击任何写操作”不丢数据。
- 线路：用户手选/自定义/自动发现/健康检查四个写入者不会互相静默覆盖；任一时刻 `SiteSession` 能回答“当前首选/候选/最近失败原因”。
- 网络：条件请求真正携带 ETag/Last-Modified；304 只读缓存；总超时会 destroy 底层请求；重定向最终 URL 语义有单测。
- 存储：同一 key 并发写入保持顺序；所有 JSON 解析有 schema 守卫；持久化失败不静默。
- 离线：任意一张失败不会生成“完整”条目；取消/清理与后台任务并发无残留目录；无 UI 线程大文件同步读写。
- 解析：应用代码与测试调用同一解析实现；重复条目被去重；远程规则不会抹掉合法 routes。
- 可观测性：诊断摘要保留（错误码分类、阶段耗时、解析空页），不含搜索词/URL 查询串/密钥/精确内容标题。

## 5. 不做什么

- 不借重构引入服务端账号、云同步或统计 SDK；当前范围仍是本地优先客户端。
- 不在本轮更换 HTTP 库或 ArkUI 状态框架；先把边界和所有权理顺。
- 不改站点契约本身；站点改版的规则更新属于配置/解析策略，不写进 UI 代码。
