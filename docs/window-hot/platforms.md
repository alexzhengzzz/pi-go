# 手机窗口平台信源实测

2026-12-19 使用匿名 HTTP GET 逐一请求下列入口，解析 JSON 或 XML，核对标题、链接和日期。表内日期链接指向本次响应中日期最新的记录，保留来源时区。提交用提交者时间，已合并请求用合并时间，论坛用原帖发表时间，Atom 优先取发表时间。条目数为单页字段样本量，不代表每天更新量或相关文章数。本页涵盖候选与淘汰记录，实际启用范围以交付的信源配置为准。

**最有用的组合**是平台接口变更、开发指南与开发者问题。比如 OpenHarmony 的[帐篷姿态定义](https://gitcode.com/openharmony/interface_sdk-js/commits/detail/b0f62c18b4f79e6fcd743cbd227106d8110e890c)可提示接口变动，Android 的[正式版与预览版差异](https://developer.android.com/jetpack/androidx/releases/window)可确认发布时间，Apple 社区的[横竖屏锁定反馈](https://developer.apple.com/forums/thread/856024)可提供复现线索。社区报告需要复现，代码提交也不能单独证明量产手机已上线。

## OpenHarmony

|实测入口|条目数|最新日期及原文|使用建议|
|---|---:|---|---|
|[窗口开发指南](https://api.gitcode.com/api/v5/repos/openharmony/docs/commits?path=zh-cn/application-dev/windowmanager)|30|[2026-12-17](https://gitcode.com/openharmony/docs/commits/detail/bd18f6d965718cf8c3cd2164d4f5190785fad247)|优先，模态窗口与场景指导|
|[Window 接口](https://api.gitcode.com/api/v5/repos/openharmony/interface_sdk-js/commits?path=api/@ohos.window.d.ts)|30|[2026-12-09](https://gitcode.com/openharmony/interface_sdk-js/commits/detail/b0f62c18b4f79e6fcd743cbd227106d8110e890c)|优先，窗口状态与快照|
|[画中画接口](https://api.gitcode.com/api/v5/repos/openharmony/interface_sdk-js/commits?path=api/@ohos.PiPWindow.d.ts)|30|[2026-11-28](https://gitcode.com/openharmony/interface_sdk-js/commits/detail/86601566b7f584e1e2b51536e7201e337da69c3a)|优先，关注吸附、悬浮球和画中画|
|[Display 接口](https://api.gitcode.com/api/v5/repos/openharmony/interface_sdk-js/commits?path=api/@ohos.display.d.ts)|30|[2026-09-18](https://gitcode.com/openharmony/interface_sdk-js/commits/detail/221a20a8af6b56c99f4bb0b0ec275c54cc1fc62c)|低频，屏幕与显示相关声明|
|[窗口管理全仓](https://api.gitcode.com/api/v5/repos/openharmony/window_window_manager/commits)|30|[2026-12-19](https://gitcode.com/openharmony/window_window_manager/commits/detail/b19250440b58c4b04b9b8766a39a0f99e1468302)|汇总，合并提交多，可改用下列目录|
|[window_scene](https://api.gitcode.com/api/v5/repos/openharmony/window_window_manager/commits?path=window_scene)|30|[2026-12-18](https://gitcode.com/openharmony/window_window_manager/commits/detail/79f120ad6eb4979d7f4edad0b04c7a641ee94403)|场景会话与窗口管理|
|[wm](https://api.gitcode.com/api/v5/repos/openharmony/window_window_manager/commits?path=wm)|30|[2026-12-15](https://gitcode.com/openharmony/window_window_manager/commits/detail/e8bd76f42e59ac2fcf14baa1a97d161ba701dcf8)|客户端窗口操作|
|[dm](https://api.gitcode.com/api/v5/repos/openharmony/window_window_manager/commits?path=dm)|30|[2026-12-15](https://gitcode.com/openharmony/window_window_manager/commits/detail/26a08f549c80c4006a0138eadbe389a577714ba4)|显示与屏幕管理|
|[已合并请求](https://api.gitcode.com/api/v5/repos/openharmony/window_window_manager/pulls?state=merged)|20|[2026-12-19](https://gitcode.com/openharmony/window_window_manager/merge_requests/20911)|便于定位变更动机，正文可能只有模板|
|[开放请求](https://api.gitcode.com/api/v5/repos/openharmony/window_window_manager/pulls?state=open)|20|[2026-12-19](https://gitcode.com/openharmony/window_window_manager/merge_requests/20939)|讨论中方案，不能作为已实现功能|
|[问题单](https://api.gitcode.com/api/v5/repos/openharmony/window_window_manager/issues?state=all)|100|[2026-12-19](https://gitcode.com/openharmony/window_window_manager/issues/17009)|含内部例行维护和测试任务，仅作线索|
|[ArkUI 浮层](https://api.gitcode.com/api/v5/repos/openharmony/arkui_ace_engine/commits?path=frameworks/core/components_ng/pattern/overlay)|30|[2026-12-08](https://gitcode.com/openharmony/arkui_ace_engine/commits/detail/b24f49d0573211c3fe653e8ae8f808c3d8f2f3da)|弹窗和半模态面板|
|[渲染服务](https://api.gitcode.com/api/v5/repos/openharmony/graphic_graphic_2d/commits?path=rosen/modules/render_service)|30|[2026-12-18](https://gitcode.com/openharmony/graphic_graphic_2d/commits/detail/f6305ff61fc0142cc6a201c8efa95221fc4a5299)|合成、动效和性能，剔除测试与构建|
|[多模输入](https://api.gitcode.com/api/v5/repos/openharmony/multimodalinput_input/commits)|30|[2026-12-19](https://gitcode.com/openharmony/multimodalinput_input/commits/detail/8652ebb125ea36ba33aaac8a04e2375b1c935a9f)|可选，关注焦点和触摸路由|
|[应用运行时](https://api.gitcode.com/api/v5/repos/openharmony/ability_ability_runtime/commits)|30|[2026-12-19](https://gitcode.com/openharmony/ability_ability_runtime/commits/detail/00d810edfb522cc1414d526d1255ff13c2bb660c)|可选，关注拉起与生命周期|
|[ArkUI 全仓](https://api.gitcode.com/api/v5/repos/openharmony/arkui_ace_engine/commits)|30|[2026-12-19](https://gitcode.com/openharmony/arkui_ace_engine/commits/detail/f3b2703c61328d40a31ccd3d694fb85d984d3525)|过宽，优先浮层路径|
|[图形全仓](https://api.gitcode.com/api/v5/repos/openharmony/graphic_graphic_2d/commits)|30|[2026-12-19](https://gitcode.com/openharmony/graphic_graphic_2d/commits/detail/67635ae315a3bb8bc64ecab98a82301ac1bf6bfb)|过宽，优先渲染服务路径|
|[GitHub 镜像](https://api.github.com/repos/openharmony/window_window_manager/commits)|30|[2026-10-08](https://github.com/openharmony/window_window_manager/commit/8b0d8fe1b973d865904c942c286b3d2a3b9b08e7)|同仓最新提交落后于 GitCode|
|[Gitee 镜像](https://gitee.com/api/v5/repos/openharmony/window_window_manager/commits)|20|[2025-09-13](https://gitee.com/openharmony/window_window_manager/commit/b5df00fb15aa99734c2ec8f73cfd0219389314c6)|同仓更新滞后|

## Android 和社区发行版

|实测入口|条目数|最新日期及原文|使用建议|
|---|---:|---|---|
|[AndroidX 发布](https://developer.android.com/feeds/androidx-release-notes.xml)|60|[2026-12-18](https://developer.android.com/jetpack/androidx/versions/all-channel#december_18_2026)|Atom 按日期聚合，筛选正文中的 androidx.window，注意保留链接片段|
|[Android 开发者博客](https://developer.android.com/blog/atom.xml)|20|[2026-12-17](https://developer.android.com/blog/posts/time-based-garbage-collection-triggering)|关注窗口、桌面模式、方向限制与自适应|
|[大屏旧专题](https://android-developers.googleblog.com/feeds/posts/default/-/Large%20Screens)|25|[2026-02-13](https://android-developers.googleblog.com/2026/02/prepare-your-app-for-resizability-and.html)|低频历史参考|
|[Android 产品博客](https://blog.google/products/android/rss/)|20|[2026-12-01](https://blog.google/products-and-platforms/platforms/android/android-drop-december-2026/)|产品功能与设备变化|
|[Window 接口签名](https://api.github.com/repos/androidx/androidx/commits?path=window/window/api)|30|[2026-12-17](https://github.com/androidx/androidx/commit/291cfe0237cb6b4b611a1b72a1116c29f06a5851)|关注公开 API，过滤格式调整|
|[Window 实现](https://api.github.com/repos/androidx/androidx/commits?path=window/window/src/main/java/androidx/window)|30|[2026-12-16](https://github.com/androidx/androidx/commit/6ef2cfc725a8a682698a1ad037b24f87ebdc7696)|多屏、区域和嵌入，比全模块更窄|
|[Activity 嵌入](https://api.github.com/repos/androidx/androidx/commits?path=window/window/src/main/java/androidx/window/embedding)|30|[2026-12-16](https://github.com/androidx/androidx/commit/6ef2cfc725a8a682698a1ad037b24f87ebdc7696)|与 Window 实现有交集|
|[WindowArea](https://api.github.com/repos/androidx/androidx/commits?path=window/window/src/main/java/androidx/window/area)|30|[2026-12-07](https://github.com/androidx/androidx/commit/4c7f77d3426e425030b716e2a41eea72d92ac657)|折叠设备与显示区域|
|[自适应布局](https://api.github.com/repos/androidx/androidx/commits?path=compose/material3/adaptive/adaptive-layout)|30|[2026-12-18](https://github.com/androidx/androidx/commit/9d056d1714f840e881244c7d315957ea4614a016)|多栏与窗格|
|[Compose 窗口](https://api.github.com/repos/androidx/androidx/commits?path=compose/ui/ui/src/androidMain/kotlin/androidx/compose/ui/window)|30|[2026-12-16](https://github.com/androidx/androidx/commit/1de00675497f062ee7e6de93c7638f4fe22f1a9e)|Popup 和对话框|
|[自适应示例](https://api.github.com/repos/android/adaptive-apps-samples/commits)|30|[2026-11-17](https://github.com/android/adaptive-apps-samples/commit/fd63bdc8ea013a526d8f651c1c52ba1b428bf257)|关注示例变更，排除依赖升级|
|[LineageOS 窗口](https://api.github.com/repos/LineageOS/android_frameworks_base/commits?path=services/core/java/com/android/server/wm)|30|[2026-12-09](https://github.com/LineageOS/android_frameworks_base/commit/2b6dce09677a79238196ffb0dbb7d1ccd8243abe)|活动切换与多显示器，属于下游|
|[LineageOS 外壳](https://api.github.com/repos/LineageOS/android_frameworks_base/commits?path=libs/WindowManager/Shell)|30|[2026-09-10](https://github.com/LineageOS/android_frameworks_base/commit/11753ae63287403fc7a68e7511974269f71a4523)|低频，属于下游|
|[GrapheneOS 窗口](https://api.github.com/repos/GrapheneOS/platform_frameworks_base/commits?path=services/core/java/com/android/server/wm)|30|[2026-12-02](https://github.com/GrapheneOS/platform_frameworks_base/commit/9d24cb64cdb0cd3bcbe9aa503d9f0c83fec28bc2)|窗口行为变化，属于下游|
|[GrapheneOS 外壳](https://api.github.com/repos/GrapheneOS/platform_frameworks_base/commits?path=libs/WindowManager/Shell)|30|[2026-12-09](https://github.com/GrapheneOS/platform_frameworks_base/commit/159d6576ac77f1faabbcc72afe63e9d0de1b019a)|单手模式、小窗标题等，属于下游|
|[AOSP 镜像窗口](https://api.github.com/repos/aosp-mirror/platform_frameworks_base/commits?path=services/core/java/com/android/server/wm)|30|[2025-03-24](https://github.com/aosp-mirror/platform_frameworks_base/commit/fa9de5f5fe92b4fb93107ccf2513b989553dc2d7)|默认分支陈旧|
|[AOSP 镜像外壳](https://api.github.com/repos/aosp-mirror/platform_frameworks_base/commits?path=libs/WindowManager/Shell)|30|[2025-03-06](https://github.com/aosp-mirror/platform_frameworks_base/commit/89c9d2e12b1ca6fca37257311d879950bc1c31f1)|默认分支陈旧|

## Apple 平台与开发者论坛

|实测入口|条目数|最新日期及原文|使用建议|
|---|---:|---|---|
|[Apple 开发者新闻](https://developer.apple.com/news/rss/news.rss)|149|[2026-12-18](https://developer.apple.com/news/?id=35iax50x)|官方消息，需要过滤|
|[Apple 开发者版本](https://developer.apple.com/news/releases/rss/releases.rss)|298|[2026-12-15](https://developer.apple.com/news/releases/release-20261215f/)|发布时间线索，条目常只有版本信息|
|[WebKit](https://webkit.org/feed/)|10|[2026-12-18](https://webkit.org/blog/18691/introducing-img-controls-for-spatial-photos-and-panoramas/)|视口与网页显示，关注移动端|
|[UIKit 论坛](https://developer.apple.com/forums/tags/rssFeed/uikit)|20|[2026-12-14](https://developer.apple.com/forums/thread/864176)|旋转、生命周期|
|[iPadOS 论坛](https://developer.apple.com/forums/tags/rssFeed/ipados)|20|[2026-12-15](https://developer.apple.com/forums/thread/864417)|大屏窗口和分屏|
|[SwiftUI 论坛](https://developer.apple.com/forums/tags/rssFeed/swiftui)|20|[2026-12-13](https://developer.apple.com/forums/thread/864049)|WindowGroup 和场景恢复|
|[iOS 论坛](https://developer.apple.com/forums/tags/rssFeed/ios)|20|[2026-12-18](https://developer.apple.com/forums/thread/865382)|高噪声，与 UIKit 和 iPadOS 存在重复|
|[visionOS 论坛](https://developer.apple.com/forums/tags/rssFeed/visionos)|20|[2026-12-18](https://developer.apple.com/forums/thread/865403)|跨端参考，空间窗口|
|[AppKit 论坛](https://developer.apple.com/forums/tags/rssFeed/appkit)|18|[2026-12-18](https://developer.apple.com/forums/thread/865351)|桌面窗口管理参考|

## 采集时容易踩的坑

- [Android Gitiles 窗口历史](https://android.googlesource.com/platform/frameworks/base/+log/refs/heads/main/services/core/java/com/android/server/wm/?format=JSON&n=2)本次匿名访问返回 HTTP 401 并要求登录。AOSP 镜像和社区发行版都不应标成实时上游。
- [Apple 论坛标签页](https://developer.apple.com/forums/tags/uikit)提供 RSS 链接。猜测的 [UIKit.rss](https://developer.apple.com/forums/tags/uikit.rss) 和 [UIWindow 标签](https://developer.apple.com/forums/tags/rssFeed/uiwindow)返回 HTTP 200 的 HTML 错误页。检查 XML 格式与记录数，并按发表时间取最大值。
- [Android 旧博客入口](https://android-developers.googleblog.com/feeds/posts/default)与新 Atom 本轮内容相同，保留一个。AndroidX 发布订阅的 60 个链接只有井号后面的部分不同。应在 RSS 配置内加 `"preserveUrlFragment": true`，以免不同版本被归并为同一条。已核对 [RSS 参数定义](https://github.com/KKKKhazix/AIHOT/blob/785c432b8247c26343935207f849ceffbf257a88/packages/backend/src/sources/config-keys.ts#L13)和[采集器标识逻辑](https://github.com/KKKKhazix/AIHOT/blob/785c432b8247c26343935207f849ceffbf257a88/packages/backend/src/sources/collect.ts#L89)。
- 参考 [AIHOT JSON 字段映射](https://github.com/KKKKhazix/AIHOT/blob/785c432b8247c26343935207f849ceffbf257a88/docs/sources.md)。提交数据取 `commit.message`、`html_url`、`commit.committer.date`、`sha`，同仓不同路径用 SHA 去重。比较两次轮询时首尾是否有交集，高频仓库需缩窄范围或另行分页。
