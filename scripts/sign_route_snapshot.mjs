#!/usr/bin/env node
// 给 Actions 生成的线路快照正文签名；私钥只来自 Secret 或显式本地文件。
import { createPrivateKey, sign } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';

const KEY_ID = 'mrds-routes-2026-12';
const ALG = 'ECC256|SHA256';

function arg(name, fallback = '') {
  const i = process.argv.indexOf(name);
  return i >= 0 && i + 1 < process.argv.length ? process.argv[i + 1] : fallback;
}

const input = resolve(arg('--in'));
const output = resolve(arg('--out'));
const keyFile = arg('--key-file');
let keyText = process.env.MRDS_ROUTE_SIGNING_KEY || '';
if (!keyText && keyFile) {
  keyText = readFileSync(resolve(keyFile), 'utf8');
}
if (!keyText.trim()) {
  console.error('缺少签名私钥：设置 MRDS_ROUTE_SIGNING_KEY 或传入 --key-file（文件不要提交）。');
  process.exit(1);
}

const raw = readFileSync(input, 'utf8').trim() + '\n';
const payload = JSON.parse(raw);
if (payload.schema !== 2 || !Number.isInteger(payload.sequence) || payload.sequence < 1 ||
  !Array.isArray(payload.routes) || payload.routes.length === 0) {
  console.error('线路快照 schema/sequence/routes 不合法。');
  process.exit(1);
}
const key = createPrivateKey(keyText);
if (key.asymmetricKeyType !== 'ec' || key.asymmetricKeyDetails?.namedCurve !== 'prime256v1') {
  console.error('签名私钥必须是 ECDSA P-256（prime256v1）。');
  process.exit(1);
}

const payloadBytes = Buffer.from(raw, 'utf8');
const signature = sign('sha256', payloadBytes, key);
const envelope = {
  schema: 2,
  keyId: KEY_ID,
  alg: ALG,
  payload: payloadBytes.toString('base64url'),
  signature: signature.toString('base64url')
};
writeFileSync(output, JSON.stringify(envelope, null, 2) + '\n');
console.log(`signed ${input} -> ${output} (sequence=${payload.sequence}, keyId=${KEY_ID})`);
