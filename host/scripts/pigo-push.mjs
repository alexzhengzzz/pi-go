#!/usr/bin/env node
// Push a unified FeedCard to the local Pi Go daemon (or a remote bridge endpoint).
import { readFileSync } from 'node:fs';
import { desktopHosts, localRequest } from '../bridge/local-ipc.mjs';

function usage() {
  process.stderr.write(
    'Usage: pi-go push --title <text> [--channel stock|daily|agent|system]\n' +
    '                  [--priority silent|normal|urgent|live_view] [--type signal|digest|status]\n' +
    '                  [--summary <text>] [--markdown <text>] [--markdown-file <path>]\n' +
    '                  [--image <path-or-url>]... [--tag <tag>]...\n' +
    '                  [--dedup <key>] [--cooldown <sec>] [--action <json>]...\n' +
    '                  [--provider pi|codex|agy] [--session-id <id>] [--workspace <dir>]\n' +
    '                  [--json]\n'
  );
}

export function parsePushArgs(argv) {
  const payload = {};
  const images = [];
  const tags = [];
  const actions = [];
  let sessionRef = {};
  let readStdin = false;
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '-h' || arg === '--help') {
      usage();
      process.exit(0);
    }
    if (arg === '--json') {
      readStdin = true;
      continue;
    }
    const next = argv[i + 1];
    if (next === undefined) throw new Error(`missing value for ${arg}`);
    switch (arg) {
      case '--channel': payload.channel = next; i++; break;
      case '--priority': payload.priority = next; i++; break;
      case '--type':
      case '--card-type': payload.card_type = next; i++; break;
      case '--title': payload.title = next; i++; break;
      case '--summary': payload.summary = next; i++; break;
      case '--markdown': payload.markdown = next; i++; break;
      case '--markdown-file': payload.markdown = readFileSync(next, 'utf8'); i++; break;
      case '--image': images.push(next); i++; break;
      case '--tag': tags.push(next); i++; break;
      case '--dedup':
      case '--dedup-key': payload.dedup_key = next; i++; break;
      case '--cooldown':
      case '--cooldown-sec': payload.cooldown_sec = Number(next); i++; break;
      case '--action': actions.push(JSON.parse(next)); i++; break;
      case '--provider': sessionRef.provider = next; i++; break;
      case '--session-id': sessionRef.session_id = next; i++; break;
      case '--workspace': sessionRef.workspace = next; i++; break;
      default:
        throw new Error(`unknown option: ${arg}`);
    }
  }
  if (images.length) payload.images = images;
  if (tags.length) payload.tags = tags;
  if (actions.length) payload.actions = actions;
  if (sessionRef.provider || sessionRef.session_id || sessionRef.workspace) {
    payload.session_ref = sessionRef;
  }
  return { payload, readStdin };
}

async function readStdinJson() {
  const chunks = [];
  for await (const chunk of process.stdin) chunks.push(chunk);
  const raw = Buffer.concat(chunks).toString('utf8').trim();
  if (!raw) return {};
  const parsed = JSON.parse(raw);
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new Error('stdin JSON must be an object');
  }
  return parsed;
}

export async function runPushCli(argv) {
  const { payload: cliPayload, readStdin } = parsePushArgs(argv);
  const stdinPayload = readStdin ? await readStdinJson() : {};
  const payload = { ...stdinPayload, ...cliPayload };
  if (Array.isArray(stdinPayload.images) && Array.isArray(cliPayload.images)) {
    payload.images = [...stdinPayload.images, ...cliPayload.images];
  }
  if (Array.isArray(stdinPayload.tags) && Array.isArray(cliPayload.tags)) {
    payload.tags = [...stdinPayload.tags, ...cliPayload.tags];
  }
  if (Array.isArray(stdinPayload.actions) && Array.isArray(cliPayload.actions)) {
    payload.actions = [...stdinPayload.actions, ...cliPayload.actions];
  }
  if (stdinPayload.session_ref && cliPayload.session_ref) {
    payload.session_ref = { ...stdinPayload.session_ref, ...cliPayload.session_ref };
  }
  if (typeof payload.title !== 'string' || !payload.title.trim()) {
    usage();
    process.exit(2);
  }
  const hosts = await desktopHosts();
  if (hosts.length === 0) {
    process.stderr.write('pi-go push: no running Pi Go daemon found\n');
    process.exit(1);
  }
  const reply = await localRequest(hosts[0], 'POST', '/feed/push', payload, 4000);
  if (reply.status !== 200) {
    process.stderr.write(`pi-go push: daemon rejected card (${reply.status}): ${JSON.stringify(reply.data)}\n`);
    process.exit(1);
  }
  process.stdout.write(JSON.stringify(reply.data) + '\n');
}

if (import.meta.url === `file://${process.argv[1]}`) {
  runPushCli(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`pi-go push: ${error?.message ?? error}\n`);
    process.exit(1);
  });
}
