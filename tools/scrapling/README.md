# tools/scrapling —— 每日大赛站点结构化探针

基于 [Scrapling](https://github.com/D4Vinci/Scrapling) **静态 Fetcher**（curl_cffi 指纹）的站点抓取/解析工具，
用于验证客户端 `SiteService.ets` 的解析覆盖度、复现站点结构变化、给解析改进提供依据。

**只抓 HTML/JSON 文本**，不下载图片/视频，不落任何媒体文件。站点无 UA 门槛、无限速，
因此不需要 StealthyFetcher / Playwright（实测静态 Fetcher 全量可用）。

## 安装

项目 Python（不在 PATH，用绝对路径调用）：

```powershell
$py = 'C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
& $py -m pip install scrapling curl_cffi patchright browserforge
```

> Scrapling 0.5 的 `fetchers` 包在 import 期即依赖 `curl_cffi`、`patchright`（playwright 分支）、
> `browserforge`，缺任一个都会 `ModuleNotFoundError`。**不需要**执行 `scrapling install` 下载浏览器，
> 静态 Fetcher 不启动浏览器。

## 用法

```powershell
$py = 'C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
$S  = 'tools\scrapling\probe.py'

# 1) 列表页（首页 / 频道 / 任意分页）
& $py $S --url "https://best.ghvygkjn.cc/" --type list
& $py $S --url "https://best.ghvygkjn.cc/category/mrds/2/" --type list --json

# 2) 详情页（视频 / 图集 / 标签 / 正文块）
& $py $S --url "https://best.ghvygkjn.cc/archives/199930/" --type detail --json

# 3) 搜索（自动 URL 编码；含空结果判定）
& $py $S --type search --keyword "吃瓜" --json
& $py $S --type search --keyword "zzzzqqqqxxxx" --json   # → empty=true, 302 到 /search-empty/

# 4) 线路页：官方入口 → JS 跳转 → Base64 → lineAry/backupLine → 探测可用内容域
& $py $S --type route --json

# 5) 自动嗅探 + 存 HTML 快照
& $py $S --url "https://best.ghvygkjn.cc/" --type auto --save tools/scrapling/samples

# 6) 直连失败时走本机 Clash
& $py $S --type route --clash
& $py $S --url "https://best.ghvygkjn.cc/" --proxy http://127.0.0.1:7890
```

### 参数

| 参数 | 说明 |
| --- | --- |
| `--url` | 目标 URL；`--type route` 时可省略 |
| `--type` | `auto`（默认）/ `list` / `detail` / `search` / `route` |
| `--keyword` | `--type search` 的关键词，自动 `quote()` |
| `--site` | 内容域 origin，默认 `https://best.ghvygkjn.cc` |
| `--page` | 列表分页，>1 时拼 `/page/N/` |
| `--json` | 只输出 JSON（默认输出人类可读摘要） |
| `--save DIR` | 存原始 HTML 到目录（仅文本） |
| `--timeout` / `--retries` | 默认 30s / 2 次 |
| `--ua` | 覆盖 User-Agent |
| `--no-stealth` | 关闭 scrapling 指纹化请求头 |
| `--proxy` / `--clash` | 显式代理 / 本机 Clash `127.0.0.1:7890`（也会读 `HTTPS_PROXY`） |

### 输出字段（摘要）

- `list` / `search`：`counts{cards,ads,items,dropped}`、`pagination{next,prev,active,last_page}`、
  `items[]{id,url,path,title,cover,cover_raw,author,author_meta,date_text,date_iso,date_modified,categories,category_list,badge,mask_class}`、
  `dropped[]{id,reason}`（客户端会静默丢弃的卡片）
- `detail`：`title,author,date_iso,duration,duration_seconds,section,canonical,og_image,tags,videos[],images[],blocks[],paragraphs,noise_paragraphs,ads{...},has_content_tabs`
  - `videos[]{video_id,video_title,type_name,tag_key,tag_name,url,host,hls,config_keys,h265,ads_in_config,auth_key_exp}`
- `route`：`lineAry_suffix,backupLine_suffix,word_count,candidates_main,candidates_backup,steps[],probe[],bases[]`
- 任何模式都带 `fetch{requested,final_url,status,bytes,redirects,elapsed_s,proxy,calls,errors}`

## 客户端对照脚本

`compare_client.mjs` 用**客户端等价逻辑**（逐字复制自 `SiteService.ets` + `tests/parse.test.mjs`）
解析同一份 HTML 快照，用于比对「站点字段 / 客户端解析 / 测试断言」：

```powershell
node tools\scrapling\compare_client.mjs list   tools\scrapling\samples\home.html
node tools\scrapling\compare_client.mjs detail tools\scrapling\samples\detail_199930.html
node tools\scrapling\compare_client.mjs route  tools\scrapling\samples\route_lines.html
```

## samples/ 快照（2026-11-03 抓取）

| 文件 | 说明 |
| --- | --- |
| `home.html` | 首页第 1 页（30 卡片 + 13 广告 article） |
| `category_mrds.html` / `category_mrds_p2.html` | 频道 `/category/mrds/` 第 1、2 页 |
| `search_chiigua.html` | `/search/吃瓜/`（30 卡片，96 页） |
| `search_empty.html` | 空搜索重定向后的 `/search-empty/` |
| `detail_199930.html` | 详情页（2 个 dplayer / 11 图 / 标签 / 官方公告 tabs） |
| `route_lines.html` / `route_lines_decoded.html` | 3 条线路中转页原文 + Base64 解码结果 |
| `gateway_mrdsv4.html` | 官方入口 JS 跳转页（301 字节） |
| `categories.json` | 20 个频道的 slug → 名称 / 页数实测 |
| `detail_sample_matrix.json` | 8 篇详情的视频数/图集数/时长/作者矩阵 |
| `detail_body_stats.json` | 正文切片的图片/段落/噪声统计 |

> 快照含站点原文（含成人向文案），仅作本地解析回归用，不要外传或提交到公开仓库。

## 备注

- 站点当前内容域：`best.ghvygkjn.cc`，备用 `actual/adviser.ghvygkjn.cc`、`bear.uufzubkdt.cc`；
  `mrdsv4.com` / `mrdsv5.com` 是 301 字节的 JS 跳转页（不是 302），`mrds.com` / `www.mrds66.com` 直接出内容。
- 抓取 8 次连发、`python-requests` UA 均返回 200 全量内容 → 无频率限制、无 UA 门槛、无 Cloudflare。
- 详见 `docs/review/site-crawl.md`。
