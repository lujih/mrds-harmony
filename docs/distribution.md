# 分发说明（已迁移）

现行发布流程唯一入口见 [RELEASE.md](RELEASE.md)。本页仅保留历史链接兼容。

- 公开源码与 Release 仓库：<https://github.com/lujih/mrds-harmony>
- 正式发行包由 `devecocli build --build-mode release` 构建，经 `scripts/gen_dist.mjs` 校验 HAP manifest 并生成 dist 资产，再由维护者上传到对应 tag 的 GitHub Release。
- 之前仅托管安装包/元数据的分发仓库已升级为源码+发布仓库；旧 `tmp/update_dist_1611.py` 手工流程废弃。
- 实际公开 v1.7.0 HAP 为 release 模式 + 调试证书签名，非正式商店证书；只适用于已注册设备或自行重签。详见 RELEASE.md。
