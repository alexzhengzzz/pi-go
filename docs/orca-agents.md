# Orca Agent 接入：手机直连 Orca 里跑的 Agent

> 状态：已实现（P1）。2026-12-14。

## 背景

Orca 是桌面端的 agent 容器（pi / antigravity / codex 的 chat 都跑在它里面），它对外的控制平面是 `orca` CLI。Pi Go 原有的目录只扫本地存储（`~/.pi/agent/sessions`、`~/.codex`、`~/.gemini/antigravity*`、dsh home），Orca 里的 agent 存活在 Orca 自己的数据目录里，两边完全隔离——手机上看不到 Orca 会话，Orca 里的 agy 每个chat 还有独立的 `--app-data-dir`，扫文件永远扫不到。

接入方式不走"扫存储"，而是把 Orca CLI 当成控制平面（对应 multi-agent.md 里 P7「桌面会话共享」的 Orca 版本）。

## 架构

```
Phone ──HTTP/SSE──> Broker ──┬── computer-sessions.mjs ──> orca/catalog.mjs ──> orca CLI
                             │     (agent list + worktree list/show)              │
                             └── w-*.sock 工作进程协议 ──> agent-worker.mjs
                                                            └── OrcaDriver
                                                                  ├─ agent read   → 历史
                                                                  ├─ agent send   → 发消息
                                                                  └─ agent wait   → 等 turn 结束
                                                                  └─ agent show   → 轮询 working/done
```

- **目录**（`host/agents/orca/catalog.mjs`）：`orca agent list --json` 列出本机所有 agent；`worktreeId` → 工作区路径用 `worktree list`（repo 型 id 自带 `::path`）+ `worktree show`（folder 型不进 list，逐个解析）。行带 `agent: 'orca'`、`active`（state=working）、`kind`、`orcaAgent`（底层是 pi/antigravity/codex 哪个）。CLI 解析顺序：`PIGO_ORCA_BIN` > `ORCA_CLI_COMMAND` > `/Applications/Orca.app/Contents/Resources/bin/orca` > PATH。
- **会话打开**（`host/agents/orca/driver.mjs`）：daemon `/open` 走现有 handoff → `agent-worker.mjs --agent orca` → OrcaDriver 实现工作进程协议。Orca 会话保持自己的生命周期，driver 永远不 spawn/kill 底层 agent，只对话控制平面。
- **历史**：`agent read <id> --limit 100 --json`，entries 为时序 message + 裸 tool 记录；tool 记录归到其后第一条 assistant 消息上（无参数，仅名称 + 状态）。
- **发消息**：`agent send <id> <text>` → `agent wait <requestId>`（每片 25s，超时继续等，总上限 15 分钟）→ `message_final` + `turn_end` → 刷新历史。Orca 自己排队（busy chat 排到当前 turn 后），手机端 followUp 由 worker-core 本地排队。
- **桌面侧并发**：driver 每 5s `agent show` 轮询 state；done→working 触发 `turn_start`，working→done 刷新历史并收 turn——用户在 Orca 桌面上打字，手机端实时看到。
- **terminal 型 agent**：只能读（Orca 拒绝对 terminal 发消息），`prompt` 返回 `session_readonly`。

## 有意的边界

- **不支持从手机新建 Orca 会话**：orca 不进 `/health.agents`（detectAgents），新建入口不会出现它；只开放"打开已存在"。
- **不支持删除**：Orca 会话没有本地文件可进回收站，`/delete-session` 返回 404。
- **不支持 steer/模型/改名/fork**：capabilities 全关（`followUp: true`）。
- abort 是 no-op：Orca chat 没有远端打断，手机端只是不再显示这个 turn。

## 测试

`test/orca-agent.test.mjs` + `test/fake-orca.mjs`（离线假 CLI，状态存 `PIGO_ORCA_FAKE_HOME/state.json`）：目录映射（repo + folder worktree + 解析失败的幽灵工作区）、daemon `/catalog`、broker `/sessions`、`/open` 历史（含 tool 归并）、`/prompt` 全回路、terminal 会话 readonly、删除拒绝。

注意：Orca 发现不走 `$HOME`，所以凡是用 HOME 沙箱断言精确会话数的测试必须显式 `PIGO_ORCA_BIN=<不存在的路径>`（见 close-workspace / pairing / cli-coexist / session-open-perf 的处理）。
