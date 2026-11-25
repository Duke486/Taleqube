import SwiftUI

enum ShelfDestination: Int, CaseIterable, Identifiable {
    case home, discover, library, anilist, trakt
    static var tabs: [ShelfDestination] { [.home,.discover,.library] }
    var id: Int { rawValue }
    var title: String { switch self { case .home: "首页"; case .discover: "发现"; case .library: "资料库"; case .anilist: "AniList"; case .trakt: "Trakt" } }
    var icon: String { switch self { case .home: "house"; case .discover: "magnifyingglass"; case .library: "books.vertical"; case .anilist: "book.closed"; case .trakt: "play.tv" } }
}
private enum WorkspaceSheet: Identifiable {
    case settings, deliveries, work(Work)
    var id:String { switch self { case .settings: "settings"; case .deliveries: "deliveries"; case .work(let work): work.id } }
}
private enum WorkspaceUtilitySheet {
    case settings, deliveries
}
struct WorkTransitionContext: Sendable {
    let namespace: Namespace.ID
    let open: @MainActor @Sendable (Work,String) -> Void
}
private struct WorkTransitionKey: EnvironmentKey { static let defaultValue: WorkTransitionContext? = nil }
extension EnvironmentValues {
    var workTransition: WorkTransitionContext? {
        get { self[WorkTransitionKey.self] }
        set { self[WorkTransitionKey.self] = newValue }
    }
}
struct WorkTransitionSource: ViewModifier {
    let id: String
    let namespace: Namespace.ID?
    @ViewBuilder func body(content:Content) -> some View {
        if let namespace { content.matchedTransitionSource(id:id,in:namespace) }
        else { content }
    }
}
@MainActor private enum PlatformNavigationIcon {
    static let anilist = image("Platform-anilist")
    static let trakt = image("Platform-trakt")
    private static func image(_ name: String) -> UIImage {
        let size = CGSize(width:22,height:22)
        let format = UIGraphicsImageRendererFormat(); format.scale = 3
        return UIGraphicsImageRenderer(size:size,format:format).image { _ in
            UIImage(named:name)?.draw(in:CGRect(origin:.zero,size:size))
        }.withRenderingMode(.alwaysOriginal)
    }
}
private struct ShelfSidebarVisibleKey: EnvironmentKey { static let defaultValue = false }
private extension EnvironmentValues {
    var shelfSidebarVisible: Bool {
        get { self[ShelfSidebarVisibleKey.self] }
        set { self[ShelfSidebarVisibleKey.self] = newValue }
    }
}
// A tab group's children are peers, not a drill-down navigation stack.
// UIKit may push a lazily created child the first time it is selected.
private final class ShelfImmediateTransition: NSObject, UIViewControllerAnimatedTransitioning {
    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval { 0 }
    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        guard let destination = transitionContext.viewController(forKey:.to),
              let view = transitionContext.view(forKey:.to) else {
            transitionContext.completeTransition(false)
            return
        }
        UIView.performWithoutAnimation {
            view.transform = .identity
            view.frame = transitionContext.finalFrame(for:destination)
            transitionContext.containerView.addSubview(view)
            view.layoutIfNeeded()
        }
        transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
    }
}
private final class ShelfTabNavigationController: UINavigationController, UINavigationControllerDelegate {
    override func viewDidLoad() {
        super.viewDidLoad()
        navigationBar.prefersLargeTitles = true
        delegate = self
    }
    func navigationController(_ navigationController: UINavigationController, animationControllerFor operation: UINavigationController.Operation, from fromVC: UIViewController, to toVC: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        ShelfImmediateTransition()
    }
    override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        super.pushViewController(viewController,animated:false)
    }
    override func setViewControllers(_ viewControllers: [UIViewController], animated: Bool) {
        super.setViewControllers(viewControllers,animated:false)
    }
    override func popViewController(animated: Bool) -> UIViewController? {
        super.popViewController(animated:false)
    }
    override func popToViewController(_ viewController: UIViewController, animated: Bool) -> [UIViewController]? {
        super.popToViewController(viewController,animated:false)
    }
    override func popToRootViewController(animated: Bool) -> [UIViewController]? {
        super.popToRootViewController(animated:false)
    }
}
private struct NativeShelfNavigation<Content: View, Footer: View>: UIViewControllerRepresentable {
    @Binding var selection: ShelfDestination
    let wide: Bool
    @ViewBuilder var content: (ShelfDestination) -> Content
    @ViewBuilder var footer: () -> Footer

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UITabBarController {
        let controller = UITabBarController()
        controller.mode = .tabSidebar
        controller.tabBarMinimizeBehavior = wide || UIDevice.current.userInterfaceIdiom == .pad ? .never : .onScrollDown
        controller.delegate = context.coordinator
        controller.sidebar.delegate = context.coordinator
        controller.sidebar.preferredLayout = .tile
        controller.sidebar.isHidden = !wide
        controller.sidebar.headerContentConfiguration = UIHostingConfiguration {
            HStack(spacing:10) { Image("BrandMark").resizable().scaledToFit().frame(width:28,height:28); Text("Taleqube").font(.system(.title2,design:.rounded).bold()) }.padding(.vertical,8)
        }
        context.coordinator.owner = controller
        context.coordinator.installTabs()
        let bottom = UIHostingController(rootView:AnyView(footer().tint(Color.accentColor)))
        bottom.sizingOptions = .intrinsicContentSize
        bottom.view.backgroundColor = .clear
        controller.addChild(bottom)
        controller.sidebar.bottomBarView = bottom.view
        bottom.didMove(toParent:controller)
        context.coordinator.bottom = bottom
        return controller
    }
    func updateUIViewController(_ controller: UITabBarController, context: Context) {
        let coordinator = context.coordinator
        let layoutChanged = coordinator.parent.wide != wide
        coordinator.parent = self
        if layoutChanged { coordinator.installTabs() }
        coordinator.updateContent(for:selection)
        if let selected = coordinator.tabs[selection], controller.selectedTab !== selected {
            controller.selectedTab = selected
        }
        coordinator.bottom?.rootView = AnyView(footer().tint(Color.accentColor))
    }
    final class Coordinator: NSObject, UITabBarControllerDelegate, UITabBarController.Sidebar.Delegate {
        var parent: NativeShelfNavigation
        weak var owner: UITabBarController?
        var bottom: UIHostingController<AnyView>?
        var tabs: [ShelfDestination:UITab] = [:]
        var hosts: [ShelfDestination:UIHostingController<AnyView>] = [:]
        init(_ parent: NativeShelfNavigation) { self.parent = parent }
        private func root(_ item: ShelfDestination) -> AnyView {
            AnyView(parent.content(item).environment(\.tqLayoutTier, parent.wide ? (owner?.sidebar.isHidden == false ? .wide : .regular) : .compact).environment(\.shelfSidebarVisible,parent.wide && owner?.sidebar.isHidden == false))
        }
        func updateContent(for item:ShelfDestination) {
            hosts[item]?.rootView = root(item)
        }
        func installTabs() {
            guard let owner else { return }
            for item in ShelfDestination.allCases where tabs[item] == nil {
                let image: UIImage? = switch item {
                case .anilist: PlatformNavigationIcon.anilist
                case .trakt: PlatformNavigationIcon.trakt
                default: UIImage(systemName:item.icon)
                }
                let tab = UITab(title:item.title,image:image,identifier:"workspace.\(item.rawValue)") { [weak self] _ in
                    guard let self else { return UIViewController() }
                    if let host = self.hosts[item] { return host }
                    let host = UIHostingController(rootView:self.root(item))
                    self.hosts[item] = host
                    return host
                }
                tab.preferredPlacement = .fixed
                tab.allowsHiding = false
                tabs[item] = tab
            }
            if parent.wide {
                let main = UITabGroup(title:"浏览",image:nil,identifier:"workspace.browse",children:ShelfDestination.tabs.compactMap { tabs[$0] },viewControllerProvider:{ _ in UIViewController() })
                let platforms = UITabGroup(title:"平台",image:nil,identifier:"workspace.platforms",children:[tabs[.anilist]!,tabs[.trakt]!],viewControllerProvider:{ _ in UIViewController() })
                for group in [main,platforms] {
                    let navigation = ShelfTabNavigationController()
                    // This is the single navigation bar for the group's pages.
                    // UIKit can integrate it with the top tab bar when the sidebar closes.
                    navigation.setNavigationBarHidden(false,animated:false)
                    group.managingNavigationController = navigation
                    group.preferredPlacement = .sidebarOnly
                    group.sidebarAppearance = .rootSection
                    group.allowsReordering = false
                    group.allowsHiding = false
                }
                owner.setTabs([main,platforms],animated:false)
            } else {
                owner.setTabs(ShelfDestination.tabs.compactMap { tabs[$0] },animated:false)
            }
            owner.selectedTab = tabs[parent.selection] ?? tabs[.home]
        }
        func tabBarController(_ tabBarController: UITabBarController, didSelectTab selectedTab: UITab, previousTab: UITab?) {
            guard let item = tabs.first(where:{ $0.value === selectedTab })?.key else { return }
            if parent.selection != item {
                updateContent(for:item)
                parent.selection = item
            }
        }
        func tabBarController(_ tabBarController: UITabBarController, sidebarVisibilityWillChange sidebar: UITabBarController.Sidebar, animator: any UITabBarController.Sidebar.Animating) {
            // Update inside the system transition, without a second queued layout pass.
            updateContent(for:parent.selection)
        }
    }
}
private struct WorkspaceUtilityToolbar<Utilities: View>: ViewModifier {
    @Environment(\.shelfSidebarVisible) private var sidebarVisible
    @ViewBuilder var utilities: () -> Utilities

    func body(content: Content) -> some View {
        content.toolbar {
            if !sidebarVisible {
                ToolbarItemGroup(placement:.primaryAction) { utilities() }
            }
        }
    }
}
struct TrackingView: View {
    @Namespace private var workZoom
    @State private var workSource = ""

    @Environment(TrackingStore.self) private var tracker
    @Environment(AppStore.self) private var appStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var size
    @AppStorage("workspace.destination") private var destination: ShelfDestination = .home
    @State private var utilitySheet: WorkspaceUtilitySheet?
    @State private var libraryMedia = "影视"
    @State private var selecting = false
    @State private var refreshingPages = Set<ShelfDestination>()
    private var refreshing:Bool { refreshingPages.contains(destination) }
    @ScaledMetric(relativeTo:.title2) private var featureHeight: CGFloat = UIDevice.current.userInterfaceIdiom == .phone ? 360 : 410
    @State private var featuredPage = 0
    @State private var selectedIDs: Set<String> = []
    @State private var deletingIDs: Set<String> = []
    @State private var libraryFilter = "全部"
    @State private var matchingFilter = ""
    @State private var libraryQuery = ""
    @State private var librarySort: LibrarySort = .added
    @State private var bookFilter: BookFilter = .all
    @State private var libraryResult:(key:LibraryQuery,works:[Work])?
    @State private var homeResult:(key:HomeRowsKey,rows:HomeLibraryRows)?

    private struct LibraryQuery: Equatable {
        let revision:[UUID]
        let media:String
        let book:BookFilter
        let status:String
        let matching:String
        let search:String
        let sort:LibrarySort
    }

    private struct HomeLibraryRows {
        var movies:[Work] = []
        var books:[Work] = []
        var watching:[Work] = []
        var reading:[Work] = []
        var dailyMovies:[Work] = []
        var dailyBooks:[Work] = []
    }

    private struct HomeRowsKey: Equatable {
        let revision:UUID
        let day:Double
    }

    private var homeRowsKey: HomeRowsKey {
        HomeRowsKey(revision:tracker.backup.recordsRevision,day:Calendar.current.startOfDay(for:Date()).timeIntervalSince1970)
    }
    private var pendingHomeRowsKey: HomeRowsKey? {
        guard destination == .home else { return nil }
        let key = homeRowsKey
        return homeResult?.key == key ? nil : key
    }
    private var pendingLibraryRequest: LibraryQuery? {
        guard destination == .library else { return nil }
        let key = libraryRequest
        return libraryResult?.key == key ? nil : key
    }
    private var usesWideNavigation: Bool {
        #if targetEnvironment(macCatalyst)
        true
        #else
        size == .regular
        #endif
    }
    private var sheetDestination: WorkspaceSheet? {
        switch utilitySheet {
        case .settings: return .settings
        case .deliveries: return .deliveries
        case nil: break
        }
        if let work = tracker.selected { return .work(tracker.detailWork(for:work)) }
        return nil
    }
    private var presentedSheet: Binding<WorkspaceSheet?> {
        // Read state during body evaluation so button actions invalidate the presenter.
        let currentSheet = sheetDestination
        return Binding(get: { currentSheet }, set: { value in
            if value == nil {
                if utilitySheet != nil { utilitySheet = nil }
                else { tracker.selected = nil }
            }
        })
    }
    private func presentPendingArchive() {
        guard tracker.pendingArchiveURL != nil, tracker.selected == nil else { return }
        utilitySheet = .settings
    }
    @ViewBuilder private var navigation: some View {
        #if targetEnvironment(macCatalyst)
        NavigationSplitView {
            List(selection: Binding<ShelfDestination?>(get: { destination }, set: { if let value = $0 { destination = value } })) {
                Section("浏览") {
                    ForEach(ShelfDestination.tabs) { item in Label(item.title,systemImage:item.icon).tag(item) }
                }
                Section("平台") {
                    ForEach([ShelfDestination.anilist,.trakt]) { item in Label(item.title,systemImage:item.icon).tag(item) }
                }
            }
            .navigationTitle("Taleqube")
            .safeAreaInset(edge:.bottom) { sidebarFooter }
            .navigationSplitViewColumnWidth(min:180,ideal:220,max:300)
        } detail: {
            NavigationStack { page(destination) }
        }
        .environment(\.tqLayoutTier,.wide)
        .background(MacWindowConfiguration())
        #else
        NativeShelfNavigation(selection:$destination,wide:usesWideNavigation) { item in
            Group {
                if usesWideNavigation {
                    page(item)
                } else {
                    NavigationStack { page(item) }
                }
            }
                .environment(tracker)
                .environment(\.workTransition,WorkTransitionContext(namespace:workZoom,open:{ work,source in
                    workSource = source; tracker.selected = work
                }))
                .tint(Color.accentColor)
        } footer: { sidebarFooter }
        #endif
    }
    @Namespace private var footerGlass
    private var sidebarFooter: some View {
        GlassEffectContainer(spacing:8) {
            HStack(spacing:0) {
                sidebarSettingsButton.frame(maxWidth:.infinity,minHeight:48)
                    .tqGlass().glassEffectUnion(id:"footer",namespace:footerGlass)
                Divider().frame(height:24)
                deliveriesButton.frame(maxWidth:.infinity,minHeight:48)
                    .tqGlass().glassEffectUnion(id:"footer",namespace:footerGlass)
            }.buttonStyle(.plain)
        }.padding(.horizontal,16).padding(.bottom,12)
    }
    var body: some View {
        navigation
        // Let UIKit own safe-area insets once, including its translucent bars.
        // Applying SwiftUI's outer safe area clips the entire controller first.
        #if !targetEnvironment(macCatalyst)
        .ignoresSafeArea(.container)
        #endif
        .onReceive(NotificationCenter.default.publisher(for: .tqOpenSettings)) { _ in utilitySheet = .settings }
        .onAppear { normalizeCompactDestination(); presentPendingArchive() }
        .onChange(of:tracker.pendingArchiveURL) { _,_ in presentPendingArchive() }
        .onChange(of:tracker.selected) { _,_ in presentPendingArchive() }
        .onChange(of:size) { _,_ in normalizeCompactDestination() }
        .environment(\.workTransition,WorkTransitionContext(namespace:workZoom,open:{ work,source in
            workSource = source; tracker.selected = work
        }))
        .sheet(item:presentedSheet) { sheet in
            Group {
                switch sheet {
                case .deliveries:
                    NavigationStack { DeliveryView().toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { utilitySheet = nil } } } }
                        .presentationDetents([.large]).presentationSizing(.form)
                        .navigationTransition(.zoom(sourceID:"deliveries",in:workZoom))
                case .settings: ConnectionsView().presentationSizing(.form).presentationDetents([.large])
                        .navigationTransition(.zoom(sourceID:"settings",in:workZoom))
                case .work(let work): WorkSheet(work:work,fromRecent:workSource.hasPrefix("recent:"))
                        .frame(idealWidth:700,idealHeight:1100)
                        .presentationSizing(.fitted)
                        .presentationDetents([.large])
                        .navigationTransition(.zoom(sourceID:workSource,in:workZoom))
                }
            }
            .environment(tracker)
            .environment(appStore)
        }
        .alert("操作未完成",isPresented:Binding(get:{ tracker.message != nil && tracker.selected == nil && utilitySheet == nil },set:{ if !$0 { tracker.message = nil } })) { Button("好") { tracker.message = nil } } message: { Text(tracker.message ?? "") }
        .task {
            if Credentials.read("anilist.token").isEmpty, let token = TokenVault.read() { try? Credentials.write("anilist.token",token) }
            async let history:Void = tracker.refreshHistory()
            async let home:Void = tracker.loadHome()
            async let library:Void = tracker.refreshLibrary()
            _ = await (history,home,library)
        }
        .onChange(of:tracker.keyboardRefreshRequest) { _,_ in Task { await refreshPage(destination) } }
        .onChange(of:destination) { _,_ in selecting = false; selectedIDs = [] }
        .task(id:"\(libraryMedia):\(bookFilter.rawValue)") { if libraryMedia == "书籍" && bookFilter != .all { await tracker.resolveLibraryBookFormats() } }
        .task(id:pendingLibraryRequest) {
            guard let request = pendingLibraryRequest else { return }
            let works = await tracker.filteredWorks(media:request.media,bookFilter:request.book,status:request.status,matching:request.matching,query:request.search,sort:request.sort)
            guard !Task.isCancelled, request == libraryRequest else { return }
            libraryResult = (request,works)
            selectedIDs.formIntersection(Set(works.map(\.id)))
            if works.isEmpty { selecting = false }
        }
        .task(id:pendingHomeRowsKey) {
            guard let key = pendingHomeRowsKey else { return }
            let records = tracker.backup.records
            let job = Task.detached(priority:.userInitiated) {
                let all = records.values.sorted {
                    if $0.addedAt != $1.addedAt { return ($0.addedAt ?? .distantPast) > ($1.addedAt ?? .distantPast) }
                    return $0.work.title.localizedStandardCompare($1.work.title) == .orderedAscending
                }
                var rows = HomeLibraryRows()
                for record in all {
                    if Task.isCancelled { return rows }
                    let ongoing = record.status == "进行中" || record.status == "重温中"
                    if record.work.kind == .manga {
                        rows.books.append(record.work)
                        if ongoing { rows.reading.append(record.work) }
                    } else {
                        rows.movies.append(record.work)
                        if ongoing { rows.watching.append(record.work) }
                    }
                }
                let works = all.map(\.work)
                rows.dailyMovies = TrackingStore.dailyPicks(works,manga:false,day:key.day)
                rows.dailyBooks = TrackingStore.dailyPicks(works,manga:true,day:key.day)
                return rows
            }
            let result = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
            if !Task.isCancelled, key == homeRowsKey { homeResult = (key,result) }
        }
        .onChange(of:tracker.searchFocusRequest) { _,_ in destination = .discover }
        .onChange(of:phase) { if phase == .active { Task { await tracker.refreshHistory() } } }
    }
    private func normalizeCompactDestination() {
        if !usesWideNavigation && !ShelfDestination.tabs.contains(destination) { destination = .library }
    }
    private var sidebarSettingsButton: some View {
        Button { utilitySheet = .settings } label: {
            Label(AccountHealth.shared.expiredPlatforms.isEmpty ? "设置" : "设置 · 需重新登录",systemImage:"gearshape")
                .font(.subheadline.weight(.medium)).frame(maxWidth:.infinity,minHeight:44)
        }.accessibilityIdentifier("sidebar.settings")
            .accessibilityLabel(AccountHealth.shared.expiredPlatforms.isEmpty ? "设置" : "设置，登录失效：" + AccountHealth.shared.expiredPlatforms.map(\.title).joined(separator:"、"))
            .matchedTransitionSource(id:"settings",in:workZoom)
    }
    private var settingsButton: some View {
        Button { utilitySheet = .settings } label: {
            Label("设置",systemImage:"gearshape")
                .labelStyle(.iconOnly)
                .frame(width:44,height:44)
                .contentShape(Rectangle())
        }
        .overlay(alignment:.topTrailing) {
            if !AccountHealth.shared.expiredPlatforms.isEmpty {
                Image(systemName:"exclamationmark.circle.fill").font(.caption).foregroundStyle(.white,.red).allowsHitTesting(false)
            }
        }
        .accessibilityLabel(AccountHealth.shared.expiredPlatforms.isEmpty ? "设置" : "设置，登录失效：" + AccountHealth.shared.expiredPlatforms.map(\.title).joined(separator:"、"))
        .matchedTransitionSource(id:"settings",in:workZoom).help("设置").accessibilityIdentifier("sidebar.settings")
    }
    private var deliveriesButton: some View {
        Button { utilitySheet = .deliveries } label: {
            Label("同步记录",systemImage:"clock.arrow.circlepath")
                .labelStyle(.iconOnly)
                .frame(width:44,height:44)
                .contentShape(Rectangle())
                .overlay(alignment:.topTrailing) {
                    if tracker.deliveryErrorCount > 0 {
                        Text(String(tracker.deliveryErrorCount)).font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal,5).frame(minWidth:18,minHeight:18).background(.red,in:Capsule())
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
        }.matchedTransitionSource(id:"deliveries",in:workZoom).help("同步记录").accessibilityIdentifier("sidebar.deliveries")
            .accessibilityLabel("同步记录")
            .accessibilityValue("\(tracker.deliveryErrorCount) 个未处理错误")
    }
    private func page(_ item:ShelfDestination) -> some View {
        let phoneHome = item == .home && UIDevice.current.userInterfaceIdiom == .phone
        return Group {
            switch item {
            case .home:
                if phoneHome {
                    ScrollView {
                        home.padding(.top,homeWindowTopInset)
                    }
                    .background { HomeWindowTopInset(top:$homeWindowTopInset).allowsHitTesting(false) }
                    .ignoresSafeArea(.container,edges:.top)
                    .scrollEdgeEffectStyle(.soft,for:.top)
                } else {
                    ScrollView { home }.ignoresSafeArea(.container,edges:.top)
                }
            case .library:
                ScrollView {
                    VStack(alignment:.leading,spacing:8) {
                        TQInlineSearchField(query:$libraryQuery,prompt:"搜索资料库").tqPageInset()
                        libraryFilters
                        library.tqPageInset(.all)
                    }.padding(.top,8)
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge:.bottom,spacing:0) {
                    if selecting { libraryBatchBar.padding(.vertical,8) }
                }
                .confirmationDialog("从资料库删除 \(deletingIDs.count) 部作品？",
                                    isPresented:Binding(get:{ !deletingIDs.isEmpty },set:{ if !$0 { deletingIDs = [] } }),
                                    titleVisibility:.visible,presenting:deletingIDs) { ids in
                    Button("删除",role:.destructive) {
                        Task {
                            await tracker.deleteRecords(ids)
                            selectedIDs.subtract(ids)
                            if selectedIDs.isEmpty { selecting = false }
                        }
                    }
                } message: { _ in Text("删除本机记录和待同步任务，平台收藏保持原状。") }
                .navigationSubtitle("\(records.count) 部作品")
            case .discover: CatalogBrowserView()
            case .anilist: PlatformShelfView(source:.anilist)
            case .trakt: PlatformShelfView(source:.trakt)
            }
        }
        .background(Color(.systemBackground))
        .navigationTitle(item == .library && selecting ? "已选择 \(selectedIDs.count) 部" : item.title)
        .navigationBarTitleDisplayMode(item == .home ? .inline : .large)
        .navigationBarBackButtonHidden(usesWideNavigation)
        .scrollEdgeEffectHidden(!phoneHome,for:.top)
        .toolbar {
            if item == .library {
                if !usesWideNavigation && UIDevice.current.userInterfaceIdiom != .phone {
                    ToolbarItem(placement:.primaryAction) {
                    Menu {
                        NavigationLink("AniList 片单") { phonePlatform(.anilist) }
                        NavigationLink("Trakt 片单") { phonePlatform(.trakt) }
                    } label: { Label("平台片单",systemImage:"arrow.down.square") }
                    }
                }
                if selecting {
                    ToolbarItem(placement:.topBarLeading) {
                    Button(selectedIDs.isSuperset(of:Set(records.map(\.id))) ? "取消全选" : "全选") {
                        let visible = Set(records.map(\.id))
                        if selectedIDs.isSuperset(of:visible) { selectedIDs.subtract(visible) } else { selectedIDs.formUnion(visible) }
                    }
                    }
                }
                ToolbarItem(placement:.primaryAction) {
                    if tracker.translatingTitles || tracker.resolvingBookFormats { ProgressView() }
                    if selecting || !records.isEmpty { Button(selecting ? "完成" : "选择") { selecting.toggle(); selectedIDs = [] } }
                }
            }
            if usesWideNavigation && item != .library {
                ToolbarItem(placement:.primaryAction) {
                    Button { Task { await refreshPage(item) } } label: {
                        ZStack {
                            Image(systemName:"arrow.clockwise").opacity(refreshing || tracker.loadingLibrary || !tracker.browsingRequests.isEmpty ? 0 : 1)
                            if refreshing || tracker.loadingLibrary || !tracker.browsingRequests.isEmpty { ProgressView() }
                        }.frame(minWidth:44,minHeight:44)
                    }.accessibilityLabel("刷新").accessibilityIdentifier("workspace.refresh").disabled(refreshing)
                }
            }
        }
        .modifier(WorkspaceUtilityToolbar { deliveriesButton; settingsButton })
        .refreshable { await refreshPage(item) }
    }
    private func refreshPage(_ item:ShelfDestination) async {
        guard refreshingPages.insert(item).inserted else { return }
        defer { refreshingPages.remove(item) }
        tracker.refreshSource = item == .anilist ? .anilist : item == .trakt ? .trakt : nil
        switch item {
        case .home:
            async let history:Void = tracker.refreshHistory()
            async let home:Void = tracker.loadHome()
            _ = await (history,home)
        case .library: await tracker.refreshLibrary()
        case .anilist,.trakt:
            let source: Catalog = item == .anilist ? .anilist : .trakt
            if tracker.platformDiscovery.contains(source) { tracker.refreshRequest = UUID() }
            else { await tracker.refreshLibrary(source:source) }
        case .discover: tracker.refreshRequest = UUID()
        }
    }
    @State private var homeWidth: CGFloat = 1024
    @State private var homeWindowTopInset: CGFloat = 0
    private var home: some View {
        VStack(alignment:.leading,spacing:UIDevice.current.userInterfaceIdiom == .phone ? 12 : 36) {
            let featured = Array(MediaLanguage.merge(tracker.recent.map(\.0),tracker.homeRecommendations).prefix(5))
            if !featured.isEmpty {
                ZStack(alignment:.bottomTrailing) {
                    TabView(selection:$featuredPage) {
                        ForEach(Array(featured.enumerated()),id:\.element.id) { index, work in
                            HomeFeature(work:work) { workSource = "featured:\(work.id)"; tracker.selected = work }
                                .matchedTransitionSource(id:"featured:\(work.id)",in:workZoom)
                                .tag(index)
                        }
                    }.tabViewStyle(.page(indexDisplayMode:.never)).frame(height:usesWideNavigation ? min(560,max(420,homeWidth * 0.42)) : featureHeight)

                    if featured.count > 1 {
                        HStack(spacing:0) {
                            ForEach(featured.indices,id:\.self) { index in
                                Button {
                                    withAnimation(.easeInOut(duration:0.25)) { featuredPage = index }
                                } label: {
                                    Capsule().fill(Color.white.opacity(featuredPage == index ? 1 : 0.5))
                                        .frame(width:featuredPage == index ? 18 : 6,height:6)
                                        .frame(width:28,height:44)
                                        .contentShape(.rect)
                                }.buttonStyle(.plain)
                                    .accessibilityLabel("第 \(index + 1) 页，共 \(featured.count) 页")
                                    .accessibilityAddTraits(featuredPage == index ? [.isSelected] : [])
                            }
                        }.tqGlass(.media, interactive:false,tint:.black.opacity(0.15)).padding(.trailing,16).padding(.bottom,12)
                    }
                }
                .onGeometryChange(for:CGFloat.self,of:{ $0.size.width }) { homeWidth = $0 }
                .onChange(of:featured.map(\.id)) { _, _ in featuredPage = 0 }
            } else {
                ContentUnavailableView {
                    Label("发现电影与剧集", systemImage: "sparkles.tv")
                } description: { Text("搜索各平台作品，加入你的资料库。") } actions: {
                    Button("发现作品") { destination = .discover }.buttonStyle(.glassProminent)
                }.frame(height:420)

            }
            VStack(alignment:.leading,spacing:usesWideNavigation ? 40 : 32) {
                if !tracker.recent.isEmpty { homeRow("最近观看",works:tracker.recent.map(\.0),recent:true) }
                let homeRows = homeResult?.rows ?? HomeLibraryRows()
                homeRow("最近添加的影视",works:homeRows.movies,personal:true)
                homeRow("最近添加的书籍",works:homeRows.books,personal:true)
                homeRow("继续观看",works:homeRows.watching,personal:true)
                homeRow("继续阅读",works:homeRows.reading,personal:true)
                ForEach([Catalog.tmdb,.anilist,.trakt,.bangumi,.mal]) { source in
                    homeRow(source.title + " 当前推荐",works:tracker.recommendations[source.rawValue] ?? [])
                }
                homeRow("今日随机 · 影视",works:homeRows.dailyMovies,personal:true)
                homeRow("今日随机 · 书籍",works:homeRows.dailyBooks,personal:true)
            }.tqPageInset().padding(.bottom,32)
        }.padding(.top,usesWideNavigation || UIDevice.current.userInterfaceIdiom == .phone ? 0 : ShelfLayout.pageInset)
    }
    @ViewBuilder private func homeRow(_ title:String,works:[Work],personal:Bool = false,recent:Bool = false) -> some View {
        if !works.isEmpty {
            VStack(alignment:.leading,spacing:16) {
                TQSectionHeader(title)
                WorkShelf(works:works,personal:personal,recent:recent,horizontal:true)
            }
        }
    }
    private var libraryRequest: LibraryQuery {
        LibraryQuery(revision:tracker.libraryListRevision,media:libraryMedia,book:bookFilter,status:libraryFilter,matching:matchingFilter,search:libraryQuery,sort:librarySort)
    }
    private var records: [Work] { libraryResult?.works ?? [] }
    private var libraryResultsCurrent: Bool { libraryResult?.key == libraryRequest }
    private var library: some View {
        VStack(alignment:.leading,spacing:18) {
            if !usesWideNavigation {
                if UIDevice.current.userInterfaceIdiom == .phone {
                    HStack(spacing:12) {
                        phonePlatformLink(.anilist)
                        phonePlatformLink(.trakt)
                    }
                }
            }
            if !matchingFilter.isEmpty {
                Text(matchingFilter == "missingEpisodes" ? "缺少集对应 · 部分对应视为已对应" : matchingFilter == "any"
                     ? (libraryMedia == "书籍" ? "任一平台未匹配 · 无条目视为已匹配" : "任一平台未匹配 · TMDB、Trakt 无条目仍视为未关联")
                     : "未关联到 " + (Catalog(rawValue:matchingFilter)?.title ?? "") + (["tmdb","trakt"].contains(matchingFilter) ? " · 无条目仍视为未关联" : " · 无条目视为已匹配"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if records.isEmpty && !libraryResultsCurrent {
                ProgressView().frame(maxWidth:.infinity,minHeight:80)
            } else if records.isEmpty {
                if !matchingFilter.isEmpty || !libraryQuery.isEmpty || libraryFilter != "全部" || (libraryMedia == "书籍" && bookFilter != .all) {
                    ContentUnavailableView {
                        Label("没有匹配的作品",systemImage:"magnifyingglass")
                    } description: { Text("调整搜索词或筛选条件。") } actions: {
                        Button("清除搜索与筛选") { libraryQuery = ""; libraryFilter = "全部"; bookFilter = .all; matchingFilter = "" }
                    }
                } else {
                    ContentUnavailableView("暂无\(libraryMedia)作品",systemImage:"books.vertical",description:Text("在发现页添加作品，或从平台片单导入。"))
                }
            }
            WorkShelf(works:records,personal:true,selecting:selecting,selectedIDs:selectedIDs,
                      onToggle:{ work in if !selectedIDs.insert(work.id).inserted { selectedIDs.remove(work.id) } },
                      onSelect:{ work in selecting = true; selectedIDs.insert(work.id) },
                      onDelete:{ work in deletingIDs = [work.id] })
                .disabled(selecting && !libraryResultsCurrent)
        }
    }
    private var libraryFilters: some View {
        VStack(alignment:.leading, spacing:4) {
            ShelfTabs(values:["影视","书籍"],selection:$libraryMedia,title:{ $0 }).onChange(of:libraryMedia) { _,_ in selectedIDs = []; selecting = false; matchingFilter = "" }
            TQFilterBar {
            if libraryMedia == "书籍" {
                TQFilterChip(title:"类型",value:bookFilter.rawValue,isActive:bookFilter != .all) {
                    Picker("类型",selection:$bookFilter) { ForEach(BookFilter.allCases) { Text($0.rawValue).tag($0) } }
                }
            }
            TQFilterChip(title:"状态",value:libraryFilter,isActive:libraryFilter != "全部") {
                ForEach(["全部","已评分","进行中","计划中","已完成","已暂停","已放弃","重温中"], id: \.self) { value in
                    Button {
                        libraryFilter = value
                    } label: {
                        if libraryFilter == value { Label(value, systemImage: "checkmark") }
                        else { Text(value) }
                    }
                }
            }
            TQFilterChip(title:"匹配检视",value:matchingFilter == "any" ? "任一平台未匹配" : matchingFilter == "missingEpisodes" ? "缺少集对应" : Catalog(rawValue:matchingFilter)?.title ?? "全部作品",isActive:!matchingFilter.isEmpty) {
                    Picker("匹配检视",selection:$matchingFilter) {
                        Text("全部作品").tag("")
                        Text("任一平台未匹配").tag("any")
                        if libraryMedia != "书籍" { Text("缺少集对应").tag("missingEpisodes") }
                        ForEach(Catalog.allCases.filter { libraryMedia != "书籍" || ![Catalog.tmdb,.trakt].contains($0) }) { platform in
                            Label { Text("未关联到 " + platform.title) } icon: { TQPlatformMark(platform:platform) }.tag(platform.rawValue)
                        }
                    }
            }.onChange(of:matchingFilter) { _,_ in selectedIDs = [] }
            TQFilterChip(title:"排序",value:String(librarySort.rawValue.split(separator:"·").first ?? Substring(librarySort.rawValue)),isActive:false,alwaysShowsValue:true) {
                Picker("排序",selection:$librarySort) { ForEach(LibrarySort.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.menu)
            }
            if libraryFilter != "全部" || (libraryMedia == "书籍" && bookFilter != .all) || !matchingFilter.isEmpty || !libraryQuery.isEmpty {
                Button("重置") { libraryQuery = ""; libraryFilter = "全部"; bookFilter = .all; matchingFilter = "" }
            }
            }
        }.tqPageInset()
    }
    private var libraryBatchBar: some View {
        TQFloatingActionBar {
            Menu("状态",systemImage:"circle.grid.2x2") {
                ForEach(["计划中","进行中","已完成","已暂停","已放弃","重温中"],id:\.self) { status in
                    Button { let ids = selectedIDs; Task { await tracker.updateStatus(ids,to:status) } } label: { StatusMenuLabel(status:status) }
                }
            }
            if let platform = Catalog(rawValue:matchingFilter) {
                Button("将 " + platform.title + " 设为无条目",systemImage:"minus.circle") {
                    let ids = selectedIDs.intersection(Set(records.map(\.id)))
                    Task { await tracker.setNoEntry(ids,platform:platform) }
                }
            }
            Button("删除所选",systemImage:"trash",role:.destructive) { deletingIDs = selectedIDs }
        }
        .buttonStyle(.bordered)
        .disabled(selectedIDs.isEmpty || !libraryResultsCurrent)
    }
    private func phonePlatformLink(_ source: Catalog) -> some View {
        NavigationLink { phonePlatform(source) } label: {
            HStack(spacing:8) {
                TQPlatformMark(platform:source)
                Text(source.title + " 片单").font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            }
            .frame(maxWidth:.infinity,minHeight:44)
            .tqGlass()
            .contentShape(.rect(cornerRadius:16))
        }.buttonStyle(.plain).accessibilityIdentifier("library.platform." + source.rawValue)
    }
    private func phonePlatform(_ source:Catalog) -> some View {
        PlatformShelfView(source:source)
            .background(Color(.systemGroupedBackground)).navigationTitle(source.title).inlineNavigationTitle()
            .refreshable { await tracker.refreshLibrary() }
    }
}
private struct HomeWindowTopInset: UIViewRepresentable {
    @Binding var top: CGFloat

    func makeUIView(context:Context) -> InsetView { InsetView() }
    func updateUIView(_ view:InsetView,context:Context) {
        view.report = { if top != $0 { top = $0 } }
        view.reportInset()
    }

    final class InsetView: UIView {
        var report: ((CGFloat) -> Void)?
        private var lastInset: CGFloat?
        override func didMoveToWindow() { super.didMoveToWindow(); reportInset() }
        override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); reportInset() }
        override func layoutSubviews() { super.layoutSubviews(); reportInset() }

        func reportInset() {
            // The window inset covers the status bar and Dynamic Island without adding the navigation bar.
            guard let inset = window?.safeAreaInsets.top, inset != lastInset, report != nil else { return }
            lastInset = inset
            DispatchQueue.main.async { [weak self] in
                guard let self, lastInset == inset else { return }
                report?(inset)
            }
        }
    }
}

private struct HomeFeature: View {
    let work:Work
    let open:() -> Void
    @Environment(TrackingStore.self) private var tracker
    @State private var resolvedBackdrop: String?
    private var backdrop: String {
        resolvedBackdrop ?? ArtworkMetadataCache.shared.snapshot.value(for:work.id)?.images.first?.url ?? work.backdrop ?? ""
    }
    var body: some View {
        Button(action:open) {
            MediaHero(work:tracker.display(work),backdrop:backdrop,compact:true)
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottom)
                .background { ArtworkAmbientBackground(address:backdrop.isEmpty ? work.image : backdrop) }
                .overlay(alignment:.bottomLeading) { Label("查看详情",systemImage:"play.rectangle").padding(12).tqGlass(.media).padding(16) }
                .contentShape(.rect)
        }.buttonStyle(.plain)
            .task(id:work.id) { if backdrop.isEmpty, let artwork = try? await CatalogAPI.shared.artwork(work), !Task.isCancelled { resolvedBackdrop = artwork.images.first?.url }; await tracker.localize(work) }
    }
}

#if targetEnvironment(macCatalyst)
private struct MacWindowConfiguration: UIViewRepresentable {
    func makeUIView(context: Context) -> WindowView { WindowView() }
    func updateUIView(_ view: WindowView, context: Context) { view.configure() }
    final class WindowView: UIView {
        override func didMoveToWindow() { super.didMoveToWindow(); configure() }
        func configure() {
            window?.windowScene?.sizeRestrictions?.minimumSize = CGSize(width:800,height:600)
        }
    }
}
#endif
