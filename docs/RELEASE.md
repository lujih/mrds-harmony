# 发布流程（GitHub Releases）

> 公开仓库：<https://github.com/lujih/mrds-harmony>。目标基线：HarmonyOS 7 / API 26.0.0。正式签名材料只保存在受保护的本地/密钥管理系统，不进 Git、不进构建缓存/Release。

## 1. 版本身份

- 版本真源是 `MrdsApp/AppScope/app.json5` 的 `versionName` / `versionCode`；`SiteConfig.APP_VERSION`、`package.json.version` 与根 `version.json` 必须同步。
- **每个对外交付的新 HAP 必须递增 `versionCode`**；GitHub Release tag 使用 `v` + 语义化 `versionName`（如 `v1.7.1`），与 API 更新检查的严格 `vMAJOR.MINOR.PATCH` 一致。草稿/预发布不会被应用提示为更新。
- 同一 versionCode/versionName 不得对应不同摘要的产物；已发布 tag/资产不再替换。破坏性变化需在 CHANGELOG/Release Notes 说明。

当前公开版本：**v1.7.1 / versionCode 1000024**（v1.7.0 / 1000023 是首个公开开源版本，资产保持不可变）。

## 2. 准备签名配置

- 克隆源码后复制 `MrdsApp/build-profile.example.json5` 为 `MrdsApp/build-profile.json5`（已忽略）。
- 用 DevEco Studio 打开 `MrdsApp` 配置自己的调试/发布证书，或在受保护环境生成签名配置。不要提交证书、p12/p7b/私钥、加密口令或本机绝对路径。
- 当前公开 HAP 为 **release 模式** 构建（manifest `debug=false`, `buildMode=release`），由维护者本地**调试证书**签名并通过 `hap-sign-tool verify-app` 校验。它仅适用于已注册调试设备；其他设备请自行重签。DevEco/官方 hap-sign-tool 可生成自己的签名；升级时必须保持签名一致。
- `entry`、`ui_video`、`ui_base` 的 release 混淆开关当前均为 `false`（见各 `build-profile.json5` 与 `obfuscation-rules.txt`）。开启混淆属于独立发布决策，必须回归 ArkUI/路由/反射/JSON/NAPI；未开启时不得宣称已混淆加固。

## 3. 构建与本地 dist

```powershell
cd mrds-harmony/MrdsApp
devecocli check arkts          # error 必须为 0；warning 记录对比
devecocli build clean
devecocli build --build-mode release --signing-config <YOUR_CONFIG_NAME>
# 调试本地（不要发布成正式包）
devecocli build                # 默认 debug
```

仓库脚本：

```powershell
# Windows / PowerShell：环境需能调用 devecocli；显式指定非 default 的签名配置
.\scripts\release.ps1 -SigningConfig <YOUR_RELEASE_CERT_CONFIG>
# Linux/macOS
SIGNING_CONFIG=<YOUR_RELEASE_CERT_CONFIG> bash scripts/release.sh
```

- 脚本强制 `--build-mode release --signing-config`；不传/传 `default` 会失败，不更新 `dist`。
- `scripts/gen_dist.mjs` 读取实际 HAP `module.json`，仅当 `debug=false`、`buildMode=release` 且 versionCode/versionName 与 `AppScope/app.json5` 一致时继续。
- 生成 `dist/`：`mrds-<version>.hap`、`mrds-latest.hap`（同一内容）、`SHA256SUMS`、`release-notes.txt`、`version.json`、`download.html`；下载 URL 默认 `https://github.com/lujih/mrds-harmony/releases/latest/download/mrds-latest.hap`。
- `gen_dist.mjs` 同时回写根 `version.json`（versionCode/versionName/url/notes/sha256/sizeMb/releasedAt/sourceTag/buildMode/API/compile SDK）。根 `version.json` 是**当前发行元数据**；旧客户端/工具可按 `releases/latest/download/version.json` 读取。新客户端直接读 GitHub Releases API，不依赖此文件。
- 本地仍可用 `devecocli build` 出 debug 包，但不要上传公开 Release，不写入 `dist/`。

## 4. 发布到 GitHub Releases

当前版本手工发布（可重复）：

1. 确认干净源码树、测试通过，提交并打不可变 tag：`git tag -a v1.7.1 -m "v1.7.1"`，推送 `main` 与 tag。
2. 在 GitHub 创建同 tag 的正式、非草稿、非预发布 Release，标题 `v1.7.1 · 更新检查状态刷新修复`，正文与 `CHANGELOG.md` 对应当前版本（更新说明会由 API 返回并在应用内展示）。
3. 上传固定资产：

| 资产 | 来源 |
| --- | --- |
| `mrds-1.7.1.hap` | `dist/mrds-1.7.1.hap`（release 模式、开发者证书签名） |
| `mrds-latest.hap` | `dist/mrds-latest.hap`（同一文件） |
| `version.json` | `dist/version.json` |
| `SHA256SUMS` | `dist/SHA256SUMS` |
| `release-notes.txt` | `dist/release-notes.txt` |
| `LICENSE` | 仓库根 GPL-3.0 原文 |
| `THIRD-PARTY-NOTICES.md` | 第三方 ISC/参考声明 |

4. 校验 GitHub API `releases/latest` 返回：`tag_name=v1.7.1`、`draft=false`、`prerelease=false`、assets 含完整上传的 `.hap`（`digest` 的 `sha256:` 与本地一致）、`version.json`/SHA256SUMS 一致。
5. 用带 release 模式包和旧版的客户端分别验证“已是最新/发现新版本/打开 Release 页面”。应用不直接下载或静默安装，只打开规范化的 `https://github.com/lujih/mrds-harmony/releases/tag/v1.7.1`。

> **Release 正文格式**：应用内「检查更新」弹窗直接显示 GitHub Release 的 `body` 为系统纯文本对话框（不渲染 Markdown）。正文请使用简短中文纯文本/• 列表，不要使用 `##`、反引号、粗体、Markdown 表格或超长段落；下载文件名、大小与 SHA-256 会自动附加在弹窗末尾，无需在正文重复。真实测试中 v1.7.1 的正文曾因包含 Markdown 标记显示不佳，随后改为纯文本。

`gh` 未安装时可用 GitHub REST API（`POST /repos/lujih/mrds-harmony/releases` 与上传资产 `uploads.github.com/.../releases/{id}/assets?name=...`）；凭据从 `GITHUB_TOKEN`/本地凭据管理器注入，**不要写入仓库或日志**。

## 5. 当前与上一个公开发行版本

| 版本 | versionCode | HAP 大小/字节 | SHA-256 |
| --- | --- | --- | --- |
| **v1.7.1（最新）** | 1000024 | 0.97 MB / 1,016,697 | `abf85dbd3df43e62e09dfa6f8e42237a938e69aaa40364c9ad04d8155f3a41d8` |
| v1.7.0（首个开源版本） | 1000023 | 0.97 MB / 1,017,229 | `6d26f04cbd0879438ff0be9cd7985a752c1a31678fb1a392921c719fdbc736bf` |

- 当前 manifest：`versionName=1.7.1, versionCode=1000024, debug=false, buildMode=release, minAPIVersion=targetAPIVersion=260000026, compileSdkVersion=26.0.1.120, apiReleaseType=Beta1`；v1.7.0 同工具链。
- 权限：`ohos.permission.INTERNET`、`ohos.permission.VIBRATE`
- 签名配置：本地 `debugKey` 证书，验签成功；profile 为 debug 类型（仅已注册调试设备）。公开包不声称是正式应用市场签名。

## 6. 安全与回滚

- 发布失败或需要回滚：撤回/标记 Release；恢复到上一已知良好 tag/资产，不覆盖旧摘要；应用内只会提示更高版本号，回滚需发布一个递增 versionCode 的修复版或指导用户安装旧包。
- 私钥泄露：吊销证书、立即撤销/重新签名发布并通知用户；不要只改 README。
- debug 构建/未签名/不匹配摘要永远不得写入 `dist/` 或作为 release 资产。
