# UI 规范门禁（`tools/lint_ui.mjs`）

> 2026-12-15 起改为“阻断新增违规”的基线门禁。`npm run check` 实际执行 `node tools/lint_ui.mjs && npm test`。

## 检查什么

- R1/R1b：`.fontSize(裸数字)`、`textFont/placeholderFont/searchButton` 内联裸字号（建议走 `C.fs*` 令牌）。
- R2：`.letterSpacing(裸数字)`（建议 `T.track*`）。
- R3：`.borderRadius(非 0 裸数字)`（建议 `C.radius*`/`pill`；历史大字圆形几何也须登记）。
- R4：`app.media.ic_*` 位图图标须在白名单（应换 `sys.symbol.*`）。
- R5：entry 资源中未被引用的 `ic_*.svg` 应删除。
- R6：单文件 `C.ember` 出现次数超阈值告警。

## 基线

- 历史债务记录在 [../tools/lint_ui_baseline.json](../tools/lint_ui_baseline.json)。当前登记 90 个唯一违规指纹，对应 v1.8.0 entry 51 个 `.ets` 文件中 **167 处历史令牌违规**（R1=106、R2=38、R3=23、R5=0）；新增播放器文件未增加基线条目，这是待清理债务，不是“零违规”。
- 门禁只对**不在基线中的新增违规**返回退出码 1；`--json` 输出 `{errors: 新增, legacyErrors: 历史数量, warns, files, baseline}`。
- 仅当完成代码清理并评审后，才可运行 `node tools/lint_ui.mjs --write-baseline` 收缩基线；禁止用写基线绕过新增违规。CI 不运行 `--write-baseline`。
- 规则应与当前 DESIGN 一致：合法的响应式几何/装饰性大字若确需保留，必须走令牌或评审后登记，而不是整类豁免。旧文档中“41 文件 0 违规 PASS”已失效，不再引用。
- `npm run check` PASS 只代表“无新增 UI 令牌违规 + Node 测试通过”，不代表零技术债，也不代表完成真机 UI 验证。
