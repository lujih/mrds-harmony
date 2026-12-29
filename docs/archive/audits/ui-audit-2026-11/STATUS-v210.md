# 实施状态 · v2.10（阶段 1–5 已落地 + 真机复核）

## 已完成（构建通过 / 真机有据）

| 阶段 | 内容 | 证据 |
| --- | --- | --- |
| 1 首页/视频 | 头条右侧改「N 条 · 更新 HH:mm」；分节标题入 10.5 档；视频错误/无源态居中卡片；浮层可见（0xCC08080A + 1px 边）、圆角归零、颜色入令牌；兜底箭头 44 | `design/verify/v210/home3.png`（骨架）、`video.png`、`video2.png` |
| 2 详情/播放 | 竖屏视频比例下限 0.62（≤560vp）；图片占位走比例缓存；骨架铺满首屏；详情全屏牌 44、播放器返回/锁定/解锁 44；播放器 11 处圆角归零 | `detail3.png`（分享键、全屏牌、竖屏视频满宽） |
| 3 我的/设置 | 书架「共 18 条」；副标题补网络/数据；开关整行可点（Toggle 只读）；代理输入框 48；「当前」去朱砂；「清空→清除」统一 | `mine2.png`、`settings5.png`（5 段索引、立即同步 44、当前/备用） |
| 4 设计系统 | 删 10 个死令牌；13 处对话框色改令牌；旧粉 #FF3D6E 清零；新增图标/字距令牌 | 构建通过，代码审查 |
| 5 图标 | 位图图标全量替换为系统符号，`media/` 仅剩应用图标 | `video2.png`、`detail3.png` |

## 复核中发现并处理的两个问题

1. **HDS 菜单图标不能用 SymbolGlyphModifier**：改成 `new SymbolGlyphModifier($r('sys.symbol.share'))` 后，标题栏渲染成一个圆形箭头（回调默认图标），说明 HDS 菜单的 `IconType` 虽然声明支持 modifier，实际渲染不认。**已回退**为 `$r('app.media.ic_share')` 并恢复该 svg，`detail3.png` 里分享图标显示正常。
2. **`module.json5` 一度被截断为 0 字节**（PowerShell 里内联 node 命令引号转义踩坑），已 `git checkout` 恢复并重新补回 `ohos.permission.VIBRATE`；构建恢复正常。

## 仍未验证

- 视频页错误/无源态：需断网或坏 URL，未制造该条件；
- 系统字体 1.3× 下的大字体矩阵；
- 图集（`bindContentCover`）本轮未重拍，上一轮 `gallery_safe.png` 已确认状态栏避让。

## 结论

`devecocli build` 通过、`check arkts` 38 文件 0 error；BACKLOG 的 1–4 组已全部落地，第 5 组数据项仍按“不做”处理。剩余仅为补充性截图与决策项。


## 本轮补充（2026-11-10）

- **已建检查点**：分支 `ui/v2.10-checkpoint`，提交 `dd17a15`（77 文件）；`CON` 垃圾文件已删；本地截图/生成证据已加入 .gitignore（MrdsApp/screenshots、design/audit、design/verify、design/renders、design/refs）。
- **修正 H-04 副作用**：头条分节曾与「最新」显示同一串「N 条 · 更新 HH:mm」，已改为**不显示 trailing**，LATEST 保留条数+时间。
- **错误态仍未能复现**：把「设置 → 网络代理」指向 `127.0.0.1:7890` 后刷新，信息流**仍能加载**——说明代理开关当前未真正作用到请求链路（疑似 bug，已记录待查）。测试后已把代理关回。
- **字体缩放无法自动化**：设备无 `settings` 命令（`/bin/sh: settings: inaccessible`），只能手动在系统设置里改字号后截图。
