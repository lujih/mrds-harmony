#!/usr/bin/env bash
# 本地/CI 统一入口：Node 守卫 + ArkTS 检查 + UI token 门禁 + 构建。缺工具链直接失败，不静默跳过。
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== parser regression / release / source contracts =="
node tests/parse.test.mjs
node tests/release.test.mjs
node tests/parser_rules.test.mjs
node tests/route-config.test.mjs
node tests/comments_contract.test.mjs
node tests/version_consistency.test.mjs
node tests/source_contracts.test.mjs
node tests/remediation_contracts.test.mjs
node tests/store-transactions.test.mjs
node tests/entry-lifecycle.test.mjs
node tests/download-policy.test.mjs
node tests/image-cache-maintenance.test.mjs
node tests/release_guards.test.mjs
node tests/docs_links.test.mjs

if ! command -v devecocli >/dev/null 2>&1; then
  echo "devecocli not found: HarmonyOS check/build is required, failing instead of skipping" >&2
  exit 1
fi
echo "== ArkTS check =="
(cd MrdsApp && devecocli check arkts)
echo "== UI token lint =="
node tools/lint_ui.mjs
echo "== build =="
(cd MrdsApp && devecocli build)
