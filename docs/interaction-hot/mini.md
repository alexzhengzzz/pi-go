# Mac mini 上的 Interaction Hot

通过 `ssh home-local` 管理。Mac mini 的 Orca Automation 在北京时间每天 08:00 启动新的 Pi 会话，复用 AIHOT 的工作区 `/Users/alexzheng/Pi Go`。两份早报任务独立。AIHOT 仍在 08:30 启动。

- [Orca 任务提示词](mini-prompt.txt)和[编辑规则](editor.md)控制选稿。Pi 负责生成中文日报，视频分析使用 Pi 已配置的支持图片的模型。采集仅通过公开入口，不新增付费数据服务。
- mini 的 `~/.local/share/interaction-hot/` 保存 app、venv、SQLite、信源健康记录、日期命名的 JSON 和 Markdown。应用目录里的 [morning.py](../../host/interaction_hot/morning.py) 在日更前准备材料。若已有当天成稿，会复用该文件。启动时间与卡片实际出现时间存在采集和编辑耗时。
- mini 用户级 LaunchAgent `dev.interaction-hot.collect` 每小时只做增量采集。Orca 负责每日出稿，Pi-Go 负责展示。mini 须在线且登录，Orca、Pi 及 Pi-Go 运行正常。日常执行无需 MacBook 保持连接。
- 管理任务号为 `3a86ab1f-dedf-48a4-a383-10b1b522458e`。在 MacBook 仓库根目录运行下列命令。最后一条手动触发，可能产生重复卡片，检查状态后再使用。

```sh
host/interaction_hot/mini.sh status
host/interaction_hot/mini.sh report
host/interaction_hot/mini.sh run
```
