# 工程化与架构

> 已验证清单、设计与质量、架构收尾。

## 10. 已验证清单（真机 HUAWEI Mate 60 Pro / HarmonyOS 7.0.0.111 / API 26）

- [x] API 26 真机安装、冷启动、18+ 首启确认
- [x] 首页 / 频道 / 搜索 / 我的 四个 Tab 切换与数据加载
- [x] 频道宫格 → 频道列表页 → 返回
- [x] 搜索「吃瓜」→ 结果列表
- [x] 详情页：HLS 视频播放（进度、暂停、拖动）、正文图文、图集浏览与关闭
- [x] 收藏 → 按钮变「已收藏」→ 我的收藏列表 → 左滑移除 / 清空
- [x] 浏览历史计数
- [x] 设置：当前线路展示 / 线路测速 / 「立即同步」自动切换内容域名 / 隐私模糊 / 自动播放
- [x] 域名轮换：官方网关 → doorway 剔除 → 通配子域自动恢复
- [x] 图床解密与磁盘缓存（二次进入秒开）
- [x] 沉浸式布局：透明状态栏、内容延伸、避让区动态计算
- [x] 沉浸光感：底部悬浮胶囊页签毛玻璃材质、弹窗系统材质（API 26）
- [x] 全屏播放器：手势（双击 ±10s / 横滑进度 / 竖滑亮度音量 / 长按 2x）、倍速、画面适配、旋转、锁定
- [x] 播放器稳定性：HLS 失败自动重试、完成后重播、断点续播、常亮与音频焦点打断

## 13. 工程化与质量（P0）

### 13.1 版本控制

- 仓库根目录 `git init`，基线 `v1.3.2`，之后按语义化版本打 tag；
- `.gitignore` 排除 `**/build/`、`.hvigor/`、`oh_modules/`、`*.hap`、`tmp/`；
- **签名配置不入库**：仓库只保留 `MrdsApp/build-profile.example.json5`，本地 `MrdsApp/build-profile.json5` 被忽略（含证书路径与加密密码）。新环境：复制 example → 填入 `signingConfigs` → `devecocli signature generate`。

### 13.2 CI

```bash
# 本地一键（等同 CI）
bash scripts/ci.sh          # 解析测试 → devecocli check arkts → devecocli build
npm test                    # 只跑解析测试
```

- 本地门禁统一用 `scripts/ci.sh`（解析测试 + `devecocli check arkts` + build）；分发仓库只托管 HAP/JSON，不跑 GitHub Actions；
- 提交前建议本地跑 `scripts/ci.sh`，构建失败即阻断。

### 13.3 解析回归测试

`tests/fixtures/` 保存 5 份真实页面快照（首页 / 频道 / 搜索 / 详情 / 3 条线路中转页），`tests/parse.test.mjs` 用与 `SiteService` 等价的规则断言 16 项：

- 列表：条数、首条字段完整性、封面绝对地址、无广告项；
- 详情：标题、m3u8 地址、`data-xrkllgl` 图集、正文段落；
- 线路页：Base64 解码后 `lineAry` / `backupLine` 后缀提取、主备后缀不同。

站点改版时**测试先红**，而不是用户先发现。站点故意更换域名/图床时，更新 fixtures 即可。

### 13.4 诊断与崩溃监控

- `service/Diag.ets`：按 `2300999/2300060`（连接重置）、`2300028`（超时）、其他分类累计网络失败，另记解析空页、播放失败；
- `HiAppEvent` 订阅 `APP_CRASH` / `APP_FREEZE`，摘要写入本机 preferences；
- 设置页「诊断信息」可查看统计与最近崩溃摘要；数据只存本机，不上传。

![诊断信息](../../MrdsApp/screenshots/p0_diag2.png)

![夜刊首页](../../MrdsApp/screenshots/p0_home2.png)

## 14. 架构收尾（P2）

### 14.1 DomainResolver（线路解析独立模块）

`service/DomainResolver.ets` 从 `SiteService` 抽离：

- 解析官方入口 → 「3 条线路」中转页 → 解码 Base64 → 提取 `lineAry` / `backupLine` 后缀；
- **30 分钟 TTL** 缓存线路，避免每次启动都打网关；
- **熔断**：连续失败 3 次进入 60 秒冷却，期间直接用缓存/静态种子；
- 对外只暴露 `routes()` / `generatedSeeds()` / `probeContent()` / `reportFailure()`；`SiteService` 的请求编排不再关心域名从哪来。

### 14.2 HttpCache（页面缓存 + 条件请求）

`service/HttpCache.ets` + `HttpClient.getPageCached()`：

- 以 **path** 为 key（`/archives/199000/`），域名轮换后同一内容仍命中；
- 保存 ETag / Last-Modified，下次请求带 `If-None-Match` / `If-Modified-Since`，304 直接用本地内容；
- 无验证器时按 maxAge 复用：列表 5 分钟、详情 30 分钟；
- 网络失败时 24 小时内回退缓存，弱网/被拦截也能看已读内容；
- 设置页「清除页面缓存」可查看/清理（真机缓存目录 `haps/entry/cache/http`，实测首页 262KB、详情 180KB 已落盘）。

### 14.3 播放组件（官方 UIVideo）

播放由官方 `@hw-agconnect/ui-video`（源码模块 `ui_video`，依赖 `ui_base`）承担：组件内含 AVPlayer 状态机、进度条、播放/暂停、倍速、锁定、音量亮度手势与横屏全屏。宿主 `pages/PlayerPage.ets` 只负责装 `IVideoData`、断点续播、进度回写、返回拦截与退出清理。完整接线见 [avplayer-checklist.md](../design-history/avplayer-checklist.md)。

历次自研播放层（`PlayerEngine`/`AvController`/`AvPlayerController`+`NativeVideo`/`IjkPlayerController`+`IjkVideo`）均已删除，不再保留引擎替换点。

### 14.4 P2 收尾结果

- 播放器已统一为 `AvPlayerController` + `NativeVideo`（详情内嵌与全屏页共用，含倍速/清晰度/音量/静音/画中画/播控会话）；旧 `PlayerEngine` 抽象已废弃（见 §14.3）；
- 新增 `SiteConfig`：官方入口、镜像、种子、网关、通配单词、图床 key/iv、更新地址集中管理；
- 新增 `UpdateService` + 设置页「检查更新」：读取 `version.json` 对比 versionCode，新版本弹窗跳浏览器下载（不静默安装）；
- 仓库根目录提供 `version.json` 模板，部署到 GitLab raw 地址即可启用更新检查。

内嵌播放器走同一引擎：

![内嵌播放器](../../MrdsApp/screenshots/p2b_inline.png)

更新检查成功路径（用本地 version.json 模拟新版本）：

![检查更新](../../MrdsApp/screenshots/p2b_update_ok.png)


## 12. 截图（API 26 实机）

| 沉浸式首页（内容铺底） | 滚动时内容穿过页签 | 系统材质弹窗 |
| --- | --- | --- |
| ![](../../MrdsApp/screenshots/final2_home.png) | ![](../../MrdsApp/screenshots/final2_scroll.png) | ![](../../MrdsApp/screenshots/immersive_dialog.png) |

| 全屏播放器 | 详情播放 | 设置 |
| --- | --- | --- |
| ![](../../MrdsApp/screenshots/player_speed6.png) | ![](../../MrdsApp/screenshots/immersive_detail.png) | ![](../../MrdsApp/screenshots/api26_settings_final2.png) |
