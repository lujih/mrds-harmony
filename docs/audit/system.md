# 每日大赛 · 设计令牌 / 图标体系 / 无障碍 · 系统级审计（只读）

- 审计对象：`MrdsApp/entry/src/main/ets`（ArkTS/ArkUI，API 26，HdsNavigation + HdsTabs + HdsSnackBar + SymbolGlyph）
- 基线：`design/SPEC-v3.md`（7 档字号 32/23/16/15/12/10.5/9；4pt 间距；0 圆角；无阴影无渐变压字；单朱砂 ≤3 处/屏；12 色封板）
- 证据来源：`common/Theme.ets`、`view/SymIcon.ets`、`view/MineTab.ets`、`pages/SettingsPage.ets`、`pages/ListPage.ets` 全文 + 全仓 grep（`app.media.ic_` / `borderRadius(` / `fontSize(` / `shadow(` / `linearGradient(`）
- 截图口径：`design/audit/current/mine.png`（1260×2720，按 1vp ≈ 3.25px 反推，屏幕 ≈388×837vp）
- **证据缺口**：`design/audit/current/` 下**没有 `settings.png`**（只有 home/home2/tab1/video/channels/detail/search/mine）。设置屏全部结论来自源码行号，无法与渲染结果对拍「值列对齐」；如需闭环，需补一张设置页截图（本轮不动设备，未抓）。
- 本轮只读：未改 `MrdsApp/**`，未动设备，未装依赖。

---

## 1. Top 5 问题（一句话结论）

1. **P0｜令牌层只是「建议」，字号系统实际由写死的 10 号字统治** —— 全仓 169 次 `fontSize` 调用里只有 **39 次（23%）** 走 `C.fs*` 常量；写死的 130 次里有 **93 次（71.5%）** 落在 7 档之外，其中 `fontSize(10)` 一家 38 处，与常量 `C.fsKicker = 10.5` 并存成「同一角色两个字号」。
2. **P0｜刊头字号四处分裂，且「我的」屏层级倒置** —— 首页 `C.fsMasthead`(32)、频道/搜索/我的写死 26、启动页 34；`MineTab.ets:91` 刊头 26 小于同屏书架大数字 32（`MineTab.ets:256`），截图 `mine.png` 中「08」视觉高度约为「我的」的 1.3 倍（84px vs 62px），第一眼读到的是条数而不是屏名。
3. **P1｜图标双轨：14 处位图图标仍在 7 个文件里跑，24 个 `ic_*.svg` 有 14 个是死资源** —— `PlayerPage`（全屏播放）用 PNG，`VideoTab`（竖滑播放）用 `sys.symbol.*`，同一套播放控制在两条路径上两套图标；且 `SymIcon` 没有尺寸/字重令牌，全仓散出 7 档尺寸、3 档字重。
4. **P1｜对比度：`#66625B` = 3.30:1 却承担 9–10.5fp 的小字（引用 74 次），`#3F3C37` = 1.82:1 承担合规文案** —— 后者在 `mine.png` 里「18+ · ADULTS ONLY」几乎不可见；WCAG AA 对小字要求 4.5:1，`#66625B` 连大字的 3.0:1 只是刚过线，而这个色号正是 SPEC 自己定的「三级文字」。
5. **P1｜设置屏的危险操作信号失真 + 触达不达标** —— 「清除页面缓存」带 `warn` 高亮（最重的危险色）却**零确认**直接执行，而「清除浏览历史/记录」有二次确认；同屏朱砂 6 处（预算 3）；分节索引条 20.6vp、立即同步 30vp、保存代理设置 42vp、列表空态返回 33.4vp、画廊关闭 36vp 全部低于 48vp。

---

## 2. 明细表

> 预估＝单人改动+自测。严重度：P0 阻断/体系性失效，P1 明显不一致或可达性不达标，P2 打磨项。

### 2.1 令牌漂移（T）

| ID | 严重度 | 位置 | 现象 | 证据（file:line） | 建议修复（最小代码片段） | 预估 |
| --- | --- | --- | --- | --- | --- | --- |
| T-01 | P0 | 全仓 | `fontSize(10)` 38 处与 `C.fsKicker`(10.5) 21 处并存：同一「分节/元信息」角色两个字号，且 10 不在 7 档内 | `Theme.ets:74`（10.5）；代表点 `MineTab.ets:217`、`MineTab.ets:267`、`MineTab.ets:312`、`SettingsPage.ets:121`、`SettingsPage.ets:129`、`SettingsPage.ets:146`、`SettingsPage.ets:207`、`SettingsPage.ets:259`、`SettingsPage.ets:383`、`SettingsPage.ets:566`、`PostCard.ets:171/175/178` | 38 处 `.fontSize(10)` → `.fontSize(C.fsKicker)`；若某处确需更小，改 `C.fsMicro`(9) 而不是新造 10 | 40m |
| T-02 | P0 | 全仓 | 写死字号 130 次中 93 次越界；实测档位 15 种（8.5/9/9.5/10/11/12/13/14/15/16/17/18/26/32/34），SPEC 只允许 7 种 | 分布：10×38、11×23、12×14、13×14、9×9、15×9、9.5×8、16×4、18×3、26×3、8.5×1、14×1、17×1、32×1、34×1；`grep -c 'fontSize([0-9]'` = 130 | 建 lint 白名单：只允许 `.fontSize(C.fs*)` 或 7 个字面值，CI 里 `grep -nE '\.fontSize\((?!32\|23\|16\|15\|12\|10\.5\|9\))'` 拦截 | 30m（加规则） |
| T-03 | P0 | 四处刊头 | 32 / 26 / 34 三种刊头：首页走常量、其余三屏写死 26、启动页 34 | `HomeTab.ets:48`(C.fsMasthead=32)｜`MineTab.ets:91`(26)｜`CategoryTab.ets:23`(26)｜`SearchTab.ets:43`(26)｜`Index.ets:175`(34) | 26 → `C.fsMasthead`；启动页 34 → `C.fsMasthead`（或为启动页新增 `C.fsSplash = 32` 并说明理由，别留 34） | 15m |
| T-04 | P1 | 分节头 | 「书架」用 12/700/字距 2，同一行英文「· SHELF」用 10.5：**同一行两种字号两种字重**，SPEC 规定分节统一 kicker 10.5/600 | `PostCard.ets:229-233`（label 12/700/ls2）vs `PostCard.ets:236-238`（en 10.5） | `Text(this.label).fontSize(C.fsKicker).fontWeight(FontWeight.Bold).letterSpacing(T.kickerTrack)`，字距 2 → `T.kickerTrack`(1.5) | 10m |
| T-05 | P1 | 字距 | 字距 14 档无令牌；其中 `1.2`（18 处）与 `1.4`（19 处）肉眼不可分却分两派；`T` 只给了 kicker/masthead 两条 | `letterSpacing` 实测值：-1.2/-0.8/-0.4/0.4/0.6/0.8/1/1.2/1.4/1.6/1.8/2/2.4/3/4；`Theme.ets:85-87` | `Theme.T` 补 `microTrack = 1.4`、`secTrack = 1.5`；把 1.2 与 1.4 收敛到 `T.kickerTrack`/`T.microTrack` | 40m |
| T-06 | P1 | 行高 | `T.bodyLine = 29`，SPEC body 行高 26；且 meta(18)/kicker(14) 两条行高根本没有令牌，13 处 `lineHeight()` 里 10 处写死 | `Theme.ets:93`(29)；写死：`MineTab.ets:218`(17)、`SettingsPage.ets:377`(22)、`SettingsPage.ets:384`(18)、`ListPage.ets:210`(21)、`SearchTab.ets:207`(18)、`Index.ets:190`(24)、`DetailPage.ets:489`(33/30)、`DetailPage.ets:550`(22)、`PrivacyPage.ets:78/92`(22) | `T.bodyLine` 29→26；补 `metaLine=18`、`kickerLine=14`；10 处写死改用令牌 | 30m |
| T-07 | P1 | 间距令牌 | `cardGap = 22` 明确违反 SPEC 1.2 的禁用值（22 在禁列），且**该常量 0 引用**——本仓 11 个令牌是死的：`cardGap/rowGap/blockGap/listBottom/tabBarH/radiusL/radiusM/radiusS/surfaceSoft/accentSoft/violet` | `Theme.ets:61`(22)、`:56`(12)、`:54`(32)、`:60`(84)、`:58`(56)、`:64-66`(0,0,0)、`:39/44/46`；引用数全部为 0（`grep -o 'C.cardGap' \| wc -l`=0） | 删掉 0 引用令牌或就地修正：`cardGap` 22→24；`radiusL/M/S` 保留为 0（防回归），其余按 SPEC 网格改为 4/8/12/16/20/24/32/40 并**被实际引用** | 30m |
| T-08 | P2 | 色板越界 | SPEC 封板 12 色，`Theme` 多出 3 个从未使用的色号（不算别名）；别名层又用 `accent/accentSoft/accentDeep/line/text/textSub/textDim` 把 12 色映射成 23 个字段，同一朱砂有 3 个名字 | `Theme.ets:39`(#1E1E24)、`:44`(#F2745F)、`:46`(#6C6C78)；别名 `:37-48` | 删除 `surfaceSoft/accentSoft/violet`；别名加 `@deprecated` 注释并停用，新代码只用 `C.ember` | 15m |
| T-09 | P1 | 对话框按钮 | 系统对话框按钮色写死 `'#9C978D'`/`'#E4442E'`，绕过 `C.muted`/`C.ember`（改令牌时这几处不会跟着变） | `SettingsPage.ets:455-456`、`:481`、`:518-519`；`ListPage.ets:68-69`、`:85-86` | `{ text: '取消', color: C.muted }`、`{ text: '清空', color: C.ember }` | 10m |
| T-10 | P1 | 旧身色残留 | 诊断弹窗按钮用 `#FF3D6E`（v2 的粉色强调，已废弃），与全站朱砂 `#E4442E` 不同色相 | `SettingsPage.ets:509`；同色号还散在 `SiteService.ets:31`、`:35`（20 个频道 `accent` 字段，全仓无消费点） | `color: C.ember`；`SiteService` 的 `accent` 字段删除或改为 `C.ember`，避免将来绑定后又多 20 个色 | 15m |
| T-11 | P1 | 圆角 | SPEC「全局 0 圆角」，实测 **19 处非 0 圆角**，集中在播放面 | `PlayerPage.ets:544`(16)、`:578`(20)、`:645`(36)、`:663`(12)、`:672`(14)、`:685`(2)、`:690`(2)、`:732`(14)、`:741`(14)、`:783`(16)、`:795`(16)；`VideoPlayer.ets:210`(10)、`:217`(37)；`VideoTab.ets:255`(8)、`:336`(20)、`:353`(14)、`:368`(20)、`:379`(20) | 逐处 `borderRadius(x)` → 删行或 `borderRadius(C.radiusM)`(0)；圆形按钮（645/217 的 36/37）改 0 后需补 1px 描边保形 | 1h |
| T-12 | P1 | 渐变压字 | SPEC「无彩色渐变压字」，3 处 `linearGradient`（均为黑色蒙版压字/压按钮） | `DetailPage.ets:767-770`（图集顶部 120 高黑渐变）、`PlayerPage.ets:628`、`PlayerPage.ets:759` | 保留 1 处可解释（播放器控件浮层），图集那处删掉改纯色 0.6 蒙版；其余改 `backgroundColor('#B0000000')` 实心块 | 30m |
| T-13 | P2 | 阴影 | **正面结论**：全仓 `shadow(` 0 处，符合 SPEC「无阴影」 | `grep -rn '\.shadow('` 无匹配 | 保持，并在 lint 中禁止 `.shadow(` | 0 |
| T-14 | P2 | 我的屏 | 单文件内 13 种字号（8.5/9/9.5/10/14/15/16/18/26/32 全写死，仅 0 处走 `C.fs*`） | `MineTab.ets:91,114,124,128,140,145,158,192,197,217,223,256,263,267,308,312` | 按 T-01/T-03 收敛；`8.5`→`C.fsMicro`(9)、`9.5`→`C.fsKicker`(10.5)、`14`/`18`→`C.fsTitle`/`C.fsHero` 择一 | 30m |

### 2.2 图标体系（IC）

| ID | 严重度 | 位置 | 现象 | 证据（file:line） | 建议修复（最小代码片段） | 预估 |
| --- | --- | --- | --- | --- | --- | --- |
| IC-01 | P1 | 7 文件 14 处 | 位图图标未换 `sys.symbol.*`（资源实为 `ic_*.svg`，非 PNG，但同样不可随主题/字重变化） | `DetailPage.ets:303`(ic_fullscreen)、`:606`(ic_share)｜`PlayerPage.ets:573`(ic_lock)、`:602`(ic_back)、`:615`(ic_lock)、`:637`(ic_play/ic_pause)、`:747`(ic_rotate)｜`ActionPill.ets:8`(ic_heart)｜`HomeTab.ets:69`(ic_search)｜`NetImage.ets:140`、`:176`(ic_fire)｜`VideoPlayer.ets:220`(ic_play)、`:241`(ic_play/ic_pause)｜`VideoTab.ets:325`(ic_fullscreen) | 逐个替换，例：`Image($r('app.media.ic_lock')).width(16).height(16).fillColor('#FFFFFF')` → `SymIcon({ glyph: $r('sys.symbol.lock'), glyphSize: 16, glyphColor: '#FFFFFF', glyphWeight: 500 })`；`ic_fire` 无对应符号，改 ember `micro` 角标文字。符号名以 API 26 符号表核对 | 1.5h |
| IC-02 | P1 | 资源目录 | 24 个 `ic_*.svg` 里 14 个已无引用，属于「换到一半的中间态」，后续极易被重新引回 | 已用：back/fire/fullscreen/heart/lock/pause/play/rotate/search/share（10）；未用：`ic_check`、`ic_chevron`、`ic_clock`、`ic_close`、`ic_external`、`ic_grid`、`ic_heart_fill`、`ic_home`、`ic_link`、`ic_refresh`、`ic_settings`、`ic_trash`、`ic_unlock`、`ic_user`（14） | IC-01 完成后删除这 14 个文件；`ic_heart_fill`/`ic_chevron` 已被 `sys.symbol.heart_fill`/`chevron_right` 取代 | 15m |
| IC-03 | P1 | `SymIcon` 调用点 | 无尺寸/字重令牌：12 处调用散出 **7 档尺寸**（10/13/16/17/20/24/26）、**3 档字重**（400/500/600）；`SymIcon` 默认 18/500 一次都没被用 | `SymIcon.ets:10-12`(默认 18/500)；尺寸：`PostCard.ets:88`(10)、`CategoryTab.ets:72`/`MineTab.ets:289,319`/`SettingsPage.ets:599`(13)、`DetailPage.ets:778`(16)、`DetailPage.ets:384`(16)、`DetailPage.ets:418,428`(17)、`Index.ets:130`(20)、`VideoTab.ets:300,310`(24)、`VideoTab.ets:285`(26) | `Theme` 补 `iconSm=14 / iconMd=17 / iconLg=24` 与 `iconW=500`；同角色同尺寸：`arrowshape_turn_up_right` 在 `DetailPage.ets:428`(17) 与 `VideoTab.ets:300`(24) 统一 | 45m |
| IC-04 | P2 | 详情操作块 | `ActionPill` 用 14×14 `Image` + 11fp 文字 + 44 高，与旁边同角色的 `SymIcon` 16/17fp 不同源 | `ActionPill.ets:8`(ic_heart)、`:15-16`(14×14)、`:19`(fontSize 11)、`:24`(height 44) | 接收 `glyph: Resource` 并内部改用 `SymIcon({ glyph, glyphSize: C.iconMd, glyphColor: ... })` | 20m |
| IC-05 | P1 | 同一控制两套图标 | 播放/暂停在竖滑页用 `sys.symbol`、在全屏页用位图；全屏在详情页用 `SymIcon`、在竖滑页用位图 | `VideoTab.ets:241`（Image ic_pause/ic_play）vs `PlayerPage.ets:637`（同 PNG）；`DetailPage.ets:303` 用 IC；`VideoTab.ets:325` 用 PNG（同为 ic_fullscreen 场景） | 以 `VideoTab` 为基准（已是 Symbol），把 `PlayerPage`/`VideoPlayer` 全量改 Symbol，先改 `ic_play/ic_pause`（最高频） | 30m |

### 2.3 无障碍（A）

| ID | 严重度 | 位置 | 现象 | 证据（file:line / 计算值） | 建议修复（最小代码片段） | 预估 |
| --- | --- | --- | --- | --- | --- | --- |
| A-01 | P0 | 全仓次级文案 | `#66625B` 在 `#08080A` 上 **3.30:1**，却用于 9–10.5fp 小字（引用 74 次）：AA 要求 4.5:1，实测差 1.2 | `Theme.ets:25`；`MineTab.ets:103,130,160,194,220,269,314`；`SettingsPage.ets:123,160,209,568`；`PostCard.ets:173,180,186,238` | 小字改 `C.muted`：`.fontColor(C.dim)` → `.fontColor(C.muted)`（6.88:1）；`C.dim` 只留装饰（分隔线/角标）。**注：这是 SPEC 自身的缺陷，需先裁决色板**（见 §4.4） | 1h（全仓扫） |
| A-02 | P1 | 我的·页脚 | `#3F3C37` 在 `#08080A` 上 **1.82:1**，用于合规文案「18+ · ADULTS ONLY」9fp；截图里几乎不可见 | `MineTab.ets:222-226`（fontSize 9 + `#3F3C37`）；`mine.png` y≈2340 | `.fontColor('#3F3C37')` → `.fontColor(C.dim)`（3.30:1）或 `C.muted`（6.88:1，合规文案建议后者） | 5m |
| A-03 | P1 | 5 处可点元素 | 触达高度 <48vp：分节索引 20.6vp、立即同步 30vp、保存代理设置 42vp、列表空态返回 33.4vp、画廊关闭 36vp | `SettingsPage.ets:538-555`（9fp 行盒 12.6+space 6+2=**20.6**）、`:128-136`（10fp≈14+8+8=**30**）、`:258-269`（14+12+16=**42**）、`ListPage.ets:110-118`（11fp≈15.4+16+2=**33.4**）、`DetailPage.ets:778-780`（16+10+10=**36**） | 统一给命中区补高：`.height(48).justifyContent(FlexAlign.Center)`；`secTab` 加 `.padding({ top: 14, bottom: 14 })` 且 `Row().height(2)` 不参与命中区 | 45m |
| A-04 | P1 | 设置·开关行 | 行高 60 但**整行不可点**，唯一命中区是 40×24 的 `Toggle` 本体 | `SettingsPage.ets:558-583`（`Row().height(60)`，`onClick` 只挂在 `Toggle` 上）；`:214-219` 同理 | 把 `Toggle` 换成受控展示，`:onChange` 提到 `Column`/`Row` 的 `.onClick` 上，命中区 100%×60 | 20m |
| A-05 | P2 | 收藏/历史列表 | 分隔点「·」用 `C.rule`(#24242A) 作文字色，对比 **1.30:1**——作为文字不可读（作为分隔符尚可） | `ListPage.ets:216-218`；`PostCard.ets:174-176` | 该「·」本就是装饰，保留但改 `.fontColor(C.rule)` → 用 `Divider` 或直接并进字符串；若要可读改 `C.dim` | 10m |
| A-06 | P0 | 全仓 | **无任何字体缩放约束**：`maxFontScale`/`minFontScale`/`followSystemFontScale` 全仓 0 处；字号用 fp（随系统缩放）、容器高度用 vp（不缩放）→ 放大后必然裁切 | `grep -rn 'fontScale\|followSystem'` 无匹配；固定高容器：`SettingsPage.ets:578`(60)、`:603`(56)、`MineTab.ets:292`(114)、`:322`(80)、`ListPage.ets:194-230`(64+28) | 给多行容器换 `constraintSize({ minHeight: 56 })` 取代 `.height(56)`；或在根组件统一 `.maxFontScale(1.3)`；破点见 §4.3 | 1.5h |
| A-07 | P1 | 朱砂文字 | `C.ember` 在 bg 上 **4.92:1**，AA 只余 0.42 余量；一旦落到 `ink3 #15151A` 上降到 **4.48:1** → 越线 | `Theme.ets:31`；ember 作文字：`SettingsPage.ets:131,148,179,261`、`MineTab.ets:99`、`Index.ets:139` | 朱砂文字只允许出现在 `C.bg` 上；`ink3`/`ink2` 面内的朱砂文字改 `C.paper` + ember 描边 | 20m |
| A-08 | P2 | 次要文字 | `#9C978D` **6.88:1**：AA 通过，AAA(7:1) 差 0.12——若目标是 AAA，需提亮到 ≈`#A6A197`（7.78:1） | `Theme.ets:23`；`mine.png` 版本号行 | 无强制项；若要 AAA 用 `#A6A197`（7.78:1） | 5m |

### 2.4 我的（M）

| ID | 严重度 | 位置 | 现象 | 证据（file:line） | 建议修复（最小代码片段） | 预估 |
| --- | --- | --- | --- | --- | --- | --- |
| M-01 | P0 | 刊头 vs 书架 | 层级倒置：刊头 26 < 书架数字 32；截图中「08」比「我的」更大，第一视觉落在条数上 | `MineTab.ets:91`(26) vs `:256`(32)；`mine.png`：数字高 ≈84px、刊头 ≈62px（@3.25px/vp） | 刊头 → `C.fsMasthead`(32)，书架数字 → `C.fsHero`(23)；即两行互换档位 | 10m |
| M-02 | P1 | 分节头 | `trailing: '2 项'` 是**写死的字符串**（指书架 2 行），与同行 08/09 的「条数」语义撞车，且不随数据变 | `MineTab.ets:171`；截图 `mine.png` y≈720 | 改语义化：`trailing: '收藏 + 历史'`，或 `trailing: (this.favCount + this.histCount).toString() + ' 条'` | 10m |
| M-03 | P1 | 管理入口 | 副标题「线路 / 播放 / 隐私 / 关于」漏了设置页实际有的「网络」「数据」两个分节（设置索引条是 5 段） | `MineTab.ets:185` vs `SettingsPage.ets:93-97`（线路/网络/播放/数据/关于） | `'线路 / 网络 / 播放 / 数据 / 关于'`——或直接去掉枚举，写「5 个分节」 | 5m |
| M-04 | P2 | 版本行 | 同一行左右两段用两个不同次级色：左侧 `C.dim`、右侧 `C.muted` | `MineTab.ets:194`(dim) vs `:199`(muted) | 两侧统一 `C.muted`（版本号是有效信息） | 5m |
| M-05 | P2 | 行高节奏 | 书架行 114 vs 管理行 80（差 42，非 4 的倍数，114 也不在 4pt 网格外例外里）；数字列宽 46 亦非网格值 | `MineTab.ets:292`(114)、`:322`(80)、`:255`(46)、`:172/183`(margin 34) | 114→112、80→80、46→48、margin 34→32；`46` 在两处 Builder 里必须同步改，否则 08/09 与「设置」左侧基线错位 | 15m |
| M-06 | P2 | 页脚 | 页脚三段（版本行 + 法律声明 + 18+）各占一块，且法律声明固定不滚动时会与内容区争夺高度 | `MineTab.ets:189-202`（版本）、`:214-228`（固定页脚） | 版本行并入固定页脚，减一块留白（SPEC 3.5 已提出同向要求） | 20m |

### 2.5 设置（S）

| ID | 严重度 | 位置 | 现象 | 证据（file:line） | 建议修复（最小代码片段） | 预估 |
| --- | --- | --- | --- | --- | --- | --- |
| S-01 | P1 | 整屏朱砂 | 单屏朱砂 ≥6 处（预算 3）：立即同步、线路序号、当前/备用、2 个 Toggle、保存代理设置、缓存进度条、索引条下划线 | `SettingsPage.ets:131`、`:148`、`:179`、`:215`、`:261`、`:321`、`:548`、`:574` | 只留「当前线路 + 主行动（立即同步）」为 ember；Toggle 选中改 `C.paper`，「保存代理设置」改描边按钮，进度条改 `C.paper` 1px | 40m |
| S-02 | P1 | 危险操作 | 「清除页面缓存」带 `danger=true`（warn 色 + 右侧「清除」标签）却**无二次确认**，直接执行；而「清除浏览历史/搜索记录」有确认——最重的视觉危险信号被用在最轻的操作上 | `SettingsPage.ets:341-348`（无 confirm）vs `:298-300`、`:301-303`（`confirmClear`）；对比 `:513-521` | 二选一：①`danger: false`（缓存可重建，不必红）；②补确认。最小改：`.clearCache` 前加 `confirmClear('页面缓存', false)` 复用现有方法 | 10m |
| S-03 | P1 | 分节索引条 | 索引条高亮**只在点击时更新**，滚动时不同步（`onScroll` 缺失）：滚到「关于」后索引条仍高亮「线路」 | `SettingsPage.ets:34`(activeSec)、`:36`(secY)、`:104`(Scroll 无 `onScroll`)、`:532-536`(jumpTo 才写 activeSec)、`:110-112/196-198/277-279/293-295/363-365`(只写 secY) | `Scroll(this.scroller).onScroll(() => { const y = this.scroller.currentOffset().yOffset; /* 取最后一个 secY<=y 的 index 赋给 activeSec */ })` | 40m |
| S-04 | P2 | 值重复 | 同一 `baseUrl` 在标题栏副标题和「线路」分节 trailing 各显示一次 | `SettingsPage.ets:408`(subTitle baseUrl) vs `:108`(trailing baseUrl) | 标题栏副标题改「5 个分节」或留空，值只出现在值列 | 5m |
| S-05 | P1 | 危险动作命名 | 同一动作两种叫法：「清空」（列表页标题栏）vs「清除浏览历史」（设置）；「清空」（搜索历史）vs「清除搜索记录」（设置） | `ListPage.ets:160`、`SearchTab.ets:174` vs `SettingsPage.ets:298`、`:301` | 统一为「清除 + 对象」，`ListPage.ets:158-160` 菜单 label 改「清除全部」 | 15m |
| S-06 | P1 | 输入框 | 代理输入框高 42 <48；`borderRadius(0)` 是对的但没走令牌 | `SettingsPage.ets:227`、`:240`；`:233`、`:246` | `.height(48)`；`.borderRadius(C.radiusS)` | 5m |
| S-07 | P2 | 行高 | `actionRow` 56、`switchRow` 60，SPEC 3.6 建议「关于」区 48；同屏三种行高（56/60/63）无规律 | `SettingsPage.ets:603`(56)、`:578`(60)、`:184`(63 由 14+14+35 推出) | 收敛为 56（开关行）/48（关于区），两档 | 20m |
| S-08 | P1 | 标题栏 | 线路检测菜单项在 `probing` 时 `isEnabled:false` 但文案只变「检测中」，`probeAll` 每轮串行 await 3 次探测，期间无进度指示，用户会重复点 | `SettingsPage.ets:409-419`；`:71-87` | `isEnabled` 已挡住重复点击，补一个 `Progress` 或把 label 改为 `检测中 2/3` | 20m |

### 2.6 收藏 / 历史（L）

| ID | 严重度 | 位置 | 现象 | 证据（file:line） | 建议修复（最小代码片段） | 预估 |
| --- | --- | --- | --- | --- | --- | --- |
| L-01 | P2 | 空态 | `EMPTY` 用 10fp + 字距 4（SPEC micro 9 / 0.16em≈1.44）；「返回」11fp 无令牌 | `ListPage.ets:103-106`、`:111` | `.fontSize(C.fsMicro).letterSpacing(T.microTrack)` | 5m |
| L-02 | P2 | 清空收藏 | 危险文案不一致：清空历史写了「操作不可恢复」，清空收藏只写「将移除全部收藏内容」，遗漏不可恢复提示 | `ListPage.ets:66` vs `:83` | `message: '将移除全部收藏内容，操作不可恢复。'` | 5m |
| L-03 | P2 | 行卡 | 标题 `fontSize(15)` + `lineHeight(21)` 写死，与 `T.titleLine`(22) 差 1vp；且 15fp 是 body 档却被用作 title 角色 | `ListPage.ets:205-210`；对照 `PostCard.ets:162-165`（`C.fsTitle`+`T.titleLine`） | `.fontSize(C.fsTitle).lineHeight(T.titleLine)` | 5m |
| L-04 | P2 | 删除按钮 | 「移除」11fp/字距 1.6，与 `C.fsMicro`(9/1.44) 和 `C.fsKicker`(10.5/1.5) 都不同；宽 68 达标 | `ListPage.ets:243-249` | `.fontSize(C.fsKicker).letterSpacing(T.kickerTrack)` | 5m |

---

## 3. 令牌清单：现有常量 vs SPEC

### 3.1 字号（SPEC 7 档 vs `Theme` 9 字段）

| SPEC 档 | 规格 | `Theme.ets` 字段 | 值 | 判定 |
| --- | --- | --- | --- | --- |
| display | 32 / 700 / -1.2 | `fsMasthead`(69) / `fsStat`(79) | 32 / 32 | 值 ✓；**两个字段同值**（重复）；字距 `T.mastheadTrack` = **-0.6**（87）≠ -1.2，-1.2 反而内联在 `MineTab.ets:258` |
| hero | 23 / 700 / 0 | `fsHero`(70) | 23 | ✓ |
| title | 16 / 600 / -0.1 | `fsTitle`(71) | 16 | 值 ✓；-0.1 无令牌（0 处使用 -0.1） |
| body | 15 / 400 / 0 | `fsBodySm`(78) | 15 | 值 ✓；命名是 `BodySm` 而非 body，语义倒挂 |
| body(重复) | — | `fsBody`(72) | **16** | ✗ 与 `fsTitle` 同值，`fsBody`/`fsTitle` 两名一值，7 档被实现成 9 字段 |
| meta | 12 / 400 / 0 | `fsSub`(73) | 12 | 值 ✓；命名 sub ≠ meta |
| kicker | 10.5 / 600 / 0.14em | `fsKicker`(74) + `T.kickerTrack`(85) | 10.5 / 1.5 | ✓（0.14em×10.5 = 1.47 ≈1.5）；但 **38 处写死 10 绕过它**（T-01） |
| micro | 9 / 600 / 0.16em | `fsMicro`(76) | 9 | 值 ✓；**无 microTrack 令牌**，实现散成 1.4/1.6/2/4（T-05） |

**结论**：7 档的「值」基本对，但 ①字段数与档位不一一对应（9 对 7，两组重复值）；②字距只覆盖 2 档；③字面值绕行率 55%（93/169）。

### 3.2 行高（SPEC：hero 31 / title 22 / body 26 / meta 18 / kicker 14）

| SPEC | `Theme.T` | 值 | 判定 |
| --- | --- | --- | --- |
| hero 31 | `heroLine`(91) | 31 | ✓ |
| title 22 | `titleLine`(89) | 22 | ✓ |
| body 26 | `bodyLine`(93) | **29** | ✗ 偏大 3 |
| meta 18 | — | 缺 | ✗（`SettingsPage.ets:384` 手写 18，`ListPage.ets:210` 手写 21，`PrivacyPage.ets:78/92` 手写 22） |
| kicker 14 | — | 缺 | ✗（`MineTab.ets:218` 手写 17，`SettingsPage.ets:377` 手写 22，`SearchTab.ets:207` 手写 18） |

### 3.3 间距（SPEC 网格 4/8/12/16/20/24/32/40；页边 20、分节 32、条目 16、行内 12）

| `Theme` 字段 | 值 | 4pt 网格 | 引用 | 判定 |
| --- | --- | --- | --- | --- |
| `pageH`(52) | 20 | ✓ | 38 | ✓ |
| `blockGap`(54) | 32 | ✓ | **0** | 死令牌（分节间距实际写死 26/30/34：`SettingsPage.ets:113,199,280,296,366`、`MineTab.ets:172,183`） |
| `rowGap`(56) | 12 | ✓ | **0** | 死令牌（行内实际 space: 2/5/7/10/14 混用） |
| `cardGap`(61) | **22** | ✗（22 在 SPEC 禁列） | **0** | ✗✗ 违规且未使用 |
| `tabBarH`(58) | 56 | 是 4 的倍数 | 0 | 可用（不在 SPEC 白名单，但导航必需） |
| `listBottom`(60) | 84 | 是 4 的倍数 | 0 | 死令牌 |
| `radiusL/M/S`(64-66) | 0 / 0 / 0 | — | **0** | 值对，但 19 处 `borderRadius(非0)` 绕过（T-11） |

**实测间距分布**（五份审计文件内）：`space:` 出现 2/4/5/6/7/8/10/12/14/16/20，其中 **非网格 2/5/6/7/10/14 共 12 处**（`MineTab` 8 处、`SettingsPage` 6 处、`ListPage` 2 处）；`padding/margin` 全仓出现 2/3/5/6/7/9/10/14/18/22/26/28/30/34/36/44/48/96，非网格值合计 80+ 处。

### 3.4 色板（SPEC 12 色封板）

| SPEC | `Theme` | 判定 |
| --- | --- | --- |
| 12 色 | 12 色全部存在且值一致（`Theme.ets:15-34`） | ✓ |
| 不得新增颜色 | 额外 3 色：`surfaceSoft #1E1E24`(39)、`accentSoft #F2745F`(44)、`violet #6C6C78`(46) | ✗ 全部 0 引用，纯负担 |
| — | 别名层 7 字段重复映射（`surface/surfaceHigh/text/textSub/textDim/accent/accentDeep/line/success`，37-48） | ✗ 同色多名，改令牌时易漏 |
| — | 代码内硬编码非令牌色：`#FFFFFF`(9 处)、`#3F3C37`(MineTab:225)、`#E7E3DB`(DetailPage:488)、`#FF3D6E`(SettingsPage:509)、`#B0B0BC`/`#BBBBBB`/`#CCCCCC`/`#99FFFFFF`/`#CCFFFFFF`(播放器浮层) | ✗ 播放器浮层的白系可接受（压在视频上），但 `#3F3C37`/`#E7E3DB`/`#FF3D6E` 属漂移 |

---

## 4. 无障碍结论

### 4.1 对比度（自行计算，WCAG 2.1 相对亮度公式，sRGB 分量线性化后 `(L1+0.05)/(L2+0.05)`）

| 前景 | 背景 | 比值 | 用途/位置 | AA 正文 4.5 | AA 大字 3.0 | 判定 |
| --- | --- | --- | --- | --- | --- | --- |
| `#F2EFE8` paper | `#08080A` | **17.43:1** | 主文字 | ✓ | ✓ | 优（AAA） |
| `#9C978D` muted | `#08080A` | **6.88:1** | 次要文字 | ✓ | ✓ | 通过；距 AAA(7.0) 差 0.12 || `#9C978D` muted | `#0E0E11` | 6.63:1 | ink2 卡内次要 | ✓ | ✓ | 通过 |
| `#66625B` dim | `#08080A` | **3.30:1** | 9–10.5fp 元信息（74 处引用） | **✗** | ✓ | **不达标**（A-01） |
| `#66625B` dim | `#15151A` | 3.00:1 | ink3 输入框占位 | ✗ | 临界 | 不达标 |
| `#3F3C37` | `#08080A` | **1.82:1** | 「18+ · ADULTS ONLY」9fp | ✗ | ✗ | **严重不达标**（A-02） |
| `#E4442E` ember | `#08080A` | **4.92:1** | 朱砂文字/状态 | ✓（余 0.42） | ✓ | 通过但余量极小 |
| `#E4442E` ember | `#15151A` | 4.48:1 | 若落在抬起面 | **✗**（差 0.02） | ✓ | 潜在越线（A-07） |
| `#D9A23B` warn | `#08080A` | 8.75:1 | 危险操作文字 | ✓ | ✓ | 优 |
| `#4FA97A` ok | `#08080A` | 6.95:1 | 延迟数值 | ✓ | ✓ | 通过 |
| `#8F2C1F` emberDim | `#08080A` | 2.43:1 | 仅作 1px 描边（非文字） | — | — | 合规（非文本 3:1 要求也不适用描边） |
| `#24242A` rule | `#08080A` | 1.30:1 | 「·」当文字用（`ListPage.ets:218`） | ✗ | ✗ | 装饰可接受，作文字不可（A-05） |
| `#1E1E24` | `#08080A` | 1.21:1 | 未使用的 `surfaceSoft` | — | — | 若被用作面，将不可见 |

**结论**：`#F2EFE8`/`#D9A23B`/`#4FA97A`/`#9C978D` 四个前景可放心承载小字；**`#66625B` 与 `#3F3C37` 不可**。`#66625B` 是 SPEC 自己定义的三级文字色，这是**基线级冲突**：要么把 dim 降级为「仅装饰」，要么把 dim 提亮到 ≥4.5:1（候选 `#7C776E` = 4.50:1 刚好卡线，`#7E796F` = **4.62:1**，`#807B71` = 4.75:1），二选一必须由设计侧裁决，代码侧不应各自决定。

### 4.2 触达尺寸（最小 48×48vp）

| 元素 | 位置 | 计算 | 结果 |
| --- | --- | --- | --- |
| 分节索引 secTab | `SettingsPage.ets:538-555` | 9fp 行盒 ≈12.6 + space 6 + 2 | **20.6** ✗ |
| 「立即同步」 | `SettingsPage.ets:128-136` | 10fp ≈14 + 8 + 8 | **30** ✗（宽 ≈64 ✓） |
| 「保存代理设置」 | `SettingsPage.ets:258-269` | 10fp ≈14 + 12 + 16 | **42** ✗ |
| 空态「返回」 | `ListPage.ets:110-118` | 11fp ≈15.4 + 8 + 8 + 2 | **33.4** ✗ |
| 画廊关闭 `xmark` | `DetailPage.ets:778-780` | 16 + 10 + 10 | **36** ✗ |
| 搜索「清除」/「清空」 | `SearchTab.ets:100-104`、`:174-178` | 11fp ≈15.4，无 padding | **≈15** ✗ |
| 视频层收藏/详情/刷新 | `VideoTab.ets:283-317` | 宽仅 26（glyph 26，文字 9fp 更窄） | 宽 **26** ✗ |
| 开关行（`switchRow`） | `SettingsPage.ets:558-583` | 行 60 但仅 `Toggle` 40×24 可点 | **40×24** ✗ |
| 播放器倍速 chip | `PlayerPage.ets:659-672` | 12fp ≈17 + padding，圆角 14 | 待核（无截图） |
| 线路镜像行 | `SettingsPage.ets:143-190` | 14 + 14 + 18 + 13 + 4 | **63** ✓ |
| `actionRow` | `SettingsPage.ets:586-609` | height 56 | **56** ✓ |
| 书架行 | `MineTab.ets:250-298` | height 114 | **114** ✓ |
| 管理行 | `MineTab.ets:300-328` | height 80 | **80** ✓ |
| 列表项 | `ListPage.ets:192-238` | 64 + 14 + 14 | **92** ✓ |
| 底部页签 | `Index.ets:122-145` | 2 + 4 + 20 + 10fp ≈ 2+4+20+14 | **≈52** ✓ |

**结论**：正文容器普遍达标；**所有「文字按钮」和「顶部索引条」系统性偏小**（20–42vp），是可复现的体系问题，不是个别漏项。

### 4.3 字体缩放风险（fp 随系统缩放、vp 不缩放）

全仓无 `maxFontScale` / `minFontScale` / `followSystemFontScale`，容器高度又全为 vp 固定值，因此存在确定的裁切破点（按 1.4× 行盒估算，HarmonyOS 系统最大档可达 2.0×–3.2×）：

| 容器 | 位置 | 固定高 | 内容行盒（1x） | 破点（缩放倍数） |
| --- | --- | --- | --- | --- |
| `switchRow` | `SettingsPage.ets:578` | 60 | 15fp(21) + 10fp(14) + space 4 = 39 | **1.53×**（最先破） |
| 列表项 `itemRow` | `ListPage.ets:194-230` | 64（图）+ 28（padding） | 标题 2 行(2×21) + 元信息 14 + space 8 = 64 | **1.53×** |
| `entryRow` | `MineTab.ets:322` | 80 | 15fp(21) + 10fp(14) + space 6 = 41 | **1.95×** |
| `actionRow` | `SettingsPage.ets:603` | 56 | 15fp(21) | 2.67× |
| `shelfRow` | `MineTab.ets:292` | 114 | 32fp(45) vs（16fp+10fp+space 7）= 42 | 2.54× |
| 线路镜像行 | `SettingsPage.ets:184` | 63（padding 推出） | 13fp(18)+9.5fp(13)+4 = 35 | 1.80× |
| 代理输入框 | `SettingsPage.ets:227/240` | 42 | 13fp(18) | 2.33× |
| 我的·固定页脚 | `MineTab.ets:214-230` | 无固定高（弹性） | — | 不裁切，但会挤压滚动区 |

最早破点 **1.53×**，而 HarmonyOS「字体大小」设置常见档位就到 1.45×–1.75×。**建议**：多行容器一律 `.constraintSize({ minHeight: N })`，单行容器 `.maxLines(1).textOverflow(...)` 兜底，并在根组件加 `.maxFontScale(1.6)` 作为最后防线。

### 4.4 需要设计侧裁决的两条（不可由代码单方面决定）

1. `C.dim #66625B` = 3.30:1，而 SPEC 1.1 要求它承载 9–10.5fp 元信息 → 违反 AA。选项：①dim 仅作装饰，所有小字升到 `muted`（改动 74 处，视觉整体变亮）；②dim 提亮到 `#7E796F`（**4.62:1**，改动 1 行，视觉几乎不变）。**建议 ②**。
2. SPEC 3.6 建议「关于」区行高 48，但现有 `actionRow` 是 56 且带 1px 分隔线；48 会让触达刚好卡在临界线上。**建议保留 56 并在 SPEC 修订。**

---

## 5. 汇总

- **令牌一致性**：7 档字号「值」正确、「用法」失控（23% 走令牌，71.5% 硬编码越界）；间距令牌 5 个中 3 个 0 引用且 1 个违规（`cardGap=22`）；行高 2 档正确、1 档偏大、2 档缺失；色板 12 色齐全但多 3 色、别名重复 7 个。
- **图标体系**：14 处位图（10 个资源）分布在 7 文件，24 个资产生命中率 42%；`SymIcon` 缺尺寸/字重令牌，同角色尺寸散成 7 档。
- **无障碍**：1 个 P0（dim 小字 3.30:1）+ 1 个 P0（无字体缩放兜底，破点 1.53×）+ 1 个 P1（18+ 文案 1.82:1）；触达系统性偏小 6 类。
- **我的/设置**：层级倒置（32 压 26）、管理入口副标题与实际 5 分节不符、危险操作视觉信号与确认机制错配、索引条不随滚动同步。
- **未闭环**：`settings.png` 缺失，值列对齐只能按源码推断（`SettingsPage.ets:165-181` 右侧 `latency + Divider + 当前/备用` 结构本身对齐正确）。
