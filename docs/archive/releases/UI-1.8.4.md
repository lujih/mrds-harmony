# v1.8.4 UI 修复：续播条滚动隐藏与选项按压态（已发布）

> 状态：已按用户明确发布指令随 v1.8.4 / 1000029 发布；最终 release HAP 992,638 bytes，SHA-256 `0b9557b7567cfcc968c7f08639ace44a9c849980e64a13a0bcf9e26cdbe1596e`。发布前 debug 真机验证记录如下，最终 release 包已安装复测播放器生命周期与音量路线。

## 1. 详情页续播弹窗滑动时隐藏、停止后显示

- 位置：`pages/DetailPage.ets` 底部续播迷你条 `miniPlayerBar()`。
- 新增 `@State detailScrolling: boolean = false`。
- `Scroll` 增加 `.onScrollStart(() => this.detailScrolling = true)` 与 `.onScrollStop(() => this.detailScrolling = false)`。
- 迷你条显示条件增加 `!this.detailScrolling`：有断点且未被用户关闭的续播条在开始拖动/惯性滚动时立即收起；含惯性滚动结束后 `onScrollStop` 重新出现。点关闭 `miniDismissed=true` 的语义不变；无断点、离线、无视频地址仍不显示。
- 真机复测（Mate 60 Pro，debug）：有断点详情页滚动前截图可见底部续播胶囊“看到 5:43”；慢速上滑期间并发截图底部续播胶囊已消失，露出下方图片内容；松手停止约2秒后截图续播胶囊重新出现，内容正常。

## 2. 我的页与设置页选项点击后不再持续泛白

### 根因与方案

旧实现使用 ArkUI `.stateStyles({ pressed: { .backgroundColor(Light.pressed) } })` 给整行加白 10% 覆膜。当点击立即触发导航、展开面板或状态刷新时，按压态在白膜尚未清除时被保留/重建，出现点击后持续泛白。Row 没有可用的 Button `stateEffect(false)`，改为应用自己掌控的触摸状态：

- `@State pressedRow: string = ''`。
- `onTouch`：`TouchType.Down` 记录当前行 key；`Move`/`Up`/`Cancel` 立即清零。
- `backgroundColor` 仅在 `pressedRow===key` 时使用 `Light.pressed`，其余为完全透明 `0x00000000`。
- `onClick` 第一件事调用 `releaseRowPress()` 显式清零，再执行导航/展开/开关回调；即使导航或弹层导致 Up 事件未送达，也不会把按压背景留在新页面。
- 两页均移除全部 `.stateStyles` pressed 定义。

### 我的页 `view/MineTab.ets`

- 收藏、稍后再看、浏览历史、设置四个分组行共用 `groupRow`：按下整行白 10%，滑动/抬手/取消/点击立即恢复透明。
- 真机复测：点击“设置”进入设置页，再返回“我的”；截图四行包括刚点击的“设置”均为正常暗色卡，无残留白膜。

### 设置页 `pages/SettingsPage.ets`

- `plainRow`（自动获取最新地址、备用线路、自定义线路等普通选项）、`switchRow`（HTTP 代理、封面隐私模糊）、`aboutEntryRow`（关于）三种可点整行全部改为同一受控按压态，key 分别带 `plain:`/`switch:` 前缀和 `about` 避免串色。
- 真机复测：
  - 点击“备用线路”后展开 8 条线路，原行恢复暗色，无持续泛白；
  - 点击“封面隐私模糊”开关后，开关变朱砂开启态，整行背景仍为正常暗色，无白膜；再次点击恢复关闭状态。
- 范围仅修改用户指出的我的页分组行与设置页三种整行选项；其它独立文本按钮/共享 RoundBackButton 的框架表现未改动。

## 3. 本地验证

- `devecocli check arkts`：exit 0，52 个源文件，0 error / 71 warning（无新增 warning）。
- `npm run check`：exit 0；新增3条源码契约（详情滚动隐藏/停止显示、我的页受控按压清零、设置页三种行受控按压清零），source contracts 共 **30 项 PASS**。
- `version consistency: 1.8.4 (1000029) — unreleased, dist not asserted PASS`。
- 发布前 debug 真机验证通过；最终 release 构建与真机复测见 [PLAYER-1.8.4.md](PLAYER-1.8.4.md) 发布事实。
