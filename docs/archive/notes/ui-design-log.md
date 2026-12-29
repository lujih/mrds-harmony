# UI 设计演进（夜刊 / Nightly Editorial）

> v2 起的视觉体系、页面改造与 Open Design 接入记录。

## 15. UI 重构：夜刊 / Nightly Editorial（v2）

> 设计经由本机 **Open Design**（`D:\Open Design`，v0.26.1，daemon `127.0.0.1:57822`）产出，设计稿与实施对照板见 `design/board.html`。

### 15.1 立场与令牌

把信息流做成**一本夜间刊物**：信息密度更高、层级更硬、装饰更少。原界面三个问题——卡片过大（一屏 2 条）、标题压在封面渐变上、全圆角+发光导致「廉价夜间模式」——全部用编辑排版解决：图与文分离、头条与行卡分层、全局硬边。

```ts
// common/Theme.ets
C.bg      '#08080A'   C.ink2  '#0E0E11'   C.ink3 '#15151A'
C.paper   '#F2EFE8'   C.muted '#9C978D'   C.dim  '#66625B'
C.rule    '#24242A'   C.ember '#E4442E'   C.emberDim '#8F2C1F'
radiusL/M/S = 0       pageH 20   blockGap 28   tabBarH 56
fsMasthead 30 / fsHero 23 / fsTitle 16 / fsBody 16 / fsKicker 10.5 / fsStat 34
```

字体只用系统 `HarmonyOS Sans SC`（不引 CJK 衬线，避免设备回退）；编辑感来自字重对比（800/700/400）、字距（kicker 0.14em、刊头 -0.06em）与 1px 细线，不用阴影、渐变蒙层、毛玻璃胶囊。旧色板字段（`text/textSub/surface/accent`…）保留为别名，未重排的页面自动落到新视觉。

### 15.2 页面变化

| 页面 | 变化 |
| --- | --- |
| 首页 | 刊头（30/800 + `DAILY ARENA · 日期 · 第 N 期`）+ 文字频道页签（active 18×2 ember 下划线）+ 刊物式头条（176×220 4:5 封面 + 右栏频道/日期/观看）+ 两行 23/700 标题 + `最新 · LATEST` 后的紧凑行卡（108×68 缩略图 + 两行标题） |
| 频道 | 原图标宫格 → 两列编号栅格（`01` ember + 名称 17/700 + slug kicker + 细线） |
| 搜索 | 朱砂竖条输入框（56 高、方角）+ `热门 · TRENDING` 01–08 编号列表 + 历史列表 + 结果流复用同一信息流 |
| 详情 | 播放器全宽 + 眉题（频道 / 日期 / 图数）+ 23/700 标题 + 三等分方框操作条 + 正文 16/1.85 + `/` 分隔标签 |
| 我的 | 刊头 + 38 像素朱砂「赛」字牌 + 34/700 统计（收藏/历史/频道）+ 细线行 + 直排开关 |
| 设置 | 分节 kicker（线路 / 网络 / 播放 / 数据 / 关于）+ 56 高行 + 方角输入 + 当前线路 ember「当前」标记 |
| 底栏 | 悬浮胶囊 → 贴底栏：20 线性图标 + 10 字标签、active ember + 12×2 书签短线；56 高 + 安全区，顶部 22–26vp 线性渐变蒙层 + `backdropBlur(36)`，内容从底栏下方穿过而不是被黑条截断 |
| 状态 | 3 行 hairline 骨架 / `EMPTY` 空态 / ember 方框错误提示 / `END` 收尾 |

信息密度：一屏从 2 条提升到 **5–6 条**（头条 + 4–5 行卡）。

### 15.3 Open Design 接入

本机 Open Design 已作为设计源接入，双向通路：

1. **DSH → OD（MCP stdio）**：`tools/od_mcp.mjs` 直接拉起 `od mcp --daemon-url http://127.0.0.1:57822`，可调用 `list_projects / write_file / create_artifact / start_run / list_skills …`；
2. **OD 项目 ↔ 仓库**：项目 `mrds-ui-redesign`（`D:\Open Design\workspace\mrds-ui-redesign`）内含 `DESIGN.md`、`mockups/*.html`（6 屏，`od lint` 0/0/0）、`review/board.html`（设计稿 vs 真机对照板）；
3. **OD → DSH**：OD 的 agent 列表里 `deepseek-harness` 即本仓库使用的 DSH CLI（`D:\DSH\resources\runtime\cli\bin\dsh.cmd`），可在 OD 内直接指挥同一套代理重新生成/迭代设计稿；
4. 设计系统选用 OD 内置 **Editorial**，并按深色场景做了反相适配（纸 → 墨）。

```bash
# 重新推送本地设计稿到 OD 项目
node tools/od_push.mjs design/mrds-mockups mrds-ui-redesign mockups
# 生成对照板（内嵌 data-URI，可直接在 OD 预览）
node tools/make_board.mjs
# 校验 HTML 设计稿（OD 反 slop linter）
node "D:/Open Design/resources/app/prebundled/daemon/daemon-cli.mjs" lint design/mockups/home.html --json
```

### 15.4 重构后截图（HUAWEI Mate 60 Pro / API 26）

| 首页（刊物式头条） | 信息流行卡 | 频道 |
| --- | --- | --- |
| ![](../../MrdsApp/screenshots/redesign_home_v2.png) | ![](../../MrdsApp/screenshots/redesign_feed_v2.png) | ![](../../MrdsApp/screenshots/redesign_channels_v2.png) |

| 搜索结果 | 详情 | 我的 | 设置 |
| --- | --- | --- | --- |
| ![](../../MrdsApp/screenshots/redesign_search_result.png) | ![](../../MrdsApp/screenshots/redesign_detail3.png) | ![](../../MrdsApp/screenshots/redesign_mine.png) | ![](../../MrdsApp/screenshots/redesign_settings2.png) |

| 18+ 首启确认（重绘） | 频道页 | 频道内信息流（刊物式头条复用） |
| --- | --- | --- |
| ![](../../MrdsApp/screenshots/redesign_agegate2.png) | ![](../../MrdsApp/screenshots/redesign_channels2.png) | ![](../../MrdsApp/screenshots/redesign_categorypage3.png) |

> 旧版截图保留在 `MrdsApp/screenshots/` 下（`final2_home.png` 等），可对比。
> 14.3 脚本约定：`od_push.mjs <本地目录> <项目 id> [远端前缀]`；`make_board.mjs` 读取 `design/renders/*` 与 `MrdsApp/screenshots/small_*.png` 生成对照板（缩略图由 `System.Drawing` 缩放到 390 宽）。

### 15.5 修正：首页内容与导航栏之间的黑条（v2.1）

**现象**：滚到底时，最后一条内容下方有一条黑带，再往下才是底栏，内容看起来没有铺到底；把底栏调成半透明后，那条带子只是"变透明"，像夹在内容层和导航层之间。

**根因（两层）**：

1. `FeedList` 把底部留白写成 `List` 的 `padding({ bottom: 104 })`。ArkUI 的 `List` 按 padding 收缩内容盒，条目在 padding 边界处即被裁掉（实测内容止于 `2720 − 104vp×密度 = 2384px`），这 104vp 永远画不进内容 → 内容与底栏之间必然留一条空带；
2. 底栏当时是 `Stack` 里的**浮层**（`0xF208080A` + 渐变蒙层）。只要底栏是覆盖在内容之上的整条不透明/半透明面板，这条带子就会一直"看得见"——半透明时更像多了一层。

**修正（当前实现）**：

1. `List` 去掉底部 padding（只留左右 `pageH`），底部留白改成列表末尾的占位 `ListItem`（24vp）——留白参与滚动，内容能画到视口最后一行；
2. 底栏从浮层改为**同级布局**：`Column { Tabs(layoutWeight 1); bottomBar() }`，去掉渐变蒙层、去掉 `backdropBlur`，`bottomBar` 用纯 `C.bg` + 1px 顶线 + 56vp 内容区 + 安全区 padding；
3. 这样内容区严格止于栏顶，中间不存在任何叠加带（像素实测：内容最后一行结束于 y=2447，栏顶细线 y=2446，中间 0px 空隙）。

**取舍**：同级实心栏的代价是内容不再从图标下方穿过（那是浮层方案的特性，也正是"半透明黑条"的来源）。若希望恢复"内容穿过底栏"的观感，应改用**悬浮胶囊**（只在图标区域有玻璃面板、两侧透出内容），而不是整条通栏面板。

诊断方法：临时把底栏底色改成 `0x33FF0000` 截图——红色只覆盖底栏、空带仍在内容侧，即可排除底栏背景，定位到 `List` padding；换成尾项后空带消失。



### 15.6 接入官方 UI Design Kit（v2.2）

> 文档：<https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/ui-design-kit-guide>
> 包名：`@kit.UIDesignKit`（HMS 侧，`hms/ets/kits/@kit.UIDesignKit.d.ts`），syscap：`SystemCapability.UIDesign.HDSComponent.Core` / `...HDSPattern.Standard`

| 位置 | 组件 | 说明 |
| --- | --- | --- |
| `pages/Index.ets` | **HdsTabs** + `HdsTabsController` | 底部四页签改用官方页签容器；`barHeight(56)`、`barBackgroundStyle({ maskColor: 0xF208080A, maskHeight: 116 })` 由系统负责栏体蒙层与安全区；页签内容仍用 `@Builder tabItem()` 自定义（图标 + 10 字号标签 + 12×2 朱砂书签线） |
| `service/Feedback.ets` | **HdsSnackBar** | 轻提示统一走官方 SnackBar（详情页「链接已复制」等）；设备不支持时 `try/catch` 回退 `promptAction.showToast` |

**顺带修好的问题**：改用 HdsTabs 后 `TabContent` 拿到了确定高度，频道页「首屏只画 7 行、下方空一段、滑动才补齐」的问题消失（20 个频道一次画全，内容可一直滚到栏下）。

**尚未接入（需要结构性改造，暂缓）**：

- `HdsNavigation / HdsNavDestination`：要把 6 个 router 页面迁到 `NavPathStack` + Navigation 容器，收益是官方标题栏（返回键、滚动收缩、标题栏材质）；属于路由层改造，建议单独一轮做。
- `HdsListItem / HdsListItemCard`：自带卡片圆角与 HDS 间距，与当前「0 圆角 + 1px 细线」的编辑排版冲突；接入需同步调整设计规范。
- `HdsActionBar`：详情页三宫格操作条可替换，但会变成底部悬浮动作栏，与页面阅读流冲突，暂留自绘。
- `HdsVisualComponent / hdsEffect`：视效组件（流光/材质动效），适合封面加载或空态，尚未使用。
- `hdsMaterial`：材质令牌，可用于自绘面板取系统模糊半径；当前只用系统组件自带材质。

**验证**：`devecocli build` 通过；真机（Mate 60 Pro / API 26）实测四页签切换、详情页 SnackBar 均正常，见 `MrdsApp/screenshots/redesign_home_hds.png`、`hds_channels.png`、`hds_mine2.png`、`hds_snackbar.png`。

### 15.7 底部导航避让手势条（小白条）

**现象**：换用 `HdsTabs` 后，页签图标/文字几乎贴到系统手势条（小白条）上，看起来像没做避让。

**原因**：`Index` 的根 `Column` 只加了 `padding({ top: topVp })`，配合 `expandSafeArea(BOTTOM)` 后，`HdsTabs` 被排到**物理屏幕底边**，栏体落进了导航条指示器区域；`HdsTabs` 自身不会替应用扣掉这块 inset。

**修正**（`pages/Index.ets`）：根容器上下对称留白——

```ts
.padding({ top: this.topVp(), bottom: this.bottomVp() })
.backgroundColor(C.bg)
.expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])   // 底色仍铺进手势区，内容不进去
```

`bottomVp` 来自 `EntryAbility` 下发的 `AppStorage('bottomAvoid')`（`TYPE_NAVIGATION_INDICATOR` 高度，本机 28vp），折叠/横屏时随 `avoidAreaChange` 更新。

**实测**（Mate 60 Pro / API 26，1260×2720）：页签文字底边 y=2598，小白条 y=2685–2701，净空 87px ≈ 27vp；`我的` 页脚注完整露出，不再被栏体压住。其余页面（详情 / 设置 / 收藏）本来就按 `bottomAvoid` 留白，无需改动。

### 15.8 迁移到官方 HdsNavigation（v2.3）

> 方案与验收记录见 [docs/hds-navigation-migration.md](../design-history/hds-navigation-migration.md)。

**结构**：`Index` 现在是 `HdsNavigation(pageStack)` 根容器（隐藏自带标题栏，保留自绘刊头），四个页签仍是 `HdsTabs`；
`detail / category / list / settings / player` 五个页面经 `resources/base/profile/router_map.json` 注册为 `HdsNavDestination`，由系统按 name 懒加载。
`service/Nav.ets` 持有 `NavPathStack` 单例，`PostCard`、`MineTab`、`CategoryTab`、播放器入口统一 `Nav.push(name, param)`。

**页面侧变化**：

| 页面 | 之前 | 现在 |
| --- | --- | --- |
| Index | `@Entry` + Stack + HdsTabs | `@Entry` + `HdsNavigation` + HdsTabs，`routerMap` 懒加载 5 个目的页 |
| DetailPage | `@Entry` + 自绘 topBar + `topAvoid` padding | `HdsNavDestination` + 官方标题栏（频道 / 日期 / 分享）+ 图集时 `hideTitleBar` |
| CategoryPage | 自绘返回栏 + 频道刊头 | `HdsNavDestination` + 标题栏（名称 / #slug） |
| ListPage | 自绘返回栏 + 清空按钮 | `HdsNavDestination` + 标题栏（标题 / 条数）+ 胶囊「清空」 |
| SettingsPage | 自绘返回栏 + 检测入口 | `HdsNavDestination` + 标题栏（设置 / 域名）+ 胶囊「线路检测」 |
| PlayerPage | `@Entry` 全屏 | `HdsNavDestination` + `hideTitleBar(true)` + `ignoreLayoutSafeArea(TOP,BOTTOM)` |

**结果**：`router.` 引用清零（`grep router\.` 为 0），返回手势 / 返回键 / 标题栏/状态栏避让全部由导航组件接管；
`devecocli build` 通过，`check arkts` 无 error，真机跑通「首页→详情→播放器→图集→收藏/历史→频道→设置→搜索→详情」全路径。

## 16. 沉浸光感：环境光晕、悬浮底栏与滚动模糊（2026-12-11）

在 v5 夜刊之上落一轮鸿蒙沉浸光感（设计令牌增补见 `DESIGN.md` 文末「沉浸光感增补」）：

- **环境光与玻璃材质**：新增 `Light` 令牌与 `view/LightChrome.ets`（`AmbientGlow` 双色光晕、`GlassPanel` 玻璃浮卡、`RoundBackButton`、材质能力检测 `immersiveLevel()`）。我的/设置/隐私按此语言重做：刊头去英文 kicker、档案事实行三等分大数字、分组行去图标底盒、设置分节头改「标题+一句口径说明」、开关 40×24→48×28、行高 54→60、副标字号抬到 12.5。
- **关于独立页**：设置页「关于」组（版本/更新/隐私行内）拆为独立页 `AboutPage`——身份卡 + 版本/构建/解析规则事实条（真实读数）+ 检查更新（逻辑自设置页原样迁移）+ 隐私入口 + 技术构成展开；设置页只留单行入口。
- **悬浮底栏**：HdsTabs 改官方方案 B 浮动玻璃栏（`IMMERSIVE + ADAPTIVE` 沉浸材质、双色图标/标签、栏宽锁定三断点）。HdsTabs 无 `barHeight` 属性，浮动栏真机实测 56vp；滚动末尾净空 `tabFloatClearance` 按实测校准为 118vp 并只垫滚动末尾（根容器留白曾在栏后形成黑片）。
- **窗口沉浸补齐**：EntryAbility 避让改为三路合并（系统栏/指示条/挖孔四向取大下发 `topAvoid/bottomAvoid/leftAvoid/rightAvoid`）+ 窗口背景色与地面同色。
- **顶栏滚动模糊**：系统 MINI 标题栏在全屏沉浸下两种安全区组合实测均压状态栏（见 `DEV-PITFALLS.md` 第 20 条），列表/频道/详情改自绘覆盖层顶栏（56vp+状态栏、滚过 20vp 毛玻璃浮现、内容 `clip(false)` 穿透、`bindToScrollable` 保留）；三段切换、作者卡（后随作者页一并移除）、频道尾行均收进滚动内容保证模糊可见。
- **作者页移除**：详情页「作者」只是站内上传者（站长账号）署名，按作者筛选恒空，判定无用后整页删除（入口/路由/参数类/FeedList 插槽），meta 行改纯展示。

**真机验证**：Mate 60 Pro 逐页截图（四页签、我的/设置/关于/隐私、详情/列表/频道、横屏播放器）确认无黑片、无状态栏重叠；`assembleHap` 通过。

## 17. 播放器完全按官方示例重构（2026-12-12）

几轮迭代（全屏双按钮与退出键、音量假数修复与真实下发、左右分区竖滑与音量/亮度面板、缩放三档、严格对齐基础播控文档）之后，最终按官方示例 AVPlayerArkTSVideo 全量对齐并抹平一切出入：

- **表面尺寸**：示例 setVideoWH（按片源宽高比、0.99 占比显式尺寸）替代 videoScaleType 缩放模式；横屏全屏下示例公式会溢出屏高，改双向 fit。
- **状态机与回调**：示例 setAVPlayerCallback 全集照搬（seekDone/speedDone/volumeChange 补齐）；prepared 后 play 并按档应用倍速；error 只 reset；playing 时 100ms 同步 AppStorage（示例原样）。
- **控件**：单 OutSet 进度条变化即 seek（去重）；倍速改点击循环钮（1.0/1.25/1.75/2.0 枚举）；控制条常驻。
- **移除**：自动隐藏、单击显隐、双击 ±10s、长按 2x、倍速面板、缩放三档、静音/循环钮、码率 ABR、画中画、AVSession、竖滑音量/亮度两面板、海报/加载/错误覆盖层、OSD（PlayerControlAutoHide、AvSessionPlayerService 两文件删除）。仅保留宿主集成点：网络源 url 赋值（示例 changeUrl 口径）、唯一 surface id（双实例共存）、方向预判+挂载门控、全屏/退出钮、画面点击唤出页顶栏。

**真机验证**：内联示例形态控制条、倍速循环生效、全屏完整画面带黑边无裁剪拉伸、退出回详情正常。

## 18. 悬浮底栏对齐 HDS 官方推荐（2026-12-24）

- **间距**：`barBottomMargin` 不再写死 `18 + 手势条`，改为直接取底部避让高度（`TYPE_NAVIGATION_INDICATOR` 与系统导航栏取大，经 `bottomAvoid` 下发；取不到时回退 `sys.float.padding_level8`=16vp），悬浮页签底边正好落在小白条避让区之上。
- **高度/材质**：显式 `barHeight(56)`；材质从 `IMMERSIVE + ADAPTIVE` 改为官方推荐的 `ADAPTIVE + ADAPTIVE`，由系统按设备算力选档；开启 `adaptToHandedness(true)` 智感握姿。
- **宽度/边距**：移除页面锁定的 `barWidth` 与固定 `barSideMargin(18)`，回到 HDS 断点默认值（4 页签上限 328vp，左右边距 16/24/32vp 随窗口宽度）。
- **避让来源**：EntryAbility 的 `bottomAvoid` 补齐 `TYPE_SYSTEM.bottomRect`，三键导航模式下也能正确避让。

**真机验证**：Mate 60 Pro（API26）`ui layout` 读得胶囊 `[97,2447,1163,2629]`：宽 1066px=328vp、高 182px=56vp、距屏底 91px=28vp；`devecocli run` Smoke PASS，`npm run check` 全 PASS。

## 19. 详情页大评论量性能优化（2026-12-24）

- **实测热点**：Mate 60 Pro 上同一条详情页 3736 条评论、8110 条楼中楼；第一条评论 4719 条回复、第二条 1473 条。`CommentRow` 对单行回复全量 `ForEach`，主线程 `vSyncTask` 阻塞 4410–4996ms，`ui scrolltoend` 30 秒超时。
- **修复**：`CommentService.capForList()` 每行只保留前 8 条纯文本回复并记录 `childTotal`；`CommentRow` 首屏 3 条、按 20 条展开并提示真实总数；`HtmlUtil.strip` 对无标签/无实体文本走单次空白折叠快路径；图集缩略条改横向 `List + LazyForEach`，全屏 `Swiper` 改 `LazyForEach + cachedCount(1)`，图片地址在详情加载时缓存复用。
- **前后对比**：评论解析 490–587ms → 105ms；从开始加载到评论可交互 5163ms → 394ms；XCollie `vSyncTask` 4410–4996ms → 无；滚动帧间隔 >32ms 为 0 次、最大 12–13ms；`ui scrolltoend` 30 秒超时 → 秒级成功；图集打开 1ms 内完成且只创建当前页与相邻页。

## 20. 正文内链跳转与多视频离线适配（2026-12-24）

- **正文内链**：`ContentBlock` 增 `segments: ContentSegment[]`，`SiteService.segmentsOf()` 保留 `<a href>`；`DetailBody` 对含链接的段落使用 `Text + Span`（链接朱砂色 + 下划线），`DetailPage.openContentLink()` 将站内 `/archives/` 压入详情路由，其它 http(s) 交浏览器。改造前汇总帖「点我跳转」只显示纯文本不可点；改造后真机点击成功打开目标详情页「深海蜜柚」，标题栏随之切到「热搜吃瓜/主题大赛」对应路由。
- **多视频解析与离线**：源站单帖用多个 `div.dplayer[data-config]` 承载视频，`videoUrlsOf()` 按出现顺序提取全部 HLS 地址（实测 207543 得到 2 条）。`VideoDownload` 新增 `videoIndex / videoTotal`，全部下载/播放/删除/密钥/断点接口按 `(itemId, videoIndex)` 隔离；目录视频 1 沿用 `207543`，视频 2 起为 `207543-v2`；`PlayerParams` 新增 `resumeId`，详情页切视频时同步刷新续播进度和缓存标签。
- **真机验证**：Mate 60 Pro（API26）上 207543 页切换「视频 2」点击缓存，进度到完成，日志 `[VDL] key cached bytes=16`、`[VDL] completed 207543 bytes=214170466 dir=.../videos/207543-v2`；详情页标签视频 2 显示「已离线缓存 · 204.2 MB」而视频 1 仍为「缓存到本机」。离线播放视频 2：`[LMS] start segments=96 local=96 key=16`、`offline local playlist assigned http://127.0.0.1:<port>/index.m3u8`、`prepared duration=478477`、`state=playing`。`devecocli check arkts` 0 error，构建与 `npm run check` 全 PASS。

## 21. 帖子偶发打不开：CloudFront JS 挑战自动求解（2026-12-24）

- **根因**：内容域会按 CDN 边缘/风控下发 HTTP 403 的 1.6KB JS 挑战页（`sha256(c+":"+n)` 前 3 位为 000 时写 `mdv=n` Cookie 再 reload）。原生 `http` 不执行 JS，所以同一帖子命中挑战时一直 403；未命中时 0.5s 打开。轮换域里再有死域超时（`mrds.com` Operation timeout、旧域 404），就表现为长时间加载失败。
- **修复**：`HttpClient.fetchInternal` 在 403 分支前识别挑战页，本机用 SHA-256 求 nonce、把 `mdv` 按 origin 存 24h 并通过 Cookie 头重试；`fetchPageQuick` 补 8s 总预算，避免线路探测被单域拖到 14s+。
- **验证**：真机用 HDC rport 连到本机模拟挑战服务器，日志实录 403 → `[HttpChallenge] solved host=http://127.0.0.1:18080 nonce=1009 attempts=1010 ms=14` → 第二次请求带 `cookie=mdv=1009` → 200 / `len=2262 content=true`；源码契约新增挑战守卫，57 文件 ArkTS 0 error、`npm run check` 全 PASS。

## 22. 播放设置面板改系统 bindSheet（2026-12-25）

- **问题**：原 `PlayerSettingsSheet` 自绘全屏 `Stack` + 0x8C 遮罩，面板 `maxWidth:680` 在竖屏占约 61% 高度，横屏几乎铺满窗口，长视频被完全遮挡。
- **改造**：内容组件去掉外层遮罩/标题/关闭按钮，由 `PlayerPage` 根 `Stack` 的 `bindSheet($$this.panelOpen, ...)` 承载；竖屏底部 `SheetSize.FIT_CONTENT`、横屏 `sheetAsSide()`（`isLandscape && viewWidth>600`）用 `SheetType.SIDE` + 宽300vp，系统 header/关闭键/下拉手势，`maskColor: Color.Transparent` 不压暗画面，`backgroundColor: 0xFF1A1A1F` 不透明防标题透底；紧凑模式收紧间距并隐藏手势提示，避免横屏 388vp 高度溢出。
- **真机验证**：竖屏面板占约 44% 高度且背景视频不压暗；横屏右侧面板 300vp（约36%屏宽），9:16 视频完整留在左侧；切换 1.25×/铺满即时生效且状态回显，点外部遮罩关闭并恢复播控。`devecocli check arkts` 0 error，调试构建安装启动通过，`npm run check` 全 PASS。

## 23. 续播迷你条显隐加系统转场（2026-12-26）

- **参考**：`devecocli docs` 查《出现/消失转场》：`TransitionEffect.asymmetric` 配 `OPACITY + translate`，比 `detentSelection` 更适合 58vp 非模态提示胶囊，也不改其滚动/关闭触发条件。
- **实现**：`DetailPage` 新增 `miniBarTransition`，进场 200ms `EaseOut` 自下 24vp 淡入；退场 140ms `EaseIn` 下滑 18vp 淡出；挂在 `miniPlayerBar` 根节点 `.transition(...)`，`detailScrolling`、`miniDismissed`、返回详情后的条件插入/移出自动触发。
- **验证**：`devecocli check arkts` 0 error，`devecocli build` 成功；源码契约新增转场守卫，`npm run check` 全 PASS。

## 24. 后台隐私遮罩：WindowStage HIDDEN/SHOWN（2026-12-26）

- **实现**：`common/PrivacyMask.ets`（`@StorageProp('showPrivacyMask')` 深色整屏遮罩）由 `EntryAbility` 的 `windowStageLifecycleEvent` 驱动；纯 ArkUI 遮罩刷新无法赶在最近任务快照前，且直接上滑进多任务只触发 `PAUSED`，故 `PAUSED`（全屏/最大化，排除 `FLOATING/SPLIT_SCREEN`）与 `HIDDEN` 时调用 `mainWindow.setWindowPrivacyMode(true)` 由系统遮罩最近任务卡片，`SHOWN/RESUMED`/`onForeground` 立即关闭，前台截屏、录屏不受影响。声明 `ohos.permission.PRIVACY_WINDOW`（normal / system_grant）；异步调用串行排队并用序号避免过期目标覆盖最新状态。
- **验证**：v1.8.9 纯 overlay 在真机最近任务卡片复现泄露；修复后在应用内不按 Home 直接上滑进入最近任务，右侧卡片即显示黑色屏蔽，按 Home 再进最近任务显示「隐私保护中」系统盾牌；重新拉起日志 `mode=false`，`devecocli ui screenshot` 正常截到前台页面。ArkTS 0 error / `npm run check` 全 PASS。
