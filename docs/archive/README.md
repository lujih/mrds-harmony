# 历史文档归档索引

> 这里保存已被后续版本替代、但仍具审计或决策背景价值的文档。
>
> **归档即冻结**：文中“当前/最新/待发布/未修复”等状态均指写作时间点，不作为现行实现、发布状态或操作手册；当前口径见 [../README.md](../README.md)。

## releases：版本实现与验收记录

- **v1.8.0**：[PLAYER-1.8.0.md](releases/PLAYER-1.8.0.md)（自研 AVPlayer + XComponent 首发架构与验收）。
- **v1.8.1**：[PLAYER-1.8.1.md](releases/PLAYER-1.8.1.md)。
- **v1.8.2**：[PLAYER-1.8.2.md](releases/PLAYER-1.8.2.md)。
- **v1.8.3**：[PLAYER-1.8.3.md](releases/PLAYER-1.8.3.md)（复合音量实验，后被 v1.8.4 撤回）。
- **v1.8.4**：[PLAYER-1.8.4.md](releases/PLAYER-1.8.4.md)、[UI-1.8.4.md](releases/UI-1.8.4.md)。
- **v1.8.5**：[PLAYER-1.8.5.md](releases/PLAYER-1.8.5.md)、[PLAYER-LONGPRESS-1.8.5.md](releases/PLAYER-LONGPRESS-1.8.5.md)、[UI-1.8.5.md](releases/UI-1.8.5.md)、[WARNINGS-1.8.5.md](releases/WARNINGS-1.8.5.md)。
- **v1.8.6**：[IMMERSIVE-MATERIAL-1.8.6.md](releases/IMMERSIVE-MATERIAL-1.8.6.md)、[COMPAT-API20-1.8.6.md](releases/COMPAT-API20-1.8.6.md)、[DOWNLOAD-REDESIGN-1.8.6.md](releases/DOWNLOAD-REDESIGN-1.8.6.md)。

## audits：审查、审计与性能采样

- **2026-11 初版审查**：[review-2026-11-03/README.md](audits/review-2026-11-03/README.md)（代码质量 / Harmony API / 站点抓取）。
- **第二轮审查**：`audits/review-round2/` 的 `code-quality.md`、`harmony-api.md`、`site-crawl.md`。
- **第三轮审查**：`audits/review-round3/` 的 `code-quality.md`、`harmony-api.md`、`site-crawl.md`。
- **第四轮审查**：`audits/review-round4/` 的 `code-quality.md`、`harmony-api.md`、`site-crawl.md`。
- **2026-12-14 全量深度审查**：[deep-review-2026-12-14/README.md](audits/deep-review-2026-12-14/README.md)、[FIXES-1.7.0.md](audits/deep-review-2026-12-14/FIXES-1.7.0.md)、[DEVICE-TEST-1.7.0.md](audits/deep-review-2026-12-14/DEVICE-TEST-1.7.0.md) 及四份 `REFACTOR-*.md`。
- **2026-11 UI 全面审计**：[ui-audit-2026-11/PLAN.md](audits/ui-audit-2026-11/PLAN.md)、`BACKLOG.md`、`STATUS-v210.md`、`media.md`、`system.md`、`visual.md`。
- **历史专项审计**：[architecture-audit.md](audits/architecture-audit.md)、[player-audit.md](audits/player-audit.md)、[HARMONYOS7-AUDIT-2026-12-18.md](audits/HARMONYOS7-AUDIT-2026-12-18.md)、[SITE-API-AUDIT-2026-12-25.md](audits/SITE-API-AUDIT-2026-12-25.md)。
- **旧性能采样**：[PERF-ANALYSIS-2026-12-21.docx](audits/PERF-ANALYSIS-2026-12-21.docx)、[PERF-FINDINGS-2026-12-22.md](audits/PERF-FINDINGS-2026-12-22.md)；现行基线改用 [PERF-M0-BASELINE-2026-12-27.md](../PERF-M0-BASELINE-2026-12-27.md)。

## plans：已结束的计划、交接与后续清单

- [DEV-PLAN-2026-12-27.md](plans/DEV-PLAN-2026-12-27.md)
- [HANDOFF-2026-12-21-site-update.md](plans/HANDOFF-2026-12-21-site-update.md)
- [next-steps.md](plans/next-steps.md)
- [remaining-work-plan.md](plans/remaining-work-plan.md)

现行未完成事项统一看根 [ROADMAP.md](../../ROADMAP.md) 与 [PERF-OPTIMIZATION-PLAN-2026-12-27.md](../PERF-OPTIMIZATION-PLAN-2026-12-27.md)。

## design-history：历史设计与技术选型

- [avplayer-checklist.md](design-history/avplayer-checklist.md)：旧 UIVideo 集成对照。
- [feed-lazy.md](design-history/feed-lazy.md)、[perf-stability.md](design-history/perf-stability.md)：早期列表与缓存稳定性方案。
- [hds-navigation-migration.md](design-history/hds-navigation-migration.md)、[settings-redesign.md](design-history/settings-redesign.md)、[ratio-adaptation.md](design-history/ratio-adaptation.md)：UI 迁移与页面重构记录。
- [player-cores.md](design-history/player-cores.md)、[player-gsy.md](design-history/player-gsy.md)：播放内核调研及已放弃的 GSY 路线。

## notes：旧版工程笔记

- [engineering.md](notes/engineering.md)、[features-and-compliance.md](notes/features-and-compliance.md)、[platform-and-player.md](notes/platform-and-player.md)、[site-adaptation.md](notes/site-adaptation.md)、[ui-design-log.md](notes/ui-design-log.md)。
- 这些笔记包含旧播放器选型、旧版本状态与已变化的线路信息；现行约束以源码、[../../DESIGN.md](../../DESIGN.md)、[../ROUTE-CONFIG.md](../ROUTE-CONFIG.md) 与 [../TESTING.md](../TESTING.md) 为准。

## historical changelog

- [CHANGELOG-historical.md](CHANGELOG-historical.md)：1.7.0 之前的历史变更。

## 已移除文档

- `distribution.md`：仅保留“已迁移到 RELEASE.md”的占位内容，已删除；发布流程统一见 [RELEASE.md](../RELEASE.md)。
- `ui-polish-log.md`：记录已被后续 UI/UX 重构替代，且引用不存在的 `SPEC-v3.md`，已删除；现行设计见 [../../DESIGN.md](../../DESIGN.md) 与 [UIUX-FIXES-2026-12-28.md](../UIUX-FIXES-2026-12-28.md)。
