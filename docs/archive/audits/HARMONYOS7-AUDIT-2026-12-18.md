# MrdsApp HarmonyOS 7 / API 26 标准化审查报告

> 审查日期：2026-12-18（Asia/Shanghai）  
> 审查对象：`E:\workspace\mrds` 当前本地工作区 v1.8.6 / 1000031（未发布，含沉浸光感适配）及已发布 v1.8.5 / 1000030 归档。  
> 结论：**核心工程目标已对齐 API 26，并完成一轮 API 变更扫描和真机特性验证；但目前只能判定为“部分达到/需补齐证据”，不建议对外宣称已全面通过 HarmonyOS 7 上架标准。**主要缺口是 Release 工具链未确认、缺少低版本/多形态设备全量验证、release 签名仍为调试证书、性能功耗稳定性无量化证据。

## 1. 工程配置

| 项目 | 实测 | 判定 |
| --- | --- | --- |
| `targetSdkVersion` | `MrdsApp/build-profile.json5` products.default 显式 `'26.0.0'` | PASS（满足 API26 目标） |
| `compatibleSdkVersion` | 显式 `"26.0.0"` | 关系满足；意味着只能安装 API26/26.0.0 及以上，不是兼容旧版发行包 |
| `compileSdkVersion` | 产品配置未显式写；由当前工具链使用 `26.0.1.120`、platformVersion `26.0.1`、releaseType `Beta1` | 实际版本≥target，但属 Beta SDK，不能当作 26.0.0 Release 证据 |
| 包 manifest（v1.8.5 最终 release HAP） | compileSdk `26.0.1.120`，min/target `260000026`，debug=false/buildMode=release | 三方关系数值成立；SDK releaseType 为 Beta1 |
| 应用级沉浸光感 metadata | entry `module.json5`：`ohos.arkui.UIMaterial.state=enable` | PASS |
| Stage 模型 | module type entry，UIAbility + routerMap + Stage 模式下运行 | PASS（API 变更 CH2026010615012 的 Stage 约束满足） |
| 模块/三方库 | 仅 entry 模块；运行依赖 `{}`；devDependencies 只有 Hypium/Hamock 测试库；无企业 HAR/集成态 HSP、无自有 C++ | 运行时三方库兼容风险低；测试框架仅用于工程测试 |

**结论：** target26 硬门槛已满足，但不能据此推导“兼容所有旧设备”；当前 compatible26.0.0 把安装范围限定在 API26。

## 2. 开发工具链

| 工具 | 实测 | 判定 |
| --- | --- | --- |
| DevEco Studio | `26.0.1.290` | 高于 26.0.0，IDE 版本较新 |
| 内置 SDK | `D:\DevEco Studio\sdk\default\openharmony\ets\oh-uni-package.json`：apiVersion26、version `26.0.1.120`、platformVersion `26.0.1`、**releaseType `Beta1`** | **未证明为 Release SDK，需升级/切换到正式 Release 并重产包** |
| 构建 manifest | v1.8.5 release HAP `apiReleaseType=Beta1` | 与 Beta SDK 证据一致；不能宣称 Release 工具链验证 |
| 命令行 devecocli | `1.3.14-alpha` | 与 Studio `26.0.1.290` 不是同一版本标识，且为 alpha；**无法证明流水线与 IDE 使用完全同版工具链，按审查框架属于待整改项** |
| Node/npm | Node v26.15.0 / npm 11.21.3 | 仅项目测试/元数据脚本使用，不是鸿蒙 SDK |

**结论：工具链项未通过“同一正式版本”硬要求。** 需要将 DevEco Studio、SDK、Command Line Tools/devecocli 固定到同版官方 Release，清理后重建并核对 manifest releaseType 不再为 Beta。

## 3. API 兼容性与废弃 API

### 3.1 DevEco `check compat` 实际扫描

执行：

```text
devecocli check compat --source-version "HarmonyOS_6.1.0(23)_Release" --target-version "HarmonyOS_26.0.0_Release" --output-path tmp/audit-2026-12-14/compat-23-to-26
```

工具 exit0，输出报告 `apiChange-res74073295.csv`，共 **1562 条命中位置**（是需审阅的 API 变更位置，不等于1562个缺陷）：

| 分类 | 命中数量 | 规则与位置 | 适配判断 |
| --- | ---: | --- | --- |
| 接口定义变更 | 1288 | `CH2026010615012` ArkUI 接口新增仅支持 Stage 模型约束 | 全工程为 Stage 模型，满足 |
| 接口行为变更/默认材质 | 240 | `CH2026032761266` Dialog、Toast、AlphabetIndexer、文本选择菜单默认开启沉浸式系统材质 | 已按默认材质审查：系统 promptAction 与 HdsSnackBar 保留；不额外覆盖背景，项目本地 v1.8.6 又补齐原生 Toggle systemMaterial/GlassPanel 不混叠 |
| UX 视觉布局变更 | 23 | `CH2026032801249` 内置文本组件文本样式优化 | 涉及 Toast、搜索按钮等；v1.8.5/v1.8.6 真机截图检查设置/我的/详情/播放器未发现裁切或不可读；低版本渲染差异未验证 |
| UX 视觉布局变更 | 10 | `CH2026022422576` 阴影模糊半径规格变更 | 命中 AboutPage、PlayerPage、LightChrome、MineTab、PlayerHud、PlayerSettingsSheet 的 shadow；仅视觉参数影响，真机页面正常；未做像素级跨版本差异验收 |
| 接口行为变更/表单热区 | 1 | `CH2026031846233` 表单类触摸热区最小高度变更 | 唯一命中 SettingsPage 原生 Toggle；`hitTestBehavior(None)`，触摸由父整行处理，40+高整行已真机开启/关闭验证 |

全量报告生成成功，未出现扫描失败或编译级不兼容错误。报告仅代表 API23→26.0.0 Release 规则命中；实际构建 SDK 为26.0.1 Beta1，与扫描目标版本并非完全同一 SDK build，因此仍需在正式工具链上复扫。

### 3.2 ArkTS 质量门禁

- 本地 v1.8.6：`devecocli check arkts` exit0，**53 文件，0 error / 9 warning**。
- 9条全部是 SDK 权限调用点提醒：INTERNET×8、VIBRATE×1；两项均已在 module.json5 声明，无未处理异常/deprecated 告警。
- v1.8.5 发布前清理了 62 条可处理告警（异常处理59、deprecated onScroll→onDidScroll 3）。
- `npm run check` 当前本地 exit0，源码契约35项、Node业务测试/播放器选项/更新服务等通过。

### 3.3 旧版本 API 兼容

- 本地 v1.8.6 `MaterialPolicy` 对 `uiMaterial.isImmersiveMaterialSupported()` 做运行时判断，不支持时回退自绘品牌开关；HDS 页签保留官方 ADAPTIVE。该回退分支仅通过代码/契约审查，**未在“不支持沉浸材质”的低算力/低版本真机实际运行验证**。
- 但 compatibleSdkVersion=26.0.0，因此 API<26 设备当前根本无法安装此包；对这部分设备“兼容性”只能判定为不适用/未覆盖，而不能判定通过。

## 4. 设备兼容与全量回归

实测设备/运行证据：

- 已连接真机只有 **HUAWEI Mate 60 Pro，API 26**；v1.8.5 最终 release 包完成起播、步进音量6→7/15、长按2.0×→1.0×等冒烟；v1.8.6 debug 完成沉浸材质能力日志 `immersiveSupported=true globalLevel=1` 和设置页 Toggle 真机开启/关闭。
- `devecocli emulator list` 可见 Mate 90 Pro、Mate X7、MateBook Pro(2in1)、MatePad Pro 13，但全部为 HarmonyOS 7.0.0(26.0.0) 且 **stopped，未运行验证**。
- 未连接任何 HarmonyOS 5/6（API<26）设备，未见云调试记录。
- 历史真机验证主要是针对性功能冒烟/截图：播放器手势、亮度缓存、静音、长按、UI无黑膜、设置开关；不是覆盖全部页面/全部状态/全部设备形态的全量回归。
- 2in1 窗口亮度例外、折叠/平板布局、低算力材质降级、弱网/后台/中断/异常恢复没有完整矩阵证据。

**结论：设备兼容性维度未通过。** 缺少非API26设备（若保留26最低版本，则应按目标范围明确豁免）、折叠/平板/2in1多形态以及全量功能回归；目前不能宣称完成新老设备全量验证。

## 5. 新特性与体验质量

### 5.1 沉浸光感（上一轮讨论）本地实现与证据

- 应用级 enable、target26 已具备。
- `MaterialPolicy` 能力查询/等级日志/安全回退；真机 globalLevel=1（GENTLE 中档）、支持=true。
- 底部 `HdsTabs` 官方 IMMERSIVE+ADAPTIVE 材质，真机玻璃胶囊正常。
- 设置页原生 Toggle systemMaterial：真机深透玻璃轨道、朱砂橙选中态，整行点击工作，恢复关闭态正常；不支持时自绘品牌回退代码存在但未真机验证。
- 功耗约束：材质仅底部页签与两个小开关；不在视频悬浮层、已有 blur 的 GlassPanel 或大面积背景叠加。自绘标题不伪加材质。
- Dialog/Toast 默认系统沉浸材质已启用；v1.8.6 属本地未发布，因此已发布 v1.8.5 包尚未包含原生 Toggle systemMaterial 与 MaterialPolicy 最新改动。

### 5.2 鸿蒙7其他新能力

- 小艺 Agent/Skill、文搜图、3DGS、碰一碰精准分享、互动卡片/浮窗、星盾风控等：当前未集成。它们属于业务机会/增强项，不是普通内容浏览应用强制门槛，不据此判定技术不达标。

### 5.3 性能、功耗、稳定性证据

- 已有：冷启动单次日志109ms/首屏29ms（单次 debug 样本）；release debug=false；包约0.95MB；无三方运行时库；API/内存对象释放、有错误处理与单元/契约测试。
- 缺少：规范化的启动/页面切换/滑动帧率/内存/网络长时间稳定性测试报告；功耗/温升/材质对比 profiler 数据；崩溃率/ANR 统计；高低温/弱网/后台中断/大列表长时间测试；低端设备降级实测。
- 因此只能判定为“工程设计有约束、有针对性验证”，不能判定全面达到品质/上架验收。

## 6. 上架前自检清单

| 检查项 | 状态 |
| --- | --- |
| targetSdkVersion=26.0.0 | ✅ 已满足 |
| compile ≥ target ≥ compatible | ✅ 数值关系满足（实际编译26.0.1.120 Beta1，target/compatible26.0.0） |
| DevEco Studio/命令行/SDK 同为官方正式 Release | ❌ Studio26.0.1.290，但 SDK Beta1、CLI alpha，不一致证据不足 |
| API 变更助手/兼容检查 | ⚠️ compat已扫描1562位置并核对5条规则；需正式 Release SDK 复扫并完成视觉回归 |
| 三方库/HAR/HSP兼容 | ✅ 无运行时第三方库；Hypium/Hamock仅测试依赖 |
| 新旧设备、多形态全量验证 | ❌ 仅Mate60 Pro API26针对性验证；无旧设备/云调试/多形态全量证据 |
| 沉浸光感应用级/组件级/降级/功耗 | ⚠️ 本地v1.8.6实现并对支持设备验证；不支持设备回退仅代码审查，且未发布 |
| 性能/功耗/稳定性量化报告 | ❌ 缺少系统化 profiler/长稳/崩溃率数据 |
| 上架 release 签名 | ❌ 当前 build-profile 与已发布 HAP 使用 debugKey 调试证书，仅适合已注册设备；商店上架需 AGC 正式发布证书和 profile |

## 7. 整改优先级

1. **P0 工具链**：切换到官方 Release 的 DevEco/SDK/Command Line Tools同一版本，clean build；输出 manifest 不再Beta，重新跑 compat/check/build/release验证。
2. **P0 兼容范围决策**：若坚持仅 HarmonyOS7，明确 documented 支持范围=API26+；若要覆盖旧设备，降低 compatibleSdkVersion，为 uiMaterial/HDS新能力/AVDownloader等做完整版本守卫与降级测试。无论哪种，都应补齐折叠/平板/2in1目标范围设备验证。
3. **P0 上架签名**：申请并配置正式发布证书/profile，产出非debugKey签名的app包提交AGC。
4. **P1 全量回归**：目标设备矩阵执行登录接受页/首页/频道/搜索/详情/合集列表/设置/关于/播放器/离线下载/更新检查全功能；加入退后台、旋转、音频中断、弱网、低电量等。
5. **P1 品质量化**：补启动/滑动帧率/内存/长时播放/下载功耗/温升/稳定性测试；对沉浸材质开/关在GENTLE/低档设备上做功耗对比。
6. **P2 发布本地v1.8.6**：支持设备已实测，先补不支持设备回退验证再随正式 Release 签名发布。

## 8. 最终判定

| 维度 | 判定 |
| --- | --- |
| 工程配置（target26/metadata/Stage） | **基本通过（SDK Beta需替换）** |
| 工具链 | **不通过（非同一正式Release）** |
| API兼容 | **部分通过（扫描已做，正式SDK复扫与低版本验证缺失）** |
| 设备兼容 | **不通过（仅API26单机针对性验证）** |
| 新特性/体验质量 | **部分通过（沉浸材质本地验证，性能功耗稳定性缺量化证据）** |

**综合：未达到可宣称“全面通过 HarmonyOS 7 标准并可立即上架”的证据门槛；工程目标与核心适配方向正确，优先补齐工具链、兼容范围/多设备验证、正式签名和质量数据。**

## 9. 用户决策后的整改追踪（2026-12-18 深夜）

- **产品决策**：用户明确要求向下兼容；应用注定不上架商店，不配置正式发布证书/profile、不产出商店签名包。审查报告中“正式发布证书/profile”不再作为本项目门槛，继续使用debugKey调试证书的独立release HAP自发行。
- **已整改**：compatibleSdkVersion降至`6.0.0(20)`，target保持`26.0.0`；debug manifest实测minAPI60000020/target260000026。增加API20基础HDS页签降级、API23悬浮材质守卫、API26 uiMaterial守卫、API26 AVDownloader守卫、旧设备亮度保持跟随系统降级；source contracts36项，ArkTS exit0/9权限提醒，API26 Mate60真机新debug包启动正常且API26材质分支保持。详见 [COMPAT-API20-1.8.6.md](../releases/COMPAT-API20-1.8.6.md)。
- **仍待外部条件**：API20~25老设备/云调试实跑（当前仅API26设备，旧分支只编译和静态验证）；正式Release工具链（当前Studio26.0.1.290/SDK26.0.1.120 Beta1/CLI latest1.3.14-alpha，无可用升级包）；profiler质量数据（独立CLT未配置，profiler命令被环境拒绝）。不得将这些尚未验证项写成通过。
