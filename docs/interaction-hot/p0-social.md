# 国内社区公开采集验收

2026 年 12 月 20 日北京时间 14 时许，通过 ssh home-local 在 Mac mini 以无登录状态的 Chrome、免费公开 RSS 实测。[采集程序](../../host/interaction_hot/p0_social.py)新增五个入口。下表是不同轮次成功解析的记录数，含历史、重合和无关内容，不能相加当成今天的新事件。

| 平台 | 正常访问的实测结果 | 可用范围 |
|---|---|---|
| 酷安 | [搜索](https://www.coolapk.com/search?q=手机分屏)返回 404。从[首页](https://www.coolapk.com/)进入[编辑精选](https://www.coolapk.com/editorChoice)解析 20 条、[官方评测](https://www.coolapk.com/officialEvaluation)解析 19 条。点开[示例详情](https://www.coolapk.com/feed/75469143)与标题一致 | 直接读取作者、标题、摘要和帖子 ID，保留原页链接。列表日期只有天或相对时间，需另证首发。编辑精选更新较慢 |
| 微博 | [站内检索](https://s.weibo.com/weibo?q=手机分屏)提示登录。公开索引大量只有“微博正文”。通过[新浪主页](https://www.sina.cn/media/6267838038)读取特定公开账号的发言 | 实际接入见 [p0_leads.py](../../host/interaction_hot/p0_leads.py)，没有重复计算站内检索 |
| 抖音 | [站内搜索](https://www.douyin.com/search/手机分屏)提示验证码。[公开检索](https://news.google.com/rss/search?q=site%3Adouyin.com%2Fvideo%20%22折叠屏%22%20when%3A30d&hl=zh-CN&gl=CN&ceid=CN:zh-Hans)遇 TLS 中断和超时，复测成功解析 6 条标题 | 检查结果的来源域名属于抖音。仅保留 Google News 跳转地址和索引时间，仍可能有手机配件等噪声。未取得原片 |
| 小红书 | [站内检索](https://www.xiaohongshu.com/search_result?keyword=手机分屏)提示安全限制，限定 xiaohongshu.com/explore 搜索没有结果。[灵动岛相关报道](https://news.google.com/rss/search?q=%22小红书%22%20%22灵动岛%22%20when%3A30d&hl=zh-CN&gl=CN&ceid=CN:zh-Hans)解析 4 条，[分屏相关报道](https://news.google.com/rss/search?q=%22小红书%22%20%22分屏%22%20when%3A30d&hl=zh-CN&gl=CN&ceid=CN:zh-Hans)解析 2 条 | 两组均是相关词命中的站外媒体线索。没有取得小红书笔记、笔记作者或原片，不能用来衡量平台覆盖率 |

所有五个入口均标记 approx。酷安相对时间换算仅用于粗筛，搜索索引时间不能当作帖子或功能发布时间。今日 08:30 截稿前未从这五个入口确认新功能。iDroid 灵动岛报道的索引时间为 09:44，未计入。
