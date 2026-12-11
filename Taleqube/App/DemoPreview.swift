#if targetEnvironment(simulator) || DEBUG
import Foundation

/// Simulator / DEBUG-only offline showcase harness populated exclusively with
/// original fictional works and generated artwork for reproducible screenshots.
enum DemoPreview {
    private static let hostPrefix = "https://demo.taleqube.local/"

    static var page: String? {
        let raw = ProcessInfo.processInfo.environment["TALEQUBE_DEMO_PAGE"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (raw?.isEmpty == false) ? raw : nil
    }

    static var isActive: Bool { page != nil }

    static var assetsDirectory: URL {
        if let raw = ProcessInfo.processInfo.environment["TALEQUBE_DEMO_ASSETS"], !raw.isEmpty {
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("Taleqube-DemoAssets", isDirectory: true)
    }

    static func assetURL(_ file: String) -> String { hostPrefix + file }

    static func imageData(for address: String) -> Data? {
        guard address.hasPrefix(hostPrefix) else { return nil }
        let name = String(address.dropFirst(hostPrefix.count))
        guard !name.isEmpty, !name.contains("/") else { return nil }
        return try? Data(contentsOf: assetsDirectory.appendingPathComponent(name))
    }

    static var initialDestination: ShelfDestination {
        switch page {
        case "library-books", "library-screen": return .library
        default: return .home
        }
    }

    static var wantsLibraryBooksTab: Bool { page == "library-books" }

    static var initialDetailSection: String {
        page == "tv-associations" ? "平台关联" : "详情"
    }

    static var autoOpenEpisodeNumber: Int? {
        page == "episode-detail" ? 3 : nil
    }

    static var openSettingsAbout: Bool { page == "settings-about" }

    static var initialSelectedWork: Work? {
        switch page {
        case "tv-detail", "tv-associations", "episode-detail": return starlightWork
        case "book-detail": return limeWork
        default: return nil
        }
    }

    // MARK: - Fictional Works

    static let starlightWork = Work(
        source: .tmdb,
        remoteID: "900101",
        kind: .tv,
        title: "星夜露台",
        original: "星夜のテラス",
        overview: "Late autumn on a quiet mountain observatory terrace, astronomy enthusiast Akari Mochizuki meets transfer student Kanade Harukawa over a weathered brass telescope. Together with their clubmates, they chase meteor showers above a sea of clouds and sketch hand-drawn star charts through the changing seasons.",
        image: assetURL("starlight-poster.jpg"),
        year: "2026",
        rating: 8.6,
        url: "https://www.themoviedb.org/tv/900101",
        tmdbID: 900101,
        backdrop: assetURL("starlight-hero.jpg")
    )

    static let starlightChineseOverview = "深秋的山顶木屋露台，热爱观星的高中生望月灯里与转学生晴川奏因一台老旧黄铜望远镜结缘。\n\n从云海之上的第一场流星雨，到雾岭天文台穹顶下热气腾腾的冬夜茶话，两人与社团伙伴在四季更迭中记录下一幅幅手绘星图，也慢慢学会了仰望远方与珍惜眼前。"

    static let chronoStation = Work(
        source: .tmdb,
        remoteID: "900102",
        kind: .movie,
        title: "云端终站",
        original: "Cloudbound Terminus",
        overview: "一列穿越高空云海的旧式蒸汽特快，载着寻找失落钟楼之城的少年列车员驶向黄金落日。",
        image: assetURL("poster-chrono-station.jpg"),
        year: "2025",
        rating: 8.7,
        url: "https://www.themoviedb.org/movie/900102",
        tmdbID: 900102,
        backdrop: assetURL("poster-chrono-station.jpg")
    )

    static let autumnCourier = Work(
        source: .tmdb,
        remoteID: "900103",
        kind: .tv,
        title: "红叶邮差",
        original: "紅葉の郵便夫",
        overview: "在红叶纷飞的运河古镇，提着纸灯笼的年轻信使每晚递送跨越十年的未寄之信。",
        image: assetURL("poster-autumn-courier.jpg"),
        year: "2025",
        rating: 8.4,
        url: "https://www.themoviedb.org/tv/900103",
        tmdbID: 900103,
        backdrop: assetURL("starlight-still-1.jpg")
    )

    static let clockworkHarbor = Work(
        source: .tmdb,
        remoteID: "900104",
        kind: .tv,
        title: "发条港湾",
        original: "Clockwork Harbor",
        overview: "浓雾笼罩的灯塔海港迎来一艘失联已久的木制飞艇，港务调查员循着钟表齿轮揭开海城往事。",
        image: assetURL("poster-clockwork-harbor.jpg"),
        year: "2026",
        rating: 8.9,
        url: "https://www.themoviedb.org/tv/900104",
        tmdbID: 900104,
        backdrop: assetURL("starlight-still-3.jpg")
    )

    static let oceanArchive = Work(
        source: .tmdb,
        remoteID: "900105",
        kind: .movie,
        title: "深蓝档案馆",
        original: "Azure Archive",
        overview: "沉入深海的玻璃穹顶图书馆中，年轻馆员在发光水母群的注视下修复人类最后一部航海日志。",
        image: assetURL("poster-ocean-archive.jpg"),
        year: "2024",
        rating: 8.5,
        url: "https://www.themoviedb.org/movie/900105",
        tmdbID: 900105,
        backdrop: assetURL("poster-ocean-archive.jpg")
    )

    static let nebulaGarden = Work(
        source: .tmdb,
        remoteID: "900106",
        kind: .movie,
        title: "星云温室",
        original: "Nebula Conservatory",
        overview: "漂浮在近地轨道上的透明植物温室里，植物学家守护着开在星云倒影下的最后一片雨林。",
        image: assetURL("poster-nebula-garden.jpg"),
        year: "2026",
        rating: 8.8,
        url: "https://www.themoviedb.org/movie/900106",
        tmdbID: 900106,
        backdrop: assetURL("poster-nebula-garden.jpg")
    )

    static let limeWork = Work(
        source: .anilist,
        remoteID: "910201",
        kind: .manga,
        title: "青柠信箱",
        original: "青レモンのポスト",
        overview: "面向蔚蓝海湾的石阶小镇上，搬来不久的小女孩芽衣每天清晨都会跑到青柠树旁的薄荷绿老邮筒前，替邻居们收发装满四季心事的信件。",
        image: assetURL("lime-poster.jpg"),
        year: "2024",
        rating: 9.1,
        url: "https://anilist.co/manga/910201",
        format: "MANGA",
        bookSeries: true,
        volumeCount: 6,
        chapterCount: 42
    )

    static let paperKite = Work(
        source: .anilist,
        remoteID: "910202",
        kind: .manga,
        title: "纸鸢物语",
        original: "紙鳶の物語",
        overview: "夏日麦田与山丘之间，两兄妹用外公留下的竹骨与和纸制作风筝，记下每个随风而起的小镇约定。",
        image: assetURL("poster-paper-kite.jpg"),
        year: "2023",
        rating: 8.8,
        url: "https://anilist.co/manga/910202",
        format: "MANGA",
        bookSeries: true,
        volumeCount: 8,
        chapterCount: 54
    )

    static let winterBakery = Work(
        source: .anilist,
        remoteID: "910203",
        kind: .manga,
        title: "雪夜面包房",
        original: "雪夜のパン屋",
        overview: "只在降雪夜晚亮灯的街角木屋面包房，为晚归旅人烤出一炉炉带着肉桂与黄油香气的故事。",
        image: assetURL("poster-winter-bakery.jpg"),
        year: "2025",
        rating: 8.7,
        url: "https://anilist.co/manga/910203",
        format: "NOVEL",
        bookSeries: true,
        volumeCount: 4,
        chapterCount: 28
    )

    static let solsticeCat = Work(
        source: .anilist,
        remoteID: "910204",
        kind: .manga,
        title: "冬至猫巷",
        original: "冬至の猫路地",
        overview: "坡道尽头的暖灯石板巷里，三只常驻屋檐的猫咪见证着老街居民们一年四季的温柔小事。",
        image: assetURL("poster-solstice-cat.jpg"),
        year: "2024",
        rating: 8.9,
        url: "https://anilist.co/manga/910204",
        format: "MANGA",
        bookSeries: true,
        volumeCount: 5,
        chapterCount: 36
    )

    static let mistyRailwayBook = Work(
        source: .anilist,
        remoteID: "910205",
        kind: .manga,
        title: "晨雾铁道画记",
        original: "朝霧鉄道スケッチ",
        overview: "沿着山间支线慢行的手绘旅行随笔，记录七座被晨雾与杉林环抱的无人小站。",
        image: assetURL("starlight-still-3.jpg"),
        year: "2025",
        rating: 8.5,
        url: "https://anilist.co/manga/910205",
        format: "NOVEL",
        bookSeries: true,
        volumeCount: 3,
        chapterCount: 18
    )

    static let flowerShopBook = Work(
        source: .anilist,
        remoteID: "910206",
        kind: .manga,
        title: "海风花店手札",
        original: "潮風花店の手帳",
        overview: "海港斜坡上的小小花店，每束雏菊与柑橘叶背后都藏着一封不曾说出口的感谢信。",
        image: assetURL("lime-char-4.jpg"),
        year: "2024",
        rating: 8.6,
        url: "https://anilist.co/manga/910206",
        format: "MANGA",
        bookSeries: true,
        volumeCount: 4,
        chapterCount: 30
    )

    // MARK: - Store Factory

    @MainActor static func makeTrackingStore() -> TrackingStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Taleqube-Demo-\(page ?? "default")-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)

        let store = TrackingStore(directory: dir, api: CatalogAPI(credential: { _ in "" }))
        let now = Date()

        // Starlight Terrace with rich multi-season + 5-platform links
        let starlightTrakt = Work(source: .trakt, remoteID: "900101", kind: .tv, title: "星夜露台", original: "Starlight Terrace", overview: starlightChineseOverview, image: starlightWork.image, year: "2026", rating: 8.86, url: "https://trakt.tv/shows/starlight-terrace", tmdbID: 900101, backdrop: starlightWork.backdrop)
        let starlightAniList = Work(source: .anilist, remoteID: "910101", kind: .tv, title: "星夜露台", original: "星夜のテラス", overview: starlightChineseOverview, image: starlightWork.image, year: "2026", rating: 8.7, url: "https://anilist.co/anime/910101", format: "TV", episodeCount: 12)
        let starlightBangumi = Work(source: .bangumi, remoteID: "920101", kind: .tv, title: "星夜露台", original: "星夜のテラス", overview: starlightChineseOverview, image: starlightWork.image, year: "2026", rating: 8.5, url: "https://bgm.tv/subject/920101", episodeCount: 12)
        let starlightMAL = Work(source: .mal, remoteID: "930101", kind: .tv, title: "Starlight Terrace", original: "星夜のテラス", overview: starlightChineseOverview, image: starlightWork.image, year: "2026", rating: 8.64, url: "https://myanimelist.net/anime/930101", format: "tv", episodeCount: 12)

        var s1 = ViewingUnit(id: "season:1", title: "第 1 季", season: 1, firstEpisode: 1, lastEpisode: 12, scopeConfirmed: true, progress: 12, score: 9.0, status: "已完成", trackingMarked: true, trackingUpdatedAt: now.addingTimeInterval(-86400 * 5))
        s1.watched = Set(1...12)
        var s2 = ViewingUnit(id: "season:2", title: "第 2 季", season: 2, firstEpisode: 1, lastEpisode: 12, scopeConfirmed: true, progress: 8, score: nil, status: "进行中", trackingMarked: true, trackingUpdatedAt: now.addingTimeInterval(-3600))
        s2.watched = Set(1...8)
        let s3 = ViewingUnit(id: "season:3", title: "第 3 季", season: 3, firstEpisode: 1, lastEpisode: 12, scopeConfirmed: true, progress: 0, score: nil, status: "计划中", trackingMarked: false)
        let s0 = ViewingUnit(id: "season:0", title: "特别篇", season: 0, firstEpisode: 1, lastEpisode: 4, scopeConfirmed: true, progress: 0, score: nil, status: "计划中", trackingMarked: false)

        var starlightRecord = TrackingRecord(
            work: starlightWork,
            score: 8.8,
            locallySubmitted: true,
            progressSubmitted: true,
            progress: 8,
            addedAt: now.addingTimeInterval(-86400 * 14),
            modifiedAt: now.addingTimeInterval(-1800),
            viewingUnits: [s1, s2, s3, s0],
            platformLinks: [
                PlatformAssociation(target: starlightWork, scope: .whole),
                PlatformAssociation(target: starlightTrakt, scope: .whole),
                PlatformAssociation(target: starlightAniList, scope: .season, season: 1),
                PlatformAssociation(target: starlightBangumi, scope: .season, season: 1),
                PlatformAssociation(target: starlightMAL, scope: .season, season: 1)
            ],
            season: 2,
            status: "进行中",
            links: [
                "tmdb": starlightWork,
                "trakt": starlightTrakt,
                "anilist": starlightAniList,
                "bangumi": starlightBangumi,
                "mal": starlightMAL
            ]
        )
        starlightRecord.watchedCount = 20

        let chronoRecord = TrackingRecord(work: chronoStation, score: 8.7, locallySubmitted: true, progress: 1, addedAt: now.addingTimeInterval(-86400 * 10), modifiedAt: now.addingTimeInterval(-86400 * 2), status: "已完成", links: ["tmdb": chronoStation])
        let courierRecord = TrackingRecord(work: autumnCourier, score: 8.4, locallySubmitted: true, progress: 6, addedAt: now.addingTimeInterval(-86400 * 8), modifiedAt: now.addingTimeInterval(-86400), viewingUnits: [ViewingUnit(id: "season:1", title: "第 1 季", season: 1, firstEpisode: 1, lastEpisode: 12, scopeConfirmed: true, progress: 6, status: "进行中", trackingMarked: true, trackingUpdatedAt: now)], season: 1, status: "进行中", links: ["tmdb": autumnCourier])
        let harborRecord = TrackingRecord(work: clockworkHarbor, score: 9.0, locallySubmitted: true, progress: 10, addedAt: now.addingTimeInterval(-86400 * 6), modifiedAt: now.addingTimeInterval(-86400 * 3), viewingUnits: [ViewingUnit(id: "season:1", title: "第 1 季", season: 1, firstEpisode: 1, lastEpisode: 10, scopeConfirmed: true, progress: 10, status: "已完成", trackingMarked: true, trackingUpdatedAt: now)], season: 1, status: "已完成", links: ["tmdb": clockworkHarbor])
        let oceanRecord = TrackingRecord(work: oceanArchive, score: 8.5, locallySubmitted: true, progress: 1, addedAt: now.addingTimeInterval(-86400 * 4), modifiedAt: now.addingTimeInterval(-86400 * 4), status: "已完成", links: ["tmdb": oceanArchive])
        let nebulaRecord = TrackingRecord(work: nebulaGarden, score: nil, locallySubmitted: true, progress: 0, addedAt: now.addingTimeInterval(-86400 * 2), modifiedAt: now.addingTimeInterval(-86400 * 2), status: "计划中", links: ["tmdb": nebulaGarden])

        let limeMAL = Work(source: .mal, remoteID: "940201", kind: .manga, title: "Lime Postbox", original: "青レモンのポスト", image: limeWork.image, year: "2024", rating: 8.92, url: "https://myanimelist.net/manga/940201", format: "MANGA")
        let limeBangumi = Work(source: .bangumi, remoteID: "950201", kind: .manga, title: "青柠信箱", original: "青レモンのポスト", image: limeWork.image, year: "2024", rating: 8.9, url: "https://bgm.tv/subject/950201", format: "MANGA")
        let limeRecord = TrackingRecord(
            work: limeWork,
            score: 9.2,
            locallySubmitted: true,
            progress: 28,
            addedAt: now.addingTimeInterval(-86400 * 12),
            modifiedAt: now.addingTimeInterval(-7200),
            platformLinks: [
                PlatformAssociation(target: limeWork, scope: .whole),
                PlatformAssociation(target: limeMAL, scope: .whole),
                PlatformAssociation(target: limeBangumi, scope: .whole)
            ],
            volumes: 4,
            status: "进行中",
            links: ["anilist": limeWork, "mal": limeMAL, "bangumi": limeBangumi]
        )
        let kiteRecord = TrackingRecord(work: paperKite, score: 8.9, locallySubmitted: true, progress: 54, addedAt: now.addingTimeInterval(-86400 * 9), modifiedAt: now.addingTimeInterval(-86400 * 5), volumes: 8, status: "重温中", links: ["anilist": paperKite])
        let bakeryRecord = TrackingRecord(work: winterBakery, score: 8.7, locallySubmitted: true, progress: 28, addedAt: now.addingTimeInterval(-86400 * 7), modifiedAt: now.addingTimeInterval(-86400 * 4), volumes: 4, status: "已完成", links: ["anilist": winterBakery])
        let catRecord = TrackingRecord(work: solsticeCat, score: 8.9, locallySubmitted: true, progress: 19, addedAt: now.addingTimeInterval(-86400 * 5), modifiedAt: now.addingTimeInterval(-86400 * 2), volumes: 3, status: "进行中", links: ["anilist": solsticeCat])
        let railRecord = TrackingRecord(work: mistyRailwayBook, score: 8.5, locallySubmitted: true, progress: 9, addedAt: now.addingTimeInterval(-86400 * 3), modifiedAt: now.addingTimeInterval(-86400), volumes: 2, status: "进行中", links: ["anilist": mistyRailwayBook])
        let flowerRecord = TrackingRecord(work: flowerShopBook, score: 8.6, locallySubmitted: true, progress: 30, addedAt: now.addingTimeInterval(-86400 * 1), modifiedAt: now.addingTimeInterval(-3600), volumes: 4, status: "已完成", links: ["anilist": flowerShopBook])

        var backup = Backup()
        for rec in [starlightRecord, chronoRecord, courierRecord, harborRecord, oceanRecord, nebulaRecord,
                    limeRecord, kiteRecord, bakeryRecord, catRecord, railRecord, flowerRecord] {
            backup.records[rec.id] = rec
        }
        backup.localizations = LocalizationArchive(
            titles: [
                starlightWork.id: LocalizedText(original: starlightWork.title, text: "星夜露台", origin: "ai-search")
            ],
            overviews: [
                starlightWork.id: LocalizedText(original: starlightWork.overview, text: starlightChineseOverview, origin: "ai")
            ]
        )
        store.backup = backup
        store.recent = [
            (starlightWork, 8, 2, "第 2 季 · 第 8 集"),
            (chronoStation, 0, 0, "2025"),
            (autumnCourier, 6, 1, "第 1 季 · 第 6 集"),
            (clockworkHarbor, 10, 1, "第 1 季 · 第 10 集")
        ]
        store.homeRecommendations = [starlightWork, chronoStation, nebulaGarden, oceanArchive]
        store.recommendations = [
            "tmdb": [starlightWork, chronoStation, oceanArchive, nebulaGarden, clockworkHarbor],
            "anilist": [limeWork, paperKite, winterBakery, solsticeCat]
        ]

        return store
    }

    // MARK: - Detail Metadata Fixtures

    static func artwork(for work: Work) -> MediaArtwork? {
        guard isActive else { return nil }
        if work.id == starlightWork.id || work.remoteID == starlightWork.remoteID {
            return MediaArtwork(
                images: [
                    GalleryImage(url: assetURL("starlight-hero.jpg"), caption: "云海露台的黄铜望远镜"),
                    GalleryImage(url: assetURL("starlight-still-1.jpg"), caption: "湖畔黄昏与手绘星图"),
                    GalleryImage(url: assetURL("starlight-still-2.jpg"), caption: "木屋穹顶的冬夜砂锅"),
                    GalleryImage(url: assetURL("starlight-still-3.jpg"), caption: "晨雾中的山间铁路小站"),
                    GalleryImage(url: assetURL("starlight-still-4.jpg"), caption: "松林营地与夏夜萤火")
                ],
                seasons: [
                    MediaSeason(number: 1, title: "第 1 季", episodeCount: 12, overview: starlightChineseOverview),
                    MediaSeason(number: 2, title: "第 2 季", episodeCount: 12, overview: "新学年开启，天文社迎来更多热爱夜空的伙伴。大家带着便携赤道仪踏上环岛观星之旅，在海风与山雪之间写下第二本星图日志。"),
                    MediaSeason(number: 3, title: "第 3 季", episodeCount: 12, overview: "盛夏来临前，社团成员们共同修复废弃已久的山顶旧穹顶，准备迎接十年一遇的英仙座流星雨。"),
                    MediaSeason(number: 0, title: "特别篇", episodeCount: 4, overview: "收录四段发生在不同季节的观星番外短篇。")
                ]
            )
        }
        return MediaArtwork(images: [GalleryImage(url: work.backdrop ?? work.image, caption: work.title)], seasons: [])
    }

    static func episodes(for work: Work, season: Int) -> [MediaEpisode]? {
        guard isActive else { return nil }
        guard work.id == starlightWork.id || work.remoteID == starlightWork.remoteID else { return [] }
        return [
            MediaEpisode(number: 1, title: "云海露台的黄铜镜", image: assetURL("starlight-hero.jpg"), overview: "深秋傍晚，望月灯里在雾岭山顶露台架起旧望远镜，偶遇前来拍摄星轨的转学生晴川奏。云海散尽时，第一缕极光划破夜空。", season: season),
            MediaEpisode(number: 2, title: "湖畔星图与热红茶", image: assetURL("starlight-still-1.jpg"), overview: "两人在黄昏湖畔整理手绘观星笔记，伴着两杯热气腾腾的红茶，规划起今年秋天的第一次山顶过夜观测。", season: season),
            MediaEpisode(number: 3, title: "穹顶下的冬夜砂锅", image: assetURL("starlight-still-2.jpg"), overview: "初雪降临山顶的夜晚，灯里与奏在木质天文观测穹顶内煮起热气腾腾的冬日砂锅，伴着温暖台灯与星图等待双子座流星雨升起。", season: season),
            MediaEpisode(number: 4, title: "晨雾中的山间小站", image: assetURL("starlight-still-3.jpg"), overview: "彻夜观星结束后的清晨，两人搭乘首班墨绿色山间列车穿过杉林与晨雾，在车窗透进的桃色晨光里约定下一次出发。", season: season),
            MediaEpisode(number: 5, title: "松林营地与夏夜萤火", image: assetURL("starlight-still-4.jpg"), overview: "社团合宿的第一个夜晚，大家在松林草地搭起暖灯帐篷，围坐炉火旁分享手绘星座卡片。", season: season)
        ]
    }

    static func bookDetails(for work: Work) -> BookDetails? {
        guard isActive else { return nil }
        guard work.id == limeWork.id || work.remoteID == limeWork.remoteID else { return nil }
        let c1 = BookDetails.Person(id: 101, name: .init(full: "Mei Aoba", native: "青叶芽衣"), image: .init(large: assetURL("lime-char-1.jpg")), description: "搬到海滨小镇的元气少女，喜欢收集世界各地的明信片。")
        let c2 = BookDetails.Person(id: 102, name: .init(full: "Sumi Morita", native: "森田澄"), image: .init(large: assetURL("lime-char-2.jpg")), description: "坡道书店的年轻店主，擅长修补泛黄的旧书。")
        let c3 = BookDetails.Person(id: 103, name: .init(full: "Captain Shiomi", native: "潮见老邮差"), image: .init(large: assetURL("lime-char-3.jpg")), description: "送信四十年的老邮差，肩头总是蹲着一只温顺的橘猫。")
        let c4 = BookDetails.Person(id: 104, name: .init(full: "Akane Shiraishi", native: "白石茜"), image: .init(large: assetURL("lime-char-4.jpg")), description: "海风花店的姐姐，常替顾客在信封里夹入干花。")

        let s1 = BookDetails.Person(id: 201, name: .init(full: "Haru Tsukishima", native: "月岛晴"), image: .init(large: assetURL("creator-avatar.jpg")), description: "虚构漫画作者，擅长以水彩笔触描绘海港小镇与日常风景。")
        let s2 = BookDetails.Person(id: 202, name: .init(full: "Maki Hayashino", native: "林野真希"), image: .init(large: assetURL("creator-avatar.jpg")), description: "虚构脚本与分镜协力。")
        let s3 = BookDetails.Person(id: 203, name: .init(full: "Haruka Natsuki", native: "夏木遥"), image: .init(large: assetURL("creator-avatar.jpg")), description: "虚构色彩与装帧监修。")
        let s4 = BookDetails.Person(id: 204, name: .init(full: "Aozora Editorial", native: "青空文库编辑部"), image: .init(large: assetURL("creator-avatar.jpg")), description: "虚构出版策划团队。")

        func media(_ work: Work, id: Int, type: MediaKind = .manga) -> Media {
            Media(
                id: id,
                title: .init(romaji: work.original, english: work.original, native: work.title, localized: work.title),
                coverImage: .init(large: work.image, extraLarge: work.image),
                bannerImage: work.backdrop,
                description: work.overview,
                format: work.format,
                status: "RELEASING",
                episodes: work.episodeCount,
                volumes: work.volumeCount,
                chapters: work.chapterCount,
                averageScore: work.rating.map { Int($0 * 10) },
                seasonYear: Int(work.year),
                genres: ["日常", "治愈"],
                siteUrl: work.url,
                type: type
            )
        }

        return BookDetails(
            id: 910201,
            title: .init(romaji: "Ao Lemon no Post", english: "Lime Postbox", native: "青レモンのポスト", localized: "青柠信箱"),
            format: "MANGA",
            status: "RELEASING",
            startDate: .init(year: 2024, month: 4, day: 12),
            endDate: nil,
            chapters: 42,
            volumes: 6,
            genres: ["日常", "治愈", "海滨小镇"],
            synonyms: ["Lime Postbox", "海边的薄荷绿邮筒"],
            characters: .init(edges: [
                .init(role: "MAIN", node: c1),
                .init(role: "MAIN", node: c2),
                .init(role: "SUPPORTING", node: c3),
                .init(role: "SUPPORTING", node: c4)
            ], pageInfo: .init(hasNextPage: false)),
            staff: .init(edges: [
                .init(role: "Story & Art", node: s1),
                .init(role: "Story", node: s2),
                .init(role: "Illustration", node: s3),
                .init(role: "Character Design", node: s4)
            ], pageInfo: .init(hasNextPage: false)),
            relations: .init(edges: [
                .init(relationType: "SIDE_STORY", node: media(flowerShopBook, id: 910206)),
                .init(relationType: "SAME_UNIVERSE", node: media(paperKite, id: 910202)),
                .init(relationType: "SPIN_OFF", node: media(solsticeCat, id: 910204)),
                .init(relationType: "CHARACTER", node: media(winterBakery, id: 910203)),
                .init(relationType: "OTHER", node: media(mistyRailwayBook, id: 910205))
            ]),
            externalLinks: nil
        )
    }
}
#endif
