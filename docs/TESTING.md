# 测试与质量门禁（当前口径）

> 适用基线：v1.9.0 / versionCode 1000037，另含尚未发布的远程线路配置与页面解析规则 v8。这里只写当前仓库可执行的检查与明确缺口；未执行的项目不记作通过。

## 1. 本地入口

```powershell
npm test                         # 全部 Node 回归与契约测试
npm run check                    # UI 令牌门禁 + npm test
bash scripts/ci.sh               # Node 守卫子集 + ArkTS + UI 门禁 + debug 构建（需 devecocli）
cd MrdsApp
devecocli check arkts            # 64 个 .ets 文件，当前 0 error
devecocli build                  # debug HAP
devecocli check lint --format json --output-path ..\tmp\lint.json --limit 20
```

`npm test` 是测试总入口，当前包含：

| 测试 | 覆盖 |
| --- | --- |
| `tests/parse.test.mjs` | 合成 fixtures 的列表、详情、搜索、线路解析回归 |
| `tests/release.test.mjs` | 版本身份、隐私页/路由、发布文档与脚本、更新源 |
| `tests/parser_rules.test.mjs` | `parser.json` 页面解析规则 v8：结构、正则可编译、不含线路字段 |
| `tests/route-config.test.mjs` | 发布页种子、schema 2 候选池快照、ECDSA P-256 验签/篡改拒绝、序号保留规则、客户端候选池/本地延迟优选、Actions 契约 |
| `tests/comments_contract.test.mjs` | 评论接口与页面评论逻辑契约 |
| `tests/version_consistency.test.mjs` | `app.json5`、`SiteConfig`、`package.json`、`version.json` 与已发布摘要一致性 |
| `tests/update-check.test.mjs` | 转译实际 `UpdateService.ets`，22 项更新检查行为测试 |
| `tests/player-options.test.mjs` | 转译实际 `PlayerOptions.ets`，6 项播放参数/手势/倍速测试 |
| `tests/source_contracts.test.mjs` | ArkTS 源码结构守卫：播放器、网络/线路、Store、隐私、UI、路由配置职责边界等 |
| `tests/release_guards.test.mjs` | Release 文档、版本不可变与构建脚本门禁 |
| `tests/docs_links.test.mjs` | 全仓 Markdown 本地链接可达、现行文档/历史归档分类边界与已移除文档守卫 |

`tools/lint_ui.mjs` 扫描 `pages/`、`view/`、`common/Theme.ets`。历史令牌债登记在 `tools/lint_ui_baseline.json`；门禁阻断新增违规，不宣称历史债为零。`--write-baseline` 仅在明确评审后使用。

> `scripts/ci.sh` 当前直接列出部分 Node 守卫，不包含 `update-check` / `player-options`；完整 Node 回归仍以 `npm run check` 为准。

## 2. ArkTS / 构建门禁

- `devecocli check arkts`：当前 64 个 `.ets` 文件，最近结果 `0 error`；warning 不等同于通过证明，新增 warning 需单独审查。
- `devecocli build`：生成 `MrdsApp/entry/build/default/outputs/default/entry-default-signed.hap`；debug 包只用于真机验证，不进入 `dist/` 或 Release。
- `bash scripts/ci.sh`：缺少 `devecocli` 直接失败，不静默跳过；不自动修改源码。
- 正式发布仍须按 [RELEASE.md](RELEASE.md) 指定非 default release 签名配置、校验 HAP manifest/签名/摘要。

## 3. 线路与远程配置验证

- 离线：`node tests/route-config.test.mjs` 验签 `tests/fixtures/routes.signed.json`（或以 `ROUTE_SNAPSHOT_UNDER_TEST` 指向工作流刚签出的文件）；篡改 payload/signature 必须失败。
- 控制面：`node scripts/monitor_routes.mjs --in route-seeds.json --out tmp/route-snapshot.json` 处理 CloudFront PoW/跳板、解析发布页双线路、跟随入口发现全部已验证候选；无变化退出码 10，失败退出码 1 且不写快照。
- Actions：`Route Control Snapshot` 每 10 分钟与种子变更触发；有变化才要求 Secret、签名、验证并提交 `routes.json` 到 `route-data` 分支，不改种子。
- 真机：设置页「同步」强制刷新签名快照并重新本地并发探测；只有本轮探测成功才切换。正式源不可达时保留最后可用快照；无候选时应急解析内置发布页，不改远程快照。
- 设置页应分别显示「页面解析规则 · 列表 / 详情 / 搜索 · 内置 v8 · 随应用版本更新」与「线路清单 #序号 · 来源简称 · 可用候选 N 条」。两套版本独立。

## 4. 真机必测清单

设备：HUAWEI Mate 60 Pro / HarmonyOS API 26；不同版本发布前至少覆盖：

1. 安装/覆盖安装、启动前台、首页加载、短视频流选择与播放回归。
2. 设置 → 自动获取最新地址：验证配置刷新、当前线路重绘、持久化值、失败回退与提示。
3. 收藏/稍后再看/历史/搜索、详情正文与评论、播放器手势/横竖屏/续播/离线页面冒烟。
4. 隐私遮罩开关、后台/最近任务/回前台恢复与权限说明页面。
5. 记录设备、系统构建、构建模式、版本号、关键日志与结果；截图若含站点内容只留本机、不入库。

## 5. 当前已知缺口

- DevEco Studio Profiler（Network 五阶段、Time/ArkTS 调用栈、Frame）未取得；`devecocli profiler` 缺少 Command Line Tools。
- release 在线播放多视频/弱网稳定样本尚未取得；M3 前必须在候选构建上重新做 A/B。
- 弱网视频、60 秒滚动帧率、内存/RSS 曲线与 `205816` 离线大文件回归仍待专项补齐。
- Node 解析 fixtures 不等同于 ArkTS 生产逻辑逐分支验证；运行时/组件级自动化仍需继续补强。

历史版本的真机记录与基线已归档到 [archive/README.md](archive/README.md)；当前性能门槛见 [PERF-OPTIMIZATION-PLAN-2026-12-27.md](PERF-OPTIMIZATION-PLAN-2026-12-27.md) 与 [PERF-M0-BASELINE-2026-12-27.md](PERF-M0-BASELINE-2026-12-27.md)。
