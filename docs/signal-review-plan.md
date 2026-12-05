# 买卖点复盘系统 · 计划（v0）

> 目标：把 pi-go 每天推送的买卖点，从「一条消息」变成「一份可结算、可统计、可迭代的账本」，
> 每个交易日收盘后自动出复盘，每周末自动出胜率/期望/环境依赖报告。

---

## 0. 一句话判断

**你现在缺的不是分析能力，是「信号账本」。**

- 生成能力已有：pi-go 定时任务 + easy-tdx（`chanlun` / `indicator` / `screen` / `backtest`）；
- 数据能力已有：本机 `easy-tdx` CLI 全 A 股日K/分时/板块/资金流，dashboard 有 `data.parquet` 全市场快照与交易日历；
- 缺的是：**信号当天没有以结构化形式落盘** → 事后只能靠通知文本「抠」，口径漂移、无法批量结算、无法统计胜率。

所以复盘的第一步不是「写复盘报告」，而是**先立账本**（P0），再结算（P1），再统计与归因（P2/P3）。顺序反了，做出来的复盘是好看但不可信的。

---

## 1. 现状盘点（可复用资产）

| 资产 | 位置 | 能拿来干什么 |
|---|---|---|
| pi-go 定时任务 | `~/.pi-go/daemon/schedules.json` + `host/daemon/schedules.mjs` | `daily HH:MM` 触发 agent 跑 prompt；运行结果落 `~/.pi-go/run-results/`，推送经 `host/bridge/run-push.mjs` |
| pi-go 推送 CLI | `host/scripts/pigo-notify.mjs`（`pigo-notify --title/--body/--severity/--cwd/--artifact`） | 复盘报告生成后推手机，带 artifact 相对路径可点开 |
| easy-tdx | `/Users/alex/zmh/repo/easy_tdx/.venv/bin/easy-tdx` | `chanlun`（笔/中枢/多级别）、`indicator`（MACD/BIAS/BOLL…）、`kline --adjust QFQ`、`belong-board`、`board-summary`、`tick`、`backtest`、`portfolio`、`run-all` |
| dashboard | `/Users/alex/zmh/dashboard`（Python + launchd web/worker） | `stock_dashboard/market_review.py` 已有确定性复盘快照；`data/stock_trade_calendar.csv` 交易日历；`data/backtest/` 已有 6 份对账样例 |
| 复盘语料库 | `/Users/alex/zmh/repo/stockeradvisor/data/fupan`（413 篇）+ `knowledge` SQLite | 归因时做「人 vs 系统」对照，判断错判是逻辑问题还是口径问题 |
| tdx-data skill | 本会话可用 | 拉 K 线/指标/缠论/回测的现成封装 |

**结论**：不用新造数据能力，只需新增一层「账本 + 结算 + 报告」。

---

## 2. 口径定义（先定死，否则后面全是争吵）

### 2.1 信号（signal）

```
必填：交易日 trade_date、标的 code+market、方向 direction(B=买/S=卖/减)、
      类型 kind(一买/二买/三买/卖点/减仓/止损)、生成来源 source(chanlun/indicator/sector/其他)、
      参考价 price_ref + 参考价口径 price_ref_type(pre_close/open/close/intraday)、
      失效条件 invalid_price(跌破即信号作废)、持有窗口 horizon_days(默认 3)
选填：置信度 confidence(0-1)、触发依据 trigger_reason(一句话)、板块 sector、标签 tags、原文 raw_text
```

### 2.2 结算规则（settlement）—— 决定复盘是否可信

1. **入场价**：默认 `next_open`，即「信号日下一个交易日的开盘价」。
   - 盘后/盘前生成的信号，用次日开盘才不掺未来函数（当天收盘价你未必能在同一时点成交）。
   - 只有明确标注为盘中实时信号，才允许用 `intraday` 价代替。
2. **结算窗口**：T+1 / T+3 / T+5（按 `stock_trade_calendar.csv` 排交易日，不是自然日）。
3. **收益方向**：买方向 `ret = close_t / entry - 1`；卖/减仓方向 `ret = entry / close_t - 1`（即「看对了多少」）。
4. **MFE / MAE**：窗口内最高价、最低价相对 entry 的百分比（判断「拿不拿得住」）。
5. **命中（hit）**：T+3 时 `ret - bench_ret > 0` **且** 未先触及 `invalid_price`；卖点则 `ret > 0` 即命中。
6. **基准**：个股用所属行业板块指数（`belong-board` + 板块行情），再叠加市场指数（沪指/创指，按代码前缀）作二级对照。超额 = `ret - bench_ret`。
7. **不可成交标记**：次日开盘一字涨停（买点）/ 一字跌停（卖点）、停牌 → 标 `unexecutable`，单列统计，不混进收益分布。
8. **复权**：全部 `--adjust QFQ`（前复权），避免除权造成假跌幅。
9. **不可回改**：结算结果 append-only，写入后不再 UPDATE；改口径只能新增 `settlement_revision` 并写明原因，历史保留。

### 2.3 复盘要回答的四个问题

| 问题 | 指标 |
|---|---|
| 准不准 | 胜率、T+1/T+3/T+5 平均收益、超额收益 |
| 值不值 | 期望值、赔率（平均盈利/平均亏损）、凯利仓位建议 |
| 什么时候准 | 按 kind / source / 情绪（涨停家数分位）/ 板块 / 市值分桶的胜率矩阵 |
| 为什么错 | 错判归因标签（追高、逆势、板块退潮、消息面、口径错），沉淀成 lesson |

---

## 3. 架构：三层一库

```
L1 生成（pi-go 每日 08:45，已有动作 + 一处改动）
    agent 跑 easy-tdx → 输出严格 JSON → 落盘 signals/YYYY-MM-DD.json（同时写人读 md）
                                   └→ 推送摘要到手机（现有 pigo-notify 通道）

L2 结算（每日 16:20，新增）
    settle.py 读当日/历史未结算信号 → easy-tdx kline QFQ + 板块/指数 → outcomes/YYYY-MM-DD.json
                                   └→ 写 signals.sqlite（append-only）

L3 复盘（每日 16:40 / 周五 17:10，新增）
    report.py 聚合 → reports/daily|weekly/…md（+ 一张 ASCII 表）
             ├→ pigo-notify 推送（--artifact 指向报告）
             └→ stats 输出到 dashboard 或静态页
```

**目录建议**（独立于 pi-go 的 Node/ArkTS 仓库，避免污染；复用 dashboard 的 Python venv）：

```
/Users/alex/zmh/repo/trade-review/
  signal_review/
    __init__.py
    schema.py         # dataclass + JSON Schema + 校验（P0）
    store.py          # sqlite 读写，append-only（P0）
    settle.py         # 窗口收益/MFE/MAE/超额/命中（P1）
    report.py         # 日/周/月报渲染（P2）
    stats.py          # 分桶胜率、滚动退化检测（P2/P3）
    backfill.py       # 从 run-results / 通知历史 LLM 抽取历史信号（P0.5）
  signals/            # 每日信号 JSON（原始，不可改）
  outcomes/           # 每日结算 JSON
  reports/            # 生成的复盘报告
  signals.sqlite
  tests/
  pyproject.toml
```

真正的代码量很小：P0 约 250 行，P1 约 300 行，P2 约 250 行。难的是口径纪律，不是工程。

---

## 4. 数据模型（SQLite DDL）

```sql
CREATE TABLE signal (
  id            TEXT PRIMARY KEY,           -- sha1(trade_date|code|direction|kind|source)
  trade_date    TEXT NOT NULL,              -- YYYY-MM-DD（信号所属交易日）
  created_at    TEXT NOT NULL,
  code          TEXT NOT NULL,
  market        TEXT NOT NULL,              -- SH/SZ/BJ
  name          TEXT,
  direction     TEXT NOT NULL CHECK (direction IN ('B','S','R')),  -- 买/卖/减
  kind          TEXT NOT NULL,              -- 一买/二买/三买/卖点/减仓/止损
  source        TEXT NOT NULL,              -- chanlun/indicator/sector/other
  price_ref     REAL,
  price_ref_type TEXT,                      -- pre_close/open/close/intraday
  invalid_price REAL,
  confidence    REAL,
  horizon_days  INTEGER DEFAULT 3,
  sector        TEXT,
  trigger_reason TEXT,
  raw_text      TEXT,
  schema_version INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE settlement (
  signal_id   TEXT NOT NULL REFERENCES signal(id),
  day_offset  INTEGER NOT NULL,             -- 1/3/5
  settle_date TEXT NOT NULL,
  entry_price REAL,
  close_price REAL,
  ret_pct     REAL,
  mfe_pct     REAL,
  mae_pct     REAL,
  bench_code  TEXT,
  bench_ret_pct REAL,
  excess_pct  REAL,
  hit         INTEGER,                      -- 0/1/NULL(未到窗口)
  executable  INTEGER DEFAULT 1,            -- 0=一字板/停牌
  status      TEXT,                         -- settled/unexecutable/invalidated/pending
  settled_at  TEXT NOT NULL,
  PRIMARY KEY (signal_id, day_offset)
);

CREATE TABLE settlement_revision (   -- 改口径的唯一合法途径
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  signal_id TEXT NOT NULL, day_offset INTEGER NOT NULL,
  old_json TEXT NOT NULL, new_json TEXT NOT NULL,
  reason TEXT NOT NULL, created_at TEXT NOT NULL
);

CREATE TABLE lesson (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  signal_id TEXT NOT NULL,
  verdict TEXT,        -- 正确/错误/无效
  cause_tag TEXT,      -- 追高/逆势/板块退潮/消息面/口径错/运气
  note TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX idx_signal_date ON signal(trade_date);
CREATE INDEX idx_signal_kind ON signal(kind, source);
CREATE INDEX idx_settle_pending ON settlement(status);
```

信号 JSON（每日一个文件，L1 产物）：

```json
{"schema_version":1,"trade_date":"2026-12-01","generated_at":"2026-12-01T08:45:00+08:00",
 "signals":[
  {"code":"600519","market":"SH","name":"贵州茅台","direction":"B","kind":"二买",
   "source":"chanlun","price_ref":1520.0,"price_ref_type":"pre_close",
   "invalid_price":1465.0,"confidence":0.6,"horizon_days":3,"sector":"白酒",
   "trigger_reason":"日线中枢上沿回踩不破，30分钟级别底分型确认"}]}
```

---

## 5. 阶段计划

### P0 · 立账本（0.5–1 天）——最高优先级

1. `schema.py` + `store.py` + `record` 子命令：读 JSON → 校验 → 写 SQLite（`INSERT OR IGNORE`，天然幂等）。
2. 改 pi-go 每日任务 prompt：**强制先落盘再推送**（见 §6 模板），并在 agent 侧加一道 `signals/…json` 存在性自检。
3. 缺失告警：交易日 09:30 若当日 signal 文件不存在 → `pigo-notify --severity warn`（防止「静默断供 3 周才发现」）。
4. **验收**：连续 5 个交易日，入账率 100%，`SELECT count(*) GROUP BY trade_date` 每日不为 0。

### P0.5 · 回填历史（0.5 天，可与 P1 并行）

从 `~/.pi-go/run-results/*.text`、`push-delivery`、手机通知历史里，用 LLM 抽取成同 schema 的历史信号；能回填多少算多少（预计近 1–2 个月），标 `source=backfill`、`confidence` 降权，只用于「先看到趋势」，不用于最终统计结论。**回填信号单列统计，禁止与实盘信号混算胜率。**

### P1 · 结算器（1 天）

- `settle --date`：扫 `status=pending`，按交易日历推 T+1/3/5，拉 QFQ 日K → 算 ret/MFE/MAE/超额 → 写 settlement。
- 边界全部要处理：停牌（顺延到复牌首日并标记）、一字板（`executable=0`）、退市/ST、次新（K 线不足）。
- **验收**：拿 dashboard `data/backtest/` 里 6 个交易日的已知数据做回归，结算数字与手算一致；`pytest` 覆盖 8 个边界用例。

### P2 · 报告与推送（1 天）

- 日复盘（16:40）：今日信号 + 今日结算结果 + 近 20 日胜率 + 错判 top3 + 明日观察。
- 周复盘（周五 17:10）：分桶胜率矩阵、滚动胜率是否退化、赔率与期望、本周可执行的规则调整建议（1–3 条）。
- 推送：`pigo-notify --title "复盘 12-01" --body "<3 行摘要>" --artifact reports/daily/2026-12-01.md --severity info`。
- **验收**：报告手机可读、3 秒内能看懂「今天系统准不准」。

### P3 · 归因与迭代（持续，每周 30 分钟）

- 错判样本打 `cause_tag`，与 stockeradvisor 复盘语料对照（同一天「人怎么说的 / 系统怎么判的」）。
- 规则迭代走 A/B：任何规则调整，先跑 `easy-tdx backtest` 在近 2 年数据上验证，再上生产，并记录版本号到 signal.raw_text。
- 每月一次「信号库体检」：分桶样本量 < 20 的桶不出结论；连续 4 周胜率下滑 > 15pp 触发降级。

---

## 6. 与 pi-go 的集成（两个定时任务）

pi-go 的 schedule 只存 prompt 文本（`host/daemon/schedules.mjs`：`name ≤80 字`、`prompt ≤1600 字`、不支持 `/` 开头），所以**必须把「落盘」写进 prompt**，否则复盘无米下锅。

**任务 A · 每日买卖点（08:45，在原有任务上改造）**

```
读 /Users/alex/zmh/repo/trade-review/signals/_TEMPLATE.md 的口径，用 easy-tdx 分析自选池
（/Users/alex/zmh/repo/trade-review/watchlist.txt）：
1) easy-tdx chanlun MARKET CODE --period DAILY --adjust QFQ
2) easy-tdx indicator MACD,KDJ,BIAS -m MARKET -c CODE --count 120
3) 汇总成 signals/<今天>.json（严格按 _TEMPLATE.md 的 schema，一个字段都不能少）
4) 校验：python -m signal_review record --date <今天> --file signals/<今天>.json
5) 最后推送：pigo-notify --title "买卖点 <今天>" --body "<不超过4行：买点2个 卖点1个 重点标的>"
   --artifact signals/<今天>.json --cwd /Users/alex/zmh/repo/trade-review
没有合格信号就写空 signals 数组，不要省略第 3、4 步。
```

**任务 B · 每日结算与复盘（16:20）**

```
cd /Users/alex/zmh/repo/trade-review
python -m signal_review settle --date <今天>
python -m signal_review report --kind daily --date <今天> --out reports/daily/<今天>.md
pigo-notify --title "复盘 <今天>" --body "$(python -m signal_review digest --date <今天>)"
  --artifact reports/daily/<今天>.md --severity info
```

**任务 C · 周复盘（周五 17:10）**：`report --kind weekly` + 分桶表 + 退化告警。

> 提示：A 用 agent（要判断），B/C 用 shell 直接跑脚本即可 —— 确定性任务别交给 LLM，避免口径漂移。

---

## 7. 报告长什么样（日复盘骨架）

```markdown
# 复盘 2026-12-01（周二）
## 一句话
今日 3 个信号，T+3 未到；昨日 2 个买点全部命中，超额 +2.1pp。

## 今日信号
| 代码 | 名称 | 方向 | 类型 | 参考价 | 失效价 | 依据 |
## 今日结算（T+N）
| 代码 | 类型 | 入场 | 收盘 | 收益 | 超额 | MFE/MAE | 命中 |
## 近 20 日
胜率 58% (14/24) · 期望 +0.72%/笔 · 赔率 1.9 · 最大连亏 3
| 类型 | 样本 | 胜率 | 平均收益 | 期望 |
## 错判 Top3
1. 600XXX 三买 → 板块退潮，次日 -4.2%，教训：板块 5 日资金净流出时三买降权
## 明日观察
- 量能阈值 1.8 万亿；若缩量至 1.5 万亿以下，二买信号置信度打 0.7 折
```

---

## 8. 陷阱清单（这一节决定项目成败）

1. **未来函数**：用「信号日收盘价」当入场价，等于假设你收盘瞬间就能成交 —— 系统会显得异常准。默认 `next_open`。
2. **一字板不可成交**：买点次日一字涨停是「错过」不是「赚到」，必须 `executable=0` 单列。
3. **A股 T+1**：当日买当日不能卖，T+1 结算窗口最早也只能是次日收盘。
4. **复权**：不做 QFQ，除权日会出现假暴跌，胜率被系统性低估。
5. **幸存者偏差**：只统计「还活着的自选池」会高估；退市/剔除的标的历史信号要保留在账本里。
6. **样本量纪律**：任何分桶 < 20 笔不出结论，只记「观察中」。人最容易在这里自欺。
7. **口径漂移**：同一信号类型在不同周的定义必须一致；改定义 = 新增 kind，不覆盖旧的。
8. **通知不是数据源**：通知文本会被清理、格式会变，只有 `signals/*.json` 才是账本。
9. **不要用复盘去改当天信号**：复盘只输出「下次怎么做」，不修改历史（append-only + revision 表）。

---

## 9. 里程碑与投入

| 阶段 | 产出 | 工时 | 何时能看到价值 |
|---|---|---|---|
| P0 | 账本 + 缺失告警 | 0.5–1 天 | 第 2 天起「不再丢信号」 |
| P0.5 | 历史回填 | 0.5 天 | 立刻看到过去 1–2 个月的粗略胜率 |
| P1 | 结算器 | 1 天 | 第 4 天起有真实 T+1/3/5 收益 |
| P2 | 日/周报 + 推送 | 1 天 | 第 5 天起手机每天收到复盘 |
| P3 | 分桶 + 归因 + 迭代 | 每周 0.5h | 第 4 周起能回答「什么环境下哪类信号有效」 |

**验收总标准**：连续 20 个交易日后，能白纸黑字回答三个问题 ——
① 我的信号整体期望是正还是负？② 哪一类信号在什么情绪环境下失效？③ 下个月我要改哪一条规则？

---

## 10. 三个需要你确认的默认假设（不阻塞开工）

1. **信号来源**：默认是 pi-go 定时任务里 agent 用 easy-tdx 现算的缠论/指标买卖点（`source=chanlun|indicator`）。若是你手工看盘后让 agent 记录，L1 改成「对话式录入 + 同一 schema」即可。
2. **自选池**：默认 20–50 只固定 `watchlist.txt`；若要全市场扫描，结算成本会从每天几秒涨到几分钟（可行，但要分批）。
3. **持有窗口**：默认 T+3 判命中、T+5 看尾部；若你实际是「隔日就走」的短线，改成 T+1 为主窗口，其余只做参考。