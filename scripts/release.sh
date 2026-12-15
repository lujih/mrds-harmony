#!/usr/bin/env bash
# 正式发布构建：release HAP → dist/（HAP + version.json + download.html + SHA256SUMS + release-notes.txt）
# 必须显式指定非 default 的 release 签名配置：
#   SIGNING_CONFIG=default_release bash scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== build =="
if [ -z "${SIGNING_CONFIG:-}" ] || [ "$SIGNING_CONFIG" = "default" ]; then
  echo "正式发布必须显式指定非 default 的 SIGNING_CONFIG；debug 签名构建不会更新 dist。" >&2
  exit 1
fi
echo "signing config: $SIGNING_CONFIG (release)"
(cd MrdsApp && devecocli build --build-mode release --signing-config "$SIGNING_CONFIG")

HAP=$(ls -t MrdsApp/entry/build/default/outputs/default/*-signed.hap 2>/dev/null | head -1 || true)
if [ -z "$HAP" ]; then
  echo "no signed hap found under MrdsApp/entry/build/default/outputs/default/" >&2
  exit 1
fi

echo "== dist =="
unset SIGNING_TYPE
node scripts/gen_dist.mjs "$HAP"
