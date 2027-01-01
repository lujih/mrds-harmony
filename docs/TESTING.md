# 测试与质量门禁（当前口径）

> 适用基线：v1.9.0 / versionCode 1000037，另含尚未发布的远程线路配置与页面解析规则 v8。这里只写当前仓库可执行的检查与明确缺口；未执行的项目不记作通过。

## 1. 本地入口

```powershell
npm test                         # 全部 Node 回归与契约测试
npm run check                    # UI 令牌门禁 + npm test
bash scripts/ci.sh               # Node 守卫子集 + ArkTS + UI 门禁 + debug 构建（需 devecocli）
cd MrdsApp
devecocli check arkts            # 71 个 .ets 文件，当前 0 error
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
| `tests/update-check.test.mjs` | 转译实际 `UpdateService.ets`，覆盖版本解析、RCP/HTTP 回退及授权失效后禁止继续回退 |
| `tests/player-options.test.mjs` | 转译实际 `PlayerOptions.ets`，6 项播放参数/手势/倍速测试 |
| `tests/memory-policy.test.mjs` | 转译实际 `MemoryPolicy.ets`，覆盖 API 24 前后 0~6 与未知内存级别的回收策略 |
| `tests/consent-store.test.mjs` | 转译实际 `ConsentStore.ets`，覆盖政策版本、持久化失败后的缓存失效与重读、并发串行化 |
| `tests/window-lifecycle.test.mjs` | 转译实际 `EntryAbility.ets`，故障注入取窗失败、启动中销毁、加载失败、监听注销与旧窗口回调隔离 |
| `tests/app-runtime.test.mjs` | 转译实际 `AppRuntime.ets`，覆盖窗口会话中止、首次线路快照触发探测与延迟任务会话校验 |
| `tests/store-init-guard.test.mjs` | 转译实际 `Store.ets`，验证窗口会话失效后不发布 `storeReady` |
| `tests/image-cache-maintenance.test.mjs` | 转译实际 `ImageLoader.ets`，验证连续写入超限回收与扫描期间并发写入补扫 |
| `tests/video-download-init.test.mjs` | 转译实际 `VideoDownloadService.ets`，验证管理器创建期间会话失效不注册监听且不发布就绪 |
| `tests/domain-resolver-guard.test.mjs` | 转译实际 `DomainResolver.ets`，验证等待旧解析与应急发布页期间授权失效即中止后续网络请求 |
| `tests/offline-auth-guard.test.mjs` | 转译实际 `OfflineService.ets`，验证离线队列授权失效后暂停且重新授权后从干净尝试恢复 |
| `tests/http-auth-guard.test.mjs` | 转译实际 `HttpClient.ets`，验证候选探测重试、3xx 跳转与网关页在授权失效后不再发请求 |
| `tests/site-service-guard.test.mjs` | 转译实际 `SiteService.ets`，验证线路回退循环中止、旧窗口 guard 不写入 `activeBase` |
| `tests/image-auth-guard.test.mjs` | 转译实际 `ImageLoader.ets`，验证普通封面/离线保存读盘、重试期间授权失效即停止且 in-flight 按窗口隔离 |
| `tests/video-restore-isolation.test.mjs` | 转译实际 `VideoDownloadService.ets`，验证旧窗口恢复完成任务或读取任务索引时不会删除/覆盖新窗口已保存任务 |
| `tests/source_contracts.test.mjs` | ArkTS 源码结构守卫：播放器、网络/线路、Store、隐私、UI、路由配置职责边界等 |
| `tests/remediation_contracts.test.mjs` | 2026-12-30 审查整改守卫：隐私同意门、Store 事务、下载策略回滚、窗口可见性、线路原子提交与日志脱敏 |
| `tests/store-transactions.test.mjs` | 转译实际 `Store.ets` + mock Preferences：14 项 Store 行为测试（写盘失败回滚、失败后队列继续、并发串行、批量删除单事务、损坏记录过滤、代理/线路原子提交与偏好先持久化后发布） |
| `tests/entry-lifecycle.test.mjs` | 转译实际 `EntryAbility.ets` + mock WindowStage/Window：13 项行为测试（`appForeground`/`windowVisible` 发布、PAUSED 全屏与分屏差异、HIDDEN/SHOWN 遮罩开合、隐私保护开关、快速切换只应用最终意图、前后台刷新条件、按保存回调引用解绑 Stage 与 avoidAreaChange、onWindowStageWillDestroy 先失效+Destroy 幂等兜底、销毁后挂起的 bootstrap 不写 storeReady/不加载页面、新 Stage 创建后旧 Stage 不能加载、启动日志不含线路地址、内存压力分级） |
| `tests/download-policy.test.mjs` | 转译实际 `VideoDownloadService.ets`（剥离 ArkUI 装饰器）+ mock `allowsCellularAccess`/fileIo：9 项下载策略与持久化行为测试（成功先应用后提交与异步持久化、失败回滚旧策略、开启仅 Wi-Fi 失败暂停任务、回滚也失败仍保留旧值、无管理器仍提交、设置写盘失败不影响已应用策略、任务快照只含纯字段无 `__ob_*` 内部键、正常任务行可恢复 status/progress/keyReady、缺 status 的旧代理记录按持久目录自愈为 completed） |
| `tests/image-cache-maintenance.test.mjs` | 转译实际 `ImageLoader.ets` + 内存文件系统：6 项图片磁盘缓存维护行为测试（init 后台校准、低于高水位写入不再扫描、超限按 mtime 淘汰到 112MB 低水位、估算越界触发校准、清理期间写入单飞合并并跟进一次、写盘失败不污染估算） |
| `tests/release_guards.test.mjs` | Release 文档、版本不可变与构建脚本门禁 |
| `tests/docs_links.test.mjs` | 全仓 Markdown 本地链接可达、现行文档/历史归档分类边界与已移除文档守卫 |

`tools/lint_ui.mjs` 扫描 `pages/`、`view/`、`common/Theme.ets`。历史令牌债登记在 `tools/lint_ui_baseline.json`；门禁阻断新增违规，不宣称历史债为零。`--write-baseline` 仅在明确评审后使用。

> `scripts/ci.sh` 当前直接列出部分 Node 守卫，不包含 `update-check` / `player-options`；完整 Node 回归仍以 `npm run check` 为准。

## 2. ArkTS / 构建门禁

- `devecocli check arkts`：当前 71 个 `.ets` 文件，最近结果 `0 error`；warning 不等同于通过证明，新增 warning 需单独审查。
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

## 4.1 真机验证记录（2026-12-31 审查整改包）

设备：HUAWEI Mate 60 Pro（192.168.3.198:39477），debug HAP（含隐私门、Store 事务、下载 V2/异步 I/O、密钥状态缓存）。以下为当日实测设备日志摘录，时间为设备日志时间。

- **后台播放暂停与隐私遮罩**：短视频播放中按 HOME 键，日志依次出现
  `window paused status=1 mask=true` → `privacy mask on (window paused)` → `privacy window mode=true` → `onBackground, diag flushed` → `privacy mask on (window hidden)`，约 70ms 后 `MrdsPlayer: state=paused`。
- **回前台恢复**：`device app start` 拉回后依次出现
  `onForeground` → `privacy mask off (window shown/resumed)` → `privacy window mode=false`，约 34ms 后 `MrdsPlayer: state=playing`。
- **下载实时进度**：详情页按钮文案 `下载中 41% · 37.0 MB · 2.8 MB/s` → 8 秒后 `下载中 90% · 107.5 MB · 8.5 MB/s` → 完成；设置页显示 `1 个已缓存 · 123.7 MB`；`[VDL] event task=1 raw=running` 事件持续到达。
- **离线页 V2 进度组件完成态**：显示 `已离线缓存 · 123.7 MB`，无“密钥缺失 / 密钥缺失，请重新下载”后缀。
- **离线播放（异步 m3u8/密钥定位 + 本地回环）**：
  `[LMS] start segments=66 local=66 key=16 endlist=yes` → `offline local playlist assigned http://127.0.0.1:40637/index.m3u8` → `[LMS] key served bytes=16` → `MrdsPlayer: prepared duration=406327 size=720x1280` → `MrdsPlayer: state=playing`。
- **仅 Wi-Fi 策略（应用层）**：离线页关闭开关后文案变为 `已关闭 · 允许使用蜂窝流量继续下载`，系统侧记录 `AVDownloaderManager: AllowsCellularAccess` 调用、应用记录 `[VDL] wifiOnly=false`；重新开启后恢复 `默认开启 · 蜂窝网络下不消耗流量`、`[VDL] wifiOnly=true`；期间无 `settings persist failed`。
- **图片缓存维护改动回归（00:47 构建）**：覆盖安装含 `ImageLoader` 估算/单飞清理改动的 debug 包后启动，首页正常渲染，`ImageSource: CreatePixelMap success` 连续出现；未见 `JSCrash`、`appfreeze`、`disk write fail`、`ImageLoader disk cache off`。
- **窗口生命周期加固回归（00:53 构建）**：覆盖安装含 Stage 代次 / 保存回调引用 / `onWindowStageWillDestroy` 改动的 debug 包，`first screen ok in 1853ms`；按 HOME 依次出现 `privacy mask on (window paused)` → `privacy window mode=true` → `onBackground, diag flushed` → `privacy mask on (window hidden)`；拉回前台出现 `onForeground` → `privacy mask off (window shown/resumed)` → `privacy window mode=false`；无 `JSCrash`、`appfreeze`、`Store.init failed`、`bootstrap failed`。
- **V2 任务索引序列化回归（发现并修复，01:04 构建）**：从设备拉取 `tasks.json` 发现任务被写成 `__ob_status/__ob_progress/__ob_size/__ob_error/__ob_keyReady` 等 V2 代理内部键，重启后完成态、进度、大小全部丢失，随后被当作排队任务重新下载并在 `finish` 失败（详情页显示“保存离线视频失败…”）。修复为 `serializeTasks()` 输出纯字段快照，并在 `load()` 对缺少合法 `status` 的记录按持久目录自愈。覆盖安装修复包后，`tasks.json` 被重写为 `"status":"completed","progress":1,"size":129709893,"error":"","keyReady":true,"taskId":""`，无 `__ob_*` 键；详情页恢复显示 `已离线缓存 · 123.7 MB`。

本次未覆盖（环境限制）：

- Wi-Fi ↔ 蜂窝真实切换与“仅 Wi-Fi”下的下载暂停未测：设备通过 Wi-Fi 无线调试连接，关闭 Wi-Fi 会断开测试通道。
- 离线页 V2 进度组件的“运行中”实时刷新未在设备上直接观察（下载从详情页发起）；完成态与详情页实时百分比已验证，运行态目前依赖结构守卫与 `@ObservedV2/@Trace` 编译检查。
- DevEco Profiler 未采集：本机只有 DevEco Studio，缺少 Command Line Tools（`devecocli profiler` 需要 `<CLT>/profiler/lib` 与 `tool/jre`）。
- 截图若含站点内容只留本机 `tmp/`，不入库。

## 5. 当前已知缺口

- DevEco Studio Profiler（Network 五阶段、Time/ArkTS 调用栈、Frame）未取得；`devecocli profiler` 缺少 Command Line Tools。
- release 在线播放多视频/弱网稳定样本尚未取得；M3 前必须在候选构建上重新做 A/B。
- 弱网视频、60 秒滚动帧率、内存/RSS 曲线与 `205816` 离线大文件回归仍待专项补齐。
- Node 解析 fixtures 不等同于 ArkTS 生产逻辑逐分支验证；已新增 Store / EntryAbility 的 Node 行为测试（`tests/store-transactions.test.mjs`、`tests/entry-lifecycle.test.mjs`），ArkUI 组件级渲染与真机帧率/内存自动化仍需继续补强。

历史版本的真机记录与基线已归档到 [archive/README.md](archive/README.md)；当前性能门槛见 [PERF-OPTIMIZATION-PLAN-2026-12-27.md](PERF-OPTIMIZATION-PLAN-2026-12-27.md) 与 [PERF-M0-BASELINE-2026-12-27.md](PERF-M0-BASELINE-2026-12-27.md)。
