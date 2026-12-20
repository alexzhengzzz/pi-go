# 手机窗口信源库

**[窗口创新版早报](2026-12-20.md)** 使用[行业包](TRIAL.md)安装，排除问题单、修复与回归内容。下文保留原始信源调查和独立采集配置的历史数据，直接导入原始 JSON 不包含行业筛选规则。

适配 [AIHOT 785c432](https://github.com/KKKKhazix/AIHOT/tree/785c432b8247c26343935207f849ceffbf257a88)，采样于 2026-12-19 UTC。重点是手机系统窗口、折叠态、任务与显示切换。平板、外接桌面和跨端框架用来交叉参考。

[导入配置](sources.json) · [按方向浏览 113 个入口](catalog.md) · [420 个候选的逐项记录](audit.csv) · [平台调查](platforms.md) · [亚洲厂商调查](asia.md) · [复测脚本](verify.mjs)

**选择配置**　[完整包](sources.json)适用于源码与产品一起跟踪。[轻量包](sources-lite.json)只含 23 个默认启用的 RSS 和网页入口，全部在最后一次复测中通过。它保留国内系统更新、三星 DeX、Apple 社区和 Android 开发者动态，去掉 GitCode 和 GitHub 接口。二者共用 ID，从轻量包升级到完整包可以补齐缺少的源。反向操作不会自动停用已导入的接口。

**限流记录**　GitCode 的 12 个默认入口在前两次预览成功，短时间内再次集中请求均返回 HTTP 429。GitHub 匿名接口也曾耗尽配额。详见 CSV 最后一列。建议共享出口先用轻量包，待配额恢复后再接入源码接口。避免把复测与后台轮询安排在一起。

## 先看哪些

| 工作问题 | 建议信源与本次抓取的例子 | 判断边界 |
|---|---|---|
| 折叠、悬停和显示状态怎么传给应用 | OpenHarmony [帐篷态枚举变更](https://gitcode.com/openharmony/interface_sdk-js/commits/detail/b0f62c18b4f79e6fcd743cbd227106d8110e890c)、[模态窗口开发指导](https://gitcode.com/openharmony/docs/commits/detail/fcdfa1c45e560bea4b8a17cf6ab3c4ee9e68198c) | 对照 API 版本、文档与设备行为。OpenHarmony 提交不能证明华为手机已发布 |
| 拖拽调整大小后如何恢复窗口 | [AndroidX 自适应布局提交](https://github.com/androidx/androidx/commit/6e86449ff65a47429a1ce665b995dde5d76cf915) 与 [Flutter iOS 场景几何更新](https://github.com/flutter/flutter/commit/e0d804fa6e16658499765e272d8e276578bd5174) | 区分系统策略、框架适配与应用缺陷 |
| 大屏上怎么确定可拖动区域 | [GrapheneOS 的 WM Shell 记录](https://github.com/GrapheneOS/platform_frameworks_base/commit/c9714b78f1d9e0d8718542b8a3092b22208d88dd) 与 [Android 多窗口文档](https://source.android.com/docs/core/display/multi-window) | 分支仓库可能包含上游同步。不能据此确认 AOSP 最新状态 |
| 竞品怎样降低多任务操作成本 | [iPadOS 分屏流程](https://www.ithome.com/1/021/312.htm)、[Android 折叠多任务](https://www.androidauthority.com/android-17-december-update-foldable-multitasking-3741888/)、[OPPO Find N6](https://www.oppo.com/en/newsroom/press/oppo-launches-find-n6/) | 以设备、系统版本、手势、前后状态为单位比对。厂商单篇资料用来核实，不充当订阅列表 |

需要更多精确关键词时，参考 [Android Activity Embedding](https://developer.android.com/develop/ui/views/layout/activity-embedding)、[折叠姿态](https://developer.android.com/develop/adaptive-apps/guides/foldables/learn-about-foldables)和 [Apple 全屏迁移说明](https://developer.apple.com/documentation/technotes/tn3192-migrating-your-app-from-the-deprecated-uirequiresfullscreen-key)。

## 启用策略

共 113 个不同 URL，涉及 32 个主机名。一个仓库的不同子目录和一个媒体的不同标签分别算入口。不能把它们当成 113 家独立机构。62 个 RSS/Atom、38 个 JSON、13 个网页列表。默认 43 个进入精选候选，4 个只贡献热度，66 个可选源关闭。全部禁止站内及订阅全文再分发。

- 首轮优先保留具体模块和产品交互。DeX、MultiStar、MacStories 多任务有专门标签。中文“多窗口”和“分屏”标签本次最新条目分别停在 2017 年和 2021 年，改跟系统版本和厂商更新。中文更新标题常不含窗口细节，需等正文补齐。部分厂商只找到媒体跟踪入口，详见亚洲调查。
- 代码仓库的 T1 表示该仓库活动的一手记录。提交时间按 committer 取值，合并请求按合并时间。代码、文档、同一补丁的多个路径可能重复。优先按提交 URL、SHA 或同一发布归并。讨论帖和缺陷单只作反馈线索。
- 可选项包含地区媒体、系统子版本、周边技术、交互研究和低频源。个别源在首次回灌的半年内没有更新。OpenAlex 入口只保证题录和 DOI，原文可能需要权限。没有把 X、微信公众号或受限社区伪装成免费接口。Reddit 多次返回 429。未对付费渠道进行账号级验证。
- 只做了采集层的噪声过滤。原版 AIHOT 的行业预筛、分类及评分仍针对 AI。生产出刊前需按[行业定制说明](https://github.com/KKKKhazix/AIHOT/blob/785c432/docs/customize.md)调整。建议保留任务栈、分屏比例、焦点、输入法避让、旋转、窗口层级、画中画、桌面模式、跨屏连续性与拖拽恢复等行为变化。仅有价格、镜头、铰链或通用升级名单的内容降权。用实机或第一方材料核实后再将传闻写成结论。

## 在 AIHOT 中导入

针对单独的窗口站，使用已安装依赖、已迁移数据库的 AIHOT 副本。进入该副本根目录，将 PACK 指向解压后的目录。用轻量包时把下方复制命令中的 "$PACK/sources.json" 换成 "$PACK/sources-lite.json"，目标文件名仍为 industry/sources.json。首次使用请在新库执行，避免把窗口和现有 AI 新闻混在一起。以下命令备份原配置，已经有备份时会停止。

```bash
PACK=/Users/alex/zmh/repo/pi-go/docs/window-hot
test ! -e industry/sources.json.before-window && \
  cp industry/sources.json industry/sources.json.before-window && \
  cp "$PACK/sources.json" industry/sources.json && \
  node --env-file=.env scripts/seed.ts
```

[原生 seed 脚本](https://github.com/KKKKhazix/AIHOT/blob/785c432/scripts/seed.ts)只新增不存在的 ID。替换 JSON 不会停用已有的示例源，重新 seed 也不会更新同 ID 配置。已有库如需启停或改频率，应使用 [AIHOT 的信源管理函数](https://github.com/KKKKhazix/AIHOT/blob/785c432/docs/sources.md)。采集与模型开关由部署控制。导入本身不会启动推送。初次导入每源最多 5 条、半年以内，历史资料不应作为当天新增。

## 如何复测

在相同 AIHOT 根目录执行。脚本调用官方 previewSource，连接已迁移数据库读取已有记录并访问公网。输出每行一个 JSON，含采样时间、条数、前 20 条中有效数、日期、链接和错误。任一入口失败返回非零退出码。遇到 HTTP 429 或 403 会跳过同一主机后续尚未发出的请求。选择一条命令即可，避免连续请求消耗配额。

```bash
node --env-file=.env "$PACK/verify.mjs" "$PWD" > window-preview.jsonl
# 或含未启用项
node --env-file=.env "$PACK/verify.mjs" "$PWD" --all > window-all.jsonl
# 只验证轻量包
node --env-file=.env "$PACK/verify.mjs" "$PWD" --lite > window-lite.jsonl
# 仅跳过 GitHub
node --env-file=.env "$PACK/verify.mjs" "$PWD" --all --skip-github > window-other.jsonl
```

配置为初始间隔。引擎会按近七天产出自动调整。默认 12 个 GitHub 接口，另有 7 个可选。[GitHub 匿名 REST 配额](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api)通常按出口 IP 每小时 60 次。共享网络、重试以及启用更多子路径都可能超过配额。遇到 403 检查余量和重置时间。接口仅取一页，高峰可能漏项，需观察连续两次是否有重叠，必要时拆分路径或增加分页采集器。系统版本换代后复查带版本号的入口。

## 验收与局限

1. 主清单对 420 个不同 URL 使用官方抓取器试读，280 个得到非空列表，254 个至少有一项带日期。其余详见 CSV。两个专项调查还包含辅助材料，记录的是独立请求结果，不叠加计数。请求客户端不同会出现状态差异，例如 Huawei Central 的 HarmonyOS 标签用 curl 曾返回 406，AIHOT 实际解析成功，保留为可选。AndroidX 总订阅只有 updated 字段可用，当前 AIHOT 未读出发布日期，故未导入。
2. 对最终配置应用 [AIHOT 列表准入](https://github.com/KKKKhazix/AIHOT/blob/785c432/packages/backend/src/sources/filters.ts)及身份去重，检查标题、原文 URL 和日期。首轮保留 3,145 条源内样本，跨源按原文 URL 去重后为 3,078 个。目录日期精度为 UTC 日。词表命中 485 条，含重叠来源。该词表只衡量样本，不能据此推算每日产量。
3. 94 个非 GitHub 入口用官方 previewSource 再次联网成功。19 个 GitHub 接口在首轮由官方 fetchJsonList 取回真实列表，集中测试随后耗尽匿名配额，使用已解析的标题、日期、链接与内容样本回放最终筛选和去重。未验证这些入口第二次实时读取、外部 ID 跨轮复用及长时间稳定性。
4. 每个入库入口另取一条原文跟随跳转检查，优先选含窗口词的样本。92 个返回带文本的页面，16 个返回动态页面，使用 GitCode 接口提供的信息。5 个 Apple 论坛原文页触发验证，仅用订阅作线索。未验证每篇全文可提取。样本原文被拒绝的 3 个候选已排除。
5. Node.js 26、独立 PostgreSQL 17 测试库，166 项迁移后原版 seed 首次写入 113 条，重复执行新增 0 条，每行与 JSON 中定义的全部字段逐项一致。轻量包在另一空库写入 23 条，再导入完整包补入 90 条。未开模型、未调用付费接口、未部署或改动现有手机订阅。
