# 待办 AI 一句话拆解

## 背景与前提

待办数据是纯端侧存储：任务主表在手机本机 Preferences（`action_tasks_local_v1`，上限 500 条），不依赖配对电脑在线，也不落任何远端服务器。`syncAll()` 只做首次迁移导入（`action_tasks_migrated_v1` 标记）与责任人名单合并，手机端不向电脑写任务。本功能不改变这个前提：AI 拆解只产出「草案」，落盘仍在本机完成，系统日历写入保持可选。

现状缺口：待办「+ 新建」（FeedHomePage 头部 `feed-todo-new`、TakeoverConsolePage、PiGoPageStore 快捷入口）打开 `openManualDraft()` 后只有一张空白草案卡，想一次录入多件事必须逐条手填；会话侧的「拆解待办」胶囊需要先有一段对话背景，冷启动时无处可用。

## 功能定义

在新建草案弹层（`ActionDraftOverlay`，非编辑模式）顶部提供「一句话 AI 拆解」输入行：用户输入一句话（例：「周五前完成上线准备：改文案、找设计确认海报、跟老板对预算」），点 ✨ 按键后由手机**直连大模型 API**把这句话分解为多条结构化事项，追加进当前草案列表。AI 只填草案，不直接落盘；每条仍可点选改象限、责任人、闭环时间、日程开关，确认前全部可删可改，与「会话聊完 → 拆解待办 → 草案点选 → 一键落盘」的既有闭环保持同一条心智路径。

## 交互设计

1. 入口位置：草案弹层头部「+ 新增」行下方、错误条上方，插入一条 AI 输入行：`TextInput(placeholder: '一句话让 AI 拆成多条事项…')` + ✨ 按钮（`sys.symbol.wand_and_stars`，accent 色）。编辑模式（`editingTaskId` 非空）整行隐藏。
2. 新建草案默认**空列表**（不预置空白卡），空态居中引导「一句话让 AI 拆成多条事项 / 或点右上角 + 新增手动填写」；AI 拆解结果从 #1 开始编号，手填走「+ 新增」。
2. 触发：点 ✨ 按钮或键盘提交。句子 trim 后非空才可用；输入长度上限 2000 字符。
3. 进行中：按钮显示「拆解中…」，输入行与按钮禁用，关闭弹层可直接放弃。
4. 结果：解析成功后将 items **追加**到 `state.draftItems` 尾部（保留用户已填的条目），按标题精确去重（忽略首尾空白）；行下提示「AI 拆出 N 条，点选修改后落盘」。解析出的 owner 自动并入 ownersList 供点选。
5. 失败：连接失败/限流/超时/返回格式坏 → 输入行下方红字提示（`aiError`），已填内容不受影响，可重试或手填。
6. 与配对电脑完全无关：未配对、电脑离线时功能照常可用（仅需手机联网）。

## 数据流

```
ActionDraftOverlay AI 输入行
  → ActionTaskController.decomposeDraft(sentence)       // 手机端
  → aiQuickChat(system 提示词, 一句话)                   // AiQuickClient.ets 直连
  → POST https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions
      { model: deepseek-v4.1-flash, messages: [system, user], temperature: 0.2 }
  → assistant 回复全文
  → findTaskDraftBlock() 剥 ```pigo-tasks 围栏           // ActionTasks.ets
  → parseActionTaskDraft()                               // 复用既有容错解析
  → state.draftItems 去重追加 → 用户点选修改 → commitDraft()
  → 本机 Preferences 落盘（+ 可选系统日历）
```

`sourceSessionId` 沿用 `state.draftSessionId`，落盘后的事项保留「进会话跟进」能力。

## 直连客户端（AiQuickClient.ets）

- 端点：`https://dashscope.aliyuncs.com/compatible-mode/v1`（OpenAI 兼容模式），Bearer 鉴权，key 与模型为模块常量。
- 模型：`deepseek-v4.1-flash`（该 key 实测可用；`qwen-plus`/`qwen-max`/`qwen-flash` 均为 Model.AccessDenied，`qwen-turbo` 持续限流）。备选 `kimi-k3.1-pro` 同 key 可用。
- 超时：连接 8s、读取 45s；回复空/超 2 万字符按失败处理。
- 错误映射为稳定机读码再转人话：`ai_quick_rate_limited`（限流→「触发限流，稍等几秒再试」）、`ai_quick_denied:<detail>`、`ai_quick_http:<code>`、`ai_quick_invalid_response`、`ai_quick_empty`、`ai_quick_oversize`、`ai_quick_network`。

## 提示词契约

system 提示词 = 拆解指令 + `TASK_DRAFT_FORMAT_GUIDE`（现有 ```pigo-tasks JSON 块契约）+ 当前时间（含星期）+ **未来七天日期对照表**（`aiTaskDecomposeSystemPrompt()` 生成，如「2026-12-18 周五」），并约定「周X/下周X」必须从对照表取日期、「月底前」等其他表述按当前日期推算、已过时刻顺延明天。对照表让模型不做星期算术，实测消除了「周五算成周四」「下周一算成今天」的偏差；周日时「下周X」与「周X」同义。user 消息即原句。解析侧零新增逻辑：`findTaskDraftBlock` 提取围栏块（容忍未闭合尾块），`parseActionTaskDraft` 已容错 JSON 瑕疵、字段别名、象限归一化、owner 默认「我」；围栏缺失时整段兜底解析一次，仍失败按格式异常处理，不猜。

## 手机端落点

- `ActionTaskState` 新增 `aiSentence` / `aiDecomposing` / `aiError` / `aiNotice`。
- `ActionTaskController.decomposeDraft()`：空句/编辑模式/进行中直接短路；成功去重追加并合并 owner；失败只写 `aiError`，不动 `draftItems`。`openDraft` / `openManualDraft` / `openTaskEditor` / `closeDraft` 均重置 AI 状态。
- `ActionDraftOverlay` 插入 AI 输入行 @Builder；三处「+ 新建」入口零改动自动获得该能力。

## 边界与限制

- key 为硬编码常量，后续如需多环境可迁移到设置项；目前不做用户可见配置。
- 单次弹层内不限次数，进行中禁用重复触发。
- 失败静默安全：所有失败只写 `aiError`，已填条目原样保留；AI 结果永远追加不覆盖，删改权在用户。
- 隐私：句子经 HTTPS 直发 DashScope；与配对电脑链路互不影响。

## 验收标准

1. 输入「周五前完成上线准备：改文案、找设计确认海报、跟老板对预算」，数秒内草案列表追加 3-4 条事项，各含象限/责任人/推算出的闭环时间（周五口径）。✅ 已实测。
2. 逐条改象限、责任人、时间后「确认落盘」，待办看板按四象限出现对应事项；勾日程的条目系统日历可见。
3. 未配对状态点「+ 新建」：AI 拆解照常工作，手填路径不受影响。
4. 限流/断网：红字提示，已填条目原样保留，重试成功后正常追加。
5. AI 返回非 pigo-tasks 文本：按格式异常处理，不落任何条目。
6. 自动化：`test/ai-quick-decompose.test.mjs` 覆盖请求构造、错误码映射、围栏提取、去重追加、失败保护、空列表起编号与提示词契约；`zsh harmony/scripts/build-harmony.sh` 通过 ArkTS 编译与签名 HAP 打包。

## 真机测试记录（2026-12-13，hdc + uitest 注入，设备 4DV0224B06009349）

| # | 输入句 | 结果 |
| --- | --- | --- |
| 1 | 周五前完成上线准备：改文案、找设计确认海报、跟老板对预算 | 3 条，Q1，预算条带 [待决策] A/B 方向；修复后周五=12-18 ✅ |
| 2 | 下周一前张三交周报、李四修完登录bug、我约客户复盘会 | 3 条，责任人张三/李四/我各归其主；修复后下周一=12-14 ✅ |
| 3 | 周末把家里收拾一下，买菜做饭，顺便给妈打个电话 | 4 条，象限分化合理（收拾 Q2 / 买菜做饭 Q3）✅ |
| 4 | 考虑要不要把数据库从MySQL换成PostgreSQL，还没想好，月底前定 | 4 条：调研→PoC→[待决策]拍板(A/B/C)→ADR 同步；月底前=12-31 ✅；日程开关按条区分（4 条·2 入日程）✅ |
| 5 | Before Friday: review PRD, sync with design team, prepare demo for boss | 英文输入 → 3 条中文事项 ✅ |
| 6 | 明天下午三点前把发票报销了 | 1 条，2026-12-14 15:00 精确 ✅ |
| 7 | （空输入点 AI 拆解） | 红字「请先输入一句话再拆解」，已有条目不动 ✅ |

实测发现并已修复：① 相对日期缺星期/时刻基准 → 提示词注入当前时间 + 未来七天对照表；② 「+ 新建」预置空白卡导致 AI 条目从 #2 起 → 默认空列表 + 空态引导。测试草案均未落盘，看板原有 3 条任务零污染。`npm test` 311/311 通过。
