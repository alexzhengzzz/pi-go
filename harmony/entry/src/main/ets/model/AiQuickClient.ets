import { http } from '@kit.NetworkKit';

// 手机直连 DashScope（OpenAI 兼容模式）的一次性轻量问答客户端。
// 仅供本地轻量 AI 场景使用（待办一句话拆解等），不经过配对电脑链路。
export const AI_QUICK_BASE_URL = 'https://dashscope.aliyuncs.com/compatible-mode/v1';
export const AI_QUICK_API_KEY = 'sk-7c3c64cf696e45208da4b7479413eec4';
export const AI_QUICK_MODEL = 'deepseek-v4.1-flash';

const AI_QUICK_CONNECT_TIMEOUT = 8000;
const AI_QUICK_READ_TIMEOUT = 45000;
// 硬性总超时：readTimeout 在「连接已建立但服务端不吐数据」时可能不触发，
// 用 Promise.race 兜底，保证「拆解中」状态最多持续这么久。
const AI_QUICK_TOTAL_TIMEOUT = 50000;
export const AI_QUICK_USER_TEXT_LIMIT = 2000;

interface AiQuickMessage {
  role: string;
  content: string;
}

interface AiQuickRequestBody {
  model: string;
  messages: AiQuickMessage[];
  temperature: number;
}

interface AiQuickReplyMessage {
  role?: string;
  content?: string;
}

interface AiQuickReplyChoice {
  message?: AiQuickReplyMessage;
}

interface AiQuickReplyError {
  message?: string;
  code?: string;
}

interface AiQuickReply {
  choices?: AiQuickReplyChoice[];
  error?: AiQuickReplyError;
}

export function aiQuickErrorText(error: Error): string {
  const reason = error.message || '';
  if (reason === 'ai_quick_rate_limited') return '触发限流，稍等几秒再试';
  if (reason === 'ai_quick_timeout') return 'AI 响应超时，请重试';
  if (reason.startsWith('ai_quick_denied:')) return `AI 服务拒绝了请求（${reason.slice('ai_quick_denied:'.length)}）`;
  if (reason.startsWith('ai_quick_http:')) return `AI 接口异常（${reason.slice('ai_quick_http:'.length)}）`;
  if (reason === 'ai_quick_empty') return 'AI 没有返回内容，可重试';
  if (reason === 'ai_quick_invalid_response') return 'AI 返回无法解析，可重试';
  if (reason === 'ai_quick_oversize') return '这句话太长了，请拆短一点';
  if (reason === 'ai_quick_network') return '网络连接失败，请检查网络后重试';
  return 'AI 拆解失败，可直接手填或稍后重试';
}

// 发送一组 system + user 消息，返回 assistant 回复全文。
// 失败抛 Error，message 为稳定的机读码（见 aiQuickErrorText）。
export async function aiQuickChat(systemText: string, userText: string, totalTimeoutMs: number = AI_QUICK_TOTAL_TIMEOUT): Promise<string> {
  const sentence = userText.trim().slice(0, AI_QUICK_USER_TEXT_LIMIT);
  if (!sentence) throw new Error('ai_quick_empty');
  const requestBody: AiQuickRequestBody = {
    model: AI_QUICK_MODEL,
    messages: [
      { role: 'system', content: systemText },
      { role: 'user', content: sentence },
    ],
    temperature: 0.2,
  };
  const req = http.createHttp();
  let timer: number | undefined;
  try {
    const deadline = new Promise<string>((_resolve: (value: string) => void, reject: (reason: Error) => void): void => {
      timer = setTimeout((): void => {
        reject(new Error('ai_quick_timeout'));
      }, totalTimeoutMs);
    });
    return await Promise.race([performAiQuickRequest(req, requestBody), deadline]);
  } catch (error) {
    const message = error instanceof Error ? error.message : `${error}`;
    if (message.startsWith('ai_quick_')) throw new Error(message);
    throw new Error('ai_quick_network');
  } finally {
    if (timer !== undefined) clearTimeout(timer);
    req.destroy();
  }
}

async function performAiQuickRequest(req: http.HttpRequest, requestBody: AiQuickRequestBody): Promise<string> {
  const headers: Record<string, string> = {
    'Content-Type': 'application/json',
    'Authorization': `Bearer ${AI_QUICK_API_KEY}`,
  };
  const opts: http.HttpRequestOptions = {
    method: http.RequestMethod.POST,
    header: headers,
    expectDataType: http.HttpDataType.STRING,
    usingCache: false,
    usingProxy: false,
    maxRedirects: 0,
    connectTimeout: AI_QUICK_CONNECT_TIMEOUT,
    readTimeout: AI_QUICK_READ_TIMEOUT,
    extraData: JSON.stringify(requestBody),
  };
  const response = await req.request(`${AI_QUICK_BASE_URL}/chat/completions`, opts);
  let reply: AiQuickReply | undefined;
  try {
    reply = JSON.parse(response.result as string) as AiQuickReply;
  } catch {
    reply = undefined;
  }
  if (reply?.error) {
    const code = (reply.error.code ?? '').trim();
    if (code === 'limit_requests' || code === 'limit_tokens' || code.startsWith('Throughput')) {
      throw new Error('ai_quick_rate_limited');
    }
    const detail = (reply.error.message ?? code).trim().slice(0, 80);
    throw new Error(`ai_quick_denied:${detail || code || 'rejected'}`);
  }
  if (response.responseCode < 200 || response.responseCode >= 300) {
    throw new Error(`ai_quick_http:http_${response.responseCode}`);
  }
  if (!reply) throw new Error('ai_quick_invalid_response');
  const choices = reply.choices ?? [];
  const content = choices.length > 0 ? (choices[0].message?.content ?? '') : '';
  const text = content.trim();
  if (!text) throw new Error('ai_quick_empty');
  if (text.length > 20000) throw new Error('ai_quick_oversize');
  return text;
}
