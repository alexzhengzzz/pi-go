## 最终复测

[公开站内搜索](https://search.bilibili.com/all?keyword=手机分屏&order=pubdate)用全新 Chrome 环境打开，自动读取 4 个视频详情页的 BV 号和可见发布时间。另两条公开榜单线索及 33 条新闻索引单独记录。[播放器代码](../../host/interaction_hot/public_player.py)按自然播放进度取样，不越过试看限制。[歌词浮窗](https://www.bilibili.com/video/BV1ZhUVzuEPd/?t=7)与[侧栏分屏](https://www.bilibili.com/video/BV189m1zSE6u/?t=17)各取得 12 帧并二次核对。前者 19 日 15:00 发片，[商店版本](https://itunes.apple.com/lookup?id=6741103724&country=cn)早于窗口且未证明该交互当日新增。后者 16 日发片。两条仅进演示库。

# B 站公开采集复测

北京时间 2026 年 12 月 20 日 13 时 22 分。在本机用 [bilipublic.py](../../host/interaction_hot/bilipublic.py) 实测。能自动发现公开榜单的 BV 视频原页和新闻搜索线索。下表为第一轮 HTTP 测试。后续浏览器复测成功，详见下段。

|入口|标题初筛后条数|时间含义|
|---|---:|---|
|[B站 · 公开日榜 BV](https://raw.githubusercontent.com/BlackishGreen33/BiliBili-Analyzer/result/result/list.json)|2|视频发布时间|
|[B站 · 新闻索引 多窗](https://news.google.com/rss/search?q=site%3Abilibili.com%2Fvideo+%E5%88%86%E5%B1%8F+OR+%E5%B0%8F%E7%AA%97+OR+%E6%82%AC%E6%B5%AE%E7%AA%97+OR+%E5%A4%9A%E4%BB%BB%E5%8A%A1+when%3A2d&hl=zh-CN&gl=CN&ceid=CN%3Azh-Hans)|5|新闻索引时间|
|[B站 · 新闻索引 折叠接续](https://news.google.com/rss/search?q=site%3Abilibili.com%2Fvideo+%E6%8A%98%E5%8F%A0%E5%B1%8F+OR+%E8%B7%A8%E5%B1%8F+OR+%E8%B7%A8%E8%AE%BE%E5%A4%87+when%3A2d&hl=zh-CN&gl=CN&ceid=CN%3Azh-Hans)|18|新闻索引时间|
|[B站 · 新闻索引 手机系统](https://news.google.com/rss/search?q=site%3Abilibili.com%2Fvideo+ColorOS+OR+OriginOS+OR+%E6%BE%8E%E6%B9%83OS+OR+OneUI+when%3A2d&hl=zh-CN&gl=CN&ceid=CN%3Azh-Hans)|3|新闻索引时间|
|[B站 · 新闻索引 手机助手](https://news.google.com/rss/search?q=site%3Abilibili.com%2Fvideo+%E9%B8%BF%E8%92%99+OR+%E5%B0%8F%E8%89%BA+OR+%E5%B0%8F%E7%88%B1%E5%90%8C%E5%AD%A6+OR+%E6%89%8B%E6%9C%BA%E5%8A%A9%E6%89%8B+OR+AI%E6%89%8B%E6%9C%BA+OR+%E8%B1%86%E5%8C%85%E6%89%8B%E6%9C%BA+when%3A2d&hl=zh-CN&gl=CN&ceid=CN%3Azh-Hans)|7|新闻索引时间|

## 原片链接与日期核对

[公开日榜格式](https://github.com/BlackishGreen33/BiliBili-Analyzer/blob/main/docs/data-schema.md)说明 pubdate 是视频发布时间。脚本读取[最新清单](https://raw.githubusercontent.com/BlackishGreen33/BiliBili-Analyzer/result/result/list.json)，再取首个已发布日榜，按 BV 号生成原片地址，时区统一 UTC。此渠道为第三方公开索引，有可能延后一天，不能代替厂商首发公告。

[本轮榜单](https://raw.githubusercontent.com/BlackishGreen33/BiliBili-Analyzer/result/result/2026-12-19T17-56-14%2B0800.json) 共 639 条。标题筛中 [极客湾的荣耀 WIN 平板](https://www.bilibili.com/video/BV1uemdz5Eqf/) 458 秒和 [epcdiy 的裸眼体感](https://www.bilibili.com/video/BV16QU8zfEDL/) 346 秒，分别于北京时间 12 月 18 日 11 时和 17 时发布。均在截止窗口前，仅用于采集验收。

Google News 四个限定 B 站视频的检索入口共 33 条。仅收录来源域名为 B 站的标题和公开跳转地址，标记 approx，视频字段留空。一个反例是四台热门大折叠实拍实测，索引时间为 12 月 20 日凌晨，[B 站同名结果](https://search.bilibili.com/zh-Hans/all?keyword=%E5%AF%8C%E5%A3%ABGF670W) 显示评机而论 12 月 3 日发布，不能将索引当首发。

## 播放与限制

本机普通 GET 访问[数码区](https://www.bilibili.com/v/tech/digital/)、[热门列表](https://api.bilibili.com/x/web-interface/popular?pn=1&ps=50)及上方两条视频页均返回 HTTP 412。RSSHub 公共测试服务返回 403 并明确不适宜生产。未尝试绕过限制。日榜只能证明有原片链接，不能证明本机能播放或内容确实展示新动作。无合格视频进入本期。
