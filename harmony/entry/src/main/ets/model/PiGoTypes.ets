import type { RunEvent } from '../RunResults';
import type { PromptFile } from '../PromptFile';
import type { PromptImage } from '../PromptImage';
import type { ScheduleJob, ScheduleRun } from '../ScheduledRuns';
import type { SequencedFrame, SyncCursor } from '../SessionSync';

// Bridge protocol shapes and page-level records shared by the Index page and its components.

export interface ModelOption {
  provider: string;
  id: string;
  name: string;
  image: boolean;
  levels: string[];
  thinkingLevel?: string;
}

export interface BridgeEndpoint {
  address: string;
  token: string;
  ca?: string;
  pin?: string;
  skipTlsVerify?: boolean;
}

export interface SessionCapabilities {
  steer?: boolean;
  followUp?: boolean;
  images?: boolean;
  models?: boolean;
  thinking?: boolean;
  commands?: boolean;
  rename?: boolean;
  fork?: boolean;
  regenerate?: boolean;
  approvals?: boolean;
}

export interface AgentInfo {
  id: string;
  label: string;
  installed?: boolean;
  version?: string;
  authed?: boolean;
}

export interface SessionState {
  agent?: string;
  permission?: string;
  capabilities?: SessionCapabilities;
  id: string;
  cwd: string;
  name?: string;
  idle: boolean;
  runId?: string | null;
  queued?: boolean;
  acceptsImage?: boolean;
  model?: ModelOption;
  thinkingLevel?: string;
}

export interface SessionRow {
  agent?: string;
  revision: number;
  archived?: boolean;
  nativeArchived?: boolean;
  lastVisited?: string;
  id: string;
  name?: string;
  cwd?: string;
  active?: boolean;
  occupied?: boolean;
  modified: string;
  messageCount: number;
}

export function sessionScopeKey(id: string, cwd?: string, agent?: string): string {
  return cwd ? JSON.stringify([cwd, agent ?? 'pi', id]) : id;
}

export interface SidebarRow {
  key: string;
  path?: string;
  session?: SessionRow;
  more?: string;
  label?: string;
  nested: boolean;
}

export interface ChatMessage {
  id: string;
  role: string;
  text: string;
  textTruncated?: boolean;
  imageCount?: number;
  thinking?: string;
  thinkingMs?: number;
  tools?: LiveTool[];
}

export interface DraftAttachment {
  kind: string;
  name: string;
  size: number;
  image?: PromptImage;
  file?: PromptFile;
}

export interface AttachmentRef {
  token: string;
  kind: string;
}

export interface UploadedAttachment {
  token: string;
  kind?: string;
  name?: string;
  size?: number;
  path?: string;
}

export interface LiveTool {
  id: string;
  name: string;
  detail: string;
  state: string;
  ms?: number;
}

export interface ToolDetails {
  input: string;
  output: string;
  command: boolean;
  imageCount?: number;
  truncated: boolean;
  state: string;
  path?: string;
}

export interface CommandRow {
  name: string;
  description?: string;
  source?: string;
  invoke?: string;
}

export interface WorkspaceActionFile {
  actions?: WorkspaceAction[];
}

export interface ReceivedFilePreview {
  name: string;
  text?: string;
  markdown?: boolean;
  localPath?: string;
  systemUri?: string;
  imageUri?: string;
  workspaceRoot?: string;
  workspacePath?: string;
  version?: string;
  offset?: number;
  nextOffset?: number;
}

export interface MarkdownTableReader {
  source: string;
  cwd: string;
  documentPath: string;
}

export interface StreamFrame extends SequencedFrame {
  type: string;
  sessionId?: string;
  session?: SessionState;
  idle?: boolean;
  aborted?: boolean;
  runId?: string;
  queued?: boolean;
  text?: string;
  seq?: number;
  thinkingSeq?: number;
  reason?: string;
  requestId?: string;
  tool?: LiveTool;
  state?: string;
}

export interface PendingInteraction {
  id: string;
  method: string;
  kind?: string;
  title?: string;
  message?: string;
  options?: string[];
  placeholder?: string;
  prefill?: string;
}

export interface FileEntry {
  name: string;
  path: string;
  kind: string;
}

export interface FileDirectory {
  entries: FileEntry[];
  nextCursor?: number;
  expanded: boolean;
}

export interface FileTreeRow {
  path: string;
  name: string;
  kind: string;
  depth: number;
  expanded?: boolean;
}

export interface RunningRow {
  id: string;
  name?: string;
  cwd?: string;
  state?: string;
  started?: boolean;
}

export interface WorkspaceRow {
  cwd: string;
  name: string;
}

export interface WorkspaceAction {
  id: string;
  label: string;
  prompt: string;
  mode: string;
}

export interface TaskWireItem {
  id: string;
  title: string;
  plan?: string;
  owner?: string;
  quadrant?: string;
  dueAt?: string;
  remindAt?: string;
  addToCalendar?: boolean;
  calendarEventId?: string;
  calendarSynced?: boolean;
  status?: string;
  sourceSessionId?: string;
  cwd?: string;
  createdAt?: number;
  updatedAt?: number;
  completedAt?: number;
}

export interface TaskCommitItem {
  id?: string;
  title: string;
  plan: string;
  owner: string;
  quadrant: string;
  dueAt: string;
  remindAt: string;
  addToCalendar: boolean;
}

export interface TaskPatch {
  title?: string;
  plan?: string;
  owner?: string;
  quadrant?: string;
  dueAt?: string;
  remindAt?: string;
  addToCalendar?: boolean;
  calendarEventId?: string;
  calendarSynced?: boolean;
  status?: string;
}

export interface FeedCardAction {
  id: string;
  label: string;
  action_key: string;
  params?: Record<string, Object>;
}

export interface FeedSessionRef {
  provider: string;
  session_id: string;
  workspace?: string;
}

export interface FeedCard {
  id: string;
  channel: string;
  priority: string;
  card_type: string;
  title: string;
  summary: string;
  markdown?: string;
  markdown_preview?: string;
  has_markdown?: boolean;
  images?: string[];
  image_urls?: string[];
  tags?: string[];
  dedup_key?: string;
  cooldown_sec?: number;
  actions?: FeedCardAction[];
  session_ref?: FeedSessionRef;
  created_at: number;
  updated_at?: number;
  read_at?: number | null;
  starred?: boolean;
  suppressed_count?: number;
}

export interface FeedUnreadCounts {
  all: number;
  stock: number;
  daily: number;
  agent: number;
  system: number;
  starred: number;
}

export interface ActiveLiveCard {
  id: string;
  channel: string;
  card_type: string;
  title: string;
  summary: string;
  tags?: string[];
  created_at: number;
  updated_at: number;
}

export interface TrendChange {
  date: string;
  group: string;
  label: string;
}

export interface TrendCandidate {
  id: string;
  name: string;
  reason: string;
}

export interface TrendCheck {
  text: string;
  passed: boolean;
}

export interface TrendRow extends TrendCandidate {
  change?: number;
  checks?: TrendCheck[];
  bars?: number[][];
  start?: string;
  group: string;
  label: string;
  score?: number;
  close?: number;
  ma10?: number;
  history: TrendChange[];
}

export interface TrendMarket {
  scanned: number;
  entries: TrendRow[];
}

export interface TrendSnapshot {
  market?: TrendMarket;
  enabled: boolean;
  symbols: string[];
  discovery: boolean;
  digest: boolean;
  alerts: boolean;
  revision: number;
  date: string;
  rows: TrendRow[];
  candidates: TrendCandidate[];
  running: boolean;
  error: string;
}

export interface BridgeReply {
  trend?: TrendSnapshot;
  cards?: FeedCard[];
  card?: FeedCard;
  next_cursor?: string | null;
  unread_counts?: FeedUnreadCounts;
  active_live_card?: ActiveLiveCard | null;
  updated?: number;
  accepted?: boolean;
  completed?: boolean;
  run_id?: string;
  action_id?: string;
  label?: string;
  name?: string;
  closed?: boolean;
  actions?: WorkspaceAction[];
  tasks?: TaskWireItem[];
  task?: TaskWireItem;
  ownersByCwd?: Record<string, string[]>;
  nextTaskCursor?: string;
  taskCommand?: string;
  committedCount?: number;
  boardPending?: boolean;
  deleted?: boolean;
  runEvents?: RunEvent[];
  pushAvailable?: boolean;
  pushError?: string;
  source?: string;
  watching?: boolean;
  jobs?: ScheduleJob[];
  runs?: ScheduleRun[];
  activeRuns?: ScheduleRun[];
  manualRunReceipts?: string[];
  timezone?: string;
  cursor?: SyncCursor;
  historyLeaf?: string | null;
  attachment?: UploadedAttachment;
  commands?: CommandRow[];
  runningSessionIds?: string[];
  runningSessions?: RunningRow[];
  idleSessionIds?: string[];
  path?: string;
  entries?: FileEntry[];
  text?: string;
  version?: string;
  models?: ModelOption[];
  current?: ModelOption;
  dispatched?: boolean;
  handled?: boolean;
  interaction?: PendingInteraction;
  state?: string;
  deletedSessionId?: string;
  desktopHandoff?: boolean; // Bridge field for daemon availability.
  canCreateWorkspace?: boolean;
  canRecallWorkspace?: boolean;
  cwd?: string;
  projects?: string[];
  workspaces?: WorkspaceRow[];
  agents?: AgentInfo[];
  token?: string;
  ca?: string;
  pin?: string;
  error?: string;
  session?: SessionState;
  sessions?: SessionRow[];
  total?: number;
  nextCursor?: number;
  messages?: ChatMessage[];
  historyCursor?: string;
  nextTextOffset?: number;
  liveText?: string;
  liveSeq?: number;
  liveThinking?: string;
  liveThinkSeq?: number;
  tools?: LiveTool[];
  toolDetail?: ToolDetails;
  image?: HistoryImage;
  promptError?: string;
}

export interface HistoryImage {
  mimeType: string;
  data: string;
}

export interface Payload {
  symbols?: string[];
  discovery?: boolean;
  digest?: boolean;
  alerts?: boolean;
  agent?: string;
  enabled?: boolean;
  device?: string;
  mutedSources?: string[];
  token?: string;
  includeJobs?: boolean;
  knownRuns?: string[];
  pendingManualRuns?: string[];
  source?: string;
  offset?: number;
  operation?: string;
  scheduleVersion?: number;
  prompt?: string;
  kind?: string;
  time?: string;
  at?: number;
  interval?: number;
  catchUp?: number;
  history?: boolean;
  path?: string;
  lookup?: string;
  cursor?: number;
  version?: string;
  revision?: number;
  archived?: boolean;
  name?: string;
  provider?: string;
  modelId?: string;
  thinkingLevel?: string;
  image?: string;
  attachments?: AttachmentRef[];
  runId?: string;
  mode?: string;
  pendingId?: string;
  answer?: boolean | string;
  ticket?: string;
  cwd?: string;
  id?: string;
  items?: TaskCommitItem[];
  patch?: TaskPatch;
  sourceSessionId?: string;
  phoneVoice?: boolean;
  taskCursor?: string;
  messageId?: string;
  requestId?: string;
  text?: string;
  channel?: string;
  read?: boolean;
  starred?: boolean;
  action_id?: string;
  action_key?: string;
}

export interface PendingSend {
  requestId: string;
  text: string;
  attachments: DraftAttachment[];
  steeringAfter?: string;
}

export interface QueuedSteering {
  id: string;
  sessionKey: string;
  afterId: string;
  text: string;
  imageCount: number;
  files: string[];
}

export interface OptimisticMessage {
  id: string;
  sessionKey: string;
  afterId: string;
  text: string;
  imageCount: number;
  files: string[];
  sending: boolean;
}

export class BridgeFailure extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}
