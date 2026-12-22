# MrdsApp 路线图（v1.8.0 工作区更新）

> 仅记录未完成事项与验收标准。已完成版本见 [CHANGELOG.md](CHANGELOG.md)；历史上的 AVPlayer/ijk/GSY/mpv 调研已归档，不再作为当前计划。

## P0：发布前必须完成

1. **真机/模拟器回归（API 26）**：按 [docs/TESTING.md](docs/TESTING.md) 的播放器、窗口、音频焦点、冷启动、离线、图片复用、评论草稿、可访问用例执行并留存设备/系统构建号/日志/截图。
   - 验收：新播放器日志出现 `surface attached → source assigned → prepare requested → prepared → (续播seekDone) → state=playing`；离开播放页恢复方向/系统栏/亮度/常亮且详情首页正常；无后台音频残留；完播重进从头。v1.8.0 已执行部分见 [docs/PLAYER-1.8.0.md](docs/PLAYER-1.8.0.md)，仍缺错误注入、真实音频焦点抢占、平板/折叠与长稳回归。
2. **正式商店/发布证书签名**：v1.8.1（及历史 v1.8.0/v1.7.0/v1.7.1）已以 release 模式构建并发布到 GitHub Releases，但公开包使用维护者调试证书签名（仅已注册调试设备）。取得受保护的正式发布证书后按 [docs/RELEASE.md](docs/RELEASE.md) 签名并发布新 versionCode；旧 `1.6.11/1000022` 不再重打，从 `1.7.0/1000023`、`1.7.1/1000024`、`1.8.0/1000025`、`1.8.1/1000026` 开始不可变版本规则。
   - 验收：Release 构建 `debug=false/buildMode=release`；新签名 HAP 验签成功；资产 SHA 与本地/SHA256SUMS/version.json 一致；旧版可升级识别；debug 构建被 `gen_dist` 拒绝。
3. **真机验证异步资源策略**：PixelMap 仅撤销缓存引用后低内存回收时机/可见图不空白；`renameSync` 原子替换在目标已存在时的行为；如设备行为不符按文档调整为关闭后替换或采用平台推荐方式。
4. **补齐自动化**：把解析/缓存 key/Store 队列/离线 job/播放状态机抽为可测纯模块或 Hypium 测试；Node fixtures 不再作为 ArkTS 生产解析的唯一验证。

## P1：质量补全

- **HTTP/线路可观测与取消**：验证超时 destroy 的实际行为、3xx/304/网关在真机与代理开/关下的表现；`SiteSession` 单真源/epoch 彻底替换 Store+activeBase+DomainResolver 多源（本轮已改 canonical 优先与缓存/代理基础修复，多源重构仍待做）。
- **详情/设置组件拆分**：DetailPage/SettingsPage 仍是千行级页面；按审查文档 `REFACTOR-ui-shell.md` 抽 DetailViewModel/DetailCommentsSection/SettingsRow/ToggleRow，清死状态/空回调。
- **可访问性**：Text/Row/Stack 伪按钮迁移到 Button/Toggle 或明确语义；开关暴露 checked；最小 48vp 热区；系统字号 1.3/1.6/2.0 回归；顶栏模糊改为条件材质。
- **图片/网络预算**：真机测 128MB 磁盘缓存与 64MB/36 张内存账本；`ImageLoader` 同步文件 API 后续迁移异步/后台线程；`NetImage` 在低内存与快速滚动下验证。
- **下载服务**：`VideoDownloadService` 仍为关闭状态；要么从主包/详情移除，要么以独立 feature 模块重写（HLS 分片排序/密钥/合并/状态机/系统下载器对账）并配真机测试，不直接开启旧实现。

## P2：产品能力（需明确评审）

- 画中画/AVSession 播控/后台音频：需要独立权限、会话与生命周期设计，不在当前版本承诺。
- 字幕/多音轨/HDR/投屏与多条视频 playlist 语义统一（当前单条时隐藏无意义 next）；播放器 v1.8.0 已提供倍速 UI、适应/铺满/拉伸与横竖屏安全区，但不能据此宣称平板/折叠/分屏全矩阵已验证。
- 平板/折叠/分屏下其余页面的完整最大阅读宽、左右挖孔避让；当前 Index/FeedList 与播放器有响应式处理，其余页面仍待统一容器。
- 国际化：当前仅简体中文硬编码文案；若要支持多语言，先迁移到资源文件并更新支持的 locale 声明。
- 第三方组件治理：v1.8.0 已用自研 Media Kit 播放层替换旧 `ui_video/ui_base` 并删除 vendor；后续新增依赖仍需登记来源/版本/许可/SBOM。
- 远端解析规则通道：GitHub Releases 应用内检查更新已接入；`CHANNEL_PARSER_URL` 仍为空，启用远程解析规则前需补版本单调/域名白名单/规则复杂度限制/HTTPS 与签名信任。

## 已完成但需持续回归

- 1.7.0 的修复清单与验证记录见 [docs/deep-review-2026-12-14/FIXES-1.7.0.md](docs/deep-review-2026-12-14/FIXES-1.7.0.md)；首个公开开源版本与 GitHub Releases 应用内检查更新已交付。每个 PR 改代码同时更新对应文档/测试；历史审查快照不直接修改，只追加复审引用。
- v1.8.0 自研 AVPlayer + XComponent 播放器与播控已完成实现、Mate 60 Pro 真机主要路径验收、release 构建、`main`/tag 推送与 GitHub Release 发布（[docs/PLAYER-1.8.0.md](docs/PLAYER-1.8.0.md)）；Release 参考 Bika 单资产风格仅上传 `Mrds-HarmonyOS-1.8.0.hap`，v1.7.0/v1.7.1 页面同步精简为单个归档 HAP。
- v1.8.1 已收紧上下遮罩、缩小播放/提示控件并发布 `Mrds-HarmonyOS-1.8.1.hap`（[docs/PLAYER-1.8.1.md](docs/PLAYER-1.8.1.md)）；其系统媒体音量整数档位方案已被 v1.8.2 取代。
- v1.8.2 已按用户纠正恢复 AVPlayer `[0,1]` 连续浮点应用内音量（不再写系统整数音量、不再依赖 deprecated `AudioManager.setVolume`），修复亮度跟随系统时以真实 `brightnessPosition` 为起点、窗口接管后尾值必达与回读确认；保留 v1.8.1 轻遮罩/紧凑 HUD。已完成 Mate 60 Pro debug/release 验证并发布 `Mrds-HarmonyOS-1.8.2.hap`，详见 [docs/PLAYER-1.8.2.md](docs/PLAYER-1.8.2.md)。
- v1.8.3 已解决“应用音量未关联系统、亮度值与系统不符”真机反馈：官方 AVVolumePanel 组件联动系统媒体档位 + AVPlayer 连续浮点细调组成复合无级音量；亮度 HUD/手势起点改用真实 `brightnessPosition` 实际读数，与窗口请求 target 分离。已完成 release 真机验证并发布 `Mrds-HarmonyOS-1.8.3.hap`，详见 [docs/PLAYER-1.8.3.md](docs/PLAYER-1.8.3.md)。
- v1.8.4 已按用户要求撤回复合/程序化驱动 AVVolumePanel，恢复两条独立音量路线；挂载常亮、退页固定恢复系统亮度-1；详情续播条滚动隐藏/停止显示；我的页/设置页按压态显式清零不再泛白。已完成 release 真机复测并发布 `Mrds-HarmonyOS-1.8.4.hap`，详见 [docs/PLAYER-1.8.4.md](docs/PLAYER-1.8.4.md) 与 [docs/UI-1.8.4.md](docs/UI-1.8.4.md)。ArkTS 71 warning清理在发布后另行处理。
- v1.8.5 已发布：warning 71→9，异常处理59与deprecated onScroll 3已清理；剩余9条已声明权限静态提醒；已发布，详见 [docs/WARNINGS-1.8.5.md](docs/WARNINGS-1.8.5.md)。
- v1.8.5 已发布：额外按用户指定的华为视频体验：右侧手势驱动 AVVolumePanel 系统档位且无 AVPlayer.setVolume 叠加；亮度窗口值/HUD/缓存恢复/退出-1真机通过；详见 [docs/PLAYER-1.8.5.md](docs/PLAYER-1.8.5.md)。
- v1.8.5 已发布：播控UI/静音修复：扬声器经常驻隐藏 AVVolumePanel 真实切系统0档并恢复上次可听档，真机日志0/15↔4/15；横屏底栏改华为视频式轻量悬浮层，移除深色胶囊按钮底、锁钮无圆底、彻底移除黑色渐变蒙层并按40/42vp收紧底栏；详见 [docs/UI-1.8.5.md](docs/UI-1.8.5.md)，已随 `Mrds-HarmonyOS-1.8.5.hap` 发布。
- v1.8.5 已发布：长按倍速：500ms LongPress 临时2.0×，speedDone确认，正常抬手/取消/相位中断兜底恢复用户原选倍速；真机1.5×→2.0×→1.5×通过，HUD显示“2.0× 长按倍速中”；详见 [docs/PLAYER-LONGPRESS-1.8.5.md](docs/PLAYER-LONGPRESS-1.8.5.md)，已随 `Mrds-HarmonyOS-1.8.5.hap` 发布。
- v1.8.6 本地进行中（未发布）：全面沉浸光感适配——应用级 enable/能力等级检测，设置页原生 Toggle systemMaterial+无能力品牌回退，HDS页签 IMMERSIVE+ADAPTIVE，自绘玻璃/视频层不重复叠材质；Mate 60 Pro 实测支持 true、globalLevel=1；详见 [docs/IMMERSIVE-MATERIAL-1.8.6.md](docs/IMMERSIVE-MATERIAL-1.8.6.md)，待明确发布指令。
