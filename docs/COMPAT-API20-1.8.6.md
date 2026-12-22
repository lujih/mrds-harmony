# v1.8.6 向下兼容整改记录（本地未发布）

> 日期：2026-12-18；本地版本1.8.6 / 1000031，未提交、未推送、未发布。  
> 用户决策：向下兼容旧设备；不配置正式发布证书/profile、不产出商店签名包（应用不进应用商店，保持调试证书签名的自发行 HAP）；其余审查建议按可行性整改。

## 1. 兼容基线选择

- 原：compatibleSdkVersion=`26.0.0`，minAPI=260000026，仅API26可安装。
- 新：`MrdsApp/build-profile.json5` → `compatibleSdkVersion: "6.0.0(20)"`，targetSdkVersion仍显式`'26.0.0'`。
- 选择API20的原因：项目核心UI框架@kit.UIDesignKit的HdsTabs、HdsSnackBar从6.0.0(20)提供；HdsNavigation从18提供。继续低于20将缺少当前整页HDS容器/SnackBar，需要重写整体导航框架，超出稳定整改范围。故当前最低正式兼容基线定为 **HarmonyOS 6.0.0 / API20**。
- 新debug构建 manifest实测：`versionName=1.8.6, versionCode=1000031, minAPIVersion=60000020, targetAPIVersion=260000026, compileSdkVersion=26.0.1.120, debug=true`。证明安装下限已从API26降到API20，目标仍26。
- 签名策略按用户明确决定：不申请/不配置AGC正式证书、不生成商店包；发布只使用现有debugKey调试证书签名的独立HAP，仅适合自发行/已注册设备，不宣称可上架。

## 2. API分级与旧设备降级

| API/能力 | 起始版本 | 适配 |
| --- | --- | --- |
| HdsNavigation / HdsNavDestination | API18/20 | 保留；全局主题/页面仍可使用 |
| HdsTabs 基础、HdsSnackBar | API20 | API20+使用；feeds仍保留 |
| HdsTabs.barFloatingStyle、hdsMaterial | API23（6.1.0） | `MaterialPolicy.isHdsFloatingMaterialSupported()` 用`deviceInfo.sdkApiVersion >= 23`判断；Index分两条构建分支：API23+使用原IMMERSIVE+ADAPTIVE悬浮玻璃材质；API20~22调用基础HdsTabs（无barFloatingStyle/hdsMaterial），降级为普通HDS底部页签布局 |
| uiMaterial.isImmersiveMaterialSupported/getGlobalMaterialLevel/new Material | API26 | MaterialPolicy先判`deviceInfo.sdkApiVersion < 26`，旧系统直接false，绝不调用uiMaterial符号；`logStatus`仅支持时查询global level；设置Toggle旧系统保留品牌色自绘开关 |
| media.createAVDownloaderManager / AVDownloaderManager | API26 | VideoDownloadService.init先判`sdkApiVersion <26`，旧系统直接记录降级并无任务返回，不触碰符号；且当前DOWNLOAD_ENABLED=false，离线下载UI默认隐藏。其它播放、搜索、缓存、更新不依赖该API |
| display.getBrightnessInfo().brightnessPosition | API22/26字段 | PlayerPage读取前判`sdkApiVersion <22`返回null；API22~25读取可能无brightnessPosition也返回null。旧系统无缓存时进入播放页不再强制把窗口亮度设50%，保持跟随系统直到用户手势；手势仍可正常setWindowBrightness缓存/退出-1 |
| AVVolumePanel、AVPlayer、setSpeed、窗口亮度/常亮、Http/Preferences/文件/加密等 | API≤20或已有基础能力 | 保留现有实现；兼容编译通过 |

补充：移除LightChrome中未被调用的旧hdsMaterial辅助函数，避免API20~22模块加载时触碰缺少的hdsMaterial命名空间。

## 3. 验证结果与本轮边界

### 已验证

- `devecocli check arkts`：exit0，53文件，0 error / 9 warning（仅原有权限静态提醒）。
- `npm run check`：exit0；source contracts增至**36项**，新增API20兼容基线、HDS/材质/AVDownloader/亮度降级守卫契约；Node测试通过。
- 降级compatible后执行debug构建成功；manifest确认minAPI=60000020/targetAPI=260000026。
- API26 Mate 60 Pro安装该debug包冷启动成功：日志 `[MrdsMaterial] immersiveSupported=true hdsFloatingSupported=true globalLevel=1 appMetadata=enable`，底部HDS玻璃页签截图正常，说明API26分支在新构建中未回退。

### 尚未验证/环境阻塞

- 当前无API20~25真机或已启动模拟器；可用模拟器全部API26。旧系统分支只完成编译、条件守卫和源码审查，**未实际在API20~22或API23~25设备运行**。正式宣称旧设备兼容前仍需API20/21/23至少各一台真机或云调试完成启动、首页、搜索、详情、播放器亮度手势、设置Toggle、离线入口降级回归。
- 工具链升级：当前Studio26.0.1.290/SDK26.0.1.120 Beta1/CLI1.3.14-alpha。`npm view @deveco/deveco-cli dist-tags`显示latest=1.3.14-alpha、stable=1.3.1-stable（更旧）；`devecocli update --check`不支持。本会话没有可用的正式Release SDK/CLI包，故无法安全升级工具链，需在有正式Release安装包的维护环境完成。
- 性能/功耗profiler：尝试 `devecocli profiler record app-launch`，工具拒绝：`requires Command Line Tools, but DevEco Studio was detected`，本环境未配置独立CLT路径/DEVECO_CLI_CLT_PATH，故未产出profiler报告；没有伪造性能数据。
- 仍为debug构建验证，未发新包。
