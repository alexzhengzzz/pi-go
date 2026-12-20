# 国内公开社区采集复验

北京时间 2026 年 12 月 20 日 13 时，使用 Python 标准库向公开页面发起正常 GET，未登录。运行 `python3 host/interaction_hot/china.py` 可重测。数字为列表解析量，包含置顶、旧内容、转载和重复链接，不能作为当日入选数量。

| 入口 | 解析记录 | 可用字段与限制 |
|---|---:|---|
|三星盖乐世社区 [AI 专区](https://www.samsungmembers.cn/bbs/usage/ai) · [实用功能汇](https://www.samsungmembers.cn/bbs/soft/functions) · [Galaxy Z](https://www.samsungmembers.cn/bbs/galaxyz.html)|22、22、21|取标题、帖子链接和列表作者旁的时间。缺年份时参考服务器 Date 换算北京时间，忽略“几分钟前”。[抽查原帖](https://www.samsungmembers.cn/thread-3879445-437-0.html)正文有完整年月日。复核时以正文和首发公告为准。|
|V2EX [Android](https://www.v2ex.com/feed/android.xml) · [Apple](https://www.v2ex.com/feed/apple.xml) · [iPhone](https://www.v2ex.com/feed/iphone.xml) · [分享创造](https://www.v2ex.com/feed/create.xml) · [小米](https://www.v2ex.com/feed/xiaomi.xml)|各 50|使用 Atom published，去掉回复锚点，提取正文中的 B 站和微信链接。非官方社区，仅供发现线索。|
|[IT之家综合 RSS](https://www.ithome.com/rss/)|5|按标题筛选手机任务交互和 AI 入口，用 pubDate。与已有专题按网址去重。|

## 直采限制

- [B 站数码](https://www.bilibili.com/v/tech/digital/)和公开搜索请求返回 412，未接入直接采集。[微信公众平台](https://mp.weixin.qq.com/)仅有平台页面，[搜狗微信检索](https://weixin.sogou.com/weixin?type=2&query=手机分屏)返回 200 但正文为空。此次公开帖子正文提取到两条 B 站链接、一条微信文章，未确认播放、内容和发布时间。
- [vivo 社区](https://bbs.vivo.com.cn/newbbs/)与 [OPPO 社区](https://community.oppo.com/)没有解析出带时间的稳定列表。[荣耀](https://club.honor.com/cn/)、[华为](https://consumer.huawei.com/cn/community/)和[小米](https://www.xiaomi.cn/)社区在当前网络发生 TLS 超时或连接中断。均未计入接入数量。

采集端收集原始线索。编辑端应剔除故障、求助、修复、营销和未经核实的转载。发现演示链接本身无法证明功能是当日首发。
