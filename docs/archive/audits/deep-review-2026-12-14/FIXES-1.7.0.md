# 1.7.0 修复记录（对应 2026-12-14 审查报告）

> 基线：2026-12-15；版本 **1.7.0 / versionCode 1000023**。本文件记录已落地修复、实际验证结果、仍需真机/后续事项。审查报告与四份 REFACTOR 文档保留修复前问题基线，不因本轮修复回写。

## 1. 已落地修复

### P0-1 发布身份与门禁
- `AppScope/app.json5` → `1.7.0 (1000023)`；`SiteConfig.APP_VERSION` 同步；根 `version.json` 改为未发布模板（旧 1.6.11/1000022 不再重打）。
- `scripts/release.ps1` / `release.sh`：必须显式传非 `default` 签名配置，强制 `devecocli build --build-mode release --signing-config <name>`；缺配置直接失败。
- `scripts/gen_dist.mjs`：通过 `tar` 读取 HAP `module.json`，拒绝 `app.debug !== false` 或 `buildMode !== 'release'` 或版本不一致的产物；生成 `release-notes.txt`；下载页适用 API/权限/编译 SDK/签名描述/commit 从实际 manifest 生成，不再硬编码 API23 或接受自由文本 debug 签名。
- `scripts/ci.sh`：缺 devecocli 直接失败，不再静默跳过；补全全部 Node 守卫+ArkTS+UI 门禁+build。
- `module.json5` 移除未使用的 `GET_NETWORK_INFO`，保留真实使用的 `INTERNET`/`VIBRATE`；`PrivacyPage` 权限披露同步（INTERNET + VIBRATE 12ms 触感）。`gen_dist` 生成权限列表来自 manifest。
- 说明：本机只有 debug 证书，未生成正式 release 包；`gen_dist` 对当前 debug HAP 实测拒绝（exit 2），`release.ps1` 无配置实测拒绝。正式发布仍需在受保护环境配置 release 证书。

### P0-2 启动水合/Store
- `EntryAbility.bootstrap` 在 `loadContent` 前 await `Store.init/Diag.init/ParserConfig.init/OfflineService.init`，再 await `DomainResolver.init`；失败兜底仍进页面并发布 `storeReady`。移除 onCreate 中异步 Diag.init；crash watcher 在 Diag 初始化后注册并修正 `curRow`/`curSize` 文案与日志参数。
- `Store`：`writeQueue` 串行化所有 `put/flush`；初始化完成 bump `storeRev`+`storeReady`；异常不再将年龄确认静默重置，仍重置内存与偏好默认并安全降级；续播 `resumes` 内存 Map 先更新再入队；`resumeOf/saveResume` 用内存真源。
- 注意：`Store.setCustomLine`、`DomainResolver`、`SiteService.activeBase` 多真源尚未完全合并为 `SiteSession`（见残余风险）。

### P0-3 起播 / 播放器
- `PlayPlayer.ets`：`XComponent` 改 `XComponentType.SURFACE`，通过继承 `XComponentController` 的 `onSurfaceCreated(surfaceId)` 绑定、`onSurfaceDestroyed` 通知；移除 `.onLoad` 依赖。`PLAYER_ID` 非空。
- `PlayPlayer` 画面宽高使用扣除外层 32vp 的可用宽度 `Math.max(0, xComponentWidth-32)` 与可用高度等比 contain；`UIVideo` 移除全局 `vp2px+'px'`，组件高度返回 vp 数值/百分比。
- `VideoController`：移除构造时自动 `createAVPlayer` 与 `GlobalContext/ScreenUtil` 依赖；懒创建 + `creating` Promise 复用 + disposed/generation 语义；释放幂等、先 off 监听并置空引用、released 状态不递归 release；所有 play/prepare/pause/reset/release/setSpeed/seek/setVolume 调用有状态守卫/try-catch/Promise catch（按 SDK：setSpeed/seek/setVolume 为同步 void，其他为 Promise）。
- `audioInterrupt`：注册回调，PAUSE/STOP 提示时暂停；`error` 事件转状态，最多自动 reset 一次，再失败保持停止；`PLAYING` 不再自动改窗口亮度；`GlobalContext` 换为组件注入 `windowClass`、vp 屏幕尺寸；修复 `initProgress` 除零/NaN、`videoHeight/width` 零值守卫、手势 vp 单位、seek 使用 `SEEK_CLOSEST`。
- `PlayerPage`：进入捕获窗口基线（layoutFullScreen/brightness/isKeepScreenOn/getPreferredOrientation），从真实窗口高设置 `componentHeight` 并监听 `windowSizeChange`；`UIVideo` 只通过 `@Event onWindowModeChange` 请求；宿主队列式 `applyWindowModeInternal`：横屏=全屏+隐藏系统栏+LANDSCAPE；退全屏=PORTRAIT+显示透明栏+恢复基线；退页幂等恢复基线（方向/亮度/常亮/布局/透明栏）并 off 监听；删除 120ms 定时器。`UIVideo` 不再直接 setWindowSystemBar/layout/orientation/brightness，保留手势亮度调用由宿主注入窗口并退出恢复；移除初始化阶段 `ScreenUtil`。
- 续播：`VideoController` 发布 `positionMs/durationMs`（timeUpdate/时长）、`getPositionMs/getDurationMs/isPlaying/isCompleted/seekToMs`；`PlayerPage` 用 500ms 观察器，不解析展示字符串；首次有效时长后用毫秒 seek，pending 窗口防旧进度回写；只有暂停/播放中约5s/退页才保存；片尾/完播保存 0 并立即更新 Store 内存；退出先更新内存续播点再触发 `playerClosed` 事件。

### P1 图片 / UI
- `NetImage`：`@Prop @Watch('onSrcChanged') src`、`aboutToReuse/aboutToRecycle`、generation 请求代次、切图清空旧 pm/failed/imgRatio、单层重试（失败只显示重试，由 ImageLoader 集中 3 次下载）；旧响应不覆盖新图。
- `ImageLoader`：LRU 使用完整 `url@width` 键；命中 touch 正确 key；重复解码对象保留缓存实例；trim/trimToBytes/releaseAll 只撤销缓存引用并同步账本、不在可见期强制 release 共享 PixelMap；64 位双种子哈希文件名；唯一临时文件+renameSync 原子替换；fd 全部 try/finally；磁盘 128MB 上限按旧 mtime 淘汰；下载 16MB 上限、3 次重试集中、`usingProxy:false` 关代理；保留缓存的旧 `.img` 会计入容量并最终淘汰。
- `MineTab`：`MineFactCell` 组件化（@Prop count/label）让三枚大数字跟 @State 刷新；线路胶囊改“已配置线路/未配置线路”中性真实状态，不再伪造“线路正常”。
- `SettingsPage`：移除无消费者的“进入详情自动播放”开关与 autoPlay 绑定；分隔线改为行前绘制并由左右 padding 18 容器内缩，修复 width100%+margin 溢出；`autoDiscover` 成功后重置会话；其余线路/代理逻辑未重构。
- `DetailComments/DetailPage`：提交返回 Promise<boolean>，失败保留草稿、提交中防重/发送中、成功且输入未被改才清空；评论加载 commentSeq 防旧响应；成功才 reload，错误仅页面存活时 toast；loading/error 分支补顶部 56+topAvoid 并填满权重；取消收藏不再删除离线缓存文件；收藏时检查已有离线。
- `FeedList`：请求代次保留；reload 清空 seen/rows/items，跨页+页内按 id 去重，LazyForEach key 唯一；根 onAreaChange 按实际宽度更新 sidePad。
- `PrivacyPage`：手动滚动章节阈值改为顶栏下沿相对值并取最后一个满足项（记录最近窗口坐标），修 `<24` 永不触发。
- `Index`：根 Stack onAreaChange 更新实际窗口宽度驱动悬浮栏宽度。
- 删除未引用 `ic_share.svg`；新增 UI 基线文件 `tools/lint_ui_baseline.json`（历史指纹 90 个/167 处，只阻断新增违规）；`npm run check` 现可真实退出 0。

### P1 数据 / 解析 / 缓存 / 评论
- `HttpClient`：预算路径保留条件头；`RequestBudget` 绝对 deadline + destroy 当前 HttpRequest + 过期停止后续跳转/重试 + finally 清定时器（Promise.race 带超时拒绝且后台 catch）；响应头兼容对象/JSON 字符串/字符串数组与大小写；网关解析 location.replace/assign/href/window.location；统一 `applyProxy`（关闭 false/开启 HttpProxy，覆盖 GET/POST/probe）；POST 检查 2xx；`declaredOrigin` 从 canonical/og:url 提取真实内容域（校验协议/主机/凭据/端口）。
- `HttpCache`：同进程写串行、唯一 generation tmp 文件、先 body 后 meta、generation/时间校验、try/finally 关 fd、失败清理 tmp、超 80MB 按旧条目成组删除不再整库 clear、read 校验 meta、clear/size 单文件异常不中断全部。
- `OfflineService`：job.token/attempt 代次化；cancel/clearQueue/clear/remove 取消运行中任务；enqueue 新 token 不受旧取消影响；每次尝试清理旧目录、保存前后检查取消、单图失败计数并重试（最多 3 次/2s·4s 退避），最终仍缺图 → failed、清理目录、不写完成 detail；JSON 读取/校验；entries/count/has 只认可有效 detail.json；writeText try/finally。公共 API 不变。
- `ParserConfig`：删除对 `breast.txapgzcyw.cc` 的魔法重置；默认规则与根 parser.json 对齐；routes HTTPS 主机/端口/凭据/内网/后缀校验加强；正则校验拒绝常见嵌套无界量词。`parser_rules.test`/`parse.test` 仍通过。
- `HtmlUtil`：attr 左边界+转义+大小写不敏感；decode 支持十进制/十六进制数字实体与合法码点上限；abs 支持 ./、../、?、#、协议相对与 base 归一。
- `SiteService`：activeBase 优先 `HttpClient.declaredOrigin`；删除未用重复 private parseList；取消 40K 提前截断；移除“一次超时即 blocked 提前熔断”。
- `FeedService`：搜索关键词只 trim 保留词间空格/大小写；使用配置 search.next + 通用 next 解析，归一为同源 path；`hasMore` 由解析到的 next 决定，不靠 indexOf(模板)；实际下一页请求仍使用模板（PageResult 未扩展，见残余）。
- `CommentService`：load 运行时结构校验/深度上限 6/单条隔离；post 严格 2xx+JSON 解析 status===1 或 "1"，不再子串匹配。
- `UpdateService.safeUrl`：严格 HTTPS URL 解析，拒绝 userinfo/反斜杠/控制字符/非法端口/IPv6 字面量/localhost/内网保留 IPv4 含完整 172.16-31。

## 2. 实际验证（2026-12-15 本机）

| 检查 | 结果 |
| --- | --- |
| `npm test` | **PASS**（包含新增 `source_contracts.test.mjs`、`release_guards.test.mjs`；version consistency 1.7.0 unreleased PASS） |
| `npm run check` | **PASS（exit 0）**；UI token 门禁：新增违规 0，历史令牌债 167 处（90 个唯一基线指纹）；R1=106/R2=38/R3=23/R5=0 |
| `devecocli check arkts`（加入 GitHub 更新检查后） | **exit 0，No errors found in 73 file(s)**；warning 90 条（63 条未处理异常提示、18 条 deprecated、8 条 INTERNET 权限提示、1 条 VIBRATE 权限提示）；修复前 153 条 |
| `devecocli check lint`（修复后） | **exit 0；0 Errors / 28 Warnings / 4 Suggestions，Files checked: 20** |
| `devecocli build clean` + `devecocli build`（最终源码） | **均 exit 0**；**19s 667ms**，49 tasks / 44 executed / 5 up-to-date；debug signed HAP **2,276,541 bytes**，sha256 `90191768f56e8b910adfeaef4aca78af124afd71a1d59129f321bc1adde2e035` |
| 最终 HAP manifest | `versionName=1.7.0, versionCode=1000023, debug=true, buildMode=debug, compileSdkVersion=26.0.1.120, minAPIVersion=targetAPIVersion=260000026`；权限 `INTERNET, VIBRATE`（debug 调试验证包，不是正式发布物） |
| 发布拒绝验证 | `node scripts/gen_dist.mjs <debug hap>` → exit 2 并提示 refuse to publish；`scripts/release.ps1` 无签名配置 → 抛错拒绝（未改 dist） |
| `npm test`（公开版） | **PASS**：合成 fixtures 全部解析回归 PASS；更新检查 **22/22 pass**；version consistency `1.7.0 (1000023) 6d26f04cbd08 — released PASS` |
| 公开发布构建 | `devecocli build --build-mode release` **exit 0，47s 150ms**；`dist/mrds-1.7.0.hap` **1,017,229 bytes / 0.97 MB**，sha256 `6d26f04cbd0879438ff0be9cd7985a752c1a31678fb1a392921c719fdbc736bf`；manifest `debug=false, buildMode=release`；`hap-sign-tool verify-app` 成功；签名 profile 为 debug 类型（公开包仅适用于已注册调试设备或自行重签） |
| 文档/链接 | 新增/重写 README/DESIGN/ROADMAP/CHANGELOG/docs README/TESTING/RELEASE/ui-lint/distribution 与本文；AUDIT 目录相对链接校验无断裂（本轮交付前再校验） |

> 说明：`SettingsPage.autoDiscover` 的 `SiteService.resetSession()` 补加后已重新执行最终 clean build（上表最终数字）；更早一次 clean build 为 25s 421ms / 2,276,570 bytes（sha `a4ca2b56…`），仅作过程记录，不作为交付摘要。由于签名/时间戳，重新构建摘要可能变化。

## 3. 仍需真机/后续（未宣称完成）

1. **真机/模拟器已执行首轮，尚未覆盖全矩阵**：HUAWEI Mate 60 Pro（API 26 Release）已通过升级安装、保留数据冷启动、首页/长列表、详情、播放器起播/续播、横屏全屏、返回退全屏、退页沉浸恢复、后台系统暂停（AVPlayer paused）、我的/设置等；记录见 [DEVICE-TEST-1.7.0.md](DEVICE-TEST-1.7.0.md)。仍需验证：全新安装/18+ 门、真实来电/媒体抢占 `audioInterrupt`、连续重入 20 次、完播重进、低内存 PixelMap 回收、离线取消/重试、评论/收藏跨重启、搜索提交、平板/折叠与正式 release 包。当前真机包为本机 1.7.0 debug signed（sha `90191768…`）。
2. **正式商店/发布证书**：已生成 release 模式 HAP 并发布 v1.7.0 GitHub Release，但用的是维护者调试证书（profile 类型 debug），未取得正式商店证书；release 混淆三模块仍 `enable=false`；后续正式签名发布按 [../RELEASE.md](../../../RELEASE.md) 执行。
3. **HTTP**：系统自动重定向下 `Fetched.url` 仍可能是原请求地址（已用 canonical/og:url 修正内容页 activeBase）；`RequestBudget` 的 destroy 时机/错误码需真机验证；远端规则版本单调/签名/信任域/worker 预算未做。
4. **分页模型**：Feed 仍按模板请求下页，`PageResult` 无 next 游标字段；当站点 next 与模板不同时仅 `hasMore` 准确，未真正跟随任意 next。
5. **架构重构未全做**：DetailPage/SettingsPage 仍千行级；`SiteSession` 单一真源、组件 ActionButton/ToggleRow、全页响应式/左右挖孔、条件顶栏模糊、字体缩放/48vp 热区等未完成；历史 UI lint 债 167 处仍在基线中。
6. **死下载代码**：`VideoDownloadService` 仍保留且关闭；其 HLS 合并/任务状态机缺陷未修，按 ROADMAP 从主包移除或独立重写再启用。
7. **测试缺口**：Node 解析测试仍是 JS 副本，没有直接执行 ArkTS Parser；没有 Hypium/真机自动化；`source_contracts` 是防回退静态守卫，不是行为测试。
8. **依赖/供应链**：vendor 上游 SHA/原始 zip/清单仍需补齐；`ui_base` 播放链只用 Logger；全局 `getContext/vp2px` 等 18 条 deprecated warning 部分仍在 vendor/未用工具文件里（如 ScreenUtil/GlobalContext、UIVideo 初始化默认 window），后续清理时同步回归。
9. **GitHub Releases 更新检查**：`UpdateService` 已按参考项目接入公开仓库 API，22 项 mock 行为测试通过；真实设备上网验证结果见 DEVICE-TEST 追记。若 GitHub 网络不可达会明确报错，不绕过用户代理或静默安装。

## 4. 1.7.1 发布后补丁（真机发现）

- v1.7.0 发布后在 Mate 60 Pro 上安装公开 release HAP 并点击「关于 → 检查更新」：GitHub API 实际返回成功，Toast 显示“当前已是最新版本 v1.7.0”；但结果副标题仍为初始值、动作仍“查看”，因为 `@Builder linkRow` 按值接收 `this.updateHint`/`this.checkingUpdate ? ...` 字符串，状态变化不刷新 Builder 内节点。
- 修复：`linkRow(title, subOf, actionOf, ...)` 改为在组件内调用 `subOf()/actionOf()` 读取 `@State`，检查更新入口传响应式箭头函数。重新 release 构建并发布 **v1.7.1 / 1000024**（HAP 1,016,697 bytes，sha256 `abf85dbd3df43e62e09dfa6f8e42237a938e69aaa40364c9ad04d8155f3a41d8`，验签成功）；v1.7.0 tag/Release 资产不再改动。
- 真机端到端：v1.7.0 安装版再次点击检查更新 → 弹出“发现新版本 1.7.1”对话框（说明、HAP 大小、SHA-256 摘要），确认提示“查看发布页”；点击后系统浏览器打开 GitHub Release 页面，返回应用；结果副标题/动作已随状态更新。
