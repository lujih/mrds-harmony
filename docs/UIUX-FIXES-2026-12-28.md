# UI/UX 审查问题修复记录（2026-12-28）

> 基线：v1.8.11（1000036，未发布开发版）。本工作树已先同步主工作区的 v1.8.11 工作快照，以下修复都落在当前工作树；没有修改主工作区，也没有提升版本号。
>
> 完整审查报告与问题证据：`.uiux-review/UIUX-REVIEW-v1.8.11.md`（v1.8.11 before 基线）；问题跟踪表：`.uiux-review/ISSUES.csv`。

## 修复清单（按审查 ID）

| ID | 状态 | 修复 |
| --- | --- | --- |
| P0-01 字号封顶/小字 | ✅ | 移除全部 **82 处** `maxFontScale` 封顶；重设字阶：正文 16、辅助 13–14、功能最小 12，新增 `fsCaption/fsDisplay/fsLead` 等令牌；100 处字面量 `.fontSize(数字)` 全部迁移为令牌；标题/副标允许换行和 `minHeight` 自增高；`DESIGN.md` 同步更新。 |
| P0-02 触控热区 | ✅（静态+部分真机） | 首页搜索、RoundBackButton、详情返回/更多使用 48vp `responseRegion`；搜索榜单/历史、离线筛选/批量/任务、诊断、评论输入/发送、多视频切换、图片加载、列表清空、隐私章节、播放器控件与年龄门等统一到 ≥48vp；小宽度文字动作补 `minWidth: 48`；离线批量改 2×2。 |
| P0-03 对比度 | ✅（按令牌计算） | `faint #827C72 → #958E84`（surface 5.67:1、raised 5.24:1）；新增 `lineStrong #6B6B76`（ground/surface/raised 3.76/3.49/3.22:1）与 `Light.glassLineStrong`；搜索/评论/设置输入框改高对比边界并增加聚焦态；评论子回复正文 9fp → 14fp。 |
| P0-04 伪热搜/假入口/频道排序 | ✅ | 搜索页改为「推荐搜索 / 编辑精选关键词」；删除按名次写死的热度条与「近 24 小时」「TRENDING」「完整榜单」；「全部推荐词/收起」成为真实可展开动作（10 个静态词）。频道页改为「频道 / 全部频道 · 固定目录」，移除序号、slug、重复「进入频道」；`SearchTab` 与 `CategoryTab` 增加源码契约。 |
| P1-01 破坏性操作确认 | ✅ | 离线页新增 `confirmClearCompleted()` 确认弹窗；诊断页新增 `confirmClear()` 确认弹窗；与单条删除/设置清理规则一致。 |
| P1-02 页头与信息架构 | ◐ 部分 | 搜索页改用统一 `PageMasthead`（对齐 8vp 偏移）、去掉自绘英文 kicker；频道/搜索去掉多余英文副标；删除搜索页重复的「按频道浏览」卡；搜索样式统一主 Tab 顶部基线。**滚动折叠页头未实施**（需为每个 Tab 增加滚动联动重构，见「剩余项」）。 |
| P1-03 频道目录噪音 | ✅ | 频道卡改为轻量目录：仅频道名 + chevron；`minHeight 64`、2 列手机 / 3 列宽屏断点；去掉 `rankOf`、slug、每格「进入频道」；内容宽度共享 `Layout` 680vp 约束。 |
| P1-04 屏幕朗读语义 | ✅（代码层） | 为内容行卡、频道卡、列表行、设置行、离线行、诊断按钮、评论、图集、相关推荐、隐私章节、返回/搜索/收藏/播放/静音/全屏/锁屏/跳过等补 `accessibilityRole`、`accessibilitySelected/Checked`、`accessibilityChecked`（switch）与完整文本；`NetImage` 新增 `alt`，正文/图集内容图有描述，装饰图隐藏；播放器进度具备可读的“进度 + 总时长”与操作说明，并新增 48vp 快进/快退 10 秒按钮。 |
| P1-05 播放器手势/减弱动效 | ✅（引导/快进快退已真机复验；减弱动效仅代码层） | 首次进入展示 `playerGuide()`（单击/双击/中央键/竖滑/横滑/长按 2×/锁屏），Store 持久化 `playerGuideSeen`；设置面板可「查看全部手势说明」；提示补全长按 2× 并提升字号；新增 `Motion.duration()`（API 23+ 查询系统减弱动效）；续播条、列表/分类顶栏过渡、设置开关、详情顶栏动画均接入。真机复验中修复了引导层 `HitTestMode.Block` 导致“知道了”无法点击的问题（见下节）。 |
| P1-06 平板/大字号/窄屏 | ◐ 部分 | 新增 `common/Layout.ets`（680vp、sidePad）；Home/Search/Channel/Mine/Settings/Detail/Offline/Diag/About/Privacy/List/FeedList 全部接入宽屏侧边留白；频道 2/3 列断点；离线批量 2×2；固定 60/64 行高改 `minHeight` 并允许两行；列表顶栏/关键按钮随字号增长。**平板/折叠屏/1.3–2.0× 实机未验证**（模拟器仍无法启动，且真机被并发占用）。 |
| P1-07 详情/评论/图片 | ✅ | `CommentList` 改为随详情滚动自然展开的 Column（移除固定 520 高度内部 List）；子回复/作者/日期提升；展开回复整行 ≥48vp；评论输入/发送 48vp、14–15fp、聚焦态、可见无障碍标签；正文图片加载 48vp/14fp；多视频胶囊 48vp/14fp 并带选中语义。 |
| P1-08 计数/时间/错误态 | ✅ | FeedList 增加 `updatedAt` 并在成功刷新时写入；列表头改「已加载 N 条」「刷新于 HH:mm」；搜索头改「搜索结果 / 已加载 N 条」；抽出 `errorActions()` 供页脚与初始错误态共用（代理/重线/重试，均 ≥48vp、换行、高对比边界）；移除无功能的 EMPTY/ERROR 小标。 |
| P1-09 设计系统/门禁 | ✅ | `lint_ui.mjs` 新增 R7（`maxFontScale <1.5` 阻断）与 R8（Theme 外裸十六进制阻断，白名单仅 Theme/SiteService/EntryAbility/PlayerPage）；基线从 158/155 条收敛到 33 条唯一（50 次出现）；新增 7 条 UI/UX source contracts；审阅快照/版本统一为 v1.8.11，`npm run check` 与 `devecocli build` 均通过。 |
| P2-01 光晕/材质 | ✅ | 环境光晕朱砂 22%→14%、琥珀 9%→6%，并降低 `LightChrome` opacity/blur 进一步推远；`GlassPanel` 阴影半径 26→14、offsetY 10→4；阴影色降为极轻量；品牌柔影抽为 `Light.flameShadow`。 |
| P2-02 装饰噪音 | ✅ | 移除头条幽灵序号与重复「头条 TOP STORY」行；频道序号/slug/重复引导移除；搜索/频道/相关推荐去除多余英文副标；首页保留品牌 `DAILY ARENA` 刊头。 |
| P2-03 离线空态 | ✅ | 0 个任务时只显示简洁空态面板（不再先铺 0 值仪表盘与禁用工具）；overview/control 仅在有任务时显示；空态图标改 `SymIcon(chevron_down)`；批量动作 2×2；说明文字提升并去掉缩放封顶。 |
| P2-04 诊断页 | ✅ | `Diag.summary()` 拆出性能样本区；诊断页概览卡只展示用户可读摘要，性能样本折叠为「性能样本（累计）」展开区；事件/摘要字号提升；`首内容可见` 超过 2 分钟不再落库、长耗时自动转秒并标「异常偏大」；复制/清空按钮 ≥48vp。 |
| P2-05 减弱动效 | ✅ | 见 P1-05：新增 `common/Motion.ets` 并接入全部自绘 `.animation/.transition`。 |
| P2-06 搜索历史溢出/输入字号 | ✅ | 历史胶囊 `minHeight 48 / minWidth 48 / maxWidth 100%`，超长省略；搜索框输入 16fp、placeholder 15fp，聚焦边界加粗转朱砂浅档。 |
| P2-07 年龄门/隐私 | ✅ | 年龄门新增「查看隐私与合规摘要」（同意前可查看处理方式/权限/本机数据/18+ 声明）；主/次按钮去掉低倍缩放封顶并 ≥48vp；关于页行高 minHeight、允许两行，隐私章节索引胶囊 48vp。 |

## 修改文件（v1.8.11 基线之上）

- 新增：`MrdsApp/entry/src/main/ets/common/Motion.ets`、`common/Layout.ets`
- 设计令牌：`common/Theme.ets`、`DESIGN.md`
- 页面/组件：`pages/Index.ets`、`pages/CategoryPage.ets`、`pages/DetailPage.ets`、`pages/ListPage.ets`、`pages/SettingsPage.ets`、`pages/OfflineVideoPage.ets`、`pages/DiagPage.ets`、`pages/AboutPage.ets`、`pages/PrivacyPage.ets`、`pages/PlayerPage.ets`、`view/HomeTab.ets`、`view/PostCard.ets`、`view/SearchTab.ets`、`view/CategoryTab.ets`、`view/FeedList.ets`、`view/MineTab.ets`、`view/LightChrome.ets`、`view/PageMasthead.ets`、`view/NetImage.ets`、`view/CommentRow.ets`、`view/CommentList.ets`、`view/DetailComments.ets`、`view/DetailBody.ets`、`view/DetailGalleryStrip.ets`、`view/DetailRelated.ets`、`view/SettingsSwitchPill.ets`、`view/player/PlayerSettingsSheet.ets`
- 服务：`service/Diag.ets`、`service/Store.ets`
- 工具/测试：`tools/lint_ui.mjs`、`tools/lint_ui_baseline.json`、`tests/source_contracts.test.mjs`

## 验证结果

| 检查 | 结果 |
| --- | --- |
| `node tools/lint_ui.mjs` | PASS；61 个 `.ets`，新增违规 0；历史基线 33 条唯一（50 次出现），比修复前显著收缩 |
| `npm run check` | **exit 0**：parse / release / parser rules / comments / version consistency（unreleased，不校验 dist）/ update-check / player-options / source contracts / release guards 全部通过 |
| `devecocli check arkts --project MrdsApp` | **0 error**，32 条 warning（与修复前相同：INTERNET/PRIVACY_WINDOW/VIBRATE 权限静态提醒与框架异常提示，无新增） |
| `devecocli build` | BUILD SUCCESSFUL；`MrdsApp/entry/build/default/outputs/default/entry-default-signed.hap` |
| 真机安装 | `devecocli device app install ... --replace` 安装成功（HUAWEI Mate 60 Pro，debug HAP）；2026-12-28 09:26 安装初版修复，09:40 安装引导按钮修复后的重建版（2,812,722 bytes） |
| 真机 after 截图（09:26–09:42 复验，`.uiux-review/after/phone2/`） | `02-home-loaded.png` 首页（已加载 29 条 / 刷新于）；`03-channel.png` 频道固定目录 2 列；`04-search.png` 推荐搜索 + 全部推荐词，`05-search-expanded.png` 展开 10 个静态词，`06-search-results.png` 吃瓜搜索结果（已加载 30 条）；`07-mine.png` 我的页（v1.8.11 · 构建 1000036）；`11-offline-empty.png` 离线空态；`13-diag.png` 诊断页，`14-diag-confirm.png` 清空确认弹窗；`17-detail.png` 详情页；`20-comments.png` 评论区；`21-player.png` 首次手势引导；`28-player-controls2.png` 播放控制栏；`29-player-skip10.png` 点击快进 10 秒后时间推进 |
| 真机未复验 | 1.3×/1.6×/2.0× 系统字号、320vp、平板/折叠屏/分屏、TalkBack 屏幕朗读、系统减弱动效、横屏播放器底栏 98vp 预留。模拟器 `Mate 90 Pro` 仍以 `Emulator process exited with code 0 before startup was confirmed` 失败，且共享真机可能被并发使用；以上仍需在隔离设备补实机验收。 |

## 实机复验发现并修复的问题（2026-12-28 上午）

| 问题 | 现象 | 根因与修复 | 复验 |
| --- | --- | --- | --- |
| 播放器手势引导无法关闭 | 首次进入播放器弹出“播放操作”，连续点击“知道了”无反应，遮罩不消失 | 引导遮罩外层 `Column` 使用 `HitTestMode.Block`；ArkUI 文档明确该模式“自身响应触摸测试，阻塞子节点、兄弟节点和祖先节点的触摸测试”，按钮作为子节点收不到点击。改为 `HitTestMode.BLOCK_HIERARCHY`（API 20+：自身和子节点响应，阻止下层兄弟/父节点），并在 `tests/source_contracts.test.mjs` 增加断言防止回退 | 重建安装后重开播放器，点一次“知道了”即关闭并开始播放，控制栏正常显示；无引导复现 |

## 剩余项（建议下一轮）

1. **页头滚动折叠**（P1-02 尾部）：本轮已修正对齐/去重/占屏与搜索标题偏移，但四个主 Tab 的大刊头在滚动时仍固定显示；需要为 Home/Channel/Search/Mine 增加统一的滚动偏移回调与紧凑顶栏形态（同时处理 `FeedList.onScrollY` 与各页 Scroll/Grid 的滚动回调）。
2. **真机大字号/平板/TalkBack/减弱动效验证**：代码已铺开，但需在隔离设备上按 1.3×/1.6×/2.0×、320vp、MatePad/折叠屏实跑并截图回归；本轮没有伪造这些验证结果。
3. **播放器横屏/旋转的实机检查**：竖屏首次手势引导、中央快退/快进 10 秒按钮、进度与时间显示已在 Mate 60 Pro 复验；横屏/旋转时底栏 98vp 预留与设置面板侧边形态仍需在真机上确认不遮挡画面。
4. **残余设计债**：历史基线仍有 33 条唯一违规（主要是字距 `.letterSpacing(数字)` 20 余处、少量历史圆角/图标白名单），可在后续小步迁移到 `T.track*` 后继续收缩；`PlayerPage` 的 8 处播放器遮罩色值暂按媒体常量白名单保留。
