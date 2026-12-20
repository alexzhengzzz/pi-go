# 独立产品与移动创新增量源

2026 年 12 月 20 日北京 13 时以 Python 标准库匿名 GET 并解析，运行 `python3 host/interaction_hot/launch.py` 返回 160 条历史及新增记录。截止 08 时前 24 小时，10 条 Show HN 线索和 2 条版本发布记录在期内。相同事件应合并。接口成功只代表本轮可读。

|入口|实取|判时依据|
|---|---:|---|
|[Product Hunt](https://www.producthunt.com/feed)|50|published，不采用 updated，可能早于榜单日|
|[Show HN](https://hn.algolia.com/api/v1/search_by_date?tags=show_hn&hitsPerPage=300)|29|最近 300 条按移动交互关键词预筛，created_at 仅代表发帖|
|[Beeper](https://blog.beeper.com/feed/)|10|pubDate|
|[Google Products](https://blog.google/innovation-and-ai/products/rss/)|20|pubDate，与专题源可能重叠|
|[F-Droid](https://www.f-droid.org/feed.xml)|20|published，周报只用于追溯原始发布|
|[OmaLauncher](https://api.github.com/repos/SimonSchubert/omalauncher/releases)|30|published_at|
|[Vesper](https://itunes.apple.com/lookup?id=6841392694)|1|currentVersionReleaseDate，覆盖当前版本|

[作者发帖](https://news.ycombinator.com/item?id=50962952)追至 [Vesper 1.2](https://apps.apple.com/us/app/vesper-remote-for-mac/id6841392694)，北京时间 04 时 34 分上线远程屏幕双向音频。另一个[帖子](https://news.ycombinator.com/item?id=50964894)所指 2.0 已过期，但追到 [2.1 桌面迁移](https://github.com/SimonSchubert/omalauncher/releases/tag/v2.1.0)于 07 时 44 分发布。均未真机或视频验证。

[Apple Newsroom](https://www.apple.com/newsroom/rss-feed.rss) 和 [Obsidian](https://obsidian.md/changelog.xml) 仅给 updated。[Perplexity](https://www.perplexity.ai/changelog/rss.xml) 返回 403，[Reddit iOS](https://www.reddit.com/r/iosapps/new/.rss) 返回 429，未纳入。
