# 开发踩坑清单

> 记录本项目实际踩过、且容易重复踩的坑。新增条目请附「症状 → 原因 → 解法」。

## HarmonyOS / ArkUI

### 1. HDS 标题栏菜单不吃 `SymbolGlyphModifier`
- **症状**：`HdsNavDestination.titleBar({ content: { menu: [{ icon: new SymbolGlyphModifier($r('sys.symbol.share')) }] } })` 编译通过，真机渲染成**默认圆形箭头**。
- **原因**：`IconType` 类型上声明支持 `SymbolGlyphModifier`（`@hms.hds.hdsBaseComponent.d.ets:1052`），但菜单实际渲染不认。
- **解法**：菜单图标继续用位图 `$r('app.media.ic_share')`；其余位置（页签、卡片、行动按钮）用 `SymbolGlyph` 正常。

### 2. `NavPathStack` 等类型不能 import
- **症状**：`import { NavPathStack } from '@kit.ArkUI'` 报 `10311006`。
- **解法**：不 import，直接当全局类型使用（`private stack: NavPathStack | null`）。

### 3. `List` 的 `padding` 会裁剪内容
- **症状**：列表底部留白写成 `List().padding({bottom: 24})`，最后一条被裁在 padding 边内，出现「内容没铺到底」。
- **解法**：去掉 List padding，改用尾部空 `ListItem` 占位。

### 4. `Area.position.y` 是 `Length`
- **症状**：`onAreaChange` 里 `this.secY[i] = newArea.position.y` 类型报错。
- **解法**：`newArea.position.y as number`。

### 5. 自定义组件不能有 `size` 成员
- **症状**：`SymIcon({ size: 20 })` 编译报错。
- **解法**：改名为 `glyphSize` / `glyphColor` / `glyphWeight`。

### 6. `$$` 双向绑定被字符串替换吃掉
- **症状**：用 `String.replace()` 写入 `.bindContentCover($$this.showGallery, …)` 后，文件里变成 `$this` 或 `this`，报 `Cannot find name '$this'`。
- **原因**：JS 的 `String.replace` 中 `$$` 是「插入一个 `$`」的转义。
- **解法**：用替换函数 `() => '$$this.xxx'`，或单独用 `sed`/编辑工具写入。

### 7. `AVPlayer.VideoScaleType` 语义
- `FIT = 0` 拉伸铺满（不保比例）
- `FIT_CROP = 1` 保比例填充、超出裁切
- `SCALED_ASPECT = 2` 保比例适应、留黑边

> 判定依据：`@ohos.multimedia.media.d.ts` 6817–6846 行注释。别按字面把 `FIT` 当「适应」。

### 8. 多设备与截图
- `devecocli run` 同时连着 USB 与无线设备时必须 `--device <serial>`；
- `devecocli ui screenshot` **不覆盖同名文件**，会直接报错，文件名带版本号；
- 点击坐标是原始 PNG 像素（1260×2720），不是 vp。

## 构建环境

### 9. `module.json5` 被写空
- **症状**：构建报 `JSON5: invalid end of input at module.json5:1:1`，文件 0 字节。
- **原因**：用 PowerShell 内联 `node -e "...$r(...)"` 修改文件，引号/`$` 转义出错，写入了空内容。
- **解法**：改动一律用**脚本文件**（`tools/*.mjs`），写前 `JSON.parse` 校验；出问题 `git checkout -- <file>` 恢复后重做。

### 10. `pnpm` 不可用
- **症状**：`pnpm add …` 报 `Cannot find module 'D:\Node\node_modules\corepack\dist\pnpm.js'`。
- **解法**：用 DSH 随包 node/pnpm：
  - node：`C:\Users\<user>\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\node\bin\node.exe`
  - pnpm：`...\dependencies\pnpm\bin\pnpm.mjs`（用上面的 node 执行）

### 11. dsh-ops `EXECUTOR_UNAVAILABLE`（niubash 硬链接）
- **症状**：所有 shell 命令失败，报 `link …niubash/winuxcmd/usr/bin/awk.exe -> %TEMP%\dsh-ops-niu-exec-*（UNKNOWN）`。
- **原因**：每个执行树从同一 payload 建硬链接，旧树不回收导致链接计数耗尽（0.5.1 的已知并发 bug）。
- **解法**（按代价排序）：
  1. 关闭 DSH 后清 `%TEMP%\dsh-ops-niu-exec-*`，重开；
  2. 用包内 CLI 回收：`node <profile>\node_modules\dsh-ops\bin\dsh-ops.mjs cache reclaim --kind exec-tree --all-hosts-stopped --yes`；
  3. 长期：关掉 dsh-ops 的 shell 替换（改为原生 pwsh），或等插件修复合入。

### 12. 并行编辑导致的假编译错误
- **症状**：`File 'X.ets' is not a module`、`arkts-no-implicit-return-types` 等集中出现。
- **原因**：`service/` 层被同时编辑，构建读到写入中间态。
- **解法**：看文件 mtime，等 30–60 秒后重试；仍失败再读文件确认是否被截断。


### 13. `@Builder` 参数按值传递：开关/计数不刷新
- **症状**：设置页代理开关点了不变色；我的页收藏数在收藏后不变。
- **原因**：状态被当作 `@Builder` 的参数传入（`switchRow(value)`、`shelfRow(fig, sub)`），Builder 子树复用旧参数，父组件重渲染也不会更新这块 UI。
- **解法**：**不要把变化中的状态作为 Builder 参数**。为这类行单独写零参 Builder，在体内直接读 `this.xxx`：
  ```ts
  @Builder proxyRow() {
    ListItem() { Row() { ... Toggle({ isOn: this.proxyOn }) ... } }
  }
  ```
  列表项若依赖状态（如线路行的当前态/延迟），把该状态拼进 `ForEach` 的 key，强制重建。
- **已修**：设置页三个开关（代理/模糊/自动播放）、我的页书架计数、线路行延迟。


### 14. 跨页面清除数据后，其他页仍显示旧数据
- **症状**：设置页「清除浏览历史」成功，但「我的」页书架仍显示旧的条数与缩略图，点进去却是空的。
- **原因**：页面各自缓存了 `Store.history()` 的结果（`@State histCount / covers`），Tab 常驻不销毁，`aboutToAppear` 不会再触发；Store 也没有变更通知。
- **解法**：Store 维护一个版本号，写入 `AppStorage`，页面用 `@StorageProp + @Watch` 订阅：
  ```ts
  // Store
  private static rev = 0;
  private static bump() { Store.rev++; AppStorage.setOrCreate('storeRev', Store.rev); }
  // 收藏/取消收藏/加历史/清历史/加搜索词/清搜索词 末尾调用 Store.bump()

  // 页面
  @StorageProp('storeRev') @Watch('onStoreChanged') storeRev: number = 0;
  private onStoreChanged(): void { this.sync(); }
  ```
- **已接入**：我的页（书架数字/缩略图）、搜索页（历史 chip）。


### 15. LazyForEach 里 `@Prop` 可能收不到更新；BLOCK_DESCENDANTS 会挡掉内层控件
- **症状**：视频竖滑页点「暂停」只是文案变了、画面照播；暂停后点中间的播放键又没反应。
- **原因**：
  1. `VideoPlayer({ paused: this.paused })` 位于 `LazyForEach` 条目内，页级状态变化不一定重跑该条目，`@Prop` 于是停在旧值；
  2. 条目外层写了 `hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)`，**自身拦截且后代收不到事件**，播放器内建的播放键被吃掉。
- **解法**：
  - 加一个 `AppStorage` 兜底信号（`videoTabPaused`），`VideoPlayer` 用 `@StorageProp + @Watch` 合并到暂停逻辑，仅竖滑页启用（`bindGlobalPause`）；
  - 外层改 `HitTestMode.Default`，内层控件才可点；全屏手势层用 `HitTestMode.Transparent` 让点击穿透。


### 16. 全屏页退出后「所有页面顶部下移一截」
- **症状**：详情页点「全屏」进播放器，返回后全站标题都往下掉约一个状态栏的高度（必现）。
- **原因**：应用基线是「布局全屏 + 透明系统栏」（EntryAbility 里 `setWindowLayoutFullScreen(true)`）。播放器退出时把窗口恢复成 `setWindowLayoutFullScreen(false)`，窗口从此不再沉浸，但 Index 的 `Column` 仍按 `topAvoid` 加了一遍顶部内边距 → 状态栏高度被算两次。
- **修法**：
  1. 退出时恢复**应用基线**而不是关闭全屏：`setWindowLayoutFullScreen(true)` + 重新启用并透明化系统栏 + 转回竖屏；
  2. 旋转/恢复系统栏是异步的，延迟 350ms 重新读 `getWindowAvoidArea` 并回写 `AppStorage`（新增 `syncAvoidAreas()`）；
  3. 进入/切换方向后，部分设备会把系统栏重新显示出来，420ms 后再压一次 `setWindowSystemBarEnable([])`。
- **验证**：修复前返回详情页标题 y=269（基准 146 + 123）；修复后 y=146，首页 y=142 不变。


### 17. 全屏播放器标题贴着状态栏/刘海区
- **症状**：进入全屏播放器后，标题与返回键几乎贴着屏幕顶端，落在状态栏/刘海区域里。
- **原因**：控制条按 `topAvoid` 留白，但全屏时系统栏被隐藏，`getWindowAvoidArea(TYPE_SYSTEM)` 返回 0 → 内边距退化为 0。
- **修法**：进入播放器时**先把状态栏/刘海/指示条高度测下来**（`TYPE_SYSTEM`、`TYPE_CUTOUT`、`TYPE_NAVIGATION_INDICATOR`），隐藏系统栏后作为最小内边距：
  `padding top = px2vp(max(topAvoid, statusTopPx)) + 6`，底部同理。
  `syncAvoidAreas()` 在系统栏隐藏时读到 0 不再覆盖已测值。
- **验证**：修复前标题 y≈55px（贴顶），修复后 y≈120px（状态栏高度 + 6vp）。

### 18. `TabBarSymbol` 运行时不存在，`new` 它直接崩
- **症状**：启动即退，hilog 报 `ReferenceError: TabBarSymbol is not defined`（jscrash 日志在案）。
- **原因**：SDK 里 `TabBarSymbol` 只有 `declare class` 类型声明（normal/selected 两个字段），没有 JS 构造器实现。
- **解法**：传普通对象字面量 `{ normal, selected }` 标注为 `TabBarSymbol` 类型——官方博客示例就是这个写法，编译与运行都过。

### 19. Stack 浮层默认居中，顶栏会停在屏幕中部
- **症状**：自绘浮层顶栏出现在屏幕中央、内容从其上方穿过。
- **原因**：`Stack()` 默认 `alignContent` 为 Center，无尺寸的浮层子组件按居中摆放；64 格 Column 又是全高所以只有浮层暴露问题。
- **解法**：浮层布局一律 `Stack({ alignContent: Alignment.TopStart })`，或给浮层子组件显式 `position`。

### 20. 系统 MINI 标题栏在全屏沉浸下压状态栏（两种组合都不行）
- **症状**：`avoidLayoutSafeArea:false + enableComponentSafeArea:true` 时标题行与状态栏图标重叠；`avoidLayoutSafeArea:true` 时内容不穿透到栏下、滚动模糊看不见。
- **原因**：全屏布局下标题栏从 y=0 起排、内部不自带状态栏避让；`enableComponentSafeArea` 只让内容区避让标题栏，不 inset 标题内容；标题栏 `PaddingOptions` 只有 start/end、没有 top 字段可补。
- **解法**：子页面顶栏需要「状态栏避让 + 内容下穿透」时，用自绘覆盖层顶栏（56vp + topAvoid 内边距、滚动后毛玻璃、内容 `clip(false)`），保留 `titleMode(MINI)` 与 `bindToScrollable`。详情/列表/频道已按此实现，勿再回退系统标题栏。

### 21. `@State` 不能存 `Scroller`（也要靠它触发 bindToScrollable 重绑）
- **症状**：`@State feedScroller: Scroller` 报 10905308。
- **解法**：scroller 用普通字段存放，子组件通过 `bindScroller` 回调回填，再用一个 `@State` 布尔位触发父页重建、把真实 scroller 传进 `bindToScrollable([this.feedScroller])`。

### 22. 悬浮栏后黑片：净空要垫滚动末尾，不能垫根容器
- **症状**：悬浮底栏周围一整片纯黑，滚动内容到栏区就消失（像黑板挡住后面内容）。
- **原因**：根容器底 padding 把内容视口截在栏上方够不到栏，栏后只剩地面色。
- **解法**：根容器不留底 padding（保持全高出血），净空垫在各滚动末尾（`FeedList.bottomInset`、面板/页脚底边距、网格 padding.bottom）；滚动容器需 `clip(false)` 才画得到栏下。

### 23. HdsTabs 悬浮栏：高度 56vp 是官方值，底边距不会自动避让导航指示条
- **事实**：`barHeight` 是 HdsTabs 属性；非浮动横向默认 48vp，`barFloatingStyle` 悬浮胶囊默认 56vp（真机 182px @ 3.25）。`barBottomMargin` 默认 0，需显式取底部避让高度（手势条本机 28vp，三键导航更大），否则会压住小白条。
- **影响**：滚动末尾净空 = 56 + 底部避让 + 呼吸。本仓 `Light.tabFloatClearance` 取 118，覆盖到约 48vp 避让的机型；改栏高或边距时要同步。`barOverlap(true)` 时内容自动延伸到栏后。

### 24. 竖滑调音量「一直为 7」：只改本地显示数、且逐帧取整被抹平
- **症状**：全屏左右竖滑，音量 OSD 恒显 7（初始假值），系统音量纹丝不动。
- **原因**：①`setSysVolume` 只更新本地 `@Local sysVolume` + OSD，从未调用系统 `audio.getAudioManager().setVolume(MEDIA, v)`；②每帧增量只有零点几步，再 `Math.round` 回整数被逐帧抹平，浮点累加才走得动；③`onPanStart` 时 `fingerList` 在部分机型为空，Y 基线停在 0 会把首帧算穿（音量被钳到 0）。
- **解法**（对齐基础播控文档《音量设置》）：起点读真实音量/上限（`getVolume/getMaxVolume(MEDIA)`），以手势起点浮点值为基线按累计位移占屏高比例换算（`start + (-offsetY/屏高)*上限`），取整下发系统并同步 `AVVolumePanel`；落点 X 用 `onTouch` 的 `screenX` 兜底判左右半屏。灵敏度：整屏滑动 ≈ 满量程。


### 24. V1 的 `@Observed/@Track` 在 `@ComponentV2` 里不刷新深层状态

- **症状**：控制器 `prepared` 已触发、时长也有值，但界面时长一直 00:00、中央播放键不出现。
- **原因**：`@ComponentV2` 只观察 `@ObservedV2` 对象的 `@Trace` 字段；V1 的 `@Observed/@Track` 在 V2 宿主下不驱动刷新（编译能过、运行静默失效，比编译错误更坑）。
- **解法**：V2 组件持有状态对象时，状态类用 `@ObservedV2` + `@Trace`；混用前先确认宿主是 V1 还是 V2。

### 25. `@Monitor('controller.xxx')` 对嵌套对象路径不生效

- **症状**：`@Monitor('controller.currentTime')` 写了却从不触发（编译警告 `@Monitor needs to monitor the state variables that exist`）。
- **解法**：嵌套对象状态回调用控制器直连回调（cbReady/cbProgress/...）；`@Monitor` 只用于本组件的 `@Param/@Local` 顶层字段。

### 26. 全屏透明层会吞掉下层按钮点击

- **症状**：底部控制条的空白区盖在中央播放键之上，点击播放键毫无反应（自动化与真机一致）。
- **原因**：控制条根 `Column` 宽高 100%，默认命中测试参与拦截，空白区也算它的。
- **解法**：容器底板 `hitTestBehavior(HitTestMode.Transparent)`（子控件仍可点）；图标子节点可再加 `HitTestMode.None` + `accessibilityText` 保可达。

### 27. 网络 HLS 走 `setMediaSource` 不设 mime 会 prepare 失败循环

- **症状**：`createMediaSourceWithUrl(hlsUrl)` + `setMediaSource` 后反复 error→reset→重试，界面时长恒 0。
- **解法**：网络源按官方文档用 `player.url = url`，并在 `initialized` 回调里先 `setPlaybackStrategy(...)` 再 `prepare()`；错误重试必须设上限（如 2 次），prepared 后计数清零。

### 28. `@Monitor('src')` 初次触发与 XComponent onLoad 双建源竞态

- **症状**：UI 读到的控制器与真正 prepared 的不是同一实例（日志有 prepared、界面时长仍 0、缓冲条不动）。
- **原因**：Monitor 在挂载时先触发换源，释放旧控制器后 onLoad 又按旧引用 init，两个实例抢同一 surface。
- **解法**：Monitor 里以 `lastSrc` 去重且 surface 未就绪时直接返回（交给 onLoad 用当前 src 建源）；XComponent id 用实例级唯一值，避免内联/全屏共存撞 surface。

### 29. 直接调用 hvigor 时要自带环境变量；daemon 会内存溢出

- **症状**：`devecocli build` 报 hvigor daemon 00306056（Specification Limit Violation）；直连 `hvigorw.js` 又报 DEVECO_SDK_HOME / java ENOENT。
- **解法**：直连时设 `DEVECO_SDK_HOME=<DevEco>/sdk`、`JAVA_HOME=<DevEco>/jbr` 并把 `jbr/bin` 加进 PATH，加 `--no-daemon`；另注：本机新版 devecocli 已无 `check arkts` 子命令，静态检查用 `devecocli check lint` + 构建。

### 30. 未被引用的依赖也会进包：gsyvideoplayer 让 HAP 从 2MB 胀到 129MB

- **症状**：HAP 129MB，里面全是 ffmpeg 系原生库（ijplayer/video-cache），但代码里零引用。
- **原因**：`oh-package.json5` 里加过 `@ohos/gsyvideoplayer` 试验依赖，hvigor 会把依赖的 HAR 原生库全打进包。
- **解法**：加依赖后立刻核对产物里 `libs/` 体积；不用就从 `oh-package.json5` 删除并 `ohpm install` 同步回收 `oh_modules` 与 lock，必要时 clean 全量重打。

### 31. 全屏按钮图标吞点击，且 `@Event` 默认空函数让显隐判断恒真
- **症状**：详情内联有两个全屏按钮，控制条里那个点了没反应（只会把控制条点没）。
- **原因**：①`@Event onFull` 带默认空函数，代码里 `onFull !== undefined` 永远为真，按钮恒显示但宿主未接线；②按钮内 `SymbolGlyph` 未设 `hitTestBehavior(HitTestMode.None)`，图标吃掉点击、父 Stack 的 `onClick` 不触发（播放键图标有此设置所以正常）。
- **解法**：显隐用显式 `@Param showFullButton` 开关；所有图标按钮的子图标一律加 `HitTestMode.None`；定位点击位置用 dumpLayout 量 bounds，别凭截图估坐标。

### 32. 画面创建后再旋转，缓冲尺寸与新方向不一致被拉伸
- **症状**：全屏横屏后人物被横向拉宽（压扁感），竖屏源转横屏尤甚。
- **原因**：XComponent SURFACE 缓冲在创建时定尺寸，先竖屏创建、播放中再旋转，缓冲不随新尺寸重建而被拉伸到新画面框。
- **解法**：方向在画面创建前定好——进全屏页先按片源比例 `setPreferredOrientation` 并等落定（promise + 350ms，另设 1200ms 兜底）再挂播放组件。官方示例则用按比例显式表面尺寸从源头避开拉伸（见 DESIGN.md 播放器增补）。

### 33. `GestureEvent` 的 `globalX` 是 vp 不是 px（半屏判定单位坑）
- **症状**：全屏竖滑左右分区失效——右半屏上滑仍调音量，整屏都判成音量侧。
- **原因**：`FingerInfo.globalX` 已是 vp 单位，再 `px2vp` 转一次会让右半屏坐标永远小于半宽线；`TouchObject.screenX` 才是 px，两种坐标单位不同不能混算（官方示例代码里也是把半宽转 vp 后再比）。
- **解法**：判定一律把两边换算到同一单位（手指坐标直接按 vp 与组件半宽比较，触摸兜底坐标先 `px2vp`）；半宽用 `onAreaChange` 实测组件宽度，不用物理屏宽猜。

### 34. `AVVolumePanel` 位置参数落到屏外则面板永不显示
- **症状**：代码里明明挂了系统音量面板，滑动时屏幕上什么都不出现（只有自画 OSD）。
- **原因**：示例位置 `y: 1000` 若按 vp 解读已超出横屏高度（388vp），面板画在屏外。
- **解法**：位置取两端单位（vp/px）都落屏内的值（如 `x:24, y:180`），并以真机截图确认浮现（左侧白色竖条随音量升降填充）。注：播放器后按官方示例重构，此面板已随手势层一并移除，本条仅作记录。

### 35. 单条评论上千楼中楼：外层 LazyForEach 也救不了，主线程会卡数秒
- **症状**：打开评论数千条的详情页，评论数据到达后整页卡死约 4–5 秒（XCollie BlockMonitor `vSyncTask` 4410–4996ms），`devecocli ui scrolltoend` 30 秒超时。
- **原因**：`CommentRow` 在单个 ListItem 内对 `children` 全量 `ForEach`。实测第一条评论带 4719 条回复、第二条 1473 条；外层列表虽然是 LazyForEach，单个可见行仍一次性创建数千个 Text。
- **解法**：数据层 `CommentService.capForList()` 每行只保留前 8 条纯文本回复并记录 `childTotal` 真实总数；行内首屏只渲染 3 条，按 20 条步进展开，超出时提示「共 N 条回复，仅显示前 8 条」。同一页面实测从开始加载评论到可交互 5163ms → 394ms，`vSyncTask` 阻塞消失。

### 36. `HtmlUtil.strip()` 会把 `<p>` 里的链接一起删成纯文本
- **症状**：汇总帖正文「原文章跳转。 👉点我跳转」能看到文字，但点了没有反应。
- **原因**：解析把每个 `<p>` 统一 `strip()` 成字符串写入 `ContentBlock.text`，`<a href>` 被 `<[^>]+>` 正则吞掉，组件只剩 `Text(block.text)`。
- **解法**：`SiteService.segmentsOf()` 只从段落 HTML 提取 `<a href>` 为 `ContentSegment { text, href }`，其余标签仍走纯文本；`DetailBody` 对含链接的段用 `Text + Span.onClick` 渲染（链接朱砂色加下划线），回调 `DetailPage.openContentLink()`：站内 `/archives/` 压 `detail` 路由，站外 http(s) 发 `ohos.want.action.viewData`。无链接段落不拆 Span，保持单 `Text` 性能。

### 37. 多视频内容只按内容 id 存离线任务和断点会互相覆盖
- **症状**：同一帖子有「视频 1 / 视频 2」时，缓存按钮只反映第一段；下载第二段会提示“该视频已在离线列表”，或两段共用同一目录/续播进度。
- **原因**：`VideoDownloadService` 的 `taskOf / playlistOf / enqueue / pause / resume / retry / remove / keyReadyOf / ensureKey` 和持久目录名都只以 `itemId` 为键；`PlayerPage` 的断点键也只有 `itemId`。
- **解法**：`VideoDownload` 增 `videoIndex / videoTotal`，全部任务 API 增加 `videoIndex`（默认 0 兼容旧调用）；目录视频 1 保持 `safeName(itemId)`，视频 2 起为 `safeName(itemId)-vN`；详情页切视频后按钮/播放/缓存按当前 `activeVideo` 取任务；`PlayerParams` 增 `resumeId`（`itemId#vN`，单视频保持 `itemId`），`OfflineVideoPage` 重试按 `task.videoIndex` 取对应 m3u8 并在多视频行标题后标「· 视频 N」。

### 38. 同一帖子有时秒开、有时死活加载不出来：CloudFront 403 JS 挑战页
- **症状**：同一条 `/archives/…/` 请求一次 0.5s 返回 200，过一会儿反复 HTTP 403 / Operation timeout；重开应用或换网络又恢复。与帖子内容/图片数量无关。
- **证据**：桌面 `curl` 对 `account.psstbmvbc.cc/archives/169384/`、`allow.psstbmvbc.cc/…` 均返回 HTTP 403、1608 字节的 `<title>Loading</title>` 页面：`var c="e6eee64c2f7fcb3e85c7317c"; … sha256(c+":"+n).slice(0,3)==="000" … document.cookie="mdv="+n+"; path=/; max-age=86400"`；算出 nonce=1009 后带 `Cookie: mdv=1009` 再请求即返回 200、约 174KB 正文页。App 日志对应 `http hop … msg=HTTP 403` / `HTTP 404` / `Operation timeout` 交替出现，说明请求命中哪个 CDN 边缘/域决定成败。
- **原因**：原生 `http` 不执行页面 JS，无法写入 `mdv` Cookie；`HttpClient` 把 403 当作普通失败并在多个轮换域间顺序重试。另一个放大器：`fetchPageQuick` 没有总预算，遇到超时会在 `fetchInternal` 内重试两轮，每个死入口拖 14s+。
- **解法**：`HttpClient` 在状态码判定前读取响应体；识别含 `mdv=`、`document.cookie`、`sha256(` 的挑战页，解析 `var c` 与难度前缀，用 `cryptoFramework.createMd('SHA256')` 在本地枚举 nonce（实测 1010 次/14ms），把 `mdv=<nonce>` 按 origin 缓存 24h，下一次请求通过 `Cookie` 头自动带上并重试（最多 2 次，不执行远端脚本）。`fetchPageQuick` 改为带 8000ms 总预算。
- **验证**：用本机回环测试服务器模拟 403 挑战链：App 首次请求无 Cookie 得 403，本机求解 `nonce=1009`（14ms），第二次带 `Cookie: mdv=1009` 请求返回 200（len=2262、含 articleBody），无人工介入。`devecocli check arkts` 0 error、构建/启动 Smoke PASS、`npm run check` 全 PASS。

### 39. 播放设置面板横屏遮挡整幅画面：改用系统 bindSheet + SIDE
- **症状**：全屏播放器内自绘 `PlayerSettingsSheet` 用 `Stack` 铺满全屏并压 0x8C 黑色遮罩，竖屏遮住约 61% 画面；横屏 `maxWidth:680` 的面板占满几乎整个横向窗口，画面全被盖住。
- **解法**：删除自绘全屏遮罩/面板，只保留内容组件 `PlayerSettingsSheet`；`PlayerPage` 根 `Stack` 绑 `.bindSheet($$this.panelOpen, this.playerSettingsSheet(), {...})`。竖屏 `preferType: SheetType.BOTTOM` + `height: SheetSize.FIT_CONTENT`；横屏且 `viewWidth > 600` 时 `preferType: SheetType.SIDE` + `width: 300` + `SheetSize.LARGE`（侧边只支持全高）。`maskColor: Color.Transparent` + `enableOutsideInteractive:false`：遮罩不压暗画面、点击外部关闭；`backgroundColor: 0xFF1A1A1F` 不透明防底层标题透出。横屏内容 `compact:true` 收紧间距并隐藏手势提示，避免在 388vp 高度内溢出；高度/宽度用运行时状态选择，打开面板时禁止旋转，避免横竖切换时 detent/类型跳变。
- **真机验证**：Mate 60 Pro 竖屏底部面板高度约 44%（原约61%），视频区域保持原始亮度无遮罩压暗；横屏右侧面板宽 300vp（975px/2720px，约36%屏宽），居中 9:16 视频完整落在左侧可见区，源/标题/选项全部可见；点击 1.25× 后 `当前 1.25×` 即时更新，点击“铺满”后 `当前 铺满` 即时更新；点外部遮罩收起并恢复播控。API20 兼容基线包含 `SheetType.SIDE`（API20+）、`bindSheet`、`SheetSize.FIT_CONTENT`。

### 40. 续播迷你条滚动显隐生硬：条件 if 删除/插入无转场
- **原因**：`DetailPage.miniPlayerBar()` 用 `if (condition)` 控制整棵浮层树；`detailScrolling` / `miniDismissed` 变化时组件瞬间上树/下树，没有任何过渡。
- **参考**：官方《出现/消失转场》推荐用 `TransitionEffect` 而非 `animateTo`（Code Linter 也建议 `transition` 替代 `animateTo`）；`TransitionEffect.asymmetric` 可独立配置进场/退场；`OPACITY + translate` 适合底部胶囊从下方淡入、下滑淡出。
- **解法**：在 `DetailPage` 给 `miniPlayerBar` 根 Column 加 `.transition(this.miniBarTransition)`：进场 `OPACITY` + `translate({y:24})`、`C.durEnter=200ms / Curve.EaseOut`；退场 `OPACITY` + `translate({y:18})`、`C.durExit=140ms / Curve.EaseIn`。只加转场，不改 `bindSheet` 无关结构，不把迷你条改成模态；`detailScrolling` 与 `miniDismissed` 原条件仍负责触发，因此不会挡住正文滚动或改变净空。

### 41. 最近任务快照泄露页面内容：PAUSED/HIDDEN 时临时开启系统隐私模式，回前台关闭
- **需求**：切后台/锁屏的最近任务卡片不能出现页面内容；应用前台截屏、录屏必须保持正常。
- **错误尝试**：v1.8.9 只在 `HIDDEN` 回调里把 `AppStorage('showPrivacyMask')` 置 true 并切换页面 `Stack` 遮罩。日志能看到 `privacy mask on`，但真机从最近任务进入时卡片仍显示真实页面——ArkUI 状态更新/下一帧晚于系统生成最近任务快照，纯应用层 overlay 来不及进入快照；而且直接上滑进多任务时窗口只进入 `PAUSED`，还没到 `HIDDEN`。
- **正确方案**：保留 `PrivacyMask` 作为兜底，并在直接上滑进多任务（`PAUSED`）及切后台（`HIDDEN`）时调用 `mainWindow.setWindowPrivacyMode(true)`，让系统在最近任务中显示「隐私保护中」遮罩；`SHOWN`、`RESUMED` 与 `onForeground` 立即调用 `setWindowPrivacyMode(false)`，所以前台截屏、录屏正常。`PAUSED` 分支读取 `mainWindow.getWindowStatus()`，若为 `FLOATING` 或 `SPLIT_SCREEN`（仍可见只是失焦）则跳过，避免分屏/自由窗口误遮罩。窗口对象用 `getMainWindowSync()` 获取；系统调用串行排队并用序号丢弃过期目标，避免快速前后台切换时 true/false 乱序。需声明 `ohos.permission.PRIVACY_WINDOW`（normal / system_grant）。API20 兼容基线可用。
- **真机验证**：Mate 60 Pro：在应用内**不按 Home**，直接慢速上滑进入最近任务，日志 `privacy mask on (window paused)` → `privacy window mode=true` → `OnSetWindowPrivacyMode succeed`，右侧应用卡片从进入即显示黑色屏蔽（不露页面）；按 Home 后再进最近任务同样显示黑色盾牌「隐私保护中」。重新拉起应用后 `privacy mask off (window shown/resumed)` → `privacy window mode=false`，`devecocli ui screenshot` 正常截到前台页面。`devecocli check arkts` 0 error，`npm run check` 全 PASS。
