# 每日大赛站点接口审计与客户端适配报告（2026-12-25）

| 项目 | 内容 |
| --- | --- |
| 审计时间 | 2026-12-25 22:33–23:05（Asia/Shanghai） |
| 审计对象 | 「每日大赛」站点及其官方入口、导航页、社区页、前端脚本 |
| 对照代码 | `MrdsApp` 当前工作区：`APP_VERSION=1.8.7`、`parser.json version=5` |
| 抓取工具 | [Scrapling](https://github.com/D4Vinci/Scrapling) 0.5.4 静态 `Fetcher`（curl_cffi 指纹） |
| 交付性质 | **只读审计报告，未修改任何生产代码、规则或配置** |
| 结论 | 核心 HTML 解析已经跟上最新模板；主要缺口是**线路常量过期**和**反爬重试上限偏小**；新增的社区 JSON 接口可选择接入，但不是本次升级的必需项 |

> 原始快照包含站点原文与成人向标题，只保存在本地 `tmp/site-audit-2026-12-25/`，未写入文档、未提交。本报告只引用结构、计数、状态码和脱敏后的样例。

---

## 1. 执行摘要

本次升级后，站点仍是 **Typecho + Mirages 主题的服务端渲染站点**，绝大多数页面没有改成 SPA；同时新增/强化了三类变化：

1. **域名体系整体轮换**：当前内容域为 `*.drdvdthsg.cc` 与 `*.zjhoezdfj.cc`，入口页/源码里仍大量保留旧 canonical `www.mrds66.com`。
2. **反爬验证加强**：部分路由先返回 403「Loading」页，要求客户端计算 `SHA256(c + ":" + n)` 前三位为 `000` 的 nonce，写入 `mdv` Cookie 后重试；高并发抓取时会大面积触发。
3. **新增前端驱动的业务能力**：求瓜心愿墙 `/qgxy-api/webcollect`、站内消息/IM、AI/账户插件。它们不是当前原生客户端的核心阅读链路，但构成了站点的「其他可用接口」。

对现有应用的影响：

- **无需重写解析器**。最新模板使用的 `z-bg-loader-url`（列表封面）、`z-image-loader-url`（正文图片）、`article-tags`、`content_end`、`dplayer data-config` 均已在当前 `ParserConfig.ets` / `SiteService.ets` 中适配；35 个跨年代详情样本验证通过。
- **必须更新线路种子**：`ParserConfig` / `DomainResolver` / `SiteConfig` 中的 homeway 与后缀仍停留在 `mpogxmco.cc`、`ehgqjcwz.cc`、`txapgzcyw.cc` 等旧域名；本次实测这些 homeway 全部超时。官方入口 `mrds114.com` 目前仍能通过 JS 跳转到导航页，所以是「退化但有兜底」，不是完全不可用。
- **建议增强反爬重试**：当前 `HttpClient` 已实现 PoW 求解，但单次请求最多只处理 2 次挑战；本次审计中 `/feed/`、`/search-empty/` 等路径出现连续 3 次挑战后才成功的记录。是否需要提高上限应以真机复测为准。
- **可选新增能力**：`/qgxy-api/webcollect` 的公共只读接口（心愿列表、心愿详情、评论、投稿渠道）无需登录即可返回 JSON，原生端可以复用 `ImageLoader` 的 AES 解密能力做一个「求瓜心愿墙」；写入类接口需要站点账号 token，当前应用没有账号体系，不建议在本次改动中引入。
- **IM / AI / 广告 / 统计接口不进入客户端**：这些接口要么返回加密信封（`data` + `sign`）且依赖厂商 SDK，要么是第三方统计，适配成本高、偏离阅读器定位。

---

## 2. 审计范围、方法与边界

### 2.1 实际覆盖

| 对象 | 覆盖方式 | 结果 |
| --- | --- | --- |
| 入口链 | 用户给的 `1wtb9.ehgqjcwz.cc/ybml.html`、`mrds114/115.com`、`mrdsc2/3.com`、`mrds113.com`、`patnfapdl.cc` | 已验证跳转链、现行 6 条线路 |
| 列表页 | 首页第 1/2/2199 页、20 个频道首页、搜索第 1/2 页、标签页、`archives.html` | 均返回 200，结构与条数已核对 |
| 详情页 | 按时间分层抽样 84 个 ID（1091–208560），成功解析 35 个 200 页面 | 覆盖单视频、多视频、纯图集、无媒体公告 |
| 全量枚举 | `sitemap.xml` 及其全部 18 个子 sitemap | 65,889 条文章 URL、6,712 条标签 URL、20 个频道、1 个首页 |
| 评论 | `/comment/{id}.json` 5 个样本（含不存在 ID）、评论表单 HTML | 结构、计数、空结果已验证 |
| 前端脚本 | 同站 23 个 JS 包（DPlayer、Im、AI、社区、主题主脚本等）+ 页面内联脚本 | 提取全部 API 字面量并回溯调用点 |
| 入口/安装页 | `2bd.qxghlepc.cc`、`mrds1.app` 落地页脚本与 `/Landing/index` | 仅作辅助清点，不建议接入 |
| 社区只读 API | `channels`、`feedbackTypes`、`wishes(new/hot)`、`wishes page=2`、`comments`、`wishPublic`、`wishDetail`、`uploadConfig`、未知 action | 已验证 |
| 写入 API | 评论提交、社区投稿/心愿/反馈/评论/点赞 | **未执行**，只从页面脚本确认字段与行为 |

### 2.2 未做/边界

- 没有逐个 GET 65,889 篇详情页或下载任何视频、图片原文件；仅验证了少量图片/HLS 播放列表响应、检查了二进制头，未保存媒体文件。
- 没有尝试登录、注册、充值、提交投稿、评论、点赞或绕过账号权限。
- 没有把第三方统计/广告请求发出去，只静态读取脚本中的地址并标注。
- 域名是短周期轮换资产，本报告的域名结论仅对 **2026-12-25 当晚** 的实测负责，合并前需再跑一次验证。
- 本次直连 `www.mrds66.com`、`mrds.com` 均超时；这只能说明当前网络路径不可达，不等于站点永久下线。

### 2.3 复现方式

```powershell
$py = 'C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
$env:PYTHONIOENCODING = 'utf-8'

# Scrapling 静态抓取（不需要 scrapling install 浏览器）
& $py -m pip install "scrapling[fetchers]"

# 基础页面
& $py tmp\audit_lib.py https://actual.drdvdthsg.cc/ https://actual.drdvdthsg.cc/archives/208557/
```

审计脚本与中间产物在 `tmp/`：

- `tmp/audit_lib.py`、`tmp/pow_fetch.py`、`tmp/test_community.py`：Scrapling 抓取、PoW、社区 API 测试
- `tmp/site-audit-2026-12-25/manifest.jsonl` + `cache/`：所有请求的状态、响应头与文本快照
- `tmp/site-audit-2026-12-25/api/`：只读 API 原始响应
- `tmp/site-audit-2026-12-25/detail_matrix.jsonl`：详情模板矩阵结果

---

## 3. 站点拓扑与线路现状

### 3.1 实际入口链

```text
用户入口（旧域名）
  https://1wtb9.ehgqjcwz.cc/ybml.html
    └─ 301 → https://actual.drdvdthsg.cc/ybml.html（200，回家的路）

发布页「回家的路」当前内容
  国内访问：https://mrds115.com
  备用网址：https://mrdsc3.com
  永久地址：https://mrds.com
  官方 App：https://2bd.qxghlepc.cc（mrds1.app）
  涩涩导航：https://f47b.plpwkwjr.cc（第三方推广，不是内容接口）

国内入口（mrds113 / mrds114 / mrds115 / mrdsc2 / mrdsc3）
  └─ 200 小页面「加载中...」→ JS location.replace → https://www.patnfapdl.cc/
       ├─ 主线路：and / bend / cake . drdvdthsg.cc
       └─ 备用线路：bite / armed / alter . zjhoezdfj.cc

内容镜像
  https://actual.drdvdthsg.cc/      （本次主要抓取入口，200）
  https://actual.zjhoezdfj.cc/      （同一内容集群，200）
  其他随机英文单词子域 + 上述两个后缀（通配 DNS，实测多个可用）
```

实测状态：

| 地址 | 结果 | 备注 |
| --- | --- | --- |
| `https://1wtb9.ehgqjcwz.cc/ybml.html` | 200（先 301） | 最终到 `actual.drdvdthsg.cc/ybml.html`，84,573 字节左右 |
| `https://actual.drdvdthsg.cc/ybml.html` | 200 | 89 KB 级，标题「回家的路」 |
| `https://mrds115.com/`、`mrds114.com/`、`mrdsc3.com/`、`mrdsc2.com/`、`mrds113.com/` | 200 | 均为约 302–312 字节 JS 跳转页，目标 `www.patnfapdl.cc` |
| `https://www.patnfapdl.cc/` | 200 | 标题 `mrdsk.com`，列出 6 条线路 |
| `and/bend/cake.drdvdthsg.cc`、`bite/armed/alter.zjhoezdfj.cc` | 全部 200 | 首页均为完整内容页（约 211 KB） |
| `https://www.mrds66.com/`、`https://mrds.com/` | 超时 | 当前网络不可达；HTML canonical 仍指向它们 |
| 旧 `https://actual.ehgqjcwz.cc/ybml.html` | 超时 | Parser/Resolver 中仍配置 |
| 旧 `https://breast.txapgzcyw.cc/ybml.html` | 超时/接收极少字节 | 同上 |
| 旧 `https://wnjxth5jqz1.mpogxmco.cc/ybml.html` | 超时 | 当前 `DomainResolver.HOME_WAY` 所指 |

补充观察：

- 同一内容在不同请求中会被重定向到随机英文单词子域（如 `d3gbed2ley04jq.zjhoezdfj.cc`、`blame.zjhoezdfj.cc`、`bench.zjhoezdfj.cc`、`card.zjhoezdfj.cc` 等），返回同一份页面；这是站点主动的域名轮换，不是异常。
- 页面 canonical/og:url 一律写 `https://www.mrds66.com/...`，而当前直连该 canonical 超时。**客户端不能把 canonical 当作立即可用的 activeBase**；当前 `SiteService` 在走官方线路时用 `DomainResolver.lineOf(seed)` 覆盖 origin 的做法是正确的方向。
- 三个旧后缀 `baabfkmxe.cc`、`txapgzcyw.cc`、`kgkwmqvvs.cc` 在 12-21 仍可用，本次未再逐个验证，不能假定 12-25 仍稳定。

### 3.2 与当前应用常量的差异

| 文件/字段 | 当前值 | 2026-12-25 实测 | 建议 |
| --- | --- | --- | --- |
| `SiteConfig.DOMESTIC_LINE` / `Store.DEFAULT_BASE` | `https://mrds114.com` | 200 JS 跳转 → `patnfapdl.cc` | 仍可用；可换成发布页最新的 `https://mrds115.com`，非急需 |
| `SiteConfig.OVERSEAS_LINE` | `https://mrds.com` | 超时 | 保留；海外网络另测 |
| `ParserConfig.DEFAULT_PARSER_RULES.routes.homeway` | `wnjxth5jqz1.mpogxmco.cc`、`actual.ehgqjcwz.cc`、`breast.txapgzcyw.cc` 的 `/ybml.html` | 三个均超时 | **更新为 `actual.drdvdthsg.cc/ybml.html` 等现行入口** |
| `parser.json.routes.homeway` | 同上 | 同上 | 同步更新并升版本号 |
| `ParserConfig` / `parser.json` 的 `suffixes` | `ehgqjcwz.cc`、`mvcoqqar.cc`、`baabfkmxe.cc`、`txapgzcyw.cc`、`kgkwmqvvs.cc` | 均非这轮主后缀 | 换成/补入 `drdvdthsg.cc`、`zjhoezdfj.cc` |
| `DomainResolver.HOME_WAY` | `https://wnjxth5jqz1.mpogxmco.cc/ybml.html` | 超时 | **更新为 `https://actual.drdvdthsg.cc/ybml.html`** |
| `DomainResolver.likelyContent()` | 依赖 `routes.suffixes` 判断优先级 | 新后缀不在列表 → 6 条线路都会被当「others」，仅因 patnfapdl 链接顺序靠前而碰巧可用 | 更新 suffixes 后即可正确优先 |
| `DomainResolver.MAX_FOLLOW` / `resolveTarget` | 最多探测 4 个候选 | 6 条线路；当前链接顺序前 4 个可用 | 更新后无需改逻辑 |
| `ParserConfig/checkRoutes` 上限 | homeway ≤3、canonical ≤5、suffixes ≤5 | 新配置必须卡在上限内 | 注意 |

> 结论：即使不改线路常量，应用仍可能靠 `mrds114.com → patnfapdl.cc` 的兜底路径工作；但所有 homeway 种子都是死域名，解析链路每次先浪费超时预算，且顺序变化就会退化。这是本次最值得先修的适配项。

---

## 4. 可用接口总表

标记说明：**公开** = 匿名可读；**PO** = 可能返回 403 PoW 证明页（当前 `HttpClient` 已有求解逻辑）；**登录** = 需要站点账号；**不采用** = 与原生阅读器无关或不建议接入。

### 4.1 核心内容与 HTML 路由

| 接口 | 方法 | 状态/格式 | 说明与样本 | 对应用途 |
| --- | --- | --- | --- | --- |
| `/` | GET | 200 HTML；PO 视情况 | 首页。43 个 `<article>` = 13 个 `.ad-item` + 30 个内容卡；其中 26 个有标题/时间，4 个无标题/时间但有封面（现有 `FeedService` 会用占位标题保留） | `FeedService.loadHome(1)`，已用 |
| `/page/{n}/` | GET | 200 HTML | `n=1..2199`；`/page/2/` 正常，末页 `/page/2199/` 仅 12 卡；`/page/2`（无尾斜杠）会被挑战/不可直接使用 | 首页分页，保持尾斜杠 |
| `/category/{slug}/` | GET | 200 HTML | 20 个频道全部 200；每页 30 条内容 + 4 个广告（首页） | `FeedService.loadCategory`，已用 |
| `/category/{slug}/{n}/` | GET | 200 HTML | 页码直接拼在 slug 后，尾斜杠必须有；各频道末页见附录 A | 频道分页，已用 |
| `/archives/{id}/` | GET | 200 HTML | 详情页，约 120–203 KB；响应式/懒加载模板；`id` 为数字 | `FeedService → SiteService.loadDetail`，已用 |
| `/search/{kw}/` | GET | 200 HTML；PO | 路径编码的搜索页；`吃瓜` = 3,046 条 → 102 页；每页 30 卡 | `FeedService.loadSearch`，已用 |
| `/search/{kw}/{n}/` | GET | 200 HTML；PO | `吃瓜` 第 2 页 200，30 卡 | 搜索分页，已用 |
| `/search-empty/{kw}/` | GET | 200 HTML；PO | 无结果重定向目标；例如 `/search/zzzzqqqqxxxx/` → `/search-empty/zzzzqqqqxxxx/`；`/search-empty/` 本身 200 | 处理空结果即可 |
| `/tag/{tag}/` | GET | 200 HTML；PO | 标签页，模板同列表卡片；`吃瓜` 30 卡、共 46 页 | 当前未用；可由详情标签扩展 |
| `/tag/{tag}/{n}/` | GET | 200 HTML；PO | 标签分页；sitemap 中共 6,712 个标签 | 同上 |
| `/archives.html` | GET | 200 HTML | 「往期内容」时间线，不是 `<article>` 卡片模板，而是 `.item` 列表；60 条/页；下一页 `/archives/page/2/` | 当前未用；若要「往期」需单独解析器 |
| `/ybml.html` | GET | 200 HTML | 「回家的路」发布页；含地址块、邮箱、App/导航外链 | 线路解析读取地址块 |
| `/?s={kw}` | GET | 200 HTML | **无效搜索**：返回内容与 `/` 逐字节相同，不产生结果页 | 不要用；保持 `/search/{kw}/` |
| `/action/api/search?s={kw}` | GET | 200 JSON；PO | 仅返回 `{"total":N}`：吃瓜 3046、未命中/空串 0 | 可选：搜索前预检/空结果判断 |
| `/sitemap.xml` | GET | 200 XML | 索引，18 个子 sitemap | 不适合日常客户端；可用于离线盘点/预取 |
| `/sitemap/sitemap-*.xml` | GET | 200 XML | 见 4.3；实际内容为全站 URL 列表 | 审计/SEO |
| `/feed/`、`/feed/rss/`、`/feed/atom/` | GET | 200 RSS/RDF/Atom；PO 强 | 根 feed 各 10 条；文章级/频道级/标签级/搜索级同理（见 4.3） | 当前未用；不建议替代 HTML |
| `/action/xmlrpc` | GET/POST | 503 文本 | 「后台登录验证未配置,请联系管理员」；虽需先过挑战，但功能不可用 | 不使用 |
| `/archives` | GET | **404 HTML** | 不是有效路由；有效的是 `/archives.html` 与 `/archives/{id}/` | 修正任何误写 |

内部静态/推广页实测：

- 200 HTML：`/about.html`、`/199560.html`、`/172851.html`、`/app.html`（→ `2bd.qxghlepc.cc`）、`/search-empty/`、`/qun.html`（跳转 Telegram 群）、`/sese.html`（→ 第三方导航 `f47b.plpwkwjr.cc`）。
- 301/302 或跳转外部：`/192779.html` → `chengguo7.com`、`/206686.html` → `huangguoaixs.com`、`/187011.html` → `hifans2.com`、`/197294.html` → 外部站点、`/github.html` → GitLab README、`/36823.html`、`/36811.html`、`/190967.html`、`/38259.html`、`/twitter.html` 等为外部推广跳转。
- 403 挑战：`/jiaruwomen.html`、`/telegram.html`、`/policy.html`、`/privacy-policy.html`、`/dmca.html`、`/2257a.html`、`/comments/`。这些多为声明/推广页，非客户端功能依赖。
- `/admin*`、`/my/message/` 属登录后台/消息中心，未审计。

### 4.2 匿名 JSON API（与原生客户端最相关）

#### A. 评论读取 `GET /comment/{id}.json`

- 状态 200，`application/json; charset=utf-8`；对应当前文章 ID，同源相对路径即可。
- 顶层为**数组**；每条顶层评论含 `children`（楼中楼一层，子项没有 `children`）。
- 字段与类型（实测 4 个样本一致）：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `coid` | string | 评论 ID；子评论同 |
| `parent` | string | 父评论 ID，顶层通常 `"0"` |
| `author` | string | 昵称 |
| `text` | string | 评论文本（可能含 `@` 引用、换行等） |
| `date` | string | 站点格式化时间 |
| `avatar` | string | 头像 URL |
| `children` | array | 仅顶层有；元素为去掉 `children` 的同类对象 |
| `is_top` / `is_system` / `is_official` / `is_god` | int | 标记位 |
| `height` | int | 页面使用的高度提示 |

样本规模：

| ID | 顶层数 | 楼中楼总数 | 响应大小 | 备注 |
| --- | ---: | ---: | ---: | --- |
| 208062 | 2,482 | 34 | 635,694 B | 热门公告页，顶层评论很多 |
| 208557 | 16 | 10 | 5,320 B | 普通视频页 |
| 208336 | 25 | 14 | 7,861 B | 普通视频页 |
| 207973 | 187 | 176 | 77,748 B | 图集页 |
| 999999999 | 0 | 0 | 2 B（`[]`） | 不存在也返回 200 空数组 |

适配判断：

- `CommentService.load()` 解析路径 **仍然正确**；对 `coid` 数字/字符串的兼容已在 `toComment` 中。当前 JSON 的 `coid`、`parent` 均为字符串，不是破坏性变化。
- 当前 `children` 只平铺两层，现有递归 + 深度限制没问题。
- 接口**没有分页参数**，全量返回；热门页可超过 600 KB / 2400 条顶层评论。是否在前端截断顶层数量属于性能优化，不是接口兼容问题。
- 头像/字段可忽略；若以后支持回复，`parent` 是提交字段。

#### B. 评论提交 `POST /archives/{id}/comment`

- 表单页 HTML：`<form method="post" action="/archives/{id}/comment" id="comment-form" novalidate>`。
- `application/x-www-form-urlencoded` 字段：
  - `text`（必填，评论正文）
  - `author`（必填，昵称）
  - `parent`（可选；回复某条评论时由页面脚本填入被回复评论的 `coid`）
- 站点脚本成功判定：JSON `status` 为真 → 显示「评论成功,等待审核」。因此该接口是**提交后审核**，不代表立即出现在 `/comment/{id}.json`。
- 当前应用 `HttpClient.postCommentForm()` 只发 `author` + `text`，与顶层评论兼容；回复楼中楼需新增 `parent`（P2 可选）。
- 本审计**未执行提交**，仅从详情页内联脚本和表单确认。

#### C. 搜索总数 `GET /action/api/search?s={keyword}`

- 只返回 `{"total":3046}` 这种最小 JSON；`s` 需 URL 编码；空值/无匹配返回 `{"total":0}`。
- 页面主题用它决定跳 `/search/{kw}/` 还是 `/search-empty/`；当前 `total` 与搜索页页数（3,046 / 30 ≈ 102）一致。
- 实测直接请求先返回 403 挑战页；求解 PoW 后 200。对原生客户端而言，`/search/{kw}/` 已足够，**不建议额外增加这个预检请求**（只会增加一次被挑战概率）。

#### D. 求瓜心愿墙 `/qgxy-api/webcollect`（新增可选项）

这是本次审计发现的**唯一一个匿名可用的站点业务 JSON API 组**，由 `qgxy/js/community.js` 调用。

通用约定：

- 地址模板：`{content-origin}/qgxy-api/webcollect?do={action}`（同源相对路径）。
- **只接受 POST**；请求头 `Accept: application/json`、`Content-Type: application/json`，请求体为 JSON。GET 同地址会触发 403 挑战/不返回业务数据。
- 响应信封：`{"status":1|0|-1,"msg":"...","data":...}`；`1` 成功，`0` 业务失败（如「心愿不存在」「接口不存在」），`-1` 未登录（「请先登录」）。
- 当前应用**没有调用任何 `/qgxy-api` 接口**；以下均为本次实测结果。

| `do=` action | 请求体 | 匿名结果 | 说明 |
| --- | --- | --- | --- |
| `channels` | `{}` | 200，`status=1`，数组 3 项 | 投稿渠道：Telegram、邮箱、X；项字段 `id,card_title,channel_name,icon,info_title,info_content,sort,buttons[]`，`buttons[].{text,action,target,emphasis}` |
| `feedbackTypes` | `{}` | 200，`status=1`，数组 7 项 | 反馈分类：`id,name,sort,enabled` |
| `wishes` | `{"page":1,"sort":"new"}` 或 `"hot"` | 200，`status=1` | `data={page,page_size:10,total:389,list[]}`；第 2 页可正常取；`sort` 仅 `new`/`hot` |
| `comments` | `{"wish_id":1256}` | 200，`status=1`，数组 6 项 | 某心愿评论；字段 `coid,author,avatar,text,created,parent,is_top,is_god,is_system,is_official,is_mine`；不存在的 `wish_id` 返回 `status:0,"msg":"心愿不存在"`；无心愿评论返回 `data:[]` |
| `wishPublic` | `{"wish_id":1256}` | 200，`status=1` | 仅公开已审核心愿；字段同列表项（见下） |
| `wishDetail` | `{"wish_id":1256}` | 200，`status:-1`「请先登录」 | 需账号 token，即使该心愿已公开；原生端匿名场景应改用 `wishPublic` |
| `uploadConfig` | `{}` | 200，`status:-1`「请先登录」 | 附件上传配置需登录 |
| `like` | `{"wish_id":...}` + token | **未执行**（写） | 点赞/取消点赞；返回 `wish_id,like_count,is_liked` |
| `submission` | 投稿表单 JSON + token | **未执行**（写） | 投稿；可能需 `request_id` 幂等键与附件字段 |
| `wish` | 心愿表单 JSON + token | **未执行**（写） | 提交心愿 |
| `feedback` | 反馈表单 JSON + token | **未执行**（写） | 提交反馈 |
| `comment` | 评论表单 JSON + token | **未执行**（写） | 心愿评论，返回 `status=waiting|approved` |
| 其他 | `{}` | 200，`status:0`「接口不存在」 | 未知 action 处理明确 |

`wishes` 列表项结构（匿名响应实测）：

```json
{
  "id": 1256,
  "title": "标题文本",
  "content": "正文文本",
  "like_count": 94,
  "is_liked": false,
  "comment_count": 6,
  "created": 1796812784,
  "published_at": 1796823254,
  "status": "approved",
  "images": [{"id": 828, "url": "https://pic.utukdp.cn/upload_01/xiao/..."}]
}
```

- `created` / `published_at` 为 Unix 秒。
- `images[].url` 指向图床 `/xiao/` 加密路径，前端注释明确「`/xiao/` 为 AES 密文，走 z-image-loader」；若原生端接入，直接复用 `ImageLoader` 即可，不要当普通图片加载。
- `status` 列表仅 `approved`；心愿详情页可能含 `pending/approved/rejected/offline`，匿名只能读 approved。

对应网页路由（均 200 HTML，页面脚本会做登录 gate）：

| 页面 | `data-page` | 说明 |
| --- | --- | --- |
| `/qgxy/wycg.html` | `wishes` | 求瓜心愿墙：`sort=new|hot`、`page` 查询参数由前端 JS 调 `wishes` |
| `/qgxy/xyxq.html?id={wishId}` | `wish-detail` | 心愿详情；`discussion=1` 定位讨论区 |
| `/qgxy/wytg.html` | `submit` | 我要投稿（需登录） |
| `/qgxy/wtfk.html` | `feedback` | 问题反馈（需登录；未过挑战时返回 403 PoW） |

匿名读取结论：**公共读取 API 确实可用**（`channels/feedbackTypes/wishes/comments/wishPublic`），但原网页前端把整个社区页面包在登录 gate 中，原生端若接入需要自己封装，不要照搬网页的「必须登录」状态。写入/个人化操作需要站点账户 token（`localStorage.__token__`），当前应用无账户模块，建议只做只读心愿墙或暂不接入。

#### E. 站点可用性旁路配置 `/aw-fo/*`

- `GET /aw-fo/api/config` → 200 JSON（116 B）：

```json
{"v":3,"role":"main","mode":"auto","targets":["jozyreex.cc","beirlryo.cc","njtafxpej.cc"],"timeout":8,"countdown":2}
```

- 作用：`aw-fo/boot.js` 读取它，在浏览器里注册 `/aw-fo-sw.js` 做「域名被封自动切换」，并在 `arrive` 时 POST `/aw-fo/api/event` 上报。`/aw-fo/api/event` GET 返回 405，是写接口，本审计未 POST。
- `targets` 三个域名本次 DNS 均无解析结果（`DNS server returned answer with no data`），说明当前未启用或仅作预留，**不能当作当前可用内容线路**。
- 对原生端：不需要复用 Service Worker/上报；如果未来要提高抗失联能力，可以把 `/aw-fo/api/config` 当作「官方候选域名提示」只读观察，但当前收益低，P3。

### 4.3 Sitemap 与 Feed（完整枚举结果）

`GET /sitemap.xml` 是 sitemapindex，指向 18 个子 sitemap（都需把 host 换成当前可用内容域访问；直接访问 `www.mrds66.com` 在本环境超时）：

| 子 sitemap | URL 数 | 备注 |
| --- | ---: | --- |
| `sitemap-home.xml` | 1 | 首页 |
| `sitemap-category.xml` | 20 | 20 个频道 |
| `sitemap-archives-1.xml` … `-13.xml` | 各约 5,000（首个 4,999） | 文章 ID 非连续、跨年份乱序，不能按分片推日期 |
| `sitemap-archives-14.xml` | 901 | 最早内容（含 ID 1091） |
| **文章合计** | **65,889**（去重后同） | 覆盖 ID 1091–208570，最早 lastmod 2022-02，最新 2026-12-25 |
| `sitemap-tags-1.xml` | 5,000 | 标签 URL（已编码） |
| `sitemap-tags-2.xml` | 1,712 | 同上 |
| **标签合计** | **6,712** | |

Feed 路由是 Typecho 通用嵌套形式：`/feed/`、`/feed/rss/`、`/feed/atom/`，以及附加到任意内容路径前：`/feed/archives/{id}/`、`/feed/atom/archives/{id}/`、`/feed/category/{slug}/`、`/feed/tag/{tag}/`、`/feed/search/{kw}/`、`/feed/ybml.html` 等（页面 `<link rel="alternate">` 自动声明）。

实测：

- `https://actual.zjhoezdfj.cc/feed/`：200 `application/rss+xml`，约 81 KB，10 个 `<item>`。
- `/feed/rss/`：200 `application/rdf+xml`，约 14.5 KB。
- `/feed/atom/`：200 `application/atom+xml`，约 84 KB，10 个 `<entry>`。
- `/feed/archives/208557/`：200 RSS，约 4.9 KB，10 个 `<item>`。
- 这些地址全部先 403 挑战；**`actual.drdvdthsg.cc/feed/...` 被重定向到 `actual.zjhoezdfj.cc` 时，原 host 的 `mdv` Cookie 不能带走，需要在最终 host 重新求解**。本次直接对最终 host 求解后成功。
- 客户端目前不依赖 Feed；无需为本次升级接入（若接入可替代被挑战的列表页，但同样要处理 PoW，且 RSS 内容字段与 HTML 模型不同）。

### 4.4 平台型/辅助接口（观测与实测）

这些接口出现在页面源码里，但与「列表/详情/播放」核心链路无关，**不建议纳入本次原生客户端适配**。

#### IM / 消息中心

- 配置：`window.__TJ_MRDS_IM_CONFIG__` → `apiBase: https://api1.icgmqznh.xyz/api.php`、`assetBase: https://api1.icgmqznh.xyz/`、`getImTokenUrl: /api/im/webconfig`、`pluginUrl: /usr/plugins/Im`、`messageUrl: /my/message/`。
- SDK：`/usr/plugins/Im/assets/js/mimi-im-sdk-v2.1.0.lite.min.js`、`tjim.v1.0.4.min.js`、`/usr/plugins/Im/assets/im/im.js`；`im.js` 中实际请求：
  - `POST /api/im/announcements`，体 `{last_id, limit, publish_to:"WEB"}`（分页游标）
  - `POST /api/im/ads`，体 `{page:1, limit:20}`
- 实测（拼接 `apiBase` 后）：
  - `GET https://api1.icgmqznh.xyz/api.php/api/im/webconfig` → 200 `{"errcode":0,"timestamp":...,"data":"<密文>","sign":"..."}`（218 B）
  - `POST .../api.php/api/im/announcements` → 200 同样加密信封（569 B）
  - `POST .../api.php/api/im/ads` → 200 加密信封（308 B）
  - `POST .../api.php/api/im/config` → 200 加密信封（218 B）
  - `.../api.php` 裸路径 → 404；webconfig 在 `api.php/api/im/webconfig` 与根路径 `/api/im/webconfig` 两种拼接都返回同一形态的加密信封。
- `data` 是需 SDK 密钥解密的密文，还带 `sign`、时间戳；另有 `sdk.api.cdflow.cn`、`im.tapi.flowcd.cn` 等第三方 SDK 域名。客户端没有该 SDK 的密钥/协议，直接复刻成本高，且属于站内消息业务，**不采用**。

#### AI / 账户 / 广告推荐插件

- 配置：`window.AI_API_BASE_URL = "https://api2.jpfviwgkz.cc/api.php"`；`window.WEB_COLLECT_API_BASE_URL = "https://www.mrds66.com"`；`AI_FRONT_END_URL` 为随机 `*.zvpxyyql.cc`；`/usr/plugins/Common/index-ai.js` 里的 axios `baseURL` 默认 `https://api1.icgmqznh.xyz/api.php`（可被 `AI_API_BASE_URL` 覆盖）。
- 源码中出现的路径（多为 POST，带账户 token/加密参数）：
  - `popup.js`：`/api/adreco/config`（广告推荐配置，实测 `https://api2.jpfviwgkz.cc/api.php/api/adreco/config` 返回 200 加密信封）、`/api/v1/ads`、`/api/v1/events/report`、`/api/account/loginByPassword`、`/api/account/registerByPassword`、`/sdk/auto-loader.js`
  - `ai-entry.js`：`POST /api/jump`（`baseURL` 默认 `https://staff.zvpxyyql.cc`，体 `{id, from_type:"web"}` + `outerParams.appid='007'`）、`/api/ainew/bringIn`；依赖 `$UserManager.isLogin()` 与 localStorage `__token__`
  - `index-ai.js`：`/api/user/userInfo`、`/api/ainew/rebate`、`/my/recharge/`
- 这些接口返回加密数据或需登录，属于站点 AI/账户/推广体系；本次仅验证了 webconfig 与 adreco config 的匿名响应形态，登录/注册/跳转/充值均未执行。**不进入客户端**。

#### 统计、埋点、第三方

| 地址 | 来源 | 处理 |
| --- | --- | --- |
| `https://ap.dc-report1.cc/api/eventTracking/report.json` | `window.tjDataLayer` 配置 | 第三方事件统计，禁用/忽略 |
| `https://api.shuifeng.cc/api/eventTracking/report.json` | `tjtag.min.v.3.2.18.js` 默认 | 同上 |
| `https://www.googletagmanager.com/gtag/js?id=G-FY0XHF5T9E` | GA | 第三方统计 |
| `https://static.addtoany.com/menu/page.js` | 分享按钮 | 第三方 |
| `https://api.anotherhome.net/OwO/OwO.json` | 主题表情回退 | 第三方静态资源 |
| `https://sdk.api.cdflow.cn`、`https://im.tapi.flowcd.cn`、`https://new.ycomesc.live/imgUpload.php` | Mimi SDK / 上传组件 | 第三方或账户上传，不接入 |

> 本审计不触发上述埋点，也不建议原生端模拟任何统计上报（现有应用无第三方统计/埋点，应保持）。

#### 官方下载落地页（与内容客户端无关）

- 页面：`https://2bd.qxghlepc.cc/`（标题 `mrds1.app`），由发布页 `app.html` 跳转而来。
- 实测：
  - `GET /Landing/index` → 200 JSON `{"status":0,"msg":"ok","data":{"config":{title,subtitle,banner,banner_mobile},"banners":[...]}}`，用于落地页横幅配置。
  - `GET /index/index/pwa?aff_code=` → 200 HTML（PWA/下载说明页）。
  - `/static/assets_v5/js/app.js` 中 `LANDING_API_URL="/Landing/index"`、`STAT_ENDPOINT="/index/stat"`；`/index/stat` 是下载统计 POST（`type=1/2/3...`、`url`、`error`），**未调用**。
  - `/index.php/index/mobileConfig?aff_code=` 与 `/index/index/mobileConfig?aff_code=` → 200 `text/xml` Apple `.mobileconfig` 描述文件（约 47 KB），属于 iOS 安装配置，**不建议调用/解析**。
  - 下载静态 APK 等地址在云 CDN，不在本报告展开。
- 对 HarmonyOS 客户端：继续走现有 GitHub Releases 更新检查，不接入该落地页。

---

## 5. 媒体接口与解析协议

### 5.1 列表封面

- 当前首页 30 个有效卡的封面均在 `<div class="blog-background" z-bg-loader-url="...">` 或卡片内 `z-bg-loader-url` 上，**不再使用旧 `loadBannerDirect(...)` 脚本作为唯一来源**；43 个卡（含广告）全部带该属性。
- 当前 `parser.json` 的 `list.cover` 已把 `z-bg-loader-url="([^"]+)"` 放第一位，正确。
- 实测取一张封面：
  - URL 主机 `pic.utukdp.cn`，路径 `/upload_01/xiao/2026...jpeg`
  - HTTP 200，`Content-Type: binary/octet-stream`，GET 返回约 222 KB 非 JPEG 魔数（首字节 `65 d9 ...`），即 AES 密文。

### 5.2 正文图片

- 当前详情正文图片全部为：

```html
<img src="/usr/plugins/tbxw/zw.png" data-xuid="..." z-image-loader-url="https://pic.utukdp.cn/upload_01/xiao/...jpeg" ...>
```

- 35 个详情样本共 **345** 张正文图片，全部带 `z-image-loader-url`；`data-xkrkllgl` 出现次数为 **0**。旧图集页（如 207973）也使用新懒加载属性。
- 实测一张正文图片：HTTP 200，`binary/octet-stream`，约 75 KB，非 JPEG JPEG 魔数（`09 3d e3 ...`）；同封面同样是 AES-128-CBC/PKCS7 密文。
- `/usr/plugins/tbxw/js/zzz.js` 仍包含相同的 key/IV 片段：
  - key（UTF-8）：`f5d965df75336270`
  - iv（UTF-8）：`97b60394abc2fbe1`
- 结论：`ImageLoader` 的「下载 → 识别文件头 → AES-128-CBC 解密 → ImageKit → 缓存」协议**不变**；现有密钥与注释已更新为 `pic.utukdp.cn`，无需改动。
- 注意：`z-image-loader-url` 在页面里同时被广告/装饰图使用（不在 `articleBody` 内的不要当正文）；当前 `SiteService` 过滤 `article-top-banner`、`no-zoom`、占位图，逻辑仍有效。

### 5.3 视频 HLS

- 详情视频仍是 `<div class="dplayer" data-config='{...JSON...}'>`；JSON 字段集合稳定：
  `live,autoplay,theme,loop,screenshot,hotkey,preload,lang,logo,volume,ads_skip,ads_duration,video_player_ads,mutex,video,video_h265`。
- `video.url`：H.264 HLS；`video_h265.url`：H.265 HLS。客户端只需要 `video.url`。
- 实测样本（208557/169128/205816）：
  - host `hls.wobiuy.cn`
  - 路径形如 `/videos5/<md5>/<md5>.m3u8`
  - 查询参数 `auth_key=<exp>-<rand>-0-<hash>&v=3&time=0`
  - `auth_key` 第一段为过期 Unix 时间戳（样本为 2026-12-25 当天；不同详情生成时间不同）
  - 带内容域 `Referer` / `Origin` 请求头可取到播放列表；GET 返回 `text/plain; charset=utf-8`、HTTP 200、4,420 B、54 行、合法 `#EXTM3U`（**media playlist，不是 master**）
  - 含 `#EXT-X-KEY:METHOD=AES-128,URI="...",IV=0x...`，说明 HLS 分片 AES-128 加密；解密 key URI 在扩展标签/密钥请求中，客户端现有播放/离线逻辑已处理该类流。
- 适配要求：
  - **不能缓存/复用详情 HTML 中的旧签名 URL**；当前 `SiteService` 对 `/archives/` 禁用 HTML 缓存是正确的。
  - `videoUrls` 在当前样本最多 3 个（169128 有 3 个 dplayer），`videoUrlsOf()` 限制 4 个足够；代码注释「1–2 段」可更新为「1–N，实测到 3」但非功能问题。
  - 广告图 `video_player_ads` 属于播放器内置广告数据，应用忽略即可。

---

## 6. 当前应用适配度逐文件评估

| 文件 | 本次实测结论 | 是否需改 |
| --- | --- | --- |
| `service/ParserConfig.ets` | v5 已含 `z-bg-loader-url`、`z-image-loader-url`、`content_end` 等规则；`checkRoutes` 限额仍在 | **改 routes**（homeway/suffixes）并升版本；模板规则不用改 |
| `parser.json` | 与 `ParserConfig` 默认规则 v5 对齐；routes 仍是旧域名 | **同步改 routes/version/updatedAt** |
| `service/SiteService.ets` | 已移除 `blockquote.article-address`、优先读 `article-tags` 且保留旧兜底、优先 `z-image-loader-url`；视频读取 `data-config`；实测与 35 个样本匹配 | 核心解析不用改；可选补 `parent` 回复/顶层评论截断 |
| `service/FeedService.ets` | 列表仍按 `article` + meta 链接；广告跳过；无标题但有封面保留；分页按 next/link 样式 | 不用改；不要改用 `/?s=` |
| `service/CommentService.ets` | `/comment/{id}.json` 返回的字符串 coid/parent 已兼容；表单 `author,text` 仍与 `POST /archives/{id}/comment` 匹配 | 不用改；`parent` 回复为可选增强 |
| `service/ImageLoader.ets` | `pic.utukdp.cn` 注释/密钥已正确；正文与封面返回二进制密文 | 不用改 |
| `net/HttpClient.ets` | 已实现 `mdv` PoW、按 origin 缓存 Cookie、3xx 与 JS 网关跟随；`isChallenge` 能识别 1566/1608 字节挑战页 | **建议把 `challengeRetries` 上限从 2 提到 3–4**，并真机复测；其余不用改 |
| `service/DomainResolver.ets` | `HOME_WAY` 指向已超时的 `mpogxmco`；`likelyContent` 依赖旧 suffixes，导致 6 条官方线路全部退为 others | **改 HOME_WAY**；suffixes 更新后自动生效；可选 update DOMESTIC_LINE |
| `common/SiteConfig.ets` | `DOMESTIC_LINE=mrds114.com` 仍能跳转；`OVERSEAS_LINE=mrds.com` 超时；`IMAGE_KEY/IV` 未变 | 可选把 domestic 改 `mrds115.com`；kv 不改 |
| `player/*`、`service/VideoDownloadService.ets` 等 | HLS 仍为 AES-128 media playlist，域名变化不影响协议层 | 不用改（离线下载端到端本来另有已知限制） |
| 新增社区模块（不存在） | `/qgxy-api/webcollect` 可用，但当前无对应 Service/Page | 可选新增；非本次升级必须 |

---

## 7. 建议改动（按优先级）

### P0：更新线路种子（低风险、立即收益）

以下值仅对 2026-12-25 快照有效，必须保留 `DomainResolver` 的动态解析为主，静态值只作启动种子/兜底。

1. `parser.json` 与 `ParserConfig.DEFAULT_PARSER_RULES` 的 `routes`（注意上限：homeway ≤3、suffixes ≤5）：

```json
"routes": {
  "homeway": [
    "https://actual.drdvdthsg.cc/ybml.html",
    "https://1wtb9.ehgqjcwz.cc/ybml.html",
    "https://www.mrds66.com/ybml.html"
  ],
  "canonical": [
    "https://www.mrds66.com",
    "https://mrds.com"
  ],
  "suffixes": [
    "drdvdthsg.cc",
    "zjhoezdfj.cc",
    "ehgqjcwz.cc",
    "mvcoqqar.cc",
    "baabfkmxe.cc"
  ]
}
```

同时把 `version` 从 5 升到 6、`updatedAt` 改为 `2026-12-25`（`ParserConfig.DEFAULT_PARSER_RULES` 同样）。

2. `DomainResolver.ets`：

```ts
private static readonly HOME_WAY: string = 'https://actual.drdvdthsg.cc/ybml.html';
```

`likelyContent()` 不用改代码，它会读取更新后的 `ParserConfig.routes().suffixes`。

3. `SiteConfig.ets`（可选但建议）：把 `DOMESTIC_LINE` 改为发布页当前标注的 `https://mrds115.com`；`OVERSEAS_LINE` 维持 `https://mrds.com`。注意 `DEFAULT_BASE` 是 `DOMESTIC_LINE` 的别名，`Store` 从它读取默认值。

4. 不建议做的事：

   - 不要把随机子域（`and/bend/cake/bite/...` 或 `actual`）写死成唯一 base；它们可能被重定向或轮换。
   - 不要把 `mrdsc2.com` 等「加载中」小页当内容页；它们只是 JS 跳转网关。
   - 不要把 `zsumfajol.cc`、`patnfapdl.cc` 或 `mrds1.app` 当内容 API 域名。

### P1：反爬重试与请求节奏

`HttpClient.solveChallenge()` 已能正确处理本次观测到的 PoW（`var c="..."`、`slice(0,3)==="000"`、`document.cookie="mdv="+n`）。需要关注：

1. `fetchInternal()` 中 `challengeRetries >= 2` 的限制。本次用相同逻辑的 Python 求解器观测到：
   - `/search/吃瓜/2/`：1 次挑战后 200；
   - `/action/api/search`：1 次挑战后 200；
   - `/feed/`、`/feed/rss/`、`/feed/atom/`、`/feed/archives/208557/`：1–3 次挑战后才 200（其中 feed article 记录到连续 3 个 403 再 200）；
   - `/qgxy/wtfk.html`：1 次；
   - 批量 84 个详情并发 4 时 56 个返回 403，说明触发阈值低。
   
   建议将上限从 2 提升到 3（或 4），并设置总时限/退避，避免无限循环；同时按 origin 保存 Cookie 的逻辑保持不变。

2. `fetchPageQuick()` 的 8000 ms 总预算在需要多轮 PoW 时可能耗尽（ARKTS 每次 SHA-256 同步新建实例比桌面 Python 慢）；对线路探测可保留短预算，但首页/列表/详情这类主请求应使用足够预算并允许最多 3 次挑战。

3. 抓取/刷新应保持低并发（现有列表串行即可）；不要在应用内做多线程批量预取，否则易被 403 挑战限流。

4. 认证/反爬协议属于站点前端公开逻辑，本报告只说明其兼容要求；真机仍需实测 `MrdsHarmony/1.2` UA 下的挑战次数。

### P2：可选的新能力

1. **标签页接入**：sitemap 显示 6,712 个标签；`/tag/{tag}/` 与列表同构，应用可以在详情标签上增加跳转 `TagPage`（需 URL 编码，复用 `FeedService.parseList` 只需路径构造）。这是最低成本的内容扩展。
2. **求瓜心愿墙只读模块**：
   - 新增 `CommunityService`：`POST {base}/qgxy-api/webcollect?do=wishes`（`{"page":n,"sort":"new"|"hot"}`）、`do=wishPublic`（`{"wish_id":id}`）、`do=comments`、`do=channels`、`do=feedbackTypes`；
   - 列表每页取 10 条（接口原始 `page_size=10`），图像 `/xiao/` 密文交给 `ImageLoader`；
   - 只做匿名只读；写入（like/submission/wish/feedback/comment）需要站点账户 token，且带幂等 `request_id`，当前项目无账户体系，建议不做。
3. **评论增强**：页面已支持楼中楼回复（`parent` 字段）与属性标记（神评/置顶/官方/系统）；现有应用已解析 `children`，可补：
   - `CommentService.post(id, author, text, parent?)`；`HttpClient.postCommentForm` 增加可选 `parent` 字段；
   - 列表每页 50 的前端分页/折叠逻辑在原生端可按需实现。
4. **不宜接入**：IM `/api/im/*`、AI/账户 `/api/ainew/*`、广告 `/api/adreco/*`、统计埋点、Apple mobileconfig、下载落地页 `/Landing/index`、`/index/stat`。这些或需账号/加密 SDK，或偏营销/安装，与 HarmonyOS 原生阅读器不匹配。
5. **可选监控**：`/aw-fo/api/config` 作为可用性旁路信号（当前 targets 不可解析，不应当成线路）。

---

## 8. 验证清单（改动前后）

### 8.1 线上只读验收

```powershell
$py = 'C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
$env:PYTHONIOENCODING = 'utf-8'
$base = 'https://actual.drdvdthsg.cc'

# 1) 入口与列表
& $py tmp\audit_lib.py "$base/" "$base/page/2/" "$base/page/2199/" "$base/category/mrds/" "$base/tag/%E5%90%83%E7%93%9C/"

# 2) 详情/评论/视频
& $py tmp\audit_lib.py "$base/archives/208557/" "$base/archives/169128/" "$base/archives/207973/" "$base/archives/208062/"
& $py tmp\audit_lib.py "$base/comment/208557.json" "$base/comment/208557.json"

# 3) 需 PoW 的路由（使用 tmp\pow_fetch.py 或原生客户端真机测试）
& $py tmp\pow_fetch.py "$base/action/api/search?s=%E5%90%83%E7%93%9C" "$base/search/%E5%90%83%E7%93%9C/2/"
```

验收：

- 首页/频道/标签/搜索样例返回 200 且解析条目数 > 0；
- 详情页 `articleBody`、`content_end`、`article-tags`、`z-image-loader-url`、`dplayer data-config` 全部命中；
- `/comment/{id}.json` 返回数组，非空样本 `coid` 可为字符串；
- HLS `data-config` 中 `video.url` 主机为当前视频域且 `m3u8` 可取；
- 图片经 `ImageLoader` 仍能解密显示，无需改 key/iv；
- 挑战路由最终能 200，不出现误把 `Loading` 挑战 HTML 当内容页（`DomainResolver.isContent` 已因长度/结构过滤）。

### 8.2 仓库测试与构建

```powershell
npm test
npm run check
cd MrdsApp
devecocli check arkts
```

关注：

- `tests/parser_rules.test.mjs`：`parser.json` 正则可编译、版本/时间格式、`routes` 数量/合法性。
- `tests/source_contracts.test.mjs` / `tests/parse.test.mjs`：确认改 `ParserConfig` 默认 rules 后仍与 `parser.json` 对齐，旧 `class="keywords"` fixture 不回归。
- 真机：Wi-Fi/移动网络各测一次冷启动、线路同步（`立即同步`）、首页→分页→详情→评论加载/提交、视频起播；观察日志 `[HttpChallenge] solved` 与 `route resolved -> ...`。

---

## 9. 风险、限制与开放问题

1. **时效性**：域名是轮换资产。`drdvdthsg.cc` / `zjhoezdfj.cc` 在 12-25 晚可用，可能随时更换；P0 值是本次快照，不应视为永久配置。应确保 `DomainResolver` 动态解析始终优先于静态种子。
2. **反爬不是单一机制**：部分路由（`/feed/*`、`/action/api/search`、`/search-empty`、`/archives`、`/qgxy/wtfk.html` 等）更容易触发连续 PoW；高并发会大面积 403。原生端要能区分「真 403」与「挑战页」，并限制重试次数。
3. **canonical 不可达**：当前环境直连 `www.mrds66.com`/`mrds.com` 超时；页面仍声明它们为 canonical/feeds 的 base。不要把 canonical 当作线路种子；若必须在 canonical 域访问 sitemap 子文件，需先确认网络可达，或将路径落到当前 active 内容域。
4. **评论体量**：热门页评论 JSON 可 635 KB、2482 条顶层，接口无分页；在 ArkTS 主线程解析/渲染需截断或分页，不应认为接口会减小。
5. **社区接口的账号边界**：匿名可读 `wishes/comments/wishPublic/channels/feedbackTypes`，但 `wishDetail` 与 `uploadConfig` 即使对象公开也返回 `status:-1`；网页把整个社区页置于登录 gate，原生只读接入需自行绕过该 UI gate（API 本身仍按匿名公开返回）。写入类未测试，且涉及 `__token__`、幂等键、上传签名，不建议本次实现。
6. **第三方 SDK**：IM 的 `data` 密文、AI 账户/广告接口未完整解密/调用；本报告只确认响应形态和路径，不保证其长期公开或可匿名使用，也不建议依赖。
7. **工具差异**：`tools/scrapling/compare_client.mjs` 的详情统计仍只数 `data-xkrkllgl`，本轮对新页面会显示 `images=0`，这是对照工具自身滞后；当前生产 `SiteService.ets` 已优先 `z-image-loader-url`。后续若使用该脚本做回归，应先更新其媒体统计口径。
8. **审计脚本依赖**：Scrapling 安装到 DSH 运行时 Python，不在仓库依赖；`tmp/` 下快照与缓存未提交且包含成人原文，仅用于本地复核，切勿外传或提交到公开仓库。

---

## 附录 A：20 个频道与末页（2026-12-25）

| slug | 名称 | 末页 | 每页内容卡 |
| --- | --- | ---: | ---: |
| `mrds` | 每日大赛 | 2165 | 30（首 30 + 4 广告） |
| `ztds` | 主题大赛 | 22 | 30 |
| `rstt` | 热搜吃瓜 | 125 | 30 |
| `xazd` | 校园学生 | 60 | 30 |
| `blyp` | 必撸大赛 | 894 | 30 |
| `fctg` | 反差泄密 | 206 | 30 |
| `mhds` | 网红黑料 | 161 | 30 |
| `lqdp` | 猎奇重口 | 168 | 30 |
| `jdsj` | AV看片 | 69 | 30 |
| `mxwh` | 明星大赛 | 54 | 30 |
| `smdh` | 动漫之家 | 102 | 30 |
| `dypd` | 影视国漫 | 23 | 30 |
| `mtds` | COS写真 | 65 | 30 |
| `ysds` | 声控ASMR | 77 | 30 |
| `czds` | 寸止挑战 | 37 | 30 |
| `hjds` | 混剪PMV | 72 | 30 |
| `tgds` | 原创投稿 | 33 | 30 |
| `omjp` | 欧美精品 | 90 | 30 |
| `qwcs` | 全网参赛 | 9 | 30 |
| `aijc` | AI剧场 | 56 | 30 |

> 末页数字来自各频道首页分页条；`/category/mrds/` 首页 34 个 article = 4 广告 + 30 内容。

## 附录 B：35 个详情样本完整性

- ID 范围：1091–208560（按 sitemap 最早至最新分层抽样）。
- 35/35 有 `itemprop="articleBody"`；35/35 有 `id="content_end"`；35/35 有评论 `<form id="comment-form">` 与 `data-api="/comment/{id}.json"` 挂载脚本；34/35 有 `id="article-tags"` 标签（1091 无标签，解析结果为空但页面不报错）。
- 媒体形态：单视频 29 页；双视频 2 页（165656、176474）；三视频 1 页（169128）；纯图集 2 页（162934：41 图；207973：49 图）；无媒体公告 1 页（208062）。
- 正文图片：合计 345 个 `<img>`/槽位全部带 `z-image-loader-url`；`data-xkrkllgl` 计数 0；列表页卡片全部 `z-bg-loader-url`。
- 视频 JSON：字段集合稳定，`video.url` 与 `video_h265.url` 均存在；广告位不影响解析。
- 批量抓取记录：84 个详情 URL 并发 4，一次性返回 403 挑战 56 个、200 28 个；加上此前单独/低并发成功的 7 个，共得到 35 个完整成功样本（其中包含边界公告页）。这说明**模板兼容性良好，但反爬对并发敏感**；不是 84 个中 56 个页面失效。

## 附录 C：本次实测接口速查（复制用）

```text
# 内容 HTML（当前实际 host 示例；可替换为其他官方内容域）
GET  https://actual.drdvdthsg.cc/
GET  https://actual.drdvdthsg.cc/page/{n}/
GET  https://actual.drdvdthsg.cc/category/{slug}/
GET  https://actual.drdvdthsg.cc/category/{slug}/{n}/
GET  https://actual.drdvdthsg.cc/search/{urlencoded_kw}/
GET  https://actual.drdvdthsg.cc/search/{urlencoded_kw}/{n}/
GET  https://actual.drdvdthsg.cc/tag/{urlencoded_tag}/
GET  https://actual.drdvdthsg.cc/archives/{id}/
GET  https://actual.drdvdthsg.cc/ybml.html
GET  https://actual.drdvdthsg.cc/archives.html

# JSON / 数据（匿名只读）
GET  https://actual.drdvdthsg.cc/comment/{id}.json
GET  https://actual.drdvdthsg.cc/action/api/search?s={kw}       # PoW；仅 total
POST https://actual.drdvdthsg.cc/qgxy-api/webcollect?do=channels
POST https://actual.drdvdthsg.cc/qgxy-api/webcollect?do=feedbackTypes
POST https://actual.drdvdthsg.cc/qgxy-api/webcollect?do=wishes        {"page":1,"sort":"new|hot"}
POST https://actual.drdvdthsg.cc/qgxy-api/webcollect?do=wishes        {"page":2,"sort":"hot"}
POST https://actual.drdvdthsg.cc/qgxy-api/webcollect?do=wishPublic    {"wish_id":1256}
POST https://actual.drdvdthsg.cc/qgxy-api/webcollect?do=comments      {"wish_id":1256}
POST https://actual.drdvdthsg.cc/qgxy-api/webcollect?do=wishDetail    {"wish_id":...}  # 需登录
POST https://actual.drdvdthsg.cc/qgxy-api/webcollect?do=uploadConfig  {}               # 需登录

# 评论提交（已验证表单/脚本，未实际写入）
POST https://actual.drdvdthsg.cc/archives/{id}/comment
     application/x-www-form-urlencoded: author=...&text=...[&parent={coid}]

# 静态/发现
GET  https://actual.drdvdthsg.cc/robots.txt
GET  https://actual.drdvdthsg.cc/sitemap.xml
GET  https://actual.drdvdthsg.cc/sitemap/sitemap-{home|category|archives-1..14|tags-1..2}.xml
GET  https://actual.drdvdthsg.cc/feed/            # 以及 /feed/rss/、/feed/atom/ 和嵌套路由
GET  https://actual.drdvdthsg.cc/aw-fo/api/config

# 媒体（从 HTML 动态读取，不写死）
GET  {z-bg-loader-url}                                      # 列表封面，AES 密文
GET  {z-image-loader-url}                                   # 正文图片，AES 密文
GET  {dplayer data-config -> video.url}                     # HLS media playlist，AES-128 分片

# 入口/线路（实测）
GET  https://1wtb9.ehgqjcwz.cc/ybml.html     # 301 -> actual.drdvdthsg.cc/ybml.html
GET  https://mrds115.com/                     # JS 跳转页 -> www.patnfapdl.cc
GET  https://www.patnfapdl.cc/                # 6 条内容线路

# 仅为清点，不接入原生客户端
GET  https://api1.icgmqznh.xyz/api.php/api/im/webconfig                 # 加密信封
POST https://api1.icgmqznh.xyz/api.php/api/im/announcements             # 加密信封
POST https://api1.icgmqznh.xyz/api.php/api/im/ads                       # 加密信封
GET  https://api2.jpfviwgkz.cc/api.php/api/adreco/config                 # 加密信封
GET  https://2bd.qxghlepc.cc/Landing/index                               # 下载落地页 JSON
```

## 附录 D：一句话结论

> 这轮升级没有推翻现有 HTML 阅读链路：解析规则在当前工作区 v5 已经适配，真正该先做的是把**已失效的 homeway/后缀/默认线路种子**改成当前 `drdvdthsg.cc`、`zjhoezdfj.cc` 体系，并把**PoW 重试上限**从 2 提到 3–4；新增的 `/qgxy-api/webcollect` 心愿墙只读接口可作为下一阶段功能扩展，IM/AI/统计/安装页接口全部不进入本次客户端适配。
