# Window Hot 窗口创新版

[阅读试刊](2026-12-20.md) · [预筛规则](pack/industry/prompts/prefilter.md) · [评分规则](pack/industry/prompts/selection-score.md) · [评分回放](selection.json)

只看产品新能力、交互创新、可迁移的技术机制和研究成果。以问题单、故障、Bug 修复、恢复既有行为或回归测试为主的材料直接拦截。混合版本更新只保留能独立成立的新功能。已移除相应的评分类型、主题和早报栏目。

行业包沿用原库的 113 个配置，默认启用 44 个。安装时关闭仅贡献热度的反馈源，不再额外启用窗口合并请求和三星测试版专题，仅额外开启 Android 18 专题。原始信源调查和采集清单保留供查阅，独立使用原始 JSON 不包含本行业包的筛选规则。未改动线上订阅。

## 试刊口径

沿用上一版保存的 12 月 19 日 UTC 当天样本，北京时间约 08:00 至午夜各源抓取时点。此前重新抓取 71 个入口，另 42 个复用同日保存的数据。当天 33 条材料没有符合新方向的精选。本周补充的两条中只保留 12 月 18 日的交互观察。已删除被排除材料的回放输入和评分。

当前会话完成语义判断，回放只对保留材料使用已标注的五维分。脚本按窗口相关性、交互价值、证据、迁移价值、新增信息计算分数，再调用 AIHOT 的门槛、复评判断、分数展示和日报编排函数。没有运行线上模型或完整抓取周期。T1、T1_5、T2 试刊门槛分别为 66、72、76，临界项在同一会话复核。已在干净副本上通过后端类型检查与回放。

## 复现

在当前目录运行。使用 Node.js 24.22.1 以上、Git 和 npm。安装器只修改指定版本且行业与站点配置干净的副本。保留上游分类 URL 键以兼容搜索索引，分类名称与含义按窗口业务重写。

```bash
ENGINE="$(mktemp -d)/AIHOT"
git clone https://github.com/KKKKhazix/AIHOT.git "$ENGINE"
git -C "$ENGINE" checkout --detach 785c432b8247c26343935207f849ceffbf257a88
node apply-pack.mjs "$ENGINE"
(cd "$ENGINE" && npm ci --ignore-scripts && node_modules/.bin/tsc -p packages/backend)
node replay.mjs "$ENGINE" > "$ENGINE/replayed.json"
diff -u selection.json "$ENGINE/replayed.json"
```

新库使用安装器生成的 industry/sources.json。上游 seed 不更新已有 ID，已有库需另外同步启用状态。
