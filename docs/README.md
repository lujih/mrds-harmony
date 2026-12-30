# 文档索引

> 公开 Releases 最新为 **v1.9.4 / versionCode 1000041**，修复移除 `GET_NETWORK_INFO` 导致系统下载器无法识别网络类型、默认仅 Wi-Fi 下「缓存到本机」提示下载中断的问题，并同步更新隐私政策与权限说明。发布事实以根 [CHANGELOG.md](../CHANGELOG.md) 与 [RELEASE.md](RELEASE.md) 为准。
>
> 本页只列**现行文档**。1.8.x 及更早的版本记录、旧审查、历史计划与设计调研已统一移入 [archive/](archive/README.md)，只作历史证据，不作为当前实现或操作依据。

## 现行文档（改代码时同步维护）

| 文档 | 内容 |
| --- | --- |
| [../README.md](../README.md) | 项目入口：功能、兼容性、源码运行、隐私、文档入口（下载统一指向 GitHub Releases） |
| [../DESIGN.md](../DESIGN.md) | 当前设计规范（令牌、组件、状态、播放器与响应式边界） |
| [../ROADMAP.md](../ROADMAP.md) | 仅保留当前未完成事项与验收条件 |
| [../CHANGELOG.md](../CHANGELOG.md) | 已发布版本净变化与 Unreleased 待发布内容 |
| [ROUTE-CONFIG.md](ROUTE-CONFIG.md) | 线路控制面：人工发布页种子、Actions 候选池发现/签名、route-data 分支、客户端本地延迟优选与应急降级 |
| [TESTING.md](TESTING.md) | 当前测试入口、Node 回归、ArkTS 检查、真机验证与发布门禁 |
| [RELEASE.md](RELEASE.md) | 版本真源、release 构建/签名、版本不可变规则与 GitHub Release 流程 |
| [REMEDIATION-PLAN-2026-12-29.md](REMEDIATION-PLAN-2026-12-29.md) | 第 1 批入口层审查修复计划：发布决策、工作包、验收矩阵与上架准入 |
| [ui-lint.md](ui-lint.md) | UI 令牌门禁与历史债基线说明 |
| [DEV-PITFALLS.md](DEV-PITFALLS.md) | 开发踩坑与回归注意事项 |
| [PERF-OPTIMIZATION-PLAN-2026-12-27.md](PERF-OPTIMIZATION-PLAN-2026-12-27.md) | 性能优化计划：M0 已收口，M1 待启动；M2/M3 启动前需补基线缺口 |
| [PERF-M0-BASELINE-2026-12-27.md](PERF-M0-BASELINE-2026-12-27.md) | M0 基线：release 冷启动 12 样本、图像/播放试点、已知缺口与冻结门槛 |
| [SHORT-VIDEO-FLOW.md](SHORT-VIDEO-FLOW.md) | 短视频流（v1.9.0）：入口、Swiper 索引驱动、预加载/循环、播放面与评论弹层 |
| [UIUX-FIXES-2026-12-28.md](UIUX-FIXES-2026-12-28.md) | UI/UX 审查修复（v1.9.0）：字号、触控热区、对比度、无障碍与播放器引导 |
| [TABLET-UIUX.md](TABLET-UIUX.md) | 平板端 UI/UX 设计规范（2026-12-29，待发布）：compact/medium/wide 三档断点与内容宽、96vp 侧边导航、横向头条/4 列频道/双列推荐/我的双栏/短视频 600vp 舞台、阅读宽 800 与 MatePad Air 模拟器验证记录 |
| [PHONE-UIUX-2026-12-29.md](PHONE-UIUX-2026-12-29.md) | 手机端 UI/UX 审查与打磨（Mate 60 Pro 模拟器）：短视频亮背景文字可读性、隐私章节胶囊对比度、设置副标孤字、播放器重播/加载底衬修复与验证记录 |
| [../THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md) | 第三方许可、系统能力与参考项目致谢 |

视觉资源位于 [assets/](assets/)；其中 `readme-banner.png` 供根 README 使用。

## 历史归档

- [archive/README.md](archive/README.md)：按 **releases / audits / plans / design-history / notes** 分类的完整归档索引。
- [archive/CHANGELOG-historical.md](archive/CHANGELOG-historical.md)：1.7.0 之前的历史变更记录。

归档文档冻结为当时的快照，不随当前版本回写。若历史文档与现行源码、`DESIGN.md`、`TESTING.md`、`ROUTE-CONFIG.md` 冲突，一律以现行文档和源码为准。

## 文档维护约定

1. 新功能的当前说明放在 `docs/` 根目录，并同步更新本页与相关根文档。
2. 版本迭代后，上一版本的实现日记、审查报告和一次性计划移入 `docs/archive/` 对应分类；主索引只保留仍指导当前开发的内容。
3. 历史上“待修复/本地未发布/当时最新”等表述保持原样，仅作为时间点证据，不代表当前状态。
4. 删除文档前先迁移仍有效的信息；重定向占位页和含悬空链接且已被替代的文档不保留。
5. 移动或重命名文档后必须修复全仓 Markdown 相对链接。

## 许可

根 [LICENSE](../LICENSE) 为 GNU GPL-3.0。v1.8.0 工作树已删除旧 vendored `ui_video`/`ui_base` 与对应 ISC 文件；历史 tag `v1.7.1` 内仍保留当时签发的 ISC 声明。
