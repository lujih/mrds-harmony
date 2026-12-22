# 每日大赛 · 首页 / 视频 / 频道 · UI 视觉审计（只读）

- 审计对象：`MrdsApp`（ArkTS/ArkUI，API 26，HdsNavigation + HdsTabs，**当前为 5 页签**：首页 / 视频 / 频道 / 搜索 / 我的）
- 基线：`design/SPEC-v3.md`（7 档字号、4pt 间距、0 圆角、单朱砂、硬边）
- 证据：`design/audit/current/{home,video,channels}.png`（1260×2720）+ 源码行号
- 口径：截图内坐标以左上角为 0,0；按 18vp 目录下划线实测 58px、56vp 底栏实测 182px 反推 **1vp ≈ 3.25px**（屏幕 ≈ 388×837vp）。源码快照时间（VideoTab 11-07 23:42）早于截图（11-07 23:54~11-08 00:04），无漂移。
- 本轮只读：未改 `MrdsApp/**`，未起设备/未跑 devecocli。

---

## 1. Top 5 问题（按严重度）

1. **P0｜视频页的错误/空态提示被底栏吞掉** —— 提示文本挂在 `Stack(alignContent: BottomStart)` 底部且未定位，落在 56vp 页签后面（`VideoTab.ets:204`、`:248`），失败时用户只看到大片纯黑 + 三行占位文案，看不到失败原因，也没有可点的重试。
2. **P0｜首页错误态的「重试」是死按钮** —— `FeedList.ets:247` 的 `Text('重试')` 没有 `onClick`，同一屏的「设置网络代理」能点、空态里的「重新加载」能点，唯独它点了没反应。
3. **P1｜首页骨架屏既看不见、又和真卡不同形** —— 骨架块用 `ink2 #0E0E11` 压在 `bg #08080A` 上（Δ6/255，对比 ≈1.06:1），且全宽 `aspectRatio(0.8)` 高达 1088×1361px（占屏 50%），真头条只有 148×185vp，数据一到整屏重排。
4. **P1｜频道页把朱砂用成了装饰** —— 16 个序号全部 `C.ember`，单屏朱砂 18 处（预算 ≤3），每格都在同声喊，反而削弱了「一眼三级」。
5. **P1｜7 档字号阶梯已失效** —— 三屏实际出现 14 档字号（9.5/10/11/13/18/26/34 七档越界），61 处 `fontSize` 里 42 处写死数值（69%），所以「同类信息同字号」在首页分节与目录之间已经不成立。

---

## 2. 明细表

> 预估＝单人改动+自测时间；「最小改动」只给能直接贴进现有结构的片段，不引入新组件库。

### 2.1 首页 `home.png`（骨架态实拍）

| ID | 严重度 | 屏幕 | 现象 | 证据（file:line / 截图坐标） | 建议修复（含最小片段） | 预估 |
| --- | --- | --- | --- | --- | --- | --- |
| H-01 | P1 | 首页 | 骨架整块与背景几乎同色，冷启动看起来是「空屏」而非「加载中」 | 截图 y737–2097 全宽块实测 `#0E0E11`，背景 `#08080A`（1.06:1）；`Theme.ets:15/18`；`FeedList.ets:284` | 骨架块底色换 `C.ink3`（#15151A）并加 1px 边：`.backgroundColor(C.ink3).border({ width: 1, color: C.rule })` | 15m |
| H-02 | P0 | 首页 | 错误态「重试」无点击响应 | `FeedList.ets:247–252`（无 `.onClick`）；对照 `:347–356` 空态「重新加载」有 `onClick` | 在 `.border({ width: 1, color: C.rule })` 后追加 `+.onClick(() => { this.reload(); })` | 5m |
| H-03 | P1 | 首页 | 骨架头条 = 335×419vp 全宽块，真头条 = 148×185vp 图 + 右栏；数据到达时整屏跳变 | 截图块 1088×1361px；`FeedList.ets:281–285`（`aspectRatio(0.8)`）；`PostCard.ets:53–54`（`width(148).height(185)`） | 骨架按 hero 复刻（附录 A） | 30m |
| H-04 | P1 | 首页 | 同屏两处日期：刊头「11.07」+ TOP STORY 右侧「11.07」 | `HomeTab.ets:58`；`FeedList.ets:142` | `trailing` 改有效信息：`trailing: this.items.length.toString() + ' 条 · 更新 ' + clockNow()`（复用 `:156` 写法） | 10m |
| H-05 | P1 | 首页 | 分节标题 12/Bold 与目录项 12 同级，分节读不出层级 | `PostCard.ets:230` `fontSize(12)`；`HomeTab.ets:112` `C.fsSub`(=12) | 分节 `label` 改 `C.fsKicker` + 字距 2：`.fontSize(C.fsKicker).letterSpacing(2)` | 10m |
| H-06 | P2 | 首页 | 目录「01 头条」与紧随的分节「头条」同词重复，间隔仅 200px | `HomeTab.ets:86`；`FeedList.ets:140`；截图 y393–415 与 y615–651 | 分节 label 改「本期要闻」，或删掉分节头直接上 hero | 10m |
| H-07 | P2 | 首页 | 搜索入口 38×38 低于 40/44vp 触控下限；目录段整段约 43vp，余量很薄 | `HomeTab.ets:74–75`；截图目录 ink y393–513（120px≈37vp），含下划线盒高约 43vp | `.width(38).height(38)` → `.width(44).height(44)`；段容器加 `.padding({ top: 8, bottom: 8 })` | 10m |
| H-08 | P2 | 首页 | 点「03 频道 / 04 收藏」跳转后 `activeSeg` 不复位，回首页仍加粗「频道」，与内容（头条）不符 | `HomeTab.ets:29–40`（seg≥2 只跳转、不改回） | `jump()` 里对 `seg >= 2` 先跳转直接 return，不写 `activeSeg` | 10m |
| H-09 | P2 | 首页 | 「02 最新」硬编码 `scrollToIndex(2)`；首屏只有 1 条时分节头不渲染，会跳到页脚 | `HomeTab.ets:34`；`FeedList.ets:154–159` | `scrollToIndex(this.items.length > 1 ? 2 : 0, true)`，或让 FeedList 暴露 `scrollToLatest()` | 15m |
| H-10 | P2 | 首页 | 骨架不可滚动，第三行缩略图在底栏处被硬裁（只露 16vp） | 截图 y2364–2439；`FeedList.ets:278–322`（根是 `Column`，无 `Scroll`） | 骨架外层 `Column` → `Scroll(){ Column(){…} }`，或把 3 行减为 2 行 | 15m |
| H-11 | P2 | 首页 | 「27 条」是已加载条数而非频道总数，滚动后会变 | `FeedList.ets:156` `this.items.length` | 增加 `@State total: number`，用 `res.total`（`PageResult` 无此字段则补） | 20m |
| H-12 | P2 | 首页 | 下拉刷新走系统默认指示器，文案/配色脱离夜刊语言 | `FeedList.ets:136–190` 无 `.builder()` | `Refresh(...).builder(this.refresher)`：1px `C.ember` 线 + `micro` 文案「更新中」（附录 C） | 25m |
| H-13 | P1 | 首页 | 头条卡把「作者 + 日期」各显示两次（右栏 10px、图下 10.5px），右栏 148×185 内堆 5 行 9.5–11px 小字 | `PostCard.ets:75–83`（日期/作者）、`:114–133`（作者/日期）；`:61(11),:71(9.5),:76(10),:81(10),:90(9.5)` | 右栏只留「频道 + TOP STORY + 观看」，作者/日期统一放图下 meta 行；删掉 `:80–83` 两行 | 15m |

### 2.2 视频 `video.png`

| ID | 严重度 | 屏幕 | 现象 | 证据 | 建议修复 | 预估 |
| --- | --- | --- | --- | --- | --- | --- |
| V-01 | P0 | 视频 | 错误/空态提示落在 Stack 底部左下、被 56vp 页签遮住 → 黑屏 + 无原因、无重试 | `VideoTab.ets:204` `Stack({ alignContent: Alignment.BottomStart })`；`:248–259` `Text` 无 `position`；截图 y150–1550 无图像/骨架，底部只剩占位文案（y1934–2129） | 错误块包 `Column().width('100%').position({ x: 0, y: '40%' })` + 1px 描边「重试」（附录 B） | 20m |
| V-02 | P1 | 视频 | 浮层容器 `0x66000000` 叠在 `#000000` 上等于不可见，「暂停 / ↑ / ↓」成了三片悬空文字 | `VideoTab.ets:352,367,378`；实测 (100,345)、(1180,790)=(0,0,0) | 底改 `0xCC08080A` + `.border({ width: 1, color: '#4DF2EFE8' })` | 20m |
| V-03 | P1 | 视频 | 5 处圆角 8/20/14/20/20，与「全局 0 圆角」冲突 | `VideoTab.ets:255,336,353,368,379` | 全改 `.borderRadius(0)`；胶囊语义用 1px 描边替代 | 10m |
| V-04 | P1 | 视频 | 9 处纯白 `#FFFFFF` + `#CCFFFFFF`/`#99FFFFFF` 自定义透明度，脱离 paper/muted 令牌 | `VideoTab.ets:266,272,276,288,293,300,303,310,313,328,331,350,363,374` | `'#FFFFFF'→C.paper`；`'#CCFFFFFF'→'#CCF2EFE8'`；`'#99FFFFFF'→'#99F2EFE8'` | 15m |
| V-05 | P1 | 视频 | 加载态把「加载中…」写进标题位，无海报/无骨架；`loading=false` 且无 url 时既不显示封面也不显示说明 | `VideoTab.ets:263`；`:223–230` 分支 | 标题位留空，另加居中 1px ember 进度线 + `micro`「PREPARING」；`prepare()` 结束时 `videoUrl===''` 强制走空态 | 30m |
| V-06 | P2 | 视频 | 视频未起播仍显示「暂停」，状态与事实相反 | `VideoTab.ets:348`（未判断 url/loading） | `Text(this.videoUrl.length === 0 ? '—' : (this.paused ? '播放' : '暂停'))` | 5m |
| V-07 | P2 | 视频 | 右轴错位 7vp（↑↓ 中心 353vp vs 收藏列 346vp）；三处 `position` 用百分比，折叠/平板会漂 | `VideoTab.ets:319,384`（`x:'86%'`）；截图 ↑ x1133–1164、♥ x1086–1166 | 两列合并成一个 `Column` 用 `align(Alignment.BottomEnd)` + `.margin({ right: 16 })` | 30m |
| V-08 | P2 | 视频 | 底部信息块 `bottom:96`，文案基线到页签顶还有 ≈98vp 空洞 | `VideoTab.ets:280`；截图文案止于 y2129，页签起于 y2447 | `bottom: 72`（56 底栏 + 16 网格余量） | 10m |
| V-09 | P2 | 视频 | 触底分页失败被 `catch` 吞掉并置 `hasMore=false`，用户以为已到底 | `VideoTab.ets:139–141` | catch 里保留提示、不动 `hasMore`：`this.error='加载更多失败，上滑重试'` | 10m |
| V-10 | P2 | 视频 | 触控：暂停 chip ≈26vp 高、↑↓ 40×40、收藏列宽 ≈26；视频区单击无响应（`hitTestBehavior(None)`） | `VideoTab.ets:348–357,362–379,222` | chip 加 `.padding({ top: 12, bottom: 12 })`；↑↓ 改 44×44；视频区加 `onClick` 切 `paused` | 20m |

### 2.3 频道 `channels.png`

| ID | 严重度 | 屏幕 | 现象 | 证据 | 建议修复 | 预估 |
| --- | --- | --- | --- | --- | --- | --- |
| C-01 | P1 | 频道 | 16 个序号全用朱砂，单屏朱砂 18 处（预算 ≤3） | `CategoryTab.ets:70`；截图实测 42 个 ember 色块（按元素合并 18 处） | 序号改 `C.muted`，只留 `CHANNELS` 一处 ember | 5m |
| C-02 | P1 | 频道 | 两条汇总连排且都报「20 个频道」，间隔仅 10vp | `CategoryTab.ets:32` 与 `:43`；截图 y382–413 与 y451 上 | 删 `:32` 的「20 个赛事频道」，或并成一行 | 10m |
| C-03 | P1 | 频道 | 右上「全部」没有 `onClick`，是假控件 | `CategoryTab.ets:48–51` | 加 `.onClick(() => this.openAll())` 或删除该文案 | 10m |
| C-04 | P1 | 频道 | 刊头 26px 不在 7 档内，也与首页 32 不一致（切页签刊头跳变） | `CategoryTab.ets:23`；`HomeTab.ets:48`；截图首页 ink 首行 y176 / 频道 y186 | `.fontSize(26)` → `.fontSize(C.fsMasthead)` | 5m |
| C-05 | P1 | 频道 | 同屏 17 条强线（`C.rule`）＞预算 5；SPEC §3.3 的「格底分隔线」与 §1.3「强线≤5」自相矛盾 | `CategoryTab.ets:56`、`:93`；截图 y451 + y720/967/1214/1461/1708/1955/2202 | 格内改 `Divider().color(C.ruleSoft)`，表头保留 `C.rule` → 强线 1 条 | 10m |
| C-06 | P2 | 频道 | 每格右侧 chevron 重复 16 次；slug（MRDS/ZTDS…）对用户无信息价值 | `CategoryTab.ets:72`、`:84–90` | slug 行换 `12 条 · 2 小时前`（`micro`+`dim`）；删 chevron（整格已可点） | 25m |
| C-07 | P2 | 频道 | 单元格写死 `height(76)`，内容实算 ≈89vp（14+13+10+22+4+13+12+1），分隔线位置随字号浮动 | `CategoryTab.ets:98`；截图分隔线 y720 落在下一格起点 y706 之后 | 去掉 `.height(76)`，改 `.padding({ top: 14, bottom: 12 })` 由内容定高 | 10m |
| C-08 | P2 | 频道 | 数据是 20 条硬编码常量，无加载/空/错/刷新态；但页面写「内容按更新时间排序」，常量里没有更新时间 | `SiteService.ets:30–52`；`CategoryTab.ets:43` | 文案改「20 个频道 · 固定分类」，或从接口取频道及条数/时间 | 45m |

### 2.4 跨屏

| ID | 严重度 | 屏幕 | 现象 | 证据 | 建议修复 | 预估 |
| --- | --- | --- | --- | --- | --- | --- |
| X-01 | P1 | 三屏 | 实际 14 档字号，9.5/10/11/13/18/26/34 七档越界；61 处 `fontSize` 中 42 处写死数值 | `CategoryTab.ets:23(26),85(9.5)`；`PostCard.ets:71,90(9.5),76,81(10)`；`FeedList.ets:228(12),239(11)`；`VideoTab.ets:264(16),362(18),250(13)`；`Index.ets:175(34)` | 9.5/10/11 → `C.fsKicker`(10.5) 或 `C.fsMicro`(9)；13 → `C.fsSub`(12)；18 → `C.fsBodySm`(15)；26 → `C.fsMasthead`(32) | 60m |
| X-02 | P1 | 三屏 | 37 处间距取值不在 4pt 网格（10 种值：2/6/7/10/14/18/22/28/30/34） | `HomeTab.ets:82(14),92(2),105(6)`；`FeedList.ets:145(18),158(30),215(22),268(28)`；`PostCard.ets:111(14),135(10),48(7)`；`CategoryTab.ets:40(18),54(10),80(10),99(14)`；`VideoTab.ets:283(18)` | 14→16、18→16/20、22→24、28→32、30→32、10→12、7→8、6→8、2→4 | 45m |
| X-03 | P2 | 三屏 | 刊头基线不一：首页 `top:14`、频道 `top:18` | `HomeTab.ets:82`；`CategoryTab.ets:40`；截图 ink y176 vs y186 | 两处统一 `top: 16` | 5m |
| X-04 | P2 | 三屏 | Index 头注释仍写「四个 HdsTabs 页签」，实际 5 个 | `Index.ets:15` vs `:65–85` | 注释改「五个」 | 2m |
| X-05 | P2 | 三屏 | 模型里躺着 20 个非色板强调色，是「单朱砂」的越界入口 | `SiteService.ets:30–52` `accent: '#FF3D6E'` 等 | 删 `accent` 字段或统一映射 `C.ember`（当前三屏未使用） | 15m |
| X-06 | P2 | 三屏 | 页签文字 10px 不在 7 档内 | `Index.ets:137–139` | 改 `C.fsKicker`(10.5)，字距保持 1.4 | 5m |

---

## 3. 一致性检查

### 3.1 字号：只用 7 档？（结论：失效）

| 档位 | 规范 | 实测在用的字号 | 判定 |
| --- | --- | --- | --- |
| display | 32 | 32（首页刊头）、26（频道刊头） | 频道越界 |
| hero | 23 | 23（头条标题） | 通过 |
| title | 16 | 16（行卡标题、视频标题） | 通过 |
| body | 15 | 15（空态主文案）、16（`C.fsBody`，规范是 15） | 令牌 `Theme.ets:72` `fsBody=16` 与规范冲突 |
| meta | 12 | 12（目录项、分节中的 `· TOP STORY` 前缀、Foot） | 通过 |
| kicker | 10.5 | 10.5，另有 10、11、13 混用 | 越界 |
| micro | 9 | 9，另有 9.5 混用 | 越界 |

- **实际尺寸集合**：9 / 9.5 / 10 / 10.5 / 11 / 12 / 13 / 15 / 16 / 18 / 23 / 26 / 32 / 34 = **14 档**；规范 7 档，**越界 7 档**（9.5、10、11、13、18、26、34）。
- **字符串统计**：4 个受审文件 + `Index.ets` 共 61 处 `fontSize`，其中 **42 处是裸数值（69%）**，19 处走令牌——令牌没被当成唯一入口。
- 行高/字距同样偏：`Theme.ets:87` `mastheadTrack=-0.6`（规范 display 字距 -1.2）；`Theme.ets:93` `bodyLine=29`（规范 body 行高 26）。
- 直接后果：`PostCard.ets:230` 分节 12 与 `HomeTab.ets:112` 目录 12 同级，首屏「刊头→目录→分节→条目」四层里第二、三层塌成一层。

### 3.2 间距：落在 4pt？（结论：37 处取值脱网格）

- 网格值 `{4 8 12 16 20 24 32 40}`；实测脱网格值 **10 种**：`2、6、7、10、14、18、22、28、30、34`，共命中 **37 处**（14×6 / 18×12 / 22×5 / 6×3 / 10×3 / 30×3 / 2、28、34 各 1、7×2）。
- 高频越界点：`top:14`（首页刊头、骨架、头条上方）、`top:18`（分节、列表首项、页脚）、`top:22/30/34`（空态与门槛页）、`bottom:28`；另有 `left:7`（`PostCard.ets:48` badge 内边距）这类小值。
- 同一语义不同间距：分节间距 `FeedList.ets:145` top18 与 `:158` top30（同属分节，差 12vp 非 16/24 节奏）；刊头顶 `HomeTab.ets:82` 14 vs `CategoryTab.ets:40` 18。

### 3.3 圆角 / 阴影 / 渐变 / 线

| 项 | 规范 | 首页 | 视频 | 频道 |
| --- | --- | --- | --- | --- |
| 圆角 | 全局 0 | 0 ✓ | **5 处**：`VideoTab.ets:255(8),336(20),353(14),368(20),379(20)` ✗ | 0 ✓ |
| 阴影 | 无 | 0 ✓ | 0 ✓ | 0 ✓ |
| 渐变 | 无 | 0 ✓ | 0 ✓ | 0 ✓ |
| 模糊 | 仅内容隐私模糊 | `NetImage privateBlur` ✓ | 同 ✓ | 同 ✓ |
| 强 1px 线（`C.rule`） | 同屏 ≤5 | 4 条 ✓ | 0 条（用 0xCC/0x99 黑底浮层）✓ | **17 条** ✗ |

- 视频页另有一组「黑压黑」浮层：`0x66000000` / `0x9908080A` 叠在 `#000000` 上，实测像素为 `(0,0,0)`，等于没有容器；同时 5 处圆角让这一屏成为**唯一不遵守硬边语言**的页面。
- 频道页 17 条强线是规范自身冲突（§3.3 要格底分隔线、§1.3 要 ≤5 条）；建议按 §1.3 优先，格线降为 `ruleSoft`。

### 3.4 朱砂是否 ≤3 处

| 屏幕 | 朱砂落点 | 合计 | 判定 |
| --- | --- | --- | --- |
| 首页（骨架截图） | DAILY ARENA / 目录 01 / 目录下划线 / 底栏首页 | 4 | 超 1 |
| 首页（加载后） | 上述 4 + 头条频道名 `PostCard.ets:64` + 头条作者 `:119`（+ 有 badge 时 `:41`） | 6–7 | 超 2–4 |
| 视频 | 底栏（收藏 icon 仅在 `isFav` 时 `VideoTab.ets:288`） | 1–2 | ✓ |
| 频道 | CHANNELS + 序号 01–16 + 底栏 | **18** | 超 6 倍 |

结论：朱砂在**频道页**已从「状态/动作」退化成「编号装饰」，是全套令牌里最显眼的一处失守；首页的超标来自头条卡右栏 + 图下 meta 行对「作者」的双重强调（同一份信息画了两遍，见 H-13）。

---

## 4. 状态检查

| 状态 | 首页（FeedList） | 视频（VideoTab） | 频道（CategoryTab） |
| --- | --- | --- | --- |
| 加载骨架 | ⚠️ 有，但对比 1.06:1 不可见（H-01）、形状与真卡不符（H-03）、被底栏裁切（H-10） | ❌ 仅 `LoadingProgress` 36 转圈，且只在 `loading` 分支（`VideoTab.ets:223`）；无海报、无骨架 | ❌ 无（数据为常量） |
| 空态 | ✅ `EMPTY` + 「重新加载」（`FeedList.ets:325–361`），风格与正文一致 | ❌ 无独立空态；`'暂无视频内容'` 复用错误浮层，且被底栏遮挡（V-01） | ❌ 无 |
| 错误态 | ✅ `NETWORK` + 双按钮（`FeedList.ets:216–256`），但「重试」死（H-02） | ❌ 有代码无视觉：`Text` 落在 Stack 底部（V-01）；另有 `borderRadius(8)` 与 0 圆角冲突 | ❌ 无 |
| 下拉刷新 | ✅ `Refresh` + `onRefreshing`（`:188–190`），⚠️ 系统默认指示器（H-12） | ❌ 无（以右侧「刷新」按钮替代，可接受，但按钮容器不可见 V-02） | ❌ 无 |
| 分页触底 | ✅ `onReachEnd` + `END` 分隔（`:184–186`、`:258–268`） | ⚠️ 有 `loadMore`，失败被吞、静默停在最后一页（V-09） | ❌ 无（静态） |

**统一性结论**：三屏共 **4 套互不相同的错误表达**——首页页脚（双按钮 + ember 实心主操作）、首页空态（单描边按钮）、视频浮层（无容器 + 8 圆角）、频道（无）。建议抽一个 `StateBlock`（`NETWORK`/`EMPTY`/`PREPARING` kicker + 一句 `body` + 一个 1px 描边按钮），三屏共用，颜色只用 `paper / dim / rule / ember`。

---

## 5. 附录（可直接落地的片段）

### A. 首页骨架按头条卡复刻（对应 H-03）

```ts
// FeedList.ets:281–285，把全宽 0.8 块换成 hero 结构
- Row().width('100%').aspectRatio(0.8).backgroundColor(C.ink2).margin({ top: 16 })
+ Row({ space: 14 }) {
+   Row().width(148).height(185).backgroundColor(C.ink3)
+     .border({ width: 1, color: C.rule })
+   Column({ space: 10 }) {
+     Row().width('55%').height(9).backgroundColor(C.ink3)
+     Divider().color(C.rule)
+     Row().width('35%').height(8).backgroundColor(C.ink3)
+     Row().width('45%').height(8).backgroundColor(C.ink3)
+   }
+   .layoutWeight(1).height(185).alignItems(HorizontalAlign.Start)
+ }.width('100%').margin({ top: 16 })
```

### B. 视频错误/空态挪到可控位置（对应 V-01）

```ts
// VideoTab.ets:248–259，包一层定宽容器并去掉圆角
- Text(this.error + '\n点击重试')
-   .fontSize(13).fontColor(C.paper).textAlign(TextAlign.Center)
-   .padding(12).backgroundColor(0xCC08080A).borderRadius(8)
-   .onClick(() => { this.prepare(this.index); })
+ Column({ space: 12 }) {
+   Text('NETWORK').fontSize(C.fsMicro).letterSpacing(2.4).fontColor(C.ember)
+   Text(this.error).fontSize(13).fontColor(C.paper).textAlign(TextAlign.Center)
+   Text('重试').fontSize(11).letterSpacing(2).fontColor(C.paper)
+     .padding({ left: 18, right: 18, top: 8, bottom: 8 })
+     .border({ width: 1, color: C.rule })
+     .onClick(() => { this.prepare(this.index); })
+ }
+ .width('100%')
+ .position({ x: 0, y: '40%' })
+ .alignItems(HorizontalAlign.Center)
```

### C. 下拉刷新换成夜刊语言（对应 H-12）

```ts
Refresh({ refreshing: $$this.refreshing }) { /* List… */ }
  .builder(this.refresher)

@Builder
refresher() {
  Row({ space: 8 }) {
    LoadingProgress().width(12).height(12).color(C.ember)
    Text('更新中').fontSize(C.fsMicro).letterSpacing(2).fontColor(C.dim)
  }
  .padding({ top: 12, bottom: 12 })
}
```

---

## 6. 汇总

- 条目 **37** 条：**P0 = 2**（V-01、H-02）——都是「用户卡死」级，合计 ≈25 分钟可解。
- **P1 = 16**（H-01/03/04/05/13、V-02/03/04/05、C-01/02/03/04/05、X-01/02）——令牌与状态一致性。
- **P2 = 19**（H-06~12、V-06~10、C-06~08、X-03~06）——对齐、触控、文案、重复元素。
- 全部预估合计 ≈ **612 分钟（≈10 小时）**；只做 Top 5 ≈ 135 分钟，其中 X-01 先清 6 个越界数值（20 分钟）即可把 Top 5 压到 ≈95 分钟。
