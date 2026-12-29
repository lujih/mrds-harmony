# 未完成琐碎任务清单（截至 2026-11-09）

> 来源：`docs/audit/{visual,media,system}.md` 110 条 + 四轮修复记录 `PLAN.md` + 历次会话遗留。
> 状态口径：**已修**不再展开；下表只列「未做 / 部分做 / 待验证 / 待决策」。

## 0. 已关闭（备查）

P0 全清：视频页错误态（V-01）、首页死按钮（H-02）、全屏默认裁切（MED-01）、图集不停声（MED-03）、字号令牌（T-01/02/03）、dim 对比度（A-01）、字体缩放约束（A-06，固定高度行）、缓存清理确认（S-02）、索引滚动同步（S-03）、死资源 23 个与 ActionPill（IC-02）。
其中 **MED-02（适应/拉伸文案颠倒）经 SDK 核对为误判**，未改。

---

## 1. 首页 / 视频页（可立即做）

| ID | 项 | 证据 | 建议 | 工时 |
| --- | --- | --- | --- | --- |
| H-04 | 同屏两处日期：刊头「11.08」+ 头条分节右侧「11.08」 | `FeedList.ets:143`、`:298`（`trailing: Fmt.issueDate()`） | 改为有效信息：`N 条 · 更新 HH:mm`，或直接留空 | 10m |
| V-02 | 视频页浮层容器 `0x66000000` 叠黑等于不可见，「暂停/↑/↓」成悬空文字 | `VideoTab.ets:352/367/378` | 底改 `0xCC08080A` + 1px 描边 | 20m |
| V-03 | 视频页 5 处圆角（8/20/14/20/20），违反全局 0 圆角 | `VideoTab.ets:255/336/353/368/379` | 改 0，胶囊语义用 1px 描边 | 10m |
| V-04 | 视频页 14 处纯白/自定义透明度，脱离 paper/muted 令牌 | `VideoTab.ets:266…374` | `#FFFFFF→C.paper`、`#CCFFFFFF→#CCF2EFE8`、`#99FFFFFF→#99F2EFE8` | 15m |
| V-05 | 加载态把「加载中…」写进标题位；无 url 时既不显示封面也无说明 | `VideoTab.ets:263`、`:223-230` | 标题位留空 + 居中 ember 细进度线 + `PREPARING`；`videoUrl===''` 强制空态 | 30m |
| H-05 | 分节标题 12/Bold 与目录项 12 同级，层级塌 | `PostCard.ets:230` vs `HomeTab.ets:112` | 分节 label 改 `C.fsKicker` + 字距 2 | 10m |

## 2. 详情 / 播放器 / 图集

| ID | 项 | 证据 | 建议 | 工时 |
| --- | --- | --- | --- | --- |
| MED-04 | 内联竖屏视频容器可到 761vp（占屏 90%），标题被推出首屏 | `VideoPlayer.ets` `boxRatio` 无高度上限 | 容器 `maxHeight: 560vp`，超出用居中 + 点击全屏 | 30m |
| MED-05 | 正文图占位高度靠猜：长图少画 530vp；首次进入默认 1.5 画 520vp 再塌 | `NetImage.ets` 占位 `min(520, max(140, 350*ratio))` | 比例缓存未命中时用 235vp（16:10）中性占位 + 1px 边 | 20m |
| MED-06 | 详情骨架仅 300vp，下方 45% 屏高全空 | `DetailPage.ets` loadingView | 骨架延伸到首屏底部：信息条/标题/行动条/正文 3 行 | 30m |
| MED-08 | 播放器触达：返回 20×20、锁定 18、解锁 20、详情「全屏」牌 28 高 | `PlayerPage.ets:573/637/660`、`DetailPage.ets:303` | 统一 44 命中区（`responseRegion` 或 padding） | 30m |
| T-11 | 19 处非 0 圆角集中在播放面（PlayerPage 11、VideoTab 5、其余 3） | `PlayerPage.ets:544…783` | 全局改 0；圆形按钮用 1px 描边方框替代 | 25m |

## 3. 我的 / 设置

| ID | 项 | 证据 | 建议 | 工时 |
| --- | --- | --- | --- | --- |
| M-02 | 书架分节 `trailing: '2 项'` 写死，不随数据变 | `MineTab.ets:171` | 改为收藏+历史的实际条数或「共 N 项」 | 10m |
| M-03 | 设置入口副标题漏「网络」「数据」 | `MineTab.ets:185` vs `SettingsPage.ets:93-97` | 改「线路 / 网络 / 播放 / 数据 / 关于」 | 5m |
| A-04 | 开关行整行不可点，唯一命中是 40×24 Toggle | `SettingsPage.ets:558-583` | Row 加 `onClick` 切 Toggle | 15m |
| S-05 | 同一动作两种叫法：清空 vs 清除浏览历史/搜索记录 | `ListPage.ets:160`、`SearchTab.ets:??`、`SettingsPage` | 统一为「清除…」 | 10m |
| S-06 | 代理输入框 42 < 48 | `SettingsPage.ets:229/242` | 高 48 | 5m |
| S-08 | 线路检测串行 3 次探测，无进度、可重复点 | `SettingsPage.ets:71-88` | 每项完成即刷新延迟 + 全局 `probing` 文案 | 20m |
| S-01 | 设置屏朱砂仍 ≥4（当前/备用、2 个 Toggle、清除标签） | `SettingsPage.ets:148/179/215/600` | Toggle 用系统色即可；「当前」改 paper + 绿色点 | 15m |

## 4. 设计系统收尾

| ID | 项 | 证据 | 建议 | 工时 |
| --- | --- | --- | --- | --- |
| T-04 | 分节头中文 12/700 与英文 kicker 10.5 同行不同档 | `PostCard.ets:229-233` | 中文也用 kicker（10.5/600/字距 2） | 10m |
| T-05 | 字距 14 档无令牌，1.2 与 1.4 并存 | 全仓 `letterSpacing` | 收到 3 档：`trackKicker=2`、`trackMeta=1.2`、`trackTitle=-0.4` | 30m |
| T-07 | 11 个死令牌（cardGap/rowGap/blockGap/listBottom/tabBarH/radius*/surfaceSoft/accentSoft/violet），`cardGap=22` 还违反 4pt | `Theme.ets` | 删除或真正使用；22→24 | 15m |
| T-09 | 对话框按钮色写死 `#9C978D`/`#E4442E` | `SettingsPage.ets:455/481/518`、`ListPage.ets:68/85` | 改 `C.muted`/`C.ember` | 10m |
| T-10 | 旧粉色 `#FF3D6E` 仍散落（频道 accent、诊断弹窗） | `SettingsPage.ets:509`、`SiteService.ets:31/35` | 频道 accent 统一到朱砂系或置灰不用 | 15m |
| IC-03 | `SymIcon` 无尺寸/字重令牌，12 处调用 7 档尺寸 3 档字重 | `SymIcon.ets:10-12` | 加 `C.iconS/M/L = 13/17/22`，字重统一 500/600 | 20m |
| A-07 | 朱砂作文字在 ink3 上 4.48:1；搜索键已换 accentSoft，其余未查 | `SettingsPage.ets:131/261`、`MineTab.ets:99` | 逐处核背景，ink3 上用 accentSoft | 20m |

## 5. 需决策 / 依赖数据

| 项 | 说明 |
| --- | --- |
| 频道条数 / 更新时间 | 需要逐频道抓取（20 次请求）；设计稿有「12 条 · 2 小时前」，当前只显示 slug |
| 详情「相关阅读」 | 站点无推荐接口；要么同频道拉 3 条，要么不做 |
| 列表时长角标（12:04） | 列表页 HTML 不含时长，需进详情或改解析 |
| 首页 INDEX 01/02 锚点 | `scrollToIndex` 在真机点击无明显跳转，需确认是否改为「高亮 + 滚动到分节」 |
| 全局字体缩放 | 目前只保护固定高度行；是否对所有 Text 加 `maxFontScale` 需产品定 |

## 6. 验证缺口（不是 bug，但没证据）

1. 全屏播放器「适应/填充/拉伸」三档真机逐档截图（只验证了默认值与代码映射）。
2. 视频页错误态：需断网或坏 URL 触发，尚未真机复现新样式。
3. 设置页分节索引滚动跟随：代码已接 `onDidScroll`，未真机验证高亮变化。
4. 我的页 / 设置页在系统大字体（1.3×+）下的整体截图。
5. Open Design 项目 `mrds-ui-redesign` 里的对照板仍是 v3 稿，未与当前实现（五页签、视频流）同步。
