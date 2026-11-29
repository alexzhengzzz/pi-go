export interface DecisionOption {
  key: string;
  label: string;
  summary: string;
  reason: string;
  tradeoff: string;
  whyNot: string;
}

export interface DecisionItem {
  id: string;
  topic: string;
  context: string;
  preferred: string;
  thinking: string;
  assumptions: string;
  firstStep: string;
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
  whyNot?: string;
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
  assumptions?: string;
  reversalCondition?: string;
  firstStep?: string;
  nextStep?: string;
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
  '请严格使用 ```pigo-decisions JSON 代码块输出结构化决策卡（不要在卡片里敷衍写一句摘要，必须把完整、缜密的推理直接写进字段中，可用 \\n 分段）：\n' +
  '{"title":"决策主题","items":[{"id":"1","topic":"待决策的核心问题","context":"当前约束、背景与真正要解决的矛盾","preferred":"A","thinking":"完整推演过程：为什么在当前条件下明确推荐 A？核心判断标准和关键取舍是什么？为什么其他方案排在后面？（请写出充分、具体的依据，不少于 3 点或 2 段）","assumptions":"关键前提与改判条件：这个结论依赖什么假设？出现什么具体证据或条件变化时应该改选其他方案？","firstStep":"拍板后立刻可执行的第一步具体动作","options":[{"key":"A","label":"方案名","summary":"具体怎么做（说清关键机制与范围）","reason":"充分的收益与支撑依据（结合当前约束讲透为什么成立）","tradeoff":"真实代价、隐性成本与最值得担心的风险","whyNot":"如果放弃此方案或它的核心短板是什么（可选）"},{"key":"B","label":"方案名","summary":"具体怎么做","reason":"充分的收益与支撑依据","tradeoff":"真实代价与最值得担心的风险","whyNot":"为什么当前排在推荐方案后面"}]}]}。';

function cleanTextBlock(value?: string, limit: number = 1000): string {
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

  const title = !Array.isArray(parsed) && cleanTextBlock(parsed.title, 80)
    ? cleanTextBlock(parsed.title, 80)
    : '方案决策确认';
  const nextHint = !Array.isArray(parsed) ? cleanTextBlock(parsed.nextHint, 80) : '';

  const items: DecisionItem[] = [];
  for (let i = 0; i < rawItems.length && items.length < 20; i++) {
    const entry = rawItems[i];
    if (!entry || typeof entry !== 'object') continue;
    const topic = cleanTextBlock(entry.topic ?? entry.title ?? entry.question, 160);
    if (!topic) continue;
    const rawOptions = Array.isArray(entry.options) ? entry.options : [];
    const options: DecisionOption[] = [];
    const seenKeys = new Set<string>();
    for (let j = 0; j < rawOptions.length && options.length < 6; j++) {
      const opt = rawOptions[j];
      if (!opt || typeof opt !== 'object') continue;
      const label = cleanTextBlock(opt.label ?? opt.title, 100);
      if (!label) continue;
      const rawKey = cleanTextBlock(opt.key ?? opt.id, 8).toUpperCase();
      const key = rawKey && !seenKeys.has(rawKey)
        ? rawKey
        : (OPTION_KEYS[options.length] ?? `${options.length + 1}`);
      seenKeys.add(key);
      options.push({
        key: key,
        label: label,
        summary: cleanTextBlock(opt.summary, 500),
        reason: cleanTextBlock(opt.reason ?? opt.pros, 1000),
        tradeoff: cleanTextBlock(opt.tradeoff ?? opt.cons ?? opt.risk, 1000),
        whyNot: cleanTextBlock(opt.whyNot, 600),
      });
    }
    if (!options.length) continue;

    const rawPreferred = cleanTextBlock(entry.preferred ?? entry.prefer ?? entry.recommended, 8).toUpperCase();
    const preferred = options.some((opt: DecisionOption): boolean => opt.key === rawPreferred) ? rawPreferred : '';
    const itemId = cleanTextBlock(entry.id, 32) || `d-${i + 1}`;
    items.push({
      id: itemId,
      topic: topic,
      context: cleanTextBlock(entry.context, 600),
      preferred: preferred,
      thinking: cleanTextBlock(entry.thinking ?? entry.rationale, 2400),
      assumptions: cleanTextBlock(entry.assumptions ?? entry.reversalCondition, 800),
      firstStep: cleanTextBlock(entry.firstStep ?? entry.nextStep, 600),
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
    lines.push('请按以上已确认的方案继续推进；如已具备落盘条件，请输出 ```pigo-tasks JSON 待办草案（格式：{"title":"待办主题","items":[{"title":"事项","plan":"行动计划","owner":"我","quadrant":"Q1","dueAt":"YYYY-MM-DD HH:mm"}]}），若仍有下一层关键分叉可继续输出 ```pigo-decisions``` 决策卡。');
  }

  return lines.join('\n');
}

export function formatDecisionFollowUpPrompt(item: DecisionItem): string {
  const names = item.options.map((opt: DecisionOption): string => `${opt.key}（${opt.label}）`).join(' / ');
  return `关于「${item.topic}」，我还觉得论证不够充分。请围绕现有方案（${names}）更深入地补充依据、关键边界条件、具体落地步骤与潜在风险，并继续输出 \`\`\`pigo-decisions\`\`\` 决策卡帮我拍板。`;
}

export function buildPendingTaskFollowUpPrompt(
  title: string,
  quadrant: string,
  owner: string,
  dueAt: string,
  plan: string,
): string {
  const planLine = plan ? `\n当前待决上下文：\n${plan}` : '';
  return `请围绕待决策事项「${title}」（${quadrant}，责任人：${owner}，闭环时间：${dueAt || '待定'}）展开深度方案推演与拍板。${planLine}\n\n请充分论证为什么推荐该方案、其他方案排在后面的原因、关键假设与改判条件以及落地第一步，并输出完整的决策卡：\n${DECISION_CARD_FORMAT_GUIDE}`;
}
