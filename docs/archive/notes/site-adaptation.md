# 站点适配要点

> 从 README 拆出，供二次开发参考。

## 4. 站点适配要点（二次开发必读）

站点为 Typecho + Mirages 主题，服务端渲染。客户端不使用任何私有 API，全部基于公开页面解析：

### 4.1 列表页（首页 / 频道 / 搜索）

- 地址：`/`、`/page/N/`；`/category/{slug}/`、`/category/{slug}/N/`；`/search/{encodeURIComponent(kw)}/`、`.../N/`
- 卡片：`<article itemscope ...>`，广告为 `<article class="ad-item">`（跳过）
- 链接：`<meta itemprop="url mainEntityOfPage" content="/archives/{id}/">`
- 封面：内联脚本 `loadBannerDirect('{封面URL}', ...)`
- 标题：`<h2 class="post-card-title">…<div class="wrap">`（角标在 wrap 内）
- 作者/日期/频道：`<div class="post-card-info">` 内 `itemprop="author"`、`itemprop="datePublished"`、最后一个 `<span>`
- 旧模板/锁定内容无标题与时间，客户端直接过滤
- 分页判断：页面存在「下一页」链接即还有数据

### 4.2 详情页

- 标题：`<h1>`；JSON-LD 提供 `author.name`、`datePublished`、`articleSection`
- 正文：`[itemprop="articleBody"]` 子树，截断到 `<div class="tags">`，剔除广告按钮、下载位、content-tabs
- 图片：`<img data-xkrkllgl="真实URL">`（占位图是 `zw.png`），按出现顺序与 `<p>` 文本合并
- 标签：`class="keywords"` 内的 `<a>`
- 视频：`div.dplayer[data-config='{JSON}']` → `video.url`（m3u8，带 `auth_key`，随页面刷新）

### 4.3 图床加密（关键）

`pic.sugfew.cn` 返回 **AES-128-CBC/PKCS7 加密后的 JPEG 字节**（`Content-Type: binary/octet-stream`），站点用 `/usr/plugins/tbxw/js/zzz.js` 里的 `decryptImage()` 在浏览器端解密。客户端在 `ImageLoader.normalize()` 中等价实现：

- key（UTF-8）：`f5d965df75336270`
- iv（UTF-8）：`97b60394abc2fbe1`
- 流程：下载 → 判断文件头（JPEG/PNG/GIF/WebP 则直接用）→ 否则 AES-128-CBC 解密 → 得 JPEG → ImageKit 解码 → 写磁盘缓存

> 站点若更换密钥，仅需改 `ImageLoader.KEY / IV` 两处。

### 4.4 网络细节与域名轮换

- 图床偶发 TLS 握手失败（`2300060 Invalid SSL peer certificate`），`ImageLoader` 内置 3 次退避重试 + 磁盘缓存兜底
- 列表/详情统一使用移动端 UA；`Referer` 设为站点根，规避防盗链
- **域名轮换（含「3 条线路」中转页）**：官方入口（mrdsv4.com / mrdsy7.com / mrdsv3.com）返回 200 的 JS 跳转页（浏览器表现为一次 302），跳到形如 `www.xxxxxxxx.cc` 的「线路选择」页；该页由 Base64 包裹的脚本渲染，脚本里：

  ```js
  lineAry   = [2 条] location.protocol + '//' + words.random() + '.coeeyore.cc'
  backupLine= [1 条] location.protocol + '//' + words.random() + '.xpqdldpyj.cc'
  ```

  即 **2 条主线路 + 1 条备用线路**，后缀会整体轮换（早前是 `spgpwavbd.cc` / `sphfuqsp.cc`，现在是 `coeeyore.cc` / `xpqdldpyj.cc`），且为**通配 DNS**（任意英文单词均可命中，如 `actual.coeeyore.cc`、`bear.xpqdldpyj.cc`）。

  客户端实现（v1.3.2）：
  1. `HttpClient` 手动跟随 3xx、识别「加载中…」跳转页并提取 href；
  2. `SiteService.fetchRouteLines()` 解码中转页 Base64，正则提取 `lineAry` / `backupLine` 的**当前后缀**，按单词生成 3 条线路候选并逐条验证内容页；
  3. `request()` 的线路顺序为：activeBase → 3 条动态线路 → 用户线路 → 固定种子 → 单词×后缀兜底，`looksLikeContent()` 剔除网关页/SEO doorway；
  4. 设置页「立即同步」优先使用这 3 条线路切换；
  5. 静态后缀仅作兜底（`DOMAIN_SUFFIXES`），入口或后缀变化时无需发版即可恢复。

### 4.5 网络被拦截时的处理（重要）

部分网络（尤其是移动网络/部分宽带）会对站点域名做 **TLS 连接重置**（`http` 返回 `2300999 Internal error`，`http hop` 日志连续失败），表现为首页一直「正在加载…」。同一台电脑能打开，通常是因为电脑走了系统代理/VPN（`nslookup` 会看到 `198.18.x.x` 这类 fake-IP）。

客户端提供两种处理方式：

1. **设置 → 网络代理**：打开开关，填入 HTTP 代理地址/端口（如 Clash `127.0.0.1:7890`），保存后 `HttpClient` / `ImageLoader` 都会通过 `usingProxy` 走代理；
2. **USB 调试验证**：`hdc rport tcp:18080 tcp:7890` 把手机 `127.0.0.1:18080` 反向映射到电脑代理，应用内代理填 `127.0.0.1:18080` 即可（实测首页可正常加载）。

若未配置代理且请求失败，信息流会提示前往「设置 → 网络代理」，而不是无限加载。

