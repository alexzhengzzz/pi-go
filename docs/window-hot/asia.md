# 亚洲手机窗口信源实测

2026-12-19 UTC，用 curl 匿名 GET 跟随重定向，检查响应中的文章、链接和日期。以下记录包含未入库和沉寂的候选源，供排查与换源。条数按这次响应中的原始节点统计，日期取首条，不等同于 AIHOT 最终入库条数。单次可读无法保证长时间稳定。

## 六家厂商的跟踪入口

| 厂商 | 首选动态入口 | 适合用来校准窗口筛选的实例 |
|---|---|---|
| 华为 | [鸿蒙新闻中心（媒体）](https://hmos.ithome.com/harmonyosnews) | [Mate X6 全景多窗](https://consumer.huawei.com/cn/support/content/zh-cn16037000/) 和 [悬浮窗](https://consumer.huawei.com/cn/support/content/zh-cn16037009/) |
| 荣耀 | [中国新闻档案](https://www.honor.com/cn/news/archive/) | [Magic V5 多应用协同](https://www.honor.com/global/news/honor-ai-magic-v5/) |
| 小米 | [澎湃 OS 标签（媒体）](https://www.ithome.com/tags/%E6%BE%8E%E6%B9%83%20OS/) | [REDMI Note 14 悬浮窗支持](https://www.mi.com/global/support/faq/details/KA-529950/) |
| OPPO | [ColorOS 17 标签（媒体）](https://www.ithome.com/tags/ColorOS%2017/) | [Find N5 无界视野](https://www.oppo.com/en/newsroom/stories/find-n5-coloros-ai-productivity/) 和 [Find N6 自由窗口](https://www.oppo.com/en/newsroom/press/oppo-launches-find-n6/) |
| vivo | [中国新闻中心](https://www.vivo.com.cn/brand/news/list) | [X Fold5 多任务体验（用户帖）](https://bbs.vivo.com.cn/newbbs/thread/38634514) |
| 三星 | [One UI 官方 RSS](https://news.samsung.com/global/tag/one-ui/feed) | [Good Lock 与多尺寸适配](https://developer.samsung.com/sdp/blog/en/2024/01/09/best-practices-of-app-development-for-various-screen-sizespowered-by-good-lock) |

表中的单篇文章经访问核对，适合作为筛选样例。实际监控应使用动态入口。厂商新闻常混入影像、营销和硬件消息，仅当文中涉及分屏、窗口形态、跨屏、大小屏连续性或相关 API 时才建议入选。版本号标签要在系统换代时更新。

## 厂商列表与中文垂直标签

IT 之家和鸿蒙新闻中心的列表项使用 `ul.bl li div.c`，标题与链接用 `a.title`。用 `publishedAtRegex` 提取 `data-ot="([^"]+)"` 中的完整时间，避免使用页面上缺年份的短日期。同一媒体的多个标签会重复收文，统计热度时应合并。分屏、多窗口等字面上最准确的标签，实测已多年未更新。

| 列表 | 节点数 | 首条日期 |
|---|---:|---|
| [Samsung Developer](https://developer.samsung.com/blog/en-us) | 30 | Dec 15, 2026 |
| [HONOR Global](https://www.honor.com/global/news/) | 7 | November 24, 2026 |
| [荣耀中国](https://www.honor.com/cn/news/archive/) | 20 | 2026年12月16日 |
| [vivo 中国](https://www.vivo.com.cn/brand/news/list) | 10 | 产品发布·2026年12月14日 |
| [vivo Global](https://www.vivo.com/en/about-vivo/news) | 6 | BARCELONA, March 4, 2026 |
| [分屏](https://www.ithome.com/tags/%E5%88%86%E5%B1%8F/) | 10 | 2021-09-03 |
| [小窗](https://www.ithome.com/tags/%E5%B0%8F%E7%AA%97/) | 0 | 404 |
| [多窗口](https://www.ithome.com/tags/%E5%A4%9A%E7%AA%97%E5%8F%A3/) | 2 | 2017-09-20 |
| [折叠屏](https://www.ithome.com/tags/%E6%8A%98%E5%8F%A0%E5%B1%8F/) | 19 | 2026-12-13 |
| [折叠屏手机](https://www.ithome.com/tags/%E6%8A%98%E5%8F%A0%E5%B1%8F%E6%89%8B%E6%9C%BA/) | 18 | 2026-12-17 |
| [澎湃 OS](https://www.ithome.com/tags/%E6%BE%8E%E6%B9%83%20OS/) | 20 | 2026-12-17 |
| [澎湃OS](https://www.ithome.com/tags/%E6%BE%8E%E6%B9%83OS/) | 20 | 2026-08-27 |
| [ColorOS 17](https://www.ithome.com/tags/ColorOS%2017/) | 20 | 2026-12-14 |
| [OriginOS 7](https://www.ithome.com/tags/OriginOS%207/) | 20 | 2026-12-10 |
| [MagicOS 11](https://www.ithome.com/tags/MagicOS%2011/) | 20 | 2026-11-30 |
| [华为实况窗](https://www.ithome.com/tags/%E5%8D%8E%E4%B8%BA%E5%AE%9E%E5%86%B5%E7%AA%97/) | 2 | 2024-06-24 |
| [HarmonyOS 7](https://www.ithome.com/tags/HarmonyOS%207/) | 20 | 2026-12-16 |
| [鸿蒙](https://www.ithome.com/tags/%E9%B8%BF%E8%92%99/) | 20 | 2026-12-19 |
| [One UI 9](https://www.ithome.com/tags/One%20UI%209/) | 15 | 2026-11-06 |
| [悬浮窗](https://www.ithome.com/tags/%E6%82%AC%E6%B5%AE%E7%AA%97/) | 0 | 404 |
| [桌面模式](https://www.ithome.com/tags/%E6%A1%8C%E9%9D%A2%E6%A8%A1%E5%BC%8F/) | 5 | 2026-12-15 |
| [三星 DeX](https://www.ithome.com/tags/%E4%B8%89%E6%98%9F%20DeX/) | 1 | 2023-05-14 |
| [自由窗口](https://www.ithome.com/tags/%E8%87%AA%E7%94%B1%E7%AA%97%E5%8F%A3/) | 0 | 404 |
| [鸿蒙 6](https://www.ithome.com/tags/%E9%B8%BF%E8%92%99%206/) | 16 | 2026-10-26 |
| [平行视界](https://www.ithome.com/tags/%E5%B9%B3%E8%A1%8C%E8%A7%86%E7%95%8C/) | 4 | 2026-04-30 |
| [大折叠](https://www.ithome.com/tags/%E5%A4%A7%E6%8A%98%E5%8F%A0/) | 0 | 404 |
| [三折叠](https://www.ithome.com/tags/%E4%B8%89%E6%8A%98%E5%8F%A0/) | 20 | 2026-11-25 |
| [灵动岛](https://www.ithome.com/tags/%E7%81%B5%E5%8A%A8%E5%B2%9B/) | 20 | 2026-12-17 |
| [harmonyosnews](https://hmos.ithome.com/harmonyosnews) | 30 | 2026-12-19 |

### 厂商网页解析提示

以下是对本次静态页面的观察。配置实际采用哪些入口，以主信源库为准。可在 AIHOT 的 `web_list` 预览中用 `a[href]` 作为链接选择器。若日期前带地名或文章分类，应先确认日期解析正确再启用。

| 入口 | itemSelector | titleSelector | publishedAtSelector |
|---|---|---|---|
| Samsung Developer | `a.blog-card` | `h3` | `.mobile-date` |
| HONOR Global | `div.section_flex` | `h2.slogan_title` | `p.bottom_date` |
| 荣耀中国 | `.news-info` | `h3.news-title` | `.news-time.news-mob` |
| vivo 中国 | `.content-list a.delay-list` | `h4` | `em` |
| vivo Global | `li.list-container-item` | `.list-container-title` | `.list-container-time` |

## RSS 与 Atom 采样

三星 Newsroom 为厂商自有渠道。SamMobile、Gizmochina、Huawei Central 等为独立媒体。V2EX 的帖文仅建议用作用户反馈线索。旧款型号和停更标签可用作历史核对。[XiaomiTime](https://xiaomitime.com/feed/) 在本次访问中跳至 [XimiTimes](https://ximitimes.com/feed/)，不要当成两家媒体。

| 入口 | 节点数 | 首条时间 |
|---|---:|---|
| [news.samsung.com/global/feed](https://news.samsung.com/global/feed) | 50 | Fri, 18 Dec 2026 08:00:00 +0000 |
| [news.samsung.com/kr/feed](https://news.samsung.com/kr/feed) | 20 | Fri, 18 Dec 2026 08:00:00 +0000 |
| [news.samsung.com/global/tag/one-ui/feed](https://news.samsung.com/global/tag/one-ui/feed) | 37 | Wed, 16 Sep 2026 21:00:00 +0000 |
| [news.samsung.com/global/tag/galaxy-z-fold/feed](https://news.samsung.com/global/tag/galaxy-z-fold/feed) | 9 | Wed, 09 Sep 2026 01:00:00 +0000 |
| [news.samsung.com/global/tag/foldable/feed](https://news.samsung.com/global/tag/foldable/feed) | 50 | Wed, 09 Sep 2026 01:00:00 +0000 |
| [news.samsung.com/global/tag/samsung-dex/feed](https://news.samsung.com/global/tag/samsung-dex/feed) | 48 | Thu, 04 Sep 2025 18:30:47 +0000 |
| [news.samsung.com/global/tag/galaxy-z-fold7/feed](https://news.samsung.com/global/tag/galaxy-z-fold7/feed) | 17 | Tue, 25 Nov 2025 09:00:00 +0000 |
| [news.samsung.com/global/tag/galaxy-z-fold8/feed](https://news.samsung.com/global/tag/galaxy-z-fold8/feed) | 12 | Wed, 16 Sep 2026 08:00:00 +0000 |
| [news.samsung.com/global/tag/galaxy-z-fold8-ultra/feed](https://news.samsung.com/global/tag/galaxy-z-fold8-ultra/feed) | 15 | Wed, 16 Sep 2026 08:00:00 +0000 |
| [news.samsung.com/global/tag/one-ui-9/feed](https://news.samsung.com/global/tag/one-ui-9/feed) | 7 | Wed, 30 Sep 2026 21:00:00 +0000 |
| [sammobile.com/tag/one-ui/feed/](https://www.sammobile.com/tag/one-ui/feed/) | 10 | Tue, 08 Dec 2026 20:17:53 +0000 |
| [sammobile.com/tag/galaxy-z-fold-8/feed/](https://www.sammobile.com/tag/galaxy-z-fold-8/feed/) | 10 | Fri, 18 Dec 2026 13:33:43 +0000 |
| [sammobile.com/tag/samsung-dex/feed/](https://www.sammobile.com/tag/samsung-dex/feed/) | 10 | Thu, 19 Nov 2026 07:16:58 +0000 |
| [sammobile.com/tag/one-ui-9-5/feed/](https://www.sammobile.com/tag/one-ui-9-5/feed/) | 10 | Fri, 18 Dec 2026 13:33:43 +0000 |
| [sammobile.com/tag/multi-window/feed/](https://www.sammobile.com/tag/multi-window/feed/) | 7 | Fri, 04 Jan 2019 12:30:23 +0000 |
| [sammobile.com/tag/good-lock/feed/](https://www.sammobile.com/tag/good-lock/feed/) | 10 | Tue, 08 Dec 2026 20:17:53 +0000 |
| [sammobile.com/tag/multistar/feed/](https://www.sammobile.com/tag/multistar/feed/) | 9 | Thu, 02 Jul 2026 08:35:24 +0000 |
| [sammobile.com/tag/galaxy-z-trifold/feed/](https://www.sammobile.com/tag/galaxy-z-trifold/feed/) | 10 | Wed, 02 Dec 2026 21:16:02 +0000 |
| [gizmochina.com/tag/foldable/feed/](https://www.gizmochina.com/tag/foldable/feed/) | 40 | Thu, 28 Aug 2025 03:04:36 +0000 |
| [gizmochina.com/tag/hyperos/feed/](https://www.gizmochina.com/tag/hyperos/feed/) | 40 | Fri, 09 Oct 2026 08:15:20 +0000 |
| [gizmochina.com/tag/coloros/feed/](https://www.gizmochina.com/tag/coloros/feed/) | 40 | Tue, 28 Apr 2026 22:01:40 +0000 |
| [gizmochina.com/tag/originos/feed/](https://www.gizmochina.com/tag/originos/feed/) | 22 | Fri, 17 Oct 2025 16:29:08 +0000 |
| [gizmochina.com/tag/foldable-phones/feed/](https://www.gizmochina.com/tag/foldable-phones/feed/) | 23 | Mon, 21 Sep 2026 13:45:21 +0000 |
| [gizmochina.com/tag/harmonyos/feed/](https://www.gizmochina.com/tag/harmonyos/feed/) | 40 | Mon, 20 Apr 2026 16:15:05 +0000 |
| [gizmochina.com/tag/magicos/feed/](https://www.gizmochina.com/tag/magicos/feed/) | 10 | Thu, 17 Jul 2025 23:04:14 +0000 |
| [gizmochina.com/tag/foldable-phone/feed/](https://www.gizmochina.com/tag/foldable-phone/feed/) | 40 | Mon, 07 Sep 2026 04:10:57 +0000 |
| [gizmochina.com/tag/hyperos-4/feed/](https://www.gizmochina.com/tag/hyperos-4/feed/) | 25 | Thu, 12 Nov 2026 06:14:41 +0000 |
| [gizmochina.com/tag/originos-7/feed/](https://www.gizmochina.com/tag/originos-7/feed/) | 11 | Sun, 11 Oct 2026 14:28:53 +0000 |
| [gizmochina.com/tag/foldables/feed/](https://www.gizmochina.com/tag/foldables/feed/) | 21 | Mon, 03 Jun 2024 04:54:32 +0000 |
| [gizmochina.com/tag/coloros-17/feed/](https://www.gizmochina.com/tag/coloros-17/feed/) | 22 | Mon, 23 Nov 2026 12:14:04 +0000 |
| [gizmochina.com/tag/harmonyos-6/feed/](https://www.gizmochina.com/tag/harmonyos-6/feed/) | 5 | Tue, 30 Jun 2026 03:49:23 +0000 |
| [gizmochina.com/tag/harmonyos-7/feed/](https://www.gizmochina.com/tag/harmonyos-7/feed/) | 1 | Fri, 12 Jun 2026 10:58:38 +0000 |
| [gizmochina.com/tag/magicos-11/feed/](https://www.gizmochina.com/tag/magicos-11/feed/) | 6 | Mon, 26 Oct 2026 04:59:10 +0000 |
| [gizmochina.com/tag/magicos-10/feed/](https://www.gizmochina.com/tag/magicos-10/feed/) | 4 | Sat, 13 Dec 2025 00:43:00 +0000 |
| [gizmochina.com/tag/foldable-smartphones/feed/](https://www.gizmochina.com/tag/foldable-smartphones/feed/) | 26 | Sat, 19 Sep 2026 07:35:33 +0000 |
| [xiaomitime.com/feed/](https://xiaomitime.com/feed/) | 10 | Sat, 19 Dec 2026 14:49:02 +0000 |
| [xiaomiui.net/feed/](https://xiaomiui.net/feed/) | 10 | Sat, 19 Dec 2026 09:24:06 +0000 |
| [ithome.com/rss/](https://www.ithome.com/rss/) | 60 | Sat, 19 Dec 2026 15:40:38 GMT |
| [huaweiupdate.com/feed/](https://www.huaweiupdate.com/feed/) | 10 | Wed, 15 Jul 2026 22:19:02 +0000 |
| [huaweicentral.com/feed/](https://www.huaweicentral.com/feed/) | 10 | Sat, 19 Dec 2026 10:54:02 +0000 |
| [androidauthority.com/tag/foldable-phones/feed/](https://www.androidauthority.com/tag/foldable-phones/feed/) | 80 | Fri, 18 Dec 2026 18:31:37 +0000 |
| [v2ex.com/feed/android.xml](https://www.v2ex.com/feed/android.xml) | 50 | 2026-12-16T22:48:27Z |
| [v2ex.com/feed/huawei.xml](https://www.v2ex.com/feed/huawei.xml) | 50 | 2026-12-18T10:40:44Z |
| [v2ex.com/feed/miui.xml](https://www.v2ex.com/feed/miui.xml) | 50 | 2026-10-22T11:18:36Z |
| [v2ex.com/feed/harmonyos.xml](https://www.v2ex.com/feed/harmonyos.xml) | 2 | 2026-12-09T02:35:29Z |
| [v2ex.com/feed/samsung.xml](https://www.v2ex.com/feed/samsung.xml) | 50 | 2026-02-24T10:53:09Z |
| [v2ex.com/feed/xiaomi.xml](https://www.v2ex.com/feed/xiaomi.xml) | 50 | 2026-12-14T08:55:22Z |
| [v2ex.com/feed/ios.xml](https://www.v2ex.com/feed/ios.xml) | 50 | 2026-12-17T07:52:43Z |
| [v2ex.com/feed/ipad.xml](https://www.v2ex.com/feed/ipad.xml) | 50 | 2026-12-05T13:07:40Z |
| [v2ex.com/feed/iphone.xml](https://www.v2ex.com/feed/iphone.xml) | 50 | 2026-12-18T03:36:29Z |
| [v2ex.com/feed/apple.xml](https://www.v2ex.com/feed/apple.xml) | 50 | 2026-12-19T15:20:30Z |

## 不直接启用的入口

| 观测结果 | 实测入口 |
|---|---|
| 404，未找到订阅或页面 | [developer.samsung.com/rss.xml](https://developer.samsung.com/rss.xml)、[developer.samsung.com/blog/en-us/feed](https://developer.samsung.com/blog/en-us/feed)、[www.vivo.com/cn/about-vivo/news](https://www.vivo.com/cn/about-vivo/news)、[developer.samsung.com/blog/en-us/rss.xml](https://developer.samsung.com/blog/en-us/rss.xml)、[developer.samsung.com/blog/en/tag/Foldable](https://developer.samsung.com/blog/en/tag/Foldable)、[community.oneplus.com](https://community.oneplus.com/)、[developer.samsung.com/blog/en/tag/Foldables](https://developer.samsung.com/blog/en/tag/Foldables)、[www.ithome.com/rss/android.xml](https://www.ithome.com/rss/android.xml)、[www.sammobile.com/tag/one-ui-9/feed](https://www.sammobile.com/tag/one-ui-9/feed/)、[oxygenupdater.com/news/rss.xml](https://oxygenupdater.com/news/rss.xml)、[www.androidauthority.com/tag/one-ui/feed](https://www.androidauthority.com/tag/one-ui/feed/)、[www.androidauthority.com/tag/hyperos/feed](https://www.androidauthority.com/tag/hyperos/feed/)、[www.androidauthority.com/tag/coloros/feed](https://www.androidauthority.com/tag/coloros/feed/) |
| 未取得有效响应 | [blog.mi.com/en/feed](https://blog.mi.com/en/feed/) |
| 406，请求不被接受 | [www.huaweicentral.com/tag/harmonyos/feed](https://www.huaweicentral.com/tag/harmonyos/feed/)、[www.huaweicentral.com/tag/harmonyos-next/feed](https://www.huaweicentral.com/tag/harmonyos-next/feed/)、[www.huaweicentral.com/category/harmonyos/feed](https://www.huaweicentral.com/category/harmonyos/feed/)、[www.huaweicentral.com/category/software/feed](https://www.huaweicentral.com/category/software/feed/)、[www.huaweicentral.com/category/harmonyos-6/feed](https://www.huaweicentral.com/category/harmonyos-6/feed/)、[www.huaweicentral.com/category/harmonyos-7/feed](https://www.huaweicentral.com/category/harmonyos-7/feed/) |
| 403，访问受限 | [www.sammyfans.com/tag/one-ui/feed](https://www.sammyfans.com/tag/one-ui/feed/) |
| HTTP 200 但正文为空 | [www.v2ex.com/feed/androiddev.xml](https://www.v2ex.com/feed/androiddev.xml)、[www.v2ex.com/feed/oneplus.xml](https://www.v2ex.com/feed/oneplus.xml)、[www.v2ex.com/feed/mi.xml](https://www.v2ex.com/feed/mi.xml)、[www.v2ex.com/feed/oppo.xml](https://www.v2ex.com/feed/oppo.xml)、[www.v2ex.com/feed/vivo.xml](https://www.v2ex.com/feed/vivo.xml) |
| 静态响应未确认可持续提取带发布日期的手机文章列表 | [www.hihonor.com/cn/news](https://www.hihonor.com/cn/news/)、[www.huawei.com/cn/news](https://www.huawei.com/cn/news)、[developer.huawei.com/consumer/cn/doc](https://developer.huawei.com/consumer/cn/doc/)、[www.mi.com/global/discover/news](https://www.mi.com/global/discover/news/)、[www.oppo.com/en/newsroom/press](https://www.oppo.com/en/newsroom/press/)、[www.oppo.com/cn/newsroom/press](https://www.oppo.com/cn/newsroom/press/)、[www.oneplus.com/global/press](https://www.oneplus.com/global/press)、[developer.huawei.com/consumer/cn/blog](https://developer.huawei.com/consumer/cn/blog/)、[www.oppo.com/en/newsroom](https://www.oppo.com/en/newsroom/)、[consumer.huawei.com/en/press/news](https://consumer.huawei.com/en/press/news/)、[consumer.huawei.com/cn/press/news](https://consumer.huawei.com/cn/press/news/)、[developer.huawei.com/consumer/cn/notice](https://developer.huawei.com/consumer/cn/notice/)、[community.oppo.com](https://community.oppo.com/)、[bbs.vivo.com.cn/newbbs](https://bbs.vivo.com.cn/newbbs/)、[club.huawei.com](https://club.huawei.com/)、[consumer.huawei.com/cn/community](https://consumer.huawei.com/cn/community/)、[www.xiaomi.cn](https://www.xiaomi.cn/)、[www.oneplus.com/cn/bbs](https://www.oneplus.com/cn/bbs)、[www.oppo.cn](https://www.oppo.cn/)、[www.coolapk.com](https://www.coolapk.com/) |
| 荣耀论坛列表可能将最新评论时间当作发帖时间，需单独验证详情页发布时间 | [club.honor.com](https://club.honor.com/)、[club.honor.com/cn/forum-5624-1.html](https://club.honor.com/cn/forum-5624-1.html)、[club.honor.com/cn/forum-5394-1.html](https://club.honor.com/cn/forum-5394-1.html)、[club.honor.com/cn/forum-455-1.html](https://club.honor.com/cn/forum-455-1.html)、[club.honor.com/cn/opinion_thread-list.html](https://club.honor.com/cn/opinion_thread-list.html) |
| 跳转至 Android Authority 综合订阅，失去标签筛选 | [www.androidauthority.com/tag/oxygen-os/feed](https://www.androidauthority.com/tag/oxygen-os/feed/) |
