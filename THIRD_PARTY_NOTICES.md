# 第三方资料、商标与免责声明

Taleqube 源代码采用 [Apache License 2.0](LICENSE)。

下列第三方名称、商标、标识以及作品元数据均归各自权利人所有，**不在本项目的 Apache-2.0 源代码许可范围内**，亦不代表任何第三方对 Taleqube 的官方关联、合作、赞助或背书：

## 数据源与外部服务归属

- **TMDB**：This product uses the TMDB API but is not endorsed or certified by TMDB. [TMDB](https://www.themoviedb.org/)
- **Trakt**：Taleqube uses Trakt but is not endorsed or certified by Trakt. [Trakt](https://trakt.tv/)
- **AniList**：由用户自行接入的非官方客户端支持，与 AniList 无官方关联。如用于商业用途，请自行遵守 AniList API 条款。[AniList](https://anilist.co/)
- **Bangumi**：由用户自行接入的非官方客户端支持，与 Bangumi 无官方关联。[Bangumi](https://bgm.tv/)
- **MyAnimeList**：由用户自行接入的非官方客户端支持，与 MyAnimeList 无官方关联。[MyAnimeList](https://myanimelist.net/)
- **Infuse**：Infuse® 与 Firecore® 为 Firecore, LLC 的注册商标。Taleqube 仅通过公开 URL Scheme 跳转至用户设备已安装的 Infuse 详情页，不提供媒体文件，与 Firecore, LLC 无官方合作或背书关系。[Firecore](https://firecore.com/infuse)
- **DeepSeek 及自定义 AI 服务**：AI 翻译与匹配功能由用户自行提供 API Key 并由设备直连调用，与 DeepSeek 或其他模型服务商无官方关联。
- **七牛云（Qiniu）及其他 S3 兼容存储**：文档中作为 S3 兼容对象存储示例提及，与七牛云或其他云存储厂商无官方关联。
- **Apple**：Apple、iPad、iPhone、Mac、iOS、iPadOS、Xcode 及 SwiftUI 为 Apple Inc. 在美国及其他国家或地区的注册商标。Taleqube 与 Apple Inc. 无官方关联或背书关系。

## 仓库内受限资产范围说明

- 路径 `Taleqube/Resources/Assets.xcassets/Platform-*.imageset/` 下的第三方平台标识文件归各自权利人所有，不随本项目源代码以 Apache-2.0 授予再许可或商业使用权；如您基于本项目源代码进行二次分发或商业化，请自行核验并遵守各平台最新的品牌与商标指南。
- 路径 `Design/Brand/` 及 `Taleqube/Resources/AppIcon.icon`、`Taleqube/Resources/Assets.xcassets/BrandMark.imageset/` 中的 Taleqube 名称与图形标识保留商标权，依据 Apache-2.0 第 6 条不授予商标使用权。

## 算法参考

- 动态取色的本地实现参考 Material Color Utilities 的种子色评分与色调角色划分思路，采用 OKLCH 独立实现，未引入该库源码或依赖。[Material Color Utilities](https://github.com/material-foundation/material-color-utilities)

## 宣传图说明

- 仓库宣传视觉仅用于演示应用界面与交互特性，展示的作品名称、简介与视觉画面为演示素材，不构成对任何第三方作品的权利主张；产品实际功能以当前版本应用界面与文档为准。
