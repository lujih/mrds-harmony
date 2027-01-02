# Changelog

> 从 1.7.0 起按版本记录净变化。仓库自 1.7.0 起全量开源（GPL-3.0），此前内部迭代历史不再随公开源码树分发。

## [Unreleased] - 2027-01-02（平板宽屏 / 手机端打磨 / 详情头图重设计 · PR #7 评审返工）

- **平板宽屏**：窗口 ≥1080vp 主导航切换为左侧 96vp 纵向页签栏；首页横向头条卡（6/11 封面 + 5/11 文字，340 高）、行卡 84 缩略图/17 标题、频道 4 列、搜索推荐双列、我的双栏、短视频 600vp 居中舞台、阅读/设置类页面 800vp 行宽；新增平板字号令牌（`fsMastheadWide/fsHeroWide/fsStatWide/mastheadTrackWide/heroLineWide`）；修复 AmbientGlow 横屏色阶断线。设计说明见 [docs/TABLET-UIUX.md](docs/TABLET-UIUX.md)。
- **手机端打磨**：短视频画面文字投影加强为 90% 黑；新增 `Light.videoTextScrim`（黑 70%）用于短视频加载/缓冲提示与播放器重播标签/加载提示；隐私合规章节胶囊选中态不再叠 `COMPONENT_THICK` 模糊；设置页「后台隐私保护」副标精简为单行。记录见 [docs/PHONE-UIUX-2026-12-29.md](docs/PHONE-UIUX-2026-12-29.md)。
- **详情页头图重设计**：滚动区顶部恒留顶栏高度，封面改为顶栏之下的 4:3 圆角版画（左右 20vp 页边距、1vp `C.line` 描边），标题（`fsDisplay` 24/800、`T.displayLine` 32、最多 3 行）与元信息（13sp `C.muted`）落到图下地面色；删除全幅 400 高压图 Hero 与渐变遮罩层。
- **PR #7 评审返工**：
  - **P1 跨断点状态丢失**：`Index.ets` 改为按系统能力恒定的两条分支（API 23+ / API 20–22），每支内部是**单一 `HdsTabs` 实例**，跨 1080vp 断点只切 `vertical / barPosition / barWidth / barHeight / barBackgroundColor / barFloatingStyle`，不再用 if/else 销毁重建 `TabContent` 子树，五个页签的滚动位置、搜索词/结果、短视频索引得以保留；API 20–22 仍不调用 API 23 的 `barFloatingStyle`。
  - **P2 断点口径统一**：`Index` 根列按窗口宽度发布 `AppStorage.wideLayout / windowWidthVp`；浏览类页面改用 `Layout.browseWidth / browseSidePad / heroHeightFor(width, wideMode)`（窗口级 wideMode + 实际内容区宽度仅用于居中），修复 1080–1175vp 窗口「有侧栏但页面仍是 medium」的混合态。
  - **P2 首帧布局**：`FeedList` 首帧用 `windowWidthVp`（宽屏扣 96vp 侧栏）播种内容宽与 wide；`ShortVideoCard` 首帧按窗口口径并把舞台封顶到 600vp，不再用整屏宽建 surface。
  - **P2 LazyForEach 复用节点**：`PostRow` 不再经条目传 `@Prop wide`，改为直接 `@StorageProp('wideLayout')`（避免 `aboutToReuse` 只回填 item 时宽屏样式不更新）。
  - **P3**：侧栏模式下 `FeedList/SearchTab/CategoryTab/MineTab/ShortVideoTab` 的底部净空改用 `Layout.railBottomClearance`（24vp）；详情页加载/错误态 padding 也使用 `readSidePad` 与正文对齐。
  - **Standards**：新增 `Light.videoTextShadowColor / glowFadeClear / glowFadeOpaque` 与 `T.rowTitleLine / T.displayLine` 令牌，移除 `LightChrome`/`ShortVideoCard` 新增裸色值，契约测试改为断言令牌；同步 `DESIGN.md`、`docs/SHORT-VIDEO-FLOW.md`、`README.md`、`docs/TABLET-UIUX.md` 口径（修正 compact 列数说明、详情头图说明与契约计数）。

## [1.9.4] - 2027-01-02（恢复网络信息权限，修复视频离线下载中断）

- **修复离线视频下载中断**：v1.9.3 移除 `GET_NETWORK_INFO` 后，系统 `AVDownloaderManager` 无法识别网络类型（真机日志 `network type: 0, allow wifi: 1, allow mobile data: 0`），默认「仅 Wi-Fi」策略下直接 `Start failed: network not available`，详情页点「缓存到本机」立即显示「下载中断」。本版恢复 `ohos.permission.GET_NETWORK_INFO`；该权限仅用于系统下载器判断当前网络类型、避免消耗蜂窝流量，客户端仍不读取或上传网络状态。
- **修复离线缓存完成落盘失败**：`VideoDownloadService.existsAsync()` 误把 `fs.access()` 的成功解析当作“存在”（实际解析值为 `false` 表示不存在），导致下载完成后复制系统缓存时嵌套目录（如 `1/`）未创建，`fs.copyFile` 返回 13900002，界面显示「保存离线视频失败」。现返回 `fs.access()` 的真实布尔结果，并同步修复缺失任务检测、孤儿目录释放计数与目标替换前检查等依赖该判断的路径。
- **隐私政策与说明同步**：隐私政策版本升至 `2027-01-02.1`（更新日期 2027-01-02），明确披露 `GET_NETWORK_INFO` 仅供系统下载器识别网络类型；按既有政策版本机制，升级后首次启动会重新征求同意。README、RELEASE 权限说明同步恢复为四项，权限契约测试改为断言该权限存在及隐私政策披露。
- **v1.9.4 发布事实**：versionCode 1000041 / versionName 1.9.4；`npm run check` 全 PASS、`devecocli check arkts` 0 error（72 文件）；release 模式构建成功（manifest `debug=false, buildMode=release, apiReleaseType=Release`，四项权限含 `GET_NETWORK_INFO`）；GitHub Release 唯一资产 `Mrds-HarmonyOS-1.9.4.hap`，1,346,619 bytes，SHA-256 `afa4fb28fe8239bf9be81ed4dbe7ee902b7daeb90ce7fc774cf911e0bbed6b02`。Mate 60 Pro 覆盖安装并接受新版隐私政策后，详情页「缓存到本机」下载 123.7 MB 视频完成并显示「已离线缓存 · 123.7 MB」，日志 `completed 209123 bytes=129709615`、`key cached bytes=16`。

## [1.9.3] - 2027-01-02（在线播放韧性、启动隐私加固与图标焕新）

- **在线视频播放韧性修复**：前台恢复（onForeground）时主动自愈 `windowVisible` 与隐私遮罩状态，避免部分设备未补发窗口 SHOWN/RESUMED 时短视频停留在不可播放态；在线播放失败（常见为 m3u8 时效签名过期）时重新从详情页解析最新视频地址并以新地址重试一次——短视频卡片与全屏播放器（PlayerPage）均覆盖，详情页传递帖子 URL 与视频序号，避免停留在只会重试旧地址的错误态。
- **首启隐私授权与启动生命周期加固**：新增独立 `ConsentStore`（独立 `mrds_consent` 持久化、串行写队列、flush 失败回滚并失效缓存）与隐私门/启动状态机（`PrivacyPolicy`、`PrivacyGate`、`AppRuntime`、`StartupError`）；授权与年龄确认均在写盘成功后才推进状态，年龄确认失败给出重试提示并防重入；移除页面级旧隐私写盘路径，Store 数字兼容值改用 `legacyPrivacyAcceptedVersion`，不再与字符串政策版本冲突。窗口会话通过固定 `sessionId` 的 guard 注入线路、HTTP、图片、下载、离线与更新检查服务，窗口销毁或重建后旧异步流程不再加载页面、写就绪状态或提交结果；后台/前台切换与最近任务遮罩保持原有隐私行为。
- **授权失效后的缓存与并发隔离**：`ImageLoader` 增加会话 guard 与窗口代次 `sessionEpoch`，读盘后、联网前及下载/解密后复核授权，旧窗口请求不会被新窗口复用或重试；`VideoDownloadService` 重启恢复改为独立快照，所有异步目录/密钥检查通过后才一次性提交管理器、任务与仅 Wi-Fi 设置，旧窗口恢复不再删除或覆盖新任务；`UpdateService` 的 RCP→HTTP 回退、线路探测与列表解析均在请求关键节点复核授权；`RouteConfig` 冷启动先读本地快照并在授权后再远程刷新。
- **权限与系统能力精简**：清单移除 `GET_NETWORK_INFO`，仅保留 `INTERNET`、`VIBRATE`、`PRIVACY_WINDOW` 三项，README 与发布文档同步更新。
- **应用图标焕新（Issue #10）**：`tools/gen_appicon.py` 改用 Pillow 自绘贝塞尔曲线，生成原创朱砂橙折带 M、暖白播放键与石墨底的 1024×1024 双图层（背景 RGB、前景 RGBA）及 256×256 `startIcon`；关于页身份面板与「我的」个人卡片统一复用新图标，不再在页面内绘制文字占位标识。
- **行为测试与门禁**：新增隐私同意、启动编排、窗口生命周期、授权守卫/缓存代次、下载恢复隔离、更新检查回退、内存策略等 Node 行为测试，并扩充 entry-lifecycle、source/remediation contracts 与 release guards；合并后 `npm run check` 全 PASS，`devecocli check arkts` 0 error（72 文件）。
- **v1.9.3 发布事实**：versionCode 1000040 / versionName 1.9.3；`npm run check` 全 PASS、`devecocli check arkts` 0 error（72 文件）；release 模式构建成功（manifest `debug=false, buildMode=release, apiReleaseType=Release`），由维护者调试证书签名；GitHub Release 唯一资产 `Mrds-HarmonyOS-1.9.3.hap`，1,346,770 bytes，SHA-256 `223600f112a93536ca17b92d11e1f1d146d6e79f307ceadeccaa7966c6acdb7d`。

## [1.9.2] - 2026-12-31（隐私安全加固、离线下载与自定义线路修复）

- **测试门禁与兼容基线**：修复源码契约断言短路与 `false` 结果被忽略；测试读取已提交的 `build-profile.example.json5`，统一 `targetSdkVersion 26.0.0` / `compatibleSdkVersion 6.0.0(20)`。
- **隐私同意与数据流披露**：新增独立 `privacyAcceptedVersion` 与离线隐私同意门；同意前只加载本地隐私页，不初始化规则、线路、下载或站点网络；隐私页明确披露搜索词/评论发送给内容站点、运营者联系渠道与撤回/删除边界；HTTP、图片日志去除完整路径/URL/缓存键。
- **事务持久化与异常恢复**：Store 收藏、稍后再看、历史、搜索改为串行事务（写入成功后才提交内存与版本号，失败回滚快照并抛错）；隐私/引导/封面模糊/自动播放/baseUrl/代理偏好也统一为持久化成功后再更新 AppStorage，代理失败恢复旧首选项；反序列化逐条校验过滤损坏记录；新增原子线路提交、批量清收藏；设置页 async 状态全部 try/finally；备用线路行键包含全部展示字段。
- **下载策略、V2 模型与可见性**：`allowsCellularAccess` 先应用成功再持久化/发布，失败恢复旧策略并暂停任务；`VideoDownload` 改为 `@ObservedV2/@Trace`，新增 `@Trace keyReady` 缓存离线密钥就绪态，UI 不再在渲染属性中同步 stat 磁盘，新增 `@ComponentV2 + @Param` 的 `DownloadProgressView` 直接观察进度/状态，完成目录复制/大小统计/清理改用异步文件接口并异步 rename；任务索引/设置/密钥的启动读取与运行时写入全部改为异步/串行队列；下载启动恢复、每秒轮询、孤儿目录清理、缺失核验及离线播放前 m3u8/密钥定位改为异步目录接口并增加 pollBusy 防重入；窗口隐藏/前台状态独立于隐私遮罩，短视频仅在 `appForeground && windowVisible` 时播放；PlayerPage 销毁阶段只做清理，不再修改面板/临时倍速状态。
- **行为测试补齐**：新增 `tests/store-transactions.test.mjs`，转译实际 `Store.ets` 并仅 mock Preferences/AppStorage，覆盖 14 项行为：写盘 put/flush 失败时快照、内存与 `storeRev` 回滚，失败后写队列继续，并发写入串行，批量删除单次 flush，历史 200/搜索 12 上限与去重，线路 `baseUrl+customBase`、代理三键原子提交，偏好先持久化后发布，以及损坏/缺失字段记录的过滤与默认值回填。
- **生命周期行为测试**：新增 `tests/entry-lifecycle.test.mjs`，转译实际 `EntryAbility.ets` 并 mock WindowStage/Window，覆盖 9 项行为：初始 `appForeground/windowVisible` 与页面加载、PAUSED 全屏隐藏并开启遮罩、PAUSED 悬浮/分屏保持可见不遮罩、HIDDEN/SHOWN/RESUMED 开合、关闭隐私保护跳过遮罩、快速 PAUSED→SHOWN 仅应用最终隐私模式意图、前后台切换仅在业务已启动后刷新线路、窗口销毁复位与幂等注销、内存压力分级回收。
- **窗口 Stage 生命周期加固**：`EntryAbility` 保存 `windowStageLifecycleEvent` 与 `avoidAreaChange` 回调引用并用同一引用解绑；新增 API 12+ `onWindowStageWillDestroy` 先失效会话（`stageGeneration` 递增、清空引用、隐私模式代次作废），`onWindowStageDestroy` 仅作幂等兜底；`bootstrap` 接收代次并在每个 await / loadContent 回调前校验 `isStageAlive`，销毁或换 Stage 后旧流程不再写 `storeReady`、不再加载页面；启动日志去掉 `base=` 线路地址。`tests/entry-lifecycle.test.mjs` 扩充到 13 项；Mate 60 Pro 覆盖安装后首次内容加载、HOME 切后台/回前台的遮罩与隐私模式日志均正常。
- **真机专项（Mate 60 Pro）**：实测短视频播放中按 HOME：`window paused status=1 mask=true` → 隐私遮罩开启 → `privacy window mode=true` → 约 70ms 后 `state=paused`；拉回前台后 `onForeground` → 遮罩解除 → `privacy window mode=false` → `state=playing`。下载完成 123.7 MB，详情页进度 `41% → 90%` 实时刷新，离线页 V2 组件显示 `已离线缓存 · 123.7 MB`；离线播放走本地回环 `[LMS] segments=66 local=66 key=16`、`prepared`、`state=playing`；仅 Wi-Fi 开关 `[VDL] wifiOnly=false/true` 生效且无持久化失败。Wi-Fi↔蜂窝实网切换、离线页运行态实时刷新与 Profiler 三项受环境限制未覆盖，已记入 `docs/TESTING.md` 4.1/5。
- **下载策略行为测试**：新增 `tests/download-policy.test.mjs`，转译实际 `VideoDownloadService.ets` 并 mock 系统下载管理器与文件接口，6 项通过：默认仅 Wi-Fi、关闭时先 `allowsCellularAccess(true)` 后提交并异步写 `settings.json`、重新开启提交 `wifiOnly=true`、开启失败回滚旧策略并 `pauseAll` 暂停任务、回滚也抛错仍保留旧值、无管理器/设置写盘失败时行为稳定。
- **修复 V2 任务索引序列化回归**：转译测试无法覆盖 ArkUI 运行时对 V2 可观察实例的代理包装，真机 `tasks.json` 中发现只写入 `__ob_status/__ob_progress/__ob_size/__ob_error/__ob_keyReady` 等内部键，导致重启后完成态丢失、被当作排队任务重新下载并最终失败。`persist()` 改用 `serializeTasks()` 输出 `MrdsDownloadPersistRow` 纯数据快照（18 个公开字段）；`load()` 对缺少合法 `status` 的旧记录按持久目录自愈为 `completed` 交给 `recover()` 复核，无目录记录回到 `queued`。`download-policy` 测试扩充到 9 项；真机覆盖安装修复包后任务索引自动重写为纯字段（completed/1/129709893/keyReady=true），详情页恢复“已离线缓存 · 123.7 MB”。
- **图片磁盘缓存维护**：`ImageLoader.writeDisk` 不再每次写入后全目录 `listFile + stat` 扫描。新增 `diskBytes` 估算（`init` 时异步校准一次，写入成功仅累加），仅超过 128MB 高水位才调度后台清理并降到 112MB 低水位；清理单飞执行，期间到达的写入合并为结束后一次复查并保护最新写入路径；写盘失败不改估算。新增 `tests/image-cache-maintenance.test.mjs`（6 项行为测试）验证小写入零额外扫描、低水位淘汰、单飞合并与失败路径；真机覆盖安装后首页图片解码正常、无崩溃。
- **自定义线路优先修复**：同步线路清单只刷新官方候选池，不再清除自定义线路或覆盖 baseUrl；点自定义行不再撤销配置，切到其他线路需确认；保存时规范化域名，自定义请求成功时固定当前线路为自定义 origin，不被 canonical、历史缓存或旧值 path 改写。

## [1.9.1] - 2026-12-29（线路控制面、候选池与体验修复）

- **发布页迁移修复**：内置 `homeway` 更新为 `army.rdsfxgry.cc/ybml.html`，国内兜底入口更新为 `mrds116.com`；发布页解析与真实内容域探测通过真机验证。
- **页面规则与线路配置职责拆分**：线路种子与校验（`RoutesRules`、`isValidRoutes`、HTTPS/内网地址检查）完整迁入 `RouteConfig`，内置兜底不再复用 `DEFAULT_PARSER_RULES.routes`；`ParserConfig` 与 `parser.json` 升至 v8（2026-12-29），只保留列表/详情/搜索 DOM 选择器并移除 `routes` 字段，旧 v7 缓存因版本保护自动淘汰。设置页改名为「页面解析规则」并标明「列表 / 详情 / 搜索 · 随应用版本更新」，关于页改为「页面规则」，彻底区分远程线路配置版本与页面解析版本。
- **控制面与人工种子分离**：新增 `route-seeds.json` 只保存人工确认的发布页地址；Actions 只读种子，不再修改人维护的配置。发布页失效时只需在 GitHub 网页替换种子，不发 App 版本；任务不自动猜全新发布页。
- **可控自动发现与候选池**：`monitor_routes.mjs` 每 10 分钟由 `Route Control Snapshot` 工作流运行，处理 CloudFront PoW/跳板、解析国内/海外入口、跟随入口页并发验证所有真实内容域候选；无变化不递增序号，变化才生成 schema 2 候选池。全部失败不覆盖旧快照，同入口临时为空保留旧目标、入口变化不继承旧目标。
- **独立数据分支与签名快照**：`sign_route_snapshot.mjs` 使用 ECDSA P-256 对 schema 2 候选池签名，工作流只把 `routes.json` 发布到 `route-data` 分支，不污染 `main`。客户端从 GitHub Raw + 三个 jsDelivr 镜像读取，校验签名/序号/刷新周期/角色/HTTPS 公网地址/去重，失败保留最后可用快照。
- **客户端本地优选**：`DomainResolver` 正常只消费签名候选池，对每个角色并发探测 `targets + entry`，按真实设备 RTT 排序并保留完整候选；当前线路失败自动从候选池重选。只有候选池全部不可用时才用内置 `HOME_WAY` 应急解析，成功也不覆盖远程快照。
- **同步链路与 UI**：设置页「同步」强制刷新快照并重新本地探测，仅本次探测成功才切换；当前线路使用 `@State currentBase` 重绘，缓存副文案显示 `线路清单 #序号 · 来源简称 · 可用候选 N 条`；前台恢复按快照周期刷新，快照序号变化时后台重新优选。详见 [docs/ROUTE-CONFIG.md](docs/ROUTE-CONFIG.md)。
- **短视频体验**：优化加载/超时/线路不可用错误态与中文重试提示；横屏舞台按操作栏与标题区实测避让，暂停/缓冲提示跟随片源中心；补充手势提示、48vp 详情热区与对应契约测试。
- **图片磁盘缓存异步化**：离线图片与磁盘缓存改用异步 open/read/write/stat/unlink/rename；补齐短读、短写循环与异步磁盘限额淘汰，避免图片缓存 I/O 阻塞主线程。
- **v1.9.1 发布事实**：versionCode 1000038 / versionName 1.9.1；`npm run check` 全 PASS、`devecocli check arkts` 0 error（64 文件）、release 模式构建成功并通过 `hap-sign-tool verify-app`；Mate 60 Pro 安装 release HAP 验证正式签名快照拉取、候选池/应急回退与首页加载。GitHub Release 唯一资产 `Mrds-HarmonyOS-1.9.1.hap`，1,289,246 bytes，SHA-256 `71db0686a17ad55ea8c44728d8ecf48404c2c50ebe1d7f2efb6c8a3f33587451`。

## [1.9.0] - 2026-12-28（UI/UX 审查修复与短视频流）

- **UI/UX 可读性与无障碍（P0–P2）**：移除小字缩放封顶并迁移字号令牌，关键触控热区统一到 ≥48vp；提升辅助文字与输入边框对比度，补全屏幕朗读语义；搜索改为推荐搜索与编辑精选词、频道改为固定目录；离线与诊断等破坏性操作增加二次确认；播放器首次进入增加手势引导与 48vp 快退/快进 10 秒按钮，接入系统减弱动效；宽屏与大字号布局优化。详见 [docs/UIUX-FIXES-2026-12-28.md](docs/UIUX-FIXES-2026-12-28.md)。
- **短视频流**：底栏中间新增「视频」页签，竖向全屏短视频流；Swiper + LazyForEach 索引驱动，仅当前项播放、邻近卡片静默预加载并循环；支持单击暂停/继续、双击收藏、右侧收藏/评论/复制链接/查看详情，以及约 70% 高度的半屏评论弹层。详见 [docs/SHORT-VIDEO-FLOW.md](docs/SHORT-VIDEO-FLOW.md)。
- **v1.9.0 发布事实**：versionCode 1000037 / versionName 1.9.0；`devecocli check arkts` 0 error（63 文件）、`npm run check` 全 PASS；release 模式构建成功并通过 `hap-sign-tool verify-app`，Mate 60 Pro 安装 release HAP 启动正常（`debug=false`，versionName=1.9.0 / versionCode=1000037）；GitHub Release 唯一资产 `Mrds-HarmonyOS-1.9.0.hap`，1,264,982 bytes，SHA-256 `f0ae08661f958176ef50b8b4e0121408989dc89cbbb09950db0c721716db1bc8`。

## [1.8.11] - 2026-12-27（后台隐私保护与体验修正）

- **修复最近任务仍显示页面内容**：v1.8.9 仅在 `HIDDEN` 回调里修改 `AppStorage` 遮罩，实测 ArkUI 下一帧晚于系统最近任务快照；且直接上滑进入多任务时窗口只进入 `PAUSED`（尚未 `HIDDEN`），因此卡片仍露出页面。现改为在直接上滑进入多任务（`PAUSED`）或切后台（`HIDDEN`）时临时调用 `setWindowPrivacyMode(true)`，由系统在最近任务卡片上显示「隐私保护中」遮罩；回到前台 `SHOWN/RESUMED` 与 `onForeground` 立即关闭，前台截屏、录屏恢复正常。
- **分屏/自由窗口不误开启**：`PAUSED` 分支读取 `getWindowStatus()`，窗口为 `FLOATING` 或 `SPLIT_SCREEN` 时跳过遮罩，只有全屏/最大化进入多任务才开启；`HIDDEN` 再兜底。新增串行队列与序号守卫，避免快速前后台切换时异步隐私模式调用乱序。
- **设置页总开关**：设置页新增「后台隐私保护」总开关（默认开启，持久化到 `mrds_store.privacyProtectEnabled`）；关闭后进入多任务、切后台都不再启用应用内遮罩或系统隐私模式，回到前台逻辑不受影响。
- **权限与说明**：新增 `ohos.permission.PRIVACY_WINDOW`（normal / system_grant），同步更新 README 与隐私合规页权限用途说明；保留 `PrivacyMask` 作为遮罩兜底。
- **设置页分类优化**：由 6 组收敛为 4 组：网络与线路、播放与隐私、离线与存储、数据与维护；HTTP 代理合入网络与线路，离线缓存操作合入离线与存储。
- **修复关于页按钮持久泛白**：`AboutPage.linkRow` 与 `techRow` 不再使用 `.stateStyles({ pressed })`，统一改为显式 `pressedRow` + `onTouch` 在 Move/Up/Cancel/onClick 清零。
- **统一我的页与列表页顺序**：列表页三段切换改为「收藏 → 稍后再看 → 历史」，与我的页事实行、分组行一致；标签由「稍后」统一为「稍后再看」。
- **移除解析规则假同步入口**：设置页不再展示必然失败的「更新解析规则 → 同步」，改为只读「解析规则 · 内置 v6 · 2026-12-25 · 随应用版本更新」；`parser.json` 保留为规则契约/测试夹具。
- **首页移除顶部分类胶囊**：删除 `HomeTab` 硬编码的 `CATEGORIES.slice(0, 4)` 频道胶囊，首页只保留全部信息流；分类统一由底部「频道」页签进入，首屏内容上移。
- **诊断信息升级**：`Diag` 新增 200 条事件环形缓冲、网络请求/挑战阶段耗时、播放失败真实埋点（修复此前永远为 0）、评论失败持久化、窗口加载与首内容可见双指标；设置页「诊断信息」改为独立诊断页，可查看最近事件、复制诊断摘要、清空本机诊断；新增 `diag` 路由，旧计数继续保留。
- **性能诊断 M0 首轮**：`Diag` 新增可持久化性能样本与分段摘要：Feed 首屏取数/解析、图片内存/磁盘/网络命中与下载/解密/解码耗时、在线/离线播放初始化/准备/首播/起播后缓冲；修复首内容只在首个进程记录的问题。Debug 初步基线见 [PERF-M0-BASELINE-2026-12-27.md](docs/PERF-M0-BASELINE-2026-12-27.md)，后续优化见 [PERF-OPTIMIZATION-PLAN-2026-12-27.md](docs/PERF-OPTIMIZATION-PLAN-2026-12-27.md)。
- **离线视频管理增强**：任务按「下载中→排队→暂停→失败→已完成」排序；已完成项提供「播放」「删除」入口并复用离线播放器；删除前二次确认；缺失密钥/文件不可用时给出明确提示；新增「全部/下载中/已完成/失败」筛选、批量暂停/继续/清理失败、清理残留孤儿目录、2GB/20 项存储占用条；保留既有大小、速度、失败原因。
- **批量缓存收藏可取消**：设置页「缓存全部收藏」显示 `已完成/总数` 进度，运行中再次点击可取消，结束提示加入/失败数量。
- **离线视频页 UI/UX 打磨**：重排为「存储概览卡 → 下载策略与批量操作卡 → 离线任务列表」三层；去掉重复的页面分组标题，计数/占用改为大号数据卡；批量操作改为等高胶囊按钮并区分不可用/警示态，筛选改为等宽分段胶囊，任务行改为独立玻璃卡（标题两行、动作按钮化），空态改为带方向标记的引导卡。
- **v1.8.11 发布事实**：versionCode 1000036 / versionName 1.8.11；`devecocli check arkts` 0 error（59 文件）、`npm run check` 全 PASS；release 模式构建成功并通过 `hap-sign-tool verify-app`，Mate 60 Pro 安装 release HAP 启动正常（`debug=false`，versionName=1.8.11 / versionCode=1000036）；GitHub Release 唯一资产 `Mrds-HarmonyOS-1.8.11.hap`，1,129,961 bytes，SHA-256 `64e32bb0aa84338e83e2463c4312bd42f864b9bb58b4708b67debb8414c31eea`。

## [1.8.9] - 2026-12-25（播放面板、隐私遮罩与线路更新）

- **播放设置面板改用系统半模态**：删除全屏自绘 `Stack` 与黑色遮罩，`PlayerSettingsSheet` 只保留内容，`PlayerPage` 用 `bindSheet` 承载。竖屏 `SheetType.BOTTOM + FIT_CONTENT` 按内容自适应高度；横屏窗口宽度 >600vp 时改用 `SheetType.SIDE` 右侧 300vp 单列，紧凑布局隐藏手势提示；`maskColor: Color.Transparent` 不压暗视频，点外部关闭并恢复播控，横竖屏调整倍速/画面比例时保留更多视频区域。
- **续播迷你条显隐转场**：`DetailPage.miniPlayerBar` 增加 `TransitionEffect.asymmetric`，出现 200ms `EaseOut` 自下 24vp 淡入，滚动收起/手动关闭 140ms `EaseIn` 下滑 18vp 淡出；保留原 `Stack` 非模态胶囊与点击穿透，不改变滚动净空和触发条件。
- **后台隐私遮罩**：`EntryAbility` 监听 API20+ 的 `windowStage.on('windowStageLifecycleEvent')`，仅窗口 `HIDDEN` 时打开 `PrivacyMask` 整屏遮罩、`SHOWN` 时关闭，避免最近任务快照泄露页面内容；不使用隐私窗口模式，前台截屏/录屏不受影响，分屏/自由窗口仍可见时不会误遮罩。`Index` 根 `Stack` 最后挂载遮罩，`onWindowStageDestroy` 注销监听并复位。
- **站点线路、解析规则与反爬适配**：按 [SITE-API-AUDIT-2026-12-25.md](docs/archive/audits/SITE-API-AUDIT-2026-12-25.md) 更新 `parser.json` 与 `ParserConfig` 至 v6（2026-12-25），homeway 换为 `actual.drdvdthsg.cc` / `1wtb9.ehgqjcwz.cc` / `www.mrds66.com`，后缀加入 `drdvdthsg.cc`、`zjhoezdfj.cc`；`DomainResolver.HOME_WAY` 同步更新，国内默认入口改为 `mrds115.com`；CloudFront PoW 连续挑战上限由 2 次提升到 3 次。
- **v1.8.9 发布事实**：versionCode 1000034 / versionName 1.8.9；`devecocli check arkts` 0 error（58 文件）、`npm run check` 全 PASS、release 模式构建成功、`hap-sign-tool verify-app` 验签通过；Mate 60 Pro 安装 release HAP 启动正常（versionName=1.8.9 / versionCode=1000034，隐私遮罩日志 `off (window shown)`）。GitHub Release 唯一资产 `Mrds-HarmonyOS-1.8.9.hap`，1,064,870 bytes，SHA-256 `2807cac177f4451b6b245e701ca5791e5903679dec7c374bfd17265fedf9723b`。

## [1.8.8] - 2026-12-24（加载稳定性、详情性能与多视频离线）

- **修复帖子偶发打不开**：站点 CloudFront 边缘会按风控返回 HTTP 403 + JavaScript 工作量证明页，要求求出 `sha256(c+":"+n)` 前缀后写入 `mdv` Cookie。原生 `http` 不执行 JS，导致同一条帖子有时秒开、有时一直失败；`HttpClient` 现在本地用 SHA-256 求 nonce、按 origin 缓存 `mdv` Cookie 24h 并通过 `Cookie` 头重试，同时给线路探测 `fetchPageQuick` 补 8s 总预算，避免死域拖到十几秒。
- **详情页大评论量性能**：单条评论数千楼中楼时主线程会被一次性创建数千 Text 卡住；`CommentService.capForList()` 每行仅保留前 8 条纯文本回复并记录真实总数，`CommentRow` 首屏 3 条、按 20 条展开；`HtmlUtil.strip()` 对纯文本走单次空白折叠快路径；图集缩略条改横向 `List + LazyForEach`，全屏图集改 `LazyForEach + cachedCount(1)`。真机 3736 条评论页从 5163ms 卡顿降到 394ms 可交互，`vSyncTask` 阻塞消失。
- **正文内链可跳转**：段落保留 `<a href>` 分段（`ContentSegment`），`DetailBody` 用 `Span` 渲染朱砂下划线链接；`DetailPage.openContentLink()` 将站内 `/archives/` 压入详情路由，站外 http(s) 交系统浏览器。汇总帖正文「点我跳转」在真机可正常打开目标文章。
- **多视频帖解析与离线适配**：源站单帖多个 `data-config` 已能解析出多条 HLS；修复下载任务/播放/续播/密钥/删除只按 `itemId` 冲突的问题，全部按 `(itemId, videoIndex)` 隔离。目录视频 1 保持 `itemId`，视频 2 起为 `itemId-vN`；`PlayerParams` 增 `resumeId`（`itemId#vN`），详情页切换视频时按钮、任务、进度同步切换，离线列表标题标注「· 视频 N」。真机 207543 视频 2 缓存 204.2 MB（目录 `207543-v2`、key=16）并离线播放成功，视频 1 仍保持未缓存。
- **悬浮底栏对齐 HDS 官方推荐**：`HdsTabs` 显式 `barHeight(56)`，`barBottomMargin` 动态取底部避让高度（导航指示条/三键导航栏，回退 `sys.float.padding_level8`），材质改 `ADAPTIVE + ADAPTIVE`，开启 `adaptToHandedness(true)`，并移除页面锁定的 `barWidth`/`barSideMargin` 改用 HDS 断点默认值；`EntryAbility` 的 `bottomAvoid` 补齐 `TYPE_SYSTEM.bottomRect`。真机测得胶囊 328vp × 56vp、距屏底 28vp。
- **v1.8.8 发布事实**：versionCode 1000033 / versionName 1.8.8；`devecocli check arkts` 0 error（57 文件）、`npm run check` 全 PASS、release clean build 成功、`hap-sign-tool verify-app` 验签通过；Mate 60 Pro 安装 release HAP 启动正常（`first screen ok in 4033ms`）。GitHub Release 唯一资产 `Mrds-HarmonyOS-1.8.8.hap`，1,060,275 bytes，SHA-256 `9eb8ddd9bde9a3839420b54bc99c12585cc21810628219f245ac49a6a3fb2259`。

## [1.8.7] - 2026-12-23（站点改版与离线密钥修复）

- **站点图片懒加载改版适配**：列表封面新增 `z-bg-loader-url` / `itemprop="image"`，详情正文新增 `z-image-loader-url`；保留旧 `data-xkrkllgl` / `data-src` 规则兜底，顶部广告位（`no-zoom` / `article-top-banner`）不再混入正文图。
- **内置解析规则版本保护**：启动时丢弃低于内置版本的本地规则缓存，避免旧规则挡住站点改版后的新选择器；规则版本升至 5（2026-12-23）。
- **离线视频密钥修复**：密钥文件改为与 m3u8 同目录解析，只有 16 字节密钥才算可用；详情页明确显示「离线密钥缺失 · 点击在线播放」，播放前先用在线播放列表刷新密钥，刷新失败且有网络时自动切在线播放。
- **v1.8.7 发布事实**：versionCode 1000032 / versionName 1.8.7；release 模式构建（manifest `debug=false`、`buildMode=release`、minAPI 60000020、targetAPI 260000026、compileSdk 26.0.1.120），维护者本地调试证书签名，并在 Mate 60 Pro 安装启动。`devecocli check arkts` 0 error；`npm run check` 全 PASS；GitHub Release 唯一资产 `Mrds-HarmonyOS-1.8.7.hap`，1,041,192 bytes，SHA-256 `dbe5e250db3451f6cf0b66feb3e9c4ac30404803819f053997e0506a33a8786f`。

## [1.8.6] - 2026-12-23（沉浸光感、API20兼容与下载中心重构）

- **应用级与能力分级**：保留 entry `module.json5` 的 `ohos.arkui.UIMaterial.state=enable` 与 targetSdkVersion26.0.0；新增 `common/MaterialPolicy.ets`，通过 `uiMaterial.isImmersiveMaterialSupported()` 判断支持、`getGlobalMaterialLevel()` 记录系统材质档位、支持时缓存 `uiMaterial.Material`，不支持/异常安全回退。启动日志真机 `[MrdsMaterial] immersiveSupported=true globalLevel=1 appMetadata=enable`。
- **组件级 systemMaterial**：设置页 `SettingsSwitchPill` 在支持设备改为原生 `Toggle({type:ToggleType.Switch,isOn})`，`.systemMaterial(MaterialPolicy.toggleMaterial())`+`.selectedColor(C.flame)`+白滑块，父行整行点击保留；真机关闭态深透玻璃轨道、开启态朱砂橙白滑块。无能力设备继续使用原自绘品牌开关，不强制系统蓝。
- **范围与功耗把关**：HDS底部页签继续官方 IMMERSIVE+ADAPTIVE；系统 Dialog/Toast 默认材质已有；自绘 Navigation 标题不在生效范围不伪加，GlassPanel 已有 blur 不重复叠材质，播放器视频悬浮控件按功耗约束不启用系统材质。source contracts39项；真机验证，详见 [docs/archive/releases/IMMERSIVE-MATERIAL-1.8.6.md](docs/archive/releases/IMMERSIVE-MATERIAL-1.8.6.md)。
- **向下兼容 HarmonyOS 6.0.0(API20)**：target保持26.0.0，compatible由26.0.0降至6.0.0(20)，debug manifest实测 minAPI60000020/target260000026。MaterialPolicy先判sdkApiVersion<26再触碰uiMaterial，设置Toggle旧设备自绘回退；HDS页签API23+用IMMERSIVE+ADAPTIVE，API20~22降级基础HdsTabs不调用barFloatingStyle/hdsMaterial；AVDownloader API26守卫，旧设备离线下载静默禁用；显示亮度查询不可用时保持跟随系统，不强制写50%。source contracts39项。按用户决定不做正式证书/商店签名包；旧系统分支仅编译/守卫验证未在API20~25设备实跑，工具链升级/profiler受环境限制，详见 [docs/archive/releases/COMPAT-API20-1.8.6.md](docs/archive/releases/COMPAT-API20-1.8.6.md)。
- **下载中心重构（调研+鸿蒙API）**：启用DOWNLOAD_ENABLED，把休眠原型改造成应用内离线库。AVDownloaderManager单任务串行队列、默认Wi-Fi可显式允许蜂窝、30s超时、20条/2GB软上限；事件主驱动+1s轮询兜底采集字节/速度；暂停/继续/失败重试/取消/删除/清完成；taskId数值标准化、同步回调防丢失、completed清taskId防跨会话冲突、重启迁移旧任务与磁盘大小回填；下载完成暂存校验后复制到filesDir/videos并释放系统缓存。真机定位并修复两处阻塞：模块缺少`ohos.permission.GET_NETWORK_INFO`，系统下载器`GetDefaultNet`返回201后立即报“network not available”；详情页HTTP缓存复用旧HTML，内嵌签名m3u8过期后服务端返回400（X-Auth-Code:4），现详情页绕过页面缓存，重试前重新拉取详情刷新地址。离线播放改用`LocalMediaServer`在127.0.0.1提供改写后的m3u8、本地分片和下载完成时缓存的AES-128密钥，绕开Beta系统目录媒体源的GetRealPath错误。真机实测408.4MB与657.5MB视频完整下载、16字节密钥落盘、分片经本机服务连续播放；设置页保留独立离线管理/Wi-Fi开关/进度操作行，移除对外导出。ArkTS 0 error/7权限提醒，source contracts39项。详见 [docs/archive/releases/DOWNLOAD-REDESIGN-1.8.6.md](docs/archive/releases/DOWNLOAD-REDESIGN-1.8.6.md)。
- **导航与离线入口整理**：关于入口从设置页迁到我的页；设置页移除图文离线缓存管理入口（收藏后默认自动缓存图文）；离线视频管理改为独立子页面，Wi-Fi 策略、任务操作与清理集中在子页，设置页只保留摘要入口。
- **设置线路收敛为国内/海外两条**：发布页只解析「国内访问 / 海外访问」，删除内置镜像表、网关表和「单词 × 后缀」猜域；海外访问几乎不变作为兜底，国内访问随发布页轮换。入口若是跳转/导航页，只跟它自己列出的链接解析真实内容域（最多 4 个并发），不再盲猜域名。设置页显示「当前线路 · 国内访问」并逐条标注耗时，旧版只含 URL 的线路缓存直接丢弃重解析；切换线路仍撤销自定义优先、保留解析缓存，会话代次防止旧请求把 activeBase 钉回旧域名。
- **线路检测去重**：顶栏「检测线路」与数据组「站点健康检查」合并到当前线路行的「检测」；一次动作探测入口与解析目标并显示耗时，当前线路失效时提示最快可用线路，不再保留三个重复入口。
- **v1.8.6 发布事实**：versionCode 1000031 / versionName 1.8.6；release 模式构建（manifest `debug=false`、`buildMode=release`、minAPI 60000020、targetAPI 260000026、compileSdk 26.0.1.120），维护者本地调试证书签名，并在 Mate 60 Pro 安装启动。`devecocli check arkts` 0 error；`npm run check` 全 PASS；GitHub Release 唯一资产 `Mrds-HarmonyOS-1.8.6.hap`，1,044,545 bytes，SHA-256 `0a831302265b8c0868ecd62ad1c45a0e3f83409eaebf30801982806b84abb001`。已提交、推送并发布。




## [1.8.5] - 2026-12-18

- 发布 v1.8.4 后单独处理 ArkTS warnings：59条可处理异常处理 + 3条 deprecated `onScroll` 全部清理，71→9；剩余9条为已在 `entry/src/main/module.json5` 声明的 INTERNET×8/VIBRATE×1 权限静态提醒，不采用被严格类型检查禁止的 `@ts-ignore`。`check arkts` exit0，debug构建与真机启动冒烟通过。已提交、推送并发布，详见 [docs/archive/releases/WARNINGS-1.8.5.md](docs/archive/releases/WARNINGS-1.8.5.md)。
- **播放器采用华为视频式系统音量路线**：撤回 v1.8.4 的右侧手势仅应用内 AVPlayer 增益；右侧上下滑更新 `@State systemVolumeLevel` 整数档位并绑定 `AVVolumePanel({ volumeLevel, volumeParameter: { position: { x: -1, y: -1 } } }).height(1)`，原生音量条移出屏幕隐藏，系统组件仍写入真实媒体音量；仅显示自定义胶囊“系统音量 xx%”，监听 `updateUi` 同步物理键反馈。不再叠加 `AVPlayer.setVolume`。最终真机 `AVVolumePanel volumechange 6→11`、系统事件 `level=6/15…11/15 updateUi=false`、结束日志 `system volume gesture level=11/15`，截图无原生音量条、仅自定义 HUD 47%，无 MrdsPlayer volume 日志。底部扬声器显示当前系统音量 HUD。
- **音量手势增量步进算法**：去掉按起点绝对换算；每次手势 `appliedVolumeSteps=0`，步长取 `max(20vp, viewHeight/(max-min+1))`，真机52.31vp/档×16档。`rawSteps=trunc(-dy/step)` 仅跨完整步长时变化，`delta=rawSteps-applied` 后 `systemVolumeLevel+delta` 截断。真机4→5→…→8逐档，每次仅一条系统写入；连续到最大15后继续上滑外溢不累积，反向一步 `rawSteps=-1 delta=-1 target=14/15` 系统立即降档并 `updateUi=false`。`updateUi=true` 时隐藏自定义 HUD 避免与原生条重复；`updateUi=false` 手势由自定义 HUD 反馈。亮度保持比例式窗口亮度。
- **亮度改为华为视频式窗口口径并缓存**：移除实际 brightnessPosition HUD 回写；HUD“屏幕亮度”显示 `setWindowBrightness` 的窗口目标值，手势结束存 `AppStorage('videoBrightness')`；进入优先恢复缓存并写窗口，首次无缓存则取宿主显式窗口值或系统实际显示值并设为窗口值；退出固定 `-1` 归还。真机日志 init system display0.1216 → applied/window0.6424 → restored -1 → 再次进入 restored cached=0.6424 → restored -1。source contracts仍30项并已更新；只更新本地debug，已发布。详见 [docs/archive/releases/PLAYER-1.8.5.md](docs/archive/releases/PLAYER-1.8.5.md)。
- **播控全屏旁音量/静音按钮修复**：隐藏 AVVolumePanel 改为页面存续常驻挂载，静态 `volumeLevel` 修改可稳定由系统写入。`toggleSystemMute` 记录上次可听档位，非静音时切系统最小档，静音时恢复上次档位（无缓存则中档）；真机日志 `target=0/15 restoreCache=4`→`AVVolumePanel volumechange 0`→系统事件`level=0/15`，再次点击`target=4/15`→`volumechange 4`→系统`level=4/15`，图标/HUD同步静音/音量。
- **华为视频式播控UI（无黑膜紧凑版）**：进度行改为“当前时间+细进度线+总时长”同一行；底部操作行移除播放、倍速、画面比例的深色胶囊底，仅保留白图标/轻文字（播放、1.0×、适应、静音、全屏）；锁屏钮去掉圆底描边只留白色轮廓锁。**彻底移除上下全部 linearGradient 黑色压暗蒙层**，控件直接悬浮在画面上；进度行40vp、操作行42vp，安全底距6vp、底栏定位预留84vp，触控盒40~42vp、文字内边距7vp。Mate 60 Pro hdc原生快照实测竖屏/横屏均无黑膜且控件更贴底更紧凑。测试视频竖屏内容在横屏适应模式左右留黑属比例决定，可选择铺满。source contracts 31项；详见 [docs/archive/releases/UI-1.8.5.md](docs/archive/releases/UI-1.8.5.md)。
- **长按临时倍速**：`GestureGroup(Exclusive)` 增加 `LongPressGesture({fingers:1,repeat:true,duration:500})`，先滑动仍走音量/亮度/seek，按住500ms才切临时2.0×。AVPlayer 新增 `speedDone` 监听与临时倍速API：`setTemporarySpeedByIndex` 保留用户 `speedIndex` 只调 `setSpeed(2.0×枚举)`；`restoreUserSpeed()` 按用户原选索引恢复。正常抬手 `onActionEnd`、打断 `onActionCancel`、相位离开PLAYING/缓冲/结束、页面销毁均兜底恢复。真机1.0×→2.0×→1.0×；设置面板选1.5×后长按日志 `request=2.0× userSpeed=1.5×`、`speedDone value=4 label=2.0×`，抬手 `restore userSpeed=1.5×`、`speedDone value=6 label=1.5×`；截图HUD“2.0× 长按倍速中”。source contracts 33项；详见 [docs/archive/releases/PLAYER-LONGPRESS-1.8.5.md](docs/archive/releases/PLAYER-LONGPRESS-1.8.5.md)。

- **v1.8.5 最终发布事实**：`devecocli check arkts` exit0，52文件，0 error / 9 warning（仅已声明 INTERNET×8、VIBRATE×1 权限静态提醒）；`npm run check` exit0，source contracts 33项；release clean build 成功（23s299ms，33 tasks / 32 executed / 1 up-to-date），HAP `1.8.5 / 1000030 / debug=false / buildMode=release`，**997,370 bytes**，SHA-256 `9c35e733b7a50b5951767069d1ca38c5d2a5238635c671e3ade57133894631c7`，`hap-sign-tool verify-app` 通过。Mate 60 Pro 安装最终 release 包复测：启动/播放正常，长按 `temporarySpeed request=2.0× userSpeed=1.0×`→`speedDone value=4 label=2.0×`→`restore userSpeed=1.0×`→`speedDone value=1 label=1.0×`；右侧增量步进 `volume step length=52.31vp levels=16`、`rawSteps=1 target=6/15`、`rawSteps=2 target=7/15`，`AVVolumePanel volumechange 6→7`、系统事件 `level=6/15,7/15 updateUi=false`，无 MrdsPlayer.volume 叠加。GitHub Release只上传 `Mrds-HarmonyOS-1.8.5.hap`。


## [1.8.4] - 2026-12-17

- **撤回 v1.8.3 的复合音量/程序化驱动 AVVolumePanel**。右侧上下滑只调应用内 AVPlayer：`onPanUpdate` 仅更新 `@State volumeValue`/HUD；`syncFromEngine` 在手势中不覆盖目标；`onPanEnd → commitGestureVolume → AVPlayer.setVolume(浮点[0,1])` 一次提交。本地 debug 真机日志每次手势仅一条提交（0.599、0.883），无系统音量事件、无 AVVolumePanel volumechange。
- **系统音量入口由用户独立操作**：底部扬声器按钮显示 `AVVolumePanel({})`，不传/不绑定 `volumeLevel`，用户直接在原生面板调节；只读 `PlayerSystemVolumeMonitor` 仅展示状态，不写系统、不回写应用增益。保留亮度实际 `brightnessPosition` HUD 显示与尾值队列。
- **按参考调整常亮与退页**：页面挂载 `prepareWindow()` 即 `setWindowKeepScreenOn(true)`，整个播放页存续期间不随暂停/结束关闭；`aboutToDisappear` 等待在途亮度写入后固定 `setWindowBrightness(-1)` 交还系统，恢复宿主常亮基线。真机日志确认挂载常亮与退页 `restored brightness=-1`。
- **发布与验证**：版本1.8.4/1000029；ArkTS 0 error / 71 warning（warning清理另行处理）；npm check exit0；source contracts共30项（含下述UI修复）；release构建37s044ms，HAP 992,638 bytes，SHA-256 `0b9557b7567cfcc968c7f08639ace44a9c849980e64a13a0bcf9e26cdbe1596e`，验签通过；Mate 60 Pro安装最终release复测：挂载常亮/真实亮度起点、右侧仅一次AVPlayer提交且系统音量未动、退页restored brightness=-1。GitHub Release单资产 `Mrds-HarmonyOS-1.8.4.hap`。详见 [docs/archive/releases/PLAYER-1.8.4.md](docs/archive/releases/PLAYER-1.8.4.md)。
- **详情续播条随滚动显隐**：`.onScrollStart` 收起底部续播迷你条，`.onScrollStop`（含惯性滚动结束）恢复；关闭/无断点等条件不变。真机截图确认滑动中消失、停止后“看到5:43”胶囊重现。
- **我的页/设置页不再点击后持续泛白**：移除两页 `.stateStyles.pressed`；改 `@State pressedRow` + `onTouch`（Down着色，Move/Up/Cancel清零）+ `onClick` 动作前显式清零。我的分组四行、设置普通/开关/关于行全部覆盖，真机复测点击后正常恢复暗色。source contracts 共30项；详见 [docs/archive/releases/UI-1.8.4.md](docs/archive/releases/UI-1.8.4.md)。

## [1.8.3] - 2026-12-17

- **音量真正联动系统且整体无级**：新增只读 `PlayerSystemVolumeMonitor.ets`（`getVolumeByStream`/min/max + `streamVolumeChange`，无任何 setter）。右侧手势通过官方 `AVVolumePanel({ volumeLevel })` 让系统组件真实改变媒体音量档位（真机日志 `AVVolumePanel volumechange 9→3`、系统事件 `level=9/15…3/15 updateUi=true`）；同时 `AVPlayer.setVolume(appGain)` 以连续浮点补足系统档位向上取整的余量：`L=ceil(T×range)+min, appGain=T/(L/max)`，使总体输出≈T连续。debug 下滑497次/上滑382次更新，系统档位10→3、3→9；release 382次更新 overall0.584→0.199、系统8→3档，输出误差仅舍入级。绝不调用 `AudioManager.setVolume`/系统 setter。底部扬声器按钮改为呼出系统 AVVolumePanel，由用户直接拖动系统媒体音量。
- **亮度 HUD 与系统实际亮度一致**：真机诊断证明 `getWindowProperties().brightness` 回读的是窗口请求目标，而 `display.getBrightnessInfo().brightnessPosition` 才是屏幕真实亮度；例如目标0.5046实际0.4118、目标1.0实际0.8078、release目标0.4493实际0.3647。v1.8.3 将 `brightnessTarget`（仅手势队列写入窗口）与 `brightnessLevel`（HUD/手势基线，始终取 `brightnessInfoChange` 实际 observed）分离；亮度 HUD 用 observed*100 实时更新，窗口接管后 observed 只展示不回写目标；保留尾值必达/窗口回读确认/退页等待恢复。截图实测滑动中 HUD 显示“亮度32%”对应实际读数而非更高目标。
- **测试/发布**：`source_contracts` 更新为26项；`npm run check` exit0；`devecocli check arkts` 0 error/71 warning；release构建21s686ms，HAP 993,384 bytes，SHA-256 `d8f3bf768dd2ef58b8b1bfda9bc1224b9c8d9050e8d754276a56e02161fe39f8`，验签通过；Mate 60 Pro 安装最终release包复测复合音量（系统档位8→3，appGain连续细调）与实际亮度读数。GitHub Release 单资产 `Mrds-HarmonyOS-1.8.3.hap`。详见 [docs/archive/releases/PLAYER-1.8.3.md](docs/archive/releases/PLAYER-1.8.3.md)。

## [1.8.2] - 2026-12-16

- **纠正音量方向：恢复 AVPlayer 无级应用内音量**。删除 v1.8.1 的 `PlayerSystemVolume.ets` 及 `AudioManager.setVolume`/系统整数档位方案；右侧上下滑与静音按钮改走 `PlayerEngine.setVolume()` → `AVPlayer.setVolume([0.00,1.00])` 连续浮点，只影响本应用播放增益，不修改系统媒体音量。真机日志逐帧三位小数：debug `volume=0.569,0.568,0.567…0.539`；release `volume=0.607,0.606,0.605,0.604,0.602,0.601,0.600,0.599…`。静音仍保存/恢复当前浮点值。移除 deprecated/ACCESS_NOTIFICATION_POLICY 两条告警，ArkTS warning 71。
- **亮度显示值与实际显示一致**：v1.8.1 把 `getWindowProperties().brightness == -1`（跟随系统）错误假设成0.5。v1.8.2 跟随系统时读取 `display.getBrightnessInfo(defaultDisplay.id).brightnessPosition` 真实屏幕亮度（真机日志0.2392、0.5216）作为起点，并监听 `brightnessInfoChange` 仅在系统跟随态同步；一旦调用 `setWindowBrightness` 接管窗口，忽略滞后的旧实际事件，避免回写较早值。
- **窗口亮度连续写入可靠**：手势保持浮点连续目标，约70ms节流合并、在途串行只保留最新 pending、手势结束 `flushBrightness()` 强制尾值落地；每个成功结果回读 `getWindowProperties().brightness`，真机日志 `brightness applied=目标 window=实际` 相等（如 `0.5683/0.5683`、`0.6410/0.6410`，release `0.2090/0.2090…0.1798/0.1798`）。退页先等待在途 Promise 再恢复进入前基线（-1交还系统）。
- **保留 v1.8.1 视觉改进**：顶部108vp/底部152vp轻遮罩、中央56vp/热区72vp、重播56vp、单行小胶囊 HUD 全部保持。
- **测试/发布**：`source_contracts` 更新为25项（AVPlayer连续浮点、无系统音量API、真实亮度读取、滞后事件防回写、节流尾值/回读/退页等待）；`npm run check` exit0；`devecocli check arkts` 0 error / 71 warning；release构建21s530ms，HAP 987,100 bytes，SHA-256 `93cfd9f59795bde18db945ec2beb165fd86a3e9162796f57e40c081e911f1330`，验签通过；设备安装release包复测通过。GitHub Release单资产 `Mrds-HarmonyOS-1.8.2.hap`。详见 [docs/archive/releases/PLAYER-1.8.2.md](docs/archive/releases/PLAYER-1.8.2.md)。

> v1.8.2 说明：其“仅应用内音量、HUD显示窗口请求目标”已由 v1.8.3 完善为 AVVolumePanel 复合系统联动与实际屏幕亮度读数；归档 HAP 不替换。

## [1.8.1] - 2026-12-16

- **上下遮罩收紧**：针对真机暂停截图“上下黑色块占屏太多”，顶部渐隐 170vp→108vp、底部 230vp→152vp，峰值透明度降低（顶部 `#CC000000→#A6000000`、底部 `#E6000000→#A6000000`）；控件隐藏时仍全屏无遮罩。XComponent 全屏渲染和适应/铺满/拉伸比例逻辑不变。
- **系统媒体音量**：新增 `player/PlayerSystemVolume.ets`。右侧上下滑/底部静音按钮从只调 `AVPlayer.setVolume` 改为调用 Audio Kit 系统媒体音量：`getVolumeByStream(STREAM_USAGE_MUSIC)` / min / max 读取档位，`AudioManager.setVolume(AudioVolumeType.MEDIA, level)` 写入并回读确认；`on('streamVolumeChange')` 响应硬件音量键/控制中心变化并同步底部图标与手势基线；静音后恢复上次非零档位。系统 API 初始化失败才回退 AVPlayer 音量。Mate 60 Pro（min0/max15）实测应用内滑动连续设置 level1..9/15，外部系统音量从8降到0时应用收到事件并显示静音图标；release 包复测通过。
- **播控显示块紧凑化**：中央播放/暂停视觉76→56vp（热区72vp）、图标32→26；重播72→56vp、图标30→24。`PlayerHud` 从最小宽136vp的上下堆叠大卡片重写为单行小胶囊（图标17/18vp、左右13vp/上下8vp、全圆角）：音量/亮度显示“图标+标签+实际百分比”（如 20%、66%），快进/快退仅“图标+快退/快进10秒”，横滑 seek 显示目标/总时长。
- **测试**：`source_contracts.test.mjs` 新增5项（系统音量桥接、页面优先系统音量失败回退、遮罩尺寸/颜色、HUD胶囊、中心/重播尺寸），共23项；`npm run check` exit 0；`devecocli check arkts` 0 error / 73 warning（新增2条均来自旧 `AudioManager.setVolume` 的 deprecated 与权限静态提示，应用未申请额外权限，MEDIA 流真机正常）。
- **发布**：versionName1.8.1 / versionCode1000026；release 模式 clean build 成功，984,931 bytes，SHA-256 `f5b9354d6e73edf4a6db7f9d101d1242b727a7ed477a6ea8fdd15e6d845cd86d`，验签通过；按 Bika 单资产风格 GitHub Release 仅上传 `Mrds-HarmonyOS-1.8.1.hap`。详细记录见 [docs/archive/releases/PLAYER-1.8.1.md](docs/archive/releases/PLAYER-1.8.1.md)。

> 注：v1.8.1 的系统媒体音量整数档位方案已被 v1.8.2 取代；其遮罩/紧凑 HUD 改进保留。已发布归档 HAP 不替换。

## [1.8.0] - 2026-12-16

- **全新自研播放器**：新增 `player/PlayerEngine.ets`（AVPlayer 状态机、事件归属校验、surface 先到/后到/重建、缓冲、seekDone 恢复、音频焦点、错误重试重建、释放幂等）与 `player/PlayerOptions.ets`（倍速/缩放枚举、时间/手势/进度纯函数），重写 `pages/PlayerPage.ets`，新增 `view/player/PlayerHud.ets`、`view/player/PlayerSettingsSheet.ets`。
- **播控 UI/UX**：黑底沉浸画布、上下渐隐遮罩、顶栏标题/返回、中央玻璃暂停/朱砂播放/重播/加载/错误卡；底部自绘缓冲+已播双轨进度条、发光拇指、时间预览气泡；单击显隐与 3.5 秒自动隐藏、350ms 播放防抖、双击左右 ±10 秒与中央切换、横滑时间 HUD、左侧亮度/右侧音量百分数 HUD、8 档倍速、适应/铺满/拉伸、静音、锁定、横屏抽屉自适应、安全区。
- **交互修复**：进度条/横滑时先暂停冻结画面，`seekDone` 后按拖动前状态恢复；自绘进度条以 `HitTestMode.Block` 防止全屏手势层抢占；横屏返回依次关闭面板→退出全屏→退出页面；退后台暂停不自动续播；退出恢复方向/系统栏/亮度/常亮并保存毫秒断点；完播重置1.0×并清断点。
- **移除旧组件**：删除 `MrdsApp/ui_video`、`MrdsApp/ui_base` 与 `@hw-agconnect/ui-video` 依赖，本地/模板 build-profile 仅保留 `entry`；入口 `oh-package-lock` 空依赖。`THIRD-PARTY-NOTICES.md`、README、DESIGN 同步为自研口径；历史 tag v1.7.1 保持不变。
- **测试**：新增 `tests/player-options.test.mjs` 6 项转译执行测试；更新 `source_contracts.test.mjs` 为新播放器 18 项守卫；`release_guards`/`version_consistency` 更新 1.8.0/1000025。`npm run check` exit 0；`devecocli check arkts` 0 error / 71 warning；真机验收矩阵见 [docs/archive/releases/PLAYER-1.8.0.md](docs/archive/releases/PLAYER-1.8.0.md)。
- **发布与单资产策略**：release 模式 clean build 成功（33s 753ms，982,649 bytes，SHA-256 `9ab5f1122c63c3e9aea00e83e997177a6bd801f93ffe482f71f786398a5f5b99`，`hap-sign-tool verify-app` 通过，调试证书签名）；已安装 Mate 60 Pro 完成 release 包起播/续播冒烟并推送 `main` / tag `v1.8.0`。参考 Bika HarmonyOS v1.5.4，Release 页面只上传**唯一版本化 HAP** `Mrds-HarmonyOS-1.8.0.hap`；`scripts/gen_dist.mjs` 默认生成 `dist/Mrds-HarmonyOS-<version>.hap` 与实际 tag 下载 URL，不再生成/上传 `mrds-latest.hap` 别名。`version.json`/`SHA256SUMS`/`release-notes.txt`/`download.html` 仅本地校验，不作 Release 附件。v1.7.0/v1.7.1 发布页同步清理为各保留原归档 `mrds-1.7.x.hap` 一个附件。

## [1.7.1] - 2026-12-15

- 修复发布后真机发现的问题：「关于 → 检查更新」的 Toast 正确显示最新版，但结果副标题与右侧动作仍是初始值。原因是 `@Builder linkRow` 按值接收字符串；改为 `subOf()/actionOf()` 响应式回调读取 `@State updateHint/checkingUpdate`，检查中/已是最新/发现新版本/失败重试会即时刷新。问题由 v1.7.0 公开 release HAP 在 HUAWEI Mate 60 Pro 实测 GitHub API 成功时暴露，v1.7.0 tag/资产保持不变。
- 发布 `v1.7.1`：versionCode `1000024`，release 模式，0.97 MB（1,016,697 bytes），SHA-256 `abf85dbd3df43e62e09dfa6f8e42237a938e69aaa40364c9ad04d8155f3a41d8`；`hap-sign-tool verify-app` 通过。首发时 GitHub Release 有 7 个附件；v1.8.0 发布时清理为仅保留原归档 `mrds-1.7.1.hap`（见 1.8.0 单资产策略）。
- 真机端到端：v1.7.0 公开包检查更新提示“当前已是最新版本 v1.7.0”；发布 v1.7.1 后再次检查弹出“发现新版本 1.7.1”，展示更新说明、`mrds-1.7.1.hap` 大小与 SHA-256 摘要；点击「查看发布页」打开对应 GitHub Release。

## [1.7.0] - 2026-12-15

### 开源与发布
- 项目源码、默认解析规则、测试、构建配置模板与发布脚本在 [lujih/mrds-harmony](https://github.com/lujih/mrds-harmony) 全量公开，采用 **GPL-3.0**；第三方声明见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。
- 发布 `v1.7.0` Release：首发 7 个附件（`mrds-1.7.0.hap`、`mrds-latest.hap`、`version.json`、`SHA256SUMS`、`release-notes.txt`、`LICENSE`、`THIRD-PARTY-NOTICES.md`）；v1.8.0 发布时清理为仅保留原归档 `mrds-1.7.0.hap`。
- HAP：versionCode `1000023`，`debug=false / buildMode=release`，0.97 MB，SHA-256 `6d26f04cbd0879438ff0be9cd7985a752c1a31678fb1a392921c719fdbc736bf`；由维护者本地调试证书签名并通过 `hap-sign-tool verify-app` 验签。仅适用于已注册调试设备或用户自行重签；仓库不含私钥。
- `scripts/gen_dist.mjs` 默认生成 GitHub Releases 固定下载地址，读取 HAP manifest 校验 release 模式与版本，回写根 `version.json`，生成 `sourceTag`、API/SDK 与 asset 摘要；新增 `.gitattributes`、完整 `build-profile.example.json5`、第三方声明。

### 应用内检查更新（GitHub Releases）
- `UpdateService` 重写为独立访问 `https://api.github.com/repos/lujih/mrds-harmony/releases/latest`；RCP（no-proxy、无自动重定向、8s/10s 超时）失败后使用独立 HTTP 兜底；会话/请求均在 `finally` 关闭。
- 严格数字 SemVer 比较（支持 `v`/`V` 前缀，无效版本拒绝）；仅正式发布（非 draft/prerelease）且包含可用 `.hap` 资产时提示更新，读取资产名/大小与 GitHub `sha256:` digest。
- 429/限流 403 进入冷却期；普通 403、404、500、超时、断网、非法 JSON/HTML、缺资产分别处理；自定义代理启用时只走该代理、不绕过；请求头仅公开 GitHub 头，不带用户凭据。
- `AboutPage` 的检查更新入口显示“从 GitHub Releases 检查新版本/检查中/已是最新/发现新版本/失败重试”，弹窗展示版本说明、HAP 资产与摘要前缀；点击“查看发布页”仅打开浏览器到规范化的 Release 页面，不静默下载或安装。
- 新增 `tests/update-check.test.mjs`：经 DevEco SDK TypeScript 转译后执行真实 ArkTS 服务源码，22 项行为测试全部通过。

### API 26 播放器与窗口
- `XComponentType.SURFACE` + `XComponentController.onSurfaceCreated/onSurfaceDestroyed` 获取/释放 surfaceId；不再依赖未设置 `libraryname` 时不会触发的 `onLoad`。
- `PlayerPage` 捕获/恢复应用沉浸基线（全屏、透明栏、方向、亮度、常亮），成为窗口唯一所有者；`UIVideo` 仅通过 `onWindowModeChange` 请求；移除 120ms 延时清理与 `GlobalContext` 播放依赖。
- `VideoController` 懒创建 AVPlayer、generation 守卫、幂等释放、监听解绑、`audioInterrupt` 暂停、错误只自动 reset 一次、异步异常处理；画面按扣除外层 32vp 的可用区 contain。
- 续播使用毫秒进度，暂停/约 5s 节流/退页时持久化；退出先更新内存真源再通知详情；完播清断点。

### 启动、存储、图片与 UI
- `EntryAbility.bootstrap` 在 `loadContent` 前等待 Store/Diag/ParserConfig/OfflineService/DomainResolver 水合；发布 `storeReady/storeRev`。
- Store 所有 Preferences 写入串行队列；内存续播真源；crash watcher 的条数/字节单位修正。
- NetImage `@Watch('src')` + `aboutToReuse/aboutToRecycle` + generation；ImageLoader LRU 完整键、共享 PixelMap 只撤销缓存引用、64 位哈希、原子临时文件、128MB 磁盘上限、16MB 单图上限、fd 安全关闭。
- MineTab 统计数字使用独立 `MineFactCell`；移除“线路正常”伪状态与无消费者的自动播放开关；修复设置分隔线、隐私页滚动章节、Feed 跨页去重、Index/FeedList 宽度响应、评论失败草稿与陈旧响应覆盖；取消收藏不删除离线文件。

### 网络、缓存、解析与离线
- HTTP 预算保留条件头与真实截止时间，到期 destroy 当前请求并停止重试；响应头兼容对象/JSON；网关解析、代理统一、POST 2xx 检查、canonical/og:url 真实内容域。
- HttpCache 写入串行、唯一临时文件、fd 安全关闭、最旧条目淘汰；OfflineService 任务 token、单图失败重试、部分成功不标完成、取消后重入队有效、半成品清理。
- ParserConfig 不再以魔法地址重置远程 routes 并加强校验；HtmlUtil 属性边界/实体/相对 URL；SiteService 删除重复解析与 40K 预截断；Feed 保留搜索词语义、真实 next 判定；CommentService/Update 输入校验加强。

### 测试与文档
- Node 回归 fixtures 改为确定性**合成数据**（不含真实抓取成人内容）；新增 `fixture_factory.mjs`、来源契约与发布守卫测试；版本一致性按发布状态校验实际 HAP 摘要与 dist/latest 同一性。
- README/DESIGN/ROADMAP/TESTING/RELEASE/ui-lint 重写为公开仓库当前口径；审查报告与修复/真机记录见 `docs/deep-review-2026-12-14/`。
- 首轮真机（HUAWEI Mate 60 Pro API 26 Release）：播放器实际出画/续播 16:56/横屏 2720×1260/返回退全屏/退页沉浸恢复/后台系统暂停/我的/设置等通过；完整矩阵仍见 ROADMAP/TESTING。
