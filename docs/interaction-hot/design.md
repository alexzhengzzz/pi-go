# 从手机到眼镜，任务可以怎样换一种呈现方式

2026-12-20 UTC 单次匿名 GET。下表按 XML 原始条目计数，正式接入结果以 AIHOT 复测为准。视觉样本以 FFmpeg 按 4 秒间隔抽帧核对，未在真机上操作。

## 本周值得借鉴的三个案例

### 眼镜保留通话，手机完成设定

[Meta 的说明](https://www.meta.com/blog/introducing-hologram-most-powerful-way-connect-using-meta-ray-ban-display/)确认，美国的 Meta Ray-Ban Display 用户开始获得 WhatsApp 通话早期体验。[12 月 19 日 UploadVR 报道](https://www.uploadvr.com/metas-realistic-hologram-avatars-begin-rolling-out-on-meta-ray-ban-display-in-the-us/)说明接听方看到的是生成的二维人像视频。戴眼镜的一方可以继续手上的工作。

- [通话演示](https://storage.ghost.io/c/2a/2f/2a2f38f0-4b71-407a-9c7e-18a9e2541980/content/media/2026/12/hologram1.mp4)第 6 至 10 秒，镜片视野中出现对方大画面、自己的缩略预览和静音、挂断控件。
- [手机设置演示](https://storage.ghost.io/c/2a/2f/2a2f38f0-4b71-407a-9c7e-18a9e2541980/content/media/2026/12/HologramSetup.mp4)第 5 至 14 秒，应用引导用户转头、回答问题并显示采集进度。两条 MP4 均通过 HTTP 206 与抽帧解码验证。
- 可借鉴之处在于按设备分配任务。手机承载准备工作，眼镜只展示通话对象和必要操作。跨屏时可先决定哪些信息必须跟着用户，再设计窗口尺寸。

### 关掉界面后，任务仍在进行

[Meta 印度地区公告](https://about.fb.com/news/2026/12/muse-is-now-available-in-india-the-worlds-first-personal-ai-agent-built-for-everyone/)于 12 月 16 日说明，Muse 可在关闭应用后继续执行，遇到变化或需要授权时再通知用户。[本地服务示例](https://about.fb.com/news/2026/12/muse-is-now-in-india-and-connects-people-with-the-brands-they-love-and-use-daily/)包括预订和购物。可以探索只在需要人作决定时展开任务小窗。发布材料没有证明计算全部发生在本机。

### 任务执行中接受插话

[DuplexGUI 预印本](https://arxiv.org/abs/2612.26760v1)于 12 月 16 日提交，探究任务运行时如何容纳用户临时改动，并让界面状态反过来触发询问。可尝试允许用户直接从任务卡片更新要求，随后显示哪些步骤会保留、重做或暂停。论文提供评估方法，尚不能据此宣称厂商已推出功能。

## 入口验收

以下是初筛记录。SIGCHI 的公开频道含 CHI、UIST 等多个会议作品，[按意图管理浏览器标签的 UIST 视频](https://www.youtube.com/watch?v=Ttd0CBFYNiA)可辅助设计研究，未验证其完整播放。YouTube Atom 仅保留近期条目，会议集中上传时应补查播放列表。MobileHCI 会议站本次未验证到可直接订阅的列表。

| 入口 | 原始条数 | 用途或限制 |
|---|---:|---|
| [ACM SIGCHI](https://www.youtube.com/feeds/videos.xml?channel_id=UCEfEi-IMiB87UsxY3765P6w) | 15 | 研究演示 |
| [MIT Media Lab](https://www.youtube.com/feeds/videos.xml?channel_id=UCEPhh0AIOV9GjPkE1JNjH8w) | 15 | 研究原型，按任务筛选 |
| [Microsoft Research](https://www.youtube.com/feeds/videos.xml?channel_id=UCCb9_Kn8F_Opb3UCGm-lILQ) | 15 | 研究演讲，需过滤非交互内容 |
| [arXiv cs.HC API](https://export.arxiv.org/api/query?search_query=cat:cs.HC&sortBy=submittedDate&sortOrder=descending&max_results=50) | 50 | 推荐，取最近 50 篇 |
| [Microsoft Research](https://www.microsoft.com/en-us/research/feed/) | 10 | 研究文章 |
| [Apple ML Research](https://machinelearning.apple.com/rss.xml) | 10 | 设备交互与个性化研究 |
| [Google Research](https://research.google/blog/rss/) | 100 | 综合研究 |
| [Meta Newsroom](https://about.fb.com/news/feed/) | 10 | 助手与眼镜 |
| [Snap Newsroom](https://newsroom.snap.com/feed) | 100 | 手机与眼镜的增强现实 |
| [RayNeo](https://www.rayneo.com/blogs/news.atom) | 30 | 字幕、无障碍和语音，过滤购物指南 |
| [Vuzix](https://www.vuzix.com/blogs/vuzix-blog.atom) | 25 | 企业穿戴设备 |
| [NN/g](https://www.nngroup.com/feed/rss/) | 20 | 用户体验研究 |
| [UX Collective](https://uxdesign.cc/feed) | 10 | 设计作者，需核对原型出处 |
| [UploadVR](https://www.uploadvr.com/rss/) | 64 | 设备演示二级线索 |
| [Road to VR](https://www.roadtovr.com/feed/) | 10 | 设备演示二级线索 |
| [MIXED](https://mixed-news.com/en/feed/) | 20 | 噪声较高，过滤促销 |
| [arXiv 周期 RSS](https://rss.arxiv.org/rss/cs.HC) | 0 | 当日为空，改用 API |
| [arXiv 周期 Atom](https://rss.arxiv.org/atom/cs.HC) | 0 | 当日为空 |
| [Chris Harrison 频道](https://www.youtube.com/feeds/videos.xml?channel_id=UCJD0Q4sfGz9XCHfT6x_leHA) | 0 | 响应中无视频 |

以下试探地址在本次请求中均返回 404，不作为订阅入口。

[chi](https://chi2026.acm.org/feed/)、[uist](https://uist.acm.org/2026/feed/)、[mobile](https://mobilehci.acm.org/2026/feed/)、[sigchi](https://sigchi.org/feed/)、[figma](https://www.figma.com/blog/feed.xml)、[figmarss](https://www.figma.com/blog/rss.xml)、[framer](https://www.framer.com/updates/rss.xml)、[proto](https://www.protopie.io/blog/rss.xml)、[origami](https://origami.design/blog/rss.xml)、[mit](https://www.media.mit.edu/feeds/posts/)、[uw](https://makeabilitylab.cs.washington.edu/feed/)、[apple](https://developer.apple.com/videos/rss/news.rss)、[appleall](https://developer.apple.com/videos/rss/all.rss)。

[OpenAlex 跨设备关键词](https://api.openalex.org/works?filter=title.search:%22cross-device%22&sort=publication_date:desc&per_page=20) 和 [移动代理关键词](https://api.openalex.org/works?filter=title.search:%22mobile%20agents%22&sort=publication_date:desc&per_page=20) 各返回 20 条，但混入医学影像、分布式计算或未来出版日期。仅作人工发现，不能按命中量计算趋势。
