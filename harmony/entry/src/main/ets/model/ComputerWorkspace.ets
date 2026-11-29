import type { ComputerGroup } from '../ComputerGroups';
import type { Companion } from '../CredentialVault';
import type { ScheduleJob } from '../ScheduledRuns';
import type { BridgeReply, Payload, WorkspaceRow } from './PiGoTypes';

export interface ComputerSnapshot {
  computerId: string;
  address: string;
  workspaces: WorkspaceRow[];
  scheduleAddress: string;
  jobs: ScheduleJob[];
  timezone: string;
  source: string;
  catalogAt: number;
  schedulesAt: number;
  online: boolean;
  schedulesOnline: boolean;
  manualRunRecovery: boolean;
}

export function workbenchComputers(groups: ComputerGroup[], primary: string, resident: string): ComputerGroup[] {
  return groups.filter((group: ComputerGroup): boolean => group.id === primary || group.id === resident)
    .sort((left: ComputerGroup, right: ComputerGroup): number =>
      Number(right.id === primary) - Number(left.id === primary));
}

interface ComputerRead {
  address: string;
  reply: BridgeReply;
}

type ComputerRequest = (computer: Companion, path: string, input?: Payload) => Promise<BridgeReply>;

export class ComputerWorkspace {
  private readonly pending: Set<string> = new Set<string>();

  async refresh(group: ComputerGroup, previous: ComputerSnapshot | undefined, request: ComputerRequest,
    current: () => boolean, pendingManualRuns: string[], publish: (snapshot: ComputerSnapshot, schedules?: BridgeReply) => void): Promise<void> {
    if (this.pending.has(group.id)) return;
    this.pending.add(group.id);
    try {
      const replies = await Promise.all([
        this.read(group, previous?.address, request, '/sessions?scope=workspaces'),
        this.read(group, previous?.scheduleAddress, request, '/schedules/sync', {
          includeJobs: true, pendingManualRuns: pendingManualRuns
        }, previous?.source)
      ]);
      if (!current()) return;
      const catalog = replies[0];
      const schedules = replies[1];
      const now = Date.now();
      publish({
        computerId: group.id,
        address: catalog?.address ?? previous?.address ?? '',
        scheduleAddress: schedules?.address ?? previous?.scheduleAddress ?? '',
        workspaces: catalog?.reply.workspaces ?? previous?.workspaces ?? [],
        jobs: schedules?.reply.jobs ?? previous?.jobs ?? [],
        timezone: schedules?.reply.timezone ?? previous?.timezone ?? '',
        source: schedules?.reply.source ?? previous?.source ?? '',
        catalogAt: catalog ? now : previous?.catalogAt ?? 0,
        schedulesAt: schedules ? now : previous?.schedulesAt ?? 0,
        online: catalog !== undefined, schedulesOnline: schedules !== undefined,
        manualRunRecovery: schedules?.reply.manualRunReceipts !== undefined
      }, schedules?.reply);
    } finally {
      this.pending.delete(group.id);
    }
  }

  private async read(group: ComputerGroup, preferred: string | undefined, request: ComputerRequest,
    path: string, input?: Payload, source?: string): Promise<ComputerRead | undefined> {
    const connections = group.connections.slice().sort((left: Companion, right: Companion): number =>
      Number(right.address === preferred) - Number(left.address === preferred));
    for (const connection of connections) {
      try {
        const reply = await request(connection, path, input);
        if (!source || reply.source === source || connection.address === preferred) {
          return { address: connection.address, reply: reply };
        }
      } catch { /* Try the next paired connection for the same computer. */ }
    }
    return undefined;
  }
}
