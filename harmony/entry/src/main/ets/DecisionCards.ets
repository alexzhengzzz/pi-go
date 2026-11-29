export interface DecisionOption {
  key: string;
  label: string;
  summary: string;
  reason: string;
  tradeoff: string;
}

export interface DecisionItem {
  id: string;
  topic: string;
  context: string;
  preferred: string;
  thinking: string;
  options: DecisionOption[];
}

export interface DecisionCard {
  title: string;
  nextHint: string;
  items: DecisionItem[];
}

interface RawDecisionOption {
  key?: string;
  id?: string;
  label?: string;
  title?: string;
  summary?: string;
  reason?: string;
  pros?: string;
  tradeoff?: string;
  cons?: string;
  risk?: string;
}

interface RawDecisionItem {
  id?: string;
  topic?: string;
  title?: string;
  question?: string;
  context?: string;
  preferred?: string;
  prefer?: string;
  recommended?: string;
  thinking?: string;
  rationale?: string;
  options?: RawDecisionOption[];
}

interface RawDecisionPayload {
  title?: string;
  nextHint?: string;
  items?: RawDecisionItem[];
}

const OPTION_KEYS: string[] = ['A', 'B', 'C', 'D', 'E', 'F'];

export const PENDING_DECISION_PREFIX = '[待决策]';

export const DECISION_CARD_FORMAT_GUIDE =
  '请使用 ```pigo-decisions JSON 代码块输出结构化决策卡，格式为 ' +
  '{"title":"决策主题","items":[{"id":"1","topic":"事项或问题","context":"背景（可选）","preferred":"A","thinking":"综合思考与推荐原因","options":[{"key":"A","label":"方案名","summary":"一句话做法","reason":"核心收益","tradeoff":"代价与风险"},{"key":"B","label":"方案名","summary":"一句话做法","reason":"核心收益","tradeoff":"代价与风险"}]}]}。';

export const SYSTEM_DECISION_TRIGGER_PROMPT =
  '请基于当前会话的内容，梳理出需要拍板的事项或关键分叉点。对每一项给出 A/B 可行方案、明确标注推荐项（preferred），并写清综合思考（thinking）、收益（reason）与代价风险（tradeoff）。\n\n' +
  DECISION_CARD_FORMAT_GUIDE +
  '\n\n如果当前会话还没有明确议题，请先简短问我这次要决定的问题。';

function cleanLine(value?: string, limit: number = 300): string {
  if (typeof value !== 'string') return '';
  return value.replace(/\r\n?/g, '\n').trim().slice(0, limit);
}

export function isDecisionCardLanguage(language?: string): boolean {
  const lower = (language ?? '').trim().toLowerCase();
  return lower === 'pigo-decisions' || lower === 'pigo-choices';
}

export function isPendingDecisionPlan(plan?: string): boolean {
  const trimmed = (plan ?? '').trim();
  return trimmed.startsWith(PENDING_DECISION_PREFIX) || trimmed.startsWith('【待决策】');
}

export function parseDecisionCard(raw: string): DecisionCard | undefined {
  const trimmed = raw.trim();
  if (!trimmed) return undefined;
  let parsed: RawDecisionPayload | RawDecisionItem[];
  try {
    parsed = JSON.parse(trimmed) as RawDecisionPayload | RawDecisionItem[];
  } catch {
    return undefined;
  }
  const rawItems: RawDecisionItem[] = Array.isArray(parsed)
    ? parsed
    : (Array.isArray(parsed.items) ? parsed.items : []);
  if (!rawItems.length) return undefined;

  const title = !Array.isArray(parsed) && cleanLine(parsed.title, 80)
    ? cleanLine(parsed.title, 80)
    : '方案决策确认';
  const nextHint = !Array.isArray(parsed) ? cleanLine(parsed.nextHint, 80) : '';

  const items: DecisionItem[] = [];
  for (let i = 0; i < rawItems.length && items.length < 20; i++) {
    const entry = rawItems[i];
    if (!entry || typeof entry !== 'object') continue;
    const topic = cleanLine(entry.topic ?? entry.title ?? entry.question, 120);
    if (!topic) continue;
    const rawOptions = Array.isArray(entry.options) ? entry.options : [];
    const options: DecisionOption[] = [];
    const seenKeys = new Set<string>();
    for (let j = 0; j < rawOptions.length && options.length < 6; j++) {
      const opt = rawOptions[j];
      if (!opt || typeof opt !== 'object') continue;
      const label = cleanLine(opt.label ?? opt.title, 80);
      if (!label) continue;
      const rawKey = cleanLine(opt.key ?? opt.id, 8).toUpperCase();
      const key = rawKey && !seenKeys.has(rawKey)
        ? rawKey
        : (OPTION_KEYS[options.length] ?? `${options.length + 1}`);
      seenKeys.add(key);
      options.push({
        key: key,
        label: label,
        summary: cleanLine(opt.summary, 240),
        reason: cleanLine(opt.reason ?? opt.pros, 320),
        tradeoff: cleanLine(opt.tradeoff ?? opt.cons ?? opt.risk, 320),
      });
    }
    if (!options.length) continue;

    const rawPreferred = cleanLine(entry.preferred ?? entry.prefer ?? entry.recommended, 8).toUpperCase();
    const preferred = options.some((opt: DecisionOption): boolean => opt.key === rawPreferred) ? rawPreferred : '';
    const itemId = cleanLine(entry.id, 32) || `d-${i + 1}`;
    items.push({
      id: itemId,
      topic: topic,
      context: cleanLine(entry.context, 240),
      preferred: preferred,
      thinking: cleanLine(entry.thinking ?? entry.rationale, 800),
      options: options,
    });
  }

  if (!items.length) return undefined;
  return { title: title, nextHint: nextHint, items: items };
}

export function optionByKey(item: DecisionItem, key: string): DecisionOption | undefined {
  if (!key) return undefined;
  return item.options.find((opt: DecisionOption): boolean => opt.key === key);
}

export function formatDecisionReply(card: DecisionCard, selections: Record<string, string>): string {
  const lines: string[] = [`决策确认（${card.title}）：`];
  let decidedCount = 0;
  let deferredCount = 0;

  for (let i = 0; i < card.items.length; i++) {
    const item = card.items[i];
    const chosenKey = selections[item.id] ?? '';
    const chosen = optionByKey(item, chosenKey);
    if (chosen) {
      decidedCount += 1;
      lines.push(`${i + 1}. ${item.topic} → 选 ${chosen.key}（${chosen.label}）`);
    } else {
      deferredCount += 1;
      const pref = optionByKey(item, item.preferred);
      const prefHint = pref ? `，AI 推荐 ${pref.key}` : '';
      lines.push(`${i + 1}. ${item.topic} → 暂缓拍板（先带回看板${prefHint}）`);
    }
  }

  lines.push('');
  if (deferredCount > 0 && decidedCount > 0) {
    lines.push('请按以上结果继续：已拍板的事项直接给出可执行方案；暂缓拍板的事项若需落盘为待办，请在 plan 开头标注 `[待决策]` 并精简保留 A/B 对比与推荐项，方便我过两天再进会话拍板。');
  } else if (deferredCount > 0) {
    lines.push('以上事项暂缓拍板，如需先落盘到待办看板，请在每条的 plan 开头标注 `[待决策]` 并保留 A/B 简要对比与推荐项，方便我过两天再决定。');
  } else {
    lines.push('请按以上已确认的方案继续推进；如已具备落盘条件，请输出 ```pigo-tasks``` 待办草案，若仍有下一层关键分叉可继续输出 ```pigo-decisions``` 决策卡。');
  }

  return lines.join('\n');
}

export function formatDecisionFollowUpPrompt(item: DecisionItem): string {
  const names = item.options.map((opt: DecisionOption): string => `${opt.key}（${opt.label}）`).join(' / ');
  return `关于「${item.topic}」，我还拿不准。请围绕现有方案（${names}）进一步拆解具体落地步骤、关键风险或下一层分支，并继续输出 \`\`\`pigo-decisions\`\`\` 决策卡帮我拍板。`;
}

export function buildPendingTaskFollowUpPrompt(
  title: string,
  quadrant: string,
  owner: string,
  dueAt: string,
  plan: string,
): string {
  const planLine = plan ? `\n当前待决上下文：\n${plan}` : '';
  return `请围绕待决策事项「${title}」（${quadrant}，责任人：${owner}，闭环时间：${dueAt || '待定'}）展开方案对比与拍板。${planLine}\n\n请给出 A/B 可行方案、明确推荐项与详细思考，并输出 \`\`\`pigo-decisions\`\`\` 决策卡，方便我直接点选拍板。`;
}
