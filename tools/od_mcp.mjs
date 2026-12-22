// Minimal stdio MCP client for the Open Design daemon (`od mcp`).
// Usage: node od_mcp.mjs <tool> '<jsonArgs>'   |   node od_mcp.mjs --list
import { spawn } from 'node:child_process';

const OD_BIN = 'D:/Open Design/resources/app/prebundled/daemon/daemon-cli.mjs';
const DAEMON = process.env.OD_DAEMON_URL || 'http://127.0.0.1:57822';

const child = spawn(process.execPath, [OD_BIN, 'mcp', '--daemon-url', DAEMON], {
  stdio: ['pipe', 'pipe', 'pipe'],
  env: { ...process.env, OD_MCP_STDIO_IDLE_EXIT_MS: '60000' },
});

let buf = '';
const pending = new Map();
let nextId = 1;

child.stdout.setEncoding('utf8');
child.stdout.on('data', (chunk) => {
  buf += chunk;
  let idx;
  while ((idx = buf.indexOf('\n')) >= 0) {
    const line = buf.slice(0, idx).trim();
    buf = buf.slice(idx + 1);
    if (!line) continue;
    let msg;
    try { msg = JSON.parse(line); } catch { continue; }
    if (msg.id && pending.has(msg.id)) {
      const { resolve } = pending.get(msg.id);
      pending.delete(msg.id);
      resolve(msg);
    }
  }
});
child.stderr.setEncoding('utf8');
child.stderr.on('data', (d) => process.stderr.write('[od] ' + d));

function rpc(method, params) {
  const id = nextId++;
  return new Promise((resolve, reject) => {
    pending.set(id, { resolve });
    child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params: params ?? {} }) + '\n');
    setTimeout(() => {
      if (pending.has(id)) { pending.delete(id); reject(new Error('timeout ' + method)); }
    }, 60000);
  });
}

function notify(method, params) {
  child.stdin.write(JSON.stringify({ jsonrpc: '2.0', method, params: params ?? {} }) + '\n');
}

const main = async () => {
  await rpc('initialize', {
    protocolVersion: '2024-11-05',
    capabilities: {},
    clientInfo: { name: 'dsh-od-bridge', version: '1.0.0' },
  });
  notify('notifications/initialized', {});
  const args = process.argv.slice(2);
  if (args[0] === '--list' || args.length === 0) {
    const res = await rpc('tools/list', {});
    console.log(JSON.stringify(res.result, null, 1));
    return;
  }
  const res = await rpc('tools/call', { name: args[0], arguments: args[1] ? JSON.parse(args[1]) : {} });
  console.log(JSON.stringify(res.result, null, 1));
};

main()
  .catch((e) => { console.error('ERR', e.message); process.exitCode = 1; })
  .finally(() => { try { child.stdin.end(); } catch {} setTimeout(() => child.kill(), 800); });
