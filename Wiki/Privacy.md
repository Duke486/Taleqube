# 隐私与第三方声明

Taleqube 是纯本地优先的开源客户端，不运营开发者后端服务器，不集成第三方统计、广告或追踪 SDK。

- **本机存储**：资料库、译文缓存与偏好仅保存在设备本地；账号令牌、API Key 与 S3 密钥保存在系统钥匙串中，本地数据库目录已排除整机备份。
- **设备直连**：配置第三方平台（TMDB、Trakt、AniList、Bangumi、MyAnimeList）、S3 对象存储或 AI 服务后，设备直接与相应服务通信，不经开发者中转。
- **云同步与备份安全**：建议启用端到端加密云资料库（未启用加密时不上传账号凭据）；导出 `.taleqube` 备份时强烈建议设置密码。
- **完整隐私说明**：见仓库 [PRIVACY.md](https://github.com/Duke486/Taleqube/blob/main/PRIVACY.md)。
- **第三方归属与免责声明**：见仓库 [THIRD_PARTY_NOTICES.md](https://github.com/Duke486/Taleqube/blob/main/THIRD_PARTY_NOTICES.md)。

> This product uses the TMDB API but is not endorsed or certified by TMDB. Taleqube uses Trakt but is not endorsed or certified by Trakt. Taleqube 为独立开源项目，与 TMDB、Trakt、AniList、Bangumi、MyAnimeList、Infuse（Firecore）、DeepSeek、七牛云及 Apple 均无官方关联或背书关系。
