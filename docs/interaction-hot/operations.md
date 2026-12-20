> **当前调度**　[Mac mini · Orca Automation](mini.md)。旧版 MacBook 的 install.py 和 schedule.mjs 仅作历史记录，无需在本机运行。

> **最新复测**　[竞品原片](originals.html) · [208 个入口及三平台实测](social-video.md)。下文 194 个入口为上一轮快照。

# Interaction Hot 运行和验收

2026 年 12 月 20 日午间按北京时间 19 日 08:00 至 20 日 08:00 前补采。早期 171 条样本见[原始空刊](initial-sample.md)。[更新后早报](2026-12-20.md)使用独立采集器重新获取，旧回放仍保留原值。

## 信源与实测

[194 个不同地址](live-sources.csv)包含原有 167 个、[国内社区等 9 个](china-live.md)、[专家和演示 11 个](experts-live.md)、[新品与版本记录 7 个](launch-live.md)。分别解析列表或订阅，核验可读标题、日期、链接。原有 167 个首轮 143 个成功，新增 27 个首轮 25 个成功。修正中文日期解析、识别 RDF 日期并重试后，每个地址至少一次返回有日期的内容。[236 次探测](live-checks.csv)包括失败。读到历史记录不代表今天供稿。

[255 条线索](live-links.csv)按链接去除跟踪参数后合并。3 条日期需复核，9 条有视频链接，未全部观看。标题筛除 6 条维护类等噪声。筛选依赖标题、摘要和重点回查，未逐一阅读全文。两项入选来自 Show HN 的线索，追到 [Apple 接口](https://itunes.apple.com/lookup?id=6841392694) 的 currentVersionReleaseDate 与 [GitHub 记录](https://api.github.com/repos/SimonSchubert/omalauncher/releases/tags/v2.1.0) 的 published_at。二者的专属接口是在发现产品后加入，不能算独立盲测。[微信桥](https://www.v2ex.com/t/1265944)有演示，但 [npm 时间线](https://registry.npmjs.org/weixin-bridge-mcp)显示已有早期版本，未证实本期新增动作。没有用旧演示补位。

## 已配置

- 本机 launchd 的 dev.interaction-hot.collect 每小时启动。101 个入口约每小时一次，93 个约每六小时一次。Pi-Go 每天北京时间 08:00 启动独立 Codex 编辑任务，允许延迟四小时补跑。机器需开机且用户登录，工作区保持可用。08:00 是截稿和启动时间，实际出稿需等待处理。
- [编辑指令](editor.md)规定全量补采、失败重试、补充检索、原始证据和视频画面核查。时间、评分、证据字段、事件键唯一性由程序校验。来源真实性与视频内容由编辑核验，同义事件依赖编辑复用稳定键。跨期存储在 ~/.local/share/interaction-hot/news.sqlite，采集记录保留 60 天，原始文章 35 天。日报和历史事件单独保留。
- [本期评分](edition-2026-12-20.json)的五项依次为任务路径、迁移价值、证据、收益和新颖度。Vesper 按跨端接续加权，OmaLauncher 按手机交互等权。这是编辑判断，未做用户实测。概念视频第 0 秒为收音小窗，第 12 秒为分屏恢复。
- 本日执行了采集、整理、编辑和发布，再手动触发 Pi-Go 读取已出稿文件，状态 succeeded，在本机 daily 信息流找到完整 digest 卡片，含一行代理进度文本。未验证手机端是否收到通知或明天自主选稿效果。五项程序测试通过。尚无连续多天召回率、漏报、延迟及视频命中率数据。X、微信与 B 站缺稳定公开直采。

## 复现

从仓库根目录执行。此机已安装并登记，重复安装同名任务会复用现有任务。采集脚本不涉及其他订阅。
```sh
python3 -m pip install --target ~/.local/share/interaction-hot/deps -r host/interaction_hot/requirements.txt
python3 host/interaction_hot/run.py collect
python3 host/interaction_hot/run.py prepare
python3 host/interaction_hot/test_gate.py
python3 host/interaction_hot/install.py
node host/interaction_hot/schedule.mjs
```
