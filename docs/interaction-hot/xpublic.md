# X 原帖线索与原片实测

2026 年 12 月 20 日北京时间 13 时，运行 [xpublic.py](../../host/interaction_hot/xpublic.py)。以下计数用于链路验证，包含早报时间窗外条目。

## AIHOT 做法

[官方开源说明](https://github.com/KKKKhazix/AIHOT/blob/785c432b8247c26343935207f849ceffbf257a88/docs/sources.md#x_search)采用付费 SocialData。按作者名搜索、排除回复、按最新排序，生产任务将多个账号合并以控制请求数。[请求实现](https://github.com/KKKKhazix/AIHOT/blob/785c432b8247c26343935207f849ceffbf257a88/packages/backend/src/providers/socialdata.ts#L200)调用 /twitter/search。[帖子解析](https://github.com/KKKKhazix/AIHOT/blob/785c432b8247c26343935207f849ceffbf257a88/packages/backend/src/sources/x.ts#L21)保存正文、作者、媒体与引用关系。[媒体转换](https://github.com/KKKKhazix/AIHOT/blob/785c432b8247c26343935207f849ceffbf257a88/packages/backend/src/providers/socialdata.ts#L232)使用 media_url_https，视频的这一字段可为封面。没有从这段实现看到视频内容理解。

## 本次验证

采用 [AIHOT 正式 JSON 接口](https://aihot.news/openapi-v1.json)的公开动态，按 published 排序，只收 publishedAt 存在且带时区、原始链接指向 X /status/ 的记录。按原帖链接去重，保留 AIHOT 归属页 via。遵守 [AIHOT 使用范围](https://aihot.news/terms)，限个人非商业或组织内部用。缓存查询结果及 ETag，重查带 If-None-Match。

|最近七天搜索词，末行单独取 24 小时分类|X 原帖条数|解析到原生视频|
|---|---:|---:|
|手机|18|2|
|iPhone|7|1|
|Android|30|1|
|小组件|6|0|
|交互|27|2|
|实时语音|15|0|
|[AI 产品近况](https://aihot.news/api/v1/items?mode=all&by=published&window=24h&limit=100&category=ai-products)|6|3|
|去重合计|92|9|

每组只请求最新 100 条，本次未碰到分页。每组优先对头部最多 5 条查询 [FixTweet 公开元数据](https://github.com/FixTweet/FxTwitter)，比对原帖 ID，只取本帖 video.twimg.com 的 MP4，优先 720p。其余可调用 video_for 原帖复查。9 条是找到视频地址的数量，不能等同于 9 个可用交互案例。未开通付费 SocialData，X 的发现范围受 AIHOT 收录及关键词影响，无法直接覆盖指定账号全部时间线。

[AIHOT 线索](https://aihot.news/items/nx8e2qo4omkou4iai68yvueij) → [Suno 官方原帖](https://x.com/suno/status/2134399112758137285) → [视频信息](https://api.fxtwitter.com/suno/status/2134399112758137285) → [X 原生 720p](https://video.twimg.com/amplify_video/2134397860775137280/vid/avc1/1280x720/_71dQA0MamdlLJFP.mp4?tag=29)。实测部分读取返回 206、video/mp4、ftypisom 文件头。元数据时长 183.016 秒。新帖发布于北京时间 12 月 20 日 05:22:58，[Suno 官方更新日志](https://suno.com/release-notes/spin)已在 12 月 17 日介绍该能力。只能标为本期新演示，排除出新功能精选。
