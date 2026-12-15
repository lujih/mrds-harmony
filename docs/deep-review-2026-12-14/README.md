# MrdsApp 全量深度审查报告（HarmonyOS 7 / API 26.0.0）

> **2026-12-15 更新**：针对本报告的修复已落地到 1.7.0（versionCode 1000023），实际修复范围、验证结果与残余风险见 [FIXES-1.7.0.md](FIXES-1.7.0.md)。本文件保留修复前的问题基线与证据，未把待验证/未完成项回写成已修复。

- **审查日期**：2026-12-14
- **对象基线**：分支 `ui/v2.10-checkpoint`，HEAD `746be1f44d1082d3beb9cb7ecea0c228e04749da`（审查开始时工作区干净；仅新增本目录文档，未改源码/配置/既有文档）。`v1.6.11` 为 annotated tag，peeled 后指向同一 HEAD。
- **目标平台**：HarmonyOS 7，API 26.0.0（`targetSdkVersion=26.0.0`）。
- **方法**：全量源码静态阅读（entry 47 个 ETS / 12,465 行；vendor `ui_video` + `ui_base` 36 个 ETS / 约 2,800 行）、配置/资源/路由/脚本/测试/版本/历史核对；本机 `devecocli` 静态检查、clean build、单测/门禁实跑；关键 API 行为用 `devecocli docs search/read` 查 API 26 离线文档；必要时直接核对 SDK d.ts 与 dist HAP manifest。**未做**：真机/模拟器交互、抓包、帧率/内存/耗电采集、发布/签名/联网请求。所有运行期触发概率均标明为静态推断或待真机确认。
- **结论一句话**：**工程能 clean build，但当前不能作为“已验证可发布”的基线**——版本/发布事实不一致，播放器与 API 26 文档存在阻断级冲突，核心状态与缓存/离线存在多处确定竞态，测试门禁并不能验证应用真实代码，文档同时宣称四个世代的播放器实现。

## 1. 结果摘要

### 1.1 必须阻断发布（P0）

| ID | 发现 | 关键证据 |
| --- | --- | --- |
| R-01 | **发布身份失真**：同一 `1.6.11 (1000022)` 至少对应 6 个不同摘要的 HAP；当前 dist/已打 tag 的产物是 **debug 包**；新 clean build 的摘要又与 dist 不同；发布脚本默认仍可走 debug 签名/不改 build mode | `version.json` / `AppScope/app.json5`；历史提交 `b4693e3→38b4869→3054f46→d5d8671→a9c6a61→746be1f`；dist HAP `module.json`：`debug=true, buildMode=debug`；`scripts/release.ps1:12-19`、`scripts/release.sh:10-15`、`docs/distribution.md:41-43`；本机 clean build SHA=`3085576d…` vs dist `6384f824…` |
| R-02 | **启动水合窗口可能覆盖用户写入**：`Store.init`/`ParserConfig.init`/`DomainResolver.init` 异步未 await，页面先渲染；窗口内收藏/历史/切线路/代理先返回成功，随后被磁盘旧值整体覆盖或 `pref===null` 直接跳过持久化 | `entryability/EntryAbility.ets:72-86`、`service/Store.ets:23-60,75-80,129-148,231-246`、`DomainResolver.ets:31-44`、`ParserConfig.ets:95-112` |
| R-03 | **XComponent 起播入口与 API 26 文档冲突**：代码只在 `.onLoad` 取 surfaceId 并调 `firstPlay`，但构造函数没有 `libraryname`（`type='surface'`）；官方 API 参考明确：`onLoad` 仅当设置 `libraryname` 时触发，未设置时用 `onSurfaceCreated`。按当前源码+文档，起播不会发生。提交说明称“真机出画”与该矛盾需用当轮设备日志核对 | `ui_video/src/main/ets/view/PlayPlayer.ets:64-74`、`common/constants/PlayConstants.ets:30-31`；devecocli docs：`.../XComponent/ts-basic-components-xcomponent` 的 `onLoad`/`onSurfaceCreated` 说明 |

> R-03 说明：这是**官方文档与受控源码的静态冲突**，不是本机真机复现结果。若某台设备当前包确实能播放，可能来自另一个构建/运行时行为；在提交能证明 `firstPlay` 被调用（surfaceId、stateChange 日志）前，发布审查必须阻断。

### 1.2 高优先级缺陷（P1）

| ID | 领域 | 发现 | 关键证据 |
| --- | --- | --- | --- |
| R-04 | 播放器窗口 | **页面退出把全局沉浸基线降级**：EntryAbility 设全屏 true；PlayerPage/退全屏/组件退出路径又设 `layoutFullScreen(false)`、显示系统栏、`PORTRAIT`；120ms 定时器在销毁后调用 `getUIContext()` 且空 catch；横屏退全屏只改 UI 状态并设 `AUTO_ROTATION` | `EntryAbility.ets:99-156`、`PlayerPage.ets:61-89`、`UIVideo.ets:102-141,174-179`、`PlayProgress.ets:185-190`、`PlayControl.ets:90-106` |
| R-05 | 播放器生命周期 | **AVPlayer 所有权/异步生命周期不安全**：构造时异步 `createAVPlayer`，释放时不置空/不注销监听/不 await；`released` 回调再次 `release()`；无 `audioInterrupt`/前后台/焦点处理；`error` 只 Toast 不转状态；多处 `play/pause/seek...` 未 catch；`PLAYING` 调用 `setBright/watchStatus` 依赖异步 `ScreenUtil` 写入的 `GlobalContext`，可能未就绪；退出不恢复窗口亮度 | `VideoController.ets:40-52,57-167,258-273,322-337,530-572`、`ScreenUtil.ets:5-18`、`UIVideo.ets:143-158` |
| R-06 | 播放续播 | **续播基于格式化字符串+整数百分比**：`progressVal` 四舍五入到秒并 `floor` 成 0–100，宿主再乘总时长反推；2 小时视频每 1% 约 72s；seek 未等 `seekDone` 且同一 tick 可写回旧位置；每秒 `put+flush`；退出先通知详情再异步保存；看完仍存片尾位置，下次 99% 重开 | `VideoController.ets:392-398,281-317`、`PlayerPage.ets:61-70,107-134`、`Store.ets:343-357`、`DetailPage.ets:216-249` |
| R-07 | 播放器补丁/vendor | **“官方浮点 px 非法”归因不成立，且补丁漏掉外层 32vp 留白**：官方像素文档示例本身就是 `getUIContext().vp2px(220)+'px'`；补丁用全窗口宽高，外层只有 `calc(100%-32vp)`，360vp 宽 16:9 时算 360vp、父容器 328vp → 溢出/裁切；旧 `getVideoHeight/getComponentHeight` 仍用旧写法；**源码没有倍速 UI 入口**（`setSpeed`/`SPEED_ARRAY` 无调用），与 README/DESIGN 声明不符；vendor 依赖废弃 API（全局 vp2px/getContext/px2fp/showToast） | `PlayPlayer.ets:29-76`、`UIVideo.ets:146-153,220,224-230,546-553`、`VideoController.ets:35-36,190-207,567`、`PlayProgress.ets`/`PlayControl.ets` 全文；docs `.../ts-pixel-units`；源码全仓检索 `setSpeed` 无 UI 调用；`devecocli check arkts` 34 条 deprecated |
| R-08 | 图片/复用 | **NetImage 复用显示旧图**：PostRow 是 `@Reusable`，`aboutToReuse` 只更新 item；NetImage 的 `@Prop src` 变化不触发 `aboutToAppear`，无 `@Watch`/`aboutToReuse`，旧 PixelMap 留在 `@State pm`；同时 `cached()` 用 `url@width` 存、`touch(url)` 更新，LRU 失效；淘汰不 release 原生内存，内存告警时 `releaseAll()` 又可能释放仍在显示的 PixelMap | `PostCard.ets:174-196`、`NetImage.ets:26-44,65-127`、`ImageLoader.ets:73-103,338-415`；docs `@Reusable/aboutToReuse` |
| R-09 | UI/状态一致性 | **多项可见状态不随数据变化**：① `MineTab.factCell(count,label,mode)` 多参数 `@Builder` 按值传，收藏/历史/稍后的大数字不随 `@State` 刷新；② `Store.init` 载入缓存后不 bump/发 ready，`MineTab/SearchTab` 冷启动可能一直显示 0 条/空历史；③ “进入详情自动播放”开关全仓无消费者；④ Mine 的“线路正常”恒为真，不接 `SiteHealth`；⑤ 隐私页顶栏章节阈值用窗口 `globalPosition.y < 24`，手动滚动永远不达阈值 | `MineTab.ets:58-89,294-364`、`SearchTab.ets:24-46`、`Store.ets:23-59,108-114`、`SettingsPage.ets:267-273`、`DetailPage.ets:236-244`、`PrivacyPage.ets:148-165,323-334,374-380`；docs `@Builder 按引用/按值`、`Area.globalPosition` |
| R-10 | 离线 | **部分成功被标成完整**：`ImageLoader.saveTo` 自己 catch 后返回 false；`cacheJob` 只在 `map.length>0` 即 `done`，失败图不重试、不入 attempts；取消标记是永久数组，取消后立刻重入队会被直接丢弃；取消/清空/删除与运行中写入无事务；`detail.json`/tmp 目录可能残留半成品 | `OfflineService.ets:79-132,155-179,207-250,285-339,415-473`、`ImageLoader.ets:131-161` |
| R-11 | 网络/缓存 | **HTTP 预算路径丢条件头且超时不取消**：`fetchPageBudget` 不转发 `If-None-Match/If-Modified-Since`，`Promise.race` 不 destroy 底层请求/定时器；`maxRedirects:5` 让系统自动跟随，3xx 手工分支基本成死路，`Fetched.url` 仍是种子 URL，`SiteService.activeBase` 把种子当真实域名；`HttpResponse.header` 在 SDK d.ts 是 `Object`、官方文档又写 JSON 字符串，代码直接 `Record` 索引需真机定案；代理只在部分入口设置、关闭自定义代理时未设 `usingProxy` 仍走系统代理；POST 不设自定义代理 | `HttpClient.ets:56-128,130-170,173-217,246-290,344-351`、`SiteService.ets:137-150`、`ImageLoader.ets:284-325`、docs `js-apis-http` 的 `maxRedirects/usingProxy/HttpResponse.header` |
| R-12 | 会话真源 | **线路/域名多真源且可被旧请求回滚**：Store.baseUrl/customLine、AppStorage、SiteService.activeBase、DomainResolver.cache/preferences、页面 StorageProp 并存；`resetSession` 无 epoch/不取消在途请求，旧的慢成功响应可把 activeBase 改回旧域；`reportFailure(origin)` 忽略 origin 全局计数；Settings 的 autoDiscover 切 base 未 resetSession，customLine 优先级使“切换线路”可能不生效 | `SiteService.ets:68-182`、`DomainResolver.ets:100-120`、`Store.ets:62-80,311-317`、`SettingsPage.ets:121-155,976-1030`、`SettingsPage.ets:532-556` |
| R-13 | 解析/分页 | **解析配置与内容管线有确定缺陷**：ParserConfig 校验要求 routes.homeway 含 `breast…`，但默认规则写 `anxiety…`；任何合法远程 routes 若不写这个魔法 URL 会被整套重置为旧默认（远程规则当前 URL 为空，属潜在）；`attr()` 无属性边界，取 `src` 会命中 `data-src`、取 `alt` 会命中 `data-alt`；详情先截断 40,000 字符再抽图/段会永久丢后半内容；重复 `parseList`（SiteService 与 FeedService）；`FeedService.loadSearch` 硬编码 next 正则、忽略 `ParserConfig.search.next`，关键词被去空格/转小写；`hasMore` 用 `indexOf(nextPath)`，跨页无限重复 id 不去重，与 LazyForEach key 冲突 | `ParserConfig.ets:46-82,155-238`、`HtmlUtil.ets:12-33,49-58,86-121`、`SiteService.ets:267-367,403-460`、`FeedService.ets:36-49,51-151`、`FeedList.ets:184-203,279-283` |
| R-14 | 评论 | **评论交互丢数据/竞态**：DetailComments 先清空输入再调用异步发送；失败只 Toast，正文永久丢失；`loadComments` 无 generation/loading/error 三态，旧响应可覆盖新列表；失败判定用全局 `CommentService.lastError`；失败分支在 disposed 检查前可能向已退出页 Toast；`post` 只搜响应字符串 `"status":1`、不看 responseCode；评论 JSON 直接 `as CommentRaw[]`、children 递归无深度上限 | `DetailComments.ets:23-30,92-111`、`DetailPage.ets:136-166`、`CommentService.ets:17-63`、`HttpClient.ets:173-220` |
| R-15 | 测试/门禁 | **绿色门禁不验证生产逻辑**：`tests/parse.test.mjs` 在 Node 里另写一份解析器（甚至测已不再是应用逻辑的 `parseRoute`），不导入 ArkTS；`scripts/ci.sh` 只跑 3/5 测试、缺 devecocli 时跳过检查并成功退出；`package.json` 的 `npm run check` 实测退出码 1（`npm run lint:ui` FAIL：47 文件/168 错：R1=106、R2=38、R3=23、R5=1，而文档还写“41 files PASS”）；`devecocli check arkts` 0 error 但有 153 warning（111 未处理异常、34 deprecated、8 权限提示）；`devecocli check lint` 0 error/26 warning/4 suggestion 仅覆盖 19 文件 | `tests/parse.test.mjs:11-108`、`tests/release.test.mjs:51-65`、`tests/version_consistency.test.mjs:14-22`、`scripts/ci.sh`、`package.json:7-9`、`tools/lint_ui.mjs`、`docs/ui-lint.md:49-54` |
| R-16 | 文档真源 | **现行文档同时宣称多代实现**：README 仍列已不存在的 AVPlayer/AvSession/NativeVideo 文件并称详情内联 AVPlayer，同时又列 UIVideo；DESIGN §3.4/136/148-180/226-233 混放自绘手势、IjkVideo、AVPlayer 唯一实现、UIVideo、AVPlayerArkTSVideo；ROADMAP/CHANGELOG/docs/README/player-audit/next-steps/engineering/platform-and-player/ratio-adaptation/ui-lint/distribution 等存在“当前/最终”相互否定、幽灵文件、错误权限/兼容/体积/发布步骤；PlayerPage 注释仍写“两模块逐字节一致、不改组件” | 详细行号见 [REFACTOR-docs-and-quality.md](REFACTOR-docs-and-quality.md) §1 与第 13 条冲突表；`README.md:3-35,79-153,161-270`、`DESIGN.md:93-105,127-180,226-233`、`ROADMAP.md:7-24,61-97`、`CHANGELOG.md:3-13`、`docs/README.md:3-16,45-46`、`PlayerPage.ets:11-19` |

### 1.3 一般缺陷与债务（P2/P3 摘要）

| ID | 主题 | 事实与建议 |
| --- | --- | --- |
| R-17 | 休眠的 VideoDownloadService | `DOWNLOAD_ENABLED=false`（`SiteConfig.ets:10`），但 632 行仍编译并被 DetailPage 引用。潜在确定缺陷：`tsIndex()` 因文件名以 `.ts` 结尾，倒序数字循环立即停，所有分片索引都返回 0；`mergedPath` 二次合并把已存在的 `video.ts` 也收进 `parts` 后删除重建并自吞；解密失败/缺 key 会写回密文并仍返回成功路径；`finish` 复制前删除目标目录会把 `captureKey` 预写的 `key.bin` 一起删除；`error` 不是被识别的终态导致 2s 轮询常驻、每轮同步 persist；未 `release()` manager、无 off 监听、无任务恢复对账；无条件允许蜂窝网络。**建议先从主模块删除/移出**，需要该功能时重写（`VideoDownloadService.ets:154-193,195-235,257-295,317-350,361-385,432-465,501-557`）。 |
| R-18 | UI 布局/可见缺陷 | 设置行 `topLine` 实际画在底部、调用方却当上一行语义，导致分隔线错位；divider `width('100%')+左右 margin` 溢出被裁；Category/List/Detail 顶栏无条件 `backgroundBlurStyle`，只切底色不切模糊；Detail loading/error 分支没有拿到 100vp 级顶部避让（padding 写在正常内容 Scroll 内）；图集/正文用 `src`/索引作 key，重复 URL 冲突且 `indexOfImage` 只找首个；详情收藏取消会无声 `OfflineService.cancel/remove` 删除离线文件 | `SettingsPage.ets:255-273,286-308,660-758`、`ListPage.ets:364-370`、`CategoryPage.ets:104-109`、`DetailPage.ets:630-664,929,955-957,1005-1090,382-403`、`DetailBody.ets:69-123`、`DetailGalleryStrip.ets:55-77`、`DetailPage.ets:1102-1112` |
| R-19 | 可访问性/响应式 | 大量伪按钮（Text/Row/Stack+onClick）、开关不是 Toggle、30–44vp 可点区、选中/展开/勾选状态语义缺失；选择性 `maxFontScale(1.15/1.2)` + 固定 60/66 高在大字号会截断；`Index.screenW`、`FeedList.sidePad` 仅在 aboutToAppear 用默认显示宽度取一次，旋转/折叠/分屏/自由窗不更新；EntryAbility 下发的 `leftAvoid/rightAvoid` 全 UI 无消费者；除 FeedList 外长文页无最大阅读宽/侧边避让。应用声明 tablet，需按真实窗口而非 display 重做（`Index.ets:39-42,98-105`、`FeedList.ets:92-117,301`、`HomeTab.ets:20-33,84-95`、`LightChrome.ets:107-129`、`SearchTab.ets:234-239,313-329`、`SettingsPage.ets:29-51,714-747`、`DetailPage.ets:535-554,590-633`）。 |
| R-20 | 图片/缓存性能与资源 | 图片磁盘缓存只用 URL 的 FNV32 哈希、忽略宽度：同 URL 320/720 并发 miss 会同时 `TRUNC` 写同一 `.img`，不同 URL 哈希碰撞会共用/误删；磁盘目录无容量/条数淘汰、整文件同步读写（`readDisk/loadLocal/saveTo`）无 `finally` 关 fd；单次 NetImage 失败又重试一次，与 download 3 次合计最多 6 次；HttpCache 固定 `.tmp` 并发互踩、meta/body 分步改名、异常不关 fd、80MB 后同步 `clear()` 全部；`FileIo` 大文件与 `setInterval` 均落在 UI 线程；`Store` 每次变更都 `flush`、播放 1Hz flush；`MineTab`/`ListPage` 200 项普通 `ForEach` 一次建全部 NetImage，可换 LazyForEach（`ImageLoader.ets:73-103,131-161,284-325,418-476`、`HttpCache.ets:72-132`、`Store.ets:129-357`、`ListPage.ets:268-295`）。 |
| R-21 | 安全/隐私/披露 | 权限清单 INTERNET、GET_NETWORK_INFO、VIBRATE；VIBRATE 在 DetailPage 真实用于收藏/复制触感，但 PrivacyPage:51-52 只列前两项用途，gen_dist:118 称仅网络/状态；GET_NETWORK_INFO 在 entry 源码未找到 `getDefaultNet/hasDefaultNet/...` 等实际使用（HttpProxy 类型导入不算调用）；`Diag`/HttpClient/ImageLoader 用 console 输出完整 URL（搜索关键词/归档 id/图床 URL 可进入系统日志）；`UpdateService.safeUrl:51-67` 用简单前缀黑名单，`https://example.com@127.0.0.1/...` 可绕过、`172.2…` 误伤（当前更新 URL 为空）；自定义线路允许 http:// 且无 URL 解析/白名单；图片 AES key/IV 内嵌属客户端可得的站点协议密钥，不能当用户秘密或用于加密本地数据；备份已正确关闭 `allowToBackupRestore:false`；无自签 CA/关闭校验代码。 |
| R-22 | 其他契约/格式化 | `Fmt.shortDate/dayOnly` 对 ISO 字符串截取，忽略 `+00:00`/Z/时区，跨时区显示可能偏 8 小时；`duration` 对畸形 PT 返回 00:00、group/compact 未处理 NaN/负数；`CommentService`/Store JSON 仅语法 catch 无 schema 校验；`hiAppEvent` 的 `curSize` 是字节数但 Diag 文案写“N 条”（`Diag.ets:61-63`，hiAppEvent 文档），`crashNote` 读写与 init 异步竞态；`entry` 字符串/颜色/float 资源留有旧播放器/模板死项，约 46 个 entry ETS 含中文硬编码，vendored 多语言不代表应用国际化（`Theme.ets:202-269`、`SiteService.ets:480`、`Diag.ets:61-64`、`entry/src/main/resources/base/element/string.json:19-27`、`color.json:19-29`）。 |
| R-23 | 工具链/工程卫生 | 实际 dist manifest：`compileSdkVersion=26.0.1.120, apiReleaseType=Beta1, minAPIVersion=targetAPIVersion=260000026`；README 宣称 SDK 26.0.0.105/DevEco Release；`modelVersion` 6.1.0 可兼容但非最新，需记录真实训练/构建环境；`build-profile.example.json5` 只有 `signingConfigs: []`，没有 products/modules/SDK 版本等，无法从干净 checkout 复现；release 混淆在 entry/ui_video/ui_base 全部 `enable=false`；`externalNativeOptions.abiFilters:["arm64-v8a"]` 是模板惰性配置（HAP 无 .so、无 cpp 源）；`MrdsApp/screenshots` 63 个受控文件约 50.47 MiB，与 `.gitignore` “本地大二进制”矛盾；`tmp/update_dist_1611.py` 被 docs/distribution 指为发版步骤但在 ignored 目录；`gen_dist.mjs` 生成错误兼容/签名说明且不输出文档宣称的 release-notes.txt。 |

## 2. 实测基线与复现

| 检查 | 命令/对象 | 结果 |
| --- | --- | --- |
| Git 基线 | `git rev-parse HEAD`、`git status --short` | HEAD `746be1f44d1082d3beb9cb7ecea0c228e04749da`，初始工作区干净；tag `v1.6.11` peeled 到同一 HEAD |
| 测试 | `npm test` | 5 个 Node 脚本全部 PASS；其中 parse/comment/release 测试存在“复制实现/只校验元数据”问题，不能代表 ArkTS 运行行为 |
| UI 门禁 | `npm run lint:ui` / `npm run check` | `lint:ui` FAIL（退出码 1；47 文件 168 错：字号 106、字距 38、圆角 23、未引用资源 1）；`npm run check` 在第一步失败，退出码 1 |
| ArkTS 检查 | `devecocli check arkts`（CLI 1.3.14-alpha） | 退出码 0；**No errors found in 73 file(s)**；stderr 153 条 warning：111 条需异常处理、34 条 deprecated、8 条权限提示（INTERNET×7、VIBRATE×1；均已在 module.json5 声明） |
| DevEco Linter | `devecocli check lint --format json --output-path ...` | 退出码 0；Summary：**30 issues — 0 Errors / 26 Warnings / 4 Suggestions，Files checked: 19**；含 `avoid-overusing-custom-component` 16、高频日志 4、`any export` 2、reuseid 2、nested reusable 1、deep clone 1 等 |
| 干净构建 | `devecocli build clean` → `devecocli build` | 退出码均 0；BUILD SUCCESSFUL in **36s 085ms**，44 executed / 5 up-to-date；产出 signed/unsigned HAP；signed 2,156,614 bytes，sha256 `3085576de714c1507e3728aeadf179edd74d8128473d79d0e511cfa24e31eb6d` |
| 发布事实 | 读取 dist HAP `module.json`、`version.json`、tag、历史 | dist/version.json：`1.6.11 (1000022)`，sha `6384f824…`，2.06 MB；manifest `debug=true, buildMode=debug, compileSdkVersion=26.0.1.120, apiReleaseType=Beta1, min/target=260000026`；最新 clean build sha `3085576d…` 与 dist 不同 |
| 本机构建配置 | `MrdsApp/build-profile.json5`（被 `.gitignore` 排除，未跟踪） | targetSdkVersion `26.0.0`、compatibleSdkVersion `26.0.0`；signingConfigs 仅本机 default/debugKey 路径与加密口令；modules entry/ui_base/ui_video；strictMode caseSensitive/useNormalizedOHMUrl；abiFilters arm64-v8a |
| 文档查询 | `devecocli docs search/read ...` | 已核对：XComponent `onLoad/onSurfaceCreated`；`ts-pixel-units`（vp2px 废弃、官方示例 `+ 'px'` 合法）；`js-apis-http`（`maxRedirects`、`usingProxy` 默认系统代理、`HttpResponse.header` 文档口径）；`js-apis-data-preferences`（put 仅写缓存，XML 模式需 flush/GSKV 实时）；AVPlayer（audioInterrupt、release 状态、seekDone/currentTime 毫秒）；AVDownloadTaskState（字符串联合）；`@Reusable/aboutToReuse`、`@Builder` 参数、`Area.globalPosition`、`backgroundBlurStyle`、`display.getDefaultDisplaySync`、vibrator 权限、hiAppEvent `curSize` 等 |

> 日志路径（本机、被忽略）：`tmp/audit-2026-12-14/`（build / clean-build / arkts / lint.json / lint-ui.log）。`tmp/uivideo` 是审查期间发现的本机未跟踪解压基线；不属于受控交付。

## 3. 高优先级问题详解（便于直接排期）

### 3.1 R-01 发布身份：先止血再谈发布

- 同一 `1000022/1.6.11` 在 `b4693e3`（AVPlayer 示例，1.89MB，sha 17075f6a…）、`38b4869`（ijk，59.64MB，sha b79035bb…）、`3054f46`、`d5d8671`（UIVideo，d8d4bf19…）、`a9c6a61`（1228f439…）、`746be1f`（6384f824…）下不断重打并改摘要；`git show 746be1f -- version.json` 可直接看到同版本号换 sha/大小。`UpdateService` 仅 `info.versionCode > current` 时判新（`UpdateService.ets:101-103`），已装旧 1000022 的用户不会收到后续包。
- tag `v1.6.11` 实际指向 HEAD `746be1f`，而 `ROADMAP.md:9` 仍写 `b4693e3 + tag v1.6.11`；历史/标签/发布物需要一次性对账。
- dist 当前是 debug 产物（manifest 已核）；`scripts/release.ps1`/`release.sh` 默认不传 `--build-mode release`，不传签名时用默认 debug 签名仍继续 `gen_dist`；`entry/ui_video/ui_base` release 混淆均 `enable=false`；正式分发不应以 debugKey HAP 对普通用户。
- **行动**：为下一版分配新 versionCode/versionName；用正式 release 证书/构建模式生成不可变产物；发布清单统一记录 commit/buildMode/签名身份/SHA/大小；测试对当前 CI 构建产物计算 SHA，并禁止同 versionCode 不同摘要；`v1.6.11` 旧的重复发布记录保留追责/回滚映射，不再改 tag 指向。

### 3.2 R-03 播放器起播链路：先证伪/证实，再改一行

- `PlayPlayer.ets` 把唯一 `firstPlay` 调用放在 XComponent `.onLoad()`；`PlayPlayer` 未给 `libraryname`；`PlayConstants.PLAYER_TYPE='surface'`；`VideoController.firstPlay` 才设置 `videoList/url/iUrl/surfaceId` 并给 AVPlayer 赋值。
- API 26 文档：`onLoad` 仅当设置 `libraryname` 才触发；未设置时用 `onSurfaceCreated(surfaceId)`（controller 回调/属性事件）。若未触发，AVPlayer 可能已经构造但未拿到 url/surfaceId，控制器仅显示空黑界面；不能继续以“尺寸补丁已修黑屏”作为唯一解释。
- **行动**：改用 `onSurfaceCreated`（以及 `onSurfaceDestroyed`/`onSurfaceChanged`）；在真机上抓 `onLoad/onSurfaceCreated/firstPlay/stateChange/error` 日志并核对当前 commit 构建的包；补一个最小演示用例（硬编码 HTTPS HLS）排除业务数据因素。

### 3.3 R-04/R-05 窗口与 AVPlayer 生命周期：所有权交给宿主

- 窗口策略由 `EntryAbility` 定义并发布避让区；播放器退出必须回到**应用基线**（全屏 true、透明栏、窗口背景色），不是 `setWindowLayoutFullScreen(false)`；退全屏要明确回竖屏/等待完成（`AUTO_ROTATION` 在横握时可能仍横屏），离开页面再恢复方向策略；去掉 120ms 未取消定时器与组件内多处重复恢复。屏幕亮度若播放器改过要退出/后台恢复。
- AVPlayer 改为宿主拥有的 `PlaybackSession`：构造不自动创建、generation 取消异步、release 幂等并 off 监听、所有命令状态守卫 + catch；错误转 `Error` 并受控 `reset` 或重建，仅 Toast 不够；注册 `audioInterrupt`、处理来电/其他媒体/前后台；`GlobalContext` 单例改为显式依赖注入（窗口、屏幕尺寸从 `UIContext`/`windowRect` 用 vp，不用 `px2fp`）；`PLAYING` 的状态/屏幕常亮副作用不得因 setBright 抛错而半途中断。
- vendor 现状：`ui_video` 自报 1.0.2/author hms/license ISC，两目录有 ISC 文本但版权行是占位尖括号；`ui_base` 实际仅用 `Logger`；本地 lock 是 file 依赖、无上游 tarball/commit/hash；`tmp/uivideo` 解压对比显示 `ui_video` 68/69 文件与原基线一致，仅 `PlayPlayer.ets` 修改（`ui_base` 22/22、另 2 个生成 BuildProfile 与 lock 为受控差异）——因此“逐字节一致”不实；“官方来源/被维护”只是自述。`devecocli check arkts` 对 vendor 报 `vp2px/px2vp/getContext/px2fp/matchMediaSync/showToast` 多类 deprecated；`devecocli check lint` 报 UI 更新链高频 `Logger.warn`。**选择**：短期保留 vendor 但登记上游/哈希/patch diff/许可与设备矩阵并修所有权；或按 [REFACTOR-player.md](REFACTOR-player.md) 重写薄 Media Kit 播放层。

### 3.4 R-08 NetImage：主信息流可见缺陷

- 修复优先级高于继续改视觉：`@Prop @Watch('src')` + `aboutToReuse`/`aboutToRecycle` + generation；不要只靠 `aboutToAppear`。
- 缓存 key 统一（内存/inflight/LRU/磁盘元数据），单飞；明确 PixelMap 生命周期，不要在 trim 中只减账面不 release，也不要在 `releaseAll` 释放仍可见的实例；共享缓存按引用计数/租约或组件持有副本。
- 磁盘缓存加容量上限、唯一临时文件原子替换、异步 IO、`finally` 关闭；失败重试集中，避免 3×2 次。
- 验收：快速滚动/翻页/筛选中标题与封面一致；内存曲线回落；隐私模糊不会拿旧图。

### 3.5 R-06/R-09/R-14 状态与续播：从“页面手工同步”改为领域状态

- 续播改毫秒：用 `AVPlayer.currentTime` 或 `timeUpdate(time)`/`durationUpdate`，只在暂停/seekDone/退后台/退出/低频节流保存；`seekDone` 后再恢复回写；片尾阈值清理断点；退出先同步交接最新内存位置给详情，再异步落盘；不每秒 `flush`。
- Store：启动 await/ready 屏障；写完内存再发变更通知（初始化也通知一次）；所有写入串行队列；失败可重试；`@Builder factCell` 改 `@Component @Prop` 或单对象 Builder；线路状态/autoPlay 无实现就删除并改文案。
- 评论：提交状态机、失败保留草稿、可重试；加载返回本次 Result + generation；错误/空/加载三态分开；提交校验 HTTP 状态码与解析 JSON；评论 children 递归/字段做校验。

### 3.6 R-11/R-12/R-13 数据层：先建契约再换实现

- 一个 `SiteSession` 真源 + epoch 取消/提交守卫；`reportFailure(origin)` 参数化；切线路/自动发现/健康检查/自定义清理走同一提交并 notify；`Store.setCustomLine` 等不再绕开会话。
- Http：预算路径保留条件头并实现真正可取消的绝对 deadline；重定向采用系统自动或自管二选一，不把种子当最终 origin；用页面 canonical/最终 URL 证据确定 `base`；`header` 兼容字符串/对象两种 Runtime 形态并单测；统一代理选项（或明确继承系统代理并在 UI 说明），POST/下载也纳入；限制 URL 协议/域名/体积。
- 解析：删重复 parseList，单一 `ContentParser`；修 `ParserConfig.normalizeRoutes`（不要用魔法 URL 覆盖远程 routes）；规则校验 schema/版本/域名/正则复杂度；`attr` 加边界与解码、`abs` 标准解析；详情不要无边界截 40K；用解析出的 next 游标驱动分页、全量去重；FeedList 合并去重；搜索词保留语义；非 https 媒体/重定向落地拒绝或验证。为每条补 fixtures/单测（见质量文档）。

## 4. 做得正确/已验证通过（避免只列问题）

- `devecocli build clean && build` 真实全量编译/打包通过；ArkTS 类型检查 0 error；根依赖/entry lock 无 ijkplayer 残留，当前 HAP 2.06MB（相比 59.6MB 是实际改善）；vendor 源码确为 AVPlayer 内核，非假引用。
- 权限清单/备份策略基本合理：声明 INTERNET/GET_NETWORK_INFO/VIBRATE，备份 `allowToBackupRestore:false`，无 WebView、无自签 CA/忽略 TLS 代码、无定位/相机/麦克风等多余权限；强制深色是产品选择。
- 路由结构与清单：`main_pages` 仅 Index，7 个 routerMap 入口文件与 Builder 均存在；`module.json5` EntryAbility exported=true 用于 HOME，备份扩展 exported=false；`strictMode.useNormalizedOHMUrl:true` 与 HAR `byteCodeHar:true` 匹配。
- 部分近期实现方向正确：FeedList 已有请求 `seq` 令牌；CommentRow/FeedRowsSource 已用 `@Reusable`/LazyForEach + `onDataAdd`；NetImage 有 inflight 去重雏形、真实比例提示、内存双预算（实现需修）；备份关、隐私页有基本说明；离线/缓存/HTTP 已识别超时/304/回退等需求（实现需按本文修）。
- `docs/README.md:45-46` 正确声明 `review*/audit` 是历史快照；问题在于其他“现行”文档没遵守这条边界，而非历史文档不存在价值。

## 5. 独立重构文档（本目录）

| 文档 | 解决的根问题 | 主要章节 |
| --- | --- | --- |
| [REFACTOR-player.md](REFACTOR-player.md) | 播放器宿主/vendor 所有权、窗口与启动入口、续播和供应链 | §1.0 onSurfaceCreated、§1.1-1.5、目标 PlaybackSession/WindowModeController、功能矩阵、vendor 选项 A/B、迁移验收 |
| [REFACTOR-architecture.md](REFACTOR-architecture.md) | 启动/站点会话/HTTP/缓存/Store/解析/离线/死下载代码的边界 | AppBootstrap、SiteSession、Transport/PageGateway、PersistQueue、ContentParser、OfflineRepository、VideoDownload 处置、S1-S6 |
| [REFACTOR-ui-shell.md](REFACTOR-ui-shell.md) | 大页面、NetImage 复用、列表身份、评论/设置/可访问/响应式/材质 | NetImage 生命周期、Detail/Settings 拆分、媒体/行动/评论边界、列表去重、ActionButton/ToggleRow/字号/WindowInsets、UI-01~07 |
| [REFACTOR-docs-and-quality.md](REFACTOR-docs-and-quality.md) | 文档单一真源、测试执行生产逻辑、CI/版本/发布门禁 | 13 条文档冲突、目标文档树、分层测试矩阵、版本不可变/发布脚本、D0-D4 迁移、本机复现记录 |

## 6. 建议执行顺序（发布阻断 → 稳定 → 体验 → 治理）

1. **今天：冻结发布 + 恢复单一事实**：给下一包分配新 versionCode，停用 debug/dist 发布；对 R-03 用设备日志做出裁决并改用 onSurfaceCreated/重试；修 R-02 启动水合与 R-04 窗口恢复（影响全应用）。
2. **本周：播放器/图片/数据止血**：PlaybackSession 或先加 generation/release/audioInterrupt/catch；续播毫秒化+节流；NetImage 复用/LRU；Offline 部分成功/取消；Store 单写队列 + init ready；评论草稿/错误态。
3. **随后：契约化重构**：SiteSession/Transport/Cache/ContentParser；拆分 DetailPage/SettingsPage；修解析/分页/筛选；UI 可访问基元 + 响应式 + 条件模糊。
4. **最后：治理与回归**：重写 README/DESIGN/docs 索引/发布流程/版本脚本；把测试换成真实生产逻辑/ArkTS 单测+设备 smoke；清 lint:ui 债务或按设计建立合法 allowlist；vendor 台账与是否替换的 ADR。

## 7. 验收总门（建议写进发布前 Checklist）

- [ ] 版本：新 versionCode；产物 commit/buildMode/签名/SHA 与发布页/下载页/version.json 一致；同号异包被自动拒绝；正式渠道无 debug 包。
- [ ] 构建：clean build 通过；`devecocli check arkts` 0 error 且新增 warning=0；`devecocli check lint` error=0；`npm run check` 实际退出 0（或重新定义的唯一质量入口通过）；真实设备 smoke 记录归档。
- [ ] 播放：竖/横/手势返回/旋转/后台/来电中断/弱网错误/重入/退出后全应用沉浸不丢失；`onSurfaceCreated` 日志可证 firstPlay；断点毫秒精度、完播重播语义、节流落盘有测试。
- [ ] 主流程：冷启动无年龄门闪烁、收藏/历史/搜索不丢、线路切换/自定义/自动发现生效且不被旧请求回滚、离线取消/重入/部分失败状态正确、NetImage 复用不串图、评论失败保留草稿。
- [ ] 可访问/多设备：系统字号放大可读、重点控件 48vp 热区与角色/状态可朗读、平板/分屏/横竖屏不溢出、不透出系统栏冲突。
- [ ] 文档：README/DESIGN/CHANGELOG/ROADMAP/docs 索引只描述当前版本；不存在“以文末为准”的多代混写；架构/播放器/测试/发布说明能从当前 commit 复现。

## 8. 局限与未验证清单

- 本审查是 2026-12-14 的静态 snapshots；没有真机/模拟器，因此不声称已复现崩溃、黑屏、错图、丢数据、卡顿；这些为代码控制流、官方 API 文档和构建产物证实的风险或确定逻辑缺陷，触发条件/频率需按验收用例验证。
- 未对外部站点做实时抓包/内容验证；站点 HTML fixtures 为旧快照（已有 2026-11 附近规则差异），生产内容的真实分页/评论 JSON/3xx/TLS 行为需在线或仿真测试；未审计成人内容本身的合规/版权，只审计工程实现。
- 未做发布、签名、联网更新、HAP 安装升级测试；未测复制粘贴系统权限提示、真实网络代理/TLS/明文策略、折叠屏/分屏/自由窗、HDR/硬解/加密 HLS/live、后台播放/音频焦点、无障碍朗读。
- 本轮仅新增审查/重构文档，不修改源码与配置；子审查的每条详细证据已在对应报告与四份重构文档中归并；任何与后续变更冲突的结论以新 commit 的复测为准。
