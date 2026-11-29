#!/usr/bin/env node
import { desktopHosts, localRequest } from '../bridge/local-ipc.mjs';

async function main() {
  const [command, id, ...rest] = process.argv.slice(2);
  if (!['done', 'reopen'].includes(command) || !/^[a-zA-Z0-9_-]{6,64}$/.test(id ?? '') ||
      (rest.length && (rest.length !== 2 || rest[0] !== '--cwd' || !rest[1]))) {
    throw new Error('usage: pigo-task <done|reopen> <task-id> [--cwd <workspace>]');
  }
  const hosts = await desktopHosts();
  if (hosts.length !== 1) throw new Error('expected one running Pi Go daemon');
  const result = await localRequest(hosts[0], 'POST', '/tasks/local-update', {
    cwd: rest[1] ?? process.cwd(),
    id,
    patch: { status: command === 'done' ? 'done' : 'open' },
  });
  if (result.status !== 200) throw new Error(result.data.error ?? 'task_update_failed');
  process.stdout.write(JSON.stringify(result.data) + '\n');
}

main().catch((error) => {
  process.stderr.write('pigo-task: ' + error.message + '\n');
  process.exitCode = 1;
});
