import SwiftUI

struct LibraryImportBatch: Identifiable {
    let id = UUID()
    let records: [TrackingRecord]
}

struct LibraryImportView: View {
    @State private var importWidth: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    private var sideBySide: Bool { importWidth >= 620 && !typeSize.isAccessibilitySize }
    let records: [TrackingRecord]
    var synchronize = false
    var showsCompletion = true
    @Environment(TrackingStore.self) private var tracker
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var selected: Work?
    @State private var candidates: [Work] = []
    @State private var busy = false
    @State private var writing = false
    @State private var error: String?
    @State private var manual = false
    @State private var imported = 0
    @State private var deleting = false
    @State private var stopped = false
    @State private var suggestionRevision = UUID()
    @State private var suggestionTask: Task<Void,Never>?
    @State private var matchNotes: [String:String] = [:]
    @State private var matchingPlatforms = Set<Catalog>()
    @State private var matching = false
    @State private var matchingRevision = UUID()
    @State private var matchingWork: Work?
    @State private var confirmStop = false
    @State private var progressPlatform: Catalog?
    @Namespace private var matchTransition
    private var matchPlatforms: [Catalog] {
        Catalog.allCases.filter { current?.work.kind != .manga || ![.tmdb,.trakt].contains($0) }
    }
    private var current: TrackingRecord? { records.indices.contains(index) ? records[index] : nil }
    private var updating: Bool { current.map { tracker.isInLibrary($0.work) } ?? false }
    var body: some View {
        NavigationStack {
            Group {
                if let record = current {
                    let rowIndex = index
                    let candidate = selected
                    VStack(spacing:0) {
                        importProgressHeader
                        ScrollView {
                            let layout = sideBySide
                                ? AnyLayout(HStackLayout(alignment:.top,spacing:16))
                                : AnyLayout(VStackLayout(alignment:.leading,spacing:12))
                            layout {
                                VStack(alignment:.leading,spacing:12) {
                                    HStack {
                                        Text("平台记录").font(.headline)
                                        Spacer()
                                        Menu {
                                            Button("删除来源记录",role:.destructive) { deleting = true }
                                                .disabled(busy || matching || writing)
                                        } label: {
                                            Image(systemName:"ellipsis").frame(width:32,height:32)
                                        }.accessibilityLabel("平台记录操作")
                                    }
                                    comparison(record.work)
                                    Divider()
                                    HStack(spacing:8) {
                                        StatusBadge(text:record.status)
                                        Text("\(record.progress) \(record.work.kind == .manga ? "话" : "集")" + (record.score.map { " · 我的评分 \(($0 * 10).formatted())" } ?? ""))
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                }.tqCard(Color(.secondarySystemGroupedBackground))
                                VStack(alignment:.leading,spacing:12) {
                                    Text(record.work.kind == .manga ? "AniList 对应作品" : "TMDB 对应作品")
                                        .font(.headline).frame(minHeight:32,alignment:.leading)
                                    if busy {
                                        ProgressView("查找对应作品…").frame(maxWidth:.infinity,minHeight:88)
                                    } else if let selected {
                                        comparison(selected)
                                    } else {
                                        Label("尚未选择对应作品",systemImage:"rectangle.stack.badge.questionmark")
                                            .font(.subheadline).foregroundStyle(.secondary)
                                            .frame(maxWidth:.infinity,minHeight:72)
                                            .background(.quaternary.opacity(0.45),in:.rect(cornerRadius:12))
                                    }
                                    HStack(spacing:8) {
                                        Button("AI 匹配",systemImage:"sparkles") {
                                            suggestionTask?.cancel()
                                            suggestionTask = Task { await suggest(record,forceAI:true) }
                                        }
                                        Button("手动匹配",systemImage:"magnifyingglass") { manual = true }
                                    }.font(.subheadline).buttonStyle(.bordered).buttonBorderShape(.capsule).disabled(busy || matching || writing)
                                    if selected == nil {
                                        Button("直接添加来源条目") { accept(exception:true) }
                                            .font(.subheadline).disabled(busy || matching || writing)
                                    }
                                    if let error { TQBanner(kind:.warning,message:error) }
                                }.tqCard(Color(.secondarySystemGroupedBackground))
                            }.padding(16)
                        }
                        .background(Color(.systemGroupedBackground))
                        .safeAreaInset(edge:.bottom,spacing:0) { importControls }
                        .scrollEdgeEffectStyle(.soft,for:.bottom)
                        .id(index)
                    }
                    .onGeometryChange(for:CGFloat.self,of:{ $0.size.width },action:{ importWidth = $0 })
                    .task(id:"\(rowIndex):\(candidate?.id ?? "")") {
                        guard let candidate, rowIndex == index, candidate.id == selected?.id, !stopped, !Task.isCancelled else { return }
                        await matchPlatformsAutomatically(record,primary:candidate)
                    }
                    .task(id:rowIndex) {
                        guard rowIndex == index else { return }
                        await suggest(record)
                    }
                    .sheet(isPresented:$manual) {
                        MatchPickerView(work:record.work,platform:LibraryIdentity.primarySource(for:record.work.kind),initial:selected) { selected = $0; error = nil }
                    }
                } else if showsCompletion {
                    ContentUnavailableView { Label("导入完成",systemImage:"checkmark.circle") } description: { Text("已处理 \(imported) 部作品。") } actions: { Button("完成") { dismiss() }.buttonStyle(.glassProminent) }
                } else {
                    Color.clear.task { dismiss() }
                }
            }
            .navigationSubtitle(current == nil ? "已导入 \(imported) 部" : "第 \(index+1) / \(records.count) 部 · 已导入 \(imported) 部")
            .navigationTitle("导入资料库").inlineNavigationTitle()
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("停止导入") { if matching { confirmStop = true } else { stopImport() } }.disabled(writing) } }
        }.frame(idealWidth:740,idealHeight:600).presentationDetents([.large]).presentationSizing(.fitted)
        .interactiveDismissDisabled(matching || writing)
        .confirmationDialog("停止导入和进行中的匹配？",isPresented:$confirmStop,titleVisibility:.visible) {
            Button("停止",role:.destructive) { stopImport() }
            Button("继续匹配",role:.cancel) { }
        } message: { Text("已经保存的平台关联会保留。") }
        .sheet(item:$matchingWork) { target in
            WorkSheet(work:target,initialSection:"平台关联",observesAssociationUpdates:true)
                .frame(idealWidth:700,idealHeight:1100).presentationSizing(.fitted).presentationDetents([.large])
                .navigationTransition(.zoom(sourceID:"import-match",in:matchTransition))
        }
        .onDisappear { stopped = true; cancelCurrentMatch() }
        .confirmationDialog("删除此作品的来源平台记录？",isPresented:$deleting,titleVisibility:.visible) {
            Button("删除片单、观看记录与评分",role:.destructive) {
                guard let record = current, !busy, !matching, !writing else { return }
                writing = true
                Task {
                    defer { writing = false }
                    do { try await tracker.deleteSourceRecord(record); if !stopped { advance() } }
                    catch { self.error = error.localizedDescription }
                }
            }
        } message: { Text("将从 \(current?.work.source.title ?? "") 删除该作品。已导入的其他作品会保留。") }
    }
    private var importProgressHeader: some View {
        VStack(spacing:8) {
            ProgressView(value:Double(index),total:Double(max(1,records.count)))
            ScrollView(.horizontal) { HStack(spacing:8) {
                ForEach(matchPlatforms) { platform in
                    let saved = selected.map { tracker.record($0) }
                    let ids = Set((saved?.platformLinks ?? []).filter { $0.target.source == platform }.map { $0.target.id }
                        + [saved?.links[platform.rawValue]?.id].compactMap { $0 })
                    let active = matchingPlatforms.contains(platform) || (busy && platform == current.map({ LibraryIdentity.primarySource(for:$0.work.kind) }))
                    let noEntry = saved?.hasNoEntry(platform) == true
                    let note = matchNotes[platform.rawValue] ?? ""
                    let partial = !active && saved?.hasPartialEpisodeMapping(platform) == true
                    let failed = !active && !partial && (note.contains("失败") || note.contains("未确认") || note.contains("未完成"))
                    Button { progressPlatform = platform } label: {
                        HStack(spacing:4) {
                            TQPlatformMark(platform:platform)
                            Text(platform == .mal ? "MAL" : platform.title).font(.subheadline)
                            if active { ProgressView().controlSize(.mini) }
                            else {
                                Image(systemName:partial ? "circle.lefthalf.filled" : failed ? "exclamationmark.circle" : noEntry ? "minus.circle" : ids.isEmpty ? "circle.dotted" : "checkmark.circle.fill")
                                    .foregroundStyle(partial ? Color.yellow : failed ? Color.orange : ids.isEmpty ? .secondary : .green)
                            }
                            if !ids.isEmpty { Text("\(ids.count)").font(.footnote.monospacedDigit()) }
                        }
                        .padding(.horizontal,12).frame(minHeight:36)
                        .background(Color(.secondarySystemGroupedBackground),in:Capsule())
                        .overlay { Capsule().strokeBorder(.primary.opacity(0.08),lineWidth:0.5) }
                        .frame(minHeight:44).contentShape(.rect)
                    }.buttonStyle(.plain)
                        .accessibilityLabel("\(platform.title)，已匹配 \(ids.count) 个条目，\(partial ? "部分集匹配" : note)")
                }
                Button { matchingWork = selected } label: {
                    Label("平台关联",systemImage:"arrow.up.forward.app")
                        .font(.system(size:16,weight:.medium))
                        .frame(minHeight:44).contentShape(.rect)
                }.buttonStyle(.plain).foregroundStyle(Color.accentColor).disabled(selected == nil)
                    .accessibilityLabel("打开作品的平台关联")
                    .matchedTransitionSource(id:"import-match",in:matchTransition)
            } }.horizontalShelfScrolling()
        }.padding(.horizontal,16).padding(.top,4).padding(.bottom,10)
            .background(Color(.systemGroupedBackground))
            .overlay(alignment:.bottom) { Divider() }
            .popover(item:$progressPlatform) { platform in
                VStack(alignment:.leading,spacing:10) {
                    Text(platform.title).font(.headline)
                    let saved = selected.map { tracker.record($0) }
                    let linked = (saved?.platformLinks ?? []).filter { $0.target.source == platform }.map { $0.target.id }
                    let count = Set(linked + [saved?.links[platform.rawValue]?.id].compactMap { $0 }).count
                    Text(compactMatchStatus(matchNotes[platform.rawValue] ?? "",active:matchingPlatforms.contains(platform),
                                            noEntry:saved?.hasNoEntry(platform) == true,count:count,partial:saved?.hasPartialEpisodeMapping(platform) == true))
                        .font(.subheadline)
                    Text(matchNotes[platform.rawValue] ?? (selected == nil ? "等待主作品匹配" : "当前关联数量见平台状态栏"))
                        .font(.callout).fixedSize(horizontal:false,vertical:true)
                }.padding(20).frame(idealWidth:320)
                    .presentationCompactAdaptation(.popover)
            }
    }
    private func compactMatchStatus(_ note:String,active:Bool,noEntry:Bool,count:Int,partial:Bool) -> String {
        if noEntry { return "无条目" }
        if active {
            let stage = note.contains("最终") ? "最终复核" : note.contains("搜索") ? "搜索中" : note.contains("详情") || note.contains("资料") ? "补充资料" : note.contains("集对应") ? "集对应" : "匹配中"
            if let range = note.range(of:#"第\s*\d+\s*/\s*\d+\s*轮"#,options:.regularExpression) {
                return stage + "\n" + note[range]
            }
            return stage
        }
        if partial { return "部分集匹配" }
        if note.contains("失败") || note.contains("未完成") { return "匹配失败" }
        if note.contains("未确认") { return "未确认" }
        return count > 0 ? "已关联" : note.isEmpty ? "等待匹配" : "未关联"
    }
    private func importRecord(_ source:TrackingRecord,primary:Work) -> TrackingRecord {
        guard selected?.id == primary.id else { return source }
        var result = source
        let saved = tracker.record(primary)
        result.links.merge(saved.links) { _,new in new }
        result.platformLinks = saved.platformLinks
        result.noEntryPlatforms = saved.noEntryPlatforms
        result.viewingUnits = saved.viewingUnits
        return result
    }
    private func matchPlatformsAutomatically(_ source:TrackingRecord,primary:Work) async {
        let revision = UUID()
        matchingRevision = revision
        matching = true; matchNotes = [:]
        let platforms = matchPlatforms.filter { $0 != .tmdb }
        matchingPlatforms = Set(platforms)
        defer {
            if matchingRevision == revision { matching = false; matchingPlatforms = [] }
        }
        func checkCurrent() throws {
            try Task.checkCancellation()
            guard matchingRevision == revision, !stopped else { throw CancellationError() }
        }
        do {
            try checkCurrent()
            var seed = try LibraryIdentity.canonical(importRecord(source,primary:primary),using:primary)
            if tracker.isInLibrary(primary) { seed = tracker.record(primary) }
            guard await tracker.saveAssociations(seed) else { throw APIError.message(tracker.message ?? "关联保存失败") }
            try checkCurrent()
            seed = tracker.record(primary)
            let catalog = primary.kind == .tv ? try await CatalogAPI.shared.matchingCatalog(primary) : nil
            try checkCurrent()
            if let catalog { seed.links["tmdb"] = catalog.work }
            let initial = seed
            let requested = platforms.filter { seed.shouldAttemptMatching($0) }
            matchingPlatforms = Set(requested)
            try await AIRequestDeadline.run(seconds:1800) {
                try await ConcurrentPlatformMatching.run(requested,operation:{ platform in
                    try await AutomaticPlatformMatching.match(seed:initial,origin:source.work,platform:platform,catalog:catalog) { note in
                        if matchingRevision == revision, !Task.isCancelled { matchNotes[platform.rawValue] = note }
                    }
                },consume:{ platform,outcome in
                    try checkCurrent()
                    defer { if matchingRevision == revision { matchingPlatforms.remove(platform) } }
                    do {
                        let result = try outcome.get()
                        let latest = tracker.record(primary)
                        // Manual edits from the opened detail sheet take precedence.
                        guard platformSnapshot(latest,platform) == platformSnapshot(initial,platform),
                              latest.links["tmdb"]?.id == initial.links["tmdb"]?.id else {
                            matchNotes[platform.rawValue] = "已保留用户更新的关联"; return
                        }
                        let applied = try result.applying(to:latest,platform:platform,catalog:catalog,replace:false)
                        guard await tracker.saveAssociations(applied.record) else { throw APIError.message(tracker.message ?? "关联保存失败") }
                        try checkCurrent()
                        matchNotes[platform.rawValue] = applied.note
                    } catch {
                        try checkCurrent()
                        matchNotes[platform.rawValue] = "匹配失败：" + error.localizedDescription
                    }
                })
            }
        } catch is CancellationError { }
        catch {
            if matchingRevision == revision, !Task.isCancelled {
                for platform in matchingPlatforms { matchNotes[platform.rawValue] = "匹配失败：" + error.localizedDescription }
            }
        }
    }
    private func platformSnapshot(_ record:TrackingRecord,_ platform:Catalog) -> String {
        let links = (record.platformLinks ?? []).filter { $0.target.source == platform }
        return links.map { "\($0.id)|\($0.scope.rawValue)|\($0.season)|\($0.mapping?.revision.uuidString ?? "legacy")" }.sorted().joined(separator:";")
            + (record.links[platform.rawValue]?.id ?? "") + String(record.hasNoEntry(platform))
    }
    private var importControls: some View {
        GlassEffectContainer(spacing:12) {
            HStack(spacing:12) {
                Button { if !writing { advance() } } label: {
                    Text("跳过").frame(minWidth:88,minHeight:44)
                }.buttonStyle(.glass).disabled(writing)
                Button { accept(exception:false) } label: {
                    Text(index == records.count-1 ? (updating ? "更新并完成" : "添加并完成") : (updating ? "更新并继续" : "添加并继续"))
                        .frame(maxWidth:.infinity,minHeight:44)
                }.buttonStyle(.glassProminent).disabled(selected == nil || busy || matching || writing)
            }
        }
        .padding(.horizontal,16).padding(.vertical,10)
    }
    private func comparison(_ work:Work) -> some View {
        HStack(alignment:.top,spacing:16) {
            Poster(work:work).frame(width:72,height:108)
            VStack(alignment:.leading,spacing:6) {
                Text(work.title).font(.headline)
                if work.original != work.title { Text(work.original).font(.caption).foregroundStyle(.secondary) }
                Text([work.source.title,work.typeTitle,work.year].filter { !$0.isEmpty }.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary)
                if let url = URL(string:work.url) { Link("查看平台详情",destination:url).font(.caption) }
            }
        }
    }
    private func suggest(_ record:TrackingRecord,forceAI:Bool = false) async {
        guard !stopped, !Task.isCancelled, record.id == current?.id else { return }
        let revision = UUID(); suggestionRevision = revision
        busy = true; selected = nil; error = nil; candidates = []
        defer { if suggestionRevision == revision { busy = false } }
        let primary = LibraryIdentity.primarySource(for:record.work.kind)
        do {
            if primary == .tmdb {
                var reference = record.work; reference.title = tracker.display(record.work).title
                let candidate = try await MediaSearch.shared.matchTMDB(reference,linked:tracker.record(record.work).links[primary.rawValue] ?? record.links[primary.rawValue],forceAI:forceAI)
                try Task.checkCancellation()
                guard !stopped, revision == suggestionRevision else { return }
                selected = candidate
                if selected == nil { error = "未找到对应作品，可手动匹配。" }
            } else {
                let reference = tracker.display(record.work)
                let candidate = try await MediaSearch.shared.matchSinglePlatform(reference,platform:primary,origin:reference)
                try Task.checkCancellation()
                guard !stopped, revision == suggestionRevision else { return }
                selected = candidate
                if selected == nil { error = "未找到对应作品，可手动匹配。" }
            }
        } catch is CancellationError { }
        catch { if revision == suggestionRevision && !stopped { self.error = error.localizedDescription } }
    }
    private func cancelCurrentMatch() {
        suggestionTask?.cancel()
        suggestionTask = nil
        suggestionRevision = UUID()
        matchingRevision = UUID()
        busy = false; matching = false; matchingPlatforms = []
    }
    private func stopImport() {
        stopped = true
        cancelCurrentMatch()
        dismiss()
    }
    private func advance() {
        cancelCurrentMatch()
        selected = nil; matchNotes = [:]; error = nil; progressPlatform = nil
        index += 1
    }
    private func accept(exception:Bool) {
        guard !busy, !matching, !writing, !stopped, let record = current, let primary = exception ? record.work : selected else { return }
        writing = true
        Task {
            defer { writing = false }
            do {
                guard !stopped else { return }
                if var saved = tracker.libraryRecord(for:record.work) {
                    saved.links[primary.source.rawValue] = primary
                    guard await tracker.saveAssociations(saved) else { throw APIError.message(tracker.message ?? "保存失败") }
                    imported += 1; advance(); return
                }
                if synchronize {
                    let canonical = try LibraryIdentity.canonical(importRecord(record,primary:primary),using:primary,exception:exception)
                    guard await tracker.save(canonical,synchronize:true) else { error = tracker.message; return }
                } else { try await tracker.admit(importRecord(record,primary:primary),using:primary,exception:exception) }
                imported += 1
                if !showsCompletion { dismiss() }
                else { advance() }
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct WorkShelf: View {
    @Environment(\.tqLayoutTier) private var tier
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var works: [Work]
    @ScaledMetric(relativeTo:.subheadline) private var captionHeight: CGFloat = 62
    @AppStorage("shelf.cardWidth") private var preferredWidth: Double = 148
    @GestureState private var pinchWidth: CGFloat?
    @State private var isPinching = false
    @State private var suppressTapUntil = Date.distantPast
    @Environment(\.workTransition) private var transition
    @State private var shelfID = UUID()
    @State private var availableWidth: CGFloat = 0
    private var columnCount: Int {
        max(1,Int((availableWidth + TQ.Spacing.cardSpacing) / (liveWidth + TQ.Spacing.cardSpacing)))
    }
    private var cardWidth: CGFloat {
        guard availableWidth > 0 else { return liveWidth }
        return (availableWidth - CGFloat(columnCount - 1) * TQ.Spacing.cardSpacing) / CGFloat(columnCount)
    }
    private var liveWidth: CGFloat { pinchWidth ?? clampedWidth(preferredWidth) }
    private func clampedWidth(_ width:CGFloat) -> CGFloat { min(320,max(88,width)) }
    var personal = false
    var recent = false
    var platformRecords: [String:TrackingRecord]? = nil
    var collectionIDs: Set<String> = []
    var horizontal = false
    var selecting = false
    var selectedIDs: Set<String> = []
    var onToggle: ((Work) -> Void)? = nil
    var onSelect: ((Work) -> Void)? = nil
    var onDelete: ((Work) -> Void)? = nil
    @Environment(TrackingStore.self) private var tracker
    var body: some View {
        let width = cardWidth
        let columns = columnCount
        return Group {
            if horizontal {
                ScrollView(.horizontal) {
                    LazyHStack(alignment:.top,spacing:TQ.Spacing.cardSpacing) {
                        ForEach(works) { work in card(work,width:width) }
                    }.scrollTargetLayout().singleFingerScrollPan()
                }
                .scrollDisabled(isPinching)
                .horizontalShelfScrolling().scrollTargetBehavior(.viewAligned)
            } else {
                // Explicit rows avoid retaining adaptive grid geometry when a pinch changes the column count.
                LazyVStack(alignment:.leading,spacing:tier == .compact ? 24 : 28) {
                    ForEach(0..<((works.count + columns - 1) / columns),id:\.self) { row in
                        let start = row * columns
                        HStack(alignment:.top,spacing:TQ.Spacing.cardSpacing) {
                            ForEach(works[start..<min(start + columns,works.count)]) { work in card(work,width:width) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .onGeometryChange(for:CGFloat.self,of:{ $0.size.width }) { availableWidth = $0 }
        .highPriorityGesture(MagnifyGesture()
            .updating($pinchWidth) { value,state,transaction in
                transaction.disablesAnimations = true
                state = clampedWidth(preferredWidth * value.magnification)
            }
            .onChanged { _ in
                if !isPinching { isPinching = true }
                suppressTapUntil = Date().addingTimeInterval(0.45)
            }
            .onEnded { value in
                isPinching = false
                suppressTapUntil = Date().addingTimeInterval(0.35)
                withAnimation(reduceMotion ? nil : .snappy(duration:0.22)) {
                    preferredWidth = clampedWidth(preferredWidth * value.magnification)
                }
            })
        .onChange(of:pinchWidth == nil) { _,ended in
            if ended && isPinching {
                isPinching = false
                suppressTapUntil = Date().addingTimeInterval(0.35)
            }
        }
        #if targetEnvironment(macCatalyst)
        .toolbar { ToolbarItem(placement:.secondaryAction) {
            ControlGroup {
                Button { preferredWidth = max(88,preferredWidth - 24) } label: { Image(systemName:"minus.magnifyingglass") }
                    .accessibilityLabel("缩小封面").disabled(preferredWidth <= 88)
                Button { preferredWidth = min(320,preferredWidth + 24) } label: { Image(systemName:"plus.magnifyingglass") }
                    .accessibilityLabel("放大封面").disabled(preferredWidth >= 320)
            }
        } }
        #endif
        .accessibilityAction(named:"放大封面") { preferredWidth = min(320,preferredWidth + 24) }
        .accessibilityAction(named:"缩小封面") { preferredWidth = max(88,preferredWidth - 24) }
    }
    private func open(_ work:Work) {
        transition?.open(work,"\(recent ? "recent:" : "")\(shelfID):\(work.id)")
        if transition == nil { tracker.selected = work }
    }
    private func card(_ work:Work,width:CGFloat) -> some View {
        let display = platformRecords == nil ? tracker.display(work) : tracker.platformDisplay(work)
        let title = display.title + (collectionIDs.contains(work.id) ? "（合集）" : "")
        let record = platformRecords?[work.id] ?? tracker.record(work)
        let compactDensity = width < 110
        return VStack(alignment:.leading,spacing:10) {
            Button { activate(work) } label: {
                Poster(work:display,showsBookBadge:!selecting && !compactDensity).frame(width:width,height:width * 1.5)
                    .overlay {
                        if selecting && selectedIDs.contains(work.id) {
                            RoundedRectangle(cornerRadius:TQ.Radius.poster).fill(.black.opacity(0.18))
                                .overlay { RoundedRectangle(cornerRadius:TQ.Radius.poster).strokeBorder(Color.accentColor,lineWidth:2) }
                        }
                    }
                    .overlay(alignment:.bottomTrailing) {
                        if selecting {
                            Image(systemName:selectedIDs.contains(work.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title2).foregroundStyle(selectedIDs.contains(work.id) ? Color.accentColor : .white)
                                .padding(6).tqGlass(.media,interactive:false,in:Circle()).padding(6)
                        }
                    }
                    .overlay(alignment:.topTrailing) {
                        if !selecting && !compactDensity, let score = personal ? record.score : display.rating {
                            TQScoreBadge(score:score * 10,label:"\(personal ? "我的评分" : display.source.title + " 均分")，\((score * 10).formatted()) 分").padding(6)
                        }
                    }
                    .overlay(alignment:.topLeading) {
                        if !selecting && (personal || recent) {
                            CoverStatusBadge(status:recent && work.kind == .movie ? "已观看" : record.status,isBook:work.kind == .manga)
                        }
                    }
                    .overlay(alignment:.bottomLeading) {
                        if !selecting && !compactDensity && (collectionIDs.contains(work.id) || record.libraryException != nil) {
                            VStack(alignment:.leading,spacing:4) {
                                if collectionIDs.contains(work.id) {
                                    Label("合集",systemImage:"square.stack.fill")
                                        .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                                        .padding(.horizontal,7).padding(.vertical,3).frame(minHeight:20)
                                        .background(.black.opacity(0.76),in:Capsule())
                                        .overlay { Capsule().strokeBorder(.white.opacity(0.22),lineWidth:0.5) }
                                }
                                if record.libraryException != nil { TQStatusPill(status:"待确认",compact:true) }
                            }.padding(6)
                        }
                    }
            }
            .buttonStyle(PressableCardStyle())
            .hoverEffect(.lift)
            .accessibilityIdentifier("work.open.\(work.id)")
            .modifier(WorkTransitionSource(id:"\(recent ? "recent:" : "")\(shelfID):\(work.id)",namespace:transition?.namespace))
            .contentShape(.contextMenuPreview,.rect(cornerRadius:12))
            .contextMenu {
                if tracker.isInLibrary(work) {
                    Menu("修改状态",systemImage:"checkmark.circle") {
                        ForEach(["计划中","进行中","已完成","已暂停","已放弃","重温中"],id:\.self) { status in
                            Button { Task { await tracker.updateStatus([tracker.record(work).id],to:status) } } label: { StatusMenuLabel(status:status) }
                        }
                    }
                }
                if let onSelect { Button("多选",systemImage:"checkmark.circle") { onSelect(work) } }
                if let url = work.catalogURL { ShareLink(item:url) }
                if let onDelete { Button(platformRecords == nil ? "从资料库删除" : "删除",systemImage:"trash",role:.destructive) { onDelete(work) } }
            } preview: {
                Poster(work:display).frame(width:240,height:360)
            }
            .accessibilityLabel(title)
            Button { activate(work) } label: {
                VStack(alignment:.leading,spacing:4) {
                    Text(display.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                        .frame(maxWidth:.infinity,alignment:.topLeading).truncationMode(.tail)
                    HStack(spacing:5) {
                        if recent, let row = tracker.recent.first(where:{ $0.0.id == work.id }) {
                            if work.kind == .movie { Text(work.year) }
                            else { Text("第 \(row.2) 季 · 第 \(row.1) 集") }
                        } else {
                            if !personal { Text(work.kind.title) }
                            if !work.year.isEmpty { Text(work.year) }
                        }
                    }.font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength:0)
                }.frame(height:captionHeight,alignment:.topLeading).contentShape(.rect)
            }.buttonStyle(.plain)
        }
        .frame(width:width)
        .accessibilityAddTraits(selecting && selectedIDs.contains(work.id) ? .isSelected : [])
        .task(id:work.id + MediaLanguage.titleIdentity(work)) { await tracker.localize(work) }
    }
    private func activate(_ work:Work) {
        guard !isPinching, pinchWidth == nil, Date() >= suppressTapUntil else { return }
        if selecting { onToggle?(work) } else { open(work) }
    }
}
struct PlatformShelfView: View {
    let source: Catalog
    @Environment(TrackingStore.self) private var tracker
    @Environment(\.tqLayoutTier) private var tier
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var section = "片单"
    @State private var media = "影视"
    @State private var query = ""
    @State private var status = "全部"
    @State private var worksToDelete: [Work] = []
    @State private var confirmingDelete = false
    @State private var deleting = false
    @State private var deleteError: String?
    @State private var importBatch: LibraryImportBatch?
    @State private var unimportedOnly = false
    @State private var selecting = false
    @State private var selectedIDs: Set<String> = []
    @FocusState private var searchFocused: Bool
    private var rows: TrackingStore.PlatformShelfRows {
        tracker.platformShelfRows(source:source,media:media,query:query,status:status,unimportedOnly:unimportedOnly)
    }
    private var records:[TrackingRecord] { rows.records }
    private var visibleIDs:Set<String> { Set(records.map(\.id)) }
    private var selectedWorks:[Work] { records.filter { selectedIDs.contains($0.id) }.map(\.work) }
    private var pendingRecords:[TrackingRecord] { rows.pending }
    private var selectedImports:[TrackingRecord] { pendingRecords.filter { selectedIDs.contains($0.id) } }
    private var filterSummary: String {
        let labels = [media == "书籍" ? "书籍" : "",status == "全部" ? "" : status,unimportedOnly ? "未添加" : ""].filter { !$0.isEmpty }
        return labels.isEmpty ? "" : " · " + labels.joined(separator:" · ")
    }
    private var platformFilters: some View {
        TQFilterBar {
            if source != .trakt {
                TQFilterChip(title:"类型",value:media,isActive:media == "书籍") { Picker("类型",selection:$media) { Text("动画").tag("影视"); Text("书籍").tag("书籍") } }
            }
            TQFilterChip(title:"观看状态",value:status,isActive:status != "全部") { Picker("观看状态",selection:$status) { ForEach(["全部","已评分","进行中","已完成","已观看","计划中","已暂停","已放弃","重温中"],id:\.self) { Text($0).tag($0) } } }
            TQFilterChip(title:"导入状态",value:"仅未导入",isActive:unimportedOnly) { Picker("导入状态",selection:$unimportedOnly) { Text("全部条目").tag(false); Text("仅未导入").tag(true) } }
            if !filterSummary.isEmpty { Button("重置筛选") { status = "全部"; media = "影视"; unimportedOnly = false }.font(.subheadline).frame(minHeight:44) }
        }.tqPageInset()
    }
    private var sectionHeaderRow: some View {
        HStack(alignment:.center,spacing:12) {
            Picker("浏览",selection:$section) { Text("片单").tag("片单"); Text("发现").tag("发现") }
                .pickerStyle(.segmented)
                .frame(maxWidth:tier == .compact ? .infinity : 220)
            if tier != .compact { Spacer(minLength:0) }
        }
        .tqPageInset()
    }
    var body: some View {
        Group {
            if section == "发现" {
                CatalogBrowserView(source:source,compactHeader:true,topHeader:{ AnyView(sectionHeaderRow) })
                    .navigationSubtitle("")
            } else {
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        sectionHeaderRow
                        if tier == .regular {
                            TQInlineSearchField(query:$query,prompt:"搜索片单",focus:$searchFocused)
                                .tqPageInset()
                        }
                        platformFilters
                        shelfContents.tqPageInset(.horizontal).padding(.bottom,TQ.Spacing.xl)
                    }
                    .padding(.top,TQ.Spacing.xs)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollEdgeEffectStyle(.soft,for:.top)
                .modifier(TQPageSearch(query:$query,prompt:"搜索片单",focus:$searchFocused))
                .safeAreaInset(edge:.bottom,spacing:0) {
                    if selecting {
                        TQFloatingActionBar {
                            Button("导入所选（\(selectedImports.count)）",systemImage:"square.and.arrow.down") { importBatch = LibraryImportBatch(records:selectedImports) }
                                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                                .disabled(selectedImports.isEmpty)
                            Spacer(minLength:0)
                            Button(role:.destructive) {
                                confirmDeletion(of:selectedWorks)
                            } label: {
                                Label("从此平台删除",systemImage:"trash")
                                    .padding(.horizontal,10).frame(minHeight:40).contentShape(.capsule)
                            }.foregroundStyle(.red).disabled(selectedWorks.isEmpty)
                        }
                        .padding(.vertical,8)
                        .disabled(deleting)
                    }
                }
                .navigationSubtitle(selecting ? "已选择 \(selectedIDs.count) 项" : "\(records.count) 个条目" + filterSummary)
                .toolbar {
                    if selecting {
                        ToolbarItem(placement:.topBarLeading) {
                            Button(!visibleIDs.isEmpty && selectedIDs.isSuperset(of:visibleIDs) ? "取消全选" : "全选") {
                                if selectedIDs.isSuperset(of:visibleIDs) { selectedIDs.subtract(visibleIDs) }
                                else { selectedIDs.formUnion(visibleIDs) }
                            }.disabled(visibleIDs.isEmpty || deleting)
                        }
                    }
                    ToolbarItemGroup(placement:.primaryAction) {
                        Button(selecting ? "完成" : "选择") { selecting.toggle(); selectedIDs = [] }.disabled(deleting)
                        Button("导入（\(pendingRecords.count)）") { importBatch = LibraryImportBatch(records:pendingRecords) }
                            .buttonStyle(.glassProminent).disabled(pendingRecords.isEmpty || deleting)
                            .accessibilityHint("导入当前筛选结果中尚未添加的条目")
                    }
                }
            }
        }
        .onChange(of:section) { _,value in
            if value == "发现" { tracker.platformDiscovery.insert(source) }
            else { tracker.platformDiscovery.remove(source) }
        }
        .onChange(of:records.map(\.id)) { _,ids in selectedIDs.formIntersection(Set(ids)) }
        .sheet(item:$importBatch) { batch in LibraryImportView(records:batch.records) }
        .confirmationDialog("从 \(source.title) 删除 \(worksToDelete.count) 部作品？",
                            isPresented:$confirmingDelete,titleVisibility:.visible,presenting:worksToDelete) { works in
            Button("删除",role:.destructive) {
                deleteWorks(works)
            }
        } message: { works in
            Text((works.count == 1 ? "《\(works[0].title)》" : "所选作品") + "在此平台的评分、观看／阅读状态和进度将被清空。本地资料库及其他平台记录保留。")
        }
    }
    private func confirmDeletion(of works:[Work]) {
        guard !deleting, !works.isEmpty else { return }
        worksToDelete = works
        confirmingDelete = true
    }
    private func deleteWorks(_ works:[Work]) {
        deleting = true
        deleteError = nil
        Task {
            defer { deleting = false }
            do {
                try await tracker.deleteSourceRecords(works,from:source)
                selectedIDs.subtract(works.map(\.id))
                if selectedIDs.isEmpty { selecting = false }
            } catch { deleteError = error.localizedDescription }
        }
    }
    private var shelfContents: some View {
        VStack(alignment:.leading,spacing:16) {
            if let error = tracker.libraryErrors[source.rawValue] { TQBanner(kind:.warning,message:error) }
            if deleting { TQBanner(kind:.info,message:"正在从 \(source.title) 删除…",isWorking:true) }
            if let deleteError { TQBanner(kind:.error,message:deleteError) }
            if records.isEmpty && !tracker.loadingLibrary {
                ContentUnavailableView(Credentials.read("\(source.rawValue).token").isEmpty ? "尚未连接 \(source.title)" : tracker.libraryErrors[source.rawValue] != nil ? "片单加载失败" : "没有匹配的作品",systemImage:"rectangle.stack",description:Text(Credentials.read("\(source.rawValue).token").isEmpty ? "在设置中连接账号以读取片单。" : "调整搜索与筛选，或下拉刷新。"))
            }
            WorkShelf(works:records.map(\.work),personal:true,platformRecords:Dictionary(uniqueKeysWithValues:records.map { ($0.id,$0) }),
                      collectionIDs:rows.collectionIDs,
                      selecting:selecting,selectedIDs:selectedIDs,
                      onToggle:{ work in if !selectedIDs.insert(work.id).inserted { selectedIDs.remove(work.id) } },
                      onSelect:{ work in selecting = true; selectedIDs.insert(work.id) },
                      onDelete:{ work in confirmDeletion(of:[work]) })
                .disabled(deleting)
        }
    }
}

enum DiscoveryCategory: String, CaseIterable, Identifiable {
    case movie = "电影", tv = "剧集", anime = "动漫", manga = "书籍"
    var id:String { rawValue }
    var kind:WorkKind { self == .movie ? .movie : self == .manga ? .manga : .tv }
    var sources:[Catalog] {
        switch self {
        case .movie,.tv: [.tmdb,.trakt,.anilist,.bangumi]
        case .anime: [.anilist,.bangumi,.mal]
        case .manga: [.anilist,.bangumi,.mal]
        }
    }
    var defaultSource:Catalog { self == .anime || self == .manga ? .anilist : .tmdb }
}

struct ShelfTabs<Value:Hashable>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let values:[Value]
    @Binding var selection:Value
    let title:(Value) -> String
    var body: some View {
        if typeSize.isAccessibilitySize {
            picker.pickerStyle(.menu)
        } else { picker.pickerStyle(.segmented) }
    }
    private var picker: some View {
        Picker("栏目",selection:$selection) {
            ForEach(values,id:\.self) { value in Text(title(value)).tag(value) }
        }
    }
}

struct CatalogBrowserView: View {
    var source: Catalog?
    var compactHeader = false
    var topHeader: (() -> AnyView)? = nil
    @Environment(TrackingStore.self) private var tracker
    @Environment(\.tqLayoutTier) private var tier
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showingMoreFilters = false
    @State private var category:DiscoveryCategory = .tv
    @State private var chosenSource:Catalog = .tmdb
    @State private var query = ""
    @State private var submittedQuery = ""
    @State private var filters = AniListFilters()
    @State private var tmdb = TMDBFilters()
    @State private var provider = ProviderFilters()
    @State private var results: [Work] = []
    @State private var terms: [String] = []
    @State private var notices: [String] = []
    @State private var busy = false
    @State private var more = false
    @State private var page = 1
    @State private var revision = UUID()
    @FocusState private var focused: Bool
    private var catalog: Catalog { source ?? chosenSource }
    private var kind:WorkKind { category.kind }
    private var options:AniListFilters { var value = filters; value.allAnime = category == .anime; return value }
    private var providerOptions:ProviderFilters { var value = provider; value.animationOnly = category == .anime; return value }
    private var categories:[DiscoveryCategory] { DiscoveryCategory.allCases.filter { source == nil || $0.sources.contains(source!) } }
    private var cacheKey: String { "\(category.rawValue)|\(catalog.rawValue)|\(options.key)|\(tmdb.key)|\(providerOptions.key)|\(submittedQuery)" }
    private var searchKey: String { cacheKey + "|\(revision)" }
    private var categorySelection: Binding<DiscoveryCategory> {
        Binding(get:{ category },set:{ value in
            category = value; chosenSource = value.defaultSource; filters = AniListFilters(); tmdb = TMDBFilters(); provider = ProviderFilters()
        })
    }
    private var secondaryFilterCount: Int {
        switch catalog {
        case .anilist:
            return [(kind != .manga && (filters.season ?? "") != ""),
                    (filters.status ?? "") != "",
                    (kind != .movie && (filters.format ?? "") != ""),
                    (filters.minimumScore ?? 0) != 0,
                    (filters.country ?? "") != ""].filter { $0 }.count
        case .tmdb:
            return [!tmdb.language.isEmpty,
                    tmdb.minimumScore != 0,
                    tmdb.minimumVotes != 0,
                    kind == .movie ? tmdb.maximumRuntime != 0 : !tmdb.status.isEmpty].filter { $0 }.count
        case .bangumi:
            return [(kind != .manga && !provider.season.isEmpty),
                    provider.minimumScore != 0,
                    !provider.genre.isEmpty].filter { $0 }.count
        case .mal, .trakt:
            return 0
        }
    }
    private var supportsMoreFilters: Bool {
        switch catalog {
        case .anilist, .bangumi: true
        case .tmdb: submittedQuery.isEmpty
        case .mal, .trakt: false
        }
    }
    private var discoveryFilters: some View {
        VStack(alignment:.leading,spacing:6) {
            if !compactHeader {
                ShelfTabs(values:categories,selection:categorySelection,title:{ $0.rawValue })
                    .frame(maxWidth:tier == .compact ? .infinity : 360,alignment:.leading)
            }
            TQFilterBar {
                if compactHeader {
                    TQFilterChip(title:"分类",value:category.rawValue,isActive:true,alwaysShowsValue:true) {
                        Picker("分类",selection:categorySelection) { ForEach(categories) { Text($0.rawValue).tag($0) } }
                    }
                }
                if source == nil {
                    TQFilterChip(title:"来源",value:chosenSource.title,isActive:true,platform:chosenSource) { Picker("来源",selection:$chosenSource) { ForEach(category.sources) { item in Label { Text(item.title) } icon: { TQPlatformMark(platform:item) }.tag(item) } } }
                }

                if catalog == .anilist { filterControls }
                if catalog == .tmdb { tmdbControls }
                if ![Catalog.tmdb,.anilist].contains(catalog) { providerControls }

                if supportsMoreFilters {
                    moreFiltersButton
                }
            }
            if catalog == .tmdb && !submittedQuery.isEmpty {
                Text("搜索时仅按年份筛选").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .tqPageInset()
        .animation(.snappy(duration:0.22),value:submittedQuery.isEmpty)
    }
    private var moreFiltersButton: some View {
        let active = secondaryFilterCount > 0
        return Button { showingMoreFilters = true } label: {
            HStack(spacing:4) {
                Image(systemName:"slider.horizontal.3").font(.caption)
                Text(active ? "更多筛选 · \(secondaryFilterCount)" : "更多筛选")
            }
            .font(.subheadline.weight(active ? .semibold : .regular))
            .foregroundStyle(active ? Color.accentColor : .primary)
            .padding(.horizontal,14).frame(minHeight:36)
            .tqGlass(interactive:true,tint:active ? Color.accentColor.opacity(scheme == .dark ? 0.24 : 0.14) : nil)
            .frame(minHeight:44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(active ? "更多筛选，已启用 \(secondaryFilterCount) 项" : "更多筛选")
        .popover(isPresented:$showingMoreFilters) {
            NavigationStack {
                Form {
                    if catalog == .anilist { anilistSecondaryFilters }
                    else if catalog == .tmdb { tmdbSecondaryFilters }
                    else if catalog == .bangumi { bangumiSecondaryFilters }
                }
                .navigationTitle("更多筛选").inlineNavigationTitle()
                .toolbar {
                    if secondaryFilterCount > 0 {
                        ToolbarItem(placement:.cancellationAction) {
                            Button("重置") { resetSecondaryFilters() }
                        }
                    }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("完成") { showingMoreFilters = false }
                    }
                }
            }
            .frame(minWidth:320,idealWidth:360,minHeight:340,idealHeight:420)
            .presentationDetents([.medium,.large])
            .presentationCompactAdaptation(sizeClass == .compact ? .sheet : .popover)
        }
    }
    private func resetSecondaryFilters() {
        switch catalog {
        case .anilist:
            filters.season = nil; filters.status = nil; filters.format = nil; filters.minimumScore = nil; filters.country = nil
        case .tmdb:
            tmdb.language = ""; tmdb.minimumScore = 0; tmdb.minimumVotes = 0; tmdb.maximumRuntime = 0; tmdb.status = ""
        case .bangumi:
            provider.season = ""; provider.minimumScore = 0; provider.genre = ""
        case .mal, .trakt:
            break
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                if let topHeader { topHeader() }
                if tier == .regular {
                    TQInlineSearchField(query:$query,prompt:"搜索作品",focus:$focused,submit:submit)
                        .tqPageInset()
                }
                discoveryFilters
                VStack(alignment:.leading,spacing:18) {
                    if !terms.isEmpty { Text("已搜索：" + terms.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary) }
                    ForEach(notices,id:\.self) { TQBanner(kind:.warning,message:$0) }
                    if !busy && results.isEmpty {
                        ContentUnavailableView(notices.isEmpty ? "没有匹配的作品" : "作品加载失败",systemImage:"magnifyingglass",description:Text(notices.isEmpty ? "试试其他搜索词或重置筛选。" : "请检查来源配置后重试。"))
                        if !notices.isEmpty { Button("重新加载") { revision = UUID() }.buttonStyle(.bordered).buttonBorderShape(.capsule) }
                    }
                    WorkShelf(works:results)
                    if more {
                        Button("加载更多") { Task { await loadMore() } }
                            .buttonStyle(.bordered).buttonBorderShape(.capsule)
                            .disabled(busy).frame(maxWidth:.infinity)
                    }
                }
                .tqPageInset(.horizontal)
                .padding(.bottom,TQ.Spacing.xl)
            }
            .padding(.top,TQ.Spacing.xs)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.soft,for:.top)
        .modifier(TQPageSearch(query:$query,prompt:"搜索作品",focus:$focused,submit:submit))
        .onChange(of: query) { _, value in if value.isEmpty && !submittedQuery.isEmpty { submit() } }
        .task(id:searchKey) { await search() }
        .onAppear {
            if !categories.contains(category), let first = categories.first { category = first }
            if source == nil && tracker.wantsSearchFocus { focused = true; tracker.wantsSearchFocus = false }
        }
        .onChange(of:chosenSource) { _,_ in provider = ProviderFilters(); showingMoreFilters = false }
        .onChange(of:tracker.searchFocusRequest) { _,_ in if source == nil { focused = true; tracker.wantsSearchFocus = false } }
        .onChange(of:tracker.refreshRequest) { _,_ in
            guard tracker.refreshSource == source else { return }
            tracker.browseCache[cacheKey] = nil; revision = UUID()
        }
    }
    private func submit() { submittedQuery = query.trimmingCharacters(in:.whitespacesAndNewlines); revision = UUID() }
    private var years:[Int] { Array((1900...(Calendar.current.component(.year,from:Date())+2)).reversed()) }
    private func optional(_ key:WritableKeyPath<AniListFilters,String?>) -> Binding<String> {
        Binding(get:{ filters[keyPath:key] ?? "" },set:{ filters[keyPath:key] = $0.isEmpty ? nil : $0 })
    }
    private var filterControls: some View {
        Group {
            TQFilterChip(title:"年份",value:String((filters.year ?? 0)),isActive:(filters.year ?? 0) != 0) { Picker("年份",selection:Binding(get:{ filters.year ?? 0 },set:{ filters.year = $0 == 0 ? nil : $0 })) {
                Text("全部年份").tag(0); ForEach(years,id:\.self) { Text(String($0)).tag($0) }
            } }
            TQFilterChip(title:"排序",value:filters.sort.title,isActive:filters.sort != .popular) { Picker("排序",selection:$filters.sort) { ForEach(BrowseSort.allCases) { Text($0.title).tag($0) } } }
            TQFilterChip(title:"题材",value:["Action":"动作", "Adventure":"冒险", "Comedy":"喜剧", "Drama":"剧情", "Fantasy":"奇幻", "Horror":"恐怖", "Mystery":"悬疑", "Romance":"恋爱", "Sci-Fi":"科幻", "Slice of Life":"日常", "Sports":"运动", "Thriller":"惊悚", "Supernatural":"超自然", "Psychological":"心理", "Mecha":"机甲", "Music":"音乐", "Mahou Shoujo":"魔法少女"][(filters.genre ?? "")] ?? "全部题材",isActive:(filters.genre ?? "") != "") { Picker("题材",selection:optional(\.genre)) {
                Text("全部题材").tag("")
                ForEach(["动作|Action","冒险|Adventure","喜剧|Comedy","剧情|Drama","奇幻|Fantasy","恐怖|Horror","悬疑|Mystery","恋爱|Romance","科幻|Sci-Fi","日常|Slice of Life","运动|Sports","惊悚|Thriller","超自然|Supernatural","心理|Psychological","机甲|Mecha","音乐|Music","魔法少女|Mahou Shoujo"],id:\.self) { item in
                    let parts = item.components(separatedBy:"|"); Text(parts[0]).tag(parts[1])
                }
            } }
            if filters != AniListFilters() { Button("重置") { filters = AniListFilters() }.font(.subheadline).frame(minHeight:44) }
        }.pickerStyle(.menu)
    }
    @ViewBuilder private var anilistSecondaryFilters: some View {
        Section {
            if kind != .manga {
                Picker("季度",selection:optional(\.season)) {
                    Text("全部季度").tag(""); Text("冬季").tag("WINTER"); Text("春季").tag("SPRING"); Text("夏季").tag("SUMMER"); Text("秋季").tag("FALL")
                }
            }
            Picker("发行状态",selection:optional(\.status)) {
                Text("全部状态").tag(""); Text("连载中").tag("RELEASING"); Text("已完结").tag("FINISHED"); Text("未发行").tag("NOT_YET_RELEASED"); Text("已取消").tag("CANCELLED"); Text("休刊中").tag("HIATUS")
            }
            if kind != .movie {
                Picker("形式",selection:optional(\.format)) {
                    Text("全部形式").tag("")
                    if kind == .manga { Text("漫画").tag("MANGA"); Text("轻小说").tag("NOVEL"); Text("短篇").tag("ONE_SHOT") }
                    else { Text("TV").tag("TV"); Text("短篇 TV").tag("TV_SHORT"); if category == .anime { Text("电影").tag("MOVIE") }; Text("OVA").tag("OVA"); Text("ONA").tag("ONA"); Text("特别篇").tag("SPECIAL"); Text("音乐").tag("MUSIC") }
                }
            }
            Picker("最低评分",selection:Binding(get:{ filters.minimumScore ?? 0 },set:{ filters.minimumScore = $0 == 0 ? nil : $0 })) {
                Text("不限评分").tag(0); ForEach([50,60,70,80,90],id:\.self) { Text("\($0) 分以上").tag($0) }
            }
            Picker("地区",selection:optional(\.country)) {
                Text("全部地区").tag(""); Text("日本").tag("JP"); Text("中国").tag("CN"); Text("韩国").tag("KR"); Text("台湾").tag("TW")
            }
        }
    }
    private var tmdbGenres:[(String,Int)] {
        kind == .movie ? [("动作",28),("冒险",12),("动画",16),("喜剧",35),("犯罪",80),("纪录",99),("剧情",18),("家庭",10751),("奇幻",14),("历史",36),("恐怖",27),("音乐",10402),("悬疑",9648),("爱情",10749),("科幻",878),("惊悚",53),("战争",10752),("西部",37)] : [("动作冒险",10759),("动画",16),("喜剧",35),("犯罪",80),("纪录",99),("剧情",18),("家庭",10751),("儿童",10762),("悬疑",9648),("真人秀",10764),("科幻奇幻",10765),("战争政治",10768)]
    }
    private var tmdbControls: some View {
        Group {
            TQFilterChip(title:"年份",value:String(tmdb.year),isActive:tmdb.year != 0) { Picker("年份",selection:$tmdb.year) { Text("全部年份").tag(0); ForEach(years,id:\.self) { Text(String($0)).tag($0) } } }
            if submittedQuery.isEmpty {
                TQFilterChip(title:"排序",value:["popularity.desc":"人气从高到低", "popularity.asc":"人气从低到高", "vote_average.desc":"评分降序", "vote_average.asc":"评分升序", "vote_count.desc":"评分人数", "primary_release_date.desc":"最新发行", "first_air_date.desc":"最新发行", "primary_release_date.asc":"最早发行", "first_air_date.asc":"最早发行"][tmdb.sort] ?? tmdb.sort,isActive:tmdb.sort != "popularity.desc") { Picker("排序",selection:$tmdb.sort) {
                    Text("人气从高到低").tag("popularity.desc"); Text("人气从低到高").tag("popularity.asc")
                    Text("评分降序").tag("vote_average.desc"); Text("评分升序").tag("vote_average.asc")
                    Text("评分人数").tag("vote_count.desc")
                    Text("最新发行").tag(kind == .movie ? "primary_release_date.desc" : "first_air_date.desc")
                    Text("最早发行").tag(kind == .movie ? "primary_release_date.asc" : "first_air_date.asc")
                } }
                TQFilterChip(title:"题材",value:tmdbGenres.first { $0.1 == tmdb.genre }?.0 ?? "全部题材",isActive:tmdb.genre != 0) { Picker("题材",selection:$tmdb.genre) { Text("全部题材").tag(0); ForEach(tmdbGenres,id:\.1) { Text($0.0).tag($0.1) } } }
            }
            if tmdb != TMDBFilters() { Button("重置筛选") { tmdb = TMDBFilters() }.font(.subheadline).frame(minHeight:44) }
        }.pickerStyle(.menu)
    }
    @ViewBuilder private var tmdbSecondaryFilters: some View {
        Section {
            Picker("原始语言",selection:$tmdb.language) {
                Text("全部语言").tag(""); Text("中文").tag("zh"); Text("英语").tag("en"); Text("日语").tag("ja"); Text("韩语").tag("ko"); Text("法语").tag("fr"); Text("西班牙语").tag("es"); Text("粤语").tag("cn")
            }
            Picker("最低评分",selection:$tmdb.minimumScore) {
                Text("不限评分").tag(0); ForEach(5...9,id:\.self) { Text("\($0 * 10) 分以上").tag($0) }
            }
            Picker("评分人数",selection:$tmdb.minimumVotes) {
                Text("评分人数不限").tag(0); ForEach([50,100,500,1000,5000],id:\.self) { Text("至少 \($0) 人").tag($0) }
            }
            if kind == .movie {
                Picker("时长",selection:$tmdb.maximumRuntime) {
                    Text("不限时长").tag(0); ForEach([60,90,120,150,180],id:\.self) { Text("\($0) 分钟以内").tag($0) }
                }
            } else {
                Picker("状态",selection:$tmdb.status) {
                    Text("全部状态").tag(""); Text("播出中").tag("0"); Text("计划中").tag("1"); Text("制作中").tag("2"); Text("已完结").tag("3"); Text("已取消").tag("4"); Text("试播").tag("5")
                }
            }
        }
    }
    @ViewBuilder private var bangumiSecondaryFilters: some View {
        Section {
            if kind != .manga {
                Picker("季度",selection:$provider.season) {
                    Text("全部季度").tag(""); Text("冬季").tag("WINTER"); Text("春季").tag("SPRING"); Text("夏季").tag("SUMMER"); Text("秋季").tag("FALL")
                }.disabled(provider.year == 0)
            }
            Picker("最低评分",selection:$provider.minimumScore) {
                Text("不限评分").tag(0); ForEach(5...9,id:\.self) { Text("\($0 * 10) 分以上").tag($0) }
            }
            TextField("题材标签",text:$provider.genre)
        }
    }
    private var providerControls: some View {
        Group {
            if catalog == .mal {
                Group {
                    if provider.year > 0 && kind != .manga {
                        TQFilterChip(title:"季度排序",value:["":"评分", "bypopularity":"人气"][provider.sort] ?? provider.sort,isActive:provider.sort != "") { Picker("季度排序",selection:$provider.sort) { Text("评分").tag(""); Text("人气").tag("bypopularity") } }
                    } else {
                        TQFilterChip(title:"榜单",value:["":"评分榜", "bypopularity":"人气榜", "favorite":"收藏榜", "airing":"正在播出", "upcoming":"即将播出", "tv":"TV", "ova":"OVA", "movie":"电影", "special":"特别篇", "manga":"漫画", "novels":"小说", "oneshots":"短篇", "doujin":"同人志", "manhwa":"韩漫", "manhua":"华语漫画"][provider.sort] ?? provider.sort,isActive:provider.sort != "") { Picker("榜单",selection:$provider.sort) {
                            Text("评分榜").tag(""); Text("人气榜").tag("bypopularity"); Text("收藏榜").tag("favorite")
                            if kind != .manga { Text("正在播出").tag("airing"); Text("即将播出").tag("upcoming"); Text("TV").tag("tv"); Text("OVA").tag("ova"); Text("电影").tag("movie"); Text("特别篇").tag("special") }
                            else { Text("漫画").tag("manga"); Text("小说").tag("novels"); Text("短篇").tag("oneshots"); Text("同人志").tag("doujin"); Text("韩漫").tag("manhwa"); Text("华语漫画").tag("manhua") }
                        } }
                    }
                    if kind != .manga { providerYearAndSeason }
                }.disabled(!submittedQuery.isEmpty)
            } else {
                Group {
                    TQFilterChip(title:"年份",value:String(provider.year),isActive:provider.year != 0) { Picker("年份",selection:$provider.year) { Text("全部年份").tag(0); ForEach(years,id:\.self) { Text(String($0)).tag($0) } } }
                    TQFilterChip(title:"排序",value:["":"相关程度", "trending":"正在流行", "anticipated":"备受期待", "watched/weekly":"观看最多", "played/weekly":"播放最多", "heat":"收藏人数", "rank":"排名", "score":"评分"][provider.sort] ?? provider.sort,isActive:provider.sort != "") { Picker("排序",selection:$provider.sort) {
                        if catalog == .trakt { Text("人气").tag(""); Text("正在流行").tag("trending"); Text("备受期待").tag("anticipated"); Text("观看最多").tag("watched/weekly"); Text("播放最多").tag("played/weekly") }
                        else { Text("相关程度").tag(""); Text("收藏人数").tag("heat"); Text("排名").tag("rank"); Text("评分").tag("score") }
                    } }
                }
                if catalog == .trakt {
                    TQFilterChip(title:"题材",value:["":"全部题材", "action":"动作", "adventure":"冒险", "animation":"动画", "comedy":"喜剧", "crime":"犯罪", "documentary":"纪录", "drama":"剧情", "fantasy":"奇幻", "science-fiction":"科幻", "mystery":"悬疑", "romance":"爱情", "thriller":"惊悚"][provider.genre] ?? provider.genre,isActive:provider.genre != "") { Picker("题材",selection:$provider.genre) {
                        Text("全部题材").tag(""); Text("动作").tag("action"); Text("冒险").tag("adventure"); Text("动画").tag("animation"); Text("喜剧").tag("comedy"); Text("犯罪").tag("crime"); Text("纪录").tag("documentary"); Text("剧情").tag("drama"); Text("奇幻").tag("fantasy"); Text("科幻").tag("science-fiction"); Text("悬疑").tag("mystery"); Text("爱情").tag("romance"); Text("惊悚").tag("thriller")
                    } }
                }
            }
            if provider != ProviderFilters() { Button("重置筛选") { provider = ProviderFilters() }.font(.subheadline).frame(minHeight:44) }
        }.pickerStyle(.menu)
        .onChange(of:provider.year) { _,year in
            guard catalog == .mal else { return }
            provider.sort = ""
            if year > 0 && provider.season.isEmpty {
                let quarter = (Calendar.current.component(.month,from:Date()) - 1) / 3
                provider.season = ["WINTER","SPRING","SUMMER","FALL"][quarter]
            }
        }
    }
    private var providerYearAndSeason: some View {
        Group {
            TQFilterChip(title:"季度年份",value:String(provider.year),isActive:provider.year != 0) { Picker("季度年份",selection:$provider.year) { Text("全部年份").tag(0); ForEach(years,id:\.self) { Text(String($0)).tag($0) } } }
            providerSeason.disabled(provider.year == 0)
        }
    }
    private var providerSeason: some View {
        TQFilterChip(title:"季度",value:["":"全部季度", "WINTER":"冬季", "SPRING":"春季", "SUMMER":"夏季", "FALL":"秋季"][provider.season] ?? provider.season,isActive:provider.season != "") { Picker("季度",selection:$provider.season) { if catalog != .mal { Text("全部季度").tag("") }; Text("冬季").tag("WINTER"); Text("春季").tag("SPRING"); Text("夏季").tag("SUMMER"); Text("秋季").tag("FALL") } }
    }
    private func fetch(_ next:Int) async throws -> (works:[Work],hasNext:Bool) {
        if catalog == .anilist { return try await CatalogAPI.shared.anilistPage(kind:kind,query:submittedQuery,page:next,filters:options) }
        if catalog == .tmdb { return try await CatalogAPI.shared.tmdbPage(kind:kind,query:submittedQuery,page:next,filters:tmdb) }
        let works = try await CatalogAPI.shared.search(catalog,kind:kind,query:submittedQuery,page:next,provider:providerOptions)
        return (works,!works.isEmpty)
    }
    private func search() async {
        let key = cacheKey
        if let cached = tracker.browseCache[key] {
            results = cached.works; terms = cached.terms; notices = cached.notices; more = cached.more; page = cached.page
            busy = false; return
        }
        let request = UUID(); tracker.browsingRequests.insert(request)
        busy = true; results = []; notices = []; terms = []; page = 1; more = false
        defer { tracker.browsingRequests.remove(request); if !Task.isCancelled { busy = false } }
        do {
            let data = try await fetch(1)
            try Task.checkCancellation(); results = MediaLanguage.merge([],data.works); more = data.hasNext
            // Enrich submitted searches with evidenced aliases, retaining the first page for pagination.
            if !submittedQuery.isEmpty {
                let data = try await MediaSearch.shared.search(catalog,kind:kind,query:submittedQuery,filters:options,provider:providerOptions,seed:catalog == .tmdb ? nil : data.works)
                try Task.checkCancellation()
                // TMDB search years must also apply to alias results.
                let extra = data.works.filter { catalog != .tmdb || tmdb.year == 0 || $0.year == String(tmdb.year) }
                results = MediaLanguage.merge(results,extra); terms = data.terms; notices = data.notices
            }
            tracker.browseCache[key] = (results,terms,notices,more,page)
        } catch is CancellationError { }
        catch { if !Task.isCancelled { notices = [error.localizedDescription] } }
    }
    private func loadMore() async {
        guard !busy, more else { return }
        let key = searchKey; busy = true; defer { if key == searchKey { busy = false } }
        do {
            let data = try await fetch(page+1)
            guard key == searchKey else { return }
            let merged = MediaLanguage.merge(results,data.works)
            more = data.hasNext; results = merged; page += 1
            tracker.browseCache[cacheKey] = (results,terms,notices,more,page)
        } catch { if key == searchKey { notices = [error.localizedDescription] } }
    }
}

/// Menus keep their intrinsic width; large text and narrow columns stack them.
struct AdaptiveControls<Content:View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let content:Content
    init(@ViewBuilder content:() -> Content) { self.content = content() }
    var body: some View {
        if typeSize.isAccessibilitySize { VStack(alignment:.leading,spacing:12) { content } }
        else {
            ViewThatFits(in:.horizontal) {
                HStack(spacing:16) { content }.fixedSize(horizontal:true,vertical:false)
                VStack(alignment:.leading,spacing:12) { content }
            }
        }
    }
}
