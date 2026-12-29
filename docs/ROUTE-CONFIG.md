# 线路远程配置与自愈

- 日期：2026-12-29
- 状态：代码、签名配置和监测工作流已完成并推送；`routes.json` 在默认分支可访问（HTTP 200），待随下一版本发布客户端。
- 相关文件：[route-config.json](../route-config.json)、[routes.json](../routes.json)、[RouteConfig.ets](../MrdsApp/entry/src/main/ets/service/RouteConfig.ets)、[DomainResolver.ets](../MrdsApp/entry/src/main/ets/service/DomainResolver.ets)、[route-monitor.yml](../.github/workflows/route-monitor.yml)。

## 1. 为什么需要这一层

旧实现把「回家的路」发布页地址写死在客户端里。发布页迁移后，应用只能继续抓旧地址，无法自己发现新发布页；旧安装包也不能通过站点侧改配置获救。

现在的寻址链路是：

```text
App → 稳定配置源 routes.json → homeway 发布页 → 国内/海外官方入口 → 已验证的真实内容域
```

只有最后两段会轮换。发布页、`canonical` 与内容域后缀由远程签名配置更新，不再依赖每次发版。

## 2. 配置格式

人可读真源是 `route-config.json`：

```json
{
  "schema": 1,
  "version": 3,
  "updatedAt": "2026-12-29",
  "minClientVersion": 1000037,
  "routes": {
    "homeway": ["https://army.rdsfxgry.cc/ybml.html"],
    "canonical": ["https://mrds116.com", "https://mrds.com"],
    "suffixes": ["kkwgwamn.cc", "zolykxbts.cc"]
  }
}
```

- `version` 必须严格递增，客户端只接受高于当前版本的配置。
- `minClientVersion` 大于当前 `versionCode` 时拒绝应用，并提示先更新应用。
- `homeway` 最多 3 条、`canonical` 最多 5 条、`suffixes` 最多 5 条；地址必须为 HTTPS，后缀仅允许主机名字符。
- 远程发布物是 `routes.json` 签名信封，**提交时两者必须一起更新**：

```json
{
  "schema": 1,
  "keyId": "mrds-routes-2026-12",
  "alg": "ECC256|SHA256",
  "payload": "Base64URL(UTF-8 route-config.json)",
  "signature": "Base64URL(ECDSA P-256 SHA-256 DER signature)"
}
```

## 3. 客户端行为

`RouteConfig`：

- 启动先读 `mrds_route_config` 中最后一次验签通过并落盘的 payload，再后台刷新；
- 四个远程源并发拉取，任一成功即可；当前顺序为 GitHub Raw、Fastly jsDelivr、Gcore jsDelivr、cdn jsDelivr；
- 用内置 P-256 公钥验签通过后，才解析正文并做长度、schema、版本和正则安全校验；
- 成功后 30 分钟内不重复拉取；点击设置页「同步」强制刷新；
- 网络失败、验签失败、旧镜像版本、持久化失败都保留最后可用配置，不清空线路；
- 配置要求更高客户端版本时直接提示，不用不兼容规则切换线路。

`DomainResolver`：

- 发布页种子来自 `RouteConfig.routes().homeway`，并保留编译期兜底 `HOME_WAY`；
- 候选域名不再依赖固定后缀白名单：远程后缀命中优先，其次识别多级随机子域，最终必须通过真实内容页标记验证；
- 只有抓到发布页且验证出真实内容域才写 10 分钟 TTL、自动纠正失效 base；只抓到入口不会冒充成功；
- 设置页「同步」先强制刷新远程配置，再强制重新解析（不复用后台旧解析的 Promise）；成功后才切换并提示。
- 设置页线路缓存副文案显示 `线路配置 vN · 来源简称`（GitHub / Fastly / Gcore / jsDelivr / 缓存 / 内置），完整 origin 只写日志与诊断，便于判断当前生效来源且不会挤占布局。

### 3.1 与页面解析规则的职责边界

| 配置 | 版本源 | 内容 | 更新方式 |
| --- | --- | --- | --- |
| `RouteConfig` / `route-config.json` | `route-config.json.version`（当前 v3） | `homeway`、`canonical`、`suffixes` 及安全校验 | 远程签名 `routes.json`，监测工作流自动更新 |
| `ParserConfig` / `parser.json` | `version: 8`、`updatedAt: 2026-12-29` | 列表/详情/搜索的 DOM 正则与字段规则 | 随客户端版本发布 |

`ParserConfig` 不再定义 `RoutesRules`，`parser.json` 不再含 `routes` 字段，`DomainResolver` 只读取 `RouteConfig`。设置页显示「页面解析规则 · 列表 / 详情 / 搜索 · 内置 v8 · 随应用版本更新」，关于页事实条显示「页面规则 v8」；网络与线路卡片单独显示 `线路配置 v3 · 来源`，两套版本号不再混淆。

## 4. 签名密钥

- `keyId = mrds-routes-2026-12`，算法 `ECC256|SHA256`（NIST P-256）。
- 公钥以 SPKI DER Base64 内置在 `SiteConfig.ROUTE_CONFIG_PUBLIC_KEY`；轮换公钥必须发新版，因此私钥应长期妥善保管。
- 私钥不进入仓库。生成签名用的本地密钥文件位于被 `.gitignore` 忽略的 `tmp/mrds-route-signing-key.pem`，请立即备份到受控密钥库。
- GitHub 自动更新使用仓库 Secret `MRDS_ROUTE_SIGNING_KEY`（完整 PKCS#8 PEM）。未配置 Secret 时，工作流只在检测到漂移时失败告警，不会发布未签名配置。

手动更新与签名：

```powershell
# 1. 修改 route-config.json，递增 version 与 updatedAt
$env:MRDS_ROUTE_SIGNING_KEY = Get-Content -Raw .\tmp\mrds-route-signing-key.pem
node scripts/sign_route_config.mjs --in route-config.json --out routes.json
# 或：node scripts/sign_route_config.mjs --key-file tmp/mrds-route-signing-key.pem

# 2. 验签、正文一致性与完整检查
node tests/route-config.test.mjs
npm run check
```

## 5. 自动监测与更新

`scripts/monitor_routes.mjs` 每 30 分钟由 GitHub Actions 执行：

1. 以移动端 UA 访问配置内全部 `homeway`，自动求 CloudFront PoW 并跟随「加载中…」跳板；
2. 解析「国内访问 / 海外访问」标签，缺失即告警；
3. 从国内入口页探测真实内容域，验证 HTTP 200、长度与 `post-card-container/articleBody` 标记；
4. 发现新后缀时把 `route-config.json` 位移到后缀表首位、版本 +1；
5. 工作流用 Secret 私钥重新签出 `routes.json`，跑过契约测试后由机器人提交并推送。

任何网络或内容验证失败会令工作流失败，由 GitHub Actions 通知仓库维护者。自动更新只解决「同一发布页上新入口/新后缀轮换」；若发布页本身迁移到新地址且旧地址完全不可达，监测会失败告警，由维护者把新地址写入 `route-config.json` 后提交，客户端拉取配置即可恢复，不需要发版。

**上线前必须完成：**

1. 提交并推送 `route-config.json`、`routes.json`、客户端代码和工作流到默认分支；
2. 在仓库 Settings → Secrets and variables → Actions 新建 `MRDS_ROUTE_SIGNING_KEY`，粘贴备份的私钥 PEM；
3. 手动触发一次 `Route Config Monitor` 确认通过；
4. 发布包含 `RouteConfig` 的新版本。已发布 v1.9.0 仍使用内置旧种子，无法靠远程配置修复。

## 6. 失败语义

| 场景 | 行为 |
| --- | --- |
| 部分/全部配置源网络失败 | 保留最后可用配置；同步仍可用缓存继续解析，并提示「配置源暂不可用」 |
| 验签失败/格式非法 | 拒绝该源；不覆盖当前配置 |
| 镜像版本落后 | 忽略该镜像 |
| `minClientVersion` 过高 | 拒绝应用并提示升级客户端，不切换 |
| 发布页不可达 | 保留当前 base / 自定义线路，提示「官方发布页暂不可访问」 |
| 内容域探测失败 | 保留当前 base，提示「未探测到可用的真实内容域」 |
| 远端成功但持久化失败 | 当前进程可用；日志记录失败，下次启动回退上次落盘值 |

## 7. 验证记录（2026-12-29）

- `node scripts/monitor_routes.mjs --apply` 实测新发布页解析出 `mrds116.com` / `mrds.com`，真实内容 `attach.kkwgwamn.cc`，自动把配置更新到 v3 并由私钥重签。
- `node tests/route-config.test.mjs`：配置 schema、P-256 公钥、签名、正文一致性、篡改拒绝、监测脚本解析与工作流契约全 PASS。
- Mate 60 Pro debug 构建（临时用本机 HTTP 替代源验证，随后已恢复 HTTPS 正式源）：`route config -> v3 source=http://192.168.3.6:18080 updated`，随后 `route resolved -> https://bullet.kkwgwamn.cc,https://mrds.com verified=true`，证明设备侧验签、配置持久化、动态候选探测链路可用。
- 推送后远端 `https://raw.githubusercontent.com/lujih/mrds-harmony/main/routes.json` 返回 HTTP 200，SHA-256 与本地一致；真机从正式源 `https://fastly.jsdelivr.net` 拉取并验签 v3 成功。
