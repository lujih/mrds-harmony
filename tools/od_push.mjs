// Push every file under a local dir into an Open Design project through the
// daemon MCP server (real MCP stdio calls, no REST shortcuts).
// Usage: node tools/od_push.mjs <localDir> <projectId> [remotePrefix]
import { spawn } from 'node:child_process';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative, extname } from 'node:path';

const OD_BIN = 'D:/Open Design/resources/app/prebundled/daemon/daemon-cli.mjs';
const DAEMON = process.env.OD_DAEMON_URL || 'http://127.0.0.1:57822';
const dir = process.argv[2];
const project = process.argv[3] || 'mrds-ui-redesign';
const prefix = process.argv[4] || '';
if (!dir) { console.error('usage: node tools/od_push.mjs <localDir> <projectId> [remotePrefix]'); process.exit(2); }

const walk = (root, out = []) => {
  for (const name of readdirSync(root)) {
    const p = join(root, name);
    const st = statSync(p);
    if (st.isDirectory()) walk(p, out);
    else if (['.html', '.css', '.md', '.json', '.txt', '.svg'].includes(extname(p).toLowerCase())) out.push(p);
  }
  return out;
};

const child = spawn(process.execPath, [OD_BIN, 'mcp', '--daemon-url', DAEMON], {
  stdio: ['pipe', 'pipe', 'pipe'], env: { ...process.env, OD_MCP_STDIO_IDLE_EXIT_MS: '120000' },
});
let buf = '';
const pending = new Map();
let nextId = 1;
child.stdout.setEncoding('utf8');
child.stdout.on('data', (chunk) => {
  buf += chunk;
  let i;
  while ((i = buf.indexOf('\n')) >= 0) {
    const line = buf.slice(0, i).trim(); buf = buf.slice(i + 1);
    if (!line) continue;
    let msg; try { msg = JSON.parse(line); } catch { continue; }
    if (msg.id && pending.has(msg.id)) { pending.get(msg.id)(msg); pending.delete(msg.id); }
  }
});
const rpc = (method, params) => new Promise((resolve, reject) => {
  const id = nextId++; pending.set(id, resolve);
  child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n');
  setTimeout(() => { if (pending.has(id)) { pending.delete(id); reject(new Error('timeout ' + method)); } }, 60000);
});
const notify = (method, params) => child.stdin.write(JSON.stringify({ jsonrpc: '2.0', method, params }) + '\n');

const main = async () => {
  await rpc('initialize', { protocolVersion: '2024-11-05', capabilities: {}, clientInfo: { name: 'od-push', version: '1' } });
  notify('notifications/initialized', {});
  const files = walk(dir);
  for (const f of files) {
    const rel = (prefix ? prefix.replace(/\/$/, '') + '/' : '') + relative(dir, f).replace(/\\/g, '/');
    const content = readFileSync(f, 'utf8');
    const res = await rpc('tools/call', { name: 'write_file', arguments: { project, path: rel, content } });
    const ok = !res.error && !(res.result && res.result.isError);
    console.log((ok ? 'OK   ' : 'FAIL ') + rel + (ok ? '' : ' :: ' + JSON.stringify(res).slice(0, 200)));
  }
  console.log('pushed ' + files.length + ' file(s) -> project ' + project);
};

main().catch((e) => { console.error('ERR', e.message); process.exitCode = 1; })
  .finally(() => { try { child.stdin.end(); } catch {} setTimeout(() => child.kill(), 500); });
