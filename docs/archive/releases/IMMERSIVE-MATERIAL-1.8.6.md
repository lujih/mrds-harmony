# v1.8.6 沉浸光感全面适配（本地未发布）

> 状态：本地 1.8.6 / versionCode 1000031，未提交、未推送、未打 tag、未发包。v1.8.5 已发布归档不变；只有用户明确说“发”才发布本版。

## 1. 应用级开关

- `MrdsApp/entry/src/main/module.json5`：`module.type=entry`，metadata `ohos.arkui.UIMaterial.state=enable` 已存在并保留。
- `build-profile.json5`：`compileSdkVersion/targetSdkVersion/compatibleSdkVersion` 均为 API 26.0.0 / HarmonyOS 7；满足沉浸光感最低 API 26.0.0。
- `targetSdkVersion >=26` 下系统 Dialog、Toast、文本选择菜单等默认沉浸材质已生效；项目 Toast/确认框使用系统 `promptAction`，轻反馈优先官方 `HdsSnackBar`，没有额外自定义背景/模糊覆盖这些系统弹窗。

## 2. 设备能力与材质等级策略

新增 `common/MaterialPolicy.ets`：

- `isImmersiveSupported()`：调用 `uiMaterial.isImmersiveMaterialSupported()`，结果缓存；异常时安全回退 false，不崩溃。
- `toggleMaterial()`：仅支持设备创建并缓存 `new uiMaterial.Material()`；不支持返回 undefined。
- `logStatus()`：启动记录 `[MrdsMaterial] immersiveSupported=… globalLevel=… appMetadata=enable`，等级来自 `uiMaterial.getGlobalMaterialLevel()`（高/中/低算力由系统自动分级，不手写设备分支）。
- `Index.aboutToAppear` 调用 `MaterialPolicy.logStatus()`。
- 真机（Mate 60 Pro / API 26 debug1.8.6）实测：`[MrdsMaterial] immersiveSupported=true globalLevel=1 appMetadata=enable`（GENTLE 中档），应用正常冷启动。

## 3. 组件级适配清单

| 区域/组件 | 是否适配 | 实现与原因 |
| --- | --- | --- |
| 底部主导航 | **已适配（HDS 官方材质）** | `Index` 的 `HdsTabs` 保持 `barPosition:End + barOverlay + vertical:false + barFloatingStyle.systemMaterialEffect{hdsMaterial.MaterialType.IMMERSIVE, hdsMaterial.MaterialLevel.ADAPTIVE}`；沿用官方悬浮页签玻璃材质、系统自适应档位。真机底部栏仍为通透玻璃胶囊。 |
| 设置页开关 | **本次新增原生 systemMaterial** | `SettingsSwitchPill` 在支持设备渲染原生 `Toggle({type:ToggleType.Switch,isOn})`，设置 `.systemMaterial(uiMaterial.Material)`、`.selectedColor(C.flame)`、白色滑块，尺寸48×28；`hitTestBehavior(None)` 保留父整行点击，无重复触发。 |
| 设置页开关降级 | **已实现** | `MaterialPolicy.toggleMaterial()` 返回 undefined（低版本/不支持设备）时回退原品牌色自绘 `SettingsSwitchPill`，不强行变系统蓝；支持设备原生 Toggle 关闭态为透明玻璃轨道、开启态朱砂橙+白色滑块。 |
| Navigation/NavDestination 顶栏 | **保留自定义轻量标题，不强行覆材质** | 本应用各页 `.hideTitleBar(true)` 并自绘页面标题/返回钮；按官方生效范围，`systemMaterial` 只作用于真实 Navigation/NavDestination 标题栏，直接贴在自绘 Row/Stack 上不会生效。因此不伪适配、不把大块顶栏改成材质造成功耗/布局回退。 |
| Dialog / Toast / 文本菜单 | **系统默认已启用** | target26 + enable，无自定义背景覆盖；保留默认沉浸材质。 |
| Player 视频悬浮控件 | **有意不启用** | 官方功耗约束明确不应固定显示系统材质在视频/动画之上；播放器仍为轻量白色图标/文字，不叠材质或模糊。 |
| 自绘 GlassPanel / AmbientGlow / RoundBackButton | **保留现有轻玻璃实现，不叠 systemMaterial** | 这些是普通 Column/Stack，不在系统材质的全页生效范围；且已用 `backgroundBlurStyle`/自绘高光，继续叠材质会成为重复滤镜。遵循“避免与模糊叠加、避免大面积/大量小区域使用”。 |
| 自定义文本按钮/卡片/进度条 | **不伪加材质** | 仅普通 Text/Row/Stack 的装饰，不是符合条件的原生 Button/Select/Slider/Toggle/ChipGroup；保持现有品牌光感视觉。 |

## 4. 功耗自查

- 材质只出现在两个小面积位置：底部 HDS 页签栏、设置页两个48×28原生开关；不使用在内容卡片、大背景、视频画面或大量重复列表行。
- 没有同子树嵌套材质；原生 Toggle 只用一个 `systemMaterial` 标记，未同时设置 backgroundBlurStyle/backgroundEffect。
- HDS 页签继续由官方 `ADAPTIVE` 按设备能力调节；原生 Toggle 由系统按设备档位自动降级。
- 自定义 GlassPanel 原 blur 保留既有页面风格，不与 uiMaterial 混合渲染。

## 5. 真机验证

- debug v1.8.6（1000031）安装成功、冷启动正常。
- 日志：`[MrdsMaterial] immersiveSupported=true globalLevel=1 appMetadata=enable`。
- 设置页截图：两个原生 Toggle 关闭态为深透玻璃轨道+白圆；点击“封面隐私模糊”后父行点击生效，开关变朱砂橙选中态、白滑块位于右侧，整行无持续泛白；再次点击恢复关闭。
- 现有 Home HdsTabs 底栏玻璃通透效果保持，页面内容未受新增策略影响。

## 6. 本地检查

- `devecocli check arkts`：exit0，53文件，0 error / 9 warning（仅既有权限静态提醒，无新增）。
- `npm run check`：exit0；source contracts 由33增至 **35项**：新增应用级 metadata enable 检查、MaterialPolicy 能力检测/Toggle systemMaterial/品牌回退契约。
- version consistency：`1.8.6 (1000031) — unreleased PASS`。
- 仅 debug 构建真机验证；未提交、未推送、未打 tag、未发包，等待明确“发”。
