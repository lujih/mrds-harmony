#!/usr/bin/env node
/**
 * UI 规范门禁：把「夜刊」设计系统的硬性约束固化成可回归检查。
 *
 * 用法：node tools/lint_ui.mjs [--json] [--write-baseline]
 * 基线：tools/lint_ui_baseline.json 记录已登记的历史令牌债；门禁只阻断新增违规，
 *       --write-baseline 只允许在明确评审后更新基线，不能作为日常绕过手段。
 * 退出码：0 通过；1 有违规。
 *
 * 规则：
 *  R1 字号只用令牌：除白名单外，禁止 .fontSize(数字)
 *  R1b 组件内联字号同样只用令牌：textFont / placeholderFont / searchButton 的 size、fontSize
 *  R2 字距只用 T.track*：禁止 .letterSpacing(数字)
 *  R3 圆角须走令牌：禁止 .borderRadius(数字)，0 与 999 除外
 *  R4 位图图标仅允许白名单（HDS 菜单限制）
 *  R5 媒体目录里不允许存在未被引用的 ic_*.svg
 *  R6 强调色预算：单文件 C.ember 出现次数超过阈值告警（status/action 可豁免）
 *  R7 功能文字禁止用 maxFontScale < 1.5 封顶系统字号缩放（装饰元素也请用 1.5+ 或移除）
 *  R8 除 Theme 与少量系统/媒体常量文件外，禁止散落十六进制色值
 */
import { readFileSync, readdirSync, statSync, existsSync, writeFileSync } from 'node:fs';
import { join, relative } from 'node:path';

const ROOT = process.cwd();
const ETS_DIR = join(ROOT, 'MrdsApp/entry/src/main/ets');
const MEDIA_DIR = join(ROOT, 'MrdsApp/entry/src/main/resources/base/media');

// 有意的例外：详情正文首段 17fp 已收敛进 C.fsLead，白名单保留给后续确需的例外
const FONT_SIZE_ALLOW = new Set([]);
// 组件内联字号的白名单（key 形如 pages/X.ets:textFont:15）
const INLINE_SIZE_ALLOW = new Set([]);
const ICON_ALLOW = new Set(['ic_share']);
const EMBER_WARN = 8;
// 详情页是多状态聚合页（激活视频 chip / 收藏 / 稍后再看 / 错误态），状态色超过 8 属正常
// 设置页是所有危险动作的唯一入口：删除缓存、清除记录、清空代理、诊断弹窗等共 14 处
const EMBER_LIMIT = { 'pages/DetailPage.ets': 12, 'pages/SettingsPage.ets': 18 };
// 允许保留原生十六进制色值的文件：Theme 是令牌真源；其余是窗口/媒体/数据常量。
const HEX_ALLOW = new Set([
  'common/Theme.ets',
  'service/SiteService.ets',
  'entryability/EntryAbility.ets',
  'pages/PlayerPage.ets'
]);

const errors = [];
const warns = [];
const baselinePath = join(ROOT, 'tools/lint_ui_baseline.json');

function walk(dir, out = []) {
  if (!existsSync(dir)) return out;
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    const st = statSync(p);
    if (st.isDirectory()) walk(p, out);
    else if (name.endsWith('.ets')) out.push(p);
  }
  return out;
}

const files = walk(ETS_DIR);

// 扫不到文件说明 cwd 不对（例如在仓库根以外的目录执行），不能当成「通过」
if (files.length === 0) {
  console.error(`UI 规范检查：在 ${ETS_DIR} 下没有找到 .ets 文件，请确认在仓库根目录执行。`);
  process.exit(2);
}

for (const abs of files) {
  const rel = relative(ETS_DIR, abs).replace(/\\/g, '/');
  const src = readFileSync(abs, 'utf8');

  // R1 字号
  for (const m of src.matchAll(/\.fontSize\((\d+(?:\.\d+)?)\)/g)) {
    const key = `${rel}:${m[1]}`;
    if (!FONT_SIZE_ALLOW.has(key)) {
      errors.push(`[R1] ${rel} 写死字号 ${m[1]}（应用 C.fs* 令牌）`);
    }
  }

  // R1b 组件内联字号（Search 等组件的字体参数不走 .fontSize 链式调用，容易漏网）
  const inlineChecks = [
    { prop: 'textFont', re: /textFont\(\{[^}]*?\bsize:\s*(\d+(?:\.\d+)?)/g },
    { prop: 'placeholderFont', re: /placeholderFont\(\{[^}]*?\bsize:\s*(\d+(?:\.\d+)?)/g },
    { prop: 'searchButton', re: /searchButton\([^)]*?fontSize:\s*(\d+(?:\.\d+)?)/g }
  ];
  for (const check of inlineChecks) {
    for (const m of src.matchAll(check.re)) {
      const key = `${rel}:${check.prop}:${m[1]}`;
      if (!INLINE_SIZE_ALLOW.has(key)) {
        errors.push(`[R1b] ${rel} ${check.prop} 写死字号 ${m[1]}（应用 C.fs* 令牌）`);
      }
    }
  }

  // R2 字距
  for (const m of src.matchAll(/\.letterSpacing\((-?\d+(?:\.\d+)?)\)/g)) {
    errors.push(`[R2] ${rel} 写死字距 ${m[1]}（应用 T.track* 令牌）`);
  }

  // R3 圆角
  for (const m of src.matchAll(/\.borderRadius\((\d+(?:\.\d+)?)\)/g)) {
    if (parseFloat(m[1]) !== 0) {
      errors.push(`[R3] ${rel} 写死圆角 ${m[1]}（用 C.radiusS/M/L/XL 或 pill）`);
    }
  }

  // R4 位图图标
  for (const m of src.matchAll(/app\.media\.(ic_[a-z_]+)/g)) {
    const name = m[1].replace(/\.svg$/, '');
    if (!ICON_ALLOW.has(name)) {
      errors.push(`[R4] ${rel} 使用位图图标 ${name}（应换 sys.symbol.*）`);
    }
  }

  // R6 朱砂预算（告警）
  const emberCount = (src.match(/C\.ember(?!Dim)/g) || []).length;
  const limit = EMBER_LIMIT[rel] ?? EMBER_WARN;
  if (emberCount > limit) {
    warns.push(`[R6] ${rel} 强调色（C.ember）出现 ${emberCount} 次（>${limit}），确认是否都是状态/动作`);
  }

  // R7 功能文字不允许用低倍 maxFontScale 封顶，违背 1.5–2× 系统字号要求
  for (const m of src.matchAll(/\.maxFontScale\((\d+(?:\.\d+)?)\)/g)) {
    if (parseFloat(m[1]) < 1.5) {
      errors.push(`[R7] ${rel} maxFontScale(${m[1]}) 封顶功能文字字号缩放（应移除或 ≥1.5）`);
    }
  }

  // R8 令牌真源外禁止新增十六进制色值（忽略注释）
  if (!HEX_ALLOW.has(rel)) {
    const codeOnly = src.replace(/\/\*[\s\S]*?\*\//g, '')
      .split('\n').filter((line) => !/^\s*\/\//.test(line)).join('\n');
    for (const h of new Set(codeOnly.match(/#[0-9A-Fa-f]{6,8}\b/g) || [])) {
      errors.push(`[R8] ${rel} 裸色值 ${h}（改用 Theme/Light 令牌或登记允许文件）`);
    }
  }
}

// R5 未引用的图标资源：注释里的引用不算，避免「注释掉也算用过」
const allSrc = files
  .map((f) => readFileSync(f, 'utf8').replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, ''))
  .join('\n');
if (existsSync(MEDIA_DIR)) {
  for (const name of readdirSync(MEDIA_DIR)) {
    if (!name.startsWith('ic_')) continue;
    const stem = name.replace(/\.svg$/, '');
    if (!allSrc.includes(`app.media.${stem}`)) {
      errors.push(`[R5] 资源 ${name} 未被任何代码引用（应删除）`);
    }
  }
}

const json = process.argv.includes('--json');
if (process.argv.includes('--write-baseline')) {
  const payload = {
    note: '历史 UI 令牌债基线：只用于阻止新增违规；清理旧债后再收缩本清单。',
    recordedAt: new Date().toISOString().slice(0, 10),
    errors: Array.from(new Set(errors)).sort()
  };
  writeFileSync(baselinePath, JSON.stringify(payload, null, 2) + '\n');
  console.log(`UI 规范基线已写入：${payload.errors.length} 条历史违规（只阻断后续新增）`);
  process.exit(0);
}
let baseline = [];
if (existsSync(baselinePath)) {
  try {
    const data = JSON.parse(readFileSync(baselinePath, 'utf8'));
    baseline = Array.isArray(data.errors) ? data.errors : [];
  } catch (e) {
    console.error('UI 规范基线文件损坏，拒绝把历史违规当作通过：' + e.message);
    process.exit(2);
  }
}
const baselineSet = new Set(baseline);
const legacyErrors = errors.filter((e) => baselineSet.has(e));
const newErrors = errors.filter((e) => !baselineSet.has(e));
const result = { errors: newErrors, legacyErrors: legacyErrors.length, warns, files: files.length, baseline: baseline.length };

if (json) {
  console.log(JSON.stringify(result, null, 2));
} else {
  console.log(`UI 规范检查：扫描 ${files.length} 个 .ets 文件`);
  if (warns.length > 0) {
    console.log(`\n告警 ${warns.length} 条：`);
    warns.forEach((w) => console.log('  ' + w));
  }
  if (newErrors.length > 0) {
    console.log(`\n新增违规 ${newErrors.length} 条（历史已登记 ${legacyErrors.length} 条）：`);
    newErrors.forEach((e) => console.log('  ' + e));
    console.log('\n结果：FAIL（门禁只接受基线内的历史令牌债）');
  } else {
    console.log(`\n结果：PASS（新增违规 0，历史令牌债 ${legacyErrors.length} 条已登记）`);
  }
}

process.exit(newErrors.length > 0 ? 1 : 0);
