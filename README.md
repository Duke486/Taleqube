<div align="center">

# Taleqube

<img src="Design/Brand/Taleqube-mark.svg" alt="Taleqube 标识" width="96">

### 把热爱，收藏成宇宙。

电影、剧集、动漫、漫画与轻小说，一处探索，一份记录。

[下载 IPA](https://github.com/Duke486/Taleqube/releases/latest) · [使用指南](https://github.com/Duke486/Taleqube/wiki) · [隐私说明](PRIVACY.md) · [交流与反馈](https://github.com/Duke486/Taleqube/issues)

</div>

![Taleqube：iPad 与 iPhone](Design/Marketing/01-hero.png)

喜欢的作品散落在不同平台，译名各不相同，分季方式也不一样。想认真记下看过什么，又不想反复维护几份片单。

Taleqube 为喜欢电影、追番追剧、阅读漫画与轻小说的你，把探索、收藏、评分和进度放进同一个原生应用。尤其适合同时使用多个记录平台，以及希望与 Infuse 媒体库衔接的用户。

## 探索、记录与连接

<table>
<tr>
<td width="50%" valign="top">
<img src="Design/Marketing/02-explore.png" alt="随意深入探索" width="100%">
<h3>随意一点，深入一点</h3>
<p>从首页推荐出发，按年份、题材、地区与评分发现新作品。打开喜欢的作品，继续浏览角色、创作者、相关作品、季集资料与剧照；让下一次发现自然接上这一次好奇。资料库网格支持双指缩放，找到适合自己的浏览密度。</p>
</td>
<td width="50%" valign="top">
<img src="Design/Marketing/03-ai-translation.png" alt="AI 翻译" width="100%">
<h3>好故事，不止一种语言</h3>
<p>AI 翻译简介，查找中文译名与别名，让外语资料也能轻松阅读。原文与译文随时切换，喜欢的名字可以亲手修改；保存的译文留在本机，下次打开继续读。</p>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="Design/Marketing/04-ai-matching.png" alt="全平台 AI 关联" width="100%">
<h3>不同平台，同一份热爱</h3>
<p>连接 <strong>TMDB、Trakt、AniList、Bangumi 与 MyAnimeList</strong>。让 AI 帮你查找同一部作品，进一步处理平台之间的拆季、跨季和集数差异。匹配会按需要读取详情、查找资料并多轮补证，也保留手动确认与修正入口。</p>
<p>影视以 TMDB 为统一坐标，书籍以 AniList 为主条目。各平台的资料、评分和链接汇聚到详情页，少一次来回搜索，多一点沉浸探索。</p>
</td>
<td width="50%" valign="top">
<img src="Design/Marketing/05-progress.png" alt="评分与进度同步" width="100%">
<h3>评分与进度，一起同行</h3>
<p>记录整部作品与季级评分，管理观看、重温与阅读进度。保存后，按已启用的关联同步到对应平台。不同平台的分季和内容范围通过映射衔接，评分与进度分别处理，失败任务可在同步记录中查看和重试。</p>
<p>通过 S3 加密云同步，在设备间延续资料库、关联与个人记录；也可以导出带密码的完整 <code>.taleqube</code> 备份。</p>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="Design/Marketing/06-trakt.png" alt="Trakt 进度获取" width="100%">
<h3>看到哪里，接着就好</h3>
<p>接入 Trakt，获取观看历史与进度，在首页回到最近观看的作品。独立的 Trakt 与 AniList 片单入口，让平台收藏和本机资料库都触手可及。</p>
</td>
<td width="50%" valign="top">
<img src="Design/Marketing/07-infuse.png" alt="衔接 Infuse 观影" width="100%">
<h3>衔接 Infuse 观影</h3>
<p>在 Taleqube 探索与记录，并可跳转至用户设备已安装的 Infuse 对应电影、季或剧集详情页接续观影。入口贯穿作品与季集浏览，不提供影片文件，亦不修改本机观看状态。需用户自行安装 Infuse 并完成有效 TMDB 匹配。</p>
</td>
</tr>
</table>

## 一镜到底，色随故事

<table>
<tr>
<td width="50%">
<img src="Design/Marketing/08-color-glass.png" alt="智能取色与液态玻璃" width="100%">
</td>
<td width="50%" valign="middle">
<p>从横图到背景、卡片与文字，智能取色让整页延续作品的气质。柔和的色阶、自然的深浅外观与原生缩放转场，让浏览保持连贯。</p>
<p>为液态玻璃设计。系统材质、悬浮导航与层次清晰的详情面板，带来属于 Apple 设备的轻盈手感。</p>
</td>
</tr>
</table>

## 为你的设备设计

**专为 13 英寸 iPad、iPhone Air 设计并验证。iPad 建议横屏使用。** 其他设备遇到的问题，欢迎在 [Issues](https://github.com/Duke486/Taleqube/issues) 交流反馈。

**Mac 现阶段有限支持，未来将逐步完善至完整支持。**

当前系统要求为 iOS / iPadOS 27 或更高版本。推荐使用 Xcode 27+ 从本仓库源代码自行编译安装；GitHub Release 亦提供无签名 IPA（不含开发者证书、设备列表与内置密钥），安装前需使用您信任的个人签名工具与 Apple 账号签名，**请勿使用来源不明的第三方在线重签或共享企业签服务**。平台账号与 AI 服务均在应用内自行接入。[从这里开始配置](https://github.com/Duke486/Taleqube/wiki/Getting-Started)。

## 技术细节与开放源代码

原生 SwiftUI；SQLite 本地持久化；Keychain 凭据存储；S3 兼容云同步与 AES-GCM 加密资料库。平台 API 由设备直接访问，AI 请求发送到用户配置的服务。

使用 Xcode 27+ 打开 `Taleqube.xcodeproj`，设置自己的签名团队与 Bundle Identifier。[开发与验证](Docs/开发与验证.md) · [架构文档](Docs/README.md) · [功能详解](Docs/功能详解.md) · [欢迎 PR](CONTRIBUTING.md)

源代码采用 [Apache License 2.0](LICENSE)。修改与再分发须保留版权、许可及适用的 [NOTICE](NOTICE) 声明，并标明修改。Taleqube 名称与标识不授予商标使用权；第三方平台标识及数据归各自权利人所有，详见 [第三方说明](THIRD_PARTY_NOTICES.md) 与 [隐私说明](PRIVACY.md)。

> **第三方归属与非背书声明**：This product uses the TMDB API but is not endorsed or certified by TMDB. Taleqube uses Trakt but is not endorsed or certified by Trakt. Taleqube 为独立开源项目，与 TMDB、Trakt、AniList、Bangumi、MyAnimeList、Infuse（Firecore）、DeepSeek、七牛云及 Apple 均无官方隶属、合作或背书关系。
