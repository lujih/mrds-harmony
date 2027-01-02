# 平板端 UI/UX 设计规范（ARENA · 展开的刊物）

> 2026-12-29 · 基于 `v1.9.0`（versionCode 1000037）+ `main@2920ee0` 的平板端适配。
> 走查与验证设备：**MatePad Air 12 模拟器**（`127.0.0.1:5555`，2800×1840 px，VPR 2.25 → 横屏 **1244×818vp**，HarmonyOS 7.0.0 / API 26）。
> 本文件既是设计说明，也是后续平板迭代的验收依据。代码实现见文末「实现映射」。

---

## 1. 设计判断

手机端把 ARENA v5 做成了「一本竖排的夜间刊物」：近黑纸面（`C.ground #0A0A0C`）、暖白正文（`C.paper #F4F0E8`）、朱砂唯一强调色（`C.flame #F4502F`）、大刊头 + 期号 kicker + 刊头下的头条与列表。

平板端不是把这一页等比放大，而是让它 **展开成一张大报（broadsheet）**：

| 手机（折叠的一栏） | 平板横屏（展开的大报） |
| --- | --- |
| 单列自上而下，680vp 阅读宽居中 | 1040vp 编排宽；头条横排成「左图右题」的封面故事，下方是更密的多栏索引 |
| 底部悬浮玻璃胶囊页签 | 左侧 96vp 固定导航栏（HDS 纵向页签），内容区整块归内容 |
| 一屏一个焦点 | 一屏两个焦点：左栏身份/刊头 + 右栏目录（我的页）；四列频道目录（频道页）；双列推荐（搜索页） |
| 封面 208 高、缩略图 64 | 头条封面 340 高（16:10）、行卡缩略图 84、标题与分节标题各升一档 |
| 短视频竖屏满屏 | 竖屏视频收进 600vp 居中舞台，两侧留黑，不把 9:16 内容裁成满屏 |

**设计句**：把「每日大赛」当成一份每日发行的赛事特刊——手机上是通勤时单手翻的窄版，平板是摊在桌面上的对开大版；左侧目录栏是刊物的「版次索引」，不是通用 App 的汉堡菜单。

**不改变的品牌资产**：三层近黑面色、暖白纸色、朱砂单色、30–38 / 800 的刊头字重与负字距、`DAILY ARENA · MM.DD · 第 N 期` 的 kicker、`C.surface` 卡片 + 1vp `C.line` 描边 + 16 圆角、`GlassPanel` 玻璃浮卡与 `AmbientGlow` 环境光。平板只复用并放大这套语言，不引入新色相、新字体族、新圆角体系。

**克制原则**：每页只允许一个主视觉焦点；不新增装饰、渐变、阴影（除既有玻璃卡与品牌柔影）；沿用 8vp 栅格；正文 / 功能文字跟随系统字号、不设 `maxFontScale` 上限。

---

## 2. 设备与断点

### 2.1 实测设备事实（MatePad Air 12 模拟器）

| 项 | 数值 |
| --- | --- |
| 物理分辨率 | 2800 × 1840 px（横屏） |
| 显示密度（`ui display list` 的 vpr） | 2.25 |
| 逻辑尺寸 | 1244 × 818 vp（横屏）；竖屏时为 818 × 1244 vp |
| 宽屏侧栏 | `Layout.navRailWidth = 96` vp → 216 px |
| 侧栏下方页签内容区 | 1244 − 96 = **1148 vp**（`onAreaChange` 上报的就是该值） |
| 宽屏内容宽 | `Layout.wideWidth = 1040` vp（含两侧 `pageH` 20），在 1148 vp 内容区中居中 → `sidePad = (1148 − 1040) / 2 = 54` vp；刊头文字左缘 = 96 + 54 + 20 = 170 vp = 382.5 px，与模拟器实测 x=383 px 一致；内容右缘 383 + 1000×2.25 = 2633 px，与实测频道副标 2634 px 对齐 |

> 换算全部以 `vpr = 2.25` 为准（`devecocli ui display list --all --format json`）。此前按 1440px/680vp 估算的 2.118 是错的，本文档修正为 2.25。

### 2.2 断点（窗口宽度决定档位，页面内容区宽度只用于居中，`common/Layout.ets`）

| 档位 | 宽度 | 典型设备 | 内容宽（含页边距） | 主导航 | 列数 |
| --- | --- | --- | --- | --- | --- |
| compact | `< 720vp` | 手机、窄分屏 | = 视口宽度（页边距 20） | 底部悬浮胶囊栏 | 频道 2 列（600–719vp 3 列）/ 搜索推荐 1 列 / 信息流单列 |
| medium | `720 ≤ w < 1080vp` | 竖屏平板、折叠屏展开、半屏分屏 | `min(w, 800)` 居中 | 底部悬浮胶囊栏 | 频道 3 列 / 推荐 1 列 / 信息流单列 + 16:9 大封面 |
| wide | `≥ 1080vp` | 横屏平板（本机 1244vp）、2in1、大窗 | 浏览类 `min(w, 1040)`；阅读类 `min(w, 800)` | **左侧 96vp 固定导航栏** | 频道 4 列 / 推荐 2 列 / 我的双栏 / 头条横向 |

- 断点档位只看**窗口宽度**：`Index` 根列 `onAreaChange` → `Layout.isWide(windowWidth)`，写入 `AppStorage 'wideLayout'` / `'windowWidthVp'`（`aboutToAppear` 先用显示尺寸给初值）。浏览类页面统一调用 `Layout.browseWidth(width, wideMode)` / `browseSidePad(width, wideMode)` / `heroHeightFor(width, wideMode)`：`width` 是扣除 96vp 侧栏后的内容区宽度，只用于把内容居中；**不能**再按 `width` 自判 wide，否则 1080–1175vp 窗口会出现「有侧栏但内容仍是 800vp / 竖排头条 / 频道 3 列」的混合态。阅读/设置类始终 `Layout.readSidePad(width)`。
- 侧栏模式下页面滚动末尾不再保留悬浮栏净空：`Light.tabFloatClearance` 换成 `Layout.railBottomClearance`（24vp）；短视频操作栏底部 = `bottomAvoid + 24vp`。

### 2.3 新增令牌

| 令牌 | 值 | 用途 |
| --- | --- | --- |
| `Layout.wideMin` | 1080 | wide 断点 |
| `Layout.mediumWidth` / `wideWidth` / `readWidth` | 800 / 1040 / 800 | 三档内容宽 |
| `Layout.navRailWidth` | 96 | 宽屏左侧导航栏（与 HDS 纵向页签默认宽一致） |
| `Layout.heroWideHeight` | 340 | 横向头条卡高度 |
| `Layout.shortVideoWidth` | 600 | 平板上短视频舞台宽 |
| `Layout.heroHeight(width)` | 208 / 按内宽 ×9/16 / 340 | 头条封面高度（手机 / 竖屏平板 / 宽屏横向） |
| `C.fsMastheadWide` | 38 | 宽屏刊头 |
| `C.fsHeroWide` | 26 | 宽屏横向头条标题 |
| `C.fsStatWide` | 28 | 宽屏「我的」事实数字 |
| `T.mastheadTrackWide` | −1.7 | 宽屏刊头字距（38 × −0.045） |
| `T.heroLineWide` | 36 | 宽屏头条标题行高（26 × 1.36） |

手机侧所有旧令牌值保持不变。

---

## 3. 导航

### 3.1 三档形态

```
compact / medium（< 1080vp）
┌──────────────────────────────┐
│           页面内容            │
│                              │
│      ╭─────────────────╮     │
│      │ 首页 频道 视频 搜索 我的 │  ← 底部悬浮玻璃胶囊（56vp，ADAPTIVE 材质）
│      ╰─────────────────╯     │
└──────────────────────────────┘

wide（≥ 1080vp）
┌────┬───────────────────────────────┐
│ ⌂  │                               │
│首页 │        页面内容（1040vp 居中）   │
│ ⊞  │                               │
│频道 │                               │
│ ▣  │                               │
│视频 │                               │
│ ⌕  │                               │
│搜索 │                               │
│ ☺  │                               │
│我的 │                               │
└────┴───────────────────────────────┘
```

### 3.2 实现要点（`pages/Index.ets`）

- **单一 `HdsTabs` 实例**按系统能力拆成两条恒定分支（API 23+ 与 API 20–22）。API 23+ 分支：窄屏为官方悬浮玻璃页签；宽屏时同一实例切换 `.vertical(this.wideNav)`、`.barPosition(BarPosition.Start)`、`.barWidth(Layout.navRailWidth)`、`.barHeight('100%')`、`.barBackgroundColor(C.ground)`，并把 `.barFloatingStyle(...)` 置为 `undefined`。API 20–22 分支不调用 API 23 的 `barFloatingStyle/hdsMaterial`，只切 `vertical/barPosition/barWidth/barHeight`。两条分支**内部**跨 1080vp 断点只变属性、不换子树，五个 `TabContent` 不被销毁，滚动位置 / 搜索词与结果 / 短视频索引得以保留（PR #7 评审 P1 修复）。
- `hdsFloatingSupported` 在进程生命周期内不变，因此外层能力分支不会在运行时翻转；`.barFloatingStyle` 只在支持的 API 上调用，保留 API 20–22 兼容降级。页签仍是 `BottomTabBarStyle` + `TabBarSymbol` 双色图标（未选 `paperSoft` / 选中 `flame`），选中高亮胶囊由 HDS 系统绘制，未自绘。
- `scrollable(false)`，只能点按切换；`onChange` → `onTabChange(index)` 统一写入 `currentIndex` 与 `AppStorage 'mainTabIndex'`（短视频流的播放启停依赖它，行为不变）。
- 侧栏不动 `mainNavBarVisible`、`ShortVideoTab` 的 `isActive()` 判断（`mainTabIndex === 2 && mainNavBarVisible`）。
- 侧栏不覆盖内容：它是布局流内的一列，页面 `onAreaChange` 拿到扣除侧栏后的内容区宽度；`wideLayout` 是唯一宽屏依据，首帧由 `windowWidthVp` 播种（宽屏时内容区 = 窗口 − 96vp），`ShortVideoCard` 初始舞台同样按此口径并封顶 600vp，避免首帧按整屏宽排版/建 surface。
- 手机/竖屏平板（非 wide）保留原有底部悬浮胶囊栏形态。

---

## 4. 页面蓝图

### 4.1 首页（`HomeTab` + `FeedList` + `PostCard`）

- **刊头**：38/800、字距 −1.7；kicker 行 `DAILY ARENA · MM.DD · 第 N 期` 不变；右侧 40 圆形搜索键；左右 `C.pageH + sidePad` 对齐 1040vp 内容宽。
- **宽屏头条（`PostHero wide`）**：横向卡，左 `6/11` 为封面 `NetImage`（`heroHeight=340`，约 545×340 → 16:10；`targetWidth:1080`），右 `5/11` 为文字区（内边距 20/24）：标题 `fsHeroWide 26 / 700`、行高 36、最多 2 行；下方作者 / 日期 / 角标元信息行不变；「头条」朱砂角标与真实角标仍压在封面左上/右上。
- **最新列表**：`SectionHead` 宽屏 20/800（`fsLg`），副标「已加载 N 条」、右端「刷新于 HH:mm」不变。
- **行卡（`PostRow wide`）**：缩略图 84×84、间距 16、标题 17/Medium（`fsTitle`，行高 24，2 行）、元信息 12。非宽屏仍为 64×64 + 15。
- **骨架（`skeleton()`）**：宽屏骨架严格镜像横向头条——左 6/11 的 `heroH` 高封面块 + 右 5/11 三行文本条；非宽屏仍为 `heroH` 封面 + 三行；下方 5 行骨架缩略图在宽屏同步为 84。真实数据与骨架同高，加载完成不跳版。
- **竖屏平板（medium）**：仍单列，但封面保持 16:9 随内容宽增高（800 内容宽 → 内宽 760 → `heroH = 428`），不再出现 760×208 的扁条。
- **状态**：网络错误/空态/重试三按钮沿用既有居中布局；页面不再有底部页签遮挡，底部净空仍保留 `bottomInset`。

### 4.2 频道（`CategoryTab`）

- 刊头 38；`SectionHead('全部频道', '20 个分类')` 宽屏 20。
- Grid：2 / 3 / 4 列（`<600` / `600–959` / `≥960` 内容宽）；宽屏单卡最小高 72（手机/竖屏 64），间距 10，圆角 12、`C.surface` + `C.line`、`chevron_right` 16。20 个固定频道在宽屏排成 5 行 × 4 列，一屏可完整看到全部目录。
- 尾行「已显示全部 20 个频道」跨列；底部留 `12 + Light.tabFloatClearance`。

### 4.3 搜索（`SearchTab`）

- 刊头 38；搜索框 54vp 胶囊全宽（1040vp），不缩窄——它是本页主操作。
- 推荐搜索卡：宽屏下 `Flex wrap` 双列，每词行宽 50%、行高 48、`radiusL` 16；手机/竖屏整行。6 个编辑精选词 → 3 行 × 2 列；展开「全部推荐词」后 10 词 → 5 行 × 2 列。
- 分节头、历史胶囊、建议面板、结果态 `FeedList` 全部沿用；搜索结果在宽屏也会走横向头条 + 宽行卡。

### 4.4 我的（`MineTab`）

- 宽屏双栏：左 `5/11` 档案玻璃卡（刊头 38、说明句、身份行、三等分事实数字 28/700）；右 `6/11` 内容分组（「内容 / 本机内容」分节头 + 5 行玻璃卡：我的收藏 / 稍后再看 / 浏览历史 / 设置 / 关于）。`Row space 20`，两侧由同一个 `C.pageH + sidePad` 对齐。
- 手机/竖屏保持单列纵向堆叠。
- 页脚（合规声明、版本号、18+ 徽标）通栏，左右与内容宽对齐。
- **环境光**：`AmbientGlow` 的下半屏渐隐层改为铺满整高、自顶部 `#000A0A0C` 透明起、至 `#FF0A0A0C` 在 72% 处收干；修掉横屏平板上原来在 40% 高度出现的一条横向色阶断线。

### 4.5 短视频（`ShortVideoTab`）

- `tabletColumn = Layout.isMedium(width)`：≥720vp 时竖屏 Swiper 宽收进 `600vp` 并居中（`Stack alignContent Center`），手机仍 100% 满屏。
- 播放、静默预加载、索引驱动、评论弹层等逻辑不变；宽屏取消底部悬浮栏后由侧栏承担切换。

### 4.6 阅读 / 设置类页面（`readSidePad` → 800vp）

详情页、收藏/稍后再看/历史列表、设置、离线视频、诊断、关于、隐私合规：在平板上统一按 **800vp** 行宽居中（`Layout.readSidePad`），不再随窗口拉宽。理由：这些页面以长段落、表单行、日志文本为主，中文正文 16sp 在 760vp 内宽下约 47 字/行，符合舒适行长；表单行「左标题 + 右动作」也不会被拉到 1000vp 两端。

- 详情页的封面/正文/评论整体 800 居中；封面改为滚动区顶部恒留顶栏高度后的 4:3 圆角版画（左右 20vp 页边距、1vp 描边），标题（24/800、行高 `T.displayLine` 32、最多 3 行）与元信息（13sp muted）移到图下地面色，不再被顶栏遮挡；加载/错误态同样用 `readSidePad` 对齐；
- 设置页的开关行、地址输入框、按钮在 800 内按原有比例排布；实测 x 范围 653 → 2255px 居中于内容区；
- 关于页的版本事实格、声明段落同宽。

### 4.7 年龄确认页

居中列不变；说明段落加 `.constraintSize({ maxWidth: 560 })`，平板上不再拉成一行超长文本；主按钮仍 `maxWidth: 280`。

---

## 5. 可访问性与交互保持

- 所有触控目标 ≥48vp（搜索键、推荐词 48、频道卡最小 64/72、列表行 68、按钮 48+）保持；侧栏每项由 HDS 纵向页签承载，命中区为整项。
- 所有文本仍不设 `maxFontScale` 上限（R7）；新增字体大小全部走 `Theme` 令牌，无裸十六进制色值（R8）。
- 侧栏选中态不仅靠颜色：系统高亮胶囊 + 朱砂图标/文字双重表达；保留 `accessibilityText` 语义（文本节点）。
- 宽屏不引入悬停依赖；所有操作仍为点按；滚动区域用弹簧边缘、`scrollBar(Off)`。
- 既有动效/减弱动效策略未改动。

---

## 6. 实现映射

| 文件 | 改动 |
| --- | --- |
| `common/Layout.ets` | 断点常量、三档内容宽、`centeredPad/browseWidth/browseSidePad/heroHeightFor/readSidePad`、`railBottomClearance`、`isMedium/isWide` |
| `common/Theme.ets` | 平板字号/字距/行高令牌（`fsMastheadWide/fsHeroWide/fsStatWide/mastheadTrackWide/heroLineWide/displayLine/rowTitleLine`）、`videoTextScrim/videoTextShadowColor/glowFadeClear/glowFadeOpaque` |
| `pages/Index.ets` | `wideNav` 状态、按系统能力恒定的单一 `HdsTabs` 动态属性切换（不重建页签子树）、根列发布 `wideLayout/windowWidthVp`、`onTabChange` 统一回写 |
| `view/PageMasthead.ets` | `@Prop wide` 切换大字号与字距 |
| `view/HomeTab.ets` | 订阅 `wideLayout`：传刊头、按侧栏/悬浮栏切换 `FeedList.bottomInset` |
| `view/FeedList.ets` | 订阅 `wideLayout`（`@Watch`）；`browseSidePad/heroHeightFor`；首帧按 `windowWidthVp − 96` 播种；`PostHero/SectionHead` 传 `wide`；宽屏骨架镜像 |
| `view/PostCard.ets` | `PostHero` 横向 6/5 分栏与自适应标题；`PostRow` 直接 `@StorageProp('wideLayout')`（避开 LazyForEach 复用节点 `@Prop` 不更新）；行高走 `T.titleLine/T.rowTitleLine`；`SectionHead.wide` |
| `view/CategoryTab.ets` | 订阅 `wideLayout`：2/3/4 列网格、72 最小高、`railBottomClearance`；刊头/分节头随宽屏放大 |
| `view/SearchTab.ets` | 订阅 `wideLayout`：推荐词 50% 双列；刊头放大；侧栏净空 |
| `view/MineTab.ets` | 订阅 `wideLayout`：宽屏双栏；`MineFactCell.wide` 数字 28；刊头 38；侧栏净空 |
| `view/ShortVideoTab.ets` | 平板 600vp 居中舞台；`wideLayout` 驱动 `bottomClearance`（侧栏 24vp） |
| `view/ShortVideoCard.ets` | 首帧舞台按窗口口径播种；文字投影 `Light.videoTextShadowColor`；加载/缓冲底衬 `Light.videoTextScrim` |
| `view/LightChrome.ets` | 环境光渐隐层整高多段渐变，消除横屏色阶断线 |
| `pages/DetailPage, SettingsPage, OfflineVideoPage, DiagPage, AboutPage, PrivacyPage, ListPage` | `Layout.sidePad` → `Layout.readSidePad` |
| `tests/source_contracts.test.mjs` | 新增 21 条平板/手机契约断言（断点、单实例侧栏、窗口级口径、首帧种子、列数/双栏/舞台、令牌、详情重设计、视频底衬等） |

---

## 7. 验证记录（MatePad Air 12 模拟器）

> 2027-01-02 PR #7 评审返工后复验：基线 `main@4966620`（v1.9.3）+ 平板 `a907db9` + 手机 `33bb6b9` + 返工改动；构建 `devecocli build`（debug，2027-01-02 22:33:30，3,418,766 bytes），安装到 `127.0.0.1:5555`（`--replace`）。首轮 2026-12-29 的走查记录保留在下方最早一轮验证中。

| 检查 | 结果 |
| --- | --- |
| `devecocli check arkts --project MrdsApp` | 0 error / 43 warning（72 文件；warning 数与 main 基线一致，均为既有权限/异常处理提示） |
| `node tools/lint_ui.mjs` | PASS（新增违规 0，历史令牌债 46 条登记） |
| `node tests/source_contracts.test.mjs` | PASS（含本次新增 21 条平板/手机契约） |
| `node tests/docs_links.test.mjs` | PASS（现行文档白名单含 TABLET-UIUX.md / PHONE-UIUX-2026-12-29.md） |
| 宽屏启动（单 HdsTabs） | 通过：同意隐私门后进入首页，左侧 96vp 纵向页签（文字 x=85，y=568/752/936/1120/1304），刊头 38 位于 x=383，无崩溃（`90-reviewfix-launch` / `91-wide-home.json`） |
| 首页真实信息流（宽屏） | 通过：横向头条卡「头条」角标 x=412、标题 x=1665（6/11+5/11 分栏）、「最新」分节头、「已加载 29 条」「刷新于 22:36」；网络中途 `budget timeout`，点「重试」后恢复 |
| **跨断点状态保持（P1 返工）** | 通过：横屏向下滚到首条可见「糖心Vlog极品新人 沈心安…」（y=269，`92-wide-scrolled`）→ 转竖屏（1840×2800）后首屏仍是同一条（y=238）且后续条目顺序一致（`93-portrait-state`，底部悬浮栏出现、刊头回到 30）→ 转回横屏（2800×1840）仍是同一条（y=269，`95-wide-back2`），未回到顶部/未重新加载 |
| **页签保持 + 列数切换（P1 返工）** | 通过：横屏点侧栏「频道」→ 4 列（x=421/989/1558/2126，`96-wide-channel`）→ 转竖屏仍停留在「频道」页签、3 列（x=103/681/1258，`97-portrait-channel`）→ 转回横屏仍为频道、4 列 + 侧栏恢复（`98-wide-channel-back` 截图确认侧栏/网格无错位） |
| **1080–1175vp 口径（P2 返工，数值校验）** | `wideLayout=true`、内容区宽 = 窗口−96：窗口 1080 → 内容区 984 → browseWidth 984、sidePad 0、heroH 340、4 列；1100 → 1004 / 0 / 340 / 4 列；1175 → 1079 → 1040 / 19.5 / 340 / 4 列；1079（非 wide）→ 内容区 1079 → 800 / 139.5 / 428 / 3 列。不再出现「侧栏已出现但页面停在 800vp 竖排头条」 |
| 详情页（手机端重设计） | 2026-12-30 在 Mate 60 Pro 模拟器复验通过：`80-detail-redesign.png`（图集）、`81-detail-video-redesign.png`（视频详情：标题 3 行、元信息、播放、视频 1/2、缓存、正文）。本轮 rebase 后未再跑手机模拟器视觉复验 |
| 首页/频道/搜索/我的/短视频/设置/关于/详情/分类页/搜索结果（首轮 2026-12-29） | 首轮记录均通过（当时基线 v1.9.0 + 5ee6273）；其中搜索双列、我的双栏、短视频 600vp 舞台、设置/关于 800vp、分类页与搜索结果的宽屏表现见上文页面蓝图与 `.uiux-review/tablet/70–74*.png` |

**未能在本轮实机验证（如实说明）**：

- 1080–1175vp 为数值口径校验（数值脚本与源码契约），未在自由窗口/分屏下真机截图；分屏 <720 窄档亦未实测。
- 系统字体 1.3×/1.6×/2.0× 下侧栏与各页未走查。
- 本轮 rebase 到 v1.9.3 后未重新启动手机模拟器（Mate 60 Pro 已停止）做手机端视觉复验；手机端修复沿用 2026-12-30 验证结论。
- 播放器页与横屏片源短视频舞台在平板上的表现未复验。

---

## 8. 后续建议

1. 信息流数据量大时，可评估宽屏把「最新」行卡排成两列（本版未做，避免改动 LazyForEach/Reusable 结构带来的回收风险）。
2. 详情页可进一步做「左正文 760 + 右相关推荐 320」双栏版式（需真实数据时设计验证）。
3. 真机/空闲模拟器复验系统大字号、自由窗口与手机端在本轮 rebase 后的视觉回归；详情页新 4:3 封面在平板宽屏下的观感。
4. 可后续抽取共享组件降低重复：ShortVideoCard 与 PlayerPage 的加载底衬状态徽标、FeedList 骨架与真实卡片几何常量。