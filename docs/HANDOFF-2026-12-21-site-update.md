# 交接文档：每日大赛站点 2026-12 升级适配

| 项目 | 内容 |
| --- | --- |
| 文档日期 | 2026-12-21 |
| 交接范围 | 站点 HTML 结构变化、客户端解析规则、线路/域名配置 |
| 当前状态 | **已落地（2026-12-22）**：P0/P1 修改完成，已验证，见第 13 节 |
| 结论 | 需要小改：详情页 2 处选择器失效（P0），线路配置建议补充（P1） |
| 验证方式 | Scrapling 0.5.4 静态 Fetcher + 仓库自带 `tools/scrapling/probe.py` / `compare_client.mjs` |

> 本文件是自包含的：接手人不需要当时的对话记录，按第 6、8、9 节即可落地。

---

## 1. 背景与输入

站点「每日大赛」近期做了升级改造。用户提供的「回家的路」入口：

```
https://1wtb9.ehgqjcwz.cc/ybml.html
```

实测返回 200、91,129 字节，标题「回家的路」，`<link rel="canonical" href="https://www.mrds66.com/ybml.html">`。
页面内实际资源域名为 `neobth46tz2.ehgqjcwz.cc`（通配子域，见 3.1）。

本项目是 HarmonyOS 原生客户端 `MrdsApp`，不套 WebView，直接解析站点服务端渲染的 HTML：

- 列表/搜索：`FeedService.ets`
- 详情：`SiteService.ets`
- 远程/内置解析规则：`parser.json` + `ParserConfig.ets`
- 线路/域名：`DomainResolver.ets` + `SiteConfig.ets`

---

## 2. 环境与工具

- Python：`C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`
- Node：`C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\node\bin\node.exe`
- 本次在 DSH 运行时 Python 中安装了：

```powershell
$py = 'C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
& $py -m pip install scrapling curl_cffi browserforge patchright
& $py -m pip install "scrapling[fetchers]"
```

> 这是环境安装，不是仓库依赖；`tools/scrapling/README.md` 记录的安装方式仍然有效。
> 不需要执行 `scrapling install` 下载浏览器：本次全部使用静态 `Fetcher`（curl_cffi 指纹）。

抓取命令示例：

```powershell
$py = 'C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
$env:PYTHONIOENCODING = 'utf-8'

& $py tools\scrapling\probe.py --url "https://actual.ehgqjcwz.cc/" --type list --save tools\scrapling\samples-round5 --json
& $py tools\scrapling\probe.py --url "https://actual.ehgqjcwz.cc/archives/207893/" --type detail --json
& $py tools\scrapling\probe.py --type search --keyword "吃瓜" --site "https://actual.ehgqjcwz.cc" --json
```

---

## 3. 站点现状（2026-12-21 实测）

### 3.1 域名与入口

| 角色 | 地址 | 实测 |
| --- | --- | --- |
| 用户给的回家的路 | `https://1wtb9.ehgqjcwz.cc/ybml.html` | 200，内容页（homeway） |
| 通配内容域 | `https://actual.ehgqjcwz.cc/` | 200，首页，30 卡 / 26 条 |
| 通配内容域 | `https://absence.ehgqjcwz.cc/` | 200，同上 |
| 新后缀 | `https://anyway.mvcoqqar.cc/` | 200，同上 |
| 旧后缀 | `actual.baabfkmxe.cc` / `actual.txapgzcyw.cc` / `actual.kgkwmqvvs.cc` | 均 200，仍可用 |
| 旧回家的路 | `https://breast.txapgzcyw.cc/ybml.html` | 200，仍可用 |
| 国内入口 | `https://mrdsc2.com/` | 200，仅 302 字节「加载中」JS 跳转 |
| 备用入口 | `https://mrds113.com/` | 200，同上 |
| 跳转目标 | `https://www.zsumfajol.cc/` | 200，导航页，0 卡片 |
| canonical | `https://www.mrds66.com` / `https://mrds.com` | 当前网络下 `www.mrds66.com` TLS reset，`mrds.com` 抓取失败 |

- 内容域是**通配 DNS**：任意英文单词子域都返回同一站点。因此不需要追踪随机子域，只需后缀。
- `mrdsc2.com` / `mrds113.com` 是「加载中…」跳转页，`HttpClient.gatewayTarget()` 已能跟随；但它们最终到达导航页，不是内容。
- 导航页 `zsumfajol.cc` 内含 `ehgqjcwz.cc`、`mvcoqqar.cc`、`mrds1.app`、`mrdsk.com`、`www.mrds66.com` 等链接，不要把它当内容域。

### 3.2 页面结构

站点仍是 Typecho + Mirages 主题（CSS `?v=20261220-contentend`、`?v=20261221-banner-ratio-1`），服务端渲染。

**未变化（客户端现有规则可解析）：**

- 列表卡片：`article`、`div.post-card-container`、`h2.post-card-title`、`div.post-card-info`
- 链接：`<meta itemprop="url mainEntityOfPage" content="/archives/{id}/">`
- 封面：`loadBannerDirect('...')`
- 作者/日期/频道：`itemprop="author"`、`itemprop="datePublished"`、最后一个 `<span>`
- 角标：`<span class="wraps">`
- 分页：`<li class="next"><a href="/category/mrds/2/">`、`/search/吃瓜/2/`
- 详情视频：`div.dplayer[data-config='{JSON}']` → `video.url`（m3u8 + `auth_key`）
- 详情图片：`<img src="/usr/plugins/tbxw/zw.png" data-xkrkllgl="...">`
- 广告卡片：`article.ad-item`
- 页面仍有 `post-card-container` / `articleBody`，`DomainResolver.isContent()` 判定不变

**已变化（造成解析缺陷）：**

1. 旧标签块 `<div class="tags">` + `class="keywords"` 已删除。
   新标记：

```html
<nav class="article-tag-list" id="article-tags" aria-label="文章标签">
    <a rel="tag" href="/tag/%E6%8A%96%E9%9F%B3/">抖音</a>
    ...
</nav>
```

2. 正文尾部新增锚点 `<p id="content_end"></p>`，旧结束标记 `<div class="tags"` 已不存在。
3. 正文开头插入地址块 `<blockquote class="article-address">…</blockquote>`，内含
   「国内访问 / 海外访问 / 邮箱获取 / 推荐浏览器」等 `<p>`，会被当成正文。
4. 图床域名由 `pic.sugfew.cn` 变为 `pic.utukdp.cn`。
5. 视频域名变为 `hls.wobiuy.cn`。

### 3.3 图床与视频

- 图床仍然返回 AES-128-CBC/PKCS7 加密字节，由 `/usr/plugins/tbxw/js/zzz.js` 的 `decryptImage()` 解密。
- `zzz.js` 中的 key/IV 仍是：

```
key: f5d965df75336270   (102_53_100_57_54_53_100_102_55_53_51_51_54_50_55_48)
iv : 97b60394abc2fbe1   (57_55_98_54_48_51_57_52_97_98_99_50_102_98_101_49)
```

- 结论：`ImageLoader.ets` 的 `KEY` / `IV` **不需要改**；只需把第 21 行注释里的旧域名更新为 `pic.utukdp.cn`（可选）。
- `data-config` 的字段（`video.url`、`video_h265`、`video_player_ads` 等）未变，播放器解析不需要改。

---

## 4. 验证方法与证据

### 4.1 抓取结果

| URL | 类型 | 状态 | 字节 | 结果 |
| --- | --- | --- | --- | --- |
| `https://1wtb9.ehgqjcwz.cc/ybml.html` | auto | 200 | 91,129 | detail（回家的路） |
| `https://actual.ehgqjcwz.cc/` | list | 200 | 224,498 | 30 卡 / 26 条 / 4 丢弃 |
| `https://absence.ehgqjcwz.cc/` | list | 200 | 224,498 | 同上 |
| `https://anyway.mvcoqqar.cc/` | list | 200 | 224,498 | 同上 |
| `https://neobth46tz2.ehgqjcwz.cc/category/mrds/` | list | 200 | 204,585 | 28 条 / 4 广告 |
| `https://neobth46tz2.ehgqjcwz.cc/search/吃瓜/` | search | 200 | 185,483 | 29 条 / 102 页 |
| `https://neobth46tz2.ehgqjcwz.cc/archives/207893/` | detail | 200 | 190,012 | 1 视频 / 11 图 |
| `https://mrdsc2.com/` | auto | 200 | 302 | JS 跳转页 |
| `https://www.zsumfajol.cc/` | auto | 200 | 24,365 | 导航页 / 0 卡片 |
| `https://breast.txapgzcyw.cc/ybml.html` | auto | 200 | 92,373 | detail |

### 4.2 客户端等价解析对照

用 `tools/scrapling/compare_client.mjs`（逐字复制 `SiteService.ets` + `tests/parse.test.mjs` 的逻辑）解析同一份快照：

| 页面 | probe.py | compare_client.mjs | 结论 |
| --- | --- | --- | --- |
| 首页 | 26 条 / 4 丢弃 | 26 条 / 4 丢弃（id 完全一致：207973、193721、47559、161308） | 一致 |
| 频道 | 28 条 | 28 条 | 一致 |
| 搜索「吃瓜」 | 29 条 / 1 丢弃 | 29 条 | 一致 |
| 详情 207893 | 标题/视频/11 图 | 标题/视频/11 图 | 一致 |

详情页缺陷实测：

- `tags`：客户端 0 个；新选择器可得到 11 个。
- 正文：旧结束标记下 17 个 `<p>`（11 个保留，含地址块、分享、上下篇）；改用 `id="content_end"` 并移除地址块后 3 个 `<p>`（3 个保留，其中 2 个会被 `SiteService.isNoise()` 过滤）。

### 4.3 样本快照

保存在 `tools/scrapling/samples-round5/`（已加 `.gitignore`，不会误提交）：

| 文件 | 说明 |
| --- | --- |
| `detail_ybml.html.html` | 回家的路页（97,054 B） |
| `detail_archives_207893.html` | 详情页（190,012 B） |
| `list_category_mrds.html` | 频道页（204,585 B） |
| `search_search_E5_90_83_E7_93_9C.html` | 搜索「吃瓜」（194,795 B） |
| `home/list_index.html` | 内容站首页（224,498 B） |
| `zsum/list_index.html` | 导航页（26,116 B） |
| `list_index.html` | `mrdsc2.com` 的跳转页（probe 计 302 字符 / 文件 308 字节） |

> 快照包含站点原文与成人文案，仅限本地回归使用，不要提交到公开仓库或外传。

---

## 5. 结论矩阵

| 模块 | 现状 | 是否需要改 | 优先级 |
| --- | --- | --- | --- |
| 列表页解析 | 正常 | 否 | — |
| 搜索/分页 | 正常 | 否 | — |
| 详情标题/视频/图片 | 正常 | 否 | — |
| 详情标签 | 空 | **是** | P0 |
| 详情正文结束位置 | 失配，尾部内容混入 | **是** | P0 |
| 线路 homeway | 旧地址仍可用 | 建议 | P1 |
| 线路 suffixes | 旧后缀仍可用 | 建议 | P1 |
| 图床 KEY/IV | 未变 | 否 | — |
| 视频解析 | 未变 | 否 | — |
| `mrdsc2.com` 跳转 | `HttpClient` 已支持 | 否 | — |

---

## 6. 需要落地的改动

### P0-A：详情标签选择器

文件：`MrdsApp/entry/src/main/ets/service/SiteService.ets`（当前第 363–371 行）

现状：

```ts
const tagBlock: string = HtmlUtil.pick(html, 'class="keywords[^"]*"[^>]*>([\\s\\S]*?)</div>');
```

建议（新选择器优先，保留旧模板兜底）：

```ts
let tagBlock: string = HtmlUtil.pick(html, 'id="article-tags"[^>]*>([\\s\\S]*?)</nav>');
if (tagBlock.length === 0) {
  tagBlock = HtmlUtil.pick(html, 'class="keywords[^"]*"[^>]*>([\\s\\S]*?)</div>');
}
```

后续 `<a[^>]*>([^<]+)</a>` 提取逻辑不用改。
**必须保留旧兜底**：`tests/fixtures/detail.html` 与 `tests/fixture_factory.mjs` 仍使用旧 `class="keywords"`。

### P0-B：正文结束位置与地址块

文件：`MrdsApp/entry/src/main/ets/service/SiteService.ets`（第 296–314 行）

建议 1：`clean` 之前移除地址块（它在正文开头，不是尾部）：

```ts
.replace(new RegExp('<blockquote class="article-address"[\\s\\S]*?</blockquote>', 'g'), '')
```

建议 2：更新 `parser.json` 与 `ParserConfig.ets` 的 `detail.bodyEnd`。

`ParserConfig.checkDetail()` 对 `bodyEnd` 的上限是 **4 条**（`checkPatterns(r.bodyEnd, 4)`），因此建议：

```json
"bodyEnd": [
  "id=\"content_end\"",
  "<div class=\"post-near\"",
  "<div class=\"tags\"",
  "<footer"
]
```

- `id="content_end"`：新模板的正文结束锚点。
- `<div class="post-near"`：新老模板都有，作为兜底。
- `<div class="tags"`：旧模板兜底。
- `<footer`：最后保险。

不要用 `<blockquote class="article-address"` 作为 `bodyEnd`：它出现在正文开头，实测会把正文截断到 91 字节。

### P1：线路与后缀

涉及文件：

- `parser.json` 第 46–60 行
- `MrdsApp/entry/src/main/ets/service/ParserConfig.ets` 第 80–84 行
- `MrdsApp/entry/src/main/ets/service/DomainResolver.ets` 第 23 行、第 247–252 行
- `MrdsApp/entry/src/main/ets/common/SiteConfig.ets` 第 53 行

建议配置：

```json
"routes": {
  "homeway": [
    "https://actual.ehgqjcwz.cc/ybml.html",
    "https://breast.txapgzcyw.cc/ybml.html",
    "https://www.mrds66.com/ybml.html"
  ],
  "canonical": [
    "https://www.mrds66.com",
    "https://mrds.com"
  ],
  "suffixes": [
    "ehgqjcwz.cc",
    "mvcoqqar.cc",
    "baabfkmxe.cc",
    "txapgzcyw.cc",
    "kgkwmqvvs.cc"
  ]
}
```

代码同步：

```ts
// DomainResolver.ets
private static readonly HOME_WAY: string = 'https://actual.ehgqjcwz.cc/ybml.html';

private static likelyContentHost(host: string): boolean {
  return host.indexOf('mrds66') >= 0 || host === 'mrds.com' ||
    host.indexOf('txapgzcyw') >= 0 || host.indexOf('kgkwmqvvs') >= 0 ||
    host.indexOf('baabfkmxe') >= 0 || host.indexOf('fybiksgop') >= 0 ||
    host.indexOf('fhnyrdkb') >= 0 || host.indexOf('ehgqjcwz') >= 0 ||
    host.indexOf('mvcoqqar') >= 0;
}
```

```ts
// SiteConfig.ets
static readonly FALLBACK_SUFFIXES: string[] = [
  'ehgqjcwz.cc', 'mvcoqqar.cc', 'baabfkmxe.cc', 'txapgzcyw.cc', 'kgkwmqvvs.cc'
];
```

可选（P2）：

- `SiteConfig.MIRRORS` / `SEEDS` 增加 `https://actual.ehgqjcwz.cc`。
- `DomainResolver.resolve()` 中对 `entries` 去重：目前 `parser.routes.homeway` 已含 `breast`，又追加 `HOME_WAY`，会重复抓取同一 URL。
- 更新 `ImageLoader.ets` 第 21 行注释中的 `pic.sugfew.cn` 为 `pic.utukdp.cn`。

### 配置版本

`parser.json` 当前 `version: 2`、`updatedAt: 2026-11-08`。建议改为 `version: 3`、`updatedAt: 2026-12-21`。
（`tools/scrapling/samples-round4/parser.proposed.v4.json` 是未合并的草案，不要直接当现状。）

---

## 7. 约束与坑

1. `ParserConfig.checkRoutes()` 限制：`homeway` 1–3 条、`canonical` 1–5 条、`suffixes` 1–5 条。超限时 `parse()` 不会整体拒绝，而是**静默回退默认 routes**。
2. `ParserConfig.checkDetail()` 限制：`bodyEnd` 最多 4 条、`imageAttrs` 最多 6 条。超限会返回 `null`，整份远程规则被拒绝。
3. `checkPattern()` 会拒绝嵌套无界量词（ReDoS 启发式）。新增正则不要写成 `([\s\S]*?)+` 之类。
4. 内容域名都是通配子域，**不要**把随机子域写死成唯一入口；用后缀或固定单词（`actual`）。
5. `mrdsc2.com` 是「加载中」跳转，不是内容；`zsumfajol.cc` 是导航页，不是内容。
6. `www.mrds66.com` 在部分网络被 TLS 重置。`SiteService.request()` 会通过 `declaredOrigin()` 把 `activeBase` 钉到 canonical；如果 canonical 不可达，首个请求会多等一轮超时才会清除。不是本次升级引入的，但排查“一直加载”时要先想到它。
7. 图床/视频只是换了域名，协议未变；不要因为域名变化去改 AES key 或播放器。
8. 旧后缀和旧回家的路目前都还活着，所以本次不是“必须立刻发版”的故障，但不能假设它们永远活着。

---

## 8. 实施顺序

1. `SiteService.ets`：标签新选择器 + 旧兜底；移除地址块。
2. `parser.json` + `ParserConfig.ets`：`detail.bodyEnd`、`routes`、版本号。
3. `DomainResolver.ets`：`HOME_WAY`、`likelyContentHost`。
4. `SiteConfig.ets`：`FALLBACK_SUFFIXES`，可选 `MIRRORS/SEEDS`。
5. `ImageLoader.ets`：仅注释。
6. 跑第 9 节验证。

---

## 9. 验证清单

### Node / 仓库测试

```powershell
npm test
npm run check
```

重点：`tests/parser_rules.test.mjs` 会编译 `parser.json` 的每条 `bodyEnd` 正则；`tests/parse.test.mjs` 使用旧 `keywords` fixture，确认 P0-A 的旧兜底没有丢。

### 线上抓取对照

```powershell
$py = 'C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
$node = 'C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\node\bin\node.exe'
$env:PYTHONIOENCODING = 'utf-8'

& $py tools\scrapling\probe.py --url "https://actual.ehgqjcwz.cc/" --type list --json
& $py tools\scrapling\probe.py --url "https://actual.ehgqjcwz.cc/archives/207893/" --type detail --json
& $py tools\scrapling\probe.py --type search --keyword "吃瓜" --site "https://actual.ehgqjcwz.cc" --json

& $node tools\scrapling\compare_client.mjs list   tools\scrapling\samples-round5\home\list_index.html
& $node tools\scrapling\compare_client.mjs detail tools\scrapling\samples-round5\detail_archives_207893.html
```

验收标准：

- 列表/频道/搜索条目数与 probe 一致；
- 详情 `tags` 非空（样本 207893 应为 11 个）；
- 详情正文不再出现「国内访问 / 海外访问」地址行；
- 视频 `videoUrl` 非空且为 m3u8；
- 图片数量与 probe 一致（样本 11 张）。

### ArkTS

```powershell
cd MrdsApp
devecocli check arkts
```

---

## 10. 回滚

- 本次全部是常量/正则改动，无数据迁移、无存储格式变化。
- 回滚：`git checkout -- parser.json MrdsApp/entry/src/main/ets/service/ParserConfig.ets MrdsApp/entry/src/main/ets/service/SiteService.ets MrdsApp/entry/src/main/ets/service/DomainResolver.ets MrdsApp/entry/src/main/ets/common/SiteConfig.ets`
- 远程规则若已下发，可在设置中清除解析规则缓存，或让 `version` 回退后重新拉取；客户端在规则校验失败时会保留旧规则，不会白屏。

---

## 11. 未验证 / 开放问题

1. **只有一个详情样本**：`content_end` 是否在所有模板（纯图集、双视频、锁定内容）都存在未验证；`bodyEnd` 的多级兜底就是为此设计。
2. `www.mrds66.com` / `mrds.com` 在当前网络不可达；真机网络下是否可达、是否应把 `DEFAULT_BASE` 换成通配内容域，需要产品决策。
3. 4 条被丢弃的卡片（207973、193721、47559、161308）是锁定/旧模板内容；是否应显示为“锁定”而不是静默丢弃，是既有产品问题，不属于本次升级。
4. 旧后缀（`baabfkmxe.cc` 等）何时下线未知；本次只是把新后缀加入候选。
5. `ehgqjcwz.cc` / `mvcoqqar.cc` 的通配 DNS 只测了 3–4 个单词，长期稳定性未知。
6. 视频 `auth_key` 有时效，详情页不能复用旧 HTML 缓存（现有代码已对 `/archives/` 禁用缓存）。

---

## 12. 附件与可复现命令

- 样本：`tools/scrapling/samples-round5/`，清单见 4.3。
- 探针输出 JSON：本次保存在 `tmp/probe-*.json`（临时目录，不提交）。
- 临时验证脚本：`tmp/check_proposed.mjs`、`tmp/check2.mjs`（仅用于对比 bodyEnd 效果，不提交）。

---

## 附录 A：关键 HTML 片段

标签（新）：

```html
<nav class="article-tag-list" id="article-tags" aria-label="文章标签">
    <a rel="tag" href="/tag/%E6%8A%96%E9%9F%B3/">抖音</a>
</nav>
```

正文结束锚点：

```html
<p id="content_end"></p>
```

地址块（正文开头，需剔除）：

```html
<blockquote class="article-address">
  <h2 class="article-address-title">每日大赛最新地址</h2>
  <p class="article-address-row"><span>国内访问</span><a href="https://mrdsc2.com">…</a></p>
  <p class="article-address-row"><span>海外访问</span><a href="https://mrds.com">…</a></p>
  …
</blockquote>
```

`mrdsc2.com` 跳转页（probe 计 302 字符，UTF-8 文件 308 字节）：

```html
<a id="hZf8rVXKpn" href="https://www.zsumfajol.cc/" target="_self">加载中...</a>
<script>…document.getElementById("hZf8rVXKpn")…</script>
```

## 附录 B：一句话总结

> 站点这次主要换了详情页的标签区和正文尾部标记；列表、搜索、视频、图床协议都没变。先把 `SiteService` 的标签/正文两处修好，再把 `ehgqjcwz.cc`、`mvcoqqar.cc` 加进线路后缀即可；旧域名目前仍然可用。

## 13. 实施记录（2026-12-22）

已按第 6、8 节落地：

- `SiteService.ets`：标签选择器改为 `id="article-tags"` → `</nav>`，保留旧 `class="keywords"` 兜底；正文清理新增 `<blockquote class="article-address">` 剔除。
- `parser.json` / `ParserConfig.ets`：`bodyEnd` 改为 `content_end` / `post-near` / `tags` / `footer` 四级；`homeway` 加入 `actual.ehgqjcwz.cc`，随后按 2026-12-22 的发布页替换为 `wnjxth5jqz1.mpogxmco.cc/ybml.html`；`suffixes` 加入 `ehgqjcwz.cc`、`mvcoqqar.cc`；规则版本升至 4（2026-12-22）。
- `DomainResolver.ets`：`HOME_WAY` 指向发布页 `wnjxth5jqz1.mpogxmco.cc/ybml.html`；`likelyContentHost` 识别新后缀与 `mrds*.com`；发布页中带 `/archives/`、`/category/` 等路径的链接优先作为内容候选；`resolve()` 对入口去重。
- `SiteConfig.ets`：`FALLBACK_SUFFIXES` 同步为 5 条；`ImageLoader.ets` 仅更新图床注释。
- `tools/scrapling/compare_client.mjs`：对照脚本同步新的标签/正文规则。

验证结果：

- 详情快照 207893：`tags=11`、`images=11`、`paragraphs=3 / kept=3`，正文不再出现「国内访问 / 海外访问」，`videoUrl` 为 m3u8。
- `npm run check`：PASS（UI lint 新增违规 0，source contracts / release guards 通过）。
- `devecocli check arkts`：exit 0，56 文件 0 error；debug 构建成功并在 Mate 60 Pro 启动、首页列表正常加载。
- 未在同一次运行中重跑线上 `probe.py`；结论基于仓库内 `samples-round5` 快照与客户端等价解析。
