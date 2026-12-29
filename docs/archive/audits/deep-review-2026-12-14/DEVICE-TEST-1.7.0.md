# 1.7.0 真机测试记录（首轮）

> 日期：2026-12-15 00:26–00:34（Asia/Shanghai）
> 设备：HUAWEI Mate 60 Pro；系统 API 26 (Release)；初始分辨率 1260×2720，旋转后 2720×1260；`devecocli` 1.3.14-alpha。
> 安装包：本机 1.7.0 (1000023) debug signed HAP；sha256 `90191768f56e8b910adfeaef4aca78af124afd71a1d59129f321bc1adde2e035`，2,276,541 bytes。
> 证据：截图与布局转储在 `tmp/audit-2026-12-14/device/`（本地忽略；截图含成人内容与设备状态栏，不纳入仓库/对外发布）。**本记录不复制站点标题/正文内容**，只记录工程行为。
> 方法：`devecocli device app install --replace` → `device app start` → `ui screenshot/layout/find/click/swipe/fling/press_key` → `log` 对照；真实使用系统界面点击，非 mock。

## 1. 结果总览

| # | 用例 | 结果 | 证据/说明 |
| --- | --- | --- | --- |
| 1 | 旧版 1.6.11 (1000022) 升级安装 1.7.0 (1000023) | **PASS** | `device app install --replace` 成功；`device app info` 显示 versionCode=1000023 / versionName=1.7.0；旧收藏/历史/续播偏好在升级后仍存在（后续进入详情出现“继续播放”及旧进度） |
| 2 | 冷启动（保留旧数据）不闪 18+ 门、首屏可加载 | **PASS（保留数据场景）** | stop 后 start 命令耗时约 1.6s；启动后快速截图 `09-coldstart-fast.png`（约 0.5s，仍为信息流，无 18+ 门）与 `10-coldstart-loaded.png`（约 2.5s，信息流完整）；系统日志 `SmartGC: app cold start finished`；未清数据，所以“首次安装全新数据”的门控流程本轮未测 |
| 3 | 首页首屏、图片解密/解码、底栏悬浮 | **PASS** | `01-initial.png`、`09/10`：头条卡与下方列表、4 个底栏标签可见，底部栏不遮住列表末尾；系统日志有大量 `ImageSource: CreatePixelMap success` 与 NETSTACK `RespCode:200`；期间也有备用线路超时/报告类系统 E 日志及一条 `codec_image_proxy DoJpegDecode failed -2`，见第 3 节 |
| 4 | 长列表上滑/复用（基础） | **PASS（基础）** | 首页连续 `fling` 3 次后截图 `14-feed-after-scroll.png`：列表继续显示新条目、缩略图有内容、无空白卡片/错位崩溃、底栏仍悬浮；未做到自动逐项比对“每个标题↔Image 像素”的语义核对 |
| 5 | 详情页加载（含旧续播点） | **PASS** | 点头条进入详情 `02-detail.png`：Hero、元信息、正文、播放主按钮“继续播放”；存在旧版本保存的续播点后出现“继续播放”与“看到 16:56”提示；返回后再进 `08-detail-after-player.png` 出现“看到 18:29”；第二篇详情 `15-detail-second.png` 显示“播放”与正文/图片正常 |
| 6 | 播放器起播、续播、画面可见 | **PASS** | 点“继续播放”进入全屏页 `03-player-enter.png`（约 2s 后）：竖屏页面中间出现正常视频画面（左右不裁切、上下留黑为 contain），可见暂停图标/锁定按钮/”16:56 / 18:49”进度/全屏按钮；AVPlayer 系统日志在 00:28:16 出现 `OnSeekDone ... currentPositon: 1016100`（16:56），证明恢复到了旧断点；实际播放继续推进（后续截图画面变化、横屏仍显示画面）。本次 HAP 未额外打印 `onSurfaceCreated/firstPlay` 业务日志，结论来自真实播放画面 + AVPlayer seek 回调，而非声称文档已打印这组日志 |
| 7 | 进入横屏全屏 | **PASS** | 通过 `ui layout` 找到可见全屏按钮 bounds（约 1134–1212, 2616–2694），点击中心 (1173,2655)；`device screen rotation` 由 ROTATION_0 变为 **ROTATION_270**，尺寸 1260×2720 → **2720×1260**；`06-player-landscape.png`：视频铺满可用高度、按源比例保留左右黑边，无裁剪拉伸；系统状态/导航栏不可见 |
| 8 | 横屏按返回键先退出全屏 | **PASS** | `ui press_key Back` 后旋转回到 **ROTATION_0**、1260×2720；`07-after-back-exit-fullscreen.png`：仍在播放页竖屏视图、系统栏恢复显示、画面继续可见、无崩溃/黑屏 |
| 9 | 竖屏再返回退出播放页：应用沉浸基线与续播交接 | **PASS** | 再按 Back 回到详情 `08-detail-after-player.png`：Hero 仍延伸至透明状态栏/自绘顶栏下（未被重新挤下），底部悬浮续播条显示“看到 18:29”；说明宿主恢复全屏沉浸基线、没有把应用降级为普通全屏/锁死竖屏；Store 内存续播值已被详情读到 |
| 10 | 播放中退后台（Home）系统行为 | **PASS（系统暂停）** | 第二篇详情点“播放”进入播放页后按 Home；`foreground` 为空；日志先后出现 `UIAbility onWillBackground/onBackground`、`MrdsAbility: onBackground, diag flushed`，约 0.9s 后 `AVPlayerCallback ... current state: 6`、`AVPlayerNapi notify paused`；重新 start 回应用后前台为 com.mrds.app，布局中仍有 Slider（播放页仍在），无崩溃。未验证真实声音是否从扬声器停止（以系统状态日志判断），未模拟来电/其他媒体抢占音频焦点 |
| 11 | “我的”页统计与真实线路状态 | **PASS** | 点击“我的”；`ui find` 找到“我的收藏”“设置”，`已配置线路` 存在；未找到旧的“线路正常”文案；`11-mine.png` 显示三枚事实数字/入口/设置行布局正常 |
| 12 | 设置页：移除自动播放开关、分隔线/卡片 | **PASS** | 点击“设置”；`ui find` 找到“播放”“封面隐私模糊”“数据”；未找到“进入详情自动播放”；`12-settings.png`：线路/网络/播放/数据分组分隔线位置正常，播放分组只保留隐私模糊 |
| 13 | 搜索 Tab 导航 | **PASS（仅页面重定向）** | 点击底栏“搜索”后顶部标题“搜索”出现（`13-search-tab.png`）；未输入关键字、未验证键盘/搜索请求/历史 |
| 14 | 崩溃/致命错误探针 | **未发现应用崩溃** | `devecocli log --crash --bundle-name com.mrds.app --from 20m` 只返回“Preparing log request…”（无 fault 输出）；应用全程存活、可重新前台；未以空输出替代人工查看 faultlog 目录 |

## 2. 本轮真机已验证的关键修复

- `XComponentType.SURFACE` + `XComponentController.onSurfaceCreated` 起播：**视频实际出画并继续播放**（不是只有进度条）；修复前依赖的 `onLoad` 路径在当前调试包中不再使用。
- 竖屏/全屏按钮点击的真实命中区域与界面绘制一致（通过 `ui layout` 取 bounds 后点击成功）。
- 横屏进入/退全屏的旋转、屏幕尺寸切换、仍留在播放页：**通过**。
- 退页后应用全局沉浸恢复：**通过**（详情 Hero 仍位于状态栏下，未被非全屏布局挤压）。
- 毫秒续播/退出写回：**通过**（恢复旧 16:56 到实际 1016100ms；播放中退出后详情立即显示 18:29；约 18:49 片尾前的进度已正确保存到内存；尚未做完整“看完→重进从头”及重启后的最终值比对）。
- 冷启动不闪年龄门（保留已确认数据）与 Store 初始化先于页面：**通过**（快速截图直接是首页）。

## 3. 观察到但尚未定为应用缺陷的系统日志

- `NETSTACK ... curl_code/errCode:2300028 / CURLcode result 28`：在冷启动探测备用线路/镜像时出现多次超时；主站内容仍成功加载，未出现用户可见失败。可能来自内置/生成的境外镜像不可达；需要与 Diag 一起统计线路失败并确认是否拖慢冷启动（本次启动约 1.6s + 页面快速出首屏）。
- `NETSTACK ... netstack_chr_report ... invalid ipType/event report failed`：来自 HTTP 系统库的统计上报日志，不是应用层崩溃。
- `codec_image_proxy DoJpegDecode_ failed -2` / `JPEGHWDECODER failed -2`（00:33:19）：只出现一次，发生在列表快速滚动/打开另一详情后的图片解码阶段；截图 `15-detail-second` 中封面和正文图片可见，未定位到哪张图失败，也未出现应用 Toast/崩溃。后续需在 `ImageLoader` 加脱敏统计（只记尺寸/错误码，不记完整 URL）确认是渐进 JPEG/特殊图片导致还是临时解码失败。
- 无应用层 E/F 日志显示未捕获异常（只看到上述系统库/解码日志与 `LoadFromTypeface not variable font` 字体提示）。

## 4. 本轮未覆盖（必须继续真机/模拟器）

- 全新安装/清除数据后的 18+ 门、首同意后冷启动不闪；避免清除设备上已有用户收藏/历史，本轮未执行。
- 来电、其他媒体抢占音频焦点（`audioInterrupt` 回调实际触发）、锁屏、画中画/播控（本版本未提供）。
- 连续进入/返回 20 次、快速切换横竖屏/分屏/折叠、平板设备；低内存 `onMemoryLevel` 与 PixelMap 回收；磁盘满/离线取消重试/收藏同步离线。
- 播放到自然完播→退出→重进是否从头；拖动进度条/位置点击/锁定手势/亮度音量手势的实际 UI 行为。
- 搜索提交/历史/无结果/弱网错误；评论成功/失败草稿/审核提示；收藏取消不删离线；设置代理/自定义线路/线路切换。
- 正式 release 签名/HAP 安装升级；release 混淆；`scripts/release.ps1` 在真实正式签名配置下的演练。

## 5. 后续动作

1. 继续执行上述未覆盖场景；对可复现 UI/播放器缺陷修复后重新构建并回归。
2. 在 `PlayPlayer`/`VideoController` 补充脱敏的 `onSurfaceCreated/firstPlay/prepared/seekDone/error` hilog 点（不打印内容标题/URL），方便后续自动化判定。
3. 针对 NETSTACK 超时与图片解码失败各做一次最小复现/统计，确认用户影响后再决定是否调整镜像探测或图片解码兼容。
4. 截至首轮测试结束时设备保持安装 1.7.0 (1000023) 调试包；旧数据保留。后续公开发布与更新检查实测见第 6 节追记。

## 6. 追记：GitHub Releases 应用内检查更新真机端到端（2026-12-15 23:00–23:14）

环境不变：HUAWEI Mate 60 Pro / API 26 (Release)。公开 release HAP 位于 `dist/mrds-1.7.0.hap`、`dist/mrds-1.7.1.hap`；本地设备截图 `tmp/audit-2026-12-14/device/20…32…png`（含设备状态栏/账号头像等，不随公开仓库发布）。

| 步骤 | 结果 | 证据 |
| --- | --- | --- |
| 在已安装 1.7.0 调试包的设备上 `devecocli device app install dist/mrds-1.7.0.hap --replace` | **PASS**：保留本地数据的 release 模式 HAP 覆盖安装成功；设备包版本 `1.7.0 / 1000023` | 设置→关于显示 v1.7.0 / 1000023；应用启动后首页正常 |
| 我的→设置→滚动到底→关于；检查更新入口副标题 | **PASS**：显示“从 GitHub Releases 检查新版本”，不再是手动分发/版本文件提示 | `find` 返回该文案；截图 23-release-about |
| 点击检查更新（GitHub API 上只有 v1.7.0） | **PASS（接口）**：真实设备连接 GitHub API 成功，弹出“当前已是最新版本 v1.7.0” | `24-update-checking.png` 捕捉 Toast；`25-update-result.png` 显示副标题仍停留在初始值——发现 v1.7.0 的响应式提示 bug |
| 修复 `@Builder` 响应式并发布 v1.7.1 后，用仍安装 v1.7.0 的旧包再次检查 | **PASS**：弹出“发现新版本 1.7.1”对话框，显示更新说明、`mrds-1.7.1.hap · 0.97 MB · SHA-256 abf85dbd…` | `27` 最初 release 正文含 Markdown 标记，系统弹窗纯文本显示效果差；随后将 Release 正文改为简短纯文本（不改 tag/资产），重新检查 `29-v171-dialog-refreshed.png` 展示纯文本正常、无遮挡；说明文案后续保持纯文本 |
| 点击「查看发布页」 | **PASS**：`device app foreground` 变为 `com.huawei.hmos.browser / MainAbility`；截图 `30-open-release-browser.png` 显示手机浏览器访问 github.com，仓库 `lujih/mrds-harmony`，Releases / v1.7.1，绿色 Latest 标记，tag v1.7.1 / commit 6ea47af | 系统浏览器打开规范化的 Release 页面；不是静默下载/安装 |
| 安装公开 `dist/mrds-1.7.1.hap --replace`，重开→关于→检查更新 | **PASS**：设备应用信息为 `1.7.1 / 1000024`；关于页显示 v1.7.1 / 1000024；点击检查更新后 Toast 成功且副标题刷新为“当前 v1.7.1 · 已是最新” | `31-v171-release-home.png`、`32-v171-latest-hint.png`；`ui find 'text=当前 v1.7.1 · 已是最新'` 命中 bounds [126,1335,533,1383]。验证 v1.7.1 的响应式修复实际生效 |

补充说明：

- v1.7.0 Release 的 HAP 实际显示过“已是最新”和“发现新版本”两种 Toast/弹窗；其副标题未刷新是界面绑定问题，已在 v1.7.1 修复并实测。v1.7.0 的 tag/资产保持不可变，没有替换旧包。
- Release 正文改为纯文本后，v1.7.1 应用弹窗还会在正文末尾附带“安装包/资产摘要”信息；GitHub Release 的资产列表与 digest 已独立校验，SHA-256 `abf85dbd…a41d8` 与本地 HAP 一致。
- 本轮真机实际命中了 GitHub 公共 API 正常 200 路径；“新版本”和“已是最新”均通过真实 API 返回。限流/超时/自定义代理/系统网络不可用等异常分支未在真机制造，由 `tests/update-check.test.mjs` 的 mock 覆盖。
- 安装 v1.7.1 后，该设备保持安装公开 release HAP（1000024）；用户本地收藏/历史/数据库保留。
