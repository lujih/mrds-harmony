# HdsNavigation 迁移方案（UI Design Kit）

> 目标：把「每日大赛」从 `router` 多页模型迁到官方 `HdsNavigation + HdsNavDestination + NavPathStack`，
> 让标题栏、返回手势、滚动模糊、安全区避让全部交给系统组件。
>
> 官方依据：
> - [HdsNavigation（导航根视图容器）](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ui-design-hdsnavigation)
> - [HdsNavDestination（导航子页面容器）](https://developer.huawei.com/consumer/cn/doc/doccenter-references/api/ui-design-hdsnavdestination)
> - [UI Design Kit 指南](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/ui-design-kit-guide)

## 1. 官方 API 事实（摘自文档，API 26 可用）

| 能力 | 官方接口 | 备注 |
| --- | --- | --- |
| 根容器 | `HdsNavigation(pathInfos?: NavPathStack)` | 默认含标题栏 / 内容区 / 工具栏；首页显示子组件，非首页显示 `HdsNavDestination` 内容 |
| 目的页 | `HdsNavDestination()` | 必须挂在 `HdsNavigation` 下；单独使用只是普通容器，无路由能力 |
| 目的页注册 | `.navDestination(builder: NavDestinationBuilder)` 或 `routerMap` 配置 | `NavDestinationBuilder = (name: string, pageInfos: Object) => void`；routerMap 走 `$profile:router_map` + `buildFunction`，支持懒加载 |
| 标题栏 | `.titleBar({ padding, style{scrollEffectOpts, originalStyle, scrollEffectStyle, systemMaterialEffect}, content{title{mainTitle, subTitle}, menu, backIcon, divider, bottomBuilder} })` | 主/副标题、菜单、返回键、分割线、底部自定义区 |
| 标题模式 | `.titleMode(HdsNavigationTitleMode.FREE\|FULL\|MINI\|MODAL)`；目的页 `HdsNavDestinationTitleMode.MINI\|MODAL` | FREE 随滚动收缩（推荐搭配 `bindToScrollable`） |
| 滚动联动 | `.bindToScrollable([Scroller])` / `.bindToNestedScrollable([{parent,child}])` | 标题栏动态模糊、动态显隐依赖它 |
| 动态显隐 | `.dynamicHideTitleBar({hideTitleArea, hideBottomBuilder, hideStatusBar, mode, hideOffset, hideRatio})` | 与 `bindToScrollable` 搭配 |
| 安全区 | `.ignoreLayoutSafeArea(types, edges)`、`titleBar({enableComponentSafeArea, avoidLayoutSafeArea})` | 由导航组件接管状态栏/导航条 |
| 系统栏 | `.systemBarStyle(original, scrollEffect)` | 与 `window.setWindowSystemBarProperties` 不建议混用 |
| 生命周期 | 目的页 `onReady(ctx: NavDestinationContext)` / `onShown` / `onHidden` / `onWillShow` / `onBackPressed` | `onReady` 里拿 `ctx.pathInfo.param` 与 `ctx.pathStack` |
| 可恢复 | `.recoverable(true)`（需 id） | 进程被杀后恢复页面栈，后续可开 |

## 2. 现状与差异

| 维度 | 现在（router） | 迁移后（HdsNavigation） |
| --- | --- | --- |
| 页面声明 | 每个页面 `@Entry @Component struct XxxPage` | 页面改为 `@Component` + 导出 `@Builder XxxBuilder(name, param)`，由 `routerMap` 注册 |
| 参数 | `router.getParams() as DetailParams` | `onReady(ctx => ctx.pathInfo.param as DetailParams)` |
| 返回 | `router.back()` / 系统返回 | `NavPathStack.pop()` / 系统返回手势（`onBackPressed` 可拦截） |
| 页面可见 | `onPageShow()` / `onPageHide()` | `onShown()` / `onHidden()` / `onWillShow` / `onWillHide` |
| 标题栏 | 每页自绘 `topBar()`（`C.pageH` + `topAvoid` padding） | `HdsNavDestination.titleBar()` 官方标题栏，自绘 `topBar()` 删除 |
| 安全区 | 页面根容器 `padding({top: topAvoid, bottom: bottomAvoid})` | 交给导航容器（`enableComponentSafeArea` / `ignoreLayoutSafeArea`），页面内不再手动避让 |
| 转场 | 系统 router 动画 | HdsNavDestination 系统转场（`systemTransition` 可调） |

## 3. 目标结构

```
pages/Index.ets                       # @Entry，HdsNavigation(pageStack) 作为根容器
├── 首页内容 = 四页签 HdsTabs（首页/频道/搜索/我的）  ← 保持现有视觉
└── .navDestination(pageBuilder)      # 按 name 分发到各 HdsNavDestination
    ├── detail   → DetailPage      (HdsNavDestination, titleBar=频道名, menu=分享)
    ├── category → CategoryPage    (HdsNavDestination, titleBar=频道名)
    ├── list     → ListPage        (HdsNavDestination, titleBar=收藏/历史, menu=清空)
    ├── settings → SettingsPage    (HdsNavDestination, titleBar=设置, menu=线路检测)
    └── player   → PlayerPage      (HdsNavDestination, hideTitleBar(true), 全屏沉浸)

resources/base/profile/router_map.json  # 5 条路由 → pageSourceFile + buildFunction（懒加载）
```

**路由栈单例**：`service/Nav.ets` 持有 `NavPathStack`（`Index.aboutToAppear` 注入），
深层组件（`PostCard`、`MineTab` 等）直接 `Nav.push('detail', params)`，避免逐层 `@Provide/@Consume`。

## 4. 标题栏映射

| 目的页 | mainTitle | subTitle | menu | titleMode | 备注 |
| --- | --- | --- | --- | --- | --- |
| detail | 频道名（缺省「每日大赛」） | 作者 · 日期 | 分享（复制链接） | MINI | 正文滚动不影响标题栏（内容自有播放器） |
| category | 频道名 | `#slug` | — | MINI | |
| list | 我的收藏 / 浏览历史 | 条数 | 清空 | MINI | menu 点击仍走确认弹窗 |
| settings | 设置 | — | 线路检测 | MINI | |
| player | — | — | — | — | `hideTitleBar(true)` + `ignoreLayoutSafeArea` |

首页（HdsNavigation 自身）保留自绘刊头 → `.hideTitleBar(true)`，避免与品牌刊头重复。

## 5. 分阶段实施

| 阶段 | 内容 | 验收 |
| --- | --- | --- |
| P1 | 引入 `Nav` 单例 + `routerMap`；Index 换 `HdsNavigation`；迁移 **DetailPage** | 首页 → 详情 → 返回；播放器入口；真机截图 |
| P2 | 迁移 **SettingsPage / ListPage / CategoryPage** | 我的 → 设置 / 收藏 / 历史；频道页；返回手势 |
| P3 | 迁移 **PlayerPage**（全屏、隐藏标题栏）；清理 `router` 引用与页面内 `topAvoid/bottomAvoid` padding | 全屏播放、旋转、断点续播；全局无 `router.pushUrl` |

## 6. 风险与回滚

1. **`@Entry` 移除**：router 页面若仍有入口会编译报错/白屏 → 每迁一页同步替换所有入口，构建+真机双验。
2. **播放器**：详情页内嵌播放器在 `onHidden` 时暂停（原 `onPageShow` 逻辑），迁移后改用 `onShown/onHidden`。
3. **图集全屏 / 弹窗**：仍在页面内部用 `Stack` 覆盖，不进入路由栈，迁移不影响。
4. **返回手势**：`onBackPressed` 默认交给栈；播放器页需要拦截（锁屏/退出全屏）时再实现。
5. **回滚**：保留本文件与分阶段提交；任一步失败直接 `git checkout` 该页并回退入口调用，不牵连其他页。

## 7. 验收清单

- [ ] `devecocli build` 通过，`check arkts` 无新增 error
- [ ] 首页 → 详情 → 返回 → 再进（栈正确，无重复页）
- [ ] 详情 → 全屏播放器 → 返回（内嵌播放器恢复、断点续播）
- [ ] 我的 → 收藏/历史 → 左滑移除 → 返回
- [ ] 频道 → 频道页 → 返回
- [ ] 设置 → 线路切换 / 代理保存 / 清除数据
- [ ] 状态栏、小白条避让由导航组件接管（页面内不再手写 padding）
- [ ] 横屏 / 折叠态 `avoidAreaChange` 后标题栏与底栏正常

---

## 8. 实施结果（已完成 P1–P3）

| 阶段 | 状态 | 落地内容 |
| --- | --- | --- |
| P1 | ✅ | `service/Nav.ets`（NavPathStack 单例）、`router_map.json`（detail）、Index 换 `HdsNavigation`（`.hideTitleBar(true)` 保留自绘刊头）、DetailPage 改 `HdsNavDestination` |
| P2 | ✅ | SettingsPage / ListPage / CategoryPage 全部改为 `HdsNavDestination` + `titleBar`（标题、副标题、胶囊菜单），入口改 `Nav.push` |
| P3 | ✅ | PlayerPage 改 `HdsNavDestination` + `.hideTitleBar(true)` + `.ignoreLayoutSafeArea(TOP,BOTTOM)` 全屏；删除全部 `router` 引用（`grep router\\.` 为 0） |

### 8.1 迁移中确认的官方行为

1. `NavPathStack` / `NavPathInfo` / `NavDestinationContext` 是 ArkUI 全局类型，**不能**从 `@kit.ArkUI` 导入（会报 10311006）；直接声明即可。
2. `routerMap` 注册的页面由系统按 `name` 懒加载，`HdsNavigation` 无需再写 `.navDestination(builder)`；页面文件导出 `@Builder XxxBuilder(name, param)` 即可。
3. 全屏窗口（`setWindowLayoutFullScreen(true)`）下，`HdsNavDestination.titleBar` 默认会画到状态栏里；必须同时设置
   `enableComponentSafeArea: true` 与 `avoidLayoutSafeArea: true` 才会避让状态栏。
4. `titleBar` 的 `style.originalStyle/scrollEffectStyle` 需要显式给 `backgroundStyle.backgroundColor` 与 `contentStyle.titleStyle/backIconStyle`，否则跟随系统主题（浅色）而不是应用的深色。
5. `titleMode(HdsNavDestinationTitleMode.MINI)` 得到 56vp 紧凑标题栏；默认值在带副标题时会更高。
6. 目的页内需要临时全屏（图集）时，把 `hideTitleBar` 绑到状态变量即可（`.hideTitleBar(this.showGallery)` 实测可动态切换）。
7. 全屏播放器用 `.ignoreLayoutSafeArea([SYSTEM],[TOP,BOTTOM])` 让视频铺满，页面内部仍用 `topAvoid/bottomAvoid` 给控制条留白。

### 8.2 验收记录（Mate 60 Pro / API 26）

| 路径 | 结果 |
| --- | --- |
| 首页头条 → 详情 → 返回 | 通过（标题栏「频道 / 日期 / 分享」，返回回到原滚动位置） |
| 详情 → 全屏播放器 → 返回 | 通过（全屏无标题栏，返回后内嵌播放器恢复） |
| 详情图集 | 通过（打开时标题栏隐藏，关闭恢复） |
| 我的 → 收藏 / 历史 | 通过（标题「我的收藏 / N 条 · 左滑移除」，右侧胶囊「清空」） |
| 收藏 → 详情 | 通过（目的页内继续 push） |
| 频道 → 频道页 | 通过（标题「主题大赛 / #ZTDS」） |
| 我的 → 设置 | 通过（标题「设置 / 域名」，胶囊「线路检测」） |
| 搜索 → 结果 → 详情 | 通过 |

`devecocli build` 通过，`devecocli check arkts`：`No errors found in 31 file(s)`。

### 8.3 后续可选项

- 首页改用 `HdsNavigation` 自带标题栏（`titleMode FREE` + `bindToScrollable` 做滚动收缩模糊），替换自绘刊头；
- 目的页接 `dynamicHideTitleBar` + `bindToScrollable`，滚动时自动收起标题栏；
- 开 `recoverable(true)`，进程被杀后恢复页面栈。

## 9. 滚动模糊最终方案（2026-12-11 增补）

8.3 的第二项「目的页接动态模糊」已实施，但最终没有用系统标题栏实现，而是自绘覆盖层等效：

- **实测结论**：全屏沉浸下系统 MINI 标题栏两种安全区组合都不成立——`avoidLayoutSafeArea:false + enableComponentSafeArea:true` 时标题内容压状态栏（组件安全区不 inset 标题内容）；`avoidLayoutSafeArea:true` 时内容布局在栏下、不穿透，滚动模糊看不见。标题栏 `PaddingOptions` 只有 start/end、无 top 字段可补（详见 `docs/DEV-PITFALLS.md` 第 20 条）。
- **最终实现**（列表/频道/详情，与设置/关于/隐私同一套）：`hideTitleBar(true)` + 浮层顶栏（56vp + 状态栏内边距，静止透明、滚动 >20vp 后 `glassStrong + COMPONENT_THICK` 毛玻璃浮现），内容 `clip(false)` 穿透到栏下，`titleMode(MINI)` 与 `bindToScrollable` 保留绑定；为使模糊真实可见，三段切换/信息卡/频道尾行均收进各自滚动内容。
- 根导航（Index）`hideTitleBar(true)` 维持不变：四页签自有刊头即标题，系统标题栏只会重复一层。8.1 第 3 条「必须同时设置两个安全区标志」的结论在当时（非沉浸配方）成立；沉浸配方下两个标志的组合效果以本节实测为准。
