# 移动 AI 与任务交互的官方信源

2026 年 12 月 20 日北京时间采样。先请求公开入口，再检查 XML 的标题、日期和链接，或从网页找到重复的文章卡片。表内数量为本次 HTTP 返回的原始节点数，不代表每天的新增量。最终能否直接入库，以 AIHOT 的实际解析为准。这里的端侧指交互发生在用户设备上，不推断模型在本机运行。

## 最有启发的三个操作

1. **说完就走，回来接手结果。** [Google 12 月 14 日的 Gemini Live 说明](https://blog.google/innovation-and-ai/products/gemini-app/new-gemini-live-agent/)介绍，Android 和 iOS 用户可以在交谈时发起多个任务，通话结束或锁屏后继续处理。[另一篇官方公告](https://blog.google/innovation-and-ai/products/gemini-app/new-gemini-agent/)把多项任务放在同一个会话中。新助理首批地区包括美国、加拿大、澳大利亚和韩国，Live 功能有自己的分批开放计划。对多窗设计的启发是把任务进度、产物预览和打开原应用分别设计，后台任务无需各占一个可见窗口。
2. **把组合留在切换器里。** [Opera 12 月 18 日的 Android 更新](https://blogs.opera.com/mobile/2026/12/pinned-tabs-are-here-opera-one-for-androids-tab-management-just-got-even-better/)允许长按标签页或整个标签组并固定到顶部，之后可从顶栏直达。可以借鉴到手机最近任务界面，让用户固定“地图和行程”这个组合，独立于最近打开的应用顺序。系统级分屏组合属于设计建议。
3. **把答案变成操作界面。** [OpenAI 12 月 18 日的工程说明](https://openai.com/index/how-we-built-intelligent-ui/)谈到移动设备上的答案组件如何接入原生视图、导航、浮层和手势。一个可探索的场景是比较几个地点后，在悬浮卡片里直接调整地点和路线，保留背后的聊天或地图上下文。此文是实现说明，不能据此断言某款手机增加了系统小窗。

## 演示核验

由官方页面提取媒体地址，curl 带 Range 返回 206 和 video/mp4，ffprobe 识别为 H.264。下表前四段另用 ffmpeg 抽帧检查。直链随源站更新可能改变，失效时可从上方原文找回。视频均由来源方托管。

| 演示 | 抽帧所见 | 证据边界 |
|---|---|---|
| [Gemini 相机到任务卡片，13 秒](https://storage.googleapis.com/gweb-uniblog-publish-prod/original_videos/vega_blog_inline3_261213a_blog.mp4) | 约 3 秒相机对准食品，约 9 秒出现带 Open 按钮的捐赠表格，约 11 秒下方出现 Gmail 草稿 | 不能断言邮件已发送 |
| [Gemini 并行委托，6 秒](https://storage.googleapis.com/gweb-uniblog-publish-prod/original_videos/vega_blog_inline2_261212d_blog.mp4) | 查药店营业时间、查球赛回复、订纸巾三项委托依次进入会话，顶部显示处理中 | 画面只展示委托，不能确认完成 |
| [Opera 标签固定，7.2 秒](https://www-static-blogs.operacdn.com/mobile/wp-content/uploads/sites/4/2026/12/Pin-your-favorite-tabs-1.mp4) | 约 1 秒弹出 Pin 菜单，约 2 秒卡片置顶，后续显示顶栏入口 | 属于浏览器内的交互 |
| [Siri 提词动画，15 秒](https://www.apple.com/newsroom/videos/2026/autoplay/12/apple-siri-prompts/large_2x.mp4) | 只有滚动的提示语 | 排除，不作操作视频 |
| [Gemini 会话，36.2 秒](https://storage.googleapis.com/gweb-uniblog-publish-prod/original_videos/vega_blog_inline1_261213b_blog.mp4) | 仅确认媒体流与官方标注 | 不作为已看过的演示引用 |

其他值得观察的入口包括 [ChatGPT 在移动端边交流边共享相机或屏幕](https://openai.com/index/introducing-gpt-live-1-2/)、[Ask Brave 并列聊天和方案面板](https://brave.com/blog/ask-brave-boards/)和 [Notion 生成交互模块](https://www.notion.com/releases/2026-12-16)。Brave 文中有 6 个 Vimeo 组件，Notion 带 YouTube 链接。未逐段验证这两组视频的可播放性，也未核实手机端是否沿用同样布局。

## 可重复订阅的官方入口

| 地址 | 原始条数 | 用途 |
|---|---:|---|
| [Google Gemini](https://blog.google/products-and-platforms/products/gemini/rss/) | 20 | 跨应用、并行任务与相机交互 |
| [Google Search](https://blog.google/products/search/rss/) | 20 | 从内容识别到下一步操作 |
| [Android](https://blog.google/products/android/rss/) | 20 | 系统交互与应用联动 |
| [Pixel](https://blog.google/products/pixel/rss/) | 20 | 手机上的小组件和助理 |
| [Google AI](https://blog.google/technology/ai/rss/) | 20 | 与产品频道重复，按原文合并 |
| [Google 综合](https://blog.google/rss/) | 20 | 召回补充，混杂企业资讯 |
| [DeepMind](https://deepmind.google/blog/rss.xml) | 100 | 仅保留明确影响人机交互的研究 |
| [OpenAI](https://openai.com/news/rss.xml) | 1481 | 筛选手机交互、原生 UI、接管和跨设备，不收模型跑分 |
| [Apple Newsroom](https://www.apple.com/newsroom/rss-feed.rss) | 20 | [Siri 跨应用案例](https://www.apple.com/newsroom/2026/12/things-to-try-with-siri-ai/) |
| [Meta](https://about.fb.com/news/feed/) | 10 | 眼镜、消息和多设备协作。年度回顾不能算新发布 |
| [Opera Mobile](https://blogs.opera.com/mobile/feed/) | 10 | 标签、分组和内容任务 |
| [Brave](https://brave.com/blog/index.xml) | 10 | 浏览器与可编辑任务面板 |
| [Figma](https://www.figma.com/blog/feed/atom.xml) | 792 | 交互生成与协作，低频补充 |
| [DuckDuckGo](https://spreadprivacy.com/rss/) | 15 | 浏览器助理，样本更新较慢 |

### 静态列表与需另行处理的来源

| 列表 | 条目、链接、标题、时间选择器 |
|---|---|
| [Claude](https://claude.com/changelog) | `article[data-post]` · `h2 a` · `h2` · `span[class*="postDate"]` |
| [Notion](https://www.notion.com/releases) | `article` · `a[href^="/releases/"]` · `h2` · `time` |
| [Snap](https://newsroom.snap.com/) | `.editorial-gallery-card` · `a[href]` · `h5` · `time` |
| [Copilot](https://www.microsoft.com/en-us/copilot/blog/) | `article.card-block` · `h3 a` · `h3` · `time` |
| [rabbit](https://www.rabbit.tech/blog) | `a:has(time)` · 取自身链接 · `h2` · `time` |
| [Telegram](https://telegram.org/blog) | `a.dev_blog_card_link_wrap` · 取自身链接 · `h4` · `.dev_blog_card_date` |

[ChatGPT 发布说明](https://help.openai.com/en/articles/6825453-chatgpt-release-notes)有按日期分组的连续正文，适合单页切分，不能直接把整页反复当作新文章。[WhatsApp](https://blog.whatsapp.com/rss)、[Meta AI](https://ai.meta.com/blog/rss/) 的候选 RSS 请求返回网页。[Perplexity](https://www.perplexity.ai/hub/blog)、[ElevenLabs](https://elevenlabs.io/blog/rss.xml) 本次匿名请求返回 403。上述情况按本次网络环境记录。
