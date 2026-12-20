## 浏览器复测结果

常规 Chrome 打开原始文章，已读取[火山引擎电影创作](https://mp.weixin.qq.com/s/lO5bdKAiqb2vntCu5XYXxg)正文 3432 字符、[豆包座舱助手](https://mp.weixin.qq.com/s/jxeUv48KE21a8ouXYOiJRA)正文 1707 字符，另外还打开了面壁智能的活动预告。可灵创作赛页面没有可见正文。前两篇未发现可播放视频，微信内嵌视频尚未实证。每天编辑阶段按候选优先级最多打开 5 篇，保存核验摘要供编辑，不分发全文。

# 微信公众号采集验收

2026 年 12 月 20 日 13 时 20 分，北京时间。已接通公众号公开索引，能发现原文、作者与发布时间。对原文的直接访问受微信验证限制，无法承诺独立追踪任意公众号，也未取得微信内嵌视频。

## AIHOT 源码证据

- [信源文档](https://github.com/KKKKhazix/AIHOT/blob/785c432b8247c26343935207f849ceffbf257a88/docs/sources.md#L205-L211)定义 mp_account 的公众号原始 ID、昵称及外部更新模式。[采集函数](https://github.com/KKKKhazix/AIHOT/blob/785c432b8247c26343935207f849ceffbf257a88/packages/backend/src/sources/collect.ts#L425-L432)遇到这种来源直接跳过轮询。
- [推送协议](https://github.com/KKKKhazix/AIHOT/blob/785c432b8247c26343935207f849ceffbf257a88/docs/sources.md#L240-L267)由另一个采集工具调用，按 sourceId 关联。[部署说明](https://github.com/KKKKhazix/AIHOT/blob/785c432b8247c26343935207f849ceffbf257a88/docs/deploy.md#L340)提及付费采集。仅据这一版公开代码不能确认线上公众号采集的供应商。没有调用其写入接口，也未改动原订阅。

## Interaction Hot 如何取数

[采集器](../../host/interaction_hot/wxpublic.py)按 [AIHOT 公开 API 规范](https://aihot.news/openapi-v1.json)查询[最近七天的公众号关键词结果](https://aihot.news/api/v1/items?mode=all&by=published&limit=100&q=%E5%85%AC%E4%BC%97%E5%8F%B7&window=7d)，最多三页。只取原文域名为 mp.weixin.qq.com、路径为文章且 publishedAt 有时区的记录，按原始链接去重。每条保留作者、标题、发布时间、摘要和索引归属。按[使用条款](https://aihot.news/terms)用于内部研究。此关键词可能漏掉未标识公众号的记录，不能据此计算全量召回率。

运行 `python3 host/interaction_hot/wxpublic.py` 可重复测试。公开检索返回 84 条，筛出 78 篇，来自 19 个名称，主程序的 fetch 适配验证也返回 78 条。此处应按一个入口统计。

|作者|篇数|作者|篇数|
|---|---:|---|---:|
|百度智能云|15|火山引擎|13|
|卡尔的AI沃茨|8|千问APP|7|
|数字生命卡兹克|5|腾讯混元|4|
|MiniMax|4|昆仑万维|3|
|腾讯元宝|3|小红书技术|3|
|可灵AI|2|蚂蚁百灵|2|
|京东JoyAI|2|通义实验室|2|
|面壁智能|1|龙猫LongCat|1|
|生数科技|1|阶跃星辰|1|
|DeepSeek|1|合计|78|

12 月 19 日 08 时至 20 日 08 时前，仅有[火山引擎电影创作](https://mp.weixin.qq.com/s/lO5bdKAiqb2vntCu5XYXxg)和[可灵 AI 创作赛](https://mp.weixin.qq.com/s/01e9kkgKtJ_hZcJ0lfqwMw)。二者入口均发生跳转，火山引擎文章随正常跳转落到微信验证页面。没有把验证页面计为成功，也没有把创作内容视作竞品操作演示。可对候选调用 inspect_original(url) 按需核对原文，只有可读的正文中实际出现播放器或视频链接才给出视频候选，仍需核实画面与时间。
