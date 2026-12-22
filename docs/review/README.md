# 项目深度审查总结（2026-11-03）

> 审查对象：`E:\workspace\mrds`（HarmonyOS ArkTS 客户端 MrdsApp，target API 26 / compatible 23，v1.6.2）
> 方式：3 个智能体并行（官方文档审查 / 代码审查 / Scrapling 站点抓取），Lead 独立复核关键结论。
> 结论：**架构方向与平台选型基本正确，但有 4 个必须先修的 P0 和一批 P1；站点抓取给出了可直接落地的解析改进。**

## 0. 团队与产出

| 成员 | 任务 | 产出 |
| --- | --- | --- |
| harmony-docs | 官方文档/示例逐条对照（`devecocli docs` + developer.huawei.com） | [harmony-api.md](harmony-api.md)（P0 2 / P1 7 / P2 8） |
| code-audit | 31 个 `.ets` + 构建/CI/测试逐文件审查 | [code-quality.md](code-quality.md)（P0 3 / P1 15 / P2 31） |
| site-scrapling | Scrapling 抓取站点并与解析器对照 | [site-crawl.md](site-crawl.md)（10 条结论、12 处脆弱点、9 条改进） |
| lead | 交叉复核、去重、定级、路线图 | 本文件 |

基线：`node tests/parse.test.mjs` 15 项、`tests/release.test.mjs` 11 项全绿；`devecocli check arkts` **0 error / 76 warning**；真机 Smoke PASS。

## 1. 结论摘要

| 级别 | 数量（去重后） | 代表问题 |
| --- | --- | --- |
| **P0** | **4** | FeedList 加载态永久锁死；PixelMap 从不 release；详情页一次性实例化 120 张图；HiAppEvent 订阅永不回调 |
| **P1** | **12** | 更新链路不校验 SHA-256；重定向与 activeBase 互斥；音频焦点只暂停不恢复；搜索分页归一化；详情多视频只取第一个；切换线路不生效；缓存同步 I/O；播放器销毁后仍 setState；CI 无有效门禁 |
| **P2** | 20+ | 废弃 API（getContext/promptAction）、缓存无上限、404 内容判定、列表丢卡、正文噪声、选择器脆弱点 |

## 2. P0（必须优先修，已逐条复核）

### P0-1 FeedList 在请求在途时 reload → loading 永久为 true（UI 卡死）

- 证据：`view/FeedList.ets:41-53`（reload 先 `seq++` 清空）、`:62-67`（loading 为真直接 return）、`:97-103`（finally 仅 token 相等才复位）。
- 复现：切频道 A→B、搜索改词、加载更多时下拉刷新；骨架屏永久不动，只能退出页面。
- 修复：loading 改为 `inFlightToken`；reload 先复位 loading；finally 无条件复位，token 只控制是否写数据。**工作量 S。**

### P0-2 ImageLoader 从不 release PixelMap/ImageSource（原生内存单调增长）

- 证据：`service/ImageLoader.ets:17`（上限 36 **条**不是字节）、`:202-213`（淘汰只 `mem.delete`）、`:130-140`（decode 后不 release）。
- 影响：1080 宽图 ≈5.6MB/张，36 张 ≈200MB；图集 1440 宽 ≈10MB/张。长时间浏览必 OOM。
- 修复：字节预算（如 64MB）+ 淘汰时安全 release（注意 Image 仍引用时不能立刻释放，建议页级 clear/低内存 trim）+ `ImageSource.release()` + 并发闸门。**工作量 M。**

### P0-3 详情页一次性实例化最多 120 个 NetImage

- 证据：`SiteService.ets:408-411`（blocks 上限 120）、`pages/DetailPage.ets:327-347`（`Column` + `ForEach` 非懒加载）、`view/NetImage.ets:21-23`（aboutToAppear 立即 load）。
- 影响：120 路并发下载 + 120 次解码；与 P0-2 叠加即闪退/卡死。
- 修复：正文改 `List + LazyForEach`；首屏小图占位；ImageLoader 加 3–4 并发限制。**工作量 M。**

### P0-4 HiAppEvent 崩溃/卡顿订阅是死代码

- 证据：`entryability/EntryAbility.ets:29-56` 只传 `appEventFilters + onTrigger`，未传 `triggerCondition`，`addWatcher` 返回值也未轮询。
- 官方原文（`@ohos.hiviewdfx.hiAppEvent`）：**「订阅回调触发条件，需要与回调函数 onTrigger 一同传入才会生效。默认不触发。」**
- 影响：设置页「最近崩溃/卡顿」永远为空，线上问题无法定位。
- 修复：watcher 增加 `triggerCondition: { row: 1 }`（或 `size`/`timeOut`），或保留 holder 定时 `takeNext()`。**工作量 S。**

## 3. P1 优先清单（去重后）

| # | 问题 | 证据 | 建议 |
| --- | --- | --- | --- |
| 1 | 更新链路零完整性校验：不读 `sha256`、不校验包名/签名 | `UpdateService.ets`（UpdateInfo 无 sha256）、`SettingsPage` 直接 `startAbility` | 解析 sha256，下载页展示；客户端提示校验；至少校验 HTTPS + host 白名单 |
| 2 | 重定向与 `maxRedirects` 互斥：`Fetched.url` 恒为种子，activeBase 可能锁到网关 | `HttpClient.ets:180` 设 5；官方：0 才是关闭重定向 | 改 `maxRedirects: 0` 保留手动 3xx；或不要用 `originOf(current)` 当真实域 |
| 3 | 音频焦点只 pause：RESUME 不恢复、DUCK 当暂停 | `PlayerEngine.ets:82-84` 丢弃 InterruptEvent | 按 `hintType` 分支：PAUSE/RESUME/DUCK/UNDUCK，并恢复播放 |
| 4 | 搜索分页用原词拼 nextPath；站点会小写化/去空格 | `SiteService.ets:224-230`、`:310` | 读页面 `page-navigator li.next a[href]` 作为下一页；关键词归一化 |
| 5 | 详情页多 `div.dplayer` 只取第一个 | `SiteService.ets:337-344`（`pick` 只取首个） | 解析为数组；`data-config` 用 JSON.parse；播放前按需重取详情（auth_key 30–60 分钟过期） |
| 6 | 「切换线路」只改 Store.baseUrl，不动 activeBase/缓存 | `SettingsPage` switchLine、`SiteService.activeBase` | 切换时清空 activeBase、HttpCache、DomainResolver 缓存并重载 |
| 7 | HttpCache 同步文件 I/O + 先 meta 后 body，可能半写坏档 | `HttpCache.ets:60-88` | 异步 API / 先写临时文件再 rename；限制总量 |
| 8 | 播放器销毁后仍 setState / 重试链继续 | `PlayerPage` 定时器、`DetailPage.load()`、`NetImage.load()` | 统一 `disposed` 标志与取消信号；teardown 清定时器 |
| 9 | 图集/播放器锁定态无返回拦截 | `DetailPage` gallery、`PlayerPage` locked | `onBackPressed` 拦截：先关图集/解锁/退出全屏 |
| 10 | 隐私声明与 `allowToBackupRestore: true` 冲突 | module.json5 + PrivacyPage | 关闭备份或修正文案（二者选一） |
| 11 | CI 构建 job 全注释，无门禁 | `.github/workflows/ci.yml` harmony-build | 自建 runner 或至少让 `check arkts` 成为必过 job |
| 12 | 解析测试与实现漂移（测试是等价实现，不是同一份代码） | `tests/parse.test.mjs` vs `SiteService` | 抽共享解析规则或增加「同一 fixture 双端比对」脚本 |

## 4. 站点抓取（Scrapling）关键结论

详见 [site-crawl.md](site-crawl.md)，与开发直接相关的 6 条：

1. **多视频**：详情 1–2 个 `div.dplayer[data-config]`，客户端只取第一个 → 第二段不可播；`data-config` 是合法 JSON，应 `JSON.parse`。
2. **HLS 时效**：m3u8 在 `hls.ohjzmm.cn`，key/分片在 `mts.hhjd.mobi`、`ts.zhixunkeji.xyz` 轮换，`auth_key` 30–60 分钟签名 → **详情缓存 30 分钟对播放不安全**，播放前应重取。
3. **搜索**：空结果 302 → `/search-empty/`；`/action/api/search?s=` 返回 `{"total":N}` 可判空；含空格关键词存在归一化风险（见 §5 复核）。
4. **列表丢卡**：首页 43 个 article = 30 真实 + 13 广告，其中 3 张无 `h2`/日期被静默丢弃（-10%）→ 用封面 `alt`/meta 兜底标题。
5. **正文噪声**：`关键词：#…`、`QQ群：…`、`最新地址…` 未被 `isNoise()` 过滤。
6. **线路后缀轮换**：当前主 `ghvygkjn.cc`、备 `uufzubkdt.cc`；旧 `coeeyore.cc` 仍 301 到新域（实测 200/45 卡），所以静态兜底过期是 P2，不是线上故障根因。

## 5. 复核记录（Lead 对报告的校准）

| 报告结论 | 复核结果 | 定级调整 |
| --- | --- | --- |
| 404 模板含 `post-card-container` → `isContent()` 误判 | 实测 404 页面确实含该标记，但 `HttpClient` 对 404 直接抛错，不会进入 isContent | 降为 P2（防御性判断） |
| `COS/AI` 第 1 页 `hasMore=false` | 实测 `/search/COS/2/` 返回 200、28 篇文章，页面也含原词 next 链接 → 该例子不成立；**含空格关键词**仍需验证 | P1 保留（归一化风险），但修正例子 |
| 旧后缀全部过期 | `actual.coeeyore.cc` 实测 200/45 卡（301 到新域） | P2（更新兜底即可） |
| 详情 120 图 P0 | `Column + ForEach` 确认非懒加载；但实际单篇图集 7–27 张，120 是上限 | P0 保留（上限 + 并发风暴） |
| HiAppEvent 死代码 | 官方 d.ts 原文确认 onTrigger 需与 triggerCondition 同传 | P0 确认 |
| `maxRedirects` 语义 | 官方文档：默认 30，0 才关闭 | P1 确认 |

## 6. 建议的修复顺序（两周）

**第 1 周（P0 + 安全）**
1. FeedList 加载态（S）
2. HiAppEvent triggerCondition（S）
3. ImageLoader：字节预算 + 并发闸门 + 安全 release（M）
4. 详情页 LazyForEach + 小图占位（M）
5. 更新 SHA-256 校验 + `maxRedirects`/activeBase 修正（S）

**第 2 周（P1 + 站点适配）**
6. 多视频解析 + data-config JSON + 播放前重取详情（M）
7. 搜索下一页读 DOM + 归一化 + 空态 total（S）
8. 音频焦点 RESUME/DUCK（S）
9. 切换线路清缓存、HttpCache 异步/原子写（M）
10. CI 门禁与测试双端比对（S）

## 7. 明确不建议改（避免过度重构）

- 正则解析层整体重写（站点是 SSR，当前方案稳定；只做点状选择器增强）；
- AES 固定 KEY/IV（与站点 `zzz.js` 一致，换实现无收益）；
- 强制 IPv4（设备侧 IPv6 到 CloudFront 会 TLS 重置，已实测）；
- 24h 离线缓存回退（体验收益明确，只需加开关/上限）；
- `fitMode ↔ VideoScaleType` 三档映射（已逐条核对官方枚举，正确）；
- `preferencesDir` / `cacheDir` 划分、`ohos.arkui.UIMaterial.state` metadata、target 26.0.0 写法（均与官方一致）；
- HdsNavigation 迁移方向、AVPlayer 状态机顺序、状态栏统一走 window 接口。

## 7.1 修复进度（v1.6.3）

| 问题 | 状态 | 说明 |
| --- | --- | --- |
| P0-1 FeedList 加载锁死 | ✅ 已修 | reload 先复位 loading，旧请求 token 失效后不再写状态 |
| P0-2 PixelMap 泄漏 | ✅ 已修（预算版） | 64MB/36 条双预算 + 淘汰 release + 并发 4；后续可加页级 release |
| P0-3 详情页 120 图并发 | ✅ 已缓解 | 首批 8 张 + 继续加载，单图 720 宽；彻底方案仍是 LazyForEach |
| P0-4 HiAppEvent 死代码 | ✅ 已修 | triggerCondition row=1 |
| P1-1 更新完整性/地址校验 | ✅ v1.6.4 | 解析 sha256、仅 HTTPS 公网地址 |
| P1-2 重定向/activeBase | ✅ v1.6.4 | 不锁网关；切换线路清会话 |
| P1-3 音频焦点 | ✅ v1.6.4 | RESUME/DUCK/UNDUCK |
| P1-4 搜索归一化/下一页 | ✅ v1.6.4 | 小写去空格 + DOM next |
| P1-5 多视频 | ✅ v1.6.4 | 全部 dplayer + 切换 |
| P1-6/7 缓存原子写 | ✅ v1.6.5 | 临时文件 + rename；容量上限仍待做 |
| P1-9/11 生命周期 | ✅ v1.6.5 | disposed + 定时器清理 + engine 兜底 release |
| P1-12 返回拦截 | ✅ v1.6.5 | 图集/锁定态 onBackPressed |
| P1-4 隐私备份冲突 | ✅ v1.6.5 | allowToBackupRestore=false |
| 其余 P1 | ⏳ 待排期 | HttpCache 异步 I/O、LazyForEach、CI 门禁 |
| P2 列表丢卡/噪声/404/缓存哈希 | ✅ v1.6.6 | alt 兜底、噪声扩展、404 判负、64 位哈希 + 80MB 上限 |
| P2 缓存异步/解析兜底 | ✅ v1.6.7 | fileIo 异步读写；正文 post-content / 封面 img src 兜底 |
| P1-2 废弃 API | ✅ v1.6.8 | getUIContext/getPromptAction/getHostContext 迁移 |
| P2 详情图片自动加载 | ✅ v1.6.8 | 滚动到底自动追加下一批（仍保留按钮） |
| P2 分类合并 | ✅ v1.6.8 | 多分类用 ` / ` 合并 |

## 8. 复现与工具

```powershell
# 测试基线
node tests/parse.test.mjs; node tests/release.test.mjs
cd MrdsApp; devecocli check arkts

# 站点抓取（Scrapling 静态 Fetcher，无需浏览器）
$py = "C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"
& $py tools\scrapling\probe.py --type route --json
& $py tools\scrapling\probe.py --url "https://best.ghvygkjn.cc/" --type list --json
```

> `tools/scrapling/samples/` 为本地 HTML 快照（含成人文本），已加入 `.gitignore`，不进入版本库。
