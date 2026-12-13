# 任务收件箱和结果

手机「动态」汇集已配对电脑的会话结果、定时任务汇报和工作区提醒。会话完成、失败或停止后，每个会话保留最新一轮。点击卡片可查看运行详情和本轮回复，点「打开会话」可继续对话。升级前未保存正文的记录仍可从详情打开会话。待回答或确认的请求可从卡片进入会话处理，处理后从列表消失。普通会话的待处理卡使用 Pi daemon 暴露的扩展交互，终端内的原生交互仍由电脑处理。

定时任务汇报看完后，可在详情里点「从动态移除」，也可在列表左滑点「移除」。批量清理时，切到「定时」，从右上角菜单进入「批量管理」，勾选或全选后移除。原电脑上的任务计划和运行记录继续保留，可在「自动化 → 运行历史」查看。

会话结束后可在对应消息下打开「本轮结果」。结果包含运行前后观察到的工作区文件变化、识别出的验证命令及其状态、工具图片和可打开的产物。点选 Diff 中新版本的行会把文件、行号和片段加入会话草稿。提交由用户在输入框完成。

Diff 使用运行前后的工作区快照。此前已有且本轮期间保持不变的编辑不会出现在 Diff 中。同一工作区同时被其他程序写入时，快照无法判断每处变更的作者。结果和 Diff 在电脑上保留最近 120 次，超出快照范围时界面提示。Diff 仅显示已采集的小型文本文件，产物预览读取工作区当前文件。

## 开通系统推送

任务结果、待处理请求和工作区提醒由 Mac 上的 Pi Go 桥通过 HarmonyOS Push Kit 投递。应用在前台、后台或锁屏时，系统按通知设置展示。历史记录可在「动态」查看。[Push Kit 通知消息](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/push-send-alert/)

1. 在 AppGallery Connect 为 `com.alex.pigo` 开通 Push Kit。将 DevEco Studio 的签名关联到该应用，重新生成启用 Push Kit 的签名配置。正式服务提醒需要符合 Huawei `WORK` 消息分类要求。[开通 Push Kit](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-guides/push-config-setting/) · [通知分类](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/push-apply-right/)
2. 从同一项目下载有 Push Kit 权限的服务账号 JSON。将该文件以 `0600` 权限放到电脑的 Pi Go 状态目录，默认路径为 `~/.pi-go/push-service-account.json`。无界面启动时也可通过 `PIGO_PUSH_ACCOUNT_FILE` 指定路径。联调可在账号 JSON 中添加布尔字段 `testMessage` 并设置为 `true`。服务账号只由 Mac 读取。[服务账号鉴权](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/push-jwt-token/)
3. 更新手机和 Mac 两端，并重新加载已在运行的 Pi CLI 扩展。重启 Mac 桥以载入服务账号，在手机「我的 → 通知 → 系统推送」开启开关，然后允许系统通知。已配对且桥可达时手机会登记 Push Token。
4. 通过蜂窝网验证锁屏、冻结及系统清理进程后的通知到达，分别点开完成和待处理通知。再在 Mac 答复一个已发送通知的请求，确认手机点开后显示该请求已结束。验证前保持 Mac 在线，并确保点击时手机能通过至少一种已配对入口访问 Mac。

Push Kit 通知包含事件状态、用于跳转的设备和记录标识，以及工作区提醒的标题与摘要。会话正文、项目路径、命令、Diff 和文件通过已配对连接读取。提醒来源的静音设置会在手机连到对应的桥后同步。关闭系统推送后，手机会在连接到对应桥时撤销登记。电脑撤销配对后，该连接的推送登记立即失效。

### 同时转发到飞书私聊

可在 `~/.pi-go/feishu-relay.json` 写入以下配置（文件权限为 `0600`），通过 SSH 使用远端 Hermes 的 `assistant` profile（青枫浦上Q）发送。`target` 必须使用 `hermes send --list feishu` 中明确标记为 `dm` 的会话 ID，避免默认 home channel 指向群聊。

```json
{
  "enabled": true,
  "sshTarget": "home-local",
  "profile": "assistant",
  "target": "feishu:oc_DM_CHAT_ID",
  "sources": ["stock-alert", "stock-alert-review", "tdx-scan"],
  "since": 0
}
```

`sources` 指定要转发的提醒来源。上例涵盖股票信号、开盘八法、日复盘和周复盘。飞书保留工作区提醒正文和换行。省略 `sources` 时，也会转发已配对桥可见的其他提醒及任务状态。

`since` 是可选的 Unix 毫秒时间戳。设为当前时间可避免启用时补发最近一小时的旧事件。保存后重启 Mac 桥。飞书转发与 Push Kit 分别去重和记录错误。无界面启动时可通过 `PIGO_FEISHU_RELAY_FILE` 指定其他配置路径。若 Hermes 与 Pi Go 位于同一台 Mac，将 `sshTarget` 设为 `local`，直接调用本机对应 profile。

华为手表可通过华为运动健康镜像手机通知。在华为运动健康的「消息通知」中允许 Pi Go，即可同步手机收到的系统推送。手表是否弹出和振动由佩戴状态、勿扰及系统通知设置决定。
