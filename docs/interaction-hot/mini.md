# Mac mini 上的 Interaction Hot

通过 `ssh home-local` 管理。Mac mini 的 Orca Automation 在北京时间每天 08:30 启动新的 Pi 会话，复用 AIHOT 的工作区 `/Users/alexzheng/Pi Go`。两份早报任务独立。AIHOT 仍在 08:30 启动。

- [Orca 任务提示词](mini-prompt.txt)和[编辑规则](editor.md)控制选稿。Pi 负责生成中文日报，视频分析使用 Pi 已配置的支持图片的模型。采集仅通过公开入口。每天补查至多两次免 Key Exa MCP，遇限流或错误跳过，无付费回退。
- mini 的 `~/.local/share/interaction-hot/` 保存 app、venv、SQLite、信源健康记录、日期命名的 JSON 和 Markdown。应用目录里的 [morning.py](../../host/interaction_hot/morning.py) 在日更前准备材料。若已有当天成稿，会复用该文件。启动时间与卡片实际出现时间存在采集和编辑耗时。
- mini 用户级 LaunchAgent `dev.interaction-hot.collect` 每小时只做增量采集。Orca 负责每日出稿，Pi-Go 负责展示。mini 须在线且登录，Orca、Pi 及 Pi-Go 运行正常。日常执行无需 MacBook 保持连接。
- 管理任务号为 `3a86ab1f-dedf-48a4-a383-10b1b522458e`。在 MacBook 仓库根目录运行下列命令。最后一条手动触发，可能产生重复卡片，检查状态后再使用。

```sh
host/interaction_hot/mini.sh status
host/interaction_hot/mini.sh report
host/interaction_hot/mini.sh run
```

## 12 月 20 日新增入口

[公开账号](p0-leads.md) 11 个、[社区](p0-social.md) 5 个、[创作者及应用版本](p0-creators.md) 20 个、[开源项目](p0-projects.md) 10 个。微博在公开账号内计数。调度沿用原有增量任务，最快每小时，视频和社区等低频入口约每六小时，晨间全量补采。网页和订阅可能间歇不可用，保留最近 35 天的记录，选稿仍限截稿前 24 小时。

[本轮检查明细](p0-sources.csv) 中 254 个地址有 229 个最近一次解析成功，新增 46 个中有 39 个。新增入口本轮失败的有 Sam Beckman、David Sparks、Sindre Sorhus、App Store 开发者聚合、iDeviceHelp、MobileTechReview 和 GSplit。Widgy 取自本日更早一次成功采集的版本记录。此前逐项测试能读取不代表定时执行时都能成功。

在 mini 的 app 目录可执行以下独立测试。第一条测公开入口，第二条写入正式采集库，第三条读取当前截稿时段的库快照，重新生成候选和未核验草稿。回放输出目录须尚未存在，不写入正式日报或事件历史。

```sh
../venv/bin/python host/interaction_hot/p0_probe.py p0_leads p0_social p0_creators p0_projects
../venv/bin/python host/interaction_hot/run.py collect p0
../venv/bin/python host/interaction_hot/replay_day.py ../reruns/new-run --draft
```

## 窗口优先版

保留原始采集库和定时任务。标题与正文一起做本地粗筛，每期最多 40 条发给已有 Qwen 模型。精简候选最多 10 条，优先复核有明确窗口或任务动作的两条视频。视频缓存按分析版本隔离。GLM 根据小份材料拟稿，草稿默认未通过验证，由 Orca 的 Pi 按[编辑规则](editor.md)复核后提交。找不到原文操作、日期不确切、窗口相关性低于 8 的条目不能发布。精简筛选可能漏掉缺少文本、外语词表未覆盖或只在视频中展示的创新。

在 Mac mini 的 ~/.local/share/interaction-hot 下运行以下命令，分别查看生产会话和隔离回放。日期按北京自然日统计。orca_pi 取自同日 Pi 会话日志，其余分阶段取自 Pi 返回的用量。单独回放不启动 Orca。无用量记录不代表免费，失败请求可能没有统计。

```sh
venv/bin/python app/host/interaction_hot/usage_report.py 2026-12-20
venv/bin/python app/host/interaction_hot/usage_report.py 2026-12-20 reruns/focus-v3
```

复测时使用未占用的回放目录。为保留隔离用量，运行前设置 IH_USAGE 指向新目录下的 usage.jsonl。

```sh
IH_USAGE="$PWD/reruns/window-check/usage.jsonl" venv/bin/python app/host/interaction_hot/replay_day.py reruns/window-check --draft
```
