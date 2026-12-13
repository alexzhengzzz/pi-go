#!/usr/bin/env node
// Unified Pi Go CLI entry point (supports `pi-go push ...`).
import { runPushCli } from './pigo-push.mjs';

const [subcommand, ...rest] = process.argv.slice(2);

if (subcommand === 'push') {
  runPushCli(rest).catch((error) => {
    process.stderr.write(`pi-go push: ${error?.message ?? error}\n`);
    process.exit(1);
  });
} else {
  process.stderr.write('Usage: pi-go push [options]\n');
  process.exit(subcommand === '-h' || subcommand === '--help' ? 0 : 2);
}
