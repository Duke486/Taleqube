import SwiftUI
import UIKit

struct WorkSheet: View {
    private enum WorkSheetSection: String, CaseIterable, Hashable {
        case detail = "详情"
        case associations = "平台关联"
    }
    private enum LibraryRemovalPrompt: Identifiable {
        case choose, local, everywhere
        var id: Self { self }
    }
    let work: Work
    var embedded = false
    var fromRecent = false
    var initialSection = "详情"
    var observesAssociationUpdates = false
    var onWillDismiss: ((UIViewController?) -> Void)? = nil
    var onCancelDismiss: (() -> Void)? = nil
    var onDidDismiss: (() -> Void)? = nil
    @Environment(TrackingStore.self) private var tracker
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.colorSchemeContrast) private var colorContrast
    @State private var artworkPalette: ArtworkPalette?
    private var resolvedPalette: ArtworkPalette {
        artworkPalette ?? themeSources.compactMap { ArtworkPaletteCache.shared.palette(for:$0) }.first ?? .neutral
    }
    private var theme: ArtworkTheme {
        resolvedPalette.theme(systemDark:systemScheme == .dark,increasedContrast:colorContrast == .increased)
    }
    private var activeArtwork: MediaArtwork {
        if !artwork.images.isEmpty || !artwork.seasons.isEmpty { return artwork }
        return ArtworkMetadataCache.shared.snapshot.value(for:artworkSource.id) ?? artwork
    }
    private var themeSources: [String] {
        var seen = Set<String>()
        return [activeArtwork.images.first?.url ?? "",displayed.backdrop ?? "",displayed.image]
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    private var themeKey: String { ([artworkSource.id] + themeSources + [cacheRevision.uuidString]).joined(separator:"|") }
    private func loadTheme() async {
        for source in themeSources {
            guard !Task.isCancelled else { return }
            if let cached = ArtworkPaletteCache.shared.palette(for:source) {
                artworkPalette = cached
                return
            }
            guard let data = try? await PosterCache.shared.data(for:source,owner:artworkSource.id,retention:source == displayed.image || source == displayed.backdrop ? .preferred : .standard) else { continue }
            let sampled = await Task.detached(priority:.utility) { ArtworkPalette.extract(data) }.value
            guard !Task.isCancelled else { return }
            ArtworkPaletteCache.shared.store(sampled,for:source)
            artworkPalette = sampled
            return
        }
        if !Task.isCancelled { artworkPalette = .neutral }
    }
    @State private var record: TrackingRecord?
    @State private var activeUnitID = ""
    @State private var busy = false
    @State private var researchingTitle = false
    @State private var translatingOverview = false
    @State private var researchTitleTask: Task<Void,Never>?
    @State private var translateOverviewTask: Task<Void,Never>?
    @State private var operationError: String?
    @State private var original = false
    @State private var scoreText = ""
    @State private var titleText = ""
    @State private var editingTitle = false
    @State private var dirty = false
    @State private var savedFeedback = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var savedRecord: TrackingRecord?
    @State private var closing = false
    @State private var dismissing = false
    @State private var belowFoldReady = false
    @State private var section: WorkSheetSection = .detail
    @State private var matchingPlatform: Catalog?
    @State private var pendingAssociationRemoval: Work?
    @State private var editingAssociationID: String?
    @State private var editingMapping: PlatformAssociation?
    @State private var matchingRevision = UUID()
    @State private var matchNotes: [String:String] = [:]
    @State private var activeMatchingPlatforms = Set<Catalog>()
    @State private var episodeMatchingID: String?
    @State private var matchingTask: Task<Void,Never>?
    @State private var matchingInProgress = false
    @Environment(\.horizontalSizeClass) private var detailSizeClass
    @Environment(\.dynamicTypeSize) private var detailTypeSize
    @State private var showingAssociationHelp = false
    @State private var associationNotice: String?
    @State private var artwork = MediaArtwork()
    @State private var artworkLoading = false
    @State private var artworkError: String?
    @State private var artworkRevision = UUID()
    @State private var episodes: [MediaEpisode] = []
    @State private var episodeMetadata: [String:[MediaEpisode]] = [:]
    @State private var episodesLoading = false
    @State private var episodeError: String?
    @Namespace private var browserTransition
    @State private var selectedEpisode: MediaEpisode?
    @State private var gallerySelection: GalleryImage?
    @AppStorage(UIDevice.current.userInterfaceIdiom == .phone ? "shelf.phoneStillWidth" : "shelf.stillWidth")
    private var stillWidth: Double = UIDevice.current.userInterfaceIdiom == .phone ? 190 : 220
    @GestureState private var stillPinch: CGFloat = 1
    @State private var stillPinching = false
    @State private var suppressStillTapUntil = Date.distantPast
    private func stillCardWidth(viewport: CGFloat) -> CGFloat {
        let desired = min(440,max(120,stillWidth * stillPinch))
        guard viewport > 0 else { return desired }
        if detailSizeClass == .compact || viewport < 460 { return min(desired,viewport) }
        let columns = max(1,Int((viewport + 12) / (desired + 12)))
        return (viewport - CGFloat(columns - 1) * 12) / CGFloat(columns)
    }
    @State private var importing = false
    @State private var closeAfterAdmission = false
    @State private var overallScoreText = ""
    @State private var removalPrompt: LibraryRemovalPrompt?
    @State private var bookDetails: BookDetails?
    @State private var bookError: String?
    @State private var bookLoading = false
    @State private var bookRevision = UUID()
    private var bookSource: Work? {
        guard work.kind == .manga else { return nil }
        let current = record ?? initialRecord
        return current.work.source == .anilist ? current.work : current.links["anilist"]
    }
    @State private var clearingCache = false
    @State private var resolvingTMDB = false
    @State private var tmdbTask: Task<Void,Never>?
    @State private var tmdbRevision = UUID()
    @State private var tmdbCandidate: Work?
    @State private var sourceFallbackAllowed = false
    private var detailRequestsReady: Bool {
        record != nil && (work.kind == .manga || artworkSource.source == .tmdb || sourceFallbackAllowed)
    }
    @State private var needsSourceRefresh = false
    @State private var cacheRevision = UUID()
    @State private var hasChosenSeason = false
    @State private var refreshedRatings: Set<String> = []
    @State private var ratingErrors: [String:String] = [:]
    @State private var ratingsLoading = false
    @State private var ratingRevision = UUID()
    private var platformRatingsKey: String {
        (record?.platformRatingEntries().map(\.id).sorted().joined(separator:",") ?? "") + ":\(cacheRevision):\(ratingRevision):\(detailRequestsReady):\(artworkSource.id):\(sourceFallbackAllowed)"
    }
    private var hasUnsavedChanges: Bool { dirty || (record != nil && titleText != displayed.title) }
    private var matchingActive: Bool { matchingInProgress || resolvingTMDB }
    private var initialRecord: TrackingRecord { tracker.record(work) }
    private var displayed: Work { tracker.display(artworkSource) }
    private var artworkSource: Work { tracker.detailSource(record ?? initialRecord) }
    private var infuseEnabled: Bool {
        work.kind != .manga && artworkSource.source == .tmdb && Int(artworkSource.remoteID).map { $0 > 0 } == true
    }
    private func openInfuse(season: Int? = nil, episode: Int? = nil) {
        guard infuseEnabled else { return }
        var path = "infuse://" + (artworkSource.kind == .tv ? "series/" : "movie/") + artworkSource.remoteID
        if artworkSource.kind == .tv, let season { path += "-\(season)"; if let episode { path += "-\(episode)" } }
        guard let url = URL(string:path) else { return }
        UIApplication.shared.open(url,options:[:]) { opened in
            if !opened { operationError = "无法打开 Infuse，请确认已安装 Infuse。" }
        }
    }
    private var activeRecord: TrackingRecord { record ?? initialRecord }
    private var units: [ViewingUnit] { (activeRecord.viewingUnits ?? []).sorted { seasonOrder($0.season) < seasonOrder($1.season) } }
    private func seasonOrder(_ number:Int) -> Int { number == 0 ? Int.max : number }
    private var unit: ViewingUnit? { units.first { $0.id == activeUnitID } }
    private var season: Int { unit?.season ?? activeRecord.season }
    private var isTV: Bool { work.kind == .tv }
    private var currentLinks: [String:Work] {
        var links = record?.links ?? [:]
        for link in record?.platformLinks ?? [] { links[link.target.source.rawValue] = link.target }
        return links
    }
    private var platforms: [Catalog] { Catalog.allCases.filter { !(work.kind == .manga && [.tmdb,.trakt].contains($0)) } }
    private var scoreIsValid: Bool { scoreText.isEmpty || Double(scoreText).map { $0.isFinite && $0 > 0 && $0 <= 100 } == true }
    private var overallScoreIsValid: Bool { !isTV || overallScoreText.isEmpty || Double(overallScoreText).map { $0.isFinite && $0 > 0 && $0 <= 100 } == true }
    private var scopeIsValid: Bool { unit?.validScope ?? true }
    private var visibleEpisodes: [MediaEpisode] {
        guard let unit, unit.scopeConfirmed else { return [] }
        return episodes.filter { unit.episodeIndex(season:$0.season,number:$0.number) != nil }
    }
    private var gallery: [GalleryImage] { activeArtwork.images }
    private var hasNestedModal: Bool {
        selectedEpisode != nil || gallerySelection != nil || matchingPlatform != nil || editingMapping != nil || importing || tmdbCandidate != nil
    }
    var body: some View {
        Group { if embedded { detail } else { NavigationStack { detail } } }
            // Lock only the presenting content, before attaching the modal views.
            .allowsHitTesting(!dismissing && !hasNestedModal)
            .accessibilityHidden(hasNestedModal)
            .task(id:work.id) {
                section = WorkSheetSection(rawValue:initialSection) ?? .detail
                await prepare()
                if !belowFoldReady {
                    try? await Task.sleep(for:.milliseconds(90))
                    guard !Task.isCancelled else { return }
                    var transaction = Transaction(); transaction.disablesAnimations = true
                    withTransaction(transaction) { belowFoldReady = true }
                }
            }
            .onChange(of:[tracker.recordsRevision,tracker.associationsRevision]) { _,_ in
                guard observesAssociationUpdates, !busy else { return }
                let latest = tracker.record(work)
                guard record?.links != latest.links
                    || record?.platformLinks != latest.platformLinks
                    || record?.noEntryPlatforms != latest.noEntryPlatforms else { return }
                record?.links = latest.links
                record?.platformLinks = latest.platformLinks
                record?.noEntryPlatforms = latest.noEntryPlatforms
                if dirty { updateDirtyState() }
            }
            .onChange(of:displayed.title) { old,new in if titleText == old || titleText.isEmpty { titleText = new } }
            .task(id:"source-fallback:\(work.id)") {
                guard work.kind != .manga, work.source != .tmdb else { return }
                do { try await Task.sleep(for:.seconds(3)) } catch { return }
                guard !Task.isCancelled, artworkSource.source != .tmdb else { return }
                sourceFallbackAllowed = true
            }
            .onChange(of:resolvingTMDB) { _,active in
                if !active, record != nil, artworkSource.source != .tmdb { sourceFallbackAllowed = true }
            }
            .task(id:"localize:\(detailRequestsReady):\(artworkSource.id)") {
                guard detailRequestsReady else { return }
                await localizeDetails()
            }
            .task(id:"\(bookSource?.id ?? ""):\(cacheRevision):\(bookRevision)") { await loadBookDetails() }
            .task(id:themeKey) { await loadTheme() }
            .task(id:platformRatingsKey) { await refreshPlatformRatings() }
            .task(id:"\(detailRequestsReady):\(artworkSource.id):\(artworkRevision)") { await loadArtwork() }
            .task(id:"\(detailRequestsReady):\(artworkSource.id):\(activeUnitID):\(unit?.ranges.map { "\($0.season)-\($0.first)-\($0.last ?? 0)" }.joined(separator:",") ?? ""):\(artwork.seasons.count)") { await loadEpisodes() }
            .sheet(item:$matchingPlatform) { platform in
                MatchPickerView(work:record?.work ?? work,platform:platform,initial:editingAssociationID.flatMap { id in record?.platformLinks?.first(where:{ $0.id == id })?.target } ?? (!isTV || [Catalog.tmdb,.trakt].contains(platform) ? currentLinks[platform.rawValue] : nil),
                    allowsMultiple:isTV && ![Catalog.tmdb,.trakt].contains(platform) && editingAssociationID == nil,
                    existingIDs:Set((record?.platformLinks ?? []).map(\.id)),
                    onConfirmMany:{ selections in
                        let previous = record
                        record?.addPlatformSelections(selections)
                        if await persistAssociations() { matchNotes[platform.rawValue] = "已添加 \(selections.count) 个条目"; return true }
                        record = previous; return false
                    }) { selected in
                    if selected.source == .tmdb { selectTMDB(selected); return }
                    let previous = record
                    if record?.setPlatformAssociation(selected,replacing:editingAssociationID) == true {
                        if await persistAssociations() { matchNotes[platform.rawValue] = "已关联" } else { record = previous }
                    }
                }
                .navigationTransition(.zoom(sourceID:"match:\(platform.rawValue)",in:browserTransition))
            }
            .sheet(item:$editingMapping) { link in
                MappingEditorView(association:link,tmdb:artworkSource,units:units) { map,scope in
                    let previous = record
                    guard let index = record?.platformLinks?.firstIndex(where:{ $0.id == link.id }) else { return false }
                    record?.platformLinks?[index].mapping = map; record?.platformLinks?[index].scope = scope
                    record?.platformLinks?[index].season = map.seasons.first ?? 1
                    if await persistAssociations() { return true }; record = previous; return false
                }
                .navigationTransition(.zoom(sourceID:"mapping:\(link.id)",in:browserTransition))
            }
            .onDisappear {
                matchingRevision = UUID(); matchingTask?.cancel()
                tmdbTask?.cancel(); tmdbRevision = UUID()
                researchTitleTask?.cancel(); translateOverviewTask?.cancel()
            }
            .sheet(item:$selectedEpisode) { episode in
                EpisodeGallery(episodes:visibleEpisodes,initialID:episode.id,cacheOwner:artworkSource.id,workTitle:displayed.title,play:infuseEnabled ? { openInfuse(season:$0.season,episode:$0.number) } : nil)
                    .modifier(MediaBrowserTheme(theme:theme))
                    .navigationTransition(.zoom(sourceID:episode.id,in:browserTransition))
            }
            .sheet(item:$gallerySelection) { selected in
                GalleryViewer(images:gallery,initial:selected.id,cacheOwner:artworkSource.id)
                    .modifier(MediaBrowserTheme(theme:theme))
                    .navigationTransition(.zoom(sourceID:selected.id,in:browserTransition))
            }
            .sheet(isPresented:$importing,onDismiss:reloadSavedRecord) {
                LibraryImportView(records:record.map { [$0] } ?? [],showsCompletion:false)
            }
            .sheet(item:$tmdbCandidate) { candidate in
                NavigationStack {
                    VStack(alignment:.leading,spacing:20) {
                        MediaHero(work:candidate,backdrop:candidate.backdrop ?? "")
                        Text(candidate.overview).lineLimit(8)
                    }.tqCard(theme.card.color).padding(20).navigationTitle("AI 匹配结果").inlineNavigationTitle()
                        .safeAreaBar(edge:.bottom) {
                            Button {
                                guard !busy else { return }
                                busy = true
                                Task {
                                    defer { busy = false }
                                    await applyTMDB(candidate)
                                    tmdbCandidate = nil
                                }
                            } label: { Text("使用此 TMDB 作品").frame(maxWidth:.infinity,minHeight:50) }
                                .artworkPrimaryButton(theme).padding(.horizontal,16).disabled(busy)
                        }
                        .toolbar {
                            ToolbarItem(placement:.topBarLeading) {
                                Button { tmdbCandidate = nil } label: { Image(systemName:"xmark") }
                                    .accessibilityLabel("关闭")
                                    .keyboardShortcut(.cancelAction)
                            }
                        }
                }
                .frame(idealWidth:620,idealHeight:560)
                .presentationSizing(.fitted)
                .presentationDetents([.medium,.large])
            }
            .confirmationDialog("删除此匹配？",isPresented:Binding(get:{ pendingAssociationRemoval != nil },set:{ if !$0 { pendingAssociationRemoval = nil } }),titleVisibility:.visible) {
                if let target = pendingAssociationRemoval {
                    Button("删除匹配",role:.destructive) { pendingAssociationRemoval = nil; Task { await removeAssociation(target) } }
                }
                Button("取消",role:.cancel) { pendingAssociationRemoval = nil }
            } message: {
                Text(pendingAssociationRemoval?.title ?? "")
            }
            .confirmationDialog(
                removalDialogTitle,
                isPresented:Binding(get:{ removalPrompt != nil },set:{ if !$0 { removalPrompt = nil } }),
                titleVisibility:.visible,
                presenting:removalPrompt
            ) { prompt in
                if prompt == .choose || prompt == .local {
                    Button("本地移除",role:.destructive) { removalPrompt = nil; removeFromLibrary(everywhere:false) }
                }
                if prompt == .choose || prompt == .everywhere {
                    Button("全平台移除",role:.destructive) { removalPrompt = nil; removeFromLibrary(everywhere:true) }
                }
                Button("取消",role:.cancel) { removalPrompt = nil }
            } message: { prompt in
                Text(removalDialogMessage(prompt))
            }
            .confirmationDialog("清除本作缓存并重新获取？",isPresented:$clearingCache,titleVisibility:.visible) {
                Button("清除并重新获取",role:.destructive) { Task { await clearCache() } }
                Button("取消",role:.cancel) { }
            } message: { Text("清除元数据、季资料、译文和全部平台绑定，从 \(work.source.title) 重新获取。本机评分和观看记录保留，未保存的修改也会保留。") }
            .background(SheetDismissGuard(
                blocked:hasUnsavedChanges || matchingActive || (busy && !matchingInProgress),
                onAttempt:requestClose,
                onWillDismiss:{ presenter in dismissing = true; onWillDismiss?(presenter) },
                onCancelDismiss:{ dismissing = false; onCancelDismiss?() },
                onDidDismiss:{ onDidDismiss?() }
            ))
            .confirmationDialog(matchingActive ? "AI 匹配尚未完成" : "保存修改？",isPresented:$closing,titleVisibility:.visible) {
                if hasUnsavedChanges {
                    Button(matchingActive ? "停止匹配、保存并关闭" : "保存并关闭") {
                        Task {
                            stopMatchingForClose()
                            guard await saveTitle() else { return }
                            if dirty { saveProgress(closeAfter:true) } else { close() }
                        }
                    }.disabled(!scoreIsValid || !overallScoreIsValid || !scopeIsValid || titleText.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || titleText.count > 120 || (busy && !matchingActive))
                    Button(matchingActive ? "停止匹配、放弃修改并关闭" : "放弃修改并关闭",role:.destructive) {
                        stopMatchingForClose()
                        close()
                    }
                } else {
                    Button("停止匹配并关闭",role:.destructive) { stopMatchingForClose(); close() }
                }
                Button(matchingActive ? "继续匹配" : "继续编辑",role:.cancel) { }
            } message: {
                Text(matchingActive ? "关闭将停止当前匹配，已保存的平台关联会保留。" : "当前修改尚未保存。")
            }
            // Scope to this browsing space. Read the host scheme above this override,
            // so an artwork-triggered dark theme cannot latch onto itself.
            .environment(\.colorScheme,theme.dark ? .dark : .light)
            .tint(theme.accent.color)
            .accentColor(theme.accent.color)
            .environment(\.browserTheme,theme)
            .presentationBackground(theme.canvas.color)

    }
    private var removalDialogTitle: String {
        switch removalPrompt {
        case .local: "仅从本地资料库移除？"
        case .everywhere: "从本地与全部已关联平台移除？"
        case .choose, nil: "是否将此作品移出资料库？"
        }
    }
    private func removalDialogMessage(_ prompt: LibraryRemovalPrompt) -> String {
        let suffix = "移除本地记录会同时丢弃本作未保存的修改。" + (matchingActive ? "确认移除将停止正在进行的匹配。" : "")
        switch prompt {
        case .local: return "仅移除本机资料库记录，各平台上的收藏与评分保持原状。" + suffix
        case .everywhere: return "将清除已关联平台的评分、状态和进度（跳过 Bangumi），并移出本地资料库。" + suffix
        case .choose: return "本地移除保留平台记录；全平台移除会清除已关联平台的评分、状态和进度（跳过 Bangumi）。" + suffix
        }
    }
    private var failedDeliveries: [Delivery] {
        tracker.failedDeliveries(for:record?.id)
    }
    private var detail: some View {
        detailContent
            .sensoryFeedback(.success,trigger:savedFeedback)
            .sensoryFeedback(.selection,trigger:unit?.status ?? record?.status)
            .inlineNavigationTitle()
            .toolbarBackgroundVisibility(.hidden,for:.navigationBar)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    Button { requestClose() } label: {
                        Image(systemName:"xmark")
                    }
                    .accessibilityLabel("关闭详情")
                    .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement:.principal) {
                    ShelfTabs(values:WorkSheetSection.allCases,selection:$section,title:\.rawValue)
                        .frame(width:detailSizeClass == .compact ? 148 : 188)
                }
                ToolbarItemGroup(placement:.topBarTrailing) {
                    if busy && !dirty {
                        ProgressView().controlSize(.small)
                    }
                    if dirty {
                        Button { saveProgress() } label: {
                            if busy && !matchingInProgress { ProgressView().controlSize(.small) } else { Text("保存") }
                        }
                        .artworkPrimaryButton(theme)
                        .disabled((busy && !matchingInProgress) || !scoreIsValid || !overallScoreIsValid || !scopeIsValid)
                        .keyboardShortcut(.return,modifiers:.command)
                    }
                    Menu {
                        Section {
                            Button("重新同步",systemImage:"arrow.triangle.2.circlepath") {
                                Task { await tracker.synchronizeSaved(record?.work ?? work,force:true) }
                            }.disabled(record?.hasSubmittedTracking != true)
                        }
                        if tracker.isInLibrary(record?.work ?? work) {
                            Section {
                                Button("移出资料库…",systemImage:"minus.circle",role:.destructive) { removalPrompt = .choose }
                            }
                        }
                        if needsSourceRefresh {
                            Section {
                                Button("重新获取来源资料",systemImage:"arrow.clockwise") { startTMDB(refreshSource:true) }
                            }
                        }
                        Section {
                            Button("清除本作缓存…",systemImage:"trash",role:.destructive) { clearingCache = true }
                        }
                    } label: {
                        Image(systemName:"ellipsis")
                    }
                    .accessibilityLabel("作品操作")
                }
            }
            .background {
                Group {
                    Button("详情") { section = .detail }.keyboardShortcut("[",modifiers:.command)
                    Button("平台关联") { section = .associations }.keyboardShortcut("]",modifiers:.command)
                }
                .opacity(0)
                .frame(width:0,height:0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .background { ArtworkThemeBackground(theme:theme) }
    }
    private var statusBanners: some View {
        let failed = failedDeliveries
        return WorkSheetStatusBanners(operationError:operationError,failedDeliveries:failed) {
            Task { await tracker.retry(recordID:record?.id,deliveryIDs:Set(failed.map(\.id))) }
        }
    }
    private var detailContent: some View {
        GeometryReader { container in
            let sheetWidth = container.size.width
            let topBleed = container.safeAreaInsets.top
            let stillViewportWidth = max(0,sheetWidth - TQ.Spacing.sheetInset * 2)
            ZStack {
                ScrollView {
                    VStack(alignment:.leading,spacing:24) {
                        MediaHero(work:displayed,backdrop:activeArtwork.images.first?.url ?? "",showsRating:false,immersive:true,
                                  topBleed:topBleed,containerWidth:sheetWidth,
                                  suppressPosterFallback:work.kind != .manga && (artworkLoading || !detailRequestsReady || record == nil),
                                  theme:theme,
                                  editTitle:{ withAnimation(reduceMotion ? nil : .snappy(duration:0.25)) { editingTitle.toggle() } },
                                  findTitle:{ lookupTitle() },titleBusy:researchingTitle)
                            .id(cacheRevision)
                        VStack(alignment:.leading,spacing:28) {
                            heroMetaSection
                            ratingSection(detailWidth:sheetWidth)
                            synopsis
                            if belowFoldReady {
                                if !activeArtwork.images.isEmpty { stills(viewportWidth:stillViewportWidth) }
                                if isTV && !units.isEmpty { seasonPicker }
                                supplementarySection(detailWidth:sheetWidth)
                            }
                        }
                        .padding(.horizontal,TQ.Spacing.sheetInset)
                        .padding(.bottom,TQ.Spacing.xl)
                    }
                    .singleFingerScrollPan()
                }
                .ignoresSafeArea(edges:.top)
                .scrollEdgeEffectHidden(true,for:.top)
                .scrollDismissesKeyboard(.interactively)
                .opacity(section == .detail ? 1 : 0)
                .allowsHitTesting(section == .detail)
                .accessibilityHidden(section != .detail)
                if section == .associations {
                    associations
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
            .animation(reduceMotion ? nil : .snappy(duration:0.22),value:section)
        }
    }
    private var heroMetaSection: WorkSheetHeroMetaSection {
        let failed = failedDeliveries
        let entries = activeRecord.platformRatingEntries(season:nil).filter { $0.scope == .whole }
        let titleDisabled = record == nil || (busy && !matchingInProgress) || researchingTitle || titleText == displayed.title || titleText.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || titleText.count > 120
        let tmdbTarget = activeRecord.links["tmdb"] ?? (activeRecord.work.source == .tmdb && !activeRecord.hasNoEntry(.tmdb) ? activeRecord.work : nil)
        return WorkSheetHeroMetaSection(
            operationError:operationError,
            failedDeliveries:failed,
            onRetryDeliveries:{ Task { await tracker.retry(recordID:record?.id,deliveryIDs:Set(failed.map(\.id))) } },
            editingTitle:editingTitle,
            titleText:$titleText,
            titleSaveDisabled:titleDisabled,
            onSubmitTitle:{ Task { await saveTitle() } },
            onSaveTitle:{ Task { if await saveTitle(), titleText == displayed.title { withAnimation(reduceMotion ? nil : .snappy(duration:0.25)) { editingTitle = false } } } },
            showTMDBIdentity:work.kind != .manga,
            resolvingTMDB:resolvingTMDB,
            tmdbTarget:tmdbTarget,
            onStartTMDBAI:{ startTMDB(forceAI:true) },
            onOpenManualTMDB:{ openManualTMDB() },
            bookDetails:bookDetails,
            inLibrary:tracker.isInLibrary(activeRecord.work),
            infuseEnabled:infuseEnabled,
            actionsDisabled:record == nil || (busy && !matchingInProgress),
            addDisabled:record == nil || (busy && !matchingInProgress) || !scoreIsValid || !overallScoreIsValid || !scopeIsValid,
            onRemoveLocal:{ removalPrompt = .local },
            onRemoveEverywhere:{ removalPrompt = .everywhere },
            onAddToLibrary:{ saveProgress() },
            onOpenInfuse:{ openInfuse() },
            platformRatings:entries,
            isTV:isTV,
            ratingErrors:ratingErrors,
            ratingsLoading:ratingsLoading,
            onOpenAssociations:{ section = .associations },
            onRetryRatings:{ ratingRevision = UUID() },
            theme:theme
        )
    }
    private var overallScoreBinding: Binding<String> {
        Binding(get:{ overallScoreText },set:{ value in
            overallScoreText = value
            if overallScoreIsValid { record?.score = PercentRating.storedValue(value); record?.scoreCleared = value.isEmpty }
            updateDirtyState()
        })
    }
    private var personalScoreBinding: Binding<String> {
        Binding(get:{ scoreText },set:{ value in
            scoreText = value
            if scoreIsValid { record?.score = PercentRating.storedValue(value); record?.scoreCleared = value.isEmpty }
            updateDirtyState()
        })
    }
    private var seasonScoreBinding: Binding<String> {
        Binding(get:{ scoreText },set:{ value in
            scoreText = value
            if scoreIsValid { updateUnit { $0.score = PercentRating.storedValue(value); $0.scoreCleared = false } }
            else { updateDirtyState() }
        })
    }
    private var statusBinding: Binding<String> {
        Binding(get:{ unit?.status ?? record?.status ?? "计划中" },set:{ value in
            if isTV { updateUnit { $0.setStatus(value) } } else { record?.status = value; updateDirtyState() }
        })
    }
    private func recordingCard(detailWidth: CGFloat) -> WorkSheetRecordingCard {
        let seasonRatings = isTV ? (activeRecord.platformRatingEntries(season:season)) : []
        let seasonOverview = isTV ? activeArtwork.seasons.first(where:{ $0.number == season })?.overview : nil
        return WorkSheetRecordingCard(
            kind:work.kind,
            isTV:isTV,
            detailWidth:detailWidth,
            workTitle:displayed.title,
            unitTitle:unit?.title ?? "本季",
            seasonOverview:seasonOverview,
            seasonRatings:seasonRatings,
            ratingErrors:ratingErrors,
            ratingsLoading:ratingsLoading,
            onOpenAssociations:{ section = .associations },
            onRetryRatings:{ ratingRevision = UUID() },
            status:statusBinding,
            score:isTV ? seasonScoreBinding : personalScoreBinding,
            scoreIsValid:scoreIsValid,
            unitHasScore:unit?.score != nil,
            inheritedScore:activeRecord.score.map(PercentRating.displayValue),
            onResetSeasonScore:{ scoreText = ""; updateUnit { $0.score = nil; $0.scoreCleared = false } },
            hasUnit:unit != nil,
            unitProgress:Binding(get:{ unit?.progress ?? 0 },set:{ value in
                guard value >= 0, value <= (unit?.total ?? 100000) else { operationError = "请输入本季范围内的集数。"; return }
                updateUnit { $0.markThrough(value) }; operationError = nil
            }),
            unitTotal:unit?.total,
            onCompleteSeason:{ total in updateUnit { $0.markThrough(total) } },
            mangaProgress:Binding(get:{ record?.progress ?? 0 },set:{ record?.progress = min(100000,max(0,$0)); updateDirtyState() }),
            mangaVolumes:Binding(get:{ record?.volumes ?? 0 },set:{ record?.volumes = min(10000,max(0,$0)); updateDirtyState() }),
            theme:theme
        )
    }
    private func ratingSection(detailWidth: CGFloat) -> WorkSheetRatingSection {
        WorkSheetRatingSection(
            isManga:work.kind == .manga,
            isTV:isTV,
            disabled:record == nil || (busy && !matchingInProgress),
            theme:theme,
            overallScore:overallScoreBinding,
            overallScoreIsValid:overallScoreIsValid,
            personalScore:personalScoreBinding,
            scoreIsValid:scoreIsValid,
            recordingCard:recordingCard(detailWidth:detailWidth)
        )
    }
    private func supplementarySection(detailWidth: CGFloat) -> WorkSheetSupplementarySection {
        WorkSheetSupplementarySection(
            isManga:work.kind == .manga,
            isTV:isTV,
            hasUnit:unit != nil,
            detailRequestsReady:detailRequestsReady,
            artworkSource:artworkSource,
            displayed:displayed,
            bookOwner:bookSource?.id ?? work.id,
            bookDetails:bookDetails,
            bookLoading:bookLoading,
            bookError:bookError,
            onReloadBook:{ bookRevision = UUID() },
            artworkLoading:artworkLoading,
            artworkError:artworkError,
            onReloadArtwork:{ artworkRevision = UUID() },
            onOpenAssociations:{ section = .associations },
            recordingDisabled:record == nil || (busy && !matchingInProgress),
            recordingCard:recordingCard(detailWidth:detailWidth),
            visibleEpisodes:visibleEpisodes,
            episodesLoading:episodesLoading,
            episodeError:episodeError,
            activeUnitID:activeUnitID,
            unitScopeConfirmed:unit?.scopeConfirmed == true,
            browserTransition:browserTransition,
            playEpisode:infuseEnabled ? { openInfuse(season:$0.season,episode:$0.number) } : nil,
            onSelectEpisode:{ selectedEpisode = $0 },
            theme:theme
        )
    }
    private func openManualTMDB() {
        tmdbTask?.cancel(); tmdbRevision = UUID(); resolvingTMDB = false
        editingAssociationID = nil; matchingPlatform = .tmdb
    }
    private func refreshPlatformRatings() async {
        #if targetEnvironment(simulator) || DEBUG
        if DemoPreview.isActive { return }
        #endif
        guard detailRequestsReady, let record else { return }
        do { try await Task.sleep(for:.milliseconds(320)) } catch { return }
        let revision = cacheRevision
        let entries = record.platformRatingEntries().filter {
            work.kind == .manga || work.source == .tmdb || sourceFallbackAllowed || $0.target.source != work.source
        }
        refreshedRatings.formIntersection(Set(entries.map(\.id)))
        let pendingEntries = entries.filter { !refreshedRatings.contains($0.id) }
        guard !pendingEntries.isEmpty else { return }
        ratingsLoading = true
        defer { if !Task.isCancelled { ratingsLoading = false } }
        var updates: [Work] = []
        for entry in pendingEntries {
            do {
                let fresh = try await CatalogAPI.shared.platformRatingDetails(entry.target)
                try Task.checkCancellation()
                guard revision == cacheRevision, self.record?.platformRatingEntries().contains(where:{ $0.id == entry.id }) == true else { continue }
                self.record?.applyPlatformRating(fresh); savedRecord?.applyPlatformRating(fresh)
                updates.append(fresh)
                refreshedRatings.insert(entry.id); ratingErrors[entry.id] = nil
            } catch is CancellationError { return }
            catch {
                guard !Task.isCancelled, revision == cacheRevision else { return }
                ratingErrors[entry.id] = error.localizedDescription
            }
        }
        if !updates.isEmpty && !Task.isCancelled && revision == cacheRevision {
            await tracker.cachePlatformRatings(updates,for:self.record?.work ?? work)
        }
    }
    private func lookupTitle() {
        guard !researchingTitle else { return }
        researchTitleTask = Task {
            researchingTitle = true; defer { researchingTitle = false }
            do { try await tracker.researchTitle(record?.work ?? work); titleText = displayed.title }
            catch is CancellationError { }
            catch { operationError = error.localizedDescription }
        }
    }
    private var synopsis: some View {
        let targetWork = record?.work ?? work
        return TQTranslatedLongText(
            sourceText:targetWork.overview,
            savedTranslation:tracker.overviewTranslation(targetWork)?.text,
            scope:"overview",
            context:TranslationContext(workTitle:displayed.title,kindLabel:work.kind.title,year:work.year),
            lineLimit:5,
            ink:theme.secondary.color,
            accent:theme.accent.color,
            headerTitle:"简介",
            onManualFallbackTranslate:{
                guard !translatingOverview else { return }
                translateOverviewTask = Task {
                    translatingOverview = true; defer { translatingOverview = false }
                    do { try await tracker.translateDescription(targetWork) }
                    catch is CancellationError { }
                    catch { operationError = error.localizedDescription }
                }
            },
            manualBusy:translatingOverview
        )
    }
    private var seasonPicker: some View {
        VStack(alignment:.leading,spacing:12) {
            TQSectionHeader("季与特别篇", detail:"\(units.count) 项")
            if !scoreIsValid { Text("请先修正评分").font(.footnote).foregroundStyle(.red) }
            if detailSizeClass == .regular && !detailTypeSize.isAccessibilitySize {
                ScrollView(.horizontal) {
                    LazyHStack(spacing:8) { seasonCards }
                }.horizontalShelfScrolling()
            } else {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:145),spacing:8)],spacing:8) { seasonCards }
            }
        }
    }
    private var seasonCards: some View {
                ForEach(units) { value in
                    let selected = value.id == activeUnitID
                    ZStack(alignment:.bottomTrailing) {
                        Button { hasChosenSeason = true; selectUnit(value.id) } label: {
                            VStack(alignment:.leading,spacing:7) {
                                HStack(spacing:6) {
                                    TQTranslatedText(
                                        sourceText:value.title,
                                        scope:"season_title",
                                        priority:.high,
                                        context:TranslationContext(workTitle:displayed.title,kindLabel:work.kind.title,year:work.year),
                                        debounceMs:60,
                                        accent:theme.accent.color
                                    )
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    Spacer(minLength:0)
                                }
                                Text(value.total.map { "\(value.progress) / \($0) 集" } ?? "已看 \(value.progress) 集")
                                    .font(.caption).monospacedDigit().foregroundStyle(theme.secondary.color)
                                if let total = value.total, total > 0 {
                                    ProgressView(value:Double(min(value.progress,total)),total:Double(total)).tint(theme.accent.color)
                                }
                            }.padding(.trailing, infuseEnabled ? 44 : 0).padding(10).frame(maxWidth:.infinity,alignment:.leading)
                                .foregroundStyle(theme.primary.color)
                                .background(theme.card.color,in:.rect(cornerRadius:16))
                                .overlay { RoundedRectangle(cornerRadius:16).strokeBorder(selected ? theme.accent.color : theme.secondary.color.opacity(0.2),lineWidth:selected ? 2 : 0.5) }
                        }.buttonStyle(.plain).disabled(!scoreIsValid).opacity(scoreIsValid ? 1 : 0.5)
                        if infuseEnabled {
                            Button { openInfuse(season:value.season) } label: {
                                Image(systemName:"play.fill").font(.system(size:13,weight:.semibold))
                                    .frame(width:32,height:32)
                                    .background(theme.raised.color,in:Circle())
                                    .overlay { Circle().strokeBorder(theme.accent.color.opacity(0.28),lineWidth:0.5) }
                                    .frame(width:44,height:44).contentShape(.rect)
                            }.buttonStyle(.plain).foregroundStyle(theme.accent.color)
                                .accessibilityLabel("在 Infuse 中打开" + value.title)
                        }
                    }
                    .frame(width:detailSizeClass == .regular && !detailTypeSize.isAccessibilitySize ? 168 : nil)
                    .hoverEffect(.highlight)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
    }
    private func stills(viewportWidth: CGFloat) -> some View {
        let images = activeArtwork.images
        let cardW = stillCardWidth(viewport:viewportWidth)
        let cardH = cardW * 9 / 16
        return VStack(alignment:.leading,spacing:12) {
            TQSectionHeader("剧照",detail:"\(images.count) 张")
            ScrollView(.horizontal) { LazyHStack(spacing:12) { ForEach(images) { image in
                Button {
                    guard !stillPinching, stillPinch == 1, Date() >= suppressStillTapUntil else { return }
                    gallerySelection = image
                } label: { CachedArtwork(address:image.url,isPinching:stillPinching,cacheOwner:artworkSource.id).frame(width:cardW,height:cardH).clipShape(.rect(cornerRadius:TQ.Radius.still)) }.buttonStyle(.plain)
                    .id(image.id)
                    .matchedTransitionSource(id:image.id,in:browserTransition)
            } }.scrollTargetLayout().singleFingerScrollPan() }
                .frame(height:cardH)
                .scrollDisabled(stillPinching)
                .scrollBounceBehavior(.basedOnSize,axes:.vertical)
                .scrollIndicators(.hidden)
                .simultaneousGesture(MagnifyGesture()
                    .updating($stillPinch) { value,state,transaction in
                        transaction.disablesAnimations = true
                        state = value.magnification
                    }
                    .onChanged { _ in
                        if !stillPinching { stillPinching = true }
                        suppressStillTapUntil = Date().addingTimeInterval(0.45)
                    }
                    .onEnded { value in
                        stillPinching = false
                        suppressStillTapUntil = Date().addingTimeInterval(0.35)
                        withAnimation(reduceMotion ? nil : .snappy(duration:0.22)) {
                            stillWidth = min(440,max(120,stillWidth * value.magnification))
                        }
                    })
                .onChange(of:stillPinch == 1) { _,ended in
                    if ended && stillPinching {
                        stillPinching = false
                        suppressStillTapUntil = Date().addingTimeInterval(0.35)
                    }
                }
        }
    }
    private var associations: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:24) {
                statusBanners
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Text("跨平台关联").font(.headline)
                        Spacer()
                        Button { showingAssociationHelp = true } label: {
                            Image(systemName:"info.circle").foregroundStyle(theme.secondary.color).frame(width:44,height:44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关联说明")
                        .popover(isPresented:$showingAssociationHelp) {
                            Text("关联自动保存。AI 按 TMDB 季匹配；重新匹配会刷新资料并整体替换现有关联，保留评分与观看记录。无条目平台禁用同步并跳过整体匹配，可在该平台下匹配。")
                                .font(.caption).foregroundStyle(theme.secondary.color).padding().frame(idealWidth:280).presentationCompactAdaptation(.popover)
                        }
                    }
                    AdaptiveControls {
                        Button("自动匹配所有平台") { matchingTask = Task { await findAssociations() } }
                            .font(.subheadline.weight(.semibold)).artworkContentPrimaryButton(theme).disabled(busy)
                        Button("重新匹配") { matchingTask = Task { await findAssociations(replace:true) } }
                            .font(.subheadline.weight(.medium)).artworkContentSecondaryButton(theme).disabled(busy)
                        if busy { Button("取消") { cancelAssociationMatching() }.font(.subheadline).frame(minHeight:44) }
                    }
                    if busy { ProgressView("正在匹配…") }
                    if let associationNotice { Text(associationNotice).font(.caption).foregroundStyle(theme.secondary.color) }
                }.tqCard(theme.card.color)
                ForEach(platforms) { platform in
                    Section {
                        if record?.hasNoEntry(platform) == true {
                            associationCard {
                                Text("无条目").font(.headline)
                                Text("已禁用同步").font(.subheadline).foregroundStyle(theme.secondary.color)
                            }
                        } else if isTV && ![Catalog.tmdb,.trakt].contains(platform) {
                            ForEach(sortedAssociations(platform)) { link in associationRow(link) }
                        } else if let linked = record?.links[platform.rawValue] {
                            associationCard {
                                HStack(alignment:.top) {
                                    associationHeading(linked)
                                    Spacer(minLength:8)
                                    associationDeleteButton(linked)
                                }
                            }
                        } else {
                            Text("尚未关联").font(.subheadline).foregroundStyle(theme.secondary.color)
                        }
                        if let note = matchNotes[platform.rawValue] {
                            Text(note).font(.caption).foregroundStyle(theme.secondary.color)
                        }
                    } header: {
                        let hasEntry = record?.links[platform.rawValue] != nil || record?.platformLinks?.contains(where:{ $0.target.source == platform }) == true
                        let headerActions = HStack(spacing:4) {
                            if !hasEntry || ![Catalog.tmdb,.trakt].contains(platform) {
                                Button { editingAssociationID = nil; matchingPlatform = platform } label: {
                                    Label("添加条目",systemImage:"plus").labelStyle(.iconOnly).frame(width:44,height:44).contentShape(.rect)
                                }.matchedTransitionSource(id:"match:\(platform.rawValue)",in:browserTransition).disabled(busy)
                            }
                            if hasEntry {
                                Button("重新匹配") { matchingTask = Task { await findAssociations(replace:true,only:platform) } }
                                    .padding(.horizontal,8).frame(minHeight:44).disabled(busy)
                            } else {
                                Button("匹配") { matchingTask = Task { await findAssociations(only:platform) } }
                                    .padding(.horizontal,8).frame(minHeight:44).disabled(busy)
                                if record?.hasNoEntry(platform) != true {
                                    Menu { Button("设为无条目",role:.destructive) {
                                        Task {
                                            guard !busy else { return }
                                            let previous = record
                                            record?.setNoEntry(platform)
                                            if !(await persistAssociations()) { record = previous }
                                        }
                                    } } label: { Image(systemName:"ellipsis").frame(width:44,height:44).contentShape(.rect) }.accessibilityLabel("平台操作").disabled(busy)
                                }
                            }
                        }.font(.subheadline).buttonStyle(.borderless)
                        if detailTypeSize.isAccessibilitySize {
                            VStack(alignment:.leading,spacing:8) {
                                HStack(spacing:8) {
                                    TQPlatformMark(platform:platform,size:20)
                                    Text(platform.title).font(.headline)
                                }.accessibilityAddTraits(.isHeader)
                                headerActions
                            }
                        } else {
                            HStack(spacing:8) {
                                TQPlatformMark(platform:platform,size:20)
                                Text(platform.title).font(.headline)
                                Spacer(minLength:8)
                                headerActions
                            }.accessibilityElement(children:.contain)
                        }
                    }
                }

            }.padding(TQ.Spacing.sheetInset)
        }
        .scrollEdgeEffectStyle(.soft,for:.top)
    }
    private func associationCard<Content:View>(@ViewBuilder content:() -> Content) -> some View {
        VStack(alignment:.leading,spacing:12,content:content)
            .tqCard(theme.card.color)
    }
    private func associationHeading(_ target:Work) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(tracker.display(target).title).font(.headline).fixedSize(horizontal:false,vertical:true)

        }
    }
    private func sortedAssociations(_ platform:Catalog) -> [PlatformAssociation] {
        (record?.platformLinks ?? []).filter { $0.target.source == platform }.enumerated().sorted { a,b in
            let left = a.element.scope == .whole ? -1 : seasonOrder(a.element.season)
            let right = b.element.scope == .whole ? -1 : seasonOrder(b.element.season)
            return left == right ? a.offset < b.offset : left < right
        }.map(\.element)
    }
    private func associationRow(_ link:PlatformAssociation) -> some View {
        associationCard {
            HStack(alignment:.top) {
                associationHeading(link.target)
                Spacer(minLength:8)
                associationDeleteButton(link.target)
            }
            HStack(alignment:.center,spacing:12) {
                Text("对应范围").font(.subheadline)
                Spacer(minLength:8)
                Menu {
                    Button("整部作品") { Task { await setManualScope(link,season:nil) } }
                    ForEach(units) { value in
                        Button(value.title) { Task { await setManualScope(link,season:value.season) } }
                    }
                } label: {
                    HStack(spacing:6) {
                        Text(link.mappingLabel(regularSeasons:units.map(\.season))).fixedSize(horizontal:false,vertical:true)
                        Image(systemName:"chevron.up.chevron.down").font(.caption)
                    }.font(.subheadline).frame(minHeight:44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("对应范围，\(link.title)")
            }
            if let map = link.mapping {
                ExpandableSynopsis(text:map.reason,lineLimit:3,ink:theme.secondary.color)
                Text(record?.mappingRatingError(link) ?? ("评分：" + (record?.effectiveRating(for:link).source ?? ""))).font(.caption).foregroundStyle(theme.secondary.color)
                Text(map.matchedEpisodeCount == 0 ? "进度：集匹配 0 集" : map.complete ? "进度：已映射 \(map.matchedEpisodeCount) 集" : "进度：部分匹配 · 已映射 \(map.matchedEpisodeCount) 集")
                    .font(.caption).foregroundStyle(map.matchedEpisodeCount == 0 ? .red : map.complete ? theme.secondary.color : .yellow)
            } else {
                Text("进度：集匹配 0 集").font(.caption).foregroundStyle(.red)
            }
            AdaptiveControls {
                Button("编辑集对应",systemImage:"list.number") { editingMapping = link }
                    .font(.subheadline.weight(.medium)).artworkContentSecondaryButton(theme).disabled(busy)
                    .matchedTransitionSource(id:"mapping:\(link.id)",in:browserTransition)
                Button("AI 补全集对应",systemImage:"sparkles") {
                    episodeMatchingID = link.id
                    matchNotes[link.target.source.rawValue] = "准备复核季归属与集对应…"
                    matchingTask = Task { await findAssociations(only:link.target.source,selected:[link.target]) }
                }.font(.subheadline.weight(.medium)).artworkContentSecondaryButton(theme).disabled(busy)
            }
            if episodeMatchingID == link.id, let note = matchNotes[link.target.source.rawValue] {
                HStack(alignment:.top,spacing:8) {
                    if busy { ProgressView().controlSize(.small) }
                    Text(note).font(.caption).foregroundStyle(theme.secondary.color)
                }
            }
        }
    }
    private func associationDeleteButton(_ target:Work) -> some View {
        Menu {
            if let url = target.catalogURL { Link("在平台中查看",destination:url) }
            Button("删除匹配",role:.destructive) { pendingAssociationRemoval = target }
                .accessibilityLabel("删除匹配：" + target.title).disabled(busy)
        } label: {
            Image(systemName:"ellipsis").frame(width:44,height:44)
        }.accessibilityLabel("条目操作")

    }
    private func removeAssociation(_ target:Work) async {
        guard !busy else { return }
        let previous = record
        record?.platformLinks?.removeAll { $0.target.id == target.id }
        record?.links[target.source.rawValue] = record?.platformLinks?.first(where:{ $0.target.source == target.source })?.target
        record?.retiredAssociationIDs = (record?.retiredAssociationIDs ?? []).union([target.id])
        if !(await persistAssociations()) { record = previous }
    }
    private func changeAssociation(_ id:String,_ change:(inout PlatformAssociation)->Void) async {
        guard !busy || matchingInProgress, let index = record?.platformLinks?.firstIndex(where:{ $0.id == id }) else { return }
        if matchingInProgress { cancelAssociationMatching() }
        let previous = record
        change(&record!.platformLinks![index]); if !(await persistAssociations()) { record = previous }
    }
    private func associationSnapshot(_ record:TrackingRecord) -> String {
        (record.platformLinks ?? []).map { "\($0.id)|\($0.scope.rawValue)|\($0.season)|\($0.mapping?.revision.uuidString ?? "legacy")" }.sorted().joined(separator:";")
        + (record.noEntryPlatforms ?? []).sorted().joined(separator:",")
    }
    private func setManualScope(_ link:PlatformAssociation,season:Int?) async {
        await changeAssociation(link.id) { association in
            association.scope = season == nil ? .whole : .season; association.season = season ?? 1
            association.mapping = ContentMapping(tmdbID:artworkSource.remoteID,confirmed:true,
                seasons:season.map { [$0] } ?? units.filter { $0.season > 0 }.map(\.season),manual:true,
                reason:"人工确认季归属；集对应关系待确认")
        }
    }
    private func findAssociations(replace:Bool = false, only:Catalog? = nil, selected:[Work]? = nil) async {
        do {
            try await AIRequestDeadline.run(seconds:1800) {
                await self.performFindAssociations(replace:replace,only:only,selected:selected)
            }
        } catch is CancellationError { }
        catch { associationNotice = error.localizedDescription }
    }
    private func cancelAssociationMatching() {
        for platform in activeMatchingPlatforms { matchNotes[platform.rawValue] = "已取消；此前平台已保存的关联保留" }
        associationNotice = "已取消；此前平台已保存的关联保留。"
        activeMatchingPlatforms = []
        matchingRevision = UUID(); matchingTask?.cancel(); busy = false; matchingInProgress = false
    }
    private func performFindAssociations(replace:Bool, only:Catalog?, selected:[Work]?) async {
        guard !busy, let initial = record else { return }
        if only == .tmdb {
            let revision = UUID(); matchingRevision = revision
            busy = true; matchingInProgress = true; activeMatchingPlatforms = [.tmdb]
            defer { if matchingRevision == revision { busy = false; matchingInProgress = false; activeMatchingPlatforms = [] } }
            do {
                let candidate = try await MediaSearch.shared.matchSinglePlatform(initial.work,platform:.tmdb,origin:work,allowNoEntry:true) { matchNotes["tmdb"] = $0 }
                try Task.checkCancellation()
                guard matchingRevision == revision else { return }
                guard let candidate else { throw APIError.message("未确认 TMDB 对应作品") }
                let previous = record
                _ = record?.setPlatformAssociation(candidate)
                if await persistAssociations(onStaged:nil) {
                    guard matchingRevision == revision else { return }
                    await applyTMDB(candidate,automatic:true)
                } else { record = previous }
            } catch let error as NoMatchingEntry {
                guard !Task.isCancelled, matchingRevision == revision else { return }
                let previous = record; record?.setNoEntry(.tmdb)
                if await persistAssociations(onStaged:nil) { matchNotes["tmdb"] = error.localizedDescription } else { record = previous }
            } catch { if matchingRevision == revision { matchNotes["tmdb"] = "匹配失败：" + error.localizedDescription } }
            return
        }
        if selected == nil { episodeMatchingID = nil }
        busy = true; matchingInProgress = true; associationNotice = nil; matchNotes = [:]
        let revision = UUID(); matchingRevision = revision
        var expectedSnapshot = associationSnapshot(initial)
        var expectedLinks = initial.links.mapValues(\.id)
        defer { if matchingRevision == revision { busy = false; matchingInProgress = false; activeMatchingPlatforms = [] } }
        if let only { matchNotes[only.rawValue] = "准备 TMDB 季资料…" }
        var count = 0, savedPlatforms = 0, failedPlatforms = 0
        do {
            let reference = initial.work
            var catalog: MatchCatalog?
            let requestedPlatforms = platforms.filter { $0 != .tmdb && (only == nil || $0 == only) && initial.shouldAttemptMatching($0,explicitRetry:only == $0) }
            guard !requestedPlatforms.isEmpty else { associationNotice = "无待匹配平台；无条目平台已跳过"; return }
            if isTV {
                guard !initial.hasNoEntry(.tmdb) || artworkSource.source == .tmdb else { throw APIError.message("TMDB 已设为无条目，请先在 TMDB 下重新匹配以读取季资料") }
                let tmdb = artworkSource.source == .tmdb ? artworkSource : try await MediaSearch.shared.matchTMDB(reference)
                guard let tmdb else { throw APIError.message("请先确认 TMDB 主作品") }
                catalog = try await CatalogAPI.shared.matchingCatalog(tmdb)
            }
            // Every child receives the same immutable starting point. Only the consumer
            // mutates records, applying one platform's delta to the latest saved state.
            let preparedCatalog = catalog
            var seed = initial
            if let catalog {
                seed.links["tmdb"] = catalog.work
                for item in catalog.seasons {
                    seed.ensureSeason(item.number,title:item.name)
                    if let index = seed.viewingUnits?.firstIndex(where:{ $0.season == item.number }) { seed.viewingUnits?[index].lastEpisode = item.count > 0 ? item.count : nil }
                }
            }
            let matchingSeed = seed
            var expectedStoredSnapshot = associationSnapshot(tracker.record(initial.work))
            var expectedStoredLinks = tracker.record(initial.work).links.mapValues(\.id)
            activeMatchingPlatforms = Set(requestedPlatforms)
            try await ConcurrentPlatformMatching.run(requestedPlatforms,operation:{ platform -> PlatformMatchingOutcome in
                guard matchingRevision == revision else { throw CancellationError() }
                return try await AutomaticPlatformMatching.match(seed:matchingSeed,origin:work,platform:platform,
                    catalog:preparedCatalog,replace:replace,selected:selected) { note in
                        if matchingRevision == revision && activeMatchingPlatforms.contains(platform) { matchNotes[platform.rawValue] = note }
                    }
            },consume:{ platform,outcome in
                try Task.checkCancellation()
                guard matchingRevision == revision else { throw CancellationError() }
                defer { if matchingRevision == revision { activeMatchingPlatforms.remove(platform) } }
                do {
                    let result = try outcome.get()
                    if case .unchanged(let note) = result { matchNotes[platform.rawValue] = note; return }
                    let stored = tracker.record(initial.work)
                    guard var draft = record, associationSnapshot(draft) == expectedSnapshot, draft.links.mapValues(\.id) == expectedLinks,
                          associationSnapshot(stored) == expectedStoredSnapshot, stored.links.mapValues(\.id) == expectedStoredLinks else {
                        throw APIError.message("关联已被修改，本次结果未覆盖新修改")
                    }
                    let applied = try result.applying(to:draft,platform:platform,catalog:preparedCatalog,replace:replace,reconsideredIDs:Set((selected ?? []).map(\.id)))
                    draft = applied.record
                    let matchedCount = applied.count, finalNote = applied.note
                    let previous = record
                    let priorStoredSnapshot = expectedStoredSnapshot, priorStoredLinks = expectedStoredLinks
                    record = draft
                    guard await persistAssociations(onStaged:{ saved in
                        expectedStoredSnapshot = associationSnapshot(saved); expectedStoredLinks = saved.links.mapValues(\.id)
                    }) else {
                        if matchingRevision == revision, record.map(associationSnapshot) == associationSnapshot(draft) {
                            record = previous
                            expectedStoredSnapshot = priorStoredSnapshot; expectedStoredLinks = priorStoredLinks
                        }
                        throw APIError.message("关联保存失败：" + (operationError ?? "磁盘写入失败"))
                    }
                    guard matchingRevision == revision else { throw CancellationError() }
                    if let saved = record { expectedSnapshot = associationSnapshot(saved); expectedLinks = saved.links.mapValues(\.id) }
                    count += matchedCount; savedPlatforms += 1
                    matchNotes[platform.rawValue] = finalNote
                    DiagnosticLog.shared.record("info",component:"association-save",message:"platform=\(platform.rawValue); saved=true; associations=\(matchedCount)")
                } catch {
                    try Task.checkCancellation()
                    guard matchingRevision == revision else { throw CancellationError() }
                    failedPlatforms += 1
                    matchNotes[platform.rawValue] = "已结束：" + error.localizedDescription
                    DiagnosticLog.shared.record("error",component:"association-save",message:"platform=\(platform.rawValue); saved=false; \(error.localizedDescription)")
                }
            })
            if let catalog, savedPlatforms > 0 {
                artwork.seasons = catalog.seasons.map { MediaSeason(number:$0.number,title:$0.name,episodeCount:$0.count) }
                episodeMetadata = [:]; artworkRevision = UUID()
            }
            associationNotice = "匹配已结束，已保存 \(count) 个关联。" + (failedPlatforms > 0 ? "\(failedPlatforms) 个平台未完成，原因见平台状态。" : "各平台结果见下方。")
        } catch {
            guard matchingRevision == revision else { return }
            let message = Task.isCancelled || error is CancellationError ? "已取消；此前平台已保存的关联保留" : "已结束：" + error.localizedDescription
            for platform in activeMatchingPlatforms { matchNotes[platform.rawValue] = message }
            associationNotice = message
        }
    }
    @discardableResult private func persistAssociations() async -> Bool {
        guard !busy else { return false }
        busy = true; defer { busy = false }
        return await persistAssociations(onStaged:nil)
    }
    @discardableResult private func persistAssociations(onStaged:((TrackingRecord) -> Void)?) async -> Bool {
        guard let record else { return false }
        guard await tracker.saveAssociations(record,onStaged:onStaged) else { operationError = tracker.message; return false }
        if dirty { updateDirtyState() }
        return true
    }
    private func updateUnit(_ change:(inout ViewingUnit)->Void) {
        guard let index = record?.viewingUnits?.firstIndex(where:{ $0.id == activeUnitID }) else { return }
        change(&record!.viewingUnits![index]); updateDirtyState()
    }
    private func selectUnit(_ id:String) { matchNotes = [:]; associationNotice = nil; activeUnitID = id; scoreText = (isTV ? unit?.score : record?.score).map { ($0 * 10).formatted(.number.locale(Locale(identifier:"en_US_POSIX"))) } ?? ""; if dirty { updateDirtyState() } }
    @discardableResult private func saveTitle() async -> Bool {
        guard titleText != displayed.title else { return true }
        guard !busy || matchingInProgress else { return false }
        let wasBusy = busy
        busy = true; defer { if !wasBusy { busy = false } }
        let success = await tracker.setTitle(titleText,for:record?.work ?? work)
        if !success { operationError = tracker.message }
        return success
    }
    private func requestClose() {
        if hasUnsavedChanges || matchingActive { closing = true }
        else if !busy {
            researchTitleTask?.cancel()
            translateOverviewTask?.cancel()
            close()
        }
    }
    private func stopMatchingForClose() {
        researchTitleTask?.cancel()
        translateOverviewTask?.cancel()
        if matchingInProgress { cancelAssociationMatching() }
        if resolvingTMDB { tmdbTask?.cancel(); tmdbRevision = UUID(); resolvingTMDB = false }
    }
    private func loadBookDetails() async {
        bookDetails = nil; bookError = nil; bookLoading = false
        guard let source = bookSource, let id = Int(source.remoteID) else { return }
        #if targetEnvironment(simulator) || DEBUG
        if DemoPreview.isActive, let fixture = DemoPreview.bookDetails(for:source) {
            bookDetails = fixture
            return
        }
        #endif
        bookLoading = true
        do {
            let details = try await AniListAPI.shared.bookDetails(id:id)
            try Task.checkCancellation()
            guard bookSource?.id == source.id else { return }
            bookDetails = details
            if !TranslationService.shared.canTranslate, Intelligence.shared.available {
                let translated = try await Intelligence.shared.translatedBook(details,work:displayed)
                try Task.checkCancellation()
                guard bookSource?.id == source.id else { return }
                bookDetails = translated
            }
            bookLoading = false
        } catch is CancellationError { }
        catch { if !Task.isCancelled { bookError = error.localizedDescription; bookLoading = false } }
    }
    private func removeFromLibrary(everywhere:Bool) {
        guard !busy, let saved = tracker.libraryRecord(for:record?.work ?? work) else { return }
        stopMatchingForClose()
        busy = true; operationError = nil
        Task {
            defer { busy = false }
            do {
                if everywhere { try await tracker.removeEverywhere(saved) }
                else {
                    tracker.message = nil; await tracker.deleteRecords([saved.id])
                    if let error = tracker.message { throw APIError.message(error) }
                }
                dirty = false; close()
            } catch { operationError = error.localizedDescription }
        }
    }
    private func close() {
        guard !dismissing else { return }
        dismissing = true
        onWillDismiss?(nil)
        if embedded { tracker.selected = nil } else { dismiss() }
    }
    private func updateDirtyState() {
        guard let record, let savedRecord else { return }
        dirty = record.hasTrackingChanges(from:savedRecord) || !scoreIsValid || !overallScoreIsValid
    }
    private func saveProgress(closeAfter:Bool = false) {
        guard scoreIsValid, overallScoreIsValid, scopeIsValid, let record, !busy || matchingInProgress else { return }
        let wasBusy = busy
        busy = true; operationError = nil
        Task {
            defer { if !wasBusy { busy = false } }
            let primary = LibraryIdentity.primarySource(for:record.work.kind)
            if record.work.source != primary && record.links[primary.rawValue] == nil && record.libraryException == nil { closeAfterAdmission = closeAfter; importing = true; return }
            let success = await tracker.saveProgressChanges(record,from:savedRecord ?? record,unitID:isTV && unit != nil ? activeUnitID : nil)
            operationError = tracker.message
            if success {
                self.record = tracker.libraryRecord(for:record.work) ?? record
                savedRecord = self.record
                dirty = false
                savedFeedback += 1
                if closeAfter { close() }
            }
        }
    }
    private func reloadSavedRecord() {
        defer { closeAfterAdmission = false }
        guard let saved = tracker.libraryRecord(for:work) else { return }
        record = saved; record?.prepareUnits()
        selectUnit(units.contains(where:{ $0.id == activeUnitID }) ? activeUnitID : units.first?.id ?? "")
        overallScoreText = saved.score.map { ($0 * 10).formatted(.number.locale(Locale(identifier:"en_US_POSIX"))) } ?? ""
        saveProgress(closeAfter:closeAfterAdmission)
    }
    private func prepare() async {
        let cached = tracker.record(work)
        if tracker.libraryRecord(for:work) != nil { record = cached }
        else if let target = cached.links["tmdb"], cached.work.kind != .manga {
            record = (try? LibraryIdentity.canonical(cached,using:target)) ?? cached
        } else { record = cached }
        record?.prepareUnits(); titleText = displayed.title
        if let current = record, !current.hasNoEntry(current.work.source), record?.links[current.work.source.rawValue] == nil { record?.links[record!.work.source.rawValue] = record?.work }
        selectUnit(units.first?.id ?? "")
        savedRecord = record
        overallScoreText = record?.score.map { ($0 * 10).formatted(.number.locale(Locale(identifier:"en_US_POSIX"))) } ?? ""
        dirty = false
        applySeasons(artwork.seasons)
        if record?.libraryException == "正在重新获取作品资料" { needsSourceRefresh = true; startTMDB(refreshSource:true) }
        else if work.kind != .manga { startTMDB() }
    }
    private func localizeDetails() async {
        do { try await Task.sleep(for:.milliseconds(260)) } catch { return }
        await tracker.localize(record?.work ?? work,includeAITitle:!TranslationService.shared.canTranslate)
        guard !Task.isCancelled else { return }
        if !TranslationService.shared.canTranslate, Intelligence.shared.available, !MediaLanguage.isChinese(displayed.overview), !displayed.overview.isEmpty {
            do { try await tracker.translateDescription(record?.work ?? work) } catch is CancellationError { } catch { operationError = "简介翻译失败，可稍后重试。" }
        }
    }
    private func loadArtwork() async {
        guard detailRequestsReady else { return }
        #if targetEnvironment(simulator) || DEBUG
        if DemoPreview.isActive, let fixture = DemoPreview.artwork(for:artworkSource) {
            artwork = fixture
            if record != nil, isTV {
                applySeasons(fixture.seasons)
                if unit == nil { selectUnit(units.first?.id ?? "") }
            }
            return
        }
        #endif
        artworkLoading = true; artworkError = nil
        defer { if !Task.isCancelled { artworkLoading = false } }
        do {
            let data = try await CatalogAPI.shared.artwork(artworkSource); try Task.checkCancellation(); artwork = data
            if record != nil, isTV {
                applySeasons(data.seasons)
                if unit == nil { selectUnit(units.first?.id ?? "") }
            }
        } catch is CancellationError { } catch { if !Task.isCancelled { artworkError = error.localizedDescription } }
    }
    private func loadEpisodes() async {
        guard detailRequestsReady, isTV, unit != nil else { return }
        #if targetEnvironment(simulator) || DEBUG
        if DemoPreview.isActive, let fixture = DemoPreview.episodes(for:artworkSource,season:season) {
            episodes = fixture
            if let autoNumber = DemoPreview.autoOpenEpisodeNumber, selectedEpisode == nil,
               let match = fixture.first(where:{ $0.number == autoNumber }) {
                try? await Task.sleep(for:.milliseconds(350))
                selectedEpisode = match
            }
            return
        }
        #endif
        episodesLoading = true; episodeError = nil; episodes = []
        defer { if !Task.isCancelled { episodesLoading = false } }
        do {
            var all: [MediaEpisode] = []
            for number in Array(Set(unit?.ranges.map(\.season) ?? [season])).sorted() {
                let key = "\(artworkSource.id):\(number)"
                let data: [MediaEpisode]
                if let cached = episodeMetadata[key] { data = cached }
                else { data = try await CatalogAPI.shared.episodes(artworkSource,season:number); try Task.checkCancellation(); episodeMetadata[key] = data }
                all += data.map { value in var row = value; row.season = number; return row }
            }
            episodes = all
            if let index = record?.viewingUnits?.firstIndex(where:{ $0.id == activeUnitID }), unit?.scopeConfirmed == true,
               let last = all.map(\.number).max(), last > 0 { record?.viewingUnits?[index].lastEpisode = last }
        } catch is CancellationError { } catch { if !Task.isCancelled { episodeError = error.localizedDescription } }
    }
    private func selectTMDB(_ selected:Work) {
        tmdbTask?.cancel(); tmdbRevision = UUID()
        let revision = tmdbRevision
        resolvingTMDB = true
        tmdbTask = Task {
            defer { if revision == tmdbRevision { resolvingTMDB = false } }
            do {
                let fresh = try await CatalogAPI.shared.tmdbDetails(id:Int(selected.remoteID) ?? 0,kind:selected.kind)
                try Task.checkCancellation(); guard revision == tmdbRevision else { return }
                await applyTMDB(fresh)
            } catch { if !Task.isCancelled && revision == tmdbRevision { operationError = error.localizedDescription } }
        }
    }
    private func applyTMDB(_ target:Work, automatic:Bool = false) async {
        guard var current = record else { return }
        let previous = current.work
        let previousTitle = displayed.title
        let revision = tmdbRevision
        _ = current.setPlatformAssociation(target)
        guard await tracker.saveAssociations(current,metadataRefresh:automatic,transferringManualTitleFrom:previous) else {
            operationError = tracker.message
            return
        }
        guard !Task.isCancelled, revision == tmdbRevision, let latest = record, latest.work.id == previous.id else { return }
        do {
            current = latest
            _ = current.setPlatformAssociation(target)
            current = try LibraryIdentity.canonical(current,using:target)
            if let savedRecord { self.savedRecord = try LibraryIdentity.canonical(savedRecord,using:target) }
            let preserveTitle = !titleText.isEmpty && titleText != previousTitle && titleText != displayed.title
            record = current
            if !preserveTitle { titleText = displayed.title }
            if previous.id != target.id {
                artwork = MediaArtwork(); episodes = []; episodeMetadata = [:]; artworkRevision = UUID()
            }
            if dirty { updateDirtyState() }
            operationError = nil
        } catch { operationError = error.localizedDescription }
    }
    private func startTMDB(forceAI:Bool = false,refreshSource:Bool = false) {
        guard record?.hasNoEntry(.tmdb) != true else { return }
        if !forceAI && !refreshSource, let target = record?.work.source == .tmdb ? record?.work : record?.links["tmdb"] {
            if record?.work.id != target.id {
                tmdbTask?.cancel(); tmdbRevision = UUID()
                let revision = tmdbRevision
                resolvingTMDB = true
                tmdbTask = Task {
                    defer { if revision == tmdbRevision { resolvingTMDB = false } }
                    await applyTMDB(target,automatic:true)
                }
            }
            return
        }
        tmdbTask?.cancel(); tmdbRevision = UUID()
        let revision = tmdbRevision
        resolvingTMDB = true
        tmdbTask = Task {
            defer { if revision == tmdbRevision { resolvingTMDB = false } }
            do {
                if refreshSource {
                    let fresh = try await CatalogAPI.shared.details(work)
                    try Task.checkCancellation(); guard revision == tmdbRevision else { return }
                    let old = record?.work ?? work
                    guard await tracker.refreshWorkMetadata(fresh,replacing:old) else { operationError = tracker.message; return }
                    try Task.checkCancellation(); guard revision == tmdbRevision else { return }
                    record?.work = fresh; record?.setPlatformAssociation(fresh)
                    savedRecord?.work = fresh; savedRecord?.setPlatformAssociation(fresh)
                    titleText = fresh.title; needsSourceRefresh = false
                    if dirty { updateDirtyState() }
                    artworkRevision = UUID()
                }
                guard work.kind != .manga else { return }
                let sourceReference = work.source != .tmdb ? record?.sourceRecords?[work.id]?.work ?? work : record?.sourceRecords?.values.sorted(by:{ $0.id < $1.id }).first(where:{ $0.work.source != .tmdb })?.work ?? work
                var reference = forceAI ? sourceReference : record?.work ?? work
                reference.title = tracker.display(reference).title
                let candidate = try await MediaSearch.shared.matchTMDB(reference,linked:record?.links["tmdb"],forceAI:forceAI)
                try Task.checkCancellation(); guard revision == tmdbRevision else { return }
                guard let candidate else { operationError = "未找到 TMDB 对应作品，可修改搜索词手动匹配。"; return }
                if forceAI { tmdbCandidate = candidate } else { await applyTMDB(candidate,automatic:true) }
            } catch { if !Task.isCancelled && revision == tmdbRevision { operationError = error.localizedDescription } }
        }
    }
    private func clearCache() async {
        guard !busy || matchingInProgress else { return }
        stopMatchingForClose()
        tmdbRevision = UUID()
        guard let current = record else { return }
        busy = true; defer { busy = false }
        let wasDirty = dirty
        let urls = artwork.images.map(\.url) + episodeMetadata.values.flatMap { $0.map(\.image) } + [current.work.image,current.work.backdrop ?? "",work.image] + current.links.values.map(\.image)
        do {
            var fresh = try await tracker.clearWorkCache(from:work,current:current.work)
            savedRecord = fresh
            if wasDirty {
                fresh.score = current.score; fresh.scoreCleared = current.scoreCleared
                fresh.progress = current.progress; fresh.status = current.status; fresh.volumes = current.volumes
                fresh.retainedSeasonTracking = current.viewingUnits?.map { value in
                    var item = ViewingUnit(id:value.id,title:"",season:value.season,scopeConfirmed:true)
                    item.score = value.score; item.progress = value.progress; item.watched = value.watched; item.status = value.status
                item.trackingMarked = value.trackingMarked; item.trackingUpdatedAt = value.trackingUpdatedAt
                    return item
                }
            }
            record = fresh; artwork = MediaArtwork(); episodes = []; episodeMetadata = [:]
            artworkError = nil; episodeError = nil; operationError = nil; matchNotes = [:]; associationNotice = nil
            activeUnitID = ""; hasChosenSeason = false; titleText = fresh.work.title; needsSourceRefresh = true
            if wasDirty { updateDirtyState() }
            refreshedRatings = []; ratingErrors = [:]
            cacheRevision = UUID(); artworkRevision = UUID()
            let revision = tmdbRevision
            Task {
                await CatalogAPI.shared.invalidateArtwork(current.relatedWorkIDs.union([work.id]))
                do { try await PosterCache.shared.remove(urls,owners:current.relatedWorkIDs.union([work.id])) }
                catch { if revision == tmdbRevision { operationError = error.localizedDescription } }
                guard revision == tmdbRevision else { return }
                startTMDB(refreshSource:true)
            }
        } catch { operationError = error.localizedDescription }
    }
    private func applySeasons(_ seasons:[MediaSeason]) {
        for season in seasons {
            record?.ensureSeason(season.number,title:season.title)
            savedRecord?.ensureSeason(season.number,title:season.title)
            if let count = season.episodeCount, count > 0, let index = record?.viewingUnits?.firstIndex(where:{ $0.season == season.number }) {
                record?.viewingUnits?[index].lastEpisode = count
                if let savedIndex = savedRecord?.viewingUnits?.firstIndex(where:{ $0.season == season.number }) { savedRecord?.viewingUnits?[savedIndex].lastEpisode = count }
            }
        }
        if (unit == nil || !hasChosenSeason), let first = units.first { selectUnit(first.id) }
    }
}

private struct WorkSheetStatusBanners: View {
    let operationError: String?
    let failedDeliveries: [Delivery]
    let onRetry: () -> Void
    var body: some View {
        if operationError != nil || !failedDeliveries.isEmpty {
            VStack(spacing:8) {
                if let error = operationError {
                    TQBanner(kind:.error,message:error)
                        .frame(maxWidth:.infinity,alignment:.leading)
                }
                if !failedDeliveries.isEmpty {
                    TQBanner(kind:.warning,message:"已保存，\(Set(failedDeliveries.map { $0.target.source }).count) 个平台同步失败",actionTitle:"重试",action:onRetry)
                }
            }
            .transition(.opacity.combined(with:.move(edge:.top)))
        }
    }
}

private struct WorkSheetPlatformRatingsPanel: View {
    let entries: [PlatformRatingEntry]
    let isTV: Bool
    let ratingErrors: [String:String]
    let ratingsLoading: Bool
    let theme: ArtworkTheme
    let onOpenAssociations: () -> Void
    let onRetryRatings: () -> Void
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            PlatformRatingLayout(spacing:8) {
                ForEach(entries) { entry in ratingLink(entry) }
            }
            if entries.isEmpty {
                Button(action:onOpenAssociations) {
                    Label("关联平台评分",systemImage:"link").font(.subheadline).frame(minHeight:44)
                }
            }
            let failures = entries.filter { ratingErrors[$0.id] != nil }
            if !failures.isEmpty {
                TQBanner(kind:.warning,message:"\(failures.count) 个条目评分刷新失败",actionTitle:"重试刷新",action:onRetryRatings)
                    .disabled(ratingsLoading)
                DisclosureGroup("查看失败详情") {
                    ForEach(failures) { entry in
                        Text("\(entry.target.source.title) · \(entry.scopeTitle)：\(ratingErrors[entry.id] ?? "")")
                            .font(.caption).foregroundStyle(theme.secondary.color)
                    }
                }.font(.footnote)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder private func ratingLink(_ entry:PlatformRatingEntry) -> some View {
        if let url = entry.target.catalogURL {
            Link(destination:url) { ratingLabel(entry) }
                .buttonStyle(.plain)
                .accessibilityLabel("\(entry.target.source.title)，\(entry.scopeTitle)，\(entry.target.title)，\(entry.target.publicRating.map { "平台均分 \(($0 * 10).formatted())，满分一百分" } ?? "暂无评分")")
                .accessibilityHint("打开对应平台条目")
        } else { ratingLabel(entry) }
    }
    private func ratingLabel(_ entry:PlatformRatingEntry) -> some View {
        HStack(spacing:5) {
            TQPlatformMark(platform:entry.target.source)
            Text(entry.target.source.title).font(.footnote).foregroundStyle(theme.secondary.color)
            Text(entry.target.publicRating.map { ($0 * 10).formatted(.number.precision(.fractionLength(0...1))) } ?? "—")
                .font(.headline).monospacedDigit()
            if isTV && entry.scope == .whole { Text("整部").font(.caption2) }
            if entry.target.catalogURL != nil { Image(systemName:"arrow.up.right").font(.caption2) }
        }
        .fixedSize(horizontal:false,vertical:true)
        .padding(.horizontal,9).padding(.vertical,6)
        .background(theme.raised.color,in:Capsule()).frame(minHeight:44)
        .contentShape(Capsule())
    }
}

private struct WorkSheetHeroMetaSection: View {
    let operationError: String?
    let failedDeliveries: [Delivery]
    let onRetryDeliveries: () -> Void
    let editingTitle: Bool
    @Binding var titleText: String
    let titleSaveDisabled: Bool
    let onSubmitTitle: () -> Void
    let onSaveTitle: () -> Void
    let showTMDBIdentity: Bool
    let resolvingTMDB: Bool
    let tmdbTarget: Work?
    let onStartTMDBAI: () -> Void
    let onOpenManualTMDB: () -> Void
    let bookDetails: BookDetails?
    let inLibrary: Bool
    let infuseEnabled: Bool
    let actionsDisabled: Bool
    let addDisabled: Bool
    let onRemoveLocal: () -> Void
    let onRemoveEverywhere: () -> Void
    let onAddToLibrary: () -> Void
    let onOpenInfuse: () -> Void
    let platformRatings: [PlatformRatingEntry]
    let isTV: Bool
    let ratingErrors: [String:String]
    let ratingsLoading: Bool
    let onOpenAssociations: () -> Void
    let onRetryRatings: () -> Void
    let theme: ArtworkTheme
    @Environment(\.horizontalSizeClass) private var detailSizeClass

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            WorkSheetStatusBanners(operationError:operationError,failedDeliveries:failedDeliveries,onRetry:onRetryDeliveries)
            if editingTitle {
                VStack(alignment:.leading,spacing:8) {
                    TextField("中文名",text:$titleText,axis:.vertical)
                        .lineLimit(1...5).padding(12)
                        .foregroundStyle(theme.primary.color)
                        .background(theme.raised.color,in:.rect(cornerRadius:12))
                        .overlay { RoundedRectangle(cornerRadius:12).strokeBorder(theme.secondary.color.opacity(0.4)) }
                        .accessibilityLabel("编辑中文名").onSubmit(onSubmitTitle)
                    Button("保存名称",action:onSaveTitle)
                        .font(.subheadline.weight(.semibold)).artworkContentPrimaryButton(theme)
                        .disabled(titleSaveDisabled)
                        .frame(maxWidth:.infinity,alignment:.trailing)
                }.tqCard(theme.card.color)
                .transition(.opacity.combined(with:.move(edge:.top)))
            }
            if showTMDBIdentity { tmdbIdentity }
            if let bookDetails {
                let authors = (bookDetails.staff?.edges ?? []).prefix(2).map { "\($0.node.displayName) · \($0.roleTitle)" }.joined(separator:" / ")
                if !authors.isEmpty { Text(authors).font(.subheadline).foregroundStyle(theme.secondary.color) }
                if !bookDetails.releaseStatus.isEmpty { Text(bookDetails.releaseStatus).font(.caption).foregroundStyle(theme.secondary.color) }
            }
            libraryActionRow
            WorkSheetPlatformRatingsPanel(entries:platformRatings,isTV:isTV,ratingErrors:ratingErrors,ratingsLoading:ratingsLoading,theme:theme,onOpenAssociations:onOpenAssociations,onRetryRatings:onRetryRatings)
        }
    }
    private var tmdbIdentity: some View {
        VStack(alignment:.leading,spacing:8) {
            if resolvingTMDB {
                HStack { ProgressView().controlSize(.small); Text("正在匹配 TMDB…") }
                tmdbMatchActions
            } else if let target = tmdbTarget {
                AdaptiveControls {
                    HStack { TQPlatformMark(platform:.tmdb); Text("TMDB · " + [target.title,target.year].filter { !$0.isEmpty }.joined(separator:" · ")).textSelection(.enabled) }
                    Menu("更改") { tmdbMatchActions }.frame(minHeight:44)
                }
            } else {
                TQBanner(kind:.info,message:"尚未关联 TMDB，关联后可读取季资料与剧照")
                AdaptiveControls { tmdbMatchActions }.artworkContentSecondaryButton(theme)
            }
        }.font(.footnote).foregroundStyle(theme.secondary.color)
    }
    @ViewBuilder private var tmdbMatchActions: some View {
        Button("AI 匹配 TMDB",systemImage:"sparkles",action:onStartTMDBAI).disabled(resolvingTMDB)
        Button("手动匹配 TMDB",systemImage:"magnifyingglass",action:onOpenManualTMDB)
    }
    private var libraryActionRow: some View {
        let buttonWidth: CGFloat? = detailSizeClass == .compact ? .infinity : nil
        return HStack(spacing:12) {
            if inLibrary {
                Menu {
                    Button("本地移除",role:.destructive,action:onRemoveLocal)
                    Button("全平台移除",role:.destructive,action:onRemoveEverywhere)
                } label: {
                    HStack(spacing:6) {
                        Label("已在资料库",systemImage:"checkmark.circle.fill")
                        Image(systemName:"chevron.down").font(.caption2)
                    }.font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.primary.color)
                    .padding(.horizontal,16)
                    .frame(maxWidth:buttonWidth,minHeight:44)
                    .background(theme.raised.color,in:Capsule())
                    .overlay { Capsule().strokeBorder(theme.secondary.color.opacity(0.22),lineWidth:0.5) }
                }.buttonStyle(.plain).disabled(actionsDisabled)
            } else {
                Button(action:onAddToLibrary) {
                    Label("添加到资料库",systemImage:"plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth:buttonWidth)
                }.artworkContentPrimaryButton(theme).disabled(addDisabled)
            }
            if infuseEnabled {
                let play = Button(action:onOpenInfuse) {
                    Label("在 Infuse 中打开",systemImage:"play.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth:buttonWidth)
                }
                if inLibrary { play.artworkContentPrimaryButton(theme) } else { play.artworkContentSecondaryButton(theme) }
            }
        }
    }
}

private struct WorkSheetRecordingCard: View {
    let kind: WorkKind
    let isTV: Bool
    let detailWidth: CGFloat
    let workTitle: String
    let unitTitle: String
    let seasonOverview: String?
    let seasonRatings: [PlatformRatingEntry]
    let ratingErrors: [String:String]
    let ratingsLoading: Bool
    let onOpenAssociations: () -> Void
    let onRetryRatings: () -> Void
    @Binding var status: String
    @Binding var score: String
    let scoreIsValid: Bool
    let unitHasScore: Bool
    let inheritedScore: Double?
    let onResetSeasonScore: () -> Void
    let hasUnit: Bool
    @Binding var unitProgress: Int
    let unitTotal: Int?
    let onCompleteSeason: (Int) -> Void
    @Binding var mangaProgress: Int
    @Binding var mangaVolumes: Int
    let theme: ArtworkTheme
    @Environment(\.dynamicTypeSize) private var detailTypeSize

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            if kind == .manga {
                Text("我的阅读").font(.headline)
                personalRating
                Divider()
            }
            if isTV {
                HStack {
                    Text(unitTitle).font(.headline)
                    Spacer()
                }
                if let overview = seasonOverview,
                   !overview.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                    TQTranslatedLongText(
                        sourceText:overview,
                        scope:"season_overview",
                        context:TranslationContext(workTitle:workTitle,kindLabel:"剧集"),
                        lineLimit:3,
                        ink:theme.secondary.color,
                        accent:theme.accent.color
                    )
                }
                WorkSheetPlatformRatingsPanel(entries:seasonRatings,isTV:true,ratingErrors:ratingErrors,ratingsLoading:ratingsLoading,theme:theme,onOpenAssociations:onOpenAssociations,onRetryRatings:onRetryRatings)
                Divider()
                if detailWidth >= 560 && !detailTypeSize.isAccessibilitySize {
                    HStack(alignment:.top,spacing:20) {
                        trackingStatusControl
                            .frame(maxWidth:.infinity,alignment:.leading)
                        Divider()
                        DetailControlRow { seasonRatingLabel } control: { seasonRatingControl }
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }
                    .fixedSize(horizontal:false,vertical:true)
                } else {
                    trackingStatusControl
                    DetailControlRow { seasonRatingLabel } control: { seasonRatingControl }
                }
                Divider()
            }
            if !isTV { trackingStatusControl }
            if isTV && hasUnit {
                TQCounter(title:"本季已看集数",value:$unitProgress,range:0...(unitTotal ?? 100000),unit:"集",total:unitTotal)
                if let total = unitTotal {
                    Button("本季看完",systemImage:"checkmark") { onCompleteSeason(total) }
                        .font(.subheadline.weight(.medium)).artworkContentSecondaryButton(theme).frame(maxWidth:.infinity,alignment:.trailing)
                }
            } else if kind == .manga {
                Divider()
                TQCounter(title:"已读话数",value:$mangaProgress,range:0...100000,unit:"话")
                TQCounter(title:"已读卷数",value:$mangaVolumes,range:0...10000,unit:"卷")
            }
        }.tqCard(theme.card.color)
    }
    private var personalRating: some View {
        VStack(alignment:.leading,spacing:8) {
            DetailControlRow {
                Text("我的评分").font(.headline)
            } control: {
                TQScoreField(text:$score,label:"我的评分")
            }
            if !scoreIsValid { Text("请输入大于 0、不超过 100 的评分。").font(.caption).foregroundStyle(.red) }
        }
    }
    private var seasonRatingControl: some View {
        VStack(alignment:.leading,spacing:8) {
            TQScoreField(text:$score,label:"本季评分",inheritsScore:!unitHasScore,inheritedScore:inheritedScore)
            if !scoreIsValid { Text("请输入大于 0、不超过 100 的评分。").font(.caption).foregroundStyle(.red) }
        }
    }
    private var seasonRatingLabel: some View {
        VStack(alignment:.leading,spacing:2) {
            Text("我的本季评分").font(.subheadline.weight(.medium))
            if unitHasScore {
                Button("恢复整部评分",action:onResetSeasonScore)
                    .font(.subheadline).frame(minHeight:44)
            } else {
                Text("继承整部评分")
                    .font(.caption).foregroundStyle(theme.secondary.color)
            }
        }
    }
    private var trackingStatusControl: some View {
        HStack(spacing:16) {
            Text("状态")
            Spacer(minLength:8)
            Menu {
                Picker("状态",selection:$status) {
                    ForEach(["计划中","进行中","已完成","已暂停","已放弃","重温中"],id:\.self) { StatusMenuLabel(status:$0).tag($0) }
                }
            } label: { HStack(spacing:4) { StatusBadge(text:status); Image(systemName:"chevron.down").font(.caption2) } }
            .frame(minHeight:44)
            .tint(StatusAppearance(status).ink(dark:theme.dark))
        }.font(.subheadline)
    }
}

private struct WorkSheetRatingSection: View {
    let isManga: Bool
    let isTV: Bool
    let disabled: Bool
    let theme: ArtworkTheme
    @Binding var overallScore: String
    let overallScoreIsValid: Bool
    @Binding var personalScore: String
    let scoreIsValid: Bool
    let recordingCard: WorkSheetRecordingCard

    var body: some View {
        if isManga {
            recordingCard.disabled(disabled)
        } else {
            VStack(alignment:.leading,spacing:16) {
                if isTV {
                    VStack(alignment:.leading,spacing:8) {
                        DetailControlRow {
                            VStack(alignment:.leading,spacing:4) {
                                Text("我的整部评分").font(.headline)
                                Text("各季默认继承此评分").font(.caption).foregroundStyle(theme.secondary.color)
                            }
                        } control: {
                            TQScoreField(text:$overallScore,label:"整部评分")
                        }
                        if !overallScoreIsValid { Text("请输入大于 0、不超过 100 的评分。").font(.caption).foregroundStyle(.red) }
                    }
                } else {
                    VStack(alignment:.leading,spacing:8) {
                        DetailControlRow {
                            Text("我的评分").font(.headline)
                        } control: {
                            TQScoreField(text:$personalScore,label:"我的评分")
                        }
                        if !scoreIsValid { Text("请输入大于 0、不超过 100 的评分。").font(.caption).foregroundStyle(.red) }
                    }
                }
            }
            .tqCard(theme.card.color)
            .disabled(disabled)
        }
    }
}

private struct WorkSheetSupplementarySection: View {
    let isManga: Bool
    let isTV: Bool
    let hasUnit: Bool
    let detailRequestsReady: Bool
    let artworkSource: Work
    let displayed: Work
    let bookOwner: String
    let bookDetails: BookDetails?
    let bookLoading: Bool
    let bookError: String?
    let onReloadBook: () -> Void
    let artworkLoading: Bool
    let artworkError: String?
    let onReloadArtwork: () -> Void
    let onOpenAssociations: () -> Void
    let recordingDisabled: Bool
    let recordingCard: WorkSheetRecordingCard
    let visibleEpisodes: [MediaEpisode]
    let episodesLoading: Bool
    let episodeError: String?
    let activeUnitID: String
    let unitScopeConfirmed: Bool
    let browserTransition: Namespace.ID
    let playEpisode: ((MediaEpisode) -> Void)?
    let onSelectEpisode: (MediaEpisode) -> Void
    let theme: ArtworkTheme

    var body: some View {
        Group {
            if isManga {
                if let bookDetails { BookDetailSections(details:bookDetails,owner:bookOwner,work:displayed) }
                if bookLoading { ProgressView("加载书籍资料…") }
                if let bookError {
                    Text(bookError).font(.caption).foregroundStyle(.red)
                    Button("重新加载书籍资料",action:onReloadBook)
                }
            } else if !isTV || hasUnit {
                recordingCard.disabled(recordingDisabled)
            } else if !artworkLoading {
                TQBanner(kind:.info,message:"关联 TMDB 作品以读取季资料",actionTitle:"前往平台关联",action:onOpenAssociations)
            }
            if isTV {
                VStack(alignment:.leading,spacing:12) {
                    TQSectionHeader("剧集",detail:visibleEpisodes.isEmpty ? nil : "\(visibleEpisodes.count) 集")
                    if episodesLoading { ProgressView("加载剧集…").frame(maxWidth:.infinity,minHeight:120) }
                    if let error = episodeError { TQBanner(kind:.warning,message:error) }
                    EpisodeStrip(episodes:visibleEpisodes,cacheOwner:artworkSource.id,workTitle:displayed.title,transitionNamespace:browserTransition,play:playEpisode,select:onSelectEpisode).id(activeUnitID)
                    if visibleEpisodes.isEmpty && !episodesLoading {
                        if unitScopeConfirmed { Text("暂无剧集资料").font(.caption).foregroundStyle(theme.secondary.color) }
                        else { TQBanner(kind:.info,message:"尚未确认季对应范围",actionTitle:"在平台关联中选择对应季",action:onOpenAssociations) }
                    }
                }
            }
            if !isManga && detailRequestsReady { ScreenCreditsSection(work:artworkSource).id(artworkSource.id) }
            if let error = artworkError { TQBanner(kind:.warning,message:error,actionTitle:"重新加载资料",action:onReloadArtwork) }
            if artworkLoading { ProgressView("加载作品资料…") }
        }
    }
}

/// Compare actual line-limited and full text at the same width and font.
struct ExpandableSynopsis: View {
    let text: String
    var lineLimit = 5
    var ink: Color = .secondary
    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var collapsedHeight: CGFloat = 0
    private var overflows: Bool { fullHeight > collapsedHeight + 1 }
    private var content: String { text.isEmpty ? "暂无简介" : text }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Text(content).font(.body).foregroundStyle(ink).lineLimit(expanded ? nil : lineLimit).textSelection(.enabled)
                .frame(maxWidth:.infinity,alignment:.leading)
                .background(alignment:.topLeading) {
                    Text(content).font(.body).lineLimit(lineLimit).frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                        .onGeometryChange(for:CGFloat.self,of:{ $0.size.height }) { value in
                            guard abs(collapsedHeight - value) > 0.5 else { return }
                            var transaction = Transaction(); transaction.disablesAnimations = true
                            withTransaction(transaction) { collapsedHeight = value }
                        }
                        .hidden().accessibilityHidden(true)
                }
                .background(alignment:.topLeading) {
                    Text(content).font(.body).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                        .onGeometryChange(for:CGFloat.self,of:{ $0.size.height }) { value in
                            guard abs(fullHeight - value) > 0.5 else { return }
                            var transaction = Transaction(); transaction.disablesAnimations = true
                            withTransaction(transaction) { fullHeight = value }
                        }
                        .hidden().accessibilityHidden(true)
                }
            if overflows { Button(expanded ? "收起" : "更多") { withAnimation(.snappy(duration:0.25)) { expanded.toggle() } }.frame(minWidth:44,minHeight:44) }
        }.onChange(of:text) { _,_ in expanded = false }
            .onChange(of:overflows) { _,value in if !value { expanded = false } }
    }
}

struct PlatformRatingLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let layout = arrangement(width:proposal.width ?? .infinity,subviews:subviews)
        return CGSize(width:proposal.width ?? layout.size.width,height:layout.size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrangement(width:bounds.width,subviews:subviews)
        for (index,subview) in subviews.enumerated() {
            let frame = layout.frames[index]
            subview.place(at:CGPoint(x:bounds.minX + frame.minX,y:bounds.minY + frame.minY),
                          anchor:.topLeading,proposal:ProposedViewSize(frame.size))
        }
    }

    private func arrangement(width: CGFloat, subviews: Subviews) -> (size:CGSize,frames:[CGRect]) {
        let width = max(0,width)
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var contentWidth: CGFloat = 0
        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let size = ideal.width <= width ? ideal : subview.sizeThatFits(ProposedViewSize(width:width,height:nil))
            if x > 0 && x + size.width > width {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            frames.append(CGRect(origin:CGPoint(x:x,y:y),size:size))
            contentWidth = max(contentWidth,x + size.width)
            rowHeight = max(rowHeight,size.height)
            x += size.width + spacing
        }
        return (CGSize(width:contentWidth,height:y + rowHeight),frames)
    }
}

struct DeliveryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(TrackingStore.self) private var tracker
    @State private var retrying = false
    private func retryAll() {
        Task { retrying = true; defer { retrying = false }; await tracker.retry() }
    }
    var body: some View {
        let jobs = tracker.deliveries
        List {
            let pending = jobs.filter(\.isPending).count
            if pending > 0 {
                TQBanner(kind:.warning,message:"\(pending) 项未完成",actionTitle:"全部重试",action:retryAll)
                    .disabled(retrying)
            }
            if jobs.isEmpty {
                ContentUnavailableView("暂无同步记录",systemImage:"clock.arrow.circlepath")
            }
            ForEach(jobs.reversed()) { job in
                DisclosureGroup {
                    Text(job.contents.isEmpty ? "旧版任务未保存字段快照" : job.contents)
                        .font(.subheadline).textSelection(.enabled)
                    Text("目标：\(job.target.source.title) · \(job.target.remoteID)").font(.caption).foregroundStyle(.secondary)
                    if let error = job.errorDetail ?? (job.isError ? job.state : nil) {
                        TQBanner(kind:.error,message:error)
                    }
                    ForEach(job.attempts ?? []) { attempt in
                        VStack(alignment:.leading,spacing:8) {
                            Text(attempt.date,format:.dateTime.year().month().day().hour().minute().second()).font(.caption).foregroundStyle(.secondary)
                            Text(attempt.contents).font(.caption).textSelection(.enabled)
                            ForEach(attempt.steps) { step in
                                Label("\(step.method) \(step.path)" + (step.status.map { " · HTTP \($0)" } ?? ""),systemImage:step.error == nil ? "checkmark.circle" : "exclamationmark.circle")
                                    .font(.caption).foregroundStyle(step.error == nil ? Color.secondary : .red)
                                if let body = step.requestBody { DisclosureGroup("提交内容") { Text(body).font(.caption.monospaced()).textSelection(.enabled) } }
                                if let error = step.error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
                            }
                            if let error = attempt.error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
                        }.padding(.vertical,8)
                    }
                    if job.isPending {
                        Button("重试此项") { Task { retrying = true; defer { retrying = false }; await tracker.retry(deliveryIDs:[job.id]) } }
                            .buttonStyle(.borderless).disabled(retrying)
                    }
                } label: {
                    VStack(alignment:.leading,spacing:6) {
                        Label(job.target.title,systemImage:job.isError ? "exclamationmark.circle.fill" : job.isPending ? "clock" : "checkmark.circle.fill").font(.headline)
                        Text("\(job.target.source.title) · \(job.state)").font(.subheadline).foregroundStyle(job.isError ? Color.red : .secondary)
                        Text(job.contents).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                        Text(job.date,format:.dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical,4)
                }.swipeActions {
                    if job.isPending { Button("重试") { Task { retrying = true; defer { retrying = false }; await tracker.retry(deliveryIDs:[job.id]) } }.disabled(retrying) }
                }
            }
        }.listStyle(.insetGrouped).toolbar {
            ToolbarItem(placement:.primaryAction) {
                Menu {
                    Button(retrying ? "正在重试…" : "重试未完成项",action:retryAll)
                        .disabled(retrying || !jobs.contains(where:{ $0.isPending }))
                    Button("清除错误计数") { Task { await tracker.clearDeliveryErrorCount() } }.disabled(tracker.deliveryErrorCount == 0)
                } label: { Image(systemName:"ellipsis").accessibilityLabel("同步记录操作") }
            }
        }.navigationTitle("同步记录").inlineNavigationTitle()
    }
}

private struct DetailControlRow<Label:View,Control:View>: View {
    @ViewBuilder var label: () -> Label
    @ViewBuilder var control: () -> Control
    var body: some View {
        ViewThatFits(in:.horizontal) {
            HStack(alignment:.center,spacing:20) {
                label().fixedSize(horizontal:true,vertical:false)
                Spacer(minLength:0)
                control().fixedSize(horizontal:true,vertical:false)
            }
            VStack(alignment:.leading,spacing:12) {
                label()
                control()
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}

// Attaches to the sheet's root PresentationHostingController (not a lazily created
// child presentationController) so both blocked-dismiss prompts and non-interactive
// backdrop/zoom dismissals are observed reliably without breaking SwiftUI.SheetBridge.
struct SheetDismissGuard: UIViewControllerRepresentable {
    var blocked: Bool = false
    var onAttempt: () -> Void = {}
    var onWillDismiss: ((UIViewController?) -> Void)? = nil
    var onCancelDismiss: (() -> Void)? = nil
    var onDidDismiss: (() -> Void)? = nil
    func makeUIViewController(context:Context) -> Controller { Controller() }
    func updateUIViewController(_ controller:Controller,context:Context) {
        let blockedChanged = controller.blocked != blocked
        controller.blocked = blocked
        controller.onAttempt = onAttempt
        controller.onWillDismiss = onWillDismiss
        controller.onCancelDismiss = onCancelDismiss
        controller.onDidDismiss = onDidDismiss
        if !controller.install() || blockedChanged {
            DispatchQueue.main.async { [weak controller] in _ = controller?.install() }
        }
    }
    static func dismantleUIViewController(_ controller:Controller, coordinator:()) {
        controller.uninstall()
    }
    final class Controller: UIViewController, UISheetPresentationControllerDelegate {
        var blocked = false
        var onAttempt: (() -> Void)?
        var onWillDismiss: ((UIViewController?) -> Void)?
        var onCancelDismiss: (() -> Void)?
        var onDidDismiss: (() -> Void)?
        weak var previousDelegate: UIAdaptivePresentationControllerDelegate?
        weak var installedPresentation: UIPresentationController?
        weak var installedSheet: UIViewController?
        private var dismissalNotified = false

        override func loadView() {
            let view = UIView()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
            self.view = view
        }
        override func didMove(toParent parent:UIViewController?) { super.didMove(toParent:parent); _ = install() }
        override func viewWillAppear(_ animated:Bool) {
            super.viewWillAppear(animated)
            dismissalNotified = false
        }
        override func viewDidAppear(_ animated:Bool) { super.viewDidAppear(animated); _ = install() }
        override func viewWillDisappear(_ animated:Bool) {
            super.viewWillDisappear(animated)
            let sheet = installedPresentation?.presentedViewController ?? installedSheet
            guard let sheet, sheet.isBeingDismissed else { return }
            let coordinator = sheet.transitionCoordinator ?? transitionCoordinator
            if let coordinator, coordinator.isInteractive {
                coordinator.notifyWhenInteractionChanges { [weak self, weak sheet] context in
                    guard let self else { return }
                    if context.isCancelled {
                        self.notifyDismissalCancelled()
                    } else {
                        self.notifyDismissalCommitted(presenter:sheet?.presentingViewController)
                    }
                }
            } else {
                notifyDismissalCommitted(presenter:sheet.presentingViewController)
            }
            coordinator?.animate(alongsideTransition:nil) { [weak self] context in
                if context.isCancelled { self?.notifyDismissalCancelled() }
            }
        }

        private func notifyDismissalCommitted(presenter:UIViewController?) {
            guard !dismissalNotified else { return }
            dismissalNotified = true
            onWillDismiss?(presenter)
        }
        private func notifyDismissalCancelled() {
            let wasNotified = dismissalNotified
            dismissalNotified = false
            if wasNotified { onCancelDismiss?() }
        }

        @discardableResult func install() -> Bool {
            var root: UIViewController = self
            while let parent = root.parent { root = parent }
            guard root.presentingViewController != nil, let presentation = root.presentationController else {
                return false
            }
            let presented = presentation.presentedViewController
            installedSheet = presented
            if presentation.delegate !== self {
                previousDelegate = presentation.delegate
                presentation.delegate = self
                installedPresentation = presentation
            }
            if presented.isModalInPresentation != blocked {
                presented.isModalInPresentation = blocked
            }
            return true
        }
        func uninstall() {
            if let presentation = installedPresentation, presentation.delegate === self {
                presentation.delegate = previousDelegate
            }
            installedPresentation = nil
            installedSheet = nil
        }

        override func responds(to aSelector:Selector!) -> Bool {
            if super.responds(to:aSelector) { return true }
            return (previousDelegate as? NSObjectProtocol)?.responds(to:aSelector) ?? false
        }
        override func forwardingTarget(for aSelector:Selector!) -> Any? {
            if let previousDelegate, (previousDelegate as AnyObject).responds(to:aSelector) {
                return previousDelegate
            }
            return super.forwardingTarget(for:aSelector)
        }

        func presentationControllerShouldDismiss(_ presentationController:UIPresentationController) -> Bool {
            if blocked { return false }
            return previousDelegate?.presentationControllerShouldDismiss?(presentationController) ?? true
        }
        func presentationControllerDidAttemptToDismiss(_ presentationController:UIPresentationController) {
            onAttempt?()
            previousDelegate?.presentationControllerDidAttemptToDismiss?(presentationController)
        }
        func presentationControllerWillDismiss(_ presentationController:UIPresentationController) {
            if !(presentationController.presentedViewController.transitionCoordinator?.isInteractive ?? false) {
                notifyDismissalCommitted(presenter:presentationController.presentingViewController)
            }
            previousDelegate?.presentationControllerWillDismiss?(presentationController)
        }
        func presentationControllerDidDismiss(_ presentationController:UIPresentationController) {
            onDidDismiss?()
            previousDelegate?.presentationControllerDidDismiss?(presentationController)
        }
    }
}
