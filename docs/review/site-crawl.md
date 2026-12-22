# 每日大赛站点抓取与解析覆盖度报告

- 抓取时间：2026-11-03 22:48–23:10（Asia/Shanghai）
- 工具：`tools/scrapling/probe.py`（Scrapling 0.5 静态 Fetcher / curl_cffi 指纹，**未启动浏览器**）
- 对照对象：`MrdsApp/entry/src/main/ets/service/SiteService.ets`、`DomainResolver.ets`、`SiteConfig.ets`、`tests/parse.test.mjs`
- 快照目录：`tools/scrapling/samples/`（仅 HTML/JSON 文本，未下载任何图片/视频）
- 本报告只做只读分析，未修改 App 源码、`tests/fixtures` 或构建配置

---

## 0. 结论摘要

| # | 结论 | 影响 |
| --- | --- | --- |
| 1 | 站点无 UA 门槛、无限速、无 Cloudflare；`python-requests` UA 也能拿全量 HTML；连发 8 次全部 200 | 静态 Fetcher 足够，**不需要** StealthyFetcher/Playwright |
| 2 | 首页 43 个 `<article>` = **30 真实 + 13 广告**；真实卡片中 **3 张无标题无日期**被客户端静默丢弃（27/30 入库，-10%） | 列表缺内容，无告警 |
| 3 | 详情页有 **1–2 个 `div.dplayer[data-config]`**（同一文章多段视频），客户端只取第一个 | 第二段视频永久不可播 |
| 4 | `duration` 恒为 `PT10M15S`（8/8 篇相同），是模板常量不是真实时长 | UI 全部显示 10:15 |
| 5 | HLS：m3u8 在 `hls.ohjzmm.cn`，AES-128 key / 分片在 `mts.hhjd.mobi`、`ts.zhixunkeji.xyz`（**每次请求轮换**）；`auth_key` 是 30–60 分钟级签名，抓到的页面里已过期 31 分钟仍可播 | 播放链路依赖 3 个额外域名 + 时效签名，缓存详情页 30 分钟有失效风险 |
| 6 | 搜索空结果 = **302 → `/search-empty/`**；另有 JSON 接口 `GET /action/api/search?s=<kw>` → `{"total":N}` | 可精确区分「无结果」与「解析失败」 |
| 7 | 搜索词被服务端**小写化并去空格**（`COS`→`cos`、`校园 学生`→`校园学生`），而客户端用原词拼 `nextPath` → **大写/含空格关键词第 1 页就判定「没有下一页」** | 分页断流（实测 COS/AI/PMV 三个词均触发） |
| 8 | 线路页后缀已变为 `ghvygkjn.cc`（主）/ `uufzubkdt.cc`（备），另观测到第三个 `hrjbyrbw.cc`；`SiteConfig.FALLBACK_SUFFIXES` 仍是 `coeeyore.cc / xpqdldpyj.cc` | 静态兜底全部过期（旧子域仍 301 到新域，暂时还能救） |
| 9 | 404 详情页返回 **HTTP 404**，但 103KB 模板里含 `post-card-container` → `DomainResolver.isContent()` 判真 | 不存在的内容被当「空页」处理，而不是「已删除」 |
| 10 | 正文 `<p>` 里 2–3 段是噪声（`关键词：#…`、`QQ群：…`、`最新地址…`），客户端 `isNoise()` 只滤掉「最新地址」一类 | 详情页正文夹带广告文案（实测 3 段正文里 2 段是噪声） |

---

## 1. 抓取环境与方法

```powershell
$py = 'C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
& $py -m pip install scrapling curl_cffi patchright browserforge   # 0.5 的 fetchers 包 import 期即需要后三者
& $py tools\scrapling\probe.py --type route --json
& $py tools\scrapling\probe.py --url "https://best.ghvygkjn.cc/" --type list --save tools\scrapling\samples
```

- **直连可用，全程未用代理**（Clash 未开）。`--clash` / `--proxy` 仅在网络重置时备用。
- Scrapling 0.5 的 `Fetcher.get()` 返回 `Response`（继承 `scrapling.parser.Selector`），
  可直接 `.css()` / `.xpath()` / `.re()`；`body` 为 `bytes`，需 `decode('utf-8')`。
- 站点为服务端渲染（Typecho + `Mirages` 主题，`meta name="template" content="Mirages"`），
  **列表/详情/搜索全部静态可解析**，无需 JS 渲染。

---

## 2. 站点拓扑与线路解析

```
mrdsv4.com / mrdsv5.com / mrdsy7.com        ← 官方入口：200 + 301 字节 JS 跳转页（不是 302）
        └─ <a id="随机" href="https://www.hbyuiuzp.cc/">加载中…</a> + click()/location.replace()
                └─ www.hbyuiuzp.cc           ← 「3 条线路」中转页（37 KB，内嵌 Base64）
                        ├─ lineAry  ×3 = protocol//<words.random()>.ghvygkjn.cc
                        └─ backupLine×3 = protocol//<words.random()>.uufzubkdt.cc
mrds.com / www.mrds66.com                   ← 直接出内容（canonical 域，262 KB）
actual|adviser|bear.<旧后缀>                 ← 301 跳到当前内容域（兼容壳）
```

实测（`probe.py --type route`）：

| 项 | 值 |
| --- | --- |
| 网关 | `https://mrdsv4.com` → 200, 301 B, jump `https://www.hbyuiuzp.cc/` |
| 中转页 | `https://www.hbyuiuzp.cc/` → 200, 37 486 B |
| Base64 blob | 35 908 字符（页面里唯一 ≥500 字符的 base64），解码后 27 338 B 完整 HTML |
| `lineAry` 后缀 | `ghvygkjn.cc` |
| `backupLine` 后缀 | `uufzubkdt.cc` |
| 单词表 | 306 个英文单词（`abandon…chair`），`words.random()` 每次随机取一个 → **任意单词子域都有效** |
| 候选探测 | `actual.ghvygkjn.cc` / `adviser.ghvygkjn.cc` / `bear.uufzubkdt.cc` 均 200 且直出内容（43 `<article>`） |
| 额外脚本 | `baseTime = parseInt(Date.now()/7200000)`（2 小时桶，未参与线路生成）、`aff_code()`、`contactLines`（回家的路/官方推特/QQ群/地址发布页） |

**旧种子仍可用但是 301 壳**：

| 种子 | 301 目标 |
| --- | --- |
| `actual.coeeyore.cc` | `https://best.ghvygkjn.cc/` |
| `adviser.coeeyore.cc` | `https://best.ghvygkjn.cc/` |
| `bear.xpqdldpyj.cc` | `https://bullet.hrjbyrbw.cc/` ← **第三个后缀** |

> 结论：后缀至少三个（`ghvygkjn.cc` 主、`uufzubkdt.cc` 备、`hrjbyrbw.cc` 观测到），
> 且跳转子域随机（`best.` / `bullet.` / `d3bqxdvn4460l.` 都出现过）。
> 客户端 `DomainResolver.generatedSeeds()` 只覆盖 12 个单词 × 2 个过期后缀，动态解析一旦失败就无解。

---

## 3. 抓取样例清单

| 页面 | URL | 状态 | 字节 | 结构要点 |
| --- | --- | --- | --- | --- |
| 首页 | `https://best.ghvygkjn.cc/` | 200 | 265 946 | 43 `<article>`（30 真 + 13 `ad-item`）；`ul.page-navigator` 末页 1984 |
| 频道 p1 | `/category/mrds/` | 200 | 228 831 | 35 `<article>`（30 真 + 5 广告）；末页 1950 |
| 频道 p2 | `/category/mrds/2/` | 200 | 227 004 | 30 真 + 0 广告；`li.prev` 出现 |
| 搜索 | `/search/%E5%90%83%E7%93%9C/` | 200 | 203 411 | 30 真 + 0 广告；末页 96；h1「包含关键字 吃瓜 的文章」 |
| 空搜索 | `/search/zzzzqqqqxxxx/` | **302** → `/search-empty/` | 92 104 | 1 个 `<article class="post">` + `h2.post-title.no-content`「没有找到内容」 |
| 详情 | `/archives/199930/` | 200 | 183 580 | 2 个 dplayer、11 图、6 标签、`content-tabs` 官方公告 |
| 404 详情 | `/archives/999999999/` | **404** | 103 274 | 模板完整且含 `post-card-container` |
| 线路页 | `https://www.hbyuiuzp.cc/` | 200 | 37 486 | Base64 + `lineAry`/`backupLine` |
| 网关 | `https://mrdsv4.com/` | 200 | 301 | `<a href=…>加载中…</a>` + `click()` |

`robots.txt` 存在（`Sitemap: https://www.mrds66.com/sitemap.xml`，`Disallow: /admin* /danmaku/*` 等），
`sitemap.xml` 为 sitemapindex（home / category / archives-N 分片）。

---

## 4. 列表页字段对照（首页 / 频道 / 搜索共用一套模板）

站点实际结构（`samples/home.html`）：

```html
<article itemscope itemtype="http://schema.org/BlogPosting" class="">   <!-- 真实卡片：class 为空 -->
  <div class="display-none" itemscope itemprop="author" …><meta itemprop="name" content="赛利亚"/></div>
  <meta itemprop="url mainEntityOfPage" content="/archives/199930/" />
  <meta itemprop="dateModified" content="2026-11-02T14:12:21+07:00">
  <a href="/archives/199930/"><div class="post-card" id="post-card-199930">
      <script>loadBannerDirect('https://pic.gyezbp.cn//upload_01/xiao/…jpeg', …)</script>
      <div class="post-card-mask  ">                       <!-- 注意两个空格 -->
        <div class="post-card-container">
          <h2 class="post-card-title" itemprop="headline">标题…
              <div class="wrap"><span class="wraps">热搜 HOT</span></div></h2>
          <div class="post-card-info">
            <span itemprop="author" …>赛利亚 • </span>
            <span itemprop="datePublished" content="2026-11-01T17:17:00+08:00">2026 年 11 月 01 日 • </span>
            <span>每日大赛, 热搜吃瓜</span>                 <!-- 分类是「一个 span + 逗号串」 -->
          </div></div></div></a></article>
<article class="ad-item"> … loadBannerDirect(…gif) … </article>        <!-- 广告：无标题无 meta -->
```

| 字段 | 站点实际 | `SiteService.parseList` (L233–313) | `tests/parse.test.mjs` (L50–78) | 差异 / 备注 |
| --- | --- | --- | --- | --- |
| 卡片块 | `<article>…</article>`，真实卡 `class=""`，广告 `class="ad-item"` | `HtmlUtil.blocks(html,'article')` + `indexOf('ad-item')` 跳过 ✅ | 同逻辑 ✅ | **不要**用 `article.post-card-container`（`post-card-container` 是内层 div） |
| 详情链接 | `meta[itemprop="url mainEntityOfPage"]` | ✅ L243 | ✅ | 稳定（30/30） |
| ID | 从链接 `/archives/(\d+)/` 提取 | ✅ L248 | ✅ | 稳定 |
| 标题 | `h2.post-card-title` 内含 badge 子 div | ✅ L254–262（先切 `<div class="wrap"`） | ✅ | 27/30 有 h2；**3 张无 h2** |
| 封面 | 只在行内 `<script>loadBannerDirect('…')</script>`，卡片里**没有 `<img>`** | ✅ L264–270（含 `data-bg` 兜底） | ✅ | `data-bg` 实测 0/30（死兜底）；43 条 cover 中 26 条 host 后是 `//upload_01`（双斜杠） |
| 作者 | `span[itemprop="author"]` 文本，尾部带 ` • `；另有隐藏 `meta[itemprop="name"]` | ✅ L273–276（去 `•`） | ✅ | 隐藏 meta 未用（可作兜底） |
| 日期（ISO） | `span[itemprop="datePublished"][content]` = `+08:00` | ✅ L277 | ✅ | `meta[itemprop="dateModified"]` 是 `+07:00`（同页两套时区） |
| 日期（展示） | `2026 年 11 月 01 日` | ✅ L278–281 | ✅ | 稳定 |
| 分类 | `<span>每日大赛, 热搜吃瓜</span>`（一个 span，逗号串） | ⚠️ L282–283 取最后一个 span → 整串不拆 | 未断言 | **遗漏**：多分类未拆、无 slug |
| badge | `span.wraps`（实测只有 `热搜 HOT`，16/30） | ✅ L284 | 未断言 | 稳定 |
| 分页 next | `ul.page-navigator li.next > a[href]`（`/page/2/`、`/category/mrds/2/`、`/search/…/2/`） | ⚠️ L206/216/229 **硬拼** `nextPath`，不读 `li.next` | 未断言 | 搜索页大写关键词会误判（见 §6） |
| 总页数 | 分页器里最大页码（首页 1984、频道 1950、搜索 96） | ❌ 未解析 | ❌ | 遗漏（无法做「跳到末页」/进度） |
| `post-card-mask` 变体 | `post-card-mask  `（两空格）/ `post-card-mask post-card-ads` | ❌ 未用 | ❌ | 可用于区分广告卡（当前靠 `ad-item` 已够） |
| 卡片 `<time>` / 浏览量 | 不存在 | — | — | 无需处理 |

**丢弃统计（首页实测）**：30 真实卡 → `items=27`，`dropped=3`（`/archives/193721/`、`/archives/47559/`、`/archives/161308/`），
原因都是 `post-card-info` 为空、无 `h2`、无 `datePublished`（L287–289 的跳过条件）。

---

## 5. 详情页字段对照

| 字段 | 站点实际 | `SiteService.loadDetail` (L317–441) | `tests/parse.test.mjs` (L81–96) | 差异 / 备注 |
| --- | --- | --- | --- | --- |
| 标题 | `<h1 class="post-title " itemprop="name headline">` | ✅ L321 | ✅ | 稳定 |
| 作者 | JSON-LD `BlogPosting.author.name`（`赛利亚/赛里木/赛博/赛北/赛林/赛柒…`） | ✅ L326–328 正则 `"author"…"name"` | ❌ 未取 | 正则依赖字段顺序，JSON-LD 才是正解 |
| 日期 | JSON-LD `datePublished` = `+07:00`；卡片 meta = `+08:00` | ✅ L329（取到 `+07:00` 值） | ❌ | 同一条内容两处时区不同；展示只取前 10 位（L431）→ 23:00 前后会差一天 |
| 时长 | JSON-LD `video.duration`，**8/8 篇都是 `PT10M15S`** | ✅ L330 + `Fmt.duration` | ❌ | 模板常量，非真实时长 |
| 分区 | JSON-LD `articleSection`（如「每日大赛」） | ✅ L331 | ❌ | 稳定 |
| 关键词 | JSON-LD `keywords`（逗号串） | ❌ 未取 | ❌ | 遗漏（可与 tags 合并去重） |
| canonical | `<link rel="canonical" href="https://www.mrds66.com/archives/199930/">` | ❌ 未取 | ❌ | 遗漏；**可用于跨域稳定的 ID / 缓存键** |
| og:image | 恒为 `/usr/themes/Mirages/images/social.jpg` 占位图 | ✅ L332 + L412 过滤 `social.jpg` | ❌ | 处理正确 |
| 视频 | 每个 `div.dplayer` 一个 `data-config`（JSON）：`video.url`（m3u8）、`type:"hls"`、`video_player_ads[]`、`video_h265[]`（空） | ⚠️ L337–344 只取**第一个** `data-config` | ✅ 同（只测 1 条） | **多视频遗漏**（实测 1–2 个，最多见 2） |
| 视频元数据 | `data-video_id="199930001"`、`data-video_title`、`data-video_type_name`、`data-video_tag_key/name` | ❌ 未取 | ❌ | 遗漏：分 P 标题/序号直接可得 |
| 图集 | `<img src="/usr/plugins/tbxw/zw.png" data-xuid="11" data-xkrkllgl="https://pic.gyezbp.cn/…jpeg">`（占位 src + 真实 data 属性） | ✅ L368–383（优先 `data-xkrkllgl`） | ✅ | 7–27 张/篇；`/usr/plugins/`、`zw.png` 已过滤 |
| 正文段落 | `<p>`；实测 4–6 段，其中 2–3 段是噪声 | ⚠️ L384–392 + `isNoise()` L443–472 | ⚠️ 只按长度 ≥8 过滤 | `关键词：#…`、`QQ群：…` **未被过滤** |
| 正文切片 | `itemprop="articleBody"` → `<div class="tags"`，实测 18–24 KB | ✅ L347–350，40 000 上限（未触发） | ⚠️ 无上界（到文末） | 上限可保留 |
| 广告清理 | `.article-ads-btn`（2 处）、`.article-download`（CTA 到 `b1386.ktlzhuik.cc`）、`content-tabs` | ✅ L357–364 | ❌ | 顺序正确（先切 tags，再切 content-tabs） |
| 标签 | `<div itemprop="keywords" class="keywords YkziYC">`（**类名带随机后缀**） | ✅ L416–424 用 `class="keywords[^"]*"` | ✅ 同 | 见 §9 脆弱点 |
| 相关推荐 | **不存在**「相关推荐/相关文章/猜你喜欢」；正文后是 `div.content-tabs`「官方公告」（重磅热瓜 / 温馨提示 / 最新地址 / APP 下载） | — | — | 客户端没有推荐模块，站点也没有对应结构 |
| 404 | HTTP 404 + 完整模板（含 `post-card-container`） | ❌ 无状态判断 | ❌ | 见 §10 |

详情页 HTML 里的 `dplayer` 片段（真实值）：

```html
<div class="dplayer" data-video_id="199930001" data-video_title="…001"
     data-video_type_name="热搜吃瓜" data-video_content_type="video"
     data-video_tag_key="442,582,615,1816,4447,6513" data-video_tag_name="吃瓜,野战,偷拍,户外,万圣节,每日大赛"
     data-config='{"live":false,…,"video":{"url":"https:\/\/hls.ohjzmm.cn\/videos5\/2f7c…\/2f7c….m3u8?auth_key=1793715785-6ae9ee49aa37b-0-4e70426e9c18c44ffd6e57c2e4255deb&v=3&time=0","type":"hls","thumbnails":null},"video_h265":[]}'>
```

- `data-config` 是**合法 JSON**（`\/`、`\uXXXX` 都是 JSON 合法转义）→ 建议直接 `JSON.parse`，比正则稳。
- `video_player_ads` 里带 2 条播放器贴片广告（gif + 跳转 `zdgbn899.com` / `yftfz868.com`）。

---

## 6. 搜索页

| 行为 | 实测 | 客户端现状 |
| --- | --- | --- |
| URL 形态 | `/search/<encodeURIComponent(kw)>/`，分页 `/search/<kw>/2/` | ✅ L223–231 |
| 空结果 | **302 → `/search-empty/`**，落地页只有 `<article class="post"><h2 class="post-title no-content">没有找到内容</h2></article>` | ⚠️ HttpClient 跟随 302 后 `parseList` 得 0 条 → 走 `Diag.parseEmptyPage`，UI 只能显示「空」 |
| JSON 接口 | `GET /action/api/search?s=<kw>` → `200 application/json` `{"total":2877}`（`zzzzqqqqxxxx` → `{"total":0}`） | ❌ 未使用 |
| 关键词归一化 | 服务端**小写化 ASCII + 去空格**：`COS`→`/search/cos/`、`校园 学生`→`/search/校园学生/`、`AI剧场`→`/search/ai剧场/` | ❌ 仍用原词拼 `nextPath` |
| 结果数 | 吃瓜 30/页 × 96 页；COS/AI/PMV 各 30/页（有下一页） | — |

**实测 Bug（分页断流）**：`SiteService.loadSearch` 用 `encodeURIComponent(keyword.trim())` 拼 `nextPath`，
但站点把关键词改成小写后再生成分页链接：

| 输入 | 站点实际分页 | 客户端 `nextPath` | `hasMore` | 结果 |
| --- | --- | --- | --- | --- |
| `吃瓜` | `/search/%E5%90%83%E7%93%9C/2/` | 同 | true | 正常 |
| `cos` | `/search/cos/2/` | 同 | true | 正常 |
| `COS` | `/search/cos/2/` | `/search/COS/2/` | **false** | 第 1 页后无法继续 |
| `AI` / `PMV` | `/search/ai/2/`、`/search/pmv/2/` | 大写版 | **false** | 同上 |

修复：从 `ul.page-navigator li.next > a[href]` 直接取 `next`（相对路径即可），不要自己拼；
或用 `fetch.url`（跟随 302 后的真实 URL）里的关键词段。

---

## 7. 线路页（3 条线路中转页）解析

解码后关键片段（`samples/route_lines_decoded.html`）：

```js
var baseTime = parseInt(((new Date()).getTime() / 7200000) + "", 10), lineAry=[], backupLine=[]
words = 'abandon,ability,…,chair'.split(','),           // 306 个单词
lineAry    = Vx.map(Vx.range(1,3), () => location.protocol + '//' + words.random() + '.ghvygkjn.cc');
backupLine = Vx.map(Vx.range(1,3), () => location.protocol + '//' + words.random() + '.uufzubkdt.cc');
```

| 项 | 实测 | `DomainResolver.fetchRoutes` (L100–160) | 风险 |
| --- | --- | --- | --- |
| 网关取跳转 | `href="(https?://[^"]+)"` 第一个 | ✅ L104–108 | 网关页只有一个 href，稳定 |
| Base64 | 页面里唯一 ≥500 字符的 base64（35 908 字符） | ✅ L111–115（`{500,}`） | 若将来出现第二个长 base64（如图片 data URI）会取错；网关页已有 `data:image/png;base64,…` 但长度 <500，暂时安全 |
| 主后缀 | `lineAry` 后 320 字符内的 `'.<suffix>'` | ✅ L127–129 | 依赖「后缀写在单引号字符串里」 |
| 备后缀 | 同上 | ✅ L130–131 | 同上 |
| 候选 | 硬编码 `actual.` / `adviser.` / `bear.` | ⚠️ L132–137 | 只有 3 个单词；单词表有 306 个可选，可用「随机 3 词 + 并发探测」提高命中率 |
| 静态兜底 | `SiteConfig.FALLBACK_SUFFIXES = ['coeeyore.cc','xpqdldpyj.cc']` | ⚠️ | **已过期**（当前主后缀 `ghvygkjn.cc`）；旧子域目前仍 301 到新域，属于运气 |
| 额外线索 | `baseTime`（2 小时桶）、`aff_code()`、`contactLines`（回家的路/官方推特/QQ群/地址发布页） | ❌ 未用 | `contactLines` 里的 `github.html` / `twitter.html` 可能是「地址发布页」，可做二次兜底 |

---

## 8. 遗漏字段清单（按价值排序）

| 优先级 | 字段 | 站点来源 | 建议用途 |
| --- | --- | --- | --- |
| P0 | 全部 `div.dplayer`（1–2 条） | `data-config` × N | 多 P 视频列表 / 切换播放 |
| P0 | 分页 `li.next` 真实 href | `ul.page-navigator` | 修 §6 的断流 |
| P1 | `data-video_id` / `data-video_title` | dplayer 属性 | 分 P 标题、播放进度按 P 记忆 |
| P1 | `canonical` | `<link rel=canonical>` | 跨域稳定 ID、收藏去重、缓存键 |
| P1 | 搜索 `total` | `/action/api/search?s=` | 结果数、空态区分 |
| P1 | 总页数 | 分页器最大页码 | 进度显示 / 跳页 |
| P2 | `category_list`（逗号拆分） | `post-card-info span` | 多分类标签 |
| P2 | JSON-LD `keywords` | 详情 JSON-LD | 标签补全 |
| P2 | `dateModified` | 卡片/详情 meta | 排序、去重 |
| P2 | `post-card-mask` 变体 | `post-card-mask post-card-ads` | 广告识别兜底 |
| P3 | `contactLines` 地址发布页 | 线路页 | 域名全挂时的最后兜底 |

---

## 9. 选择器脆弱点

| 位置 | 依赖 | 脆弱性 | 建议 |
| --- | --- | --- | --- |
| 卡片定位 | `<article>` + `indexOf('ad-item')` | 低。真实卡 `class=""`，若站点改成 `article.post-card-container` 也能命中 | 保留；可加 `meta[itemprop="url mainEntityOfPage"]` 作为「真实卡」判据 |
| 标题 | `h2.post-card-title` → 兜底 `h2` | 中。**10% 卡片没有 h2**（3/30），当前直接丢弃 | 兜底顺序：`h2.post-card-title` → `h2` → `meta[itemprop="name"]`（作者不是标题）→ 用 `/archives/<id>/` 页标题补抓 |
| 封面 | `loadBannerDirect('…')` | 中高。封面只存在于**行内 script**，改函数名/改懒加载实现即失效 | 加 `data-src` / `data-original` / `<img>` / `data-bg` 兜底；`cover` 里 `//upload_01` 双斜杠建议归一化 |
| badge | `span.wraps` | 低 | — |
| 分类 | `post-card-info` 里最后一个 `<span>` | 中。站点已改成「一个 span + 逗号串」 | 按 `[,，]` 拆分，并用 `SiteService.CATEGORIES` 做名称→slug 映射 |
| 正文切片 | `itemprop="articleBody"` → `<div class="tags"` | 中。`tags` 容器若改名，会退化为「到文末」（当前有 40 000 截断兜底） | 保留双截断（`tags` / `content-tabs` / `footer`） |
| 图集 | `data-xkrkllgl` | 中。随机属性名（`xkrkllgl` 本身像一次性混淆），插件 `tbxw` 换实现即失效 | 保留 `data-xkrkllgl → data-src → src` 三级；过滤 `zw.png`/`/usr/plugins/` |
| 视频 | `data-config='([\s\S]*?)'`（**只认单引号**） | 中。实测全部单引号，但双引号模板会漏 | 先试单引号再试双引号；拿到后 `JSON.parse` |
| 视频地址 | `"video"{…}"url"` | 低中。`video` 对象里若新增嵌套对象（如 `video.source{}`），`[^}]*?` 会失配 | 用 `JSON.parse(cfg).video.url`，正则仅作兜底 |
| 标签 | `class="keywords[^"]*"` | 中。类名带随机后缀（实测 `keywords YkziYC`），**必须前缀匹配** | 已正确；再加 `itemprop="keywords"` 双判据 |
| 线路后缀 | `lineAry[\s\S]{0,320}?'\.(…)'` | 中。320 字符窗口 + 单引号字符串 | 改成「取 `lineAry` 赋值行到 `;` 之间的所有 `'\.<suffix>'`」并取第一个 |
| 内容判定 | `post-card-container` / `articleBody` / `post-content` | **中高**：404 页也含 `post-card-container` | 加 `resp.status === 404` 判据 + 标题含「404 / 页面不存在」排除 |

---

## 10. 反爬 / 编码 / 懒加载 / 字体 / 缓存行为

| 行为 | 实测结果 | 对客户端的影响 |
| --- | --- | --- |
| UA 门槛 | `python-requests/2.31`、`curl/8.4`、Chrome UA **均 200 + 252 KB 全量** | 无需伪装 UA |
| 频率限制 | 连发 8 个分页请求全部 200（10.9 s） | 无需退避；但仍建议保留并发上限 |
| CDN / WAF | `server: nginx`，无 `cf-ray`，无 JS challenge | 无需浏览器 |
| 协议 | `http://` → **301** → `https://` | 客户端必须走 https（`SiteConfig` 已是 https） |
| 网关跳转 | 200 + `<script>click()</script>`（**不是 302**） | 必须解析 HTML 取 href（`DomainResolver` 已做） |
| 中转页混淆 | 整页 Base64（35 908 字符） | 需 base64 解码后再正则（已做） |
| 类名混淆 | `class="keywords YkziYC"`（后缀疑似按站点构建生成，8 篇详情一致） | 必须前缀匹配 |
| 行内 JS 混淆 | 少量 `_0x253e` / `_0x4830` 混淆函数 + `_fb*`（反馈埋点） | 不影响静态解析 |
| 懒加载 | 封面/横幅用 `loadBannerDirect()` / `loadImage()` 写 `background-image`，`<img src>` 是 `/usr/plugins/tbxw/zw.png` 占位 | **不能靠 `<img>` 拿封面**；图集必须读 `data-xkrkllgl` |
| 字体混淆 | 仅 `Open Sans` / `Lora` 正常 webfont（6 个 `@font-face`，`unicode-range` 2 处，均为常规字体子集） | **无字体反爬**，纯文本可直读 |
| 页面缓存 | 详情页 `auth_key` 过期 31 分钟后仍被服务（页面来自缓存）；`mrds.com` 首页顶部有 `<!-- time (2026-11-03 21:49:55) -->` | 详情页内容可能滞后；`/archives/` 30 分钟缓存 TTL 合理，但**视频地址会过期** |
| 视频鉴权 | m3u8 `auth_key=<exp>-<hash>-0-<hash>`（exp 为 30–60 分钟级时间戳）；m3u8 本身容忍过期，但返回体里的 key/分片 URL 是**每次请求重新签名** | 播放时**重新拉 m3u8**（不要复用缓存 HTML 里的 URL）；`AVPlayer` 需能访问 `hls.ohjzmm.cn`、`mts.hhjd.mobi`、`ts.zhixunkeji.xyz` 三个域 |
| HLS 加密 | `#EXT-X-KEY:METHOD=AES-128,URI="…/crypt.key?auth_key=…"`，key 16 B | `AVPlayer` 原生支持；key 域名会轮换 |
| 空结果 | 302 → `/search-empty/` | 需要区分「空」和「错」 |
| 404 | HTTP 404 + 完整模板 | `isContent()` 会误判为内容页 |

---

## 11. 建议的解析改进（可直接落地）

> 只给选择器/正则与判定逻辑，不涉及 App 源码改动。

### 11.1 列表：不要把 3/30 的卡片扔掉（`SiteService.parseList` L287–289）

```ts
// 现状：title=='' && dateIso=='' → continue
// 建议：保留卡片，用 meta 兜底
const authorMeta = HtmlUtil.pick(art, 'itemscope itemprop="author"[\\s\\S]{0,200}?<meta itemprop="name" content="([^"]*)"');
if (title.length === 0 && dateIso.length === 0 && authorMeta.length === 0) { continue; }
// title 为空时用「未命名内容」+ 详情页标题补抓（详情页 h1 一定存在）
```

### 11.2 分类拆分 + 名称→slug 映射（L282–283）

```ts
const catRaw = cats.length > 0 ? cats[cats.length - 1].trim() : '';
const catList = catRaw.split(/[,，]/).map(s => s.trim()).filter(s => s.length > 0);
// 再用 SiteService.CATEGORIES 反查 slug（站点只给中文名，不给 slug）
```

### 11.3 分页：读站点给的 next（L206/216/229 + L310）

```ts
const nextHref = HtmlUtil.pick(html, '<li class="next">\\s*<a[^>]*href="([^"]+)"');
const hasMore = nextHref.length > 0;          // 替代 html.indexOf(nextPath) >= 0
```

### 11.4 详情：多视频 + JSON.parse（L337–344）

```ts
const cfgs: string[] = HtmlUtil.all(html, "data-config='([\\s\\S]*?)'", 8);
// 若为空再试 data-config="([\s\S]*?)"
const videos: VideoRef[] = [];
for (const raw of cfgs) {
  try {
    const cfg = JSON.parse(raw) as Record<string, Object>;
    const video = cfg.video as Record<string, string>;
    const url = video.url.replace(new RegExp('\\\\/', 'g'), '/');
    videos.push({ url, type: video.type });
  } catch (e) { /* 正则兜底 */ }
}
// 分 P 元数据：data-video_id="(\\d+)"、data-video_title="([^"]*)"、data-video_type_name="([^"]*)"
```

### 11.5 正文噪声过滤（`isNoise` L447–462）

在噪声关键词里补：`关键词`、`QQ群`、`点我免费加入`、`扫码进群`、`热门大赛`、`获取最新地址`、`海外地址`。
更稳的做法：`<p>` 文本以 `关键词[:：]` 开头、或含 `QQ群`/`t.me/` 直接丢弃。

### 11.6 搜索：归一化 + 空态 + total

```ts
const kwRaw = keyword.trim();
const kw = encodeURIComponent(kwRaw.replace(/\s+/g, '').toLowerCase()); // 与站点一致
// 空态：落地 URL 含 '/search-empty/'，或 h1 命中 /包含关键字|搜索结果/ 且 items==0
// 可选：GET {base}/action/api/search?s=<encodeURIComponent(kwRaw)> → {"total":N}，先判 0 再拉页面
```

### 11.7 内容判定：排除 404（`DomainResolver.isContent` L33–38）

```ts
static isContent(html: string, status: number = 200): boolean {
  if (status === 404) return false;
  if (html.indexOf('404 页面不存在') >= 0) return false;
  return html.indexOf('post-card-container') >= 0 || …;
}
```

### 11.8 线路：随机词 + 后缀探测（`DomainResolver.fetchRoutes` L132–137）

```ts
// 从解码后的 JS 里抓 3 个随机词（words 表任取），而不是写死 actual/adviser/bear
const words = HtmlUtil.pick(text, "words\\s*=\\s*'([a-z,]+)'").split(',');
// 随机 3 词 × 主后缀 + 1 词 × 备后缀，并发 probeContent，取首个可用
```

### 11.9 静态兜底后缀更新（`SiteConfig.FALLBACK_SUFFIXES`）

```ts
static readonly FALLBACK_SUFFIXES: string[] = ['ghvygkjn.cc', 'uufzubkdt.cc', 'hrjbyrbw.cc'];
```

---

## 12. 站点结构变化风险

| 风险 | 触发信号 | 影响面 | 缓解 |
| --- | --- | --- | --- |
| 主题模板升级（`Mirages 7.10.0` → 新版本） | `post-card-container` / `post-card-title` 消失 | 列表全空 | `isContent` 多判据 + 线上灰度探针（`probe.py --type list`） |
| 封面懒加载改实现（`loadBannerDirect` 改名/改 `data-*`） | 列表卡片无 `loadBannerDirect` | 全部无封面 | 多兜底：`data-src` / `data-original` / `<img>` / `data-bg` |
| 图集属性名轮换（`data-xkrkllgl` 像一次性混淆） | 详情页图片数骤降为 0 | 图集空白 | 兜底链 + 用「正文内所有 `<img>` 的 src 里非占位者」兜底 |
| 视频播放器换成非 DPlayer | 无 `div.dplayer[data-config]` | 视频不可播 | 兜底：正文里的 `<video src>` / `<iframe>` / `.m3u8` 正则 |
| 后缀轮换（`ghvygkjn.cc` 失效） | 线路探测全失败 | 全站不可用 | 更新 `FALLBACK_SUFFIXES`；用 `contactLines` 地址发布页做最后兜底 |
| 网关改成 302/JS 加密 | 网关页不再有明文 href | 线路解析失败 | 保留旧种子（301 壳目前仍有效）+ 版本内兜底后缀 |
| 视频鉴权收紧（`auth_key` 严格校验） | m3u8 返回 403 | 播放失败 | 播放前重新请求详情页（或只重取 `data-config`），不复用 30 分钟缓存 |
| 空搜索行为变化（302 → 200 空页） | `empty` 判定失效 | 空态显示错 | 同时用 `/action/api/search` 的 `total` 判空 |
| 分页结构改名（`page-navigator`） | `li.next` 取不到 | 无法翻页 | 兜底：`rel="next"` / `a:contains(下一页)` |
| 反爬上线（Cloudflare / UA 白名单） | `probe.py` 出现 403/503 | 全站不可用 | 已有诊断上报；必要时切 StealthyFetcher（`scrapling install` 后才可用） |

---

## 13. 复现命令

```powershell
$py = 'C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'

# 站点体检（线路 + 3 个候选可用性）
& $py tools\scrapling\probe.py --type route --json

# 列表覆盖度（cards / ads / dropped / pagination）
& $py tools\scrapling\probe.py --url "https://best.ghvygkjn.cc/" --type list --json

# 详情覆盖度（多视频 / 图集 / 噪声段落）
& $py tools\scrapling\probe.py --url "https://best.ghvygkjn.cc/archives/199930/" --type detail --json

# 搜索（大写关键词复现 hasMore 误判）
& $py tools\scrapling\probe.py --type search --keyword "COS" --json

# 客户端等价解析对照
node tools\scrapling\compare_client.mjs list   tools\scrapling\samples\home.html
node tools\scrapling\compare_client.mjs detail tools\scrapling\samples\detail_199930.html
node tools\scrapling\compare_client.mjs route  tools\scrapling\samples\route_lines.html

# 现有回归测试（fixtures 仍与线上同模板）
node tests\parse.test.mjs
```

---

## 14. 附录：实测样例

### 14.1 `probe.py --type list`（首页）

```
# type=list url=https://best.ghvygkjn.cc/
# cards=30 ads=13 items=27 dropped=3
# pagination next=/page/2/ last=1984
  [199930] 日本涩谷万圣节 红西装小丑与哈莉奎茵停车场做爱…      | 赛利亚 | 2026 年 11 月 01 日 | 每日大赛, 热搜吃瓜 | 热搜 HOT
  [198959] 皇马球星 姆巴佩 辱华言论伤害国人情感引起众多网友热议… | 赛里木 | 2026 年 10 月 27 日 | 每日大赛, 热搜吃瓜 | 热搜 HOT
  …
  dropped: [{'id': '193721', 'reason': 'no-title-no-date', 'author': '赛赛'},
            {'id': '47559',  'reason': 'no-title-no-date', 'author': '赛妹'},
            {'id': '161308', 'reason': 'no-title-no-date', 'author': '赛哥'}]
```

### 14.2 `probe.py --type detail`（/archives/199930/）

```
# title=日本涩谷万圣节 红西装小丑与哈莉奎茵停车场做爱 口爆后入玩的不亦乐乎 完整视频曝光！
# author=赛利亚 date=2026-11-01T17:17:00+07:00 duration=PT10M15S section=每日大赛
# canonical=https://www.mrds66.com/archives/199930/
# videos=2 images=11 paragraphs=5 noise=4
  video 199930001 host=https://hls.ohjzmm.cn hls=hls url=https://hls.ohjzmm.cn/videos5/2f7c…/2f7c….m3u8?auth_key=…
  video 199930002 host=https://hls.ohjzmm.cn hls=hls url=https://hls.ohjzmm.cn/videos5/cfc9…/cfc9….m3u8?auth_key=…
  tags=['吃瓜','野战','偷拍','户外','万圣节','每日大赛']
  ads={'ad_domains':['9374503.cc','ktlzhuik.cc','yftfz868.com','zdgbn899.com'],'article_ads_btn':2,'download_cta':5}
```

### 14.3 客户端等价解析（`compare_client.mjs detail`）

```
videoUrl   = https://hls.ohjzmm.cn/videos5/2f7c…/2f7c….m3u8?auth_key=…   ← 只有第 1 段
videoCount = 2   configCount = 2                                          ← 漏了第 2 段
images     = 11  paragraphs = 4  paragraphsKept = 3  noiseDropped = 1     ← 关键词/QQ群 未过滤
```

### 14.4 8 篇详情矩阵（`samples/detail_sample_matrix.json`）

| id | videos | m3u8 host | 图集 | duration | 作者 | 关键词类名 |
| --- | --- | --- | --- | --- | --- | --- |
| 199930 | 2 | hls.ohjzmm.cn | 11 | PT10M15S | 赛利亚 | YkziYC |
| 198959 | 2 | hls.ohjzmm.cn | 27 | PT10M15S | 赛里木 | YkziYC |
| 199653 | 1 | hls.ohjzmm.cn | 8 | PT10M15S | 赛里木 | YkziYC |
| 199989 | 1 | hls.ohjzmm.cn | 8 | PT10M15S | 赛博 | YkziYC |
| 199681 | 1 | hls.ohjzmm.cn | 9 | PT10M15S | 赛里木 | YkziYC |
| 199335 | 1 | hls.ohjzmm.cn | 12 | PT10M15S | 赛利亚 | YkziYC |
| 199045 | 1 | hls.ohjzmm.cn | 7 | PT10M15S | 赛北 | YkziYC |
| 199860 | 1 | hls.ohjzmm.cn | 8 | PT10M15S | 赛利亚 | YkziYC |

### 14.5 20 个频道实测（`samples/categories.json`）

| slug | 站点 h1 | 页数 | | slug | 站点 h1 | 页数 |
| --- | --- | --- | --- | --- | --- | --- |
| mrds | 每日大赛 | 1950 | | mxwh | 明星大赛 | 51 |
| ztds | 主题大赛 | 20 | | smdh | 动漫之家 | 90 |
| rstt | 热搜吃瓜 | 119 | | dypd | 影视国漫 | 21 |
| xazd | 校园学生 | 60 | | mtds | **cos写真** | 58 |
| blyp | 必撸大赛 | 797 | | ysds | 声控ASMR | 68 |
| fctg | 反差泄密 | 202 | | czds | 寸止挑战 | 36 |
| mhds | 网红黑料 | 153 | | hjds | 混剪PMV | 64 |
| lqdp | 猎奇重口 | 154 | | tgds | 原创投稿 | 23 |
| jdsj | AV看片 | 63 | | omjp | 欧美精品 | 80 |
| | | | | qwcs | 全网参赛 | 7 |
| | | | | aijc | AI剧场 | 35 |

- 20 个 slug 全部 200，与 `SiteService.CATEGORIES` 一一对应。
- 名称差异：`mtds` 站点写 `cos写真`（小写），客户端写 `COS写真`；`smdh`/`tgds` 在详情页「热门大赛」表里写成
  `日漫韩漫`/`投稿原创`，而频道页 h1 是 `动漫之家`/`原创投稿`（站点自身不一致，建议以频道 h1 为准）。
