# 第四轮站点 / 线路 / HLS 复核

- 时间：2026-11-12 00:16–00:45 (+08:00)
- 工具：Scrapling 0.5.1 静态 `Fetcher`（curl_cffi），`curl` 做 HEAD/Range/并发
- 范围：只抓 HTML / JSON / m3u8 / 16 B key / 16 B 分片头，**未下载任何视频分片整段**
- 快照：`tools/scrapling/samples-round4/`（`.gitignore=*`）
- 对照基线：R3（2026-11-10）`docs/review-round3/site-crawl.md`

---

## 0. TL;DR（6 条）

1. **后缀又轮换了一代**：R3 的 `fhnyrdkb.cc` → **`baabfkmxe.cc`（当前内容域）**，而且出现了**中间/别名后缀 `fybiksgop.cc`**（`actual.ghvygkjn.cc → e6f7.fybiksgop.cc → aide.baabfkmxe.cc`，两跳）。当前内容域标签重新变为语义词：`beyond / angry / aide / brown / ancient.baabfkmxe.cc`，另有随机标签 `wpgnfh5rqz1 / f8kplq2my7p`。
2. **网关导航站又换人**：R3 的 `www.ojfoznub.cc` → **`https://www.xkpnfcsv.cc/`**；`mrdsy9 / mrdsv5 / mrdsv6 / mrdsv4` 都是 200 + ~301 B JS 页指向它，**且延续了「保留原 path」**（`mrdst1.com/archives/201049/` → `www.xkpnfcsv.cc/archives/201049/`）。官方域名集合更新为 **`www.mrds66.com / mrds.com / mrdsv6.com / mrdst1.com`**（`mrdst1.com` 是本轮新出现的**网关型**域名，不是内容站）。
3. **canonical 完全稳定**：`www.mrds66.com`（252 752 字符 / 43 article）与 `mrds.com`（252 749）都 200 直出，详情 `canonical` 仍指 `www.mrds66.com`。**homeway 仍可用但变成 1–2 跳**：`anxiety.ulnvathjr.cc/ybml.html` → 301 →（`anxiety.baabfkmxe.cc` 或 `anxiety.fybiksgop.cc`，按请求轮换）→ 200。`https://www.mrds66.com/ybml.html` 仍 200 无跳转，**强烈建议加为第二 homeway**。
4. **`parser.json` 仍是 R2 的 v2，`routes.suffixes` 已落后两代**（`rlhfmqrw.cc / mqsoytse.cc / ghvygkjn.cc`，实测全部 301 且 `ghvygkjn` 要走 2 跳）。`homeway`/`canonical` 仍然正确。→ 建议直接下发 **v4**（§6.1），客户端已读 `ParserConfig.routes()`，无需发版。
5. **解析规则零退化**：首页 43 article / **30 卡 + 13 广告**；`title 27/30`、`cover 30/30`、`infoBlock·author·dateMeta·dateText 27/30`、`badge 19/30`（R3 为 18）；详情 `201159`：h1 ✅、`data-xkrkllgl` 12 图、`data-config` 2 个、`videoUrl` 命中 2 条（正则额外命中 `video_h265` 副本共 3 处）、`articleBody`/`tags` 边界 ✅。**v2 规则不需要改结构**。
6. **HLS 仍是 AES-128，CDN 三选一未变**：抽样 11 个 playlist 全部 `METHOD=AES-128`、**IV 显式 11/11**、`#EXT-X-ENDLIST`（VOD）、**无 master（0/11，单码率）**；分片/key 仍同域，域名仍是 **`tx.doudou520.online` / `mts.hhjd.mobi` / `ts.zhixunkeji.xyz`**（分布 3/5/1，与 R3 一致）。16 B Range + key 实测解密首字节 **`0x47`**。**无任何反爬**：`python-requests` UA、空 UA 均 200，8 并发 8×200。

---

## 1. 方法与环境

| 项 | 值 |
| --- | --- |
| Python | `C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`（3.12） |
| 依赖 | `scrapling 0.5.1` / `curl_cffi 0.17.0`（装在 `tmp/mrds-pylibs`，`PYTHONPATH` 引入） |
| 网络 | 直连（Clash TUN fake-ip），未使用 `HTTPS_PROXY` |
| 流量 | key 16 B + 分片头 Range 16 B（每个验证点一次），**无整段下载** |

脚本：`tmp/r4_route.py`、`r4_route2.py`、`r4_fetch.py`、`r4_parser_hls.py`、`r4_matrix.py`、`r4_chain.py`、`r4_v4.py`（均不入库）。

---

## 2. 线路核验

### 2.1 入口 / canonical / 后缀（不跟随重定向）

| URL | 状态 | 字节 | Location / 结果 |
| --- | --- | --- | --- |
| `https://anxiety.ulnvathjr.cc/ybml.html` | **301** | 0 | `https://anxiety.baabfkmxe.cc/ybml.html`（另一次请求命中 `anxiety.fybiksgop.cc`，见 §2.3） |
| `https://www.mrds66.com/` | 200 | 252 752 字符 | 43 article、`canonical → www.mrds66.com` |
| `https://mrds.com/` | 200 | 252 749 字符 | 同上（CloudFront） |
| `https://www.mrds66.com/ybml.html` | 200 | 125 196 字符 | 「回家的路」**无跳转** |
| `https://actual.rlhfmqrw.cc/` | 301 | 0 | `https://wpgnfh5rqz1.baabfkmxe.cc/` |
| `https://actual.mqsoytse.cc/` | 301 | 0 | `https://f8kplq2my7p.baabfkmxe.cc/` |
| `https://actual.ghvygkjn.cc/` | 301 | 0 | `https://e6f7.fybiksgop.cc/` → 301 → `https://aide.baabfkmxe.cc/` |
| `https://mrdsy9.com/` | 200 | 303 | JS 页 → `https://www.xkpnfcsv.cc/` |
| `https://mrdsv5.com/` | 200 | 305 | 同上 |
| `https://mrdsv6.com/` | 200 | 301 | 同上 |
| `https://mrdsv4.com/` | 200 | 301 | 同上 |
| `https://mrdst1.com/` | 200 | 301 | JS 页 → `https://www.xkpnfcsv.cc/`（**新官方域名，网关型**） |
| `https://mrdst1.com/archives/201049/` | 200 | 317 | → `https://www.xkpnfcsv.cc/archives/201049/`（**保留 path**） |
| `https://www.xkpnfcsv.cc/` | 200 | 10 898 字符 | 官方导航页（`mrdsk.com`、`brown/ancient.baabfkmxe.cc`、`mrds1.app`） |

### 2.2 后缀 / 别名后缀（三代实测链）

```
anxiety.ulnvathjr.cc/ybml.html   301 → anxiety.baabfkmxe.cc/ybml.html 200
                                    （另一次：301 → anxiety.fybiksgop.cc/ybml.html 301 → beyond.baabfkmxe.cc/ybml.html 200）

actual.rlhfmqrw.cc   301 → wpgnfh5rqz1.baabfkmxe.cc  200   （1 跳，R2 后缀）
actual.mqsoytse.cc   301 → f8kplq2my7p.baabfkmxe.cc  200   （1 跳，R2 后缀）
actual.fhnyrdkb.cc   301 → award.baabfkmxe.cc       200   （1 跳，R3 后缀）
actual.ghvygkjn.cc   301 → e6f7.fybiksgop.cc 301 → aide.baabfkmxe.cc 200 （2 跳，R1 后缀）
```

| 代次 | 后缀 | 现状 |
| --- | --- | --- |
| R1 | `ghvygkjn.cc`、`uufzubkdt.cc` | 仅存 301，**2 跳**到当前内容域 |
| R2 | `mqsoytse.cc` / `rlhfmqrw.cc` | 仅存 301，**1 跳** |
| R3 | `fhnyrdkb.cc` | 实测 301 → `award.baabfkmxe.cc`（1 跳） |
| **R4** | **`baabfkmxe.cc`（内容）** + **`fybiksgop.cc`（别名/中间跳）** | 200 直出；`fybiksgop.cc` 的子域再 301 到 `baabfkmxe.cc` |

**新特征**：本轮同时存在两个后缀，`*.fybiksgop.cc` 只是跳板（`anxiety.fybiksgop.cc`、`e6f7.fybiksgop.cc` 都 301），**真正的内容域只有 `*.baabfkmxe.cc` 与 canonical 两个**。`wpgnfh5rqz1`、`f8kplq2my7p`、`e6f7` 说明随机标签与语义词混用（`beyond/angry/aide/brown/ancient`）。

### 2.3 「回家的路」页面内容（当前官方域名集）

`https://anxiety.baabfkmxe.cc/ybml.html`（125 635 字符，1 article）内链统计：

```
angry.baabfkmxe.cc   80   ← 站点自身镜像（当前内容域）
www.mrds66.com        5
mrdst1.com            4   ← 新官方域名（网关）
mrds.com              4
mrdsv6.com            1   ← R3 新增，仍在
```

→ 官方 4 域名：**`www.mrds66.com`（canonical 内容）、`mrds.com`（内容）、`mrdst1.com`（网关）、`mrdsv6.com`（网关）**。R2/R3 的 `mrdsy9.com` 已从页面消失（但仍在线可用）。

---

## 3. `parser.json` 核对

### 3.1 `routes` 现状 vs 实测

| 字段 | 现值（v2, 2026-11-08） | 实测 | 结论 |
| --- | --- | --- | --- |
| `homeway[0]` | `https://anxiety.ulnvathjr.cc/ybml.html` | ✅ 301 →（`anxiety.baabfkmxe.cc` 或 `anxiety.fybiksgop.cc`）→ 200 | 可用；标签随机，**必须允许跟随 2 跳** |
| `canonical` | `www.mrds66.com`、`mrds.com` | ✅ 都 200 直出 | 不变 |
| `suffixes` | `rlhfmqrw.cc`、`mqsoytse.cc`、`ghvygkjn.cc` | ⚠️ 全部 301（`ghvygkjn` 2 跳） | **落后两代，需更新为 `baabfkmxe.cc` 优先** |

### 3.2 页面字段命中（原样跑 v2 规则）

`https://beyond.baabfkmxe.cc/`（265 984 B / 252 749 字符）：

| 规则 | 命中 | R3 对比 |
| --- | --- | --- |
| `<article>` / 卡片 / 广告 | 43 / **30** / **13** | 一致 |
| `list.title` | **27/30** | 一致（3 张锁定卡无 h2） |
| `list.cover` | **30/30** | 一致 |
| `list.infoBlock` / `author` / `dateMeta` / `dateText` | 27 / 27 / 27 / 27 | 一致（同 3 张空 info） |
| `list.badge` | **19/30** | +1（R3 18） |

详情 `https://beyond.baabfkmxe.cc/archives/201159/`（185 534 B）：

| 规则 | 结果 |
| --- | --- |
| `detail.title[0]`（h1） | ✅ |
| `detail.bodyStart` / `bodyEnd` | ✅ `itemprop="articleBody"` / `<div class="tags"` |
| `detail.imageAttrs[0]`（`data-xkrkllgl`） | **12** 张 |
| `detail.videoConfig` | **2** 个 dplayer（多视频帖） |
| `detail.videoUrl` | **2** 条 m3u8（正则共 3 处：1 条被 `video_h265` 副本重复命中） |
| canonical | `https://www.mrds66.com/archives/201159/` ✅ |

**结论**：解析规则无需变更；本轮唯一需要更新的是 `routes`（§6.1）。

---

## 4. m3u8 / AES 复核（11 个 playlist，下表列 9 个代表样本）

| 详情 | 视频 | 段数 | 时长 | 分片 CDN | key 主机 | METHOD | IV | ENDLIST |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 201159 | v0 | 2 | 11.1 s | `tx.doudou520.online` | 同 | AES-128 | 显式 | ✅ |
| 201159 | v1 | 6 | 42.5 s | `mts.hhjd.mobi` | 同 | AES-128 | 显式 | ✅ |
| 200648 | v0 | 1089 | 5440.4 s | `ts.zhixunkeji.xyz` | 同 | AES-128 | 显式 | ✅ |
| 201040 | v0 | 241 | 1201.2 s | `mts.hhjd.mobi` | 同 | AES-128 | 显式 | ✅ |
| 200781 | v0 / v1 | 116 / 39 | 581.3 / 193.7 s | `mts.hhjd.mobi` | 同 | AES-128 | 显式 | ✅ |
| 200843 | v0 | 15 | 74.0 s | `tx.doudou520.online` | 同 | AES-128 | 显式 | ✅ |
| 201069 | v0 / v1 | 36 / 16 | 175.8 / 76.7 s | `tx.doudou520.online` / `mts.hhjd.mobi` | 同 | AES-128 | 显式 | ✅ |

- **CDN 未变化**：分布 `mts.hhjd.mobi` 5 / `tx.doudou520.online` 3 / `ts.zhixunkeji.xyz` 1，与 R3 完全同三家；playlist 仍在 `hls.ohjzmm.cn`。
- **加密未变化**：`#EXT-X-KEY:METHOD=AES-128,URI="https://<同一域>/videos5/<md5>/crypt.key?auth_key=…",IV=0x<32hex>`，**IV 11/11 显式**。
- **无 master playlist**（`#EXT-X-STREAM-INF` 0/11），仍是单码率；200781 v2（63 段）、201069 v2（68 段）未入表但同规格。
- **解密复核**：取 201159 v0 的 key（16 B）+ 分片前 16 B，AES-128-CBC 解密得 `474011100042f0250001c10000ff01ff`，**首字节 `0x47` TS 同步**。
- 体量抽样（HEAD）：1710624 / 995472 / 1228960 / 1149248 / 1039456 B（≈1.0–1.7 MB/段）→ 与 R3 同量级；90 分钟 1089 段的帖子仍是最大个例（≈868 MB，R3 估算）。
- 短帖（201159：11 s / 42 s）说明站点也发极短片段，离线 UI 需要能区分（体积预检按实际段数算，不要按时长猜）。

---

## 5. 反爬 / 频控

| 测试 | 结果 |
| --- | --- |
| `python-requests/2.32.3` UA | **200**，262 340 B 全量 |
| 空 UA | **200**，262 340 B 全量 |
| 8 并发 `GET /?n=1..8` | 8×200，总耗时 1.59 s，无 429 / 无挑战 |
| 无 Referer 取 m3u8 | 200（R3 已测） |
| CDN | `www.mrds66.com` Cloudflare（无挑战）；`baabfkmxe.cc` / `mrds.com` CloudFront（`Age`/`X-Cache`） |

→ **仍然零反爬**，客户端不需要 UA 伪装/代理，抓取侧可保持当前实现。

---

## 6. 建议

### 6.1 `parser.json` v4（可直接下发，无需发版）

`ParserConfig.checkRoutes` 约束：`homeway ≤3`、`canonical ≤5`、`suffixes ≤5`、每项 4–40 字符、homeway/canonical 必须 `https://`。故：

```json
{
  "version": 4,
  "updatedAt": "2026-11-12",
  "routes": {
    "homeway": [
      "https://anxiety.ulnvathjr.cc/ybml.html",
      "https://www.mrds66.com/ybml.html"
    ],
    "canonical": ["https://www.mrds66.com", "https://mrds.com"],
    "suffixes": ["baabfkmxe.cc", "fybiksgop.cc", "fhnyrdkb.cc"]
  }
}
```

完整文件（v2 的 list/detail/search 原样保留）：`samples-round4/parser.proposed.v4.json`。

> 为什么这样排：`baabfkmxe.cc` 是**唯一真正 200 的内容后缀**；`fybiksgop.cc` 是**一跳别名**（放第二，能少走一代 301）；`fhnyrdkb.cc`（R3）保留作旧代兜底。`rlhfmqrw/mqsoytse/ghvygkjn` 已被两代覆盖且 `ghvygkjn` 要 2 跳，可淘汰。

### 6.2 解析规则：**不需要改**

`list.*` / `detail.*` / `search.next` 在本轮全部命中且与 R3 完全一致（仅 badge 多 1 个）。不建议为了"以防万一"改动正则——`ParserConfig.parse()` 会整包替换规则，改错会让全部字段失效。

### 6.3 代码层（需发版，仅记录）

| 项 | 现状 | 建议 |
| --- | --- | --- |
| `SiteConfig.GATEWAYS` | `mrdsy9/mrdsv5/www.mrds66/mrds.com/mrdsv4/mrdsy7/mrdsv3` | 加 `mrdsv6.com`、`mrdst1.com`（新网关）；`www.mrds66/mrds.com` 是内容站，建议移出网关表 |
| `SiteConfig.FALLBACK_SUFFIXES` | 与 `parser.json` 独立维护 | 与 `routes.suffixes` 对齐（`baabfkmxe.cc` 优先），否则远程改了、本地兜底仍是旧值 |
| `DomainResolver.probeLinks()` 过滤 | 只认 host 含 `mrds` / `ulnvathjr` | **风险升级**：本轮「回家的路」93 条外链里 **80 条是 `angry.baabfkmxe.cc`**，`mrds*` 只有 13 条；若哪天页面只列镜像域，过滤会直接 0 命中。建议改成「排除已知网关 + `isContent()` 验证」 |
| `HOME_WAY` 跳数 | `fetchInternal` 上限 6 跳 | 本轮 homeway 已需 1–2 跳，旧后缀 2 跳，仍在预算内；但每代轮换会累积，建议把 canonical ybml（0 跳）放第一优先 |

### 6.4 种子建议

1. **第一优先**：`https://www.mrds66.com`、`https://mrds.com`（0 跳、canonical、Cloudflare/CloudFront 双活）。
2. **第二优先**：`https://beyond.baabfkmxe.cc`（当前内容域名，实测 200；标签会变，不宜硬编码，只适合"当下"用）。
3. **第三优先**：`actual|adviser|bear.` × `baabfkmxe.cc`（1 跳内命中当前内容域；`DOMAIN_WORDS` 里 `actual/adviser/bear` 仍是最有效的三个词）。
4. **兜底**：旧后缀 × 单词（`rlhfmqrw/mqsoytse/fhnyrdkb`），每代吃 1 跳。

---

## 7. 快照清单（`tools/scrapling/samples-round4/`）

| 文件 | 说明 |
| --- | --- |
| `home_baabfkmxe.html` | 当前内容首页（265 984 B / 252 749 字符，43 article） |
| `detail_201159.html` | 详情（2 视频 / 12 图） |
| `playlist_0.m3u8`、`playlist_1.m3u8` | 201159 两个视频的 media playlist（AES-128 + 显式 IV） |
| `crypt.key` | 16 B key（与 playlist_0 配套） |
| `seg16.bin` | 分片前 16 B（解密得 `0x47` 的样本） |
| `hls_check.json` | 201159 两个 playlist 的结构 + HEAD 体积记录 |
| `ybml_homeway.html` | homeway 301 终点「回家的路」（含新域名 `mrdst1.com`） |
| `parser.proposed.v4.json` | §6.1 的 v4 建议文件 |
| `.gitignore` | `*`（不入库） |

复现：

```powershell
$py='C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe'
$env:PYTHONPATH='tmp\mrds-pylibs'
& $py tools\scrapling\probe.py --url https://beyond.baabfkmxe.cc/ --type list --json
& $py tools\scrapling\probe.py --url https://beyond.baabfkmxe.cc/archives/201159/ --type detail --json
```

---

## 8. 与 R3 的差异汇总

| 维度 | R3（11-10） | R4（11-12） | 影响 |
| --- | --- | --- | --- |
| 内容后缀 | `fhnyrdkb.cc` | **`baabfkmxe.cc`**（+ 别名 `fybiksgop.cc`） | 标签语义词回归；旧后缀 1–2 跳到新域 |
| 网关导航 | `www.ojfoznub.cc` | **`www.xkpnfcsv.cc`** | 客户端靠解析跳转页拿域名，无需硬编码 |
| 官方域名集 | `mrdsy9 / mrdsv6 / mrds66 / mrds.com` | **`mrdst1 / mrdsv6 / mrds66 / mrds.com`** | `mrdst1.com` 新；`mrdsy9` 下线但可用 |
| homeway | 301 → `h4btz3.fhnyrdkb.cc`（1 跳） | 301 → `anxiety.baabfkmxe.cc` 或 `anxiety.fybiksgop.cc`（1–2 跳） | 跳数不稳定，需允许 2 跳 |
| canonical | `www.mrds66.com` / `mrds.com` | 不变 | 无影响 |
| parser 字段命中 | title 27 / cover 30 / badge 18 | 27 / 30 / **19** | 无退化 |
| HLS 加密 | AES-128 + 显式 IV | 不变（11/11 显式 IV、0 master） | 无影响 |
| 分片 CDN | `tx / mts / ts` 三家 | 不变 | 无影响 |
| 反爬 | 无 | 无（8 并发全 200） | 无影响 |

---

## 9. 待办 / 风险

| # | 项 | 建议 |
| --- | --- | --- |
| 1 | `parser.json` 仍 v2，suffixes 落后两代 | **立即下发 v4**（远程即可生效） |
| 2 | `FALLBACK_SUFFIXES` 与 routes 双份维护 | 发版时对齐，避免远程/本地不一致 |
| 3 | `probeLinks` 白名单在镜像域占多数时会 0 命中 | 改「排除网关 + isContent 验证」（P0，尚未修） |
| 4 | `mrdst1.com`、`mrdsv6.com` 未进 `GATEWAYS` | 发版时补；当前靠 homeway 页也能发现 |
| 5 | homeway 跳数不稳定（1–2 跳） | 把 `www.mrds66.com/ybml.html` 设为第一优先（0 跳） |
| 6 | 短片段帖（11 s / 42 s）与 90 分钟帖并存 | 离线体量按实际段数×段大小预检，不要按时长推算 |






