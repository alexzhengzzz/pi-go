import type { WorkspaceAction } from './PiGoTypes';
import { TASK_DRAFT_FORMAT_GUIDE } from '../ActionTasks';
import { DECISION_CARD_FORMAT_GUIDE } from '../DecisionCards';

// 系统预制的通用快捷胶囊：候选列表固定，所有工作区都从这 4 个里挑选绑定。
// 与 decisions 工作区 .pi-go/actions.json 保持一致。
export const PRESET_QUICK_ACTIONS: WorkspaceAction[] = [
  {
    id: 'clarify-meeting',
    label: '梳理遗留',
    mode: 'fill',
    prompt: '请使用 action-planner 技能的【阶段一：发散澄清】。下面是我刚回忆起来的遗留问题或零散信息，先帮我用 3-5 行复述核心事实，并最多追问 2-3 个卡住落地的缺口（责任人/闭环时间/边界），不要急着硬拆待办：\n\n',
  },
  {
    id: 'extract-tasks',
    label: '拆解待办',
    mode: 'send',
    prompt: '请基于当前会话已经对齐的内容，按四象限（Q1–Q4）拆解出事项、行动计划、责任人和闭环时间，方便我在手机上点选修改后一键落盘。如果有尚未拍板的事项，可在其 plan 开头标注 `[待决策]` 并简写备选方向。\n\n' + TASK_DRAFT_FORMAT_GUIDE,
  },
  {
    id: 'daily-review',
    label: '今日盘点',
    mode: 'send',
    prompt: '请读取 .pi-go/tasks.json，按「已逾期 / 今日重点 Q1-Q2 / 需催办的责任人」给我做一份简洁的今日行动盘点。',
  },
  {
    id: 'project-decision',
    label: '关键决策',
    mode: 'fill',
    prompt: '请担任我的项目决策顾问。我是项目主管，需要对关键交互设计、项目范围、优先级、技术取舍或上线节奏做决定。根据我在下方补充的问题和当前会话的背景，做一次缜密、充分的决策推演。\n\n要求：\n1. 聊天正文先用 2-3 句话直接拍板结论（“我明确建议选 X”），不要在正文和卡片里重复写两遍；\n2. 把完整、充分的论证全部写进下方的决策卡字段里：讲清当前条件下哪几个核心取舍让 X 最正确，比较 2–3 个可行方案各自真正的收益依据、代价和最担心的风险，说明为什么其他方案排在后面，并明确关键假设、改判条件和团队现在可执行的第一步；\n3. 已有信息足够时直接拍板，不要以“各有利弊”敷衍收尾；没有具体决策题目时先问我要决定什么。\n\n' + DECISION_CARD_FORMAT_GUIDE + '\n\n这次要决定的问题：',
  },
];

// 绑定关系按工作区存：{ [cwd]: string[] }，value 是 PRESET_QUICK_ACTIONS 里的 id。
export const QUICK_ACTION_BINDINGS_SETTING = 'quick_action_bindings_v1';
const QUICK_ACTION_LIMIT = 4;

export interface QuickActionHost {
  readSetting: (key: string) => string;
  saveSetting: (key: string, value: string) => Promise<void>;
}

function presetById(id: string): WorkspaceAction | undefined {
  return PRESET_QUICK_ACTIONS.find((action: WorkspaceAction): boolean => action.id === id);
}

function sanitizeIdList(raw: Object | null | undefined): string[] {
  if (!raw || !Array.isArray(raw)) return [];
  const ids: string[] = [];
  const seen = new Set<string>();
  for (const entry of raw as string[]) {
    if (typeof entry !== 'string') continue;
    const id = entry.trim();
    if (!id || seen.has(id) || !presetById(id)) continue;
    seen.add(id);
    ids.push(id);
    if (ids.length >= QUICK_ACTION_LIMIT) break;
  }
  return ids;
}

@ObservedV2
export class QuickActionState {
  @Trace items: WorkspaceAction[] = [];
  @Trace saving: boolean = false;
  @Trace error: string = '';
}

// 快捷胶囊是「系统预制 + 按工作区绑定」：
// - 候选固定为 PRESET_QUICK_ACTIONS，所有工作区看到的可添加列表都一样。
// - 每个工作区独立记录绑定了哪几个，切换工作区时刷新 items。
export class QuickActionController {
  readonly state: QuickActionState = new QuickActionState();
  private readonly host: QuickActionHost;
  private restored: boolean = false;
  private bindings: Map<string, string[]> = new Map();
  private currentCwd: string = '';

  constructor(host: QuickActionHost) {
    this.host = host;
  }

  restore(): void {
    if (this.restored) return;
    this.restored = true;
    try {
      const raw = this.host.readSetting(QUICK_ACTION_BINDINGS_SETTING);
      if (raw) {
        const parsed = JSON.parse(raw) as Record<string, string[]>;
        if (parsed && typeof parsed === 'object') {
          for (const key of Object.keys(parsed)) {
            const ids = sanitizeIdList(parsed[key] as Object);
            if (ids.length) this.bindings.set(key, ids);
          }
        }
      }
    } catch {
      this.bindings.clear();
    }
    this.refreshItems();
  }

  // 工作区切换时调用；空字符串表示未选工作区，此时不展示任何胶囊。
  setWorkspace(cwd: string): void {
    const next = cwd.trim();
    if (next === this.currentCwd) return;
    this.currentCwd = next;
    this.refreshItems();
  }

  workspace(): string {
    return this.currentCwd;
  }

  isAdded(id: string): boolean {
    return (this.bindings.get(this.currentCwd) ?? []).includes(id);
  }

  // 从 @Trace items 派生候选，让添加/移除后半模态列表立即刷新。
  candidates(): WorkspaceAction[] {
    return PRESET_QUICK_ACTIONS.filter((action: WorkspaceAction): boolean =>
      !this.state.items.some((item: WorkspaceAction): boolean => item.id === action.id));
  }

  async add(action: WorkspaceAction): Promise<boolean> {
    if (this.state.saving || !this.currentCwd) return false;
    const preset = presetById(action.id);
    if (!preset) return false;
    if (this.isAdded(preset.id)) return true;
    const previous = this.bindings.get(this.currentCwd) ?? [];
    if (previous.length >= QUICK_ACTION_LIMIT) {
      this.state.error = `每个工作区最多绑定 ${QUICK_ACTION_LIMIT} 个快捷胶囊。`;
      return false;
    }
    return this.commit(this.currentCwd, previous.concat([preset.id]));
  }

  async remove(id: string): Promise<boolean> {
    if (this.state.saving || !this.currentCwd || !this.isAdded(id)) return false;
    const previous = this.bindings.get(this.currentCwd) ?? [];
    return this.commit(this.currentCwd, previous.filter((entry: string): boolean => entry !== id));
  }

  private refreshItems(): void {
    const ids = this.bindings.get(this.currentCwd) ?? [];
    const items: WorkspaceAction[] = [];
    for (const id of ids) {
      const preset = presetById(id);
      if (preset) items.push(preset);
    }
    this.state.items = items;
  }

  private async commit(cwd: string, next: string[]): Promise<boolean> {
    this.state.saving = true;
    this.state.error = '';
    const previous = this.bindings.get(cwd);
    if (next.length) this.bindings.set(cwd, next);
    else this.bindings.delete(cwd);
    this.refreshItems();
    try {
      const payload: Record<string, string[]> = {};
      this.bindings.forEach((ids: string[], key: string): void => { payload[key] = ids; });
      await this.host.saveSetting(QUICK_ACTION_BINDINGS_SETTING, JSON.stringify(payload));
      return true;
    } catch {
      if (previous) this.bindings.set(cwd, previous);
      else this.bindings.delete(cwd);
      this.refreshItems();
      this.state.error = '保存失败，请重试。';
      return false;
    } finally {
      this.state.saving = false;
    }
  }
}
