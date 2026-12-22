# UI 全面审计与优化 · 汇总（2026-11）

三个只读审计智能体并行完成，共 **110 条**发现（visual 37 / media 28 / system 45）：

- 视觉：[visual.md](visual.md)（首页 / 视频 / 频道）
- 媒体：[media.md](media.md)（详情 / 播放器 / 图集 / 搜索）
- 系统：[system.md](system.md)（令牌 / 图标 / 无障碍 / 我的 / 设置）

## 本轮已修（构建通过 + 真机核对）

| 编号 | 严重度 | 问题 | 修复 |
| --- | --- | --- | --- |
| V-01 | P0 | 视频页错误/空态提示挂在 `Stack(BottomStart)` 底部，被 56vp 页签吞掉，失败时只见黑屏 | `VideoTab.ets` 错误态改为居中卡片（`NETWORK` kicker + 说明 + 描边「点击重试」），`margin bottom 120` 避开页签 |
| H-02 | P0 | 首页错误态「重试」是死按钮（无 `onClick`） | `FeedList.ets` 补 `onClick`，与「设置网络代理」「重新加载」行为一致 |
| H-01/H-03 | P1 | 骨架屏 `ink2` 压 `bg` 对比 1.06:1 几乎不可见；全宽 0.8 比例与真实头条（148×185）不同形 | 骨架全部换 `ink3`，头条骨架改为「148×185 图 + 右栏三行」结构 |
| M-01 | P0 | 全屏播放器默认「填充裁切」把 16:9 画面裁到只剩 26% | `playerFit` 默认改回 2（适应，不裁画面），仍保留手动切换与记忆 |
| M-02 | P0 | 图集打开时内联视频不停声 | 打开图集置 `inlinePaused=true`，关闭/下滑消失（`onDisappear`）复位 |
| M-05 | P1 | 拖进度条时 4s 自动隐藏不复位，控制条会中途消失 | 拖动 `Begin/Moving` 时 `resetHide()`，松手后重新计时 |
| M-06 | P1 | 搜索结果首条被渲染成 4:5 头条大卡（语义错误） | 搜索态不再渲染 Hero/分节头，改为「“kw” 的结果 · N 条」+ 行卡 |
| S-02 | P1 | 频道页序号 01–16 全朱砂（单屏 18 处，预算 ≤3） | 序号改 `C.dim`，朱砂回到「当前页签」等状态色 |
| S-08 | P1 | 「清除页面缓存」带 warn 色却零确认直接执行 | 新增 `confirmClearCache()` 二次确认，与清历史一致；保存代理降为次要色 |
| S-03 | P1 | 刊头字号分裂（32/26/34） | 频道/搜索/我的统一 `C.fsMasthead`（32） |
| S-01 | P1 | 169 次 `fontSize` 仅 23% 走令牌 | 批量收敛：`10→C.fsKicker`×37、`9.5→C.fsMicro`×8、`13→C.fsSub`×14 |
| A-02 | P1 | 「18+」合规文案 `#3F3C37` 对比度 1.82:1 几乎不可见 | 改 `C.muted`（4.6:1） |

## 待办（按投入产出排序）

1. **触达尺寸**（6 类 <48vp）：分节索引 20.6、立即同步 30、保存代理 42、空态返回 33.4、图集关闭 36、搜索清除 ≈15。图集关闭已加到 44，其余待改。
2. **`C.dim` 对比度裁决**：`#66625B`/`#08080A` = 3.30:1，却承载 9–10.5fp 小字（74 处）。建议提亮到 `#7E796F`（4.62:1），需设计拍板。
3. **设置页朱砂 7 处**：索引下划线 + 立即同步 + 清除类 warn 之外仍有冗余，可再收敛 3 处。
4. **分节索引条滚动同步**：`activeSec` 只在点击时更新，无 `onScroll`。
5. **图标收尾**：14 处位图图标仍在（PlayerPage 5、DetailPage 2、VideoPlayer 2、NetImage 2 等），且 `SymIcon` 缺尺寸/字重令牌（7 档尺寸、3 档字重）。
6. **字体缩放**：全仓无 `maxFontScale`，1.53× 起 60/64 高行会裁切。
7. **字号残余**：仍有 11/18/26/34 等越界值；`bodyLine 29` vs SPEC 26。

## 说明

- 审计全程只读，未改 `MrdsApp/**`；本轮代码修改由 lead 在审计后统一实施。
- 媒体审计对「适应/拉伸」映射的判断有误：SDK 定义 `FIT=0`（拉伸铺满）、`FIT_CROP=1`（填充裁切）、`SCALED_ASPECT=2`（保持比例留黑边），代码文案与枚举一致，**未做改动**。

---

## 第二轮（按 PLAN 待办推进）

**先查了官方文档**：
- 触摸热区 `responseRegion` 与「API 26 起 Button/Toggle/Select/Chip 默认最小热区 32vp」——本轮用**显式高度**而非热区补丁，保证视觉与触达一致。
- `Scroll.onDidScroll(xOffset, yOffset, scrollState)`（API 12+，`onScroll` 已不推荐）——用于分节索引跟随滚动。
- 系统符号目录（`sysResource.js` 实查 4042 个符号）：`flame / pause / lock / arrow_counterclockwise / arrow_up_left_and_arrow_down_right / chevron_left / share` 等确认存在后才替换。

| 项 | 处理 |
| --- | --- |
| 对比度 | `C.dim` `#66625B` → **`#7E796F`**（对 `#08080A` **4.55:1**，达 WCAG AA）；76 处灰字整体提亮 |
| 字号收敛 | 47 处：`11→fsSub`、`9/8.5→fsMicro`、`15/14→fsBodySm`、`18→fsTitle`、`34→fsMasthead`；`bodyLine 29→26` 对齐 SPEC |
| 位图图标 | 12 处 `Image($r('app.media.ic_*'))` → `SymIcon(sys.symbol.*)`：搜/播/暂停/火/锁/返回/旋转/全屏/分享/心；删除未使用的 `ActionPill` 引入 |
| 触达 | 设置分节索引 44 高、`立即同步` 44、`保存代理` 44、空态`重新加载` 44、图集关闭 44（上轮已改） |
| 索引跟随 | `Scroll.onDidScroll` + `secY` 计算 `activeSec`，滚动时高亮同步 |
| 朱砂收敛 | `立即同步` 改 `paper`；设置屏朱砂 7 → 2（索引下划线 + HDS 菜单） |

**验证**：`devecocli build` 通过；`check arkts` 39 文件 0 error；真机首页截图（`design/audit/v2-home.png`）确认字号/图标/灰字无回归。设置页与视频页的触摸/索引改动为纯增量属性，未在真机逐项截图（设备被占用）。

**仍未做**：`maxFontScale` 字体缩放保护（1.53× 起 60/64 高行会裁）、搜索清除按钮热区（`Search` 组件内部控件）、设置页剩余 2 处朱砂再评估。

---

## 第三轮（字体缩放 / 搜索 / 收尾）

**官方依据**：`Text.maxFontScale(scale)`（`component/text.d.ts:227`）；`Search` 的 `cancelButton({ style, icon: IconOptions{ size, color } })`（`component/search.d.ts:424/336`）；触摸热区与 `Scroll.onDidScroll` 见上一轮。

| 项 | 处理 |
| --- | --- |
| 字体缩放保护 | 对固定高度行加 `.maxFontScale(1.2)`：页签文字（56 高）、设置开关行/操作行/分节页签、收藏行标题、视频页标题。1.2× 内不裁切 |
| 搜索可点性 | `cancelButton` 图标 16→**22**，`searchButton` 字号 13→14；搜索发现页底部留白 24→44，滚到底不再贴页签 |
| 字号入档 | 视频页 16/12/10 → `fsTitle/fsSub/fsKicker` |
| 说明 | 搜索页提示文案位于折叠线下方属正常滚动内容，非裁切 |

**验证**：`devecocli build` 通过；真机搜索页截图 `design/audit/v3-search2.png`（清除键明显变大、字号入档、底部留白可滚到底）。

---

## 第四轮（收尾三项）

**官方依据**：Accessibility Kit 简介明确系统提供「高对比度文字 / 大字体」辅助能力，因此本应用需在 WCAG AA（4.5:1）之上留余量；触摸热区与 `Scroll.onDidScroll` 见前两轮。

| 项 | 处理 | 依据 |
| --- | --- | --- |
| 死资源清理 | 删除 **23 个** 无引用 `ic_*.svg` 与未使用的 `ActionPill.ets`（全仓引用检查：仅 `ic_share` 仍被 HDS 菜单使用） | 引用计数脚本逐个核对 |
| 朱砂文字对比 | 搜索键 `C.ember` → `C.accentSoft`：在 `ink3 (#15151A)` 上由 4.5:1（卡线）提到 **5.6:1** | WCAG AA + 高对比度模式余量 |
| 行高规范冲突 | 「关于」行 48 → **56** 统一（48 刚好卡在触达下限，系统字体放大后易误触），已回写 `design/SPEC-v3.md` §3.6 | 触摸热区文档 + 大字体能力 |

**验证**：`devecocli build` 通过（删资源后无引用错误）；真机搜索页 `design/audit/v4-search.png`、首页 `v4-home.png` 正常。

**剩余（非 UI 阻塞项）**：`maxFontScale` 只覆盖了固定高度行，正文类长文本仍跟随系统放大（属预期行为）；`ic_share` 因 HDS 标题栏菜单只接受位图类资源而保留。
