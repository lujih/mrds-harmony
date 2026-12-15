# 重构设计 03：ArkUI 页面壳、图片组件与可访问交互

> 范围：`entry/src/main/ets/pages`、`view`、`common/Theme.ets` 以及它们依赖的服务接口。
> 目标基线：HarmonyOS 7 / API 26.0.0；项目为 Stage 模型，V1 `@Component` 与 V2 `@ComponentV2` 并存。
> 关联发现：主报告 R-05、R-06、R-11、R-13、R-15、R-16、R-17。
> 说明：以下 API 依据来自 `devecocli docs`（`@Reusable/aboutToReuse`、`@Builder` 参数传递、`Area.globalPosition`、`backgroundBlurStyle`、`display` 等），未做设备级 UI 自动化；带“待真机”的为静态推断。

## 1. 现在的 UI 层真正的根问题

不是颜色/圆角不统一，而是**组件实例生命周期与数据生命周期不一致**：

- 1158 行的 `DetailPage` 与 1215 行的 `SettingsPage` 同时承担数据加载、导航、媒体、表单、样式、埋点/诊断、全局状态同步；单页状态 20+ 个，很多是历史遗留未使用（`DetailPage.inlinePlaying/pageW/pageH/commentLimit`，两个空 `onShown`、空 `onAreaChange`）。
- 组件用 `@Reusable` 复用时，状态和子组件实例被保留；但 `NetImage` 只在 `aboutToAppear` 加载一次，`@Prop src` 变化不触发重载，也没有 `aboutToReuse`。长列表复用后会显示旧图，这是当前最确定、用户可见的 UI 缺陷（`view/PostCard.ets:174-196`、`view/NetImage.ets:26-44,69-127`）。
- V1 `@Builder` 的传参语义被混用：`MineTab.factCell(count,label,mode)` 多参数按值传递，`@State favCount` 更新后构建函数里的 UI 不会随参数动态刷新（`view/MineTab.ets:326-365`）；正确示例是同一个文件里的 `groupRow(row)`：单参数、调用处传对象字面量，按引用刷新。
- 交互元件以 `Text/Row/Stack + onClick` 为主，状态多为视觉模拟：开关只是 `Row`（`SettingsPage.ets:29-51`），不是可识别的 Toggle；多处 30/32/34/38/40vp 可点区域低于 48vp；选择性 `maxFontScale(1.15/1.2)` 和固定 60/66 高度在大字体下裁切信息。
- 响应式只做了一半：`Index.screenW` 与 `FeedList.sidePad` 在 `aboutToAppear` 用 `display.getDefaultDisplaySync()` 取一次，之后旋转/折叠/分屏/自由窗口变化不更新；EntryAbility 已发布 `leftAvoid/rightAvoid`，UI 没有消费；只有 FeedList 有 680vp 最大阅读宽度，详情/评论/隐私/设置/我的在平板铺满。

## 2. 核心缺陷与修法（按优先级）

### 2.1 NetImage 生命周期重构（P1，先修）

**现状**：`NetImage` 以 `@State pm` 保存 PixelMap；`aboutToAppear` 调一次 `load()`；`PostRow` 是 `@Reusable`，复用只更新 `this.item`。官方 `@Reusable` 文档说明复用会保留状态上下文并递归调用子组件 `aboutToReuse`；`@Prop` 重新渲染不会重跑 `aboutToAppear`。因此 `src` 换了、`pm` 仍是旧图。另有 LRU 键不一致：`ImageLoader.cached()` 用 `keyOf(url,width)` 查表却 `touch(url)`（`service/ImageLoader.ets:78-84, 338-345, 409-415`），复用/全屏多尺寸下淘汰顺序失真；`trim()` 不释放 PixelMap 原生内存（`ImageLoader.ets:362-378`），`trimToBytes` 也不释放，`releaseAll` 却会释放仍被可见 Image 引用的 PixelMap（`ImageLoader.ets:381-407`）。

**目标接口**：

```ts
@Component
export struct NetImage {
  @Prop @Watch('onSourceChanged') src: string = '';
  @Prop targetWidth: number = 720;
  // 其他视觉 props 省略
  private generation: number = 0;
  private disposed: boolean = false;

  aboutToAppear() { this.disposed = false; this.bind(this.src); }
  aboutToDisappear() { this.disposed = true; this.generation++; }
  aboutToReuse(params: Record<string, Object>) { /* 从 params 更新 src 后 bind */ }
  aboutToRecycle() { this.disposed = true; this.generation++; this.pm = undefined; }
  onSourceChanged() { this.bind(this.src); }
  private bind(src: string) {
    const gen = ++this.generation;
    this.pm = undefined; this.failed = false;
    // 读取 active 缓存或跨组件共享的载入 Promise；完成后仅在 gen 匹配且未销毁时 apply
  }
}
```

- `bind` 的行为：相同 `(src,targetWidth)` 且已有缓存可直接复用；正在 inflight 可 await 同一个 Promise，但组件侧仍用 generation 防止旧回调覆盖；失败重试一次并保留可重试状态。
- 缓存层把 PixelMap 引用/释放集中管理：组件只在当前有效的 key 上持有引用；淘汰时减少引用，只有无人使用时才 `release`。若 ArkUI 无法安全计数，就由 `NetImage` 自己持有并由 Image 使用副本/或让缓存只存原始字节，避免“共享 PixelMap 被提前 release 导致可见图变空”。`releaseAll()` 在内存告警时只丢缓存索引，不强制 release 仍被组件引用的实例。
- `ImageLoader.cached()`/`putMem()`/`trim()` 的 key 全链路统一为 `cacheKey(url,width)`；LRU 更新使用该 key。
- 磁盘缓存加总大小上限 + LRU 元数据（或按 mtime 清理），文件读写改异步/分片，解码在后台线程；错误删除只针对不可恢复的解码错误（不要一次解码 OOM 就删掉有效磁盘图）。
- 回归：快速滚动 Feed 3,000 项、改变收藏顺序、清空历史后重新进入、图片加载中复用组件、切换 blurCover、打开全屏图集/退出；观察缩略图不串图、无崩溃/无空图/内存回落。

### 2.2 大页面拆分（DetailPage / SettingsPage，P1/P2）

**DetailPage 拆为**（页面只做组合）：

| 单元 | 职责 | 依赖接口 |
| --- | --- | --- |
| `DetailViewModel`/`DetailState`（V1 可放页面私有类 + 显式 `@State` 镜像，或统一迁移到 V2 的 `@ObservedV2/@Trace`，不混用） | 单次 `load(itemId/url)`、请求代次、loading/error/offline、详情数据 | `ContentRepository.loadDetail()`、`OfflineRepository.load()` |
| `DetailActionBar` / `DetailMoreMenu` | 播放入口、收藏/取消、稍后再看、复制/浏览器；只发意图 | callbacks 或 `LibraryRepository` |
| `DetailMedia` | 标题/封面/多段视频选择；传给播放器的 `PlaybackRequest`（id,url,title,startMs） | `ResumeStore` |
| `DetailCommentsSection` | 评论加载/分页/提交状态机、输入草稿、失败重试 | `CommentRepository`（返回 Result，不再静态 lastError） |
| `OfflineAction`（可选，若产品保留图文离线） | 与收藏解耦的离线缓存按钮/状态 | `OfflineRepository` |
| `DetailTopBar` | 自绘顶栏、返回、更多菜单、状态栏 inset | 页面传入滚动状态 |

关键契约：

- `loadDetail(url)` 返回本次请求结果 `{ok, detail|error}`；页面/VM 用递增 `requestId` 丢弃过期响应。`aboutToDisappear` 之后不再改状态、不再 toast（toast 由页面存活检查或统一反馈器做）。
- 删除内联播放器残留状态/注释/空回调；`resume` 通过显式订阅或返回页面 `onShown` 刷新，不再把 `AppStorage('playerClosed')` 当作跨页事件总线。
- 收藏只 toggle 收藏；离线是独立动作。取消收藏不删除离线文件（要删另提供明确操作/确认）。这样修掉当前 `DetailPage.ets:382-403` 的隐式数据删除。
- 评论提交：`DetailComments` 保留草稿，状态 `idle/submitting/failed/success`；失败回填文本并显示“重试发送”；输入超长/空白禁用发送；提交成功后再加载列表；加载用 generation 防旧响应覆盖；页面退出后不再弹全局错误。
- loading/error 分支直接放在带顶部 `topInset + 56` 的公共容器内，不能只在正常内容的 `Scroll` 上写 padding（当前 `DetailPage.ets:647-664, 925-957`）。

**SettingsPage 拆为**：

- 数据/动作层抽 `SettingsController`（线路会话、代理、缓存清理、诊断、健康检查）返回 `{ok,error}`；页面只渲染。
- 复用行组件：`SettingsSection`、`SettingsRow`、`SettingsToggleRow`、`DangerActionRow`、`DividerInset`，所有 divider 由列表容器统一插入，不能每个行传 `topLine`。
- 现行 `plainRow/switchRow` 的 `topLine` 实际在行底部画线（`SettingsPage.ets:660-758`），调用端却当“上一行/有上边线”混用，导致两行之间无线、最后一行有线；divider `.width('100%')` 再加左右 margin 超出卡片宽度，右缩进被 clip（`SettingsPage.ets:702-708,749-755`）。改为容器 `ForEach` 索引插入 `Divider`，宽度用父 padding 或 `calc(100% - 36vp)`。
- “进入详情自动播放”开关无消费者：要么实现（在详情页加载完且联网/开关开 → 显式跳 `PlayerPage` 或自动起播，默认关闭、可取消/消耗流量提示），要么下架并改名。当前只写偏好不读（`SettingsPage.ets:267-273`；全仓 `autoPlay` 无其他使用）。
- “线路正常”在 MineTab 是静态 UI（`MineTab.ets:294-310`），改为 `SiteSession` 的状态三态：`未知/检测中/正常/失败`；未检测时不显示成功色。设置里“线路测速”等动作复用同一健康检查接口并更新状态。
- “切换线路”要同步 `SiteSession`、刷新依赖页面；清除自定义线路/自动发现/健康检查都要走同一个入口，不能继续各自改 `Store`/`AppStorage`。

### 2.3 列表身份与分页状态（P2）

- `FeedList` 用 `FeedController` 管 `mode/slug/keyword/page/hasMore/loading/error/requestId/items/seen`；请求完成仅当 `token===current`；`reload` 时取消/失效旧请求（即使服务层暂未取消 HttpRequest，也要丢弃结果），并清空 rows 数据源的旧数据。
- 合并页时按 `item.id` 去重；`rows` 作为派生视图，key 用稳定 id；若站点存在同 id 重发但内容更新，显式替换而非重复 add。`onScrollY` 只在跨阈值时向上通知，避免列表每次滚动都驱动父页面重渲染。
- 删除重复的 `SiteService.parseList`，所有列表走同一解析实现（见架构文档）。
- 图集/正文/视频胶囊 key 与定位：`DetailPage.images()` 返回的是 URL 数组，遇到同 URL 多张时 `indexOfImage` 全部指第一张；`DetailBody` 用 `indexOfImage(src)`、图集 strip 用 URL 做 key。改成以“图片块序号”为唯一身份传递索引；ForEach key 由 `blockIndex + dataVersion`（或后端稳定块 id）组成并保证唯一，不能用 URL 作 key；整页 blocks 替换时 `dataVersion` 递增，避免同位置文本沿用旧节点。视频胶囊用数组下标/服务端稳定视频 id，而非 URL。
- `CommentList` 使用 `LazyForEach` 的 `CommentRow` 已 `@Reusable + aboutToReuse`；保持。但其高度按 `min(520, count*80)`（`DetailComments.ets:63`）是估计值，长评论/楼中楼会截断；改为由父页面决定高度上限并允许内部滚动，或改为嵌套列表的正确高度约束。评论更多分页（目前只加载 20 条但接口返回全量折叠/截断规则需产品确认）。
- 所有文本块/列表项携带 loading/empty/error 三态，不用“空态文案”冒充加载失败（DetailPage 评论目前即如此）。

### 2.4 设计系统与可访问基元（P2）

**统一基元**（`view/`）：

- `ActionButton`（主/次/文字危险，视觉尺寸任意但最小热区 48×48）、`IconButton`（40 visual + `hitTestBehavior`/padding 扩大热区）、`ToggleRow`（`Toggle({type: ToggleType.Switch, isOn})` 或语义角色 + checked 状态）、`SelectableChip`、`SettingsRow`、`GlassCard`。
- 语义：`accessibilityRole`/`accessibilityLevel('yes')`/`accessibilityText` 不够表达角色时按 API 26 文档使用 `accessibilityRole`、`accessibilityState({selected,checked,expanded,disabled})` 等（具体接口以 SDK 26 类型为准）；装饰性图形设 `accessibilityLevel('no')` 且不重复朗读。
- `SettingsSwitchPill` 只做视觉，母行是实际开关；不要用 `accessibilityText` 遮住状态语义，也不能让开关本身 `accessibilityLevel('no')` 而只靠父行静默状态。
- 触控目标：返回/更多/续播关闭/播放/搜索清空/频道芯片等统一扩到至少 48vp 热区；保留视觉大小用小透明 padding 或 `.responseRegion`（按 SDK 支持）。为键盘/无障碍焦点顺序写测试。

**字体与主题**：

- 把 `maxFontScale` 的例外收口到 `Theme` 的用途分类：装饰性 Masthead 可不放大/有限放大；标题、元信息、按钮、设置说明必须允许 1.5–2×（系统上限内）。行高/卡片高改 `constraintSize({minHeight})`、文本换行、必要时两行 ellipsis；删掉散落 hex 色（`SearchTab.ets:275,280`、`SettingsPage.ets:20-22,39,613,793`、`DetailPage.ets:340,563,678`、`PrivacyPage.ets:199,348,376`），在 `Theme.ets` 增加语义 token（pressed/scrim/warnTint/disabled），旧别名一次性迁移。
- `Text` 作为按钮的地方统一改用 `Button`/可访问组件；分隔线由语义 token 固定 1px，不重复手写。`ic_share.svg` 未被引用（npm run lint:ui R5），删除或实际使用。

### 2.5 响应式与窗口/安全区（P2）

- 建 `WindowInsetsStore`（由 EntryAbility 发布 `top/bottom/left/rightAvoid` + 窗口可用尺寸/断点变化）与 `ResponsiveLayout`：页面根用 `onAreaChange` 或 `window.on('windowSizeChange')` 订阅，在 aboutToDisappear 解绑；`getDefaultDisplaySync()` 只能做初始值，不能替代实际窗口/区域。
- `Index` 的悬浮栏宽 = 实际窗口可用宽度 − 2×18 − 左右挖孔避让；`FeedList`/详情/隐私/设置/我的内容最大阅读宽（如 680vp）居中，详情/评论/隐私/设置/我的全覆盖；横向挖孔消费 `leftAvoid/rightAvoid`（目前只发布未消费）。
- 验证矩阵：320vp 小屏、常见手机横竖、≥720vp 平板、折叠开合/分屏/自由窗口（应用声明 tablet，至少覆盖 tablet 与横屏；2in1 未在 deviceTypes 声明，不把它作为必须项但不要写死假定）。

### 2.6 顶栏材质与刷新正确性（P2）

- `CategoryPage`/`ListPage`/`DetailPage` 三处顶栏 `.backgroundBlurStyle(COMPONENT_THICK)` 无条件常驻，`topScrolled` 只切换 backgroundColor/border（`DetailPage.ets:630-645`、`ListPage.ets:364-370`、`CategoryPage.ets:104-109`）。这与“静止透明、滚动后才模糊”的设计和性能目标不一致。改为 `topScrolled ? COMPONENT_THICK : NONE`（并确认过渡帧率/降级）；`immersiveLevel` 只按真正可用材质决定。
- `PrivacyPage` 的章节高亮阈值 `<24` 用 `globalPosition.y`，但顶栏占位约 60+topInset，吸顶 header 永远达不到 24，手动滚动不更新（`PrivacyPage.ets:148-165,323-334,374-380`）；改用相对滚动容器坐标/`onScrollIndex` 或阈值为 topbar 下缘。
- `MineTab` 三枚统计数字刷新：把 `factCell` 改 `@Component` + `@Prop count`（或单对象 `@Builder`），并订阅 Repository 变更。`Store.init` 完成必须 notify/bump 一次，否则冷启动计数可能停在 0（`EntryAbility.ets:82-86`、`Store.ets:23-51`、`MineTab.ets:58-89`、`SearchTab.ets:24-46`）。

## 3. 迁移路线（建议按此顺序）

1. **止血**：修 NetImage key/复用/释放（先上，不改视觉）；修 MineTab factCell 刷新 + Store.init 通知；删除自动播放死开关或实现；MineTab 线路状态接真实值；播放器窗口所有权按播放器文档 P0 处理。
2. **拆状态**：先抽 `DetailViewModel`/`SettingsController` 与 Repository 接口；把异步加载改为返回 Result + generation；清掉 `DetailPage` 死状态/空回调/旧注释和重复 `parseList`；之后再动视觉。
3. **拆组件**：引入 ActionButton/IconButton/ToggleRow/SettingsSection/Divider，逐页迁移；用 golden 截图做像素对比（已有 `MrdsApp/screenshots` 可作基线，但须确认版本）。
4. **统一响应式/材质/字号**：WindowInsetsStore + 断点/最大宽度 + 顶栏条件模糊 + 字体上限策略；最后清理 Theme 旧别名与 hex。
5. **回归与门槛**：删除过时的 `lint:ui` 规则或增加豁免清单并让全绿；为 `NetImage`、MineTab、Comment submit、线路状态、列表去重写 ArkTS 真机/模拟器测试或可运行的控制器单测；旧 UI 截图才可作为“视觉回归”依据，不能只凭 build.

## 4. 验收用例（摘要）

| 编号 | 场景 | 期望 |
| --- | --- | --- |
| UI-01 | Feed 快速滚动 3000 条/页切换/清空重进 | 标题与缩略图一一对应，无旧图/错图/空白；内存可回收 |
| UI-02 | 在收藏/历史/搜索页增删条目后返回“我的”/搜索页 | 大数字、副标、搜索历史即时一致；冷启动也有数据 |
| UI-03 | 设置页开/关开关、保存代理/自定义线路 | 每行仅一条正确位置分隔线；写入真实生效；无“点了但不生效”的死开关 |
| UI-04 | 评论断网提交/快速连续加载/退出订阅 | 失败保留草稿；旧响应不覆盖；退出页面不再弹错误 Toast |
| UI-05 | 系统字号 1.3/1.6/2.0、320vp 窄屏、横屏/平板/分屏 | 操作/说明可读不被固定高度裁剪；底栏/内容不溢出、不压挖孔 |
| UI-06 | 顶栏静止/滚动、隐私页上下滑 | 仅滚动后出现模糊；章节高亮随滚动变化 |
| UI-07 | 屏幕朗读遍历主要页面 | 按钮/开关/当前选中项可被识别、状态可播报、焦点顺序合理 |

## 5. 不改变的产品决策（需产品确认后再改）

- 视觉方向仍按 `DESIGN.md` 的现行主题（ARENA v5 + 沉浸光感）；本重构只统一 token/材质条件/响应式，不重新设计品牌色。
- 是否保留“图片分批加载/点击加载”的产品策略保留，但转为可配置、可取消、可保持用户位置；不要把无数据占位误当加载失败。
- “收藏是否自动离线”必须产品明确定义：默认推荐彻底解耦；若产品坚持联动，必须有明确文案与取消收藏不删文件/不删文件的二选一，不可静默删除。
