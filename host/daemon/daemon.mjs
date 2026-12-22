// Pi Go daemon entry point.
//
// The always-on host for the Pi Go bridge:
//   - serves the `pi-go-desktop-host/1` protocol on a host socket in the Pi Go
//     IPC directory for the broker;
//   - spawns and supervises `pi --mode rpc` child processes per workspace
//     session (native open / new / close);
//   - bridges extension UI requests (confirm/select/input/editor) from the RPC
//     event stream to the phone via /pending and /answer.
//
// Lifecycle: run under launchd (RunAtLoad + KeepAlive) or directly. SIGTERM
// stops every managed runtime and exits. A second instance refuses to start
// while a live host socket still answers.
import { unlinkSync } from 'node:fs';
import { join } from 'node:path';
import { once } from 'node:events';
import { desktopHosts } from '../bridge/local-ipc.mjs';
import { stateDirectory } from '../bridge/session-metadata.mjs';
import { WorkspaceRegistry } from './registry.mjs';
import { RuntimePool } from './runtimes.mjs';
import { TrendWatch } from './trend-watch.mjs';
import { ScheduleService } from './schedules.mjs';
import { AlertService } from './alerts.mjs';
import { FeedService, bridgeAlertToCard, bridgeScheduleRunToCard } from './feed.mjs';
import { TaskService } from './tasks.mjs';
import { OrcaLiveMonitor } from './orca-live.mjs';
import { createDaemonHost } from './host.mjs';

async function main() {
  const directory = join(stateDirectory(), 'daemon');
  const registry = new WorkspaceRegistry(join(directory, 'workspaces.json'));
  const runtimes = new RuntimePool();

  const existing = await desktopHosts();
  if (existing.length > 0) {
    process.stderr.write('pi-go daemon: another host is already serving\n');
    process.exit(1);
  }
  let feed;
  try {
    feed = new FeedService(join(directory, 'feed.json'));
  } catch (error) {
    process.stderr.write(`pi-go feed unavailable: ${error.message}\n`);
    feed = undefined;
  }
  let schedules;
  try {
    schedules = new ScheduleService(join(directory, 'schedules.json'), {
      registry,
      runtimes,
      onFinish: (run, job) => { feed?.push(bridgeScheduleRunToCard(run, job)); },
    });
  } catch (error) {
    process.stderr.write(`pi-go scheduler unavailable: ${error.message}\n`);
    schedules = undefined;
  }
  let alerts;
  try {
    alerts = new AlertService(join(directory, 'alerts.json'), {
      onEmit: (alert) => { feed?.push(bridgeAlertToCard(alert)); },
    });
  } catch (error) {
    process.stderr.write(`pi-go alerts unavailable: ${error.message}\n`);
    alerts = undefined;
  }
  // Backfill historical alerts and completed schedule runs silently on startup.
  if (feed) {
    try {
      const history = [];
      for (const alert of alerts?.state?.alerts ?? []) {
        history.push(bridgeAlertToCard(alert));
      }
      const jobsById = new Map((schedules?.state?.jobs ?? []).map((job) => [job.id, job]));
      for (const run of schedules?.state?.runs ?? []) {
        if (['succeeded', 'failed', 'interrupted'].includes(run.status)) {
          history.push(bridgeScheduleRunToCard(run, jobsById.get(run.jobId)));
        }
      }
      feed.backfill(history);
    } catch (error) {
      process.stderr.write(`pi-go feed backfill skipped: ${error.message}\n`);
    }
  }
  const tasks = new TaskService();
  // Reconcile the phone's 运行中 feed with Orca's own run state (agents driven
  // from the Orca desktop have no Pi Go worker to push live cards).
  const orcaLive = feed ? new OrcaLiveMonitor({ feed }) : undefined;
  orcaLive?.start();
  let trend;
  if (feed) {
    try { trend = new TrendWatch(join(directory, 'trend-watch.json'), { feed }); }
    catch (error) { process.stderr.write(`pi-go trend unavailable: ${error.message}\n`); }
  }
  const host = createDaemonHost({ registry, runtimes, schedules, alerts, tasks, feed, trend });

  await host.resumeWorkspaceClosures();
  await new Promise((resolve, reject) => {
    host.server.once('error', reject);
    host.server.listen(host.path, () => { host.server.off('error', reject); resolve(); });
  });
  process.stderr.write(`pi-go daemon: serving ${host.path}\n`);
  trend?.start();
  try { schedules?.start(); }
  catch (error) {
    try { schedules.stop(); } catch {}
    process.stderr.write(`pi-go scheduler unavailable: ${error.message}\n`);
  }

  let stopping = false;
  const stop = async () => {
    if (stopping) return;
    stopping = true;
    trend?.stop();
    orcaLive?.stop();
    host.shutdown();
    try { schedules?.stop(); }
    catch (error) { process.stderr.write(`pi-go scheduler: ${error.message}\n`); }
    await runtimes.stopAll();
    try { unlinkSync(host.path); } catch {}
    process.exit(0);
  };
  process.on('SIGTERM', () => { void stop(); });
  process.on('SIGINT', () => { void stop(); });
  // Keep running even if stdin closes (launchd runs the daemon detached).
  process.stdin.on('error', () => {});
  await once(process, 'beforeExit');
  await stop();
}

main().catch((error) => {
  process.stderr.write(`pi-go daemon: ${error?.stack ?? error}\n`);
  process.exit(1);
});
