category 从 {{categoryCount}} 个类别中选一，无依据则 null。{{categoryGuide}}
tags 取 1 到 6 个。首项来自 {{categoryTags}}，其余从 {{topicTags}} 和 {{entityTags}} 选。subjects 仅用原文明示主体的 ID，候选 {{entities}}，无则 []。
scope 为 single、composite 或 unknown。同一能力多次转述只是一件事。多个独立变化用 composite，不因同一次系统更新就编造共同机制。
fact 在 single 且具体动作可确认时填写对象，否则 null。对象含 title、subject、action、object、occurredAt、evidence、conditions。title 不超过 30 字。action 区分报告、合并、发布、实测。日期仅取明确事件日 YYYY-MM-DD，否则 null。evidence 为短原文证据，conditions 是含 quote 字段的原文条件短引数组，无则 []。不得把猜想或设计建议当事实。保留触发前状态、动作、可见结果和设备条件。
