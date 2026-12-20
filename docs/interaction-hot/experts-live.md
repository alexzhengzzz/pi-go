# 海外专家与视频增量核验

2026 年 12 月 20 日，北京时间。独立入口见 [experts.py](../../host/interaction_hot/experts.py)。从作者主页核对 YouTube 频道，订阅时校验首条视频所属频道。只取 RSS pubDate 或 Atom published，拒绝用 updated 代替。计数含历史内容，供检查连通性。视频只读取标题、说明和观看链接，未审片。

| 入口 | 有发布时间的记录 | 最新发布时间 |
|---|---:|---|
| [LukeW](https://www.lukew.com/rss.xml) | 15 | 2026-12-16T14:00:00+00:00 |
| [Android Faithful](https://www.androidfaithful.com/rss/) | 15 | 2026-12-16T04:08:18+00:00 |
| [iPadBlog.de](https://www.ipadblog.de/feed/) | 10 | 2026-11-20T15:18:15+00:00 |
| [The Verge Android](https://www.theverge.com/rss/android/index.xml) | 10 | 2026-12-11T09:52:05-05:00 |
| [Shane Craig](https://www.youtube.com/feeds/videos.xml?channel_id=UCCKQStaJH5LuMGHHeM9Y-OA) | 15 | 2026-12-19T13:59:03+00:00 |
| [In Depth Tech Reviews](https://www.youtube.com/feeds/videos.xml?channel_id=UCBKhdILeDie8iLkap216g7g) | 15 | 2026-12-20T00:36:18+00:00 |
| [JuanBagnell](https://www.youtube.com/feeds/videos.xml?channel_id=UCvhnYODy6WQ0mw_zi3V1h0g) | 0 | — |
| [Matthew Cassinelli](https://www.youtube.com/feeds/videos.xml?channel_id=UCdtDUhV2qYOp6D7XuviDOKg) | 0 | — |
| [Proper Honest Tech](https://www.youtube.com/feeds/videos.xml?channel_id=UCi7eZm4CkFiLEZ4tF4Er4lA) | 15 | 2026-12-15T16:21:35+00:00 |
| [Brandon Butch](https://www.youtube.com/feeds/videos.xml?channel_id=UCpZy-Hfqcxf-R7nQzlv9Bvw) | 0 | — |
| [ThisIsE](https://www.youtube.com/feeds/videos.xml?channel_id=UCKJgBJcJkc0Q4kZeGIyNTYA) | 15 | 2026-12-19T15:00:17+00:00 |

12 月 19 日 08 时至 20 日 08 时的第一轮有效结果中，两条视频分别涉及安装限制和购物推荐，均剔除。In Depth Tech Reviews 最新一条晚于截稿。

[X 上的 Mishaal Rahman](https://x.com/MishaalRahman) 和 [Federico Viticci](https://x.com/viticci) 公开页两次 HTTP 200，原始响应没有可采集的帖子链接。未接入 X。[Matthew Cassinelli 博客](https://matthewcassinelli.com/feed/) 与 [MacSparky](https://www.macsparky.com/blog/feed/) 返回 403。[Apple Newsroom](https://www.apple.com/newsroom/rss-feed.rss) 样本仅有更新时间，未采用。部分 YouTube 请求出现 503 或超时，失败源不阻塞其他来源。

以下为初次解析失败的三个视频入口单独复测记录，含有效条数、最新时间及标题。

- JuanBagnell 15 2026-12-18T19:06:24+00:00 How much SHOULD Steam Frame Cost? I ASK YOU!
- Matthew Cassinelli 15 2026-08-14T16:58:47+00:00 How to get discounts on Shortcuts apps (New Membership Perk)
- Brandon Butch 15 2026-12-19T18:46:02+00:00 iOS 27.3 - Apple, this is weird!

复测补得 [Brandon Butch 周报](https://www.youtube.com/watch?v=gVEIM4nf5IA)，说明显示为全周回顾，不能证实期内首次公开，剔除。合计 11 个入口均至少成功一次，首轮成功 8 个。
