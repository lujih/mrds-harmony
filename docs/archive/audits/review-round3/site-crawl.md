# 第三轮站点 / HLS 核验（离线视频可行性）

- 抓取时间：2026-11-10 22:29–23:30 (+08:00)
- 工具：Scrapling 0.5.1 静态 `Fetcher`（curl_cffi 0.17.0），`curl` 做 HEAD/Range/并发测量
- 目标：`MrdsApp` 1.6.9+ 的「离线视频」需求，先确认 **线路是否仍然可用**、**HLS 能否被客户端完整解析并落盘解密**、**AVPlayer 能否本地播放**
- 快照：`tools/scrapling/samples-round3/`（HTML / m3u8 / key / 1 段密文 + 解密产物；目录内 `.gitignore=*`）
- 流量边界：本轮共下载 **2 个分片（2.30 MB + 2.85 MB）+ 2 个 key（16 B×2）+ 一次 16 B Range**，合计 ≈ **5.2 MB**，未下载任何完整视频

---

## 0. TL;DR（7 条，直接决定离线视频能不能做）

1. **线路又轮换了一代**：`rlhfmqrw.cc` → **`fhnyrdkb.cc`**（当前）。这次连**通配标签也随机化了**：`m4r7j.fhnyrdkb.cc`、`h4btz3.fhnyrdkb.cc`，同时也存在语义词 `because/basis/advice.fhnyrdkb.cc`。旧后缀 `rlhfmqrw/mqsoytse/ghvygkjn` 全部 301 到新后缀，所以 `parser.json` 现有 suffixes **能通但每代多一跳**，建议更新。
2. **网关跳转目标也换了**：`mrdsy9.com` / `mrdsv5.com` / `mrdsv6.com` 现在都是 200 + ~301 B JS 页 → **`https://www.ojfoznub.cc/`**（不再是 `raqsayjio.cc`）。**新变化：跳转 href 保留了原 path**（`https://www.ojfoznub.cc/archives/201049/`），上一轮是丢 path 的，这正好修掉了客户端 `gatewayTarget()` 白跑一跳的问题。
3. **canonical 稳定**：`www.mrds66.com`（Cloudflare）与 `mrds.com`（CloudFront）都 200 直出内容，详情 `canonical` 仍指向 `www.mrds66.com`。**「回家的路」仍可用**：`anxiety.ulnvathjr.cc/ybml.html` → 301 → **固定** `h4btz3.fhnyrdkb.cc/ybml.html`（连续 3 次跳转目标一致），页面里新增了 **`mrdsv6.com`**（网关型），官方域名集合变为 `www.mrds66.com / mrds.com / mrdsy9.com / mrdsv6.com`。
4. **HLS 结构比预想简单**：15 个 playlist 全部是**单码率 media playlist**（`#EXT-X-STREAM-INF` 命中 0），所以**没有清晰度可选**；统一 `#EXT-X-KEY:METHOD=AES-128`，**IV 100% 显式给出**（15/15），`#EXT-X-TARGETDURATION:5`，分片时长基本 5.0 s，`#EXT-X-ENDLIST` 存在（VOD）。
5. **分片/密钥链路可离线化**：key 与分片在**同一个 CDN 域名**（`tx.doudou520.online` / `ts.zhixunkeji.xyz` / `mts.hhjd.mobi` 三选一，按视频固定；playlist 在 `hls.ohjzmm.cn`）。实测 key 16 B、分片 2.30 MB，AES-128-CBC 解密后**首字节 `0x47`，且 0/188/376 三个位置都是 `0x47`**（标准 188 B TS 包）；第二家 CDN 用 16 B Range 验证同样得到 `0x47`。**分片支持 Range（206）**，8 并发 1 KB Range 请求 0.17 s 完成，无频控。
6. **`auth_key` 是两级**：页面里的 **playlist URL** 用页面渲染时签发的 token（实测 1276 s 仍 200，上一轮 2112 s 仍 200）；**playlist 内部的分片/key token 在每次请求 m3u8 时重新签发**（同一 URL 两次请求，内部 token 从 age=390 s 变成 age=58 s）；存储的分片 token 轮询到 **551 s 仍 200/206 未过期**。→ 离线下载过程中只要**定期重取 m3u8**就能持续刷新分片 token，不必重开详情页；详情页 HTML 被 CDN 缓存（`Age` 最高 1 663 s）才是真正的刷新瓶颈。
7. **存储是真问题**：实测按视频 33 MB（64 s）/ 175 MB（581 s）/ 505 MB（1201 s）/ **868 MB（5440 s）**，码率 1.3–4.3 Mbps。最长那个 90 分钟视频 **1089 个分片**。AVPlayer 侧：官方文档明确支持本地 `fd://` + `m3u8`（`setMimeType(APPLICATION_M3U8)`）、支持 `mpeg-ts` 解码、且**播放本地资源时独占 fd**；`AVMimeTypes` 里没有 TS 的 MIME，本地 `.ts` 走扩展名/内容嗅探，**必须真机验证**（§6.5）。

---

## 1. 环境与方法

| 项 | 值 |
| --- | --- |
| Python | `C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`（3.12） |
| 依赖 | `scrapling 0.5.1` / `curl_cffi 0.17.0` / `patchright 1.64.4` / `browserforge 1.2.4` / `pycryptodome`，装在 **`tmp/mrds-pylibs`** 并用 `PYTHONPATH` 引入（运行时自带 site-packages 会被回收，见第二轮报告） |
| 网络 | 直连（DNS 落到 `198.18.0.x`，本机 Clash TUN fake-ip）；**未使用** `HTTPS_PROXY` |
| 抓取范围 | 首页、8 个详情、15 个 m3u8、1 个 key×2、2 个分片、Range 探测若干 |
| 未做 | 未下载任何完整视频、未改 App 源码、未 `git commit` |

复现脚本（都在 `tmp/`，不入库）：`r3_route.py`、`r3_detail.py`、`r3_hls1.py`、`r3_hls2/3.py`、`r3_matrix.py`、`r3_token.py`、`r3_second.py`、`r3_parsercheck.py`。

---

## 2. 线路 / canonical / 后缀核验

### 2.1 入口链实测（不跟随重定向）

| URL | 状态 | 字节 | Location / 结果 |
| --- | --- | --- | --- |
| `https://anxiety.ulnvathjr.cc/ybml.html` | **301** | 0 | `https://h4btz3.fhnyrdkb.cc/ybml.html`（连续 3 次一致） |
| `https://h4btz3.fhnyrdkb.cc/ybml.html` | 200 | 127 356 | 「回家的路」，`canonical → https://www.mrds66.com/ybml.html` |
| `https://www.mrds66.com/ybml.html` | 200 | 126 888 | 同一份内容（无跳转，**推荐作为第二 homeway**） |
| `https://www.mrds66.com/` | 200 | 252 602 | 43 `<article>`、30 卡片、`canonical → www.mrds66.com` |
| `https://mrds.com/` | 200 | 252 601 | 同上（CloudFront） |
| `https://actual.rlhfmqrw.cc/` | **301** | 0 | `https://m4r7j.fhnyrdkb.cc/` |
| `https://adviser.rlhfmqrw.cc/` | **301** | 0 | `https://m4r7j.fhnyrdkb.cc/` |
| `https://bear.rlhfmqrw.cc/` | **301** | 0 | `https://m4r7j.fhnyrdkb.cc/` |
| `https://m4r7j.fhnyrdkb.cc/` | 200 | 252 601 | 内容首页，`canonical → www.mrds66.com` |
| `https://mrdsy9.com/` | 200 | 301 | JS 页 → `https://www.ojfoznub.cc/` |
| `https://mrdsv5.com/` | 200 | 301 | 同上 |
| `https://mrdsv6.com/` | 200 | 301 | 同上（**新出现的官方域名**） |
| `https://mrdsv6.com/archives/201049/` | 200 | 321 | JS 页 → `https://www.ojfoznub.cc/archives/201049/`（**保留 path**） |
| `https://www.ojfoznub.cc/` | 200 | 10 855 | 官方导航页（`mrdsk.com`、`bone/beyond.fhnyrdkb.cc`、`mrds1.app`） |

### 2.2 后缀轮换时间线（累计三代）

| 时间 | 后缀 | 证据 |
| --- | --- | --- |
| 11-03 ~ 11-05（R1） | `ghvygkjn.cc`、`uufzubkdt.cc` | R1 快照 `best.ghvygkjn.cc` |
| 11-08（R2） | `mqsoytse.cc` → `rlhfmqrw.cc` | R2 `capture: actual.mqsoytse.cc 301 → actual.rlhfmqrw.cc` |
| 11-10（本轮） | **`fhnyrdkb.cc`** | `actual/adviser/bear.rlhfmqrw.cc` 全部 301 → `m4r7j.fhnyrdkb.cc` |

**新特征（对客户端有直接影响）**：

- 通配标签从语义词（`actual/adviser/bear`）变成**随机串**（`m4r7j`、`h4btz3`），同时又保留了一批语义词（`because/basis/advice/bone/beyond`）。
  → 「单词 × 后缀」猜域的命中率会下降：`SiteConfig.DOMAIN_WORDS` 的 12 个词里，只有极少数能命中当前标签；但**旧后缀 301 仍然兜底**（`actual.<旧后缀>` 一定会解到内容）。
- 301 链变长：`ghvygkjn → mqsoytse → rlhfmqrw → fhnyrdkb`，4 代已 3 跳；`HttpClient.fetchInternal` 上限 6 跳，仍有余量但**每代都吃一跳**。

### 2.3 「回家的路」页面里的官方域名（新集合）

`https://www.mrds66.com/ybml.html` 内链统计（去重后）：

```
www.mrds66.com   85  ← canonical/站点自身
mrds.com          4
mrdsv6.com        4  ← 新增
mrdsy9.com        1
```

→ R2 的 `mrdsy9 / mrdsv5 / www.mrds66 / mrds.com` 已变为 **`mrdsy9 / mrdsv6 / www.mrds66 / mrds.com`**（`mrdsv5` 从页面消失，但仍在线）。其中 `mrdsy9`、`mrdsv6` 是**网关**（200 + JS 跳转），`www.mrds66`、`mrds.com` 是**内容站**。

### 2.4 `parser.json` 的 `routes` 现状 vs 实测

| 字段 | 现值 | 实测可用性 | 结论 |
| --- | --- | --- | --- |
| `routes.homeway` | `["https://anxiety.ulnvathjr.cc/ybml.html"]` | ✅ 301 → `h4btz3.fhnyrdkb.cc/ybml.html`（稳定） | 可用；建议补 `https://www.mrds66.com/ybml.html`（无跳转） |
| `routes.canonical` | `["https://www.mrds66.com","https://mrds.com"]` | ✅ 两个都 200 直出 | 无需改 |
| `routes.suffixes` | `["rlhfmqrw.cc","mqsoytse.cc","ghvygkjn.cc"]` | ⚠️ 全部 301 到 `fhnyrdkb.cc`，能通但多一跳 | **建议改为 `fhnyrdkb.cc` 优先**（最多 5 个，元素长度 4–40，见 `ParserConfig.checkRoutes`） |

`DomainResolver` 已改为从 `ParserConfig.routes()` 取 `suffixes/canonical/homeway`（`DomainResolver.ets:92,144,200`），所以**这次不需要发版**，改仓库根 `parser.json` 即可生效。

---

## 3. 页面解析核验（用当前 `parser.json` v2 规则原样跑）

抓 `https://m4r7j.fhnyrdkb.cc/`（252 601 字符 / 265 823 B）：

| 指标 | 结果 |
| --- | --- |
| `<article>` / 卡片 / 广告 | 43 / **30** / **13** |
| `title` 命中 | **27/30**（3 张锁定卡仍无 h2） |
| `cover` 命中 | **30/30** |
| `infoBlock` / `author` / `dateMeta` / `dateText` | 27 / 27 / 27 / 27（同上 3 张空 info） |
| `badge` 命中 | **18/30**（R2 是 16，站点多了 2 个 badge） |
| 频道/搜索/分页 | 未逐页复测；首页 `page-navigator` 正常，`/page/2/` 可用（R2 结论沿用） |

详情 `https://m4r7j.fhnyrdkb.cc/archives/201049/`（178 173 字符 / 192 630 B）：

| 指标 | 结果 |
| --- | --- |
| 标题 / canonical | h1 ✅ / `https://www.mrds66.com/archives/201049/` ✅ |
| `data-config` | **3 个 dplayer**（多视频） |
| `detail.videoUrl` 命中 | 3 条 m3u8（正则还额外匹配到 `video_h265` 内的 3 条，共 6 处字符串） |
| `data-xkrkllgl` | **28 张图** |
| `articleBody` / `<div class="tags"` | ✅ / ✅ |

**结论**：当前 `parser.json` v2 对首页/详情**依然 100% 结构可用**，列表侧唯一"缺口"仍是 3 张锁定卡（无标题、info 为空），详情侧唯一需要新能力的是 **m3u8 内部结构解析**（§5）。

---

## 4. HLS 结构实测（15 个 playlist 矩阵）

数据源：`samples-round3/hls_matrix.json`（8 个详情、15 个视频）

| 详情 | 视频数 | 分片数 | 时长 | playlist 大小 | 分片 CDN | key 主机 | IV |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 201049 | 3 | 13 / 59 / 235 | 63.7s / 291.0s / 1178.9s | 2.6 / 10.7 / 40.4 KB | `tx.doudou520.online` ×2、`mts.hhjd.mobi` | 同分片域 | 显式 |
| 200843 | 1 | 15 | 74.0s | 2.9 KB | `ts.zhixunkeji.xyz` | 同 | 显式 |
| 201135 | 2 | 35 / 13 | 171.2s / 65.4s | — | `ts.zhixunkeji.xyz`、`mts.hhjd.mobi` | 同 | 显式 |
| 200781 | 3 | 116 / 39 / 63 | 581.3s / 193.7s / 311.3s | — | `mts.hhjd.mobi`、`tx.doudou520.online` | 同 | 显式 |
| 201069 | 3 | 36 / 16 / 68 | 175.8s / 76.7s / 340.0s | — | `ts.zhixunkeji.xyz` | 同 | 显式 |
| 201040 | 1 | 241 | 1201.2s | — | `ts.zhixunkeji.xyz` | 同 | 显式 |
| 200950 | 1 | 115 | 574.2s | — | `mts.hhjd.mobi` | 同 | 显式 |
| 200648 | 1 | **1089** | **5440.4s（90.7 min）** | — | `ts.zhixunkeji.xyz` | 同 | 显式 |

### 4.1 playlist 形态

- **全部是 media playlist，没有 master**：`#EXT-X-STREAM-INF` 命中 0 → **没有多码率可选**，一个视频只有一种清晰度（1.3–4.3 Mbps）。
- 头部：`#EXTM3U` / `#EXT-X-WJ-T:-0`（站点自有标签）/ `#EXT-X-VERSION:3` / `#EXT-X-MEDIA-SEQUENCE:0` / `#EXT-X-TARGETDURATION:5` / `#EXT-X-ENDLIST`。
- 分片：单个 `.ts`，**每段约 5.0 s**（`#EXTINF:5.000`），1089 段对应 5440 s，线性吻合。
- 加密：`#EXT-X-KEY:METHOD=AES-128,URI="https://<同一 CDN>/videos5/<md5>/crypt.key?auth_key=…",IV=0x<32 hex>`，**15/15 都有显式 IV**（不依赖媒体序号推导，离线合并时可直接按段解密）。
- 目录结构：`/videos5/<md5>/<md5>.m3u8`、`<md5><index>.ts`、`crypt.key` —— 三个文件同一 md5 前缀，便于本地映射。

示例（`samples-round3/playlist_master_or_media.m3u8`）：

```
#EXTM3U
#EXT-X-WJ-T:-0
#EXT-X-VERSION:3
#EXT-X-KEY:METHOD=AES-128,URI="https://tx.doudou520.online/videos5/92c238…/crypt.key?auth_key=…",IV=0xefc7393e06f92702157cf5cc301a66bc
#EXT-X-MEDIA-SEQUENCE:0
#EXT-X-TARGETDURATION:5
#EXTINF:5.000,
https://tx.doudou520.online/videos5/92c238…/92c238…0.ts?auth_key=…
…（13 段）
#EXT-X-ENDLIST
```

### 4.2 三个 CDN 域名（按视频固定，非轮询）

| 域名 | 角色 | 本轮出现 |
| --- | --- | --- |
| `hls.ohjzmm.cn` | **playlist 宿主**（页面里给的 m3u8 URL） | 全部 15 个 |
| `tx.doudou520.online` | 分片 + key | 201049、200781 |
| `ts.zhixunkeji.xyz` | 分片 + key | 200843、201135、201069、201040、200648 |
| `mts.hhjd.mobi` | 分片 + key | 201049、201135、200781、200950 |

→ **key 与分片永远同域**（15/15），所以离线下载只需记住「playlist 域 + 一组（分片域）」，不需要跨域拼 key。

### 4.3 `auth_key` 两级时效（关键）

| 层级 | 签发时机 | 实测 |
| --- | --- | --- |
| 页面里的 **playlist URL** | 详情页渲染时 | R2 实测 **2112 s 仍 200**；本轮 1276 s 仍 200 |
| playlist 内的 **分片/key token** | **每次请求 m3u8 时重新签发** | 同一 URL 连取两次：内部 token `age=390s` → `age=58s`（`Age: 162` → `42`）；存储的分片 token **轮询到 551 s 仍 200/206**（未捕获过期点） |
| 页面 HTML 本身 | 站点渲染 + CloudFront 缓存 | `Age` 实测最高 1 663 s（27 min）→ 是刷新链的真实瓶颈 |

**对离线下载的含义**：长视频（1089 段、90 min）下载过程中必然会跨过 token 有效期，**但只需重新 GET 同一个 m3u8 URL**（如果它还有效）就能拿到一批新的分片 token；若 playlist URL 也过期，则必须**重取详情页**（要用 `?_t=` 打掉 CDN 缓存）拿新的 m3u8 URL。

---

## 5. 分片 / 密钥下载与解密验证

只下 2 个分片 + 2 个 key，全部落在 `samples-round3/`：

| 项 | 结果 |
| --- | --- |
| key 请求 | **200**，`Content-Length: 16`，`Content-Type: binary/octet-stream` |
| 分片请求 | **200**，2 302 256 B（201049 第 12 段）/ 2 846 512 B（第 0 段），`binary/octet-stream` |
| Range | **206**，`-r 0-1023` 返回 1 024 B（0.083 s）→ 支持断点续传 |
| 解密 | `AES-128-CBC(key, IV=EXT-X-KEY 显式 IV)` |
| 解密结果（201049 #12） | 长度 2 302 256，`len % 188 = 8`（末尾 8 B 是 **PKCS#7 padding**），`dec[0]=0x47`、`dec[188]=0x47`、`dec[376]=0x47` → **标准 188 B MPEG-TS** |
| 第二家 CDN（200843，`ts.zhixunkeji.xyz`） | 取 16 B Range + 16 B key 解密 → `47401110 0042f025` → **`0x47` 同步字节** |
| 并发 | 8 个并行 1 KB Range 全部 206，总耗时 **0.17 s**；单段 2.85 MB 下载 0.37 s（≈7.7 MB/s），无 429/挑战 |

**结论**：离线所需的最小闭环（m3u8 → key → 分片 → AES 解密 → TS）**已在客户端之外完整跑通**；TS 是标准 188 字节包，**可以直接合并成一个 `.ts` 文件**（末尾 padding 需按 `len % 188` 截断，或保留也无害）。

---

## 6. 离线视频工程评估

### 6.1 体积（按实测码率换算）

| 样本 | 时长 | 分片 | 实测/估算大小 | 码率 |
| --- | --- | --- | --- | --- |
| 201049 v0 | 63.7 s | 13 | **33.3 MB**（平均段 2.68 MB，HEAD 实测） | ≈4.3 Mbps |
| 200781 v0 | 581 s | 116 | **175 MB** | ≈2.5 Mbps |
| 201040 | 1201 s | 241 | **505 MB** | ≈3.5 Mbps |
| 200648 | 5440 s | 1089 | **868 MB** | ≈1.3 Mbps |

→ 规划口径：**5 分钟 ≈ 100–160 MB，10 分钟 ≈ 200–320 MB，30 分钟 ≈ 600–900 MB**。必须做：可用空间预检（预留 1.5×）、Wi-Fi-only 开关、单视频上限（建议 300 MB 或 20 分钟）、批量队列总配额（如 2 GB）、一键清理与 LRU 淘汰。

### 6.2 并发与吞吐

- 实测单连接 ≈ 7.7 MB/s，8 并发无节流（0.17 s / 8 个 Range）。
- 建议 **4–6 并发**（每段 5 s，1089 段 ≈ 1–3 分钟下完 868 MB，取决于带宽）。
- 分片独立、命名唯一（`<md5><index>.ts`），**天然可乱序并发 + 断点续传**（Range 206 已确认）。
- 单个 key 只需下载 1 次（16 B），但要 **每段用同一 IV 解密**；分片序号决定播放顺序。

### 6.3 失败重试

| 失败类型 | 表现（实测） | 建议 |
| --- | --- | --- |
| token 过期 | 分片 403/400（R2 见 `400 Bad Request`） | 重取 m3u8 刷新 token（同 URL），再重试该段；不要重试同一条死链 |
| 单段 5xx / 超时 | hls 偶发 `HTTP/2 INTERNAL_ERROR`（R2 记录） | 退避 1/2/4 s，最多 3 次；仍失败标记视频为「部分下载」 |
| CDN 换域名 | 同一视频不会切 CDN（按视频固定） | 重取 playlist 后按新 host 拼 URL，不要缓存旧 host |
| 断点续传 | Range 206 | 记录每段已下载字节，`Range: bytes=N-` 续传；或整段重下（段小，简单） |

### 6.4 auth_key 刷新窗口（离线专用策略）

1. 下载开始时记录 `m3u8` URL 与其 `auth_key` 时间戳。
2. 每下载 N 段（建议 20 段 / 约 100 s）或收到首个 4xx 时：**重新 GET 同一个 m3u8 URL**；
3. 若 m3u8 也 4xx：**重取详情页**（`?_t=now`，绕过 CDN 缓存）→ 从 HTML 重新解析 m3u8 URL；
4. 距 playlist 签发超过 **25 分钟**就主动刷新（实测上限 ≥35 min，留 10 min 余量）；
5. 全部下载完成后**不要再依赖 auth_key**：本地播放必须走「已解密 TS / 本地 key」路径。

### 6.5 AVPlayer 本地播放可行性（官方文档核对，未写代码）

| 结论 | 官方文档依据 |
| --- | --- |
| AVPlayer 支持 `mpeg-ts` 解码 | 《Media Kit 简介》：AVPlayer 主要工作是将 mp4/mp3/mkv/**mpeg-ts** 等媒体资源转码播放 |
| 本地文件用 `fd://<fd>`，**播放期间 AVPlayer 独占该 fd** | 《使用AVPlayer设置播放URL(ArkTS)》「本地raw文件播放场景」情况一/情况二 + 说明「当使用AVPlayer播放本地资源时，AVPlayer会独占此fd」 |
| 沙箱里的 **m3u8** 用 `fd://<fd>?offset=0&size=0` + `mediaSource.setMimeType(AVMimeTypes.APPLICATION_M3U8)` | 同上「情况五：通过应用沙箱中的m3u8文件播放在线流媒体资源」 |
| `AVMimeTypes` 里**只有** `APPLICATION_M3U8`，没有 TS 的 MIME | 《Enums》`AVMimeTypes` 仅 `APPLICATION_M3U8 'application/m3u8'` |

因此离线播放有两条路线：

- **路线 A（首选，最省事）**：下载时解密 → 按序合并成**单个 `.ts`**（末尾按 `len % 188` 截断或保留 PKCS#7 尾）→ `fd://<fd>` 交给 AVPlayer。优点：不依赖本地 playlist 的 URI 解析规则；缺点：`fd://` 对 `.ts` 的容器嗅探需真机验证（`AVMimeTypes` 无 TS 常量）。
- **路线 B（备选）**：写本地 `index.m3u8`（去掉 `#EXT-X-KEY` 或改成本地 key）+ 本地分片 → `fd://` + `APPLICATION_M3U8`。官方文档只描述了「本地 m3u8 → 在线分片」，**本地相对/绝对 file URI 未文档化**，必须实测；缺点是 playlist 内 URI 规则一旦不被支持就整体失败。
- **不要保留远端 `EXT-X-KEY`**：离线时无法取 key，播放必然失败。

与现有 `OfflineService` 的关系：现在队列只处理图片（`queue.json`、单 worker、`file://` 映射），离线视频建议**新增 job type**（`image` / `video`）而不是复用同一 worker：视频任务需要「段级进度 + token 刷新 + 并发", 且单任务耗时长，串行会阻塞图片队列。

### 6.6 其它约束

- **没有多码率**：用户不能选画质，体积只能靠「下载/不下载」控制；若产品要省流量，只能在服务端转码（本项目做不到）。
- **多视频帖**：`201049`、`200781`、`201069` 都是 3 段视频 → 离线 UI 必须让用户选「哪一段」或全部。
- **单视频 90 分钟 868 MB**：必须给「仅在 Wi-Fi」「剩余空间不足时拒绝入队」「后台下载」三条策略，且 HarmonyOS 后台任务需要 `backgroundTaskManager` 长时任务（本轮未验证，属 App 侧实现）。

---

## 7. `parser.json` 建议

### 7.1 立即可下发（v3，无需发版）

改动只有 `routes`（`ParserConfig.checkRoutes` 限制：homeway ≤3、canonical ≤5、suffixes ≤5、每项 4–40 字符、homeway/canonical 必须 `https://`）：

```json
{
  "version": 3,
  "updatedAt": "2026-11-10",
  "routes": {
    "homeway": [
      "https://anxiety.ulnvathjr.cc/ybml.html",
      "https://www.mrds66.com/ybml.html"
    ],
    "canonical": ["https://www.mrds66.com", "https://mrds.com"],
    "suffixes": ["fhnyrdkb.cc", "rlhfmqrw.cc", "mqsoytse.cc"]
  }
}
```

> 完整 v3 文件（含 v2 的 list/detail/search 原样）见 `samples-round3/parser.proposed.v3.json`。
> 注意：`suffixes` 放最新在前，旧两个保留作 301 兜底；`ghvygkjn.cc` 已被 3 跳覆盖，可以淘汰。

### 7.2 是否需要新增 `video` 规则

现状：`ParserRules` 只有 `list/detail/search/routes` 四块（`ParserConfig.ets:37-44`），`parse()` 只校验这四块，**多出来的 `video` 字段会被原样保留但没人读**（`ParserConfig.get()` 返回的对象上访问 `.video` 在 ArkTS 侧类型上不存在）。

建议分两步：

1. **离线首版不发规则**：HLS 解析（`#EXT-X-KEY`、`#EXTINF`、分行取 URL）结构极其稳定（15/15 一致），把它**硬编码在新建的 `OfflineService`/`HlsDownloader` 里**，比走远程规则更快也更安全（规则一旦写错会让下载全废）。
2. 若确实要可远程调整，再扩 `ParserRules`：

```json
"video": {
  "key": "#EXT-X-KEY:METHOD=([A-Z0-9-]+),URI=\"([^\"]+)\"(?:,IV=0x([0-9a-fA-F]{32}))?",
  "targetDuration": "#EXT-X-TARGETDURATION:(\\d+)",
  "segment": "^[^#\\s].+$",
  "endlist": "#EXT-X-ENDLIST"
}
```

并同步修改 `ParserConfig`（接口 + `parse()` 校验 + 默认值），否则该字段无人消费。

### 7.3 `routes` 之外的线路建议

| 常量/逻辑 | 建议 |
| --- | --- |
| `SiteConfig.FALLBACK_SUFFIXES` | 与 `parser.json.routes.suffixes` 对齐：`['fhnyrdkb.cc','rlhfmqrw.cc','mqsoytse.cc']` |
| `SiteConfig.GATEWAYS` | 加入 `mrdsv6.com`（新），`mrdsv5` 仍可用；`mrdsv6` 的 JS 页**保留 path**，客户端 `gatewayTarget()` 现在能少丢一跳 |
| `HomeWay` 第二入口 | `https://www.mrds66.com/ybml.html`（无 301，最稳） |
| 单词表 | 通配标签已随机化，`actual/adviser/bear` 仍能通过 301 兜底；建议保留旧后缀 × 3 词（6 个种子）而不是盲目扩词 |

---

## 8. 快照清单（`tools/scrapling/samples-round3/`）

| 文件 | 说明 |
| --- | --- |
| `home_fhnyrdkb.html` | 当前内容首页（265 823 B / 252 601 字符，30 卡 + 13 广告） |
| `detail_201049.html`、`detail_200843.html` | 详情页（3 视频 / 1 视频） |
| `playlist_master_or_media.m3u8` | 201049 首个视频的完整 media playlist（AES-128 + 显式 IV + 13 段） |
| `crypt.key`、`crypt_zhixun.key` | 两个 16 B key |
| `segment_12.enc.ts` / `.dec.ts` | 2 302 256 B 密文 / 解密后 TS（0x47 校验通过） |
| `seg16.bin` | 第二家 CDN 的 16 B Range 样本（解密得 0x47） |
| `hls_matrix.json` | 8 详情 × 15 playlist 的结构矩阵（段数/时长/key/IV/CDN/缓存 Age） |
| `ybml_canonical.html` | `www.mrds66.com/ybml.html`（含 `mrdsv6.com` 新增域名） |
| `token_expiry.log` | token 过期轮询日志（观察到 551 s 仍有效后停止，未捕获过期点） |
| `parser.proposed.v3.json` | §7.1 的 v3 建议文件 |
| `.gitignore` | `*`（永不入库） |

复现：

```powershell
$py='C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
$env:PYTHONPATH='tmp\mrds-pylibs'
& $py tools\scrapling\probe.py --url https://m4r7j.fhnyrdkb.cc/ --type list --json
& $py tools\scrapling\probe.py --url https://m4r7j.fhnyrdkb.cc/archives/201049/ --type detail --json
# HLS：取 detail 的 data-config → video.url → 按 §4/§5 解析 + 解密
```

---

## 9. 风险与待验证

| # | 项 | 状态 | 影响 |
| --- | --- | --- | --- |
| 1 | AVPlayer 本地 `fd://` + 单个 `.ts` 是否可播 | **未验证（需真机）** | 决定离线用「合并 TS」还是「本地 m3u8 + 分片」 |
| 2 | 本地 playlist 内 `file://` 相对 URI 是否被支持 | 文档未覆盖 | 路线 B 的可行性前提 |
| 3 | 分片 token 精确 TTL | 已证 524 s/2112 s 可用，上限未知 | 刷新阈值取 25 min 是保守值 |
| 4 | 90 分钟 868 MB 的真实下载耗时/断流率 | 仅估算 | 需真机压测（Wi-Fi/移动网络） |
| 5 | 后台长时任务 + 下载服务 | 未验证（属 App 实现） | 熄屏被杀会导致任务中断 |
| 6 | CDN 是否对单 IP 限速 | 8 并发无异常 | 大批量用户同时下载时未知 |



