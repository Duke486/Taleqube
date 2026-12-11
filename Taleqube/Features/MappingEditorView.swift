import SwiftUI

private enum MappingAppendMode: String, CaseIterable, Identifiable {
    case sequential = "连续一对一"
    case oneToMany = "平台一集对应多集"
    case manyToOne = "平台多集对应一集"
    var id: String { rawValue }
}

struct MappingEditorView: View {
    let association: PlatformAssociation
    let tmdb: Work
    let units: [ViewingUnit]
    var onSave: (ContentMapping,AssociationScope) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSeasons = Set<Int>()
    @State private var whole = false
    @State private var overall = false
    @State private var complete = false
    @State private var count = ""
    @State private var rows: [EpisodeCorrespondence] = []
    @State private var platformFirst = 1
    @State private var tmdbSeason = 1
    @State private var tmdbFirst = 1
    @State private var length = 1
    @State private var mode: MappingAppendMode = .sequential
    @State private var error: String?
    @State private var loading = false
    private var mappingPreview: String {
        let lastSource = platformFirst + (mode == .oneToMany ? 0 : length - 1)
        let lastTMDB = tmdbFirst + (mode == .manyToOne ? 0 : length - 1)
        let source = lastSource == platformFirst ? String(platformFirst) : "\(platformFirst)–\(lastSource)"
        let destination = "S\(tmdbSeason)E\(tmdbFirst)" + (lastTMDB == tmdbFirst ? "" : "–S\(tmdbSeason)E\(lastTMDB)")
        return "平台 " + source + " → " + destination
    }
    var body: some View {
        NavigationStack {
            Form {
                Section(association.target.title) {
                    Toggle("整部条目",isOn:$whole)
                    ForEach(units) { unit in
                        Toggle(unit.title,isOn:Binding(get:{ selectedSeasons.contains(unit.season) },set:{ enabled in
                            if enabled { selectedSeasons.insert(unit.season) } else { selectedSeasons.remove(unit.season) }
                        }))
                    }
                    Text("只勾选已确认覆盖的 TMDB 季。特别篇和未来新季不会自动加入。").font(.caption).foregroundStyle(.secondary)
                    if selectedSeasons.count > 1 { Toggle("使用整部评分",isOn:$overall) }
                }
                Section("集对应关系") {
                    LabeledContent("平台正片总集数") { TextField("平台正片总集数",text:$count).multilineTextAlignment(.trailing).keyboardType(.numberPad) }
                    ForEach(Array(rows.enumerated()),id:\.offset) { index,row in
                        HStack {
                            Text(row.platformEpisodes.map(String.init).joined(separator:",") + " → " + row.tmdbEpisodes.map { "S\($0.season)E\($0.number)" }.joined(separator:","))
                                .font(.callout.monospaced())
                            Spacer()
                            Button(role:.destructive) { rows.remove(at:index) } label: { Image(systemName:"minus.circle.fill").frame(width:44,height:44) }.buttonStyle(.borderless).accessibilityLabel("移除")
                        }.swipeActions { Button("移除",role:.destructive) { rows.remove(at:index) } }
                    }
                    Toggle("已覆盖平台全部内容",isOn:$complete)
                    Text("未建立集映射时仍可继承已确认季的评分；进度暂停同步。").font(.caption).foregroundStyle(.secondary)
                }
                Section("添加对应") {
                    Picker("方式",selection:$mode) { ForEach(MappingAppendMode.allCases) { Text($0.rawValue).tag($0) } }
                    TQCounter(title:"平台起始集",value:Binding(get:{ platformFirst },set:{ platformFirst = min(100000,max(1,$0)) }),range:1...100000,unit:"集")
                    Picker("TMDB 季",selection:$tmdbSeason) { ForEach(units) { Text($0.title).tag($0.season) } }
                    TQCounter(title:"TMDB 起始集",value:Binding(get:{ tmdbFirst },set:{ tmdbFirst = min(100000,max(1,$0)) }),range:1...100000,unit:"集")
                    TQCounter(title:"集数",value:Binding(get:{ length },set:{ length = min(500,max(1,$0)) }),range:1...500,unit:"集")
                    Text(mappingPreview).font(.footnote.monospaced()).foregroundStyle(.secondary)
                    Button("添加映射") { appendMapping() }.frame(maxWidth:.infinity)
                }
                if let map = association.mapping {
                    Section("匹配依据") {
                        Text(map.reason)
                        ForEach(map.evidence) { item in
                            if let raw = item.url, let url = URL(string:raw), ["http","https"].contains(url.scheme?.lowercased()) { Link(item.title,destination:url) }
                            else { Text(item.title) }
                        }
                    }
                }
                if let error { TQBanner(kind:.error,message:error) }
            }
            .navigationTitle("内容对应")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button(loading ? "校验中…" : "保存") { Task { await save() } }.disabled(loading || selectedSeasons.isEmpty) }
            }
            .onAppear {
                let map = association.mapping
                selectedSeasons = Set(map?.seasons ?? (association.scope == .season ? [association.season] : units.filter { $0.season > 0 }.map(\.season)))
                whole = association.scope == .whole; overall = map?.useOverallRating ?? false
                rows = map?.episodes ?? []; complete = map?.complete ?? false
                count = map?.platformEpisodeCount.map(String.init) ?? ""
                tmdbSeason = units.first?.season ?? 1
            }
        }.frame(idealWidth: 660, idealHeight: 760).presentationSizing(.fitted).presentationDetents([.large])
    }
    private func appendMapping() {
        switch mode {
        case .sequential:
            rows += (0..<length).map { EpisodeCorrespondence(platformEpisodes:[platformFirst + $0],tmdbEpisodes:[EpisodeAddress(season:tmdbSeason,number:tmdbFirst + $0)]) }
        case .oneToMany:
            rows.append(EpisodeCorrespondence(platformEpisodes:[platformFirst],tmdbEpisodes:(0..<length).map { EpisodeAddress(season:tmdbSeason,number:tmdbFirst + $0) }))
        case .manyToOne:
            rows.append(EpisodeCorrespondence(platformEpisodes:Array(platformFirst..<(platformFirst + length)),tmdbEpisodes:[EpisodeAddress(season:tmdbSeason,number:tmdbFirst)]))
        }
        selectedSeasons.insert(tmdbSeason)
    }
    private func save() async {
        loading = true; defer { loading = false }
        do {
            let catalog = try await CatalogAPI.shared.matchingCatalog(tmdb)
            var map = ContentMapping(tmdbID:tmdb.remoteID,confirmed:true,seasons:selectedSeasons.sorted(),coverage:"unknown",episodes:rows,
                                     platformEpisodeCount:Int(count),complete:complete,manual:true,useOverallRating:overall,reason:"人工确认内容对应")
            if !count.isEmpty && Int(count) == nil { throw APIError.message("请输入有效的平台总集数") }
            try map.validate(seasonCounts:catalog.counts)
            // Validate actual TMDB addresses, including holes in non-contiguous season numbering.
            for number in Set(rows.flatMap { $0.tmdbEpisodes.map(\.season) }) {
                let actual = try await CatalogAPI.shared.episodes(tmdb,season:number)
                let ids = Set(actual.map(\.number))
                guard rows.flatMap(\.tmdbEpisodes).filter({ $0.season == number }).allSatisfy({ ids.contains($0.number) }) else { throw APIError.message("映射中有不存在的 TMDB 集") }
            }
            map.updatedAt = Date()
            if await onSave(map,whole || selectedSeasons.count > 1 ? .whole : .season) { dismiss() }
            else { error = "保存失败，请重试" }
        } catch { self.error = error.localizedDescription }
    }
}
