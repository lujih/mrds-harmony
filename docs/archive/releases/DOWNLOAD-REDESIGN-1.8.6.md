# v1.8.6 下载中心重构设计与验证

> 本地未发布1.8.6/1000031。目标：把休眠的下载原型改为可管理、可恢复、隐私安全的“应用内离线库”，兼容API20~25的设备只降级视频离线，不破坏主流程。

## 1. 成熟产品做法调研

| 产品/来源 | 可借鉴做法 | 本项目取舍 |
| --- | --- | --- |
| YouTube Premium 离线观看（Google 官方帮助） | 下载入口在播放页；下载中断后恢复网络自动续传；视频画质选择；离线内容有有效期，过期重新联网校验；设置中集中管理下载画质和存储 | 采纳：详情页状态化单键、系统断点恢复、应用内管理列表、Wi-Fi默认；不采纳DRM过期策略（本站非订阅DRM业务） |
| Netflix 离线下载（公开评测/帮助说明） | “我的下载/下载”独立管理入口；影片与整季剧集不同粒度；按存储与画质管理空间；下载仅应用内可播 | 采纳：应用内离线管理、占用统计、逐条删除/批量清完成、禁止导出公共目录；暂不提供剧集/整季，因为当前数据模型是单帖视频 |
| bilibili 离线缓存（产品说明） | 清晰度选择、缓存列表集中查看、离线播放与管理 | 采纳：缓存当前详情页选中的视频源，管理页集中查看；因解析模型未提供稳定清晰度档位，不伪造“高清/超清”标签，后续有码率元数据再扩展多档 |

参考：
- YouTube Premium 离线观看官方帮助：https://support.google.com/youtube/answer/11977233
- Netflix 离线下载说明（第三方整理）：https://mundobytes.com/zh-CN/%e5%a6%82%e4%bd%95%e4%b8%8b%e8%bd%bd-Netflix-%e5%89%a7%e9%9b%86%e5%92%8c%e7%94%b5%e5%bd%b1%e4%bb%a5%e4%be%bf%e7%a6%bb%e7%ba%bf%e8%a7%82%e7%9c%8b/
- bilibili缓存说明（第三方整理）：https://m.bilibili.com/opus/302087362287564666

## 2. 鸿蒙API依据

- `@ohos.multimedia.media` AVDownloaderManager，API26.0.0起，Stage模型。官方接口包括 `createAVDownloaderManager/addAVDownloadTask/pauseDownloadTask/resumeDownloadTask/removeDownloadTask/getTaskStatus/getTaskProgress/getTaskCacheDirectory/onStatusChange/onProgressChange/allowsCellularAccess/setRequestTimeout`。状态字符串：init/queued/running/completed/paused/removing/error。
- 官方明确：默认仅Wi-Fi；`allowsCellularAccess(true)`才允许蜂窝；暂停保留已下载数据，可断点续传；系统缓存目录可能因配额/空间/用户操作被清理，完成后应及时移动到应用持久化目录。
- `media.createMediaSourceWithDirectory(path)` API26：用离线目录创建MediaSource；AVPlayer `setMediaSource(src)` 可从该源播放。
- `deviceInfo.sdkApiVersion`：API20~25无AVDownloaderManager，不触碰符号，安全降级。
- 文件路径使用`context.filesDir/videos`，不硬编码沙箱绝对路径；内存态/任务JSON放该目录；图像文本离线缓存继续由现有OfflineService负责，二者管理入口分开。

官方参考：
- https://developer.huawei.com/consumer/cn/doc/harmonyOS-references/arkts-apis-media-avdownloadermanager
- 本地 `devecocli docs read .../Interface_AVDownloaderManager/arkts-apis-media-avdownloadermanager` 已核对全部方法/约束。
- 应用文件目录/上传下载优化：https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/app-sandbox-directory
- 后台任务合理使用：https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-use-of-background-tasks

## 3. 新架构

### 3.1 数据与状态机

`VideoDownload`：itemId/url/title/taskId/dir/cache/status/progress/size/speedBps/error/时间戳/采样。持久化到`filesDir/videos/tasks.json`与`settings.json`。状态：

```
queued ──提交──> running ──completed──> 复制持久目录 ──> completed
                    │  │
                    │  └─error──> failed ──retry──> queued
                    └─pause──> paused ──resume──> running
queued/paused/failed/completed ──remove──> 删除目录/任务
```

- `downloadRev`单调递增 + AppStorage键发布进度/状态；任务事件主驱动，1000ms轮询兜底与估算缓存字节速度。
- 系统taskId统一转字符串；已完成条目清空taskId，避免新管理器从1重新递增时与旧任务碰撞（真机已实际发现并修复）。
- 提交任务时设置submittingItemId，兼顾部分Beta NAPI在`addAVDownloadTask()`返回前同步发出初始状态回调的情况。
- `recover()`重启后校验completed目录存在且非空并回填磁盘大小；失效运行任务重新入队；旧版无URL的失败任务自动清理；旧版已完成目录继续可用。
- 保存到暂存目录`.staging-id-time`→校验字节>0→替换目标`videos/<safeId>`→释放系统任务与重复缓存；失败保留明确failed态可重试。
- 目录安全：itemId白名单为字母数字下划线连字符；删除只允许root/videos下自有路径。

### 3.2 队列、网络、空间

- 应用级串行队列，同时只提交一个running；其他显示“排队等待”。节省蜂窝流量、存储IO和功耗。
- 默认`wifiOnly=true`并写入`manager.allowsCellularAccess(false)`；用户在设置页显式关闭后持久化并调用true。系统在蜂窝且仅Wi-Fi时立即报错，界面提示“请检查网络，或连接 Wi-Fi 后重试”。
- 最多20条；软上限2GB，达限拒绝新入队并提示清理；完成显示实际MB/GB，运行显示已缓存大小/平均速度。
- `setRequestTimeout(30000)`；所有manager调用异常隔离；`remove()`先删系统任务再删自有持久目录；`clearCompleted()`批量清理；`retry()`重排同URL任务。

### 3.3 与播放器/详情/设置整合

- `SiteConfig.DOWNLOAD_ENABLED=true`；不再导出文件，删除原`exportVideo/mergedPath/captureKey`等导出/解密路径；离线库仅沙箱内使用，卸载/清数据一并删除。
- 详情页主操作变状态感知：`缓存到本机`→`下载中xx%`→`已暂停/失败...`；点击running暂停、paused继续、failed重试、completed直接离线播放；旧系统显示“离线视频需 HarmonyOS 7”并说明图文缓存仍可用。
- 设置页只保留“离线视频管理”摘要入口，点击进入独立子页 `OfflineVideoPage`：仅 Wi-Fi 开关、任务行标题/状态/进度条、暂停/继续/重试/取消/删除、清除已完成。设置页移除图文离线缓存管理入口（收藏后默认自动缓存图文）。
- `PlayerParams.videoDir`已接通：Detail取`VideoDownloadService.playlistOf(itemId)`，PlayerPage传给Engine；PlayerEngine 用 `LocalMediaServer` 在 127.0.0.1 提供改写后的 m3u8/本地分片/本地密钥，AVPlayer 按普通 HLS 播放。`createMediaSourceWithDirectory` 仅保留为兼容分支；旧设备明确回退联网播放。在线播放路径不变。

## 4. 实机验证（Mate 60 Pro API26 debug）

- 启动：`[VDL] manager ready wifiOnly=true`；设置页“离线视频”分区、摘要、仅 Wi-Fi 开关与任务行正常。
- **网络权限（已修复）**：模块只声明 INTERNET/VIBRATE 时，系统下载器 `NetworkUtils::DetectNetworkType` 报 `GetDefaultNet failed, ret: 201`，随后 `Start failed: network not available`，任务在 `queued` 后立即 `error`。加入 `ohos.permission.GET_NETWORK_INFO`（normal，安装时授予）后，`IsNetworkAllowDownload` 能正确读到网络类型，任务进入 `running`。
- **签名地址过期（已修复）**：详情页 HTML 走 HTTP 缓存（含 ETag/304 复用），缓存内的 m3u8 签名可能已过期；服务端返回 HTTP 400、`X-Auth-Code: 4`，下载器报 `errorCode=-18`。现 `/archives/` 详情请求绕过页面缓存；失败任务重试前重新拉取详情刷新任务 URL。
- **真实下载（已通过）**：真机完整下载 408.4MB 与 657.5MB 两条 HLS 视频；缓存结构为 `<root>/1/<hash>.m3u8 + <hash>N.ts`，完成后复制到 `filesDir/videos/<id>`，AES-128 密钥 16 字节写入 `crypt.key`。
- **离线播放（已通过）**：`createMediaSourceWithDirectory(缓存目录)` 在 Beta1 被 HiPlayer 以 `HandleFileUrl: SetSource error: GetRealPath error` 拒绝；`fd://` + APPLICATION_M3U8 可读播放列表，但 `file://` 分片被 HLS 栈以 client error 3 拒绝。最终实现 `LocalMediaServer`：127.0.0.1 随机端口提供改写后的 m3u8（分片→本地文件、密钥→本地 `crypt.key`），AVPlayer 按普通 HLS 播放。真机分片连续请求并实际播放，进度随分片推进；分片与密钥均不出网。
- **未验证/限制**：API20~25 旧设备未实跑；工具链仍为 Beta1 SDK/alpha CLI；旧离线条目若缺密钥或缓存被系统清理，需要重新下载。

## 5. 检查与后续

- `devecocli check arkts`：exit0，54 文件 0 error / 7 warning（均为已声明 INTERNET、VIBRATE 权限的静态提醒）。
- `npm run check`：exit0；source contracts 39 项（含下载状态机、产品入口、离线播放）全部通过。
- 仍未发包、未提交；API20~25 兼容分支与正式 Release 工具链仍需后续验证；可后续增加清晰度枚举（需解析层提供码率/分辨率）与下载完成通知（需通知权限与用户授权）。
