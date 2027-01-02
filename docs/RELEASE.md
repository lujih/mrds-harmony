# 发布流程（GitHub Releases）

> 公开仓库：<https://github.com/lujih/mrds-harmony>。目标基线：HarmonyOS 7 / API 26.0.0；最低兼容：HarmonyOS 6.0.0（API 20，`compatibleSdkVersion 6.0.0(20)`）。正式签名材料只保存在受保护的本地/密钥管理系统，不进 Git、不进构建缓存/Release。

## 1. 版本身份

- 版本真源是 `MrdsApp/AppScope/app.json5` 的 `versionName` / `versionCode`；`SiteConfig.APP_VERSION`、`package.json.version` 与根 `version.json` 必须同步。
- **每个对外交付的新 HAP 必须递增 `versionCode`**；GitHub Release tag 使用 `v` + 语义化 `versionName`（如 `v1.8.0`），与 API 更新检查的严格 `vMAJOR.MINOR.PATCH` 一致。草稿/预发布不会被应用提示为更新。
- 同一 versionCode/versionName 不得对应不同摘要的产物；已发布 tag 与正式 HAP 不再替换。破坏性变化需在 CHANGELOG/Release Notes 说明。

当前公开版本：**v1.9.4 / versionCode 1000041**。历史 `v1.9.3 / 1000040`（离线视频下载受权限回归影响，建议升级 v1.9.4）、`v1.9.1 / 1000038`、`v1.9.0 / 1000037`、`v1.8.11 / 1000036`、`v1.8.9 / 1000034`、`v1.8.8 / 1000033`、`v1.8.7 / 1000032`、`v1.8.6 / 1000031`、`v1.8.5 / 1000030`、`v1.8.4 / 1000029`、`v1.8.3 / 1000028`、`v1.8.2 / 1000027`、`v1.8.1 / 1000026`、`v1.8.0 / 1000025`、`v1.7.1 / 1000024`、`v1.7.0 / 1000023` 保留各自原归档 HAP，不重新打包。`v1.9.2 / 1000039` 曾发布后因在线播放问题撤包，Release 无 HAP 资产、不提供下载；v1.8.10 未发布。

## 2. 准备签名配置

- 克隆源码后复制 `MrdsApp/build-profile.example.json5` 为 `MrdsApp/build-profile.json5`（已忽略）。
- 用 DevEco Studio 打开 `MrdsApp` 配置自己的调试/发布证书，或在受保护环境生成签名配置。不要提交证书、p12/p7b/私钥、加密口令或本机绝对路径。
- 当前公开 HAP 为 **release 模式** 构建（manifest `debug=false`, `buildMode=release`），由维护者本地**调试证书**签名并通过 `hap-sign-tool verify-app` 校验。它仅适用于已注册调试设备；其他设备请自行重签。升级时必须保持签名一致。
- v1.8.0 起构建仅包含 `entry`，其 release 混淆开关仍为 `false`（见 `entry/build-profile.json5` 与 `obfuscation-rules.txt`；旧 vendor 已删除）。开启混淆属于独立发布决策，必须回归 ArkUI/路由/反射/JSON/NAPI；未开启时不得宣称已混淆加固。

## 3. 构建与本地 dist

```powershell
cd mrds-harmony/MrdsApp
devecocli check arkts          # error 必须为 0；warning 记录对比
devecocli build clean
devecocli build --build-mode release --signing-config <YOUR_CONFIG_NAME>
# 调试本地（不要发布成正式包）
devecocli build                # 默认 debug
```

仓库脚本（注意：签名配置若为维护者本机 `default` 调试证书，使用下方 gen_dist 手动构建；release.ps1/sh 会拒绝 default 配置）：

```powershell
# Windows / PowerShell：环境需能调用 devecocli；显式指定非 default 的签名配置
.\scripts\release.ps1 -SigningConfig <YOUR_RELEASE_CERT_CONFIG>
# Linux/macOS
SIGNING_CONFIG=<YOUR_RELEASE_CERT_CONFIG> bash scripts/release.sh
```

- `scripts/gen_dist.mjs` 读取实际 HAP `module.json`，仅当 `debug=false`、`buildMode=release` 且 versionCode/versionName 与 `AppScope/app.json5` 一致时继续。
- 生成 `dist/Mrds-HarmonyOS-<version>.hap`（**唯一应上传到 GitHub Release 的资产**）；同时在本地生成 `dist/version.json`、`SHA256SUMS`、`release-notes.txt`、`download.html` 用于校验/存档，这些元数据**不上传为 Release 附件**。
- 下载 URL 默认 `https://github.com/lujih/mrds-harmony/releases/download/v<version>/Mrds-HarmonyOS-<version>.hap`；不再生成或使用 `mrds-latest.hap` 固定别名。
- `gen_dist.mjs` 同时回写根 `version.json`（versionCode/versionName/url/notes/sha256/sizeMb/releasedAt/sourceTag/buildMode/API/compile SDK）。根 `version.json` 是源码仓库内的发行元数据；新客户端直接读 GitHub Releases API，不需要 Release 附件里的 version.json。
- 本地仍可用 `devecocli build` 出 debug 包，但不要上传公开 Release，不写入 `dist/`。

## 4. 发布到 GitHub Releases（Bika 单资产风格）

参考 [Bika-HarmonyOS v1.5.4](https://github.com/LoMoCatAp/Bika-HarmonyOS/releases/tag/v1.5.4)：**Release 页面只上传一个版本化 HAP 文件，标题为 `v版本 · 中文特性摘要`，正文是简短纯文本功能要点**。不放 `mrds-latest.hap`、`version.json`、`SHA256SUMS`、`release-notes.txt`、`LICENSE`、`THIRD-PARTY-NOTICES.md` 等额外附件；许可文本随源码仓库/tag 提供，应用内弹窗会自动附加资产名、大小、SHA-256。

发布步骤（手工可重复）：

1. 确认测试通过、工作树对应提交已整理；提交并打不可变 annotated tag `v1.8.4`，推送 `main` 与 tag。
2. 在 GitHub 创建同 tag 的正式、非草稿、非预发布 Release，标题 `v1.8.4 · 独立音量路线与体验修复`，正文用短纯文本 `- ` 列表（应用内纯文本弹窗直接展示）。
3. **只上传一个资产**：

| 资产 | 来源 |
| --- | --- |
| `Mrds-HarmonyOS-1.8.4.hap` | `dist/Mrds-HarmonyOS-1.8.4.hap`（release 模式、开发者调试证书签名） |

4. 校验 GitHub API `releases/latest`：`tag_name=v1.8.4`、`draft=false`、`prerelease=false`、`assets.length=1` 且唯一资产名/大小/`sha256:` digest 与本地一致；匿名下载该 URL 后 SHA-256 一致。根 `version.json` 的 `url` 指向同一版本化资产。
5. 用 release HAP 在真机检查更新，确认显示“当前已是最新版本 v1.8.4”；旧版升级路径由更新检查 API 选择唯一 `.hap` 资产，不依赖额外元数据附件。

> **Release 页面/正文格式**：一个 HAP、短标题、简短中文纯文本 `-` 功能列表；不要 Markdown 标题/反引号/表格/大段安装签名说明塞进正文。签名限制在 README、源码许可与必要提示中说明；应用内弹窗自动展示资产 SHA 摘要。
>
> **历史页面清理**：v1.7.0/v1.7.1 初期曾上传 7 个附件，后续为与 Bika 对齐，删除其别名 HAP、version.json、SHA256SUMS、release-notes.txt、LICENSE、THIRD-PARTY-NOTICES.md，仅保留原归档 `mrds-1.7.0.hap` / `mrds-1.7.1.hap`。旧文档中 `releases/latest/download/mrds-latest.hap` 或旧附件 URL 不再有效；正式下载统一使用各 tag 的版本化 HAP。

`gh` 未安装时可用 GitHub REST API（`POST /repos/lujih/mrds-harmony/releases` 与上传资产 `uploads.github.com/.../releases/{id}/assets?name=...`）；凭据从 `GITHUB_TOKEN`/本地凭据管理器注入，**不要写入仓库或日志**。

## 5. 公开发行版本事实

| 版本 | versionCode | Release 唯一 HAP | 大小/字节 | SHA-256 |
| --- | --- | --- | --- | --- |
| **v1.9.4（最新）** | 1000041 | `Mrds-HarmonyOS-1.9.4.hap` | 1.28 MB / 1,346,619 | `afa4fb28fe8239bf9be81ed4dbe7ee902b7daeb90ce7fc774cf911e0bbed6b02` |
| v1.9.3（离线下载受权限回归影响，建议升级 v1.9.4） | 1000040 | `Mrds-HarmonyOS-1.9.3.hap` | 1.28 MB / 1,346,770 | `223600f112a93536ca17b92d11e1f1d146d6e79f307ceadeccaa7966c6acdb7d` |
| v1.9.1 | 1000038 | `Mrds-HarmonyOS-1.9.1.hap` | 1.23 MB / 1,289,246 | `71db0686a17ad55ea8c44728d8ecf48404c2c50ebe1d7f2efb6c8a3f33587451` |
| v1.9.0 | 1000037 | `Mrds-HarmonyOS-1.9.0.hap` | 1.21 MB / 1,264,982 | `f0ae08661f958176ef50b8b4e0121408989dc89cbbb09950db0c721716db1bc8` |
| v1.8.11 | 1000036 | `Mrds-HarmonyOS-1.8.11.hap` | 1.08 MB / 1,129,961 | `64e32bb0aa84338e83e2463c4312bd42f864b9bb58b4708b67debb8414c31eea` |
| v1.8.9 | 1000034 | `Mrds-HarmonyOS-1.8.9.hap` | 1.02 MB / 1,064,870 | `2807cac177f4451b6b245e701ca5791e5903679dec7c374bfd17265fedf9723b` |
| v1.8.8 | 1000033 | `Mrds-HarmonyOS-1.8.8.hap` | 1.01 MB / 1,060,275 | `9eb8ddd9bde9a3839420b54bc99c12585cc21810628219f245ac49a6a3fb2259` |
| v1.8.7 | 1000032 | `Mrds-HarmonyOS-1.8.7.hap` | 0.99 MB / 1,041,192 | `dbe5e250db3451f6cf0b66feb3e9c4ac30404803819f053997e0506a33a8786f` |
| v1.8.6 | 1000031 | `Mrds-HarmonyOS-1.8.6.hap` | 1.00 MB / 1,044,545 | `0a831302265b8c0868ecd62ad1c45a0e3f83409eaebf30801982806b84abb001` |
| v1.8.5 | 1000030 | `Mrds-HarmonyOS-1.8.5.hap` | 0.95 MB / 997,370 | `9c35e733b7a50b5951767069d1ca38c5d2a5238635c671e3ade57133894631c7` |
| v1.8.4 | 1000029 | `Mrds-HarmonyOS-1.8.4.hap` | 0.95 MB / 992,638 | `0b9557b7567cfcc968c7f08639ace44a9c849980e64a13a0bcf9e26cdbe1596e` |
| v1.8.3 | 1000028 | `Mrds-HarmonyOS-1.8.3.hap` | 0.95 MB / 993,384 | `d8f3bf768dd2ef58b8b1bfda9bc1224b9c8d9050e8d754276a56e02161fe39f8` |
| v1.8.2 | 1000027 | `Mrds-HarmonyOS-1.8.2.hap` | 0.94 MB / 987,100 | `93cfd9f59795bde18db945ec2beb165fd86a3e9162796f57e40c081e911f1330` |
| v1.8.1 | 1000026 | `Mrds-HarmonyOS-1.8.1.hap` | 0.94 MB / 984,931 | `f5b9354d6e73edf4a6db7f9d101d1242b727a7ed477a6ea8fdd15e6d845cd86d` |
| v1.8.0 | 1000025 | `Mrds-HarmonyOS-1.8.0.hap` | 0.94 MB / 982,649 | `9ab5f1122c63c3e9aea00e83e997177a6bd801f93ffe482f71f786398a5f5b99` |
| v1.7.1 | 1000024 | `mrds-1.7.1.hap` | 0.97 MB / 1,016,697 | `abf85dbd3df43e62e09dfa6f8e42237a938e69aaa40364c9ad04d8155f3a41d8` |
| v1.7.0 | 1000023 | `mrds-1.7.0.hap` | 0.97 MB / 1,017,229 | `6d26f04cbd0879438ff0be9cd7985a752c1a31678fb1a392921c719fdbc736bf` |

- v1.9.4 manifest：`versionName=1.9.4, versionCode=1000041, debug=false, buildMode=release, minAPIVersion=60000020, targetAPIVersion=260000026, compileSdkVersion=26.0.1.130, apiReleaseType=Release`。
- v1.9.3 manifest：`versionName=1.9.3, versionCode=1000040, debug=false, buildMode=release, minAPIVersion=60000020, targetAPIVersion=260000026, compileSdkVersion=26.0.1.130, apiReleaseType=Release`。
- v1.9.2（1000039）已撤包：Release 页面保留撤包说明、无 HAP 资产，不计入正在维护的发布事实；其在线播放问题在 v1.9.3 中修复。
- v1.9.1 manifest：`versionName=1.9.1, versionCode=1000038, debug=false, buildMode=release, minAPIVersion=60000020, targetAPIVersion=260000026, compileSdkVersion=26.0.1.130, apiReleaseType=Release`。
- v1.9.0 manifest：`versionName=1.9.0, versionCode=1000037, debug=false, buildMode=release, minAPIVersion=60000020, targetAPIVersion=260000026, compileSdkVersion=26.0.1.130, apiReleaseType=Release`。
- v1.8.11 manifest：`versionName=1.8.11, versionCode=1000036, debug=false, buildMode=release, minAPIVersion=60000020, targetAPIVersion=260000026, compileSdkVersion=26.0.1.130, apiReleaseType=Release`。
- v1.8.9 manifest：`versionName=1.8.9, versionCode=1000034, debug=false, buildMode=release, minAPIVersion=60000020, targetAPIVersion=260000026, compileSdkVersion=26.0.1.130, apiReleaseType=Release`。
- v1.8.8 manifest：`versionName=1.8.8, versionCode=1000033, debug=false, buildMode=release, minAPIVersion=60000020, targetAPIVersion=260000026, compileSdkVersion=26.0.1.120, apiReleaseType=Beta1`。
- v1.8.7 manifest：`versionName=1.8.7, versionCode=1000032, debug=false, buildMode=release, minAPIVersion=60000020, targetAPIVersion=260000026, compileSdkVersion=26.0.1.120, apiReleaseType=Beta1`。
- v1.8.6 manifest：`versionName=1.8.6, versionCode=1000031, debug=false, buildMode=release, minAPIVersion=60000020, targetAPIVersion=260000026, compileSdkVersion=26.0.1.120, apiReleaseType=Beta1`。
- v1.8.5 manifest：`versionName=1.8.5, versionCode=1000030, debug=false, buildMode=release, minAPIVersion=targetAPIVersion=260000026, compileSdkVersion=26.0.1.120, apiReleaseType=Beta1`。
- v1.8.4 manifest：`versionName=1.8.4, versionCode=1000029, debug=false, buildMode=release, minAPIVersion=targetAPIVersion=260000026, compileSdkVersion=26.0.1.120, apiReleaseType=Beta1`。
- 权限：`ohos.permission.INTERNET`、`ohos.permission.GET_NETWORK_INFO`（仅用于系统下载器识别当前网络类型，支持「仅 Wi-Fi 下载」策略）、`ohos.permission.VIBRATE`、`ohos.permission.PRIVACY_WINDOW`（仅在直接上滑进入多任务或切到后台期间临时开启系统隐私保护，回到前台立即关闭）。
- 签名配置：本地 `debugKey` 证书，验签成功；profile 为 debug 类型（仅已注册调试设备）。公开包不声称是正式应用市场签名。
- 清理旧附件不改变 v1.7.0/v1.7.1 的归档 HAP 字节/摘要，也不移动旧 tag。

## 6. 安全与回滚

- 发布失败或需要回滚：撤回/标记 Release；恢复到上一已知良好 tag/资产，不覆盖旧摘要；应用内只会提示更高版本号，回滚需发布递增 versionCode 的修复版或指导用户安装旧包。
- 私钥泄露：吊销证书、立即撤销/重新签名发布并通知用户；不要只改 README。
- debug 构建/未签名/不匹配摘要永远不得写入 `dist/` 或作为 release 资产。
