# 文档索引

> 公开 Releases 最新为 **`v1.9.0`（UI/UX 审查修复与短视频流）**；每个 Release 参考 Bika HarmonyOS 只上传一个版本化 HAP。`docs/deep-review-2026-12-14/` 保留修复前审查基线与 1.7.0/1.7.1 修复记录；播放器架构见 [PLAYER-1.8.0.md](PLAYER-1.8.0.md)，后续版本修复与站点适配见下方文档索引；历史内部日志、抓取截图和过时调研不随公开仓库分发。

## 当前文档（改代码时同步维护）

| 文档 | 内容 |
| --- | --- |
| [../README.md](../README.md) | 项目入口：开源声明、版本与下载、应用内检查更新、功能、限制、源码运行、隐私、致谢、许可 |
| [../DESIGN.md](../DESIGN.md) | 当前设计规范（令牌、组件、状态、可访问、多设备）与待办边界 |
| [../ROADMAP.md](../ROADMAP.md) | 仅未完成事项与验收标准 |
| [../CHANGELOG.md](../CHANGELOG.md) | 版本变化（公开最新 1.8.11；1.8.9 播放面板/隐私遮罩；1.8.8 详情性能/多视频离线；1.8.7 站点改版；1.8.6 下载中心；1.8.0 自研播放器；1.7.0 首个开源版本） |
| [PERF-OPTIMIZATION-PLAN-2026-12-27.md](PERF-OPTIMIZATION-PLAN-2026-12-27.md) | 性能优化计划：现状与官方文档依据、M0–M4 分阶段工作、验收门槛与回滚 |
| [PERF-M0-BASELINE-2026-12-27.md](PERF-M0-BASELINE-2026-12-27.md) | M0 收口基线：release 12 次冷进程、图像/播放试点、门槛依据与已知缺口 |
| [SITE-API-AUDIT-2026-12-25.md](SITE-API-AUDIT-2026-12-25.md) | 2026-12-25 站点接口审计：现行线路/后缀、可用 JSON API、解析适配结论与 P0/P1/P2 建议 |
| [ROUTE-CONFIG.md](ROUTE-CONFIG.md) | **线路远程配置与自愈（2026-12-29，待发布）**：签名 routes.json、最后可用配置、强制同步、动态内容域探测、监测工作流与密钥运维 |
| [../THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md) | 第三方许可、系统能力与参考项目致谢（v1.8.0 已移除旧 vendor） |
| [PLAYER-1.8.0.md](PLAYER-1.8.0.md) | **v1.8.0 自研 AVPlayer+XComponent 播放器（已发布）**：架构、交互、测试与 Mate 60 Pro 真机验收矩阵 |
| [PLAYER-1.8.1.md](PLAYER-1.8.1.md) | v1.8.1 播放器体验修复（历史）**：遮罩收紧、紧凑 HUD/按钮；其中系统音量整数档位方案已在 v1.8.2 纠正 |
| [PLAYER-1.8.2.md](PLAYER-1.8.2.md) | v1.8.2（历史）：AVPlayer 连续浮点、真实亮度起点与窗口回读；其中应用内独立音量/HUD目标值由 v1.8.3 完善 |
| [PLAYER-1.8.3.md](PLAYER-1.8.3.md) | v1.8.3（历史）：AVVolumePanel+AVPlayer复合音量、实际亮度；复合音量路线已由 v1.8.4 撤回 |
| [PLAYER-1.8.4.md](PLAYER-1.8.4.md) | **v1.8.4 当前公开最新**：两条独立音量路线、挂载常亮/退页固定-1、release构建与真机记录 |
| [UI-1.8.4.md](UI-1.8.4.md) | **v1.8.4 当前公开 UI修复**：详情续播条滑动隐藏/停止恢复；我的页/设置页按压泛白改用受控触摸态并显式清零 |
| [WARNINGS-1.8.5.md](WARNINGS-1.8.5.md) | **v1.8.5 当前公开最新 / 1000030**：ArkTS warning 71→9（异常处理59、deprecated onScroll 3已清理；保留9条已声明权限静态提醒）；已发布 |
| [PLAYER-1.8.5.md](PLAYER-1.8.5.md) | **v1.8.5 当前公开最新 播放器路线**：华为视频式右侧手势驱动 AVVolumePanel 真实系统档位、不叠加 AVPlayer.setVolume；左侧窗口亮度 HUD/缓存/退出-1；真机日志；待发布 |
| [UI-1.8.5.md](UI-1.8.5.md) | **v1.8.5 当前公开最新 播控UI/静音修复**：隐藏面板常驻挂载+真实系统静音/恢复上次档位；华为视频式无黑膜轻量悬浮层、无深色胶囊底、进度行40vp/操作行42vp更紧凑；原生快照与日志 |
| [PLAYER-LONGPRESS-1.8.5.md](PLAYER-LONGPRESS-1.8.5.md) | **v1.8.5 当前公开最新 长按倍速**：LongPressGesture 500ms临时2.0×、speedDone确认、onActionEnd/Cancel恢复用户原选倍速（真机1.5×→2.0×→1.5×）及紧凑HUD |
| [IMMERSIVE-MATERIAL-1.8.6.md](IMMERSIVE-MATERIAL-1.8.6.md) | **v1.8.6 当前公开最新 / 1000031**：应用级enable+能力分级MaterialPolicy；原生Toggle systemMaterial品牌降级；HDS底部页签保留IMMERSIVE+ADAPTIVE；功耗边界与真机日志 |
| [COMPAT-API20-1.8.6.md](COMPAT-API20-1.8.6.md) | **v1.8.6 当前公开最新 向下兼容整改**：compatible 6.0.0(20)保留target26；HDS页签/材质/AVDownloader/亮度版本守卫；不申请商店签名；旧系统真机与正式Release工具链仍待补齐 |
| [DOWNLOAD-REDESIGN-1.8.6.md](DOWNLOAD-REDESIGN-1.8.6.md) | **v1.8.6 当前公开最新 下载中心重构**：联网调研成熟离线做法+AVDownloaderManager官方约束；串行队列/Wi-Fi策略/暂停恢复/持久复制/应用内管理/离线播放；真机Wi-Fi限制与Beta源拒绝限制如实记录 |
| [SHORT-VIDEO-FLOW.md](SHORT-VIDEO-FLOW.md) | **短视频流（v1.9.0）**：中间「视频」页签入口、竖向 Swiper + 索引驱动、静默预加载/循环、自适应播放面、半屏评论弹层（含状态栏避让）、交互细节与真机验收记录 |
| [UIUX-FIXES-2026-12-28.md](UIUX-FIXES-2026-12-28.md) | **UI/UX 审查修复（v1.9.0）**：字号/触控热区/对比度/无障碍/播放器引导/宽屏等 P0–P2 修复与剩余实机验证项 |
| [TESTING.md](TESTING.md) | 测试入口、真实基线、更新检查/播放器行为测试、必跑真机清单 |
| [RELEASE.md](RELEASE.md) | 版本不可变、release 构建/签名、GitHub Release 发包步骤 |
| [distribution.md](distribution.md) | 发布流程已迁移到 RELEASE.md 的入口说明 |
| [ui-lint.md](ui-lint.md) | UI 令牌门禁与历史债基线说明 |
| [deep-review-2026-12-14/README.md](deep-review-2026-12-14/README.md) | 全量工程审查（修复前问题基线） |
| [deep-review-2026-12-14/FIXES-1.7.0.md](deep-review-2026-12-14/FIXES-1.7.0.md) | 1.7.0 已落地修复、验证结果、残余风险 |
| [deep-review-2026-12-14/DEVICE-TEST-1.7.0.md](deep-review-2026-12-14/DEVICE-TEST-1.7.0.md) | 1.7.0 Mate 60 Pro 真机记录与未覆盖清单 |
| [deep-review-2026-12-14/REFACTOR-player.md](deep-review-2026-12-14/REFACTOR-player.md) | 播放器/窗口/vendor 重构设计 |
| [deep-review-2026-12-14/REFACTOR-architecture.md](deep-review-2026-12-14/REFACTOR-architecture.md) | 启动/会话/HTTP/缓存/Store/离线重构设计 |
| [deep-review-2026-12-14/REFACTOR-ui-shell.md](deep-review-2026-12-14/REFACTOR-ui-shell.md) | UI 壳/图片/评论/可访问/响应式重构设计 |
| [deep-review-2026-12-14/REFACTOR-docs-and-quality.md](deep-review-2026-12-14/REFACTOR-docs-and-quality.md) | 文档真源/测试/发布门禁重构设计 |

> 审查/重构文档中的“待修复”条目是修复前基线；已在 1.7.0 落地且有验证的见 FIXES/CHANGELOG，未完成项见 ROADMAP。它们不是当前操作手册。

## 许可

根 [LICENSE](../LICENSE) 为 GNU GPL-3.0。v1.8.0 工作树已删除旧 vendored `ui_video`/`ui_base` 与对应 ISC 文件；历史 tag `v1.7.1` 内仍保留当时签发的 ISC 声明。
