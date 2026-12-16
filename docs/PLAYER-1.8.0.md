# v1.8.0 自研播放器设计与真机验收

> 历史版本记录：v1.8.0 已发布；其后的真机体验修复见 [PLAYER-1.8.1.md](PLAYER-1.8.1.md)（上下遮罩收紧、系统媒体音量、紧凑 HUD/按钮）。本文保留 v1.8.0 初版架构与验收事实。

> 版本：v1.8.0 / versionCode 1000025（**已推送 tag `v1.8.0` 并发布 GitHub Release**；参考 Bika 单资产风格，Release 唯一附件 `Mrds-HarmonyOS-1.8.0.hap`）
> 目标：替换老旧 vendored UIVideo 播控，使用公开 AVPlayer 播控 API + XComponent 构建现代、稳定、功能完整的原生视频播放器。
> 环境：HUAWEI Mate 60 Pro，HarmonyOS 7 / API 26 Release；本机 DevEco SDK 26.0.1.120。

## 1. 架构

| 文件 | 职责 |
| --- | --- |
| `entry/src/main/ets/player/PlayerOptions.ets` | `PlayerSpeedOption`/`PlayerScaleOption` 枚举映射、默认项、时间格式化、边界钳制、手势 seek/进度换算纯函数 |
| `entry/src/main/ets/player/PlayerEngine.ets` | 唯一持有 `media.AVPlayer`；状态机、事件绑定/解绑、surface 附着、seek 恢复、缓冲、音频焦点、错误与重试 |
| `entry/src/main/ets/view/player/PlayerHud.ets` | 音量/亮度/滑动 seek/双击快进快退 HUD（不参与命中测试） |
| `entry/src/main/ets/view/player/PlayerSettingsSheet.ets` | 倍速与画面比例底部抽屉；横竖屏均完整显示 |
| `entry/src/main/ets/pages/PlayerPage.ets` | 宿主窗口/方向/亮度/常亮、XComponent SURFACE、手势层、自绘进度条、播控 UI、续播持久化 |

### 引擎状态与数据流

- 页面只持有 `PlayerEngine` 并读取只读 getter；引擎在状态/进度变化时通过构造回调触发 `syncFromEngine()`，不直接操作 UI 节点。
- 所有 AVPlayer 回调先校验 `!disposed && this.player === p`；`release()` 先置 disposed，再统一 `off` 事件与释放旧实例，重复 release 无副作用。
- 创建：`media.createAVPlayer()` → 绑定事件 → `url` → `initialized` → 等 `surfaceId` 就绪 → `surfaceId=...` + `prepare()`。surface 先到/后到均可；`prepared/playing/paused/completed` 期间 surface 重建可重绑，不重复 prepare。
- `prepared`：读取 duration/尺寸（本机 HLS 的 width/height 上报 0，不假设非零）、应用 `videoScaleType`/音量/倍速；续播目标满足 ≥3s 且距结尾 >3s 时精确 seek，`seekDone` 后再 `play`。
- `timeUpdate`：仅在非 seeking 且非 scrubbing 时回写进度，使用毫秒数值；`durationUpdate` 更新总时长与缓冲比；`seekDone` 用 `player.currentTime` 回写实际位置。
- `bufferingUpdate`：`BUFFERING_START/END` 驱动缓冲指示；`CACHED_DURATION`（毫秒）与 `BUFFERING_PERCENT` 驱动缓冲轨；进度条已播轨永不超过当前 scrub/position 与 100%。
- `videoScaleType`：默认 `VIDEO_SCALE_TYPE_SCALED_ASPECT` 完整显示；可切 `FIT_CROP` 铺满、`FIT` 拉伸。仅 prepared 及后续可设置状态调用；设置失败只记日志，不破坏播放。
- `PlaybackSpeed`：8 档枚举 0.5×–3.0×，`setSpeed(media.PlaybackSpeed.*)`；完播自动恢复 1.0×，重播显式重新应用 1.0×/当前比例。
- 音频焦点：`audioInterrupt` 的 PAUSE 记录是否本在播放，RESUME 时若页面仍 active 且由焦点抢占则恢复；STOP 不自动恢复；用户手动暂停清除抢占标记；退后台/onHidden 暂停并不自动恢复。
- 错误：`error` 回调与 `state=error` 都归一为错误态，记录 code 到日志状态（不上传）；UI 显示错误卡与“重试/返回”。重试对 error 实例 `reset()`，`idle` 后重新赋源；reset 失败或实例 released 则解绑旧实例并重建 AVPlayer；重试位置取当前位置（若在可续播范围）。
- 续播：5 秒节流经 `Store.saveResume` 串行写队列；暂停/隐藏立即保存，退页写 `playerLastId/playerLastPos/playerClosed` 兼容详情页；完播清除断点；新实例从保存位置 seek 成功后再起播。

### 手势与 UI 交互

| 交互 | 行为 |
| --- | --- |
| 单击画面 | 显示/隐藏播控；播放中 3.5s 自动隐藏；暂停/拖动/错误/设置时保持显示 |
| 中央按钮 | 播放/暂停；缓冲时显示 LoadingProgress；完播显示“重新播放”；点按有 350ms 防抖避免双击两次翻转 |
| 双击左/右 32% 区域 | 快退/快进 10s，HUD 显示方向图标、动作与目标时间；结束后保持原播放/暂停状态，已结束则从目标恢复；暂停时双击仍暂停 |
| 双击中央 | 播控隐藏时由手势层接收，显示时由中央按钮接收；防抖后均只切换一次播放状态 |
| 横向滑动 | 整屏约对应片长 15%（限制 30–120s），HUD 实时显示目标/总时长；松手精确 seek；开始时暂停、结束后按手势前状态恢复 |
| 左侧上下滑 | 宿主窗口亮度 0.01–1.00，节流约 80ms 应用；HUD 显示图标/亮度/百分比/进度；退页恢复进入前亮度（含 -1 跟随系统） |
| 右侧上下滑 | AVPlayer `setVolume(0..1)`，HUD 实时百分比与静音图标；底部音量按钮可切换静音，拖动音量自动解除静音 |
| 进度条 | 自绘三轨（整轨/缓冲/已播）+ 发光拇指；`onTouch` Down/Move/Up 自行实现点击定位、拖动预览与释放 seek，使用 Block 命中模式避免被全屏手势层抢占 |
| 设置面板 | 底部玻璃抽屉：8 档倍速网格、适应/铺满/拉伸三卡片、片源信息与手势提示；点击即时应用；返回键先关闭面板；scrim 点击关闭 |
| 锁定 | 左侧锁图标锁定后仅保留解锁按钮（lock_fill）；全屏手势/双击/控制全部禁用；横屏锁定同样生效 |
| 横竖屏 | 底部全屏/恢复竖屏按钮；宿主串行执行 Orientation/系统栏/全屏切换；返回键先关闭面板→退出横屏→最后退出页面；退页恢复进入前方向/系统栏/亮度/常亮 |
| 安全区 | 顶栏/底栏/音量亮度使用系统 `topAvoid/bottomAvoid/leftAvoid/rightAvoid` 转 vp；XComponent 与手势层全屏；横屏底栏、设置面板经布局 bounds 验证不越界 |

### 自绘进度条为什么不用默认 Slider

API 26 的 `Slider` 在透明轨道/自定义 Buffered 轨叠加时，真机 `ui drag` 从拇指位置起拖会被底层全屏 PanGesture 抢走（日志只出现背景 `gesture=seek`，Slider 的 Begin/Moving 未触发；点击轨道可触发）。为保证真实触控的拖动预览与精确松手 seek，改为自绘轨道 + 自绘拇指 + Stack `onTouch`，`hitTestBehavior(HitTestMode.Block)` 抢占底层手势。真机并发注入 swipe 时日志为 `state=paused`（Down）→ `seek request`（Up）→ `seekDone` → `state=playing`，拇指实时移动且时间气泡显示在拇指上方。

## 2. 自动化与静态门禁（工作区 v1.8.0 实际执行）

| 检查 | 结果 |
| --- | --- |
| `npm run check` | **exit 0**；UI 令牌门禁 PASS（新增违规 0，历史令牌债 167 条已登记）；Node 全通过 |
| UpdateService 行为测试 | 22/22 pass，覆盖 SemVer/资产/代理/限流/超时/资源释放 |
| `tests/player-options.test.mjs` | 6/6 pass：时间格式边界、clamp/seek±、百分比/轨比、手势窗口 30–120s、8 档倍速枚举映射、三种缩放枚举映射 |
| `source_contracts.test.mjs` | PASS（18 项）：AVPlayer/XComponent SURFACE、完整回调、seekDone 恢复、release 归属校验、无旧 vendor 依赖、自绘 onTouch 进度条与 Block 命中、中央切换防抖、手势/倍速/比例/锁/窗口/返回/续播/UI 令牌契约等 |
| `release_guards.test.mjs` | PASS；版本号/发布元数据守卫按 1.8.0/1000025 更新 |
| `devecocli check arkts` | **0 error / 71 warning**：59 异常处理提示、8 INTERNET、3 deprecated、1 VIBRATE；新增播放器文件无 warning；较 v1.7.1 的 90 warning 减少（删除 vendor） |
| 构建 | `devecocli build` 多次增量/全量成功（debug）；**最终候选包**重新 `build clean` 后 `build --build-mode release` 成功（33s 753ms，33 tasks / 32 executed / 1 up-to-date），HAP manifest `versionName=1.8.0, versionCode=1000025, debug=false, buildMode=release`，**982,649 bytes**，SHA-256 `9ab5f1122c63c3e9aea00e83e997177a6bd801f93ffe482f71f786398a5f5b99`；`hap-sign-tool verify-app` 验签成功，本机调试证书签名。设备安装后 `device app info` 为1.8.0/1000025，release 包冒烟日志 `surface attached → prepared → seekDone → state=playing` |

说明：最终 release 模式 HAP 已作为 GitHub Release `v1.8.0` 的**唯一资产**发布并归档到 `dist/Mrds-HarmonyOS-1.8.0.hap`（本地忽略目录另存 RC 副本）；`scripts/gen_dist.mjs` 回写根 `version.json` 为实际发行元数据，`version_consistency` 严格校验通过。`SHA256SUMS` / `release-notes.txt` / `version.json` / `download.html` 仅在本地生成校验，不上传为 Release 附件；公开页面只有版本化 HAP。

## 3. 真机验收矩阵（Mate 60 Pro / API 26 Release）

证据为本地 `tmp/audit-2026-12-14/device/p180-*.png` 与 `devecocli log --bundle-name com.mrds.app` 中 `MrdsPlayer`/`MrdsPlayerUi` 日志。设备画面含成人内容，全部仅本地忽略目录，不进入公开仓库。

| 场景 | 观测结果 | 状态 |
| --- | --- | --- |
| 覆盖安装/启动 | 1.8.0/1000025 debug HAP 与最终 release 模式 RC 均覆盖安装成功；设备应用信息 `versionCode=1000025 / versionName=1.8.0`；首页、详情正常；进入播放页日志 `surface attached changed=1` → `source assigned` → `prepare requested` → `prepared duration=1129337 size=0x0` → `scale=适应` → `speed=1.0×` → `resume seek to …ms` → `seekDone` → `state=playing` | PASS |
| 加载 UI | 进入瞬间显示“正在准备视频…” LoadingProgress、顶栏返回/标题、左侧解锁按钮；无白屏/崩溃 | PASS |
| 续播与退出 | 退出后详情迷你条“看到”更新为 18:11；再次进入日志 `resume seek to 1091787ms`（18:11）→ seekDone → playing；顶部返回退页日志 `state=paused → surface detached → released`，方向/系统栏恢复竖屏 | PASS |
| 画面比例 | 设置面板选拉伸/铺满/适应日志分别 `scale=拉伸/铺满/适应`，画面即时变化；适应模式竖屏下完整显示片源、上下黑边（实测 HLS 为竖版内容），铺满裁剪边缘、拉伸变形；片源信息因 HLS 尺寸上报 0 显示“网络视频 · 18:49” | PASS |
| 播放/暂停/防抖 | 中央按钮/底部按钮暂停并恢复；双击中央（隐藏时手势层；暂停显示时按钮两次触发被 350ms 防抖合并）日志每次只出现一次 `state=paused` 或 `state=playing` | PASS |
| 双击快进/快退 | 双击左侧 `seek request 297240ms`（约当前位置-10s）→ seekDone；右侧 `seek request 316417ms`（约+10s）→ seekDone；自动恢复播放 | PASS |
| 横向滑动 seek | 日志 `[MrdsPlayerUi] gesture=seek` → `state=paused` → 松手 `seek request …` → `seekDone` → `state=playing`；拖动中 HUD 显示时间图标、目标时间/总时长（截图 `13:51 / 18:49`），进度条/时间同步预览 | PASS |
| 进度条点击 | 点击轨道 x≈600px → `state=paused → seek request 533612ms → seekDone → state=playing`；暂停状态下点击只定位、不自动播放（后续“播放到结束”用例验证） | PASS |
| 进度条拖动 + 气泡 | 从 x=800 滑到 x=360（px），日志 `state=paused`（Down）→ `seek request 293507ms`（Up，目标按 vp 本地坐标换算）→ seekDone → playing；拖动中截图拍到上方圆角时间气泡“07:35”、放大拇指与轨迹跟随、底部时间同步 | PASS |
| 音量手势 | 右侧竖直向下滑，并发截图 HUD 显示扬声器图标、“音量 75%”、朱砂进度条；日志 `volume=75%`；向上滑到 100% 时数值饱和不再变化 | PASS |
| 亮度手势 | 左侧竖直向上滑，HUD 显示太阳图标、“亮度 77%”、进度条；窗口亮度即时变化，退页恢复基线 | PASS |
| 倍速 | 设置面板点击 2.0× 日志 `speed=2.0×`，面板选中态朱砂高亮；完播后重播日志 `speed=1.0×` | PASS |
| 设置面板（竖屏） | `ui find text=播放设置` 命中；8 档倍速、3 比例卡片、当前选中、手势提示完整可见，无遮挡；点选即时生效 | PASS |
| 设置面板（横屏） | 布局 bounds：标题 y86–151、倍速 405–647、比例 896–996、片源 y1092–1142、提示 y1181–1215，全部在 1260px 高度内；截图面板宽度受 maxWidth 680vp 约束居中，横屏可用 | PASS |
| 锁定 | 点击左侧锁按钮：controlsVisible=false、仅显示 lock_fill 圆形按钮；锁定期间中心单击、双击均无 `state/seek` 日志；点锁按钮解锁恢复控制 | PASS |
| 横竖屏与返回 | 点击全屏进入横屏 root bounds 2720×1260，画面竖版内容居中黑边；控制条按钮 bounds 全在屏内；横屏打开面板→Back 关闭面板且仍横屏（2720×1260）→再 Back 回竖屏（1260×2720）仍在播放页；应用内顶栏返回回详情 | PASS |
| 退后台/回前台 | 播放中按 Home 日志 `state=paused`；回前台页面保持暂停态，显示中央播放键与进度，不自动出声/自动恢复 | PASS |
| 完播/重播 | 将进度点到 18:37 附近后播放至结尾，布局文本出现“重新播放”，时长 18:49；点击重播日志 `speed=1.0× → scale=适应 → seek request 0ms → state=paused → seekDone at 0ms → state=playing` | PASS |
| 切后台后的续播/断点清理 | 回前台保持暂停在18:19；此前退出/重进已实测从保存位置续播；完播进入 ENDED 时 `completionSaved` 分支调用 `Store.saveResume(id, 0)`，退页最终保存候选值也为 0，重播/再进从 0 开始 | PASS（续播实测；完播断点清理为代码路径） |

## 4. 未在真机独立制造的路径 / 已知边界

- **AVPlayer error → reset → 重新赋源 / 重建**：已实现并在源码契约/编译中覆盖，但本轮真机网络未失败，未通过断网/坏地址实际触发错误卡与重试按钮；后续应增加可控 mock transport/HLS 坏地址测试。
- **audioInterrupt 来电/被其他媒体抢占**：已监听并实现暂停/恢复策略，但未用真实来电或另一播放器抢占验证；Home 后台暂停路径已实测。系统对后台的自动暂停与服务端强制停止的差异仍可能随系统版本变化。
- **HLS 分辨率/编码信息**：当前片源 `prepared` 上报 0×0，未触发有效 `videoSizeChange`，面板以“网络视频 · 时长”回退；未显示伪造分辨率/码率。
- 未实现/不宣称：画中画、后台音频、锁屏/播控中心 AVSession、视频离线下载、字幕/音轨切换、HDR、投屏。
- 仅 HUAWEI Mate 60 Pro 直板机实测；平板/折叠屏/自由窗口/多设备协同未跑完整矩阵；横屏是按设备宽高与安全区自适应，不单独做平板多栏。
- 真机 debug / release 构建均使用维护者调试证书；v1.8.0 已按 `docs/RELEASE.md` 冻结版本并发布。发布页参考 Bika HarmonyOS v1.5.4 只保留一个版本化 HAP；后续版本需递增 versionCode、更新 README/CHANGELOG/本文件，不允许替换已发布摘要。
