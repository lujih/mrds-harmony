# 第二轮站点抓取报告（每日大赛 / Scrapling 实测）

- 抓取时间：2026-11-08 00:00–00:55 (+08:00)
- 抓取工具：Scrapling 0.5.1 静态 `Fetcher`（curl_cffi 指纹）+ `curl` 做头部级验证
- 目标：`MrdsApp` 1.6.9 的线路解析（`DomainResolver.ets`）、站点解析（`SiteService.ets` + `parser.json`）、媒体链路（HLS/图床/AES）
- 快照目录：`tools/scrapling/samples-round2/`（仅 HTML/JSON/headers；图片只取 64 字节头）
- 结论口径：**以线上运行时行为为准**，代码只用来解释运行时。

---

## 0. TL;DR（8 条关键结论）

1. **旧「3 条线路」中转页已彻底下线**：`mrdsy9.com` / `mrdsv4.com` / `mrdsv5.com` 现在都返回 **HTTP 200 + 306~312 字节**的 JS click 页（`加载中...` + `<a href="https://www.raqsayjio.cc/">`），不再是 301/302，也不再输出 `lineAry` / `backupLine` / `words` / `baseTime`。全链路（ybml → gateway → raqsayjio → 内容站）**没有任何 Base64 脚本块**。`probe.py --type route` 实测 `lineAry_suffix=""`、`bases=[]`。
2. **域名后缀在本轮内又轮换了两次**：`ghvygkjn.cc` / `uufzubkdt.cc`（第一轮）→ `mqsoytse.cc` → **`rlhfmqrw.cc`（当前）**。旧后缀不报错，而是 **301 到新后缀**（`actual.ghvygkjn.cc` → `actual.mqsoytse.cc` → `actual.rlhfmqrw.cc`），所以客户端静态兜底后缀靠 301 续命，但每次多一跳。
3. **canonical 直链是 `www.mrds66.com`（Cloudflare）与 `mrds.com`（CloudFront），两者都直出内容页**，任意 path 可用（列表/频道/搜索/详情/分页全 200）。`anxiety.ulnvathjr.cc/ybml.html` 仍在线，但已 301 到 `anxiety.mqsoytse.cc`，页面本文列出 `mrdsy9.com` / `mrds.com` / `mrdsv5.com` / `www.mrds66.com` 四个官方域名（与任务给的 4 个完全一致）。
4. **页面 DOM 结构稳定**：首页仍是 30 张卡片 + 13 个广告 `article`；`post-card-title` / `post-card-info` / `loadBannerDirect(...)` / `data-xkrkllgl` / `data-config` 全部命中。`parser.json` v1 的 8 条列表规则、6 条详情规则**无需改写即可工作**，只有 2 处需要加固（见 §8）。
5. **新增 3 张「锁定卡」**：`/archives/193721/`、`/archives/47559/`、`/archives/161308/` 无 `<h2>`、无 `itemprop="datePublished"`、`post-card-info` **是空的**（`<div class="post-card-info"></div>`）、无 `<img>`，只有 `loadBannerDirect` 封面 + `post-card-mask` + `dateModified`。客户端靠「封面存在就保留」保住这 3 张（共 30 张），标题落到 `未命名内容`；`probe.py` 更严的 `no-title-no-date` 规则会丢（27 张）——**这不是客户端缺陷，也不是模板变更**。
6. **媒体链路完全没变**：HLS 仍是 `hls.ohjzmm.cn/videos5/<md5>/<md5>.m3u8?auth_key=<ts>-<sig>-0-<md5>&v=3&time=0`，图床仍是 `pic.gyezbp.cn`，AES-128-CBC 的 `KEY=f5d965df75336270` / `IV=97b60394abc2fbe1` **实测仍可解出 JPEG 文件头 `FFD8FFE0 00104A46 4946`（JFIF）**。
7. **`auth_key` 实测寿命 ≥ 35 分钟，但 query 参数一个都不能少**：`age=263s` / `742s` / `1163s` / `1804s` / **`2112s`** 全部 200 + `#EXTM3U`；把同一 URL 的 `&v=3&time=0` 去掉立即返回 **400 + 正文 `Bad Request`（11 字节）**。第一轮（4.1 天前）的 URL 现在也是 400（可能已过期，也可能分片被清，无法归因）。`SiteService` 对 `/archives/` 缓存 30 分钟 + CloudFront `Age` 最高 1 663 s，仍在实测有效区间边缘，属于**需要观察的 P1**而非确定失效（§5.3、§7 P1-1 已按实测更正）。
8. **无任何反爬**：8 并发 8×200；`python-requests/2.32.3` UA、空 UA 均 200 全量；无 Referer 校验、无 Cloudflare 挑战（`www.mrds66.com` 有 CF 头但不拦截）、无频控。

---

## 1. 抓取环境与可复现步骤

### 1.1 Python / Scrapling 安装（重要坑）

运行时自带的 Python：

```
C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe   # 3.12
```

`pip install scrapling curl_cffi patchright browserforge` 到该 Python 的 `Lib\site-packages` **可以成功，但会被运行时周期性回收**（本轮实测：00:01 安装成功并跑通，00:14 同解释器 `import scrapling` 已 `ModuleNotFoundError`，`Lib\site-packages` 里 `scrapling*` 被清空）。因此本轮改为**隔离安装目录**：

```bash
$PY -m pip install --target tmp/mrds-pylibs scrapling curl_cffi patchright browserforge pycryptodome
export PYTHONPATH=tmp/mrds-pylibs
```

装出来的版本：`scrapling 0.5.1` / `curl_cffi 0.17.0` / `patchright 1.64.4` / `browserforge 1.2.4`。
注：`scrapling.fetchers` 在 **import 期**就依赖 `patchright`、`browserforge`，缺任一个直接 `ModuleNotFoundError`；**不需要** `scrapling install` 下载浏览器，静态 Fetcher 不启浏览器。

### 1.2 网络

直连即可（域名解析到 `198.18.0.x`，是本机 Clash TUN 的 fake-ip）。**未使用** `HTTPS_PROXY`：`anxiety.*`、`mrdsy9/mrdsv5/mrds66/mrds.com`、`raqsayjio`、`rlhfmqrw`、`hls.ohjzmm.cn`、`pic.gyezbp.cn` 全部直连 200。

### 1.3 只抓文本

所有抓取均为 HTML/JSON；图片只做了 `Range: bytes=0-63` 的 64 字节头读取用于 AES 校验，**未下载任何图片/视频**。m3u8 只请求 TS 清单文件本身（7.8 KB）验证 200/400。

---

## 2. 入口链实测（HTTP 事实）

| URL | 状态 | 字节 | 关键内容 |
| --- | --- | --- | --- |
| `https://anxiety.ulnvathjr.cc/ybml.html` | **301** → `https://anxiety.mqsoytse.cc/ybml.html` | — | `Server: nginx`、`X-Cache: Hit from cloudfront`、`X-Amz-Cf-Pop: HKG61-P1` |
| `https://anxiety.mqsoytse.cc/ybml.html` | 200 | 131 707 | 「回家的路」Typecho 页，`<link rel="canonical" href="https://www.mrds66.com/ybml.html">` |
| `https://capital.mqsoytse.cc/ybml.html` | 200 | 125 670 | 同内容（导航版），链路含 `mrds1.app`、`www.mrds66.com` |
| `https://capital.rlhfmqrw.cc/ybml.html` | 200 | 131 706 | 同内容（新后缀） |
| `https://mrdsy9.com/` | **200** | 308 | JS click 页 `href="https://www.raqsayjio.cc/"` |
| `https://mrdsv5.com/` | **200** | 312 | 同目标 `www.raqsayjio.cc` |
| `https://mrdsv4.com/` | **200** | 306 | 同目标 `www.raqsayjio.cc` |
| `https://mrdsy9.com/archives/199930/` | **200** | 326 | **任意 path 都返回跳转页**（不是 404、不是 301） |
| `https://www.raqsayjio.cc/` | 200 | 12 378 | 「每日大赛官方导航」页，无 Base64、无 `lineAry` |
| `https://www.mrds66.com/` | 200 | 261 931 | 内容首页，`Server: cloudflare`（`mrds66.com` 裸域 301 → www） |
| `https://www.mrds66.com/archives/199930/` | 200 | 182 612 | 详情页，`canonical → www.mrds66.com` |
| `https://mrds.com/` | 200 | 260 468 | 内容首页，`Server: nginx` + CloudFront |
| `https://mrds.com/archives/199930/` | 200 | 182 551 | 详情页 |
| `https://actual.rlhfmqrw.cc/` | 200 | 260 474 | 内容首页（通配子域） |
| `https://www.raqsayjio.cc/archives/199930/` | 404 | 548 | 导航站**不是**内容站，详情 path 无效 |

### 2.1 「回家的路」页里出现的官方域名（原文链接，去重）

```
https://mrdsy9.com                      （×3，正文域名表）
https://mrdsv5.com                      （×1）
https://mrds.com                        （×3）
https://www.mrds66.com/                 （×3，含 canonical 与「每日大赛」入口）
https://mrdsy9.com/?path=/qun.html      （QQ 群跳转）
https://anxiety.mqsoytse.cc            （页面自身镜像）
```

→ 任务给的 4 个域名 `mrdsy9 / mrdsv5 / www.mrds66 / mrds.com` 全部命中，**且页面上没有任何 `lineAry` 承载物**。这就是「新版网关直接给 canonical 链接」的实证。

### 2.2 网关行为判定

- **不是 302**：`mrdsy9.com/` 是 **200 + 308 字节**的 HTML，里面用 `document.getElementById(...).click()` / `window.location.replace(...)` 跳转；`Location` 头不存在。
- **任意路径都跳**：`/archives/199930/` → 200 + 326 字节跳转页。这解释了为什么 `SiteService.request()` 把网关放进 `SEEDS` 后，深层 path 会白跑一趟（见 §7 P1-2）。
- **跳转目标只有一个**：`https://www.raqsayjio.cc/`（三个网关同目标，无随机化）。
- `raqsayjio` 是**导航页**，不是内容站（详情 path 404），它的价值仅在于暴露 `www.mrds66.com`。

---

## 3. 线路模型：旧 3 线路页 → 新 canonical 直链

### 3.1 旧模型（第一轮已验证）

```
gateway(200 JS) → 中转页(Base64) → lineAry/backupLine 后缀
                → https://actual.<suffix> / https://adviser.<suffix> / https://bear.<suffix>
```

### 3.2 新模型（本轮实测）

```
gateway mrdsy9/mrdsv4/mrdsv5 (200, 306~312B, JS click)
        └─> https://www.raqsayjio.cc/  （导航，12KB，无 lineAry）
                └─> https://www.mrds66.com/   ← canonical 直链，可直接当 activeBase
「回家的路」anxiety.ulnvathjr.cc/ybml.html (301→ mqsoytse) ──> 直接列 4 个 mrds 域名
通配子域 actual/adviser/bear.<suffix> 仍然存在且 200，但**不再由页面下发**，只能靠「单词 × 后缀」猜
```

### 3.3 `probe.py --type route` 本轮输出（旧解析器已无输入）

```json
{
  "kind": "route",
  "steps": [
    {"url": "https://mrdsv4.com", "status": 200, "bytes": 306, "jump": "https://www.raqsayjio.cc/"},
    {"url": "https://www.raqsayjio.cc/", "status": 200, "bytes": 10861}
  ],
  "bases": [],
  "base64_len": 0,
  "decoded_len": 0,
  "lineAry_suffix": "",
  "backupLine_suffix": "",
  "word_count": 0,
  "has_baseTime": false
}
```

→ `lineAry` / `backupLine` / `words` / `baseTime` / `aff_code` **全部为空**。`DomainResolver.fetchRoutes()` 的网关分支（第 186–225 行）在本轮会走进 `if (mainSuffix.length === 0 || backupSuffix.length === 0)` → `probeLinks(page)`，而 `page` 是 `raqsayjio` 导航页，`probeLinks` 只保留 host 含 `mrds`/`ulnvathjr` 的链接 → 恰好命中 `www.mrds66.com` → **能恢复**。这是"侥幸可用"，不是设计可用（§7 P0-1）。

---

## 4. 后缀轮换时间线与证据

| 时间 | 观察后缀 | 证据 |
| --- | --- | --- |
| 2026-11-03 ~ 11-05（第一轮） | `ghvygkjn.cc`、`uufzubkdt.cc` | 第一轮快照 `samples/home.html` 里 `best.ghvygkjn.cc`；`SiteConfig.FALLBACK_SUFFIXES` |
| 2026-11-08 00:03 | `mqsoytse.cc` | `anxiety.ulnvathjr.cc` 301 → `anxiety.mqsoytse.cc` |
| 2026-11-08 00:18 | **`rlhfmqrw.cc`** | `actual.mqsoytse.cc` 301 → `actual.rlhfmqrw.cc`；`www.mqsoytse.cc` 301 → **`scekl.rlhfmqrw.cc`**（连单词都重新随机） |

旧后缀的 301 链路（`curl -D -` 实测）：

```
actual.ghvygkjn.cc     → 301 → https://actual.mqsoytse.cc/   → 301 → actual.rlhfmqrw.cc
adviser.ghvygkjn.cc    → 301 → https://adviser.mqsoytse.cc/
bear.uufzubkdt.cc      → 301 → https://bear.mqsoytse.cc/
actual.uufzubkdt.cc    → 301 → https://bear.mqsoytse.cc/     （注意：单词被改写）
```

结论：

1. **后缀轮换是小时级**，一天内至少两代；硬编码后缀必然过期。
2. 旧后缀保留 **301 到新后缀**（不是 NXDOMAIN），所以「单词 × 旧后缀」在 2 跳内仍可达内容 → `DomainResolver.generatedSeeds()` 的兜底逻辑目前**仍然有效**，但每轮轮换都会**加一跳**；`HttpClient.fetchInternal` 的 `for (let hop = 0; hop < 6; hop++)` 上限只能扛 6 代。
3. `actual.uufzubkdt.cc` 被 301 到 `bear.mqsoytse.cc` → **单词不保证保持**，靠「单词 × 后缀」猜的命中率只会随时间下降。
4. 当前可直接用的三个通配单词：`actual` / `adviser` / `bear`（都返回 200 + 260 474 字节全量首页）；`www.mqsoytse.cc` 被改写成 `scekl.rlhfmqrw.cc`（说明单词池还在扩）。

---

## 5. 页面结构与字段（与 `SiteService.ets` / `parser.json` 逐条对照）

### 5.1 首页 / 频道 / 搜索 / 分页

`Scrapling` 结构化计数（`samples-round2/list_*.json`、`search_*.json`）：

| 页面 | cards | ads(`ad-item`) | items | dropped | next | 末页 |
| --- | --- | --- | --- | --- | --- | --- |
| 首页 `/` | 30 | 13 | 27 | 3 | `/page/2/` | 2000 |
| 首页 `/page/2/` | 30 | 0 | 30 | 0 | `/page/3/` | 2000 |
| 频道 `/category/mrds/` | 30 | 5 | 28 | 2 | `/category/mrds/2/` | 1966 |
| 搜索 `/search/吃瓜/` | 30 | 0 | 30 | 0 | `/search/%E5%90%83%E7%93%9C/2/` | 97 |
| 空搜索 `/search/zzzzqqqqxxxx/` | 1 | 0 | 0 | 1 | 302 → `/search-empty/` | — |

> `dropped` 是 `probe.py` 的**严格规则**（无 title 且无 date 即丢）；客户端第 343 行的规则是「title、dateIso、cover 三者全空才丢」，所以客户端实际是 30/30，`probe.py` 是 27/30。**差异来源已定位，不是解析退化**。

选择器命中（首页 HTML 计数，`_analyze.py`）：

| 记号 | 次数 | 对应 `parser.json` 规则 |
| --- | --- | --- |
| `<article` | 43 | 客户端 `HtmlUtil.blocks(html,'article')` |
| `class="ad-item"` | 13 | 跳过广告 |
| `class="post-card-title"` | 27 | `list.title[0]` |
| `class="post-card-info"` | 30 | `list.infoBlock` |
| `loadBannerDirect` | 44 | `list.cover[0]` |
| `itemprop="url mainEntityOfPage"` | 30 | 客户端硬编码（`parser.json` 未收录） |
| `itemprop="datePublished" content=` | 27 | `list.dateMeta` |
| `class="wraps"` | 16 | `list.badge` |
| `page-navigator` | 1 | 分页容器 |
| `post-card-mask` | 45 | 未使用（可用于识别锁定卡） |
| `data-bg` | **0** | `list.cover[2]` 本轮未命中（历史模板沿用，保留即可） |

字段对照表：

| 字段 | 站点结构 | `parser.json` v1 | `SiteService.ets` | 结论 |
| --- | --- | --- | --- | --- |
| 详情链接 | `<meta itemprop="url mainEntityOfPage" content="/archives/NNN/">` | **未收录** | 第 289 行硬编码 | ✅ 可用；`parser.json` 未覆盖（远程改不了） |
| 标题 | `<h2 class="post-card-title">`（27/30） | `list.title[0]` | 第 302–309 行 + `<div class="wrap"` 截断 | ✅ 可用 |
| 标题兜底 | 3 张锁定卡无 h2、无 `<img>` | `list.title[1]` = 任意 `<h2>`（命中 0） | 第 310–315 行 `img alt` 也命中 0 | ⚠️ 3 张卡标题落 `未命名内容`（封面正常）；`probe.py` 直接丢卡 |
| 封面 | `loadBannerDirect('URL', ...)`（`data-bg` 本轮 0） | `list.cover[0]` | 第 318–320 行 | ✅ 30/30 |
| 作者 | `<div class="post-card-info">` 内 `itemprop="author"` | `list.author` | 第 323–326 行 | ✅ 27/30（3 张锁定卡 info 为空） |
| 日期 | `itemprop="datePublished" content="2026-11-06T23:40:00+08:00"` | `list.dateMeta` | 第 327 行 | ✅ 27/30（锁定卡只有 `dateModified`） |
| 日期文本 | `itemprop="datePublished">…</span>` | `list.dateText` | 第 328–331 行 | ✅ 可用 |
| 分类 | `post-card-info` 内多个 `<span>` | — | 第 332–339 行（` / ` 连接） | ✅ 可用（1–3 个/卡） |
| badge | `<span class="wraps">热搜 HOT</span>` | `list.badge` | 第 340 行 | ✅ 可用（16/30） |
| 分页 next | `<li class="next"><a href="/page/2/">` | `search.next` | 第 366 行（自己拼 path + `html.indexOf(nextPath)`） | ✅ 可用 |
| 广告剔除 | `<article …> ` 头 400 字符含 `ad-item` | — | 第 286–288 行 | ✅ 13 个全部剔除 |
| 搜索归一化 | h1「包含关键字 吃瓜 的文章」 | — | 第 237 行 `trim().toLowerCase().replace(\s+,'')` | ✅ 与站点一致（实测 `吃瓜` → 30 条 / 97 页） |
| 空搜索 | 302 → `/search-empty/`，`post-title no-content` | — | 由 `isContent`/空列表处理 | ✅ 可用 |

**结论**：列表侧的 8 条 `parser.json` 规则**全部仍然有效**，没有任何结构断裂。唯一「退化」是 3 张锁定卡缺 h2/datePublished，属于站点新增内容形态，不是模板变更。

> 为什么是 27/30 而不是 30/30：`193721` / `47559` / `161308` 三张卡的 `post-card-info` 是**空 div**（`<div class="post-card-info"></div>`）、无 `<h2>`、无 `<img>`、无 `datePublished`，只有 `dateModified` + 封面。**正则对 30/30 都能命中容器，只是这 3 张里没内容**——所以不是选择器失效。

> 7 条规则 × 30 卡命中矩阵（v1 与 v2 完全一致，见 §8 验证）：

```
title 27 | cover 30 | infoBlock 27(非空) | author 27 | dateMeta 27 | dateText 27 | badge 16
```

### 5.2 详情页

`/archives/199930/`（多视频样本，2 个 dplayer）与 `/archives/200500/`、`/archives/199989/`、`/archives/200413/`（单视频样本）：

| 字段 | 站点结构 | `parser.json` | `SiteService.ets` | 实测 |
| --- | --- | --- | --- | --- |
| 标题 | `<h1>` ×1 | `detail.title[0]` | 第 379–381 行 | ✅ |
| canonical | `<link rel="canonical" href="https://www.mrds66.com/archives/199930/">` | — | 未用 | ✅ 可作为「换域名后固定 canonical」依据 |
| JSON-LD | `application/ld+json` ×2（`BlogPosting`） | — | 第 384–388 行用正则从原文取 `author/datePublished/duration/articleSection` | ✅ 值一致 |
| 正文起点 | `itemprop="articleBody"`（offset 82 275） | `detail.bodyStart` | 第 398–400 行 | ✅ |
| 正文终点 | `<div class="tags"`（另有 `<footer`） | `detail.bodyEnd` | 同上 | ✅ |
| 正文规模 | `articleBody→tags` = 20 670 B，11 图 / 18 段 | — | 上限 40 000 截断 | ✅ 未触顶 |
| 图片属性 | `data-xkrkllgl` ×11（全命中），另有 `data-src`/`src` 兜底未触发 | `detail.imageAttrs` | 第 426–431 行 | ✅ |
| 标签 | `<div class="tags"><div class="keywords"><a href="/tag/…">`，6 个 | — | 未解析（UI 未用） | ✅ 可选 |
| 视频容器 | `<div class="dplayer" data-config='{…}'>` ×1 或 ×2 | `detail.videoConfig` | 第 255 行 `HtmlUtil.all(...,4)` | ✅ 199930 拿到 2 个 |
| 视频 URL | JSON 内 `video.url`，`"type":"hls"` | `detail.videoUrl` | 第 256–275 行（JSON 优先，正则兜底，`\\/`→`/`） | ✅ 但 URL 带 `&v=3&time=0` 尾巴，正则 `[^"]+\.m3u8[^"]*` 能覆盖 |
| 额外字段 | `video_h265`（0 条）、`video_player_ads`（2 条）、`ads_duration/ads_skip/autoplay/screenshot/theme/volume` | — | 未解析 | 站点新数据，客户端不用也无害 |
| og:image | `https://www.mrds66.com/usr/themes/Mirages/images/social.jpg` | — | 第 389 行 `ogCover` | ⚠️ **站点级占位图**，不是封面（§7 P2-1） |
| 相关推荐 | 本轮 4 个样本 `has_related_block=false` | — | 未用 | ✅ 与第一轮一致 |

### 5.3 媒体链路（HLS / 图床 / AES）

**HLS**

```
https://hls.ohjzmm.cn/videos5/2f7c63f150c72128226def01354d5666/2f7c63f150c72128226def01354d5666.m3u8
        ?auth_key=1794067915-6aef4dcb8c858-0-02945b4a7be83cd3a53ad86&v=3&time=0
```

| 项 | 本轮实测 | 第一轮 | 变化 |
| --- | --- | --- | --- |
| HLS 域名 | `hls.ohjzmm.cn` | `hls.ohjzmm.cn` | **未变** |
| 路径 | `/videos5/<md5>/<md5>.m3u8` | 同 | 未变 |
| 鉴权 | `auth_key=<unix_ts>-<sig>-0-<md5>` + `&v=3&time=0` | 同结构 | 未变 |
| 清单内容 | `#EXTM3U` / `#EXT-X-VERSION:3` / `#EXT-X-KEY:METHOD=AES-128,URI=…` / `#EXT-X-WJ-T:-0` | 同 | 未变（HLS 自带 AES-128 分片加密） |
| `auth_key` 时间戳 | = 页面渲染时间（`1794067915` = 2026-11-08 00:11:55 +08） | — | — |

**`auth_key` 时效与 query 完整性（关键，结论已按实测更正）**

| 样本 | URL age | query | 结果 |
| --- | --- | --- | --- |
| `/archives/199989/` | 263 s | 完整（含 `&v=3&time=0`） | **200**，7 860 B，`#EXTM3U` |
| `/archives/178419/` | 742 s | 完整 | **200** |
| `/archives/192659/` | 1 163 s | 完整 | **200** |
| `/archives/173965/` | 1 804 s | 完整 | **200** |
| `/archives/199930/` | **2 112 s** | 完整 | **200**，2 968 B，`#EXTM3U` + `#EXT-X-KEY:METHOD=AES-128` |
| `/archives/199930/` | 2 112 s | **删掉 `&v=3&time=0`** | **400**，11 B，正文 `Bad Request` |
| 第一轮 `/archives/199930/` | **4.1 天** | 完整 | **400**，11 B（可能过期，也可能分片已清） |
| `/archives/200413/` | — | 完整 | `curl_cffi` HTTP/2 `INTERNAL_ERROR`（curl 92），重试可通 |

→ 结论：

1. **`auth_key` 不是 10 分钟时效**（本轮早期基于「截断 URL 返回 400」得出过这个数字，已证伪并更正——把 `&v=3&time=0` 加回去同一时刻就是 200）：实测 **2 112 s（35 分钟）仍 200**，有效期上限在 35 分钟 ~ 4 天之间，本轮无法更精确（当前后缀一代 `rlhfmqrw.cc` 才建立 ~30 分钟，线上 HTML 里的 key 没有更老的样本）。
2. **`&v=3&time=0` 是签名的一部分**：丢掉即 `400 Bad Request`。客户端把 `videoUrls[0]` 原样交给 AVPlayer（`VideoTab.ets:92,172`），**目前没问题**；但任何"清洗 URL / 去 query"的改动都会直接打成 400。
3. 站点 HTML 仍被 CloudFront 缓存（`Age` 实测最高 1 663 s），所以同一份 HTML 里的 `auth_key` 时间戳会不断变老；30 分钟本地缓存 + 27 分钟 CDN 缓存叠加，理论上限已接近 4 天—35 分钟区间的下沿。

**图床 / AES**

| 项 | 本轮实测 | 第一轮 | 结论 |
| --- | --- | --- | --- |
| 图床域名 | `pic.gyezbp.cn` | `pic.gyezbp.cn` | **未变** |
| 路径 | `/upload_01/xiao/YYYYMMDD/<19位>.jpeg` | 同 | 未变 |
| 响应头 | `Content-Type: binary/octet-stream`、`x-amz-server-side-encryption: AES256`、`Etag`、`Last-Modified` | 同 | 未变（S3 静态加密与站点 AES 无关） |
| 密文特征 | 前 64 字节无 `FFD8`/`PNG` 魔数（`093de3b1fc4af46ff223ac4c…`） | 同 | 仍是密文 |
| 用项目 `IMAGE_KEY/IV` 解密 | `AES-128-CBC` → **`FFD8FFE0 00104A46 4946`（JFIF）** | — | **key/iv 仍适用** |
| 其它 | 3 张图前 64 字节密文完全相同（首块明文=JPEG 头，符合 CBC + 固定 IV） | — | 语义正确 |

`SiteConfig.IMAGE_KEY = f5d965df75336270`、`IMAGE_IV = 97b60394abc2fbe1` —— 与站点 `tbxw/zzz.js` 一致，**不需要改**。

---

## 6. 反爬 / 频控 / CDN

| 测试 | 结果 |
| --- | --- |
| 8 并发 `GET /?n=1..8` | 8 × 200，无 429 / 无挑战页，耗时 0.47–2.28 s |
| `User-Agent: python-requests/2.32.3` | 200，260 474 B 全量 |
| 空 `User-Agent` | 200，260 474 B 全量 |
| 无 Referer 取 m3u8 | 200（有 Referer 也 200） |
| `www.mrds66.com` 5 连发 | 5 × 200 |
| CDN | `www.mrds66.com` = Cloudflare（`CF-RAY`，无挑战）；`mrds.com` / `*.rlhfmqrw.cc` = CloudFront（`X-Cache: Hit`，`Age` 最大 1 663 s） |
| 缓存验证器 | **HTML 无 `ETag` / `Last-Modified`**（列表与详情都是），只有 `Age`/`X-Cache` |

→ 客户端的条件请求分支（`If-None-Match` / `If-Modified-Since`，`HttpClient.ets` 第 121–135 行）**永远不会触发 304**；缓存只剩 `maxAgeMs` 硬过期这一条路。这不影响正确性，但意味着「详情 30 分钟缓存」是纯本地决定，与服务端新鲜度无关。

---

## 7. 与客户端代码的差异与风险（P0/P1/P2）

### P0-1 `DomainResolver.probeLinks()` 的白名单会随域名体系失效

`DomainResolver.ets:145`

```ts
if ((host.indexOf('mrds') >= 0 || host.indexOf('ulnvathjr') >= 0) && …) origins.push(origin);
```

- 本轮「回家的路」恰好只列 `mrds*` 域名 → **仍能解析**（`movf` 期望成立）。
- 但站点的**内容域后缀从来不含 `mrds`**（历史 `ghvygkjn.cc` / `uufzubkdt.cc` / `mqsoytse.cc` / `rlhfmqrw.cc`，导航域 `raqsayjio.cc`），一旦「回家的路」改成只写镜像域名（这是站点历来的演化方向），`probeLinks` 会 **0 命中 → 直接返回 `[]`**，兜底链断掉。
- 建议：白名单改成「排除已知网关 + `isContent()` 验证」，正则放宽为 `(mrds|ulnvathjr|mqsoytse|rlhfmqrw|raqsayjio|\.(cc|cn|com|app)$)`；`probeContent()` 已经是可靠闸门，不需要靠 host 名猜。

### P0-2 `FALLBACK_SUFFIXES` 落后两代，只剩 301 续命

`SiteConfig.ets:49`

```ts
static readonly FALLBACK_SUFFIXES: string[] = ['ghvygkjn.cc', 'uufzubkdt.cc'];
```

- 两者都已 301 到 `mqsoytse.cc` → `rlhfmqrw.cc`，能通但**每代加一跳**；`HttpClient.fetchInternal` 上限 6 跳。
- 建议：`['rlhfmqrw.cc', 'mqsoytse.cc', 'ghvygkjn.cc']`（新→旧），并把 `DOMAIN_WORDS` 前 3 位固定为 `actual, adviser, bear`（本轮实测三个都 200）。
- 同时把 `generatedSeeds()` 的 8 个上限改成「3 单词 × 2 后缀 + 2 个 canonical 直链」，避免旧后缀占满配额。

### P1-1 详情 30 分钟缓存 + CDN 27 分钟缓存 → `auth_key` 老化（需观察，非确定失效）

- `SiteService.ets:113`：`path.startsWith('/archives/') ? 30*60*1000 : 5*60*1000`
- 实测 `auth_key` **≥ 2 112 s（35 分钟）仍 200**；上限未知（第一轮 4.1 天的 URL 已 400，但无法区分"过期"与"分片被清"）。
- 风险叠加：本地缓存 30 min + CloudFront `Age` 最高 1 663 s ≈ 27 min ⇒ 最坏可拿到「渲染后 57 分钟」的 `auth_key`，已越过实测有效下沿 35 分钟。
- 建议（按代价排序）：
  1. `/archives/` 的 `maxAgeMs` 降到 **15 分钟**（成本最低，仍覆盖正常浏览）；
  2. `PlayerPage` 在 `AVPlayer` 报错时 **强制重取详情一次**（跳过缓存，URL 追加 `_t=Date.now()`，用 `fetchPage` 而非 `getPageCached`）；
  3. 播放前校验 `auth_key` 时间戳：若 `now - ts > 1800s` 直接重取，不等播放器报错。

### P1-1b `auth_key` 的 query 不能被裁剪（新增约束）

- 实测：`...m3u8?auth_key=<ts>-<sig>-0-<md5>` **去掉 `&v=3&time=0`** → `400 Bad Request`（11 B）；完整 URL 同时刻 200。
- 现状安全：`SiteService.videoUrlsOf()` 保留完整 URL，`VideoTab.ets:92,172` 原样传给 `AVPlayer`。
- 约束写进代码注释/测试：任何 URL 规范化（`new URL().search = ''`、`split('?')[0]`、缓存 key 化）都不得作用于播放地址；`tests/parse.test.mjs` 建议新增一条断言：`videoUrl` 必须包含 `auth_key=` **且** `v=3`。

### P1-2 网关种子对深层 path 是纯损耗（每个种子 2 跳）

- `mrdsy9.com/archives/199930/` 返回 **200 + 326 B 跳转页**（不是 404/301），`HttpClient.gatewayTarget()` 会把 `href` 当跳转目标，**丢掉原 path** → 落到 `raqsayjio` 首页 → `isContent()=false` → `SiteService.request()` 记一次失败继续下一个种子。
- 每个网关种子因此浪费 **2 次请求 + 超时预算**，而 `SEEDS`/`MIRRORS` 里网关占多数。
- 建议：`request(path)` 里对 `DomainResolver.isGateway(seed)` 且 `path !== '/'` 的种子**直接跳过**；把 `www.mrds66.com` / `mrds.com` 提到 `SEEDS` 最前。

### P1-3 `probeLinks()` 只取前 3 个 origin，可能永远轮不到 canonical

`DomainResolver.ets:142,146`：`origins.length < 6` 与 `origins.length < 3` 双限。

- 本轮「回家的路」域名出现顺序是 `mrdsy9`(×3) → `mrds.com`(×3) → `mrdsv5`(×1) → **`www.mrds66.com` 排第 4**，被 `origins.length < 3` 截断，`probeContent` 不会探测它。
- 结果：`routes()` 只拿到 `https://mrds.com`（`mrdsy9`/`mrdsv5` 探测失败），**canonical 主域被漏掉**。
- 建议：上限提到 6；或对 `www.mrds66.com` / `mrds.com` 做优先排序。

### P2-1 `og:image` 是站点占位图，不能当详情封面

`detail_199930.html` 的 `og:image` = `https://www.mrds66.com/usr/themes/Mirages/images/social.jpg`（全站统一）。`SiteService.ets:389` 取它作 `ogCover`，若后续逻辑用它填 `cover`，详情页会显示站点 logo 而不是内容首图。建议只把正文首图当封面，`og:image` 仅作兜底并排除 `social.jpg`。

### P2-2 锁定卡（无标题/无日期）的呈现

3 张卡（`193721`、`47559`、`161308`）的 `post-card-info` 为空、无 `<h2>`、无 `<img>`，只有 `dateModified` + `loadBannerDirect` 封面。客户端保留（✅，因为 `cover` 非空），标题落 `未命名内容`、作者兜底「每日大赛」（✅）。可选优化：标题为空时用 `dateModified` 生成「11-07 更新」这类占位标题（比「未命名内容」可读）。

### P2-3 条件请求是死代码（非缺陷）

站点 HTML 不带 `ETag`/`Last-Modified`，`HttpClient` 的 304 分支永不命中。不影响正确性，但文档/测试里不要再假设「304 省流量」。

### P2-4 HLS 侧偶发 HTTP/2 `INTERNAL_ERROR`

`hls.ohjzmm.cn` 对 `curl_cffi` 偶发 `HTTP/2 stream 1 reset (error 0x2)`；换 `curl`/重试即恢复。建议播放失败重试时换一次连接（AVPlayer 侧表现为 `onError`），不要在同一个连接上死磕。

---

## 8. 建议的 `parser.json`（v2，可直接替换仓库根 `parser.json`）

改动点（相对 v1，全部限定在**现有 `ListRules`/`DetailRules` 字段类型内**，不改客户端也能远程生效）：

1. `list.title` 第 1 条放宽为 `class="[^"]*post-card-title[^"]*"`（原规则要求 class 值**恰好**是 `post-card-title`，站点一旦加 `no-content` 之类的 token 就全废）；保留「任意 h2」；第 3 条加 `<img … alt>` 兜底（本轮 0 命中，但旧模板有图无标题时可用）。
2. `list.cover` 增加 `data-original` / `data-src`（历史模板回归命中），`data-bg` 保留，`<img src>` 放最后（避免命中头像/占位图）。
3. `list.infoBlock` 的 class 属性放宽（允许附加 token / 无引号写法），本轮 0 影响、纯冗余。
4. `list.author` / `dateMeta` / `dateText` / `badge`：**与 v1 完全一致**（实测未变，不动）。这四项在 `ListRules` 里是 `string`，远程无法加候选，改结构就得发版。
5. `detail.imageAttrs` 增加 `data-original`（`data-xkrkllgl` 仍排第 1）。
6. `detail.videoUrl` **不变**——实测 `"url"\s*:\s*"(https?:[^"]+\.m3u8[^"]*)"` 已完整保留 `&v=3&time=0`（2/2 命中）。
7. `search.next` 不变（实测命中）。

```json
{
  "version": 2,
  "updatedAt": "2026-11-08",
  "list": {
    "title": [
      "<h2[^>]*class=\"[^\"]*post-card-title[^\"]*\"[^>]*>([\\s\\S]*?)</h2>",
      "<h2[^>]*>([\\s\\S]*?)</h2>",
      "<img[^>]*alt=\"([^\"]+)\"[^>]*>"
    ],
    "cover": [
      "loadBannerDirect\\('([^']+)'",
      "loadBannerDirect\\(\"([^\"]+)\"",
      "data-bg=\"([^\"]+)\"",
      "data-original=\"([^\"]+)\"",
      "data-src=\"([^\"]+)\"",
      "<img[^>]*src=\"([^\"]+)\""
    ],
    "infoBlock": "<div[^>]*class=\"?post-card-info\"?[^>]*>([\\s\\S]*?)</div>",
    "author": "itemprop=\"author\"[^>]*>([\\s\\S]*?)</span>",
    "dateMeta": "itemprop=\"datePublished\" content=\"([^\"]+)\"",
    "dateText": "itemprop=\"datePublished\"[^>]*>([\\s\\S]*?)</span>",
    "badge": "<span class=\"wraps\">([^<]*)</span>"
  },
  "detail": {
    "title": [
      "<h1[^>]*>([\\s\\S]*?)</h1>",
      "<meta property=\"og:title\" content=\"([^\"]+)\""
    ],
    "bodyStart": "itemprop=\"articleBody\"",
    "bodyEnd": [
      "<div class=\"tags\"",
      "<footer"
    ],
    "imageAttrs": [
      "data-xkrkllgl",
      "data-src",
      "data-original",
      "src"
    ],
    "videoConfig": "data-config='([\\s\\S]*?)'",
    "videoUrl": "\"url\"\\s*:\\s*\"(https?:[^\"]+\\.m3u8[^\"]*)\""
  },
  "search": {
    "next": "class=\"next\"[\\s\\S]{0,120}?href=\"([^\"]+)\""
  }
}
```

> **验证（本轮实测）**：把上面 26 条正则全部 `re.compile` 通过；用 `samples-round2/actual_mqsoytse_cc_.html`（30 卡）回归，v1 与 v2 的命中数**完全一致**：`title 27 / cover 30 / infoBlock 27(非空) / author 27 / dateMeta 27 / dateText 27 / badge 16`；用 `detail_199930.html` 回归：`title` 命中、`data-xkrkllgl` 11 张、`data-config` 2 个、`m3u8` 2 条且 query 完整（末尾 `…&v=3&time=0`）。
>
> **落盘前注意**：`ParserConfig.parse()` 会校验「每条正则必须能编译」；`ListRules` 里 `author`/`dateMeta`/`dateText`/`badge`/`infoBlock` 是 `string` 而非 `string[]`，所以 v2 **只动了数组型字段**（`title[]`/`cover[]`/`imageAttrs[]`/`bodyEnd[]`）和单值正则的写法，远程下发即生效，无需发版。

---

## 9. 线路种子建议（`SiteConfig` / `DomainResolver`）

不改代码即可生效的优先级（下发顺序即尝试顺序）：

| 常量 | 现状 | 建议 |
| --- | --- | --- |
| `DEFAULT_BASE` / `SEEDS[0]` | `https://www.mrds66.com` | 保持不变（本轮 200、canonical、Cloudflare 无挑战） |
| `SEEDS[1]` | `https://mrds.com` | 保持（200，CloudFront） |
| `SEEDS[2..]` | `anxiety.ulnvathjr.cc`、`mrdsy9`、`mrdsv5`、`mrdsv4`、`mrdsy7`、`mrdsv3` | 把网关类（`mrdsy*`/`mrdsv*`）**移到末尾**，前面插入 `https://actual.rlhfmqrw.cc`（当前后缀）；否则每个深层 path 都先被网关浪费 2 跳 |
| `FALLBACK_SUFFIXES` | `['ghvygkjn.cc','uufzubkdt.cc']` | `['rlhfmqrw.cc','mqsoytse.cc','ghvygkjn.cc']` |
| `DOMAIN_WORDS` | 12 个随机单词 | 前 3 位固定 `actual, adviser, bear`（本轮 3/3 命中 200） |
| `HOME_WAY` | `anxiety.ulnvathjr.cc/ybml.html` | 保留（301 可达），另加 `capital.rlhfmqrw.cc/ybml.html` 作第二跳（同内容、无 301） |
| `GATEWAYS` | `mrdsy9/mrdsv5/www.mrds66/mrds.com/mrdsv4/mrdsy7/mrdsv3` | 把 `www.mrds66.com` / `mrds.com` **移出 GATEWAYS**（它们是内容站，`isGateway()` 已特判，但从这里删掉可避免「网关分支」误用） |

推荐的最小改动（3 行）：

```ts
// SiteConfig.ets
static readonly FALLBACK_SUFFIXES: string[] = ['rlhfmqrw.cc', 'mqsoytse.cc', 'ghvygkjn.cc'];
static readonly DOMAIN_WORDS: string[] = ['actual','adviser','bear','african','active','apple','animal','album','agent','angry','able','adult'];
// DomainResolver.ets: HOME_WAY 增加备份
private static readonly HOME_WAY_BACKUP: string = 'https://capital.rlhfmqrw.cc/ybml.html';
```

`generatedSeeds()` 建议改为「单词 × 后缀 6 个 + `www.mrds66.com` + `mrds.com`」，不要 8 个全给「单词 × 后缀」（旧后缀优先时会先吃 2 跳）。

---

## 10. 快照清单（`tools/scrapling/samples-round2/`，仅文本）

| 文件 | 说明 |
| --- | --- |
| `ybml_final.html` / `capital_mqsoytse_cc_ybml_html.html` | 「回家的路」301 终点页（131 707 B / 125 670 B），列出 4 个官方域名 |
| `ybml_hop1.headers` / `ybml_final.headers` | 301 与最终响应头（CloudFront / nginx） |
| `mrdsy9.com.html`、`mrdsv5.com.html`、`mrds66.com.html` | 网关页原文（308/312 B）与 `mrds66.com` 裸域 301 |
| `mrds.com.html`、`actual_mqsoytse_cc_.html`、`adviser_*.html`、`bear_*.html` | 内容首页三份（同一份 260 443 B） |
| `raqsayjio.html` | 新网关跳转目标：官方导航页（12 378 B，无 lineAry） |
| `detail_199930.html`、`detail_200648.html`、`detail_200781.html` | 详情页（多视频/单视频） |
| `category_mrds.html`、`category_mrds_p2.html`、`home_p2.html` | 频道/分页 |
| `search_chiigua.html`、`search_empty.html` | 搜索命中 / 空搜索 302→`/search-empty/` |
| `list_home.json`、`list_p2.json`、`list_category.json`、`search_chiigua.json`、`search_empty.json` | Scrapling 结构化输出（counts/pagination/items） |
| `parser.proposed.json` | §8 建议的 `parser.json` v2 实体文件（可直接替换仓库根 `parser.json`） |
| `.gitignore` | `*` + `!.gitignore`，保证本目录（成人向文案快照）永不入库 |
| `*.headers` | 各 URL 的响应头（用于判断 301/200、`Age`、`X-Cache`） |
| `_analyze.py`、`_detail.py`、`_dropped.py` | 本轮就地分析脚本（选择器计数 / 详情字段 / 锁定卡） |

复现命令：

```bash
$PY = C:/Users/33696/.dsh/dsh-runtimes/dsh-primary-runtime/dependencies/python/python.exe
export PYTHONPATH=tmp/mrds-pylibs

$PY tools/scrapling/probe.py --url https://actual.rlhfmqrw.cc/ --type list --json
$PY tools/scrapling/probe.py --url https://actual.rlhfmqrw.cc/archives/199930/ --type detail --json
$PY tools/scrapling/probe.py --type search --keyword 吃瓜 --site https://actual.rlhfmqrw.cc --json
$PY tools/scrapling/probe.py --type route --json          # 现在只回干净的 steps + 空 lineAry
```

---

## 11. 与第一轮报告（`docs/review/site-crawl.md`）的差异汇总

| 维度 | 第一轮（11-03/11-05） | 第二轮（11-08） | 影响 |
| --- | --- | --- | --- |
| 线路页 | Base64 + `lineAry`/`backupLine`（3 条线路） | **不存在**，网关 200 JS click → 导航页 | `DomainResolver` 网关分支退化，只能靠 `probeLinks` 侥幸命中 |
| 内容后缀 | `ghvygkjn.cc` / `uufzubkdt.cc` | **`rlhfmqrw.cc`**（`mqsoytse.cc` 已 301） | 硬编码后缀过期；301 链加长 |
| 网关状态码 | 200 + 301 B JS 页 | 200 + 306~312 B JS 页 | 行为一致，`gatewayTarget()` 仍适用 |
| 首页结构 | 30 卡 + 13 广告 | 30 卡 + 13 广告（+3 张锁定卡） | 需封面兜底 |
| 详情多视频 | 2 个 dplayer | 2 个 dplayer（199930） | 无变化 |
| HLS | `hls.ohjzmm.cn` | `hls.ohjzmm.cn` | 无变化 |
| 图床 | `pic.gyezbp.cn` | `pic.gyezbp.cn` | 无变化 |
| AES key/iv | 未逐字节验证 | **解密出 JFIF 头，仍适用** | 无需改常量 |
| 反爬 | 无 UA/频控 | 无 UA/频控（8 并发全 200） | 无变化 |
