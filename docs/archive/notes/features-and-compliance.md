# 功能模块与合规

> 分发合规、站点自愈与离线缓存、站点评论对接与播放现状（§18 视频页签已移除，见文末）。

## 16. 分发与合规（P3）

### 16.1 渠道结论

该类内容无法上架 AppGallery，现实路径是**官网/网盘侧载**（企业内部分发需企业证书）。完整手册见 [docs/distribution.md](../../RELEASE.md)。

### 16.2 发布链路

```bash
bash scripts/release.sh          # 默认签名（debug）→ dist/
SIGNING_CONFIG=default_release SIGNING_TYPE="release（正式分发）" bash scripts/release.sh
```

产物：

| 文件 | 用途 |
| --- | --- |
| `dist/mrds-<version>.hap` | 安装包（签名） |
| `dist/version.json` | 应用内更新检查（versionCode / url / notes / sha256） |
| `dist/download.html` | 下载页：版本、大小、SHA-256、安装步骤、隐私摘要 |
| `dist/SHA256SUMS` | 完整性校验 |

`scripts/gen_dist.mjs` 负责拷贝 HAP、计算 SHA-256、生成版本文件与下载页；`tests/release.test.mjs` 校验版本号/路由/产物一致性。

### 16.3 签名与更新

- 当前仓库仅 debug 签名（仅已注册调试设备可安装），签名配置不入库；
- release 签名：`devecocli auth login --no-prompt` → `devecocli signature generate --type release` → 用 `SIGNING_CONFIG=default_release` 出包；
- 更新：部署 `dist/version.json` 后，应用「设置 → 检查更新」按 **GitHub Release → raw → jsDelivr → GitLab 兜底** 顺序拉取，比较 versionCode；新版本跳下载页覆盖安装（同签名保留数据）。
- GitHub 发布：`gh auth login` → `.\scripts\publish_github.ps1 -Repo owner/repo`，脚本写入仓库地址、构建并创建 Release（含 `mrds-latest.hap` 固定名）。详见 [docs/distribution.md](../../RELEASE.md) 第 8 节。

### 16.4 隐私与合规

- 新增「设置 → 隐私与合规」离线页：本机数据范围、权限用途、代理说明、第三方请求、内容声明/投诉、数据删除；
- 权限仅 `INTERNET` + `GET_NETWORK_INFO`；18+ 门槛与版权声明保留；
- 诊断信息新增**冷启动耗时**，便于后续性能优化。

![隐私与合规](../../MrdsApp/screenshots/p3_privacy_final2.png)

下载页产物（`dist/download.html`）包含版本、大小、SHA-256、安装步骤与隐私摘要，可直接部署到静态站点。

## 17. 站点自愈与离线缓存

### 17.1 远程解析规则（parser.json）

- 分发仓库根目录新增 `parser.json`：列表标题/封面/日期/作者/badge、详情标题/正文边界/图集属性/视频配置、搜索下一页等正则；
- `ParserConfig` 启动时读本地缓存，再异步拉取（ghproxy → raw → jsDelivr）；**校验失败自动回退内置规则**，不会因配置错误白屏；
- 设置页「更新解析规则」可手动刷新，Toast 显示版本与日期；
- 发布前跑 `node tests/parser_rules.test.mjs` 校验规则可编译；线上回归用 `python tools/scrapling/regress.py --type list|detail|search`。

### 17.2 官方入口与「回家的路」

- 官方入口、canonical、后缀兜底可通过远程 `parser.json` 的 `routes` 段覆盖，不再发版；
- 当前官方入口：`mrdsy9.com`、`mrdsv5.com`、`www.mrds66.com`、`mrds.com`（永久，可能需要代理）；
- 「回家的路」发布页：`https://anxiety.ulnvathjr.cc/ybml.html`，`DomainResolver` 会优先读取它解析最新官方域名；
- 2026-11 起旧「3 条线路」页已下线：网关（mrdsy9/mrdsv5/mrdsv4）是 200 JS 跳转 → `www.raqsayjio.cc` 导航页，无 `lineAry/backupLine`；解析器同时支持 canonical 链接探测；
- 后缀轮换到 `rlhfmqrw.cc` / `mqsoytse.cc`，静态兜底已更新；canonical `www.mrds66.com` / `mrds.com` 优先于网关；
- `SiteConfig.SEEDS` 前置 canonical 内容站，避免旧后缀超时拖慢首屏；超时/TLS 重置最多重试 2 次后快速换线。

### 17.3 站点健康检查

- 设置 → 数据 → 「站点健康检查」：并发探测当前线路/种子，显示可用数量并自动切换到最快可用域；
- 与 `DomainResolver` 的 3 条线路/冷却机制配合，站点换域时无需改代码。

### 17.4 离线收藏

- 收藏内容时后台缓存详情 JSON + 封面/正文图片到 `filesDir/offline/<id>/img/`（独立落盘，不再依赖 80MB 共享缓存）；
- 详情请求禁用 HttpCache 的 24h 回退，断网直接走 OfflineService 本地图文（避免旧 HTML 遮蔽离线图片）；
- 断网打开已缓存详情，图片通过 `file://` 本地路径解码，顶部提示「离线内容 · 视频不可播放」；
- 采用持久化队列（`offline/queue.json`）：收藏后入队、单 worker 串行处理，应用重启后自动续跑；
- 设置 → 数据 显示「离线缓存中 3/11」进度条，可取消队列；「离线缓存管理」可查看条数/体积并清空；
- 限制：HLS 视频带 30–60 分钟签名，不做离线视频；图片独立存储，单条体积取决于图集数量。

## 18. 视频页签（已移除，2026-12-10）

曾有一页旧竖滑视频流（关注/推荐页签 + 右栏行動 + 评论/分享半屏）。2026-12-10 整体移除：底栏收敛为首页/频道/搜索/我的，`VideoTab` 及其子组件（Stage/Overlay/右栏/顶部页签/LegacyFlowStage）、点赞关注存储 `InteractionStore` 与短视频样例目录全部删除。视频播放收敛为一条路径：详情页只留播放按钮与续播条，播放发生在全屏页 `PlayerPage`（官方 UIVideo 组件，详见 [avplayer-checklist.md](../design-history/avplayer-checklist.md)）。站内评论改由详情页评论区与视频流之外的 `CommentService` 对接站点评论接口。
