# 手机任务交互与视频核查

2026-12-20 北京时间，采用官方频道 Atom、视频页和产品页交叉核查。日期为北京日历日，视频发布不代表功能当天上线。检验 YouTube 播放页返回的时长、说明和播放状态，对官方 MP4 做 HTTP HEAD，并核对附近产品文案或无障碍描述。未下载媒体、逐帧观看或完成设备实测。地区限制、短链和 CDN 更新可能影响后续访问。

## 本周的操作演示

| 日期 | 观看入口 | 值得观察的动作 |
|---|---|---|
| 12 月 19 日 | Android 官方演示 [02:44 定制小组件](https://www.youtube.com/watch?v=Q0WacKuqZ0c&t=164s) · [11:41 自制调窗工具](https://www.youtube.com/watch?v=Q0WacKuqZ0c&t=701s) · [21:19 状态栏工具](https://www.youtube.com/watch?v=Q0WacKuqZ0c&t=1279s) | 同一段 29 分 52 秒访谈中的三个独立章节。桌面端的可迁移点是用户能否把反复进行的窗口操作直接做成自己的小工具。不能据此声称手机已具备该能力。 |
| 12 月 18 日 | Apple Support [iPhone Duo，1 分 59 秒](https://www.youtube.com/watch?v=qDP3NtRZ1Vc) | 通过立起手机拍照、换姿态看视频、支起看 StandBy 信息，观察屏幕姿态如何充当任务入口。 |
| 12 月 17 日 | Google Help [00:47 选词](https://www.youtube.com/watch?v=9PTiWarTwn0&t=47s) · [01:19 继续追问](https://www.youtube.com/watch?v=9PTiWarTwn0&t=79s) | Googlebook 在当前内容中选词并右键选择 Look up，面板展示 AI 回答，必要时可进入 Gemini。按[官方说明](https://support.google.com/googlebook/answer/18384898?hl=en)，限英语、已登录且年满 18 岁的用户，适用支持 Google Play 的国家。 |
| 12 月 17 日 | Android [Cast My Apps，24 秒](https://www.youtube.com/shorts/InDFi0a0qcU) | 在 Googlebook 直接访问手机上的 DoorDash。官方说明没有交代底层渲染方案。 |
| 12 月 15 日 | Android [Continue On，24 秒](https://www.youtube.com/shorts/5C7fza0nUGM) | 将手机进行中的项目接到电脑。与上一例的差别是接续对象从应用变为项目。 |

以上五个视频的播放器元数据均为 OK，章节来自发布者说明。Googlebook 作为跨端设计参考。

## 厂商交互样本库

以下是静态产品页，不据此推断发布时间。视频链接本次均返回 200 和 video/mp4。

- [三星 Galaxy Z Fold8](https://www.samsung.com/us/smartphones/galaxy-z-fold8/) 的[智能分屏短片](https://images.samsung.com/us/smartphones/galaxy-z-fold8/videos/galaxy-z-fold8-features-now-nudge.mp4)有完整无障碍描述。朋友在聊天中询问某日是否有空，Now Nudge 提示查看日历，点击提示中的分屏图标，聊天和日历并排显示。值得注意的是建议里直接带了布局入口。同页三分屏的另一条视频地址检查失败，不引用。
- [荣耀 MagicOS 11](https://www.honor.com/cn/magic-os/) 的[YOYO 记日程](https://www.honor.com/content/dam/honor/cn/magic-os-11/video/video-schedule-pc.mp4)从聊天、票务或挂号订单中生成日程待办。和三星可对照观察用户主动展开第二个窗口，与系统直接生成任务两种路径。
- [OPPO Find N6](https://www.oppo.com/en/smartphones/series-find-n/find-n6/) 的[自由多窗](https://www.oppo.com/content/dam/oppo_com/oppo/product-asset-library/find-n/find-n6-series/orange-tai/en/v1/assets/videos-potato-flow-window-6fb9a9.mp4)允许调整每个窗口大小，用四指捏合或展开在多窗与分屏间切换。另有 [AI Mind Space](https://www.oppo.com/content/dam/oppo_com/oppo/product-asset-library/find-n/find-n6-series/orange-tai/en/v1/assets/videos-potato-ai-mind_700-250156.mp4)展示捕获、整理、查询信息的流程。地区和系统版本影响功能开放范围。
- [vivo OriginOS](https://www.vivo.com.cn/originos)、[华为 Mate X8](https://consumer.huawei.com/cn/phones/mate-x8/) 和 [OPPO ColorOS 17](https://www.oppo.com/en/coloros17/) 产品页分别解析到 34、21 和 4 个 video 节点。这些数字包含自动播放或适配版本，不表示独立功能数。未核清单个视频对应关系，保留为二次检索入口。

## 可持续订阅的 19 个候选频道

各链接均已实际 GET，HTTP 200。下面按首屏一次 Atom 响应记录。全部可作 AIHOT 的 rss 候选。优先使用功能支持和操作教程频道，品牌渠道容易混入开箱和促销。频道同名需核对最近标题，譬如 @vivo 对应巴西电信品牌，已排除。@vivoGlobal 与 @Gemini 本次返回 404，也未列入。

| 频道 | 含日期、标题和原文的条目 | 最新发布时间（UTC） |
|---|---:|---|
|[Huawei Mobile](https://www.youtube.com/feeds/videos.xml?channel_id=UCM_zp2dVNflkGFWAFM_N7lg)|15|2026-12-18|
|[OnePlus](https://www.youtube.com/feeds/videos.xml?channel_id=UC7zygr3uEiMSkxv-6nbFUGQ)|15|2026-12-17|
|[Made by Google](https://www.youtube.com/feeds/videos.xml?channel_id=UCIG1k8umaCIIrujZPzZPIMA)|15|2026-11-26|
|[Samsung](https://www.youtube.com/feeds/videos.xml?channel_id=UCWwgaK7x0_FR1goeSRazfsQ)|15|2026-12-17|
|[In Depth Tech Reviews](https://www.youtube.com/feeds/videos.xml?channel_id=UCBKhdILeDie8iLkap216g7g)|15|2026-12-20|
|[HONOR](https://www.youtube.com/feeds/videos.xml?channel_id=UC2v9iAMYFDY-_eNw3t0W4-Q)|15|2026-12-16|
|[Apple](https://www.youtube.com/feeds/videos.xml?channel_id=UCE_M8A5yxnLfW0KghEeajjw)|15|2026-12-17|
|[Xiaomi](https://www.youtube.com/feeds/videos.xml?channel_id=UCCspJ6mFfCwOV4qFjZWi2wg)|15|2026-12-10|
|[Android](https://www.youtube.com/feeds/videos.xml?channel_id=UC9M7-jzdU8CVrQo1JwmIdWA)|15|2026-12-18|
|[OPPO](https://www.youtube.com/feeds/videos.xml?channel_id=UC1ET-1gMajGNKzOvm2e_D7Q)|15|2026-12-18|
|[9to5Google](https://www.youtube.com/feeds/videos.xml?channel_id=UCzIO0iX4yKW2P4NkmmKq1PA)|15|2026-12-18|
|[Google Help](https://www.youtube.com/feeds/videos.xml?channel_id=UC3x6qC4h-NyuvQBSZYaPKrQ)|15|2026-12-17|
|[Apple Support](https://www.youtube.com/feeds/videos.xml?channel_id=UCYFQ33UIPERYx8-ZHucZbDA)|15|2026-12-18|
|[Samsung Care](https://www.youtube.com/feeds/videos.xml?channel_id=UC49jmyN6XHmLKZUY9nSjdhA)|15|2026-12-03|
|[Tech with Benefits](https://www.youtube.com/feeds/videos.xml?channel_id=UCXMznyE1ibZoCXEVJxrWgTw)|15|2026-12-19|
|[sakitech](https://www.youtube.com/feeds/videos.xml?channel_id=UCKlOmM_eB0nzTNiDFZibSSA)|15|2026-12-17|
|[HowToMen](https://www.youtube.com/feeds/videos.xml?channel_id=UCqjVP9gAanUGFgTA5BRDvyA)|15|2026-12-18|
|[Android Developers](https://www.youtube.com/feeds/videos.xml?channel_id=UCVHFbqXqoYvEWM1Ddxl0QDg)|15|2026-12-18|
|[Techisode TV](https://www.youtube.com/feeds/videos.xml?channel_id=UCo6hpY_BpeDt72PEJicyVOQ)|15|2026-12-05|
