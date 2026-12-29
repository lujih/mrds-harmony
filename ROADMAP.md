# MrdsApp 路线图

> 基线：v1.9.0 / versionCode 1000037，另含尚未发布的远程线路配置与页面解析规则职责拆分。
> 本文件只保留**当前未完成事项与验收口径**；已完成版本见 [CHANGELOG.md](CHANGELOG.md)，旧计划/审查统一在 [docs/archive/README.md](docs/archive/README.md)。

## P0：下一版本发布前

1. **发布线路控制面与规则拆分**
   - 递增 `versionCode` 与 `versionName`，同步 `AppScope/app.json5`、`SiteConfig.APP_VERSION_CODE / APP_VERSION`、`package.json` 与 `version.json`。
   - 在 GitHub 仓库配置 `MRDS_ROUTE_SIGNING_KEY`，手动跑通 `Route Control Snapshot`，确认 `route-data` 分支生成签名候选池快照且 10 分钟级自动更新可用。
   - 验收：release HAP 通过 `verify-app`；真机启动显示 `线路清单 #序号 · 远程简称` 与 `页面解析规则 v8`；本地候选池可并发探测并选最快；发布页失效时修改 `route-seeds.json` 即可恢复且无需发版；旧 v1.9.0 用户获得升级提示。
   - 依据：[docs/ROUTE-CONFIG.md](docs/ROUTE-CONFIG.md)、[docs/RELEASE.md](docs/RELEASE.md)。

2. **M1 首屏缓存与提前请求**
   - 按 [PERF-OPTIMIZATION-PLAN-2026-12-27.md](docs/PERF-OPTIMIZATION-PLAN-2026-12-27.md) 实施缓存优先与提前请求。
   - 验收：同一候选构建 A/B 中，有缓存时首内容 P95 ≤ 无缓存对照的 75%；无缓存路径 P95 不劣于对照 5%；首页逻辑请求双发为 0；弱网/刷新失败不清空旧列表。

## P1：M2/M3 启动前必须补齐

- **Profiler 基线**：当前缺少 DevEco Command Line Tools，Network 五阶段、Time/ArkTS 调用栈、Frame 采样未取得；须在 M2 帧率优化与 M3 播放策略前补齐。
- **在线播放基线**：release 多视频与弱网样本尚未稳定取得；M3 必须在候选构建上重做控制/实验 A/B，不能用 debug 单样本替代。
- **图片下载去重与预算**：M2 先补同 URL 下载级合并，再按可见区预取；维持 64 MB 内存 LRU / 128 MB 磁盘预算并记录 RSS/命中率。
- **长列表专项**：补 60 秒滚动丢帧、内存曲线与 `cachedCount` 2/3/4 对比；以“丢帧 → 内存 → 首屏”顺序择优。
- **离线安全回归**：保留 `205816` 等大文件/多视频离线回归；仅作内存安全，不用来替代在线缓冲验收。

## P2：质量与产品能力

- **自动化**：继续补 ArkTS 运行时/组件行为测试与纯模块抽取，Node fixtures 只作为解析回归，不冒充生产 ArkTS 全分支验证。
- **页面解析规则**：当前仍随客户端版本发布；若未来启用远程页面规则，必须另行实现签名、版本单调、长度/复杂度限制与回滚，不能复用线路配置的签名信任越权扩展。
- **产品能力评审**：画中画、AVSession/后台音频、字幕/多音轨/HDR/投屏、国际化与多端布局矩阵按独立需求评审，未实现前不作承诺。
- **发布证书**：公开 HAP 仍使用维护者调试证书签名；取得正式发布证书后按发布流程升级签名，不重打历史版本。

## 当前验证纪律

- 任何性能优化同时报告收益、回归和失败样本；验收门槛以计划第 4.4 节冻结口径与 [M0 基线](docs/PERF-M0-BASELINE-2026-12-27.md) 为准。
- 当前测试入口与设备验证矩阵见 [docs/TESTING.md](docs/TESTING.md)。
