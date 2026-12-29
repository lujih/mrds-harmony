# 线路控制面与候选池客户端

- 日期：2026-12-29
- 状态：已上线。`MRDS_ROUTE_SIGNING_KEY` 已配置，`Route Control Snapshot` 运行成功并创建 `route-data` 分支；GitHub Raw 与 jsDelivr 可读取签名快照，客户端随 v1.9.1 发布。
- 目标：第三方站点更换发布页、官方入口或内容域时，**只要更新人工种子即可恢复，不发布 App 新版本**。
- 相关文件：[route-seeds.json](../route-seeds.json)、[monitor_routes.mjs](../scripts/monitor_routes.mjs)、[sign_route_snapshot.mjs](../scripts/sign_route_snapshot.mjs)、[route-control.yml](../.github/workflows/route-control.yml)、[RouteConfig.ets](../MrdsApp/entry/src/main/ets/service/RouteConfig.ets)、[DomainResolver.ets](../MrdsApp/entry/src/main/ets/service/DomainResolver.ets)。

## 1. 架构

```text
人工维护 route-seeds.json（只放发布页地址）
                  │
                  ▼
GitHub Actions：每 10 分钟 / 改种子后 / 手动触发
  1. 打开人工确认的官方发布页，处理 PoW、跳转与「加载中」跳板
  2. 解析页面里的「国内访问 / 海外访问」入口
  3. 并发跟随入口页链接，验证真实内容域候选
  4. 生成 schema 2 候选池快照并用 ECDSA P-256 签名
                  │
                  ▼
route-data 分支的 routes.json（每次变化才提交；Git 历史可回滚）
                  │
                  ▼
客户端拉取签名快照 → 最后可用快照落盘 → 本地并发探测候选池 → 选当前网络最快可用线路
```

严格职责边界：

| 角色 | 职责 | 不负责 |
| --- | --- | --- |
| 维护者 | 发布页失效时，在 GitHub 网页修改 `route-seeds.json` 的 `releasePages` | 不需要改入口、内容域或代码 |
| GitHub Actions | 解析页面内官方入口、发现/验证内容域候选、生成并签名快照、发布 `route-data` | 不改 `route-seeds.json`，不自动猜全新发布页 |
| 客户端 | 验签快照、保存最后可用、现场探测延迟与真实性、失败重选/应急解析 | 不盲信 GitHub 海外节点的“最快”结论 |

## 2. 人工种子 `route-seeds.json`

```json
{
  "schema": 1,
  "releasePages": [
    "https://army.rdsfxgry.cc/ybml.html"
  ]
}
```

- 仅允许 1–3 个公网 HTTPS 发布页地址，不允许内网/重复。
- Actions 只读此文件；脚本没有写种子的路径。
- 发布页彻底迁移且旧页失效时，只需把官方新发布页地址替换到 `releasePages`，提交后 `push` 触发立即重建。
- 当前发布页内地址自动变化（即使旧种子发生 HTTP/JS 跳转到新页）由控制面自动跟随，不需要人工改。

## 3. 候选池快照（schema 2）

`monitor_routes.mjs` 生成正文并按下面结构签名：

```json
{
  "schema": 2,
  "sequence": 1,
  "generatedAt": "2026-12-29T15:21:44.274Z",
  "refreshAfterSec": 600,
  "minClientVersion": 1000038,
  "routes": [
    {
      "role": "domestic",
      "label": "国内访问",
      "entry": "https://国内官方入口",
      "targets": [
        "https://已验证内容域A",
        "https://已验证内容域B"
      ]
    },
    {
      "role": "overseas",
      "label": "海外访问",
      "entry": "https://mrds.com",
      "targets": []
    }
  ]
}
```

规则：

- `sequence` 只在候选池内容变化时递增；完全未变化时脚本退出码 `10`，Actions 不提交、不签名。
- `routes` 1–4 个角色池、角色唯一且至少含 `domestic`；每池 `targets` 最多 10 个，至少全局有一个已验证目标。
- 目标必须公网 HTTPS、去重、真实内容页通过 `post-card-container` 或 `articleBody` 标记验证。
- 同一入口本次探测为空且与旧快照入口一致时，保留旧目标避免临时网络波动清空候选；入口已变化则绝不继承旧入口的目标。
- 全部种子失败或国内/海外均无有效目标时退出码 `1`，不生成、不覆盖旧快照。

签名信封：

```json
{
  "schema": 2,
  "keyId": "mrds-routes-2026-12",
  "alg": "ECC256|SHA256",
  "payload": "Base64URL(UTF-8 快照正文)",
  "signature": "Base64URL(ECDSA P-256 DER)"
}
```

公钥以 SPKI DER Base64 内置在 `SiteConfig.ROUTE_CONFIG_PUBLIC_KEY`；私钥只保存在受控本地 `tmp/mrds-route-signing-key.pem` 与 GitHub Secret `MRDS_ROUTE_SIGNING_KEY`，绝不入库。

## 4. Actions 发布与回滚

`Route Control Snapshot` 工作流：

- 定时 `*/10 * * * *`、`route-seeds.json`/控制面脚本变更、`workflow_dispatch` 触发；GitHub 实际调度可能有延迟。
- 从 `route-data` 分支取旧 `routes.json` 作为 `--previous`，验证有新变化后签名与契约测试，再把唯一生成的 `routes.json` 提交到该独立分支。
- 不向 `main` 写机器快照，避免污染开发历史与种子冲突；`main` 只保留代码和人工种子。
- 固定读取地址（GitHub Raw + 三个 jsDelivr 边缘）：
  - `https://raw.githubusercontent.com/lujih/mrds-harmony/route-data/routes.json`
  - `https://fastly.jsdelivr.net/gh/lujih/mrds-harmony@route-data/routes.json`
  - `https://gcore.jsdelivr.net/gh/lujih/mrds-harmony@route-data/routes.json`
  - `https://cdn.jsdelivr.net/gh/lujih/mrds-harmony@route-data/routes.json`
- 回滚：`route-data` 每次变化一个提交，可将 `routes.json` 恢复至上一提交并重新运行签名/发布；客户端只接受序号不低于当前值的快照，因此回滚需由后端生成更高序号或用户清除本机快照缓存，不会把旧序号误当更新。

**上线前必须完成：**

1. 推送当前 `main`；在仓库 Secrets 配置 `MRDS_ROUTE_SIGNING_KEY`（私钥 PEM）。
2. 手动触发一次 `Route Control Snapshot`，确认创建/更新 `route-data` 分支并生成签名 `routes.json`。
3. 浏览器/客户端验证四个源至少一个可读且签名有效；发布含新客户端代码的版本。

## 5. 客户端行为

`RouteConfig`：

- 启动先读 `mrds_route_snapshot` 中最后验签通过的 schema 2 快照；旧 schema 1 缓存自动丢弃。
- 内置兜底快照序号为 `0` 且不含已验证目标，保证首个正式远程快照 `#1` 一定能够替换它；首次无远程快照时才走内置发布页应急解析。
- 后台并发拉取四个稳定源，按 `refreshAfterSec`（当前 600 秒）做本地节流；前台恢复时按周期刷新，点击设置页「同步」强制刷新。
- 验签后严格校验 schema/sequence/时间/角色/数量/HTTPS 公网地址/去重/至少一个已验证目标；`minClientVersion` 过高时提示升级而不应用。
- 失败绝不清空最后可用快照；镜像序号旧于当前值则拒绝。
- `DomainResolver` 正常只消费签名候选池，不再从客户端配置读取 `homeway`、`canonical` 或 `suffixes`。

`DomainResolver` 本地候选选择：

1. 对每个角色并发探测 `targets + entry`，只有真实内容页标记通过的才进入候选。
2. 按真实设备网络耗时排序；`domestic` 池全部候选优先，之后再考虑 `overseas` 兜底。
3. 选最快要验证通过的候选作为当前线路，并保留完整排序候选列表供失败时自动切换。
4. 本地结果写独立缓存（schema 2，10 分钟 TTL）；当前线路失败会清 activeBase 并从候选池重选。
5. 只有签名快照没有任何候选通过时，才用内置 `HOME_WAY` 应急解析发布页、现场发现并探测候选；应急成功标记 `source=emergency`，不覆盖远程快照。
6. 同步失败保留上次成功候选，设置页显示「线路清单 #序号 · 来源简称」、可用候选数量与最近一次探测结果。

## 6. 故障与降级

| 场景 | 行为 |
| --- | --- |
| 发布页内入口/内容域变化 | Actions 10 分钟级自动解析验证并发布新序号，客户端刷新后本地优选 |
| GitHub 节点验证通过但国内手机不可用 | 客户端本地验证会淘汰该候选并选择其他；不盲信后端唯一冠军 |
| 发布页彻底迁移 | 维护者手动更新 `route-seeds.json`，Actions 立即重建，不发 App 版本 |
| 某发布页临时不可达 | 控制面任务失败、不覆盖旧快照；客户端继续用最后可用快照 |
| GitHub/镜像暂不可达 | 客户端保留最后可用快照；无任何可用候选时才应急解析内置发布页 |
| 快照被篡改/格式异常/序号较旧 | 拒绝该源；保留当前快照 |
| `minClientVersion` 过高 | 拒绝应用并提示升级客户端 |
| 页面 HTML 结构改版 | 不属于线路后端范围，需客户端版本适配 |

## 7. 验证（2026-12-29）

- 实时控制面：种子解析自动跟随发布页跳转，得到新国内入口与多个通过真实内容标记验证的候选域；首次正式运行成功发布 `route-data` 的 `#1` 与 schema 2 签名快照，Fastly jsDelivr 实测可读并通过客户端同源 P-256 验签。
- `node tests/route-config.test.mjs`：种子、schema 2、候选池、签名与篡改拒绝、生成器序号/保留规则、Actions 契约均通过。
- 真机：使用本地签名的同一 `routes.json` 验证设备 P-256 验签、候选池持久化、并发探测与延迟排序（`source=snapshot`）；正式源 `#1` 在清数据的 release 真机成功拉取落盘并触发候选探测；候选过期/不可达时自动回退应急解析且首页正常。正式源完全不可达时保留最后可用快照。
