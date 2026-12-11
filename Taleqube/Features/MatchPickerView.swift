import SwiftUI

struct MatchPickerView: View {
    let work: Work
    let platform: Catalog
    var initial: Work?
    var allowsMultiple = false
    var existingIDs: Set<String> = []
    var onConfirmMany: (([Work]) async -> Bool)? = nil
    var onConfirm: (Work) async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(TrackingStore.self) private var tracker
    @State private var query = ""
    @State private var submittedQuery = ""
    @State private var results: [Work] = []
    @State private var chosen: Work?
    @State private var selections: [String:Work] = [:]
    @State private var page = 1
    @State private var paging = false
    @State private var hasMore = true
    @State private var terms: [String] = []
    @State private var notices: [String] = []
    @State private var loading = false
    @State private var revision = UUID()
    @State private var confirming = false

    private func confirm(_ candidates:[Work]) {
        guard !confirming, let first = candidates.first else { return }
        confirming = true
        Task {
            defer { confirming = false }
            if allowsMultiple {
                if await onConfirmMany?(candidates) == true { dismiss() }
                else { notices.append("保存失败，请重试") }
            } else {
                await onConfirm(first)
                dismiss()
            }
        }
    }

    private var confirmButton: some View {
        Button(allowsMultiple ? "添加 \(selections.count) 个条目" : "确认关联") {
            if allowsMultiple { confirm(selections.values.sorted { $0.id < $1.id }) }
            else if let chosen { confirm([chosen]) }
        }
        .disabled(confirming || (allowsMultiple ? selections.isEmpty : chosen == nil))
    }
    var body: some View {
        NavigationStack {
            List {
                HStack(spacing:12) {
                    Poster(work:work).frame(width:40,height:60)
                    VStack(alignment:.leading,spacing:4) {
                        Text(tracker.display(work).title).font(.headline)
                        Text([work.typeTitle,work.year].filter { !$0.isEmpty }.joined(separator:" · "))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    if loading { ProgressView("搜索中…") }
                    ForEach(notices,id:\.self) { TQBanner(kind:.warning,message:$0) }
                    ForEach(results) { candidate in
                        HStack(spacing:0) {
                            Button { confirm([candidate]) } label: {
                                HStack(spacing:12) {
                                    Poster(work:candidate).frame(width:52,height:78)
                                    VStack(alignment:.leading,spacing:5) {
                                        TQTranslatedText(
                                            sourceText: candidate.title,
                                            scope: "title",
                                            priority: .normal,
                                            context: TranslationContext(kindLabel: candidate.kind.title, year: candidate.year),
                                            debounceMs: 140
                                        )
                                        .font(.headline).foregroundStyle(.primary)
                                        if candidate.original != candidate.title { Text(candidate.original).font(.caption).foregroundStyle(.secondary) }
                                        Text([candidate.typeTitle,candidate.year,candidate.remoteID].filter { !$0.isEmpty }.joined(separator:" · ")).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }.padding(.vertical,6).contentShape(Rectangle())
                            }.buttonStyle(.borderless)
                            if allowsMultiple && existingIDs.contains(candidate.id) {
                                TQStatusPill(status:"已添加")
                            } else {
                                Button {
                                    if allowsMultiple {
                                        if selections.removeValue(forKey:candidate.id) == nil { selections[candidate.id] = candidate }
                                    } else { chosen = candidate }
                                } label: {
                                    Image(systemName:(allowsMultiple ? selections[candidate.id] != nil : chosen?.id == candidate.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size:24)).frame(width:44,height:44)
                                }.buttonStyle(.borderless).accessibilityLabel("选择 \(candidate.title)")
                            }
                        }
                        .contentShape(.contextMenuPreview,.rect(cornerRadius:12))
                        .contextMenu {
                            Button("选择此项",systemImage:"checkmark") { confirm([candidate]) }
                        } preview: {
                            VStack(alignment:.leading,spacing:12) {
                                Poster(work:candidate).frame(width:240,height:360)
                                TQTranslatedText(
                                    sourceText: candidate.title,
                                    scope: "title",
                                    priority: .normal,
                                    context: TranslationContext(kindLabel: candidate.kind.title, year: candidate.year),
                                    debounceMs: 140
                                )
                                .font(.headline)
                                Text(candidate.overview).font(.caption).lineLimit(6)
                            }.padding().frame(width:272)
                        }
                        .swipeActions { Button("关联") { confirm([candidate]) } }
                        .disabled(confirming || (allowsMultiple && existingIDs.contains(candidate.id)))
                    }
                    if hasMore && !results.isEmpty {
                        HStack {
                            Spacer()
                            if paging { ProgressView() }
                            else { Button("加载更多") { Task { await loadMore() } }.disabled(loading) }
                            Spacer()
                        }
                    }
                    if results.isEmpty && !loading { Text("没有匹配作品，可以修改搜索词后重试。").foregroundStyle(.secondary) }
                } header: { Text("搜索结果") } footer: {
                    if !terms.isEmpty { Text(terms.joined(separator:" · ")) }
                }
                if let chosen, !allowsMultiple {
                    Section("已选择") {
                        Text(chosen.title).font(.headline)
                        if let url = URL(string:chosen.url), ["http","https"].contains(url.scheme?.lowercased()) { Link("查看平台详情",destination:url) }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, placement:.navigationBarDrawer(displayMode:.always), prompt: "搜索 " + platform.title)
            .onSubmit(of: .search) { revision = UUID() }
            .navigationTitle("关联 \(platform.title)")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() }.disabled(confirming) }
                ToolbarItem(placement:.confirmationAction) {
                    if !allowsMultiple { confirmButton.buttonStyle(.glassProminent) }
                }
            }
            .safeAreaBar(edge:.bottom) { if allowsMultiple {
                TQFloatingActionBar {
                    if !selections.isEmpty {
                        ScrollView(.horizontal) { HStack {
                            ForEach(selections.values.sorted { $0.id < $1.id }) { value in
                                Button { selections[value.id] = nil } label: {
                                    Label(value.title,systemImage:"xmark").lineLimit(1).padding(.horizontal,8).frame(minHeight:40).contentShape(.capsule)
                                }.accessibilityLabel("取消选择 " + value.title)
                            }
                        } }.horizontalShelfScrolling()
                    } else {
                        Spacer(minLength:0)
                    }
                    Button {
                        confirm(selections.values.sorted { $0.id < $1.id })
                    } label: {
                        Text("添加 \(selections.count) 个条目")
                            .padding(.horizontal,10).frame(minHeight:40).contentShape(.capsule)
                    }
                    .foregroundStyle(confirming || selections.isEmpty ? Color.secondary : Color.accentColor)
                    .disabled(confirming || selections.isEmpty)
                }
            } }
            .task(id:revision) {
                if query.isEmpty { query = tracker.display(work).title }
                if results.isEmpty, let initial { results = [initial]; chosen = initial }
                submittedQuery = query
                loading = true; notices = []; terms = []; page = 1; hasMore = true
                defer { if !Task.isCancelled { loading = false } }
                do {
                    let result = try await MediaSearch.shared.search(platform,kind:work.kind,query:query,original:query == tracker.display(work).title ? work.original : "",year:work.year) { partial in
                        guard !Task.isCancelled else { return }
                        results = MediaLanguage.merge(partial.works,initial.map { [$0] } ?? []); terms = partial.terms
                    }
                    try Task.checkCancellation()
                    results = MediaLanguage.merge(result.works,initial.map { [$0] } ?? []); terms = result.terms; notices = result.notices
                    if let selected = chosen, let fresh = results.first(where:{ $0.id == selected.id }) { chosen = fresh }
                } catch is CancellationError { }
                catch { if !Task.isCancelled { notices = [error.localizedDescription] } }
            }
        }.frame(idealWidth: 660, idealHeight: 760).presentationSizing(.fitted).presentationDetents([.large]).interactiveDismissDisabled(confirming)
    }
    private func loadMore() async {
        let generation = revision
        paging = true
        defer { paging = false }
        do {
            let rows = try await CatalogAPI.shared.search(platform,kind:work.kind,query:submittedQuery,page:page + 1)
            guard revision == generation else { return }
            let before = results.count
            results = MediaLanguage.merge(results,rows); page += 1
            hasMore = !rows.isEmpty && results.count > before
        } catch { if revision == generation { notices.append(error.localizedDescription) } }
    }

}
