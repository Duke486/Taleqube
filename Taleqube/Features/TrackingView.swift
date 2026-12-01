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
@Observable @MainActor private final class WorkspaceChromeState {
    var layoutTier: LayoutTier = .compact
    var sidebarVisible = false
    var wideNavigation = false
    var selectedDestination: ShelfDestination = .home
    var refreshingPages = Set<ShelfDestination>()
    var openUtility: ((WorkspaceUtilitySheet) -> Void)?
    var openDiscover: (() -> Void)?
    var refreshHandler: ((ShelfDestination) async -> Void)?

    func sync(wide: Bool, sidebarHidden: Bool) {
        let nextVisible = wide && !sidebarHidden
        let nextTier: LayoutTier = wide ? (sidebarHidden ? .regular : .wide) : .compact
        if wideNavigation != wide { wideNavigation = wide }
        if sidebarVisible != nextVisible { sidebarVisible = nextVisible }
        if layoutTier != nextTier { layoutTier = nextTier }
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
    let chrome: WorkspaceChromeState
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
            HStack(spacing:10) {
                Image("BrandMark").resizable().scaledToFit().frame(width:28,height:28)
                Text("Taleqube").font(.system(.title2,design:.rounded).bold())
            }.padding(.vertical,8)
        }
        context.coordinator.owner = controller
        chrome.sync(wide:wide,sidebarHidden:controller.sidebar.isHidden)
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
        if layoutChanged {
            controller.tabBarMinimizeBehavior = wide || UIDevice.current.userInterfaceIdiom == .pad ? .never : .onScrollDown
            coordinator.installTabs()
        }
        chrome.sync(wide:wide,sidebarHidden:controller.sidebar.isHidden)
        if let selected = coordinator.tabs[selection], controller.selectedTab !== selected {
            controller.selectedTab = selected
        }
    }
    final class Coordinator: NSObject, UITabBarControllerDelegate, UITabBarController.Sidebar.Delegate {
        var parent: NativeShelfNavigation
        weak var owner: UITabBarController?
        var bottom: UIHostingController<AnyView>?
        var tabs: [ShelfDestination:UITab] = [:]
        var hosts: [ShelfDestination:UIHostingController<AnyView>] = [:]
        init(_ parent: NativeShelfNavigation) { self.parent = parent }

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
                    let host = UIHostingController(rootView:AnyView(self.parent.content(item)))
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
            parent.chrome.sync(wide:parent.wide,sidebarHidden:owner.sidebar.isHidden)
        }
        func tabBarController(_ tabBarController: UITabBarController, didSelectTab selectedTab: UITab, previousTab: UITab?) {
            guard let item = tabs.first(where:{ $0.value === selectedTab })?.key else { return }
            if parent.selection != item {
                parent.selection = item
            }
        }
        func tabBarController(_ tabBarController: UITabBarController, sidebarVisibilityWillChange sidebar: UITabBarController.Sidebar, animator: any UITabBarController.Sidebar.Animating) {
            parent.chrome.sync(wide:parent.wide,sidebarHidden:sidebar.isHidden)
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
private struct ShelfTabHost: View {
    let item: ShelfDestination
    @Environment(WorkspaceChromeState.self) private var chrome

    var body: some View {
        Group {
            if chrome.wideNavigation {
                ShelfPageContainer(item:item)
            } else {
                NavigationStack { ShelfPageContainer(item:item) }
            }
        }
        .environment(\.tqLayoutTier,chrome.layoutTier)
        .environment(\.shelfSidebarVisible,chrome.sidebarVisible)
        .tint(Color.accentColor)
    }
}
private struct SidebarFooterView: View {
    @Environment(TrackingStore.self) private var tracker
    @Environment(WorkspaceChromeState.self) private var chrome
    @Environment(\.workTransition) private var workTransition

    private var expired: [Catalog] { AccountHealth.shared.expiredPlatforms }

    var body: some View {
        GlassEffectContainer(spacing:8) {
            HStack(spacing:8) {
                Button { chrome.openUtility?(.settings) } label: {
                    HStack(spacing:8) {
                        Image(systemName:"gearshape")
                        Text(expired.isEmpty ? "设置" : "需重新登录")
                            .lineLimit(1)
                        if !expired.isEmpty {
                            Circle().fill(.red).frame(width:7,height:7)
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth:.infinity,minHeight:44)
                    .padding(.horizontal,14)
                    .tqGlass(in:Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sidebar.settings")
                .accessibilityLabel(expired.isEmpty ? "设置" : "设置，登录失效：" + expired.map(\.title).joined(separator:"、"))
                .modifier(WorkTransitionSource(id:"settings",namespace:workTransition?.namespace))

                Button { chrome.openUtility?(.deliveries) } label: {
                    Image(systemName:"clock.arrow.circlepath")
                        .font(.body.weight(.medium))
                        .frame(width:44,height:44)
                        .tqGlass(in:Circle())
                        .overlay(alignment:.topTrailing) {
                            if tracker.deliveryErrorCount > 0 {
                                Text(String(tracker.deliveryErrorCount))
                                    .font(.caption2.bold()).foregroundStyle(.white)
                                    .padding(.horizontal,5).frame(minWidth:18,minHeight:18)
                                    .background(.red,in:Capsule())
                                    .offset(x:3,y:-3)
                                    .allowsHitTesting(false).accessibilityHidden(true)
                            }
                        }
                }
                .buttonStyle(.plain)
                .help("同步记录")
                .accessibilityIdentifier("sidebar.deliveries")
                .accessibilityLabel("同步记录")
                .accessibilityValue("\(tracker.deliveryErrorCount) 个未处理错误")
                .modifier(WorkTransitionSource(id:"deliveries",namespace:workTransition?.namespace))
            }
        }
        .padding(.horizontal,16).padding(.bottom,12)
    }
}
private struct ShelfPageContainer: View {
    let item: ShelfDestination
    @Environment(TrackingStore.self) private var tracker
    @Environment(WorkspaceChromeState.self) private var chrome
    @Environment(\.workTransition) private var workTransition

    private var refreshing: Bool { chrome.refreshingPages.contains(item) }
    private var expired: [Catalog] { AccountHealth.shared.expiredPlatforms }

    var body: some View {
        let phoneHome = item == .home && UIDevice.current.userInterfaceIdiom == .phone
        Group {
            switch item {
            case .home: HomeTabView(phoneHome:phoneHome)
            case .library: LibraryTabView()
            case .discover: CatalogBrowserView().navigationTitle(item.title)
            case .anilist: PlatformShelfView(source:.anilist).navigationTitle(item.title)
            case .trakt: PlatformShelfView(source:.trakt).navigationTitle(item.title)
            }
        }
        .background(Color(.systemBackground))
        .navigationBarTitleDisplayMode(item == .home ? .inline : .large)
        .navigationBarBackButtonHidden(chrome.wideNavigation)
        .scrollEdgeEffectHidden(item == .home,for:.top)
        .toolbar {
            if chrome.wideNavigation && item != .library {
                ToolbarItem(placement:.primaryAction) {
                    Button { Task { await chrome.refreshHandler?(item) } } label: {
                        ZStack {
                            Image(systemName:"arrow.clockwise").opacity(refreshing || tracker.loadingLibrary || !tracker.browsingRequests.isEmpty ? 0 : 1)
                            if refreshing || tracker.loadingLibrary || !tracker.browsingRequests.isEmpty { ProgressView() }
                        }.frame(minWidth:44,minHeight:44)
                    }.accessibilityLabel("刷新").accessibilityIdentifier("workspace.refresh").disabled(refreshing)
                }
            }
        }
        .modifier(WorkspaceUtilityToolbar { deliveriesButton; settingsButton })
        .refreshable { await chrome.refreshHandler?(item) }
    }

    private var settingsButton: some View {
        Button { chrome.openUtility?(.settings) } label: {
            Label("设置",systemImage:"gearshape")
                .labelStyle(.iconOnly)
                .frame(width:44,height:44)
                .contentShape(Rectangle())
        }
        .overlay(alignment:.topTrailing) {
            if !expired.isEmpty {
                Image(systemName:"exclamationmark.circle.fill").font(.caption).foregroundStyle(.white,.red).allowsHitTesting(false)
            }
        }
        .accessibilityLabel(expired.isEmpty ? "设置" : "设置，登录失效：" + expired.map(\.title).joined(separator:"、"))
        .modifier(WorkTransitionSource(id:"settings",namespace:workTransition?.namespace))
        .help("设置").accessibilityIdentifier("sidebar.settings")
    }

    private var deliveriesButton: some View {
        Button { chrome.openUtility?(.deliveries) } label: {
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
        }
        .modifier(WorkTransitionSource(id:"deliveries",namespace:workTransition?.namespace))
        .help("同步记录").accessibilityIdentifier("sidebar.deliveries")
        .accessibilityLabel("同步记录")
        .accessibilityValue("\(tracker.deliveryErrorCount) 个未处理错误")
    }
}
struct TrackingView: View {
    @Namespace private var workZoom
    @State private var workSource = ""
    @State private var chrome = WorkspaceChromeState()

    @Environment(TrackingStore.self) private var tracker
    @Environment(AppStore.self) private var appStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var size
    @AppStorage("workspace.destination") private var destination: ShelfDestination = .home
    @State private var utilitySheet: WorkspaceUtilitySheet?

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
    private var transitionContext: WorkTransitionContext {
        WorkTransitionContext(namespace:workZoom,open:{ work,source in
            workSource = source; tracker.selected = work
        })
    }
    private func presentPendingArchive() {
        guard tracker.pendingArchiveURL != nil, tracker.selected == nil else { return }
        utilitySheet = .settings
    }
    private func configureChrome() {
        chrome.selectedDestination = destination
        chrome.openUtility = { sheet in utilitySheet = sheet }
        chrome.openDiscover = { destination = .discover }
        chrome.refreshHandler = { item in await refreshPage(item) }
        #if targetEnvironment(macCatalyst)
        chrome.sync(wide:true,sidebarHidden:false)
        #endif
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
            .safeAreaInset(edge:.bottom) { SidebarFooterView() }
            .navigationSplitViewColumnWidth(min:180,ideal:220,max:300)
        } detail: {
            NavigationStack { ShelfPageContainer(item:destination) }
        }
        .environment(chrome)
        .environment(\.tqLayoutTier,.wide)
        .environment(\.shelfSidebarVisible,true)
        .background(MacWindowConfiguration())
        #else
        NativeShelfNavigation(selection:$destination,wide:usesWideNavigation,chrome:chrome) { item in
            ShelfTabHost(item:item)
                .environment(tracker)
                .environment(appStore)
                .environment(chrome)
                .environment(\.workTransition,transitionContext)
        } footer: {
            SidebarFooterView()
                .environment(tracker)
                .environment(chrome)
                .environment(\.workTransition,transitionContext)
        }
        #endif
    }
    var body: some View {
        navigation
        // Let UIKit own safe-area insets once, including its translucent bars.
        // Applying SwiftUI's outer safe area clips the entire controller first.
        #if !targetEnvironment(macCatalyst)
        .ignoresSafeArea(.container)
        #endif
        .onReceive(NotificationCenter.default.publisher(for: .tqOpenSettings)) { _ in utilitySheet = .settings }
        .onAppear { configureChrome(); normalizeCompactDestination(); presentPendingArchive() }
        .onChange(of:destination) { _,value in chrome.selectedDestination = value }
        .onChange(of:tracker.pendingArchiveURL) { _,_ in presentPendingArchive() }
        .onChange(of:tracker.selected) { _,_ in presentPendingArchive() }
        .onChange(of:size) { _,_ in normalizeCompactDestination() }
        .environment(chrome)
        .environment(\.workTransition,transitionContext)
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
            configureChrome()
            if Credentials.read("anilist.token").isEmpty, let token = TokenVault.read() { try? Credentials.write("anilist.token",token) }
            async let history:Void = tracker.refreshHistory()
            async let home:Void = tracker.loadHome()
            async let library:Void = tracker.refreshLibrary()
            _ = await (history,home,library)
        }
        .onChange(of:tracker.keyboardRefreshRequest) { _,_ in Task { await refreshPage(destination) } }
        .onChange(of:tracker.searchFocusRequest) { _,_ in destination = .discover }
        .onChange(of:phase) { if phase == .active { Task { await tracker.refreshHistory() } } }
    }
    private func normalizeCompactDestination() {
        if !usesWideNavigation && !ShelfDestination.tabs.contains(destination) { destination = .library }
    }
    private func refreshPage(_ item:ShelfDestination) async {
        guard chrome.refreshingPages.insert(item).inserted else { return }
        defer { chrome.refreshingPages.remove(item) }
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
}
private struct HomeTabView: View {
    let phoneHome: Bool
    @Environment(TrackingStore.self) private var tracker
    @Environment(WorkspaceChromeState.self) private var chrome
    @Environment(\.workTransition) private var workTransition
    @Environment(\.tqLayoutTier) private var tier
    @ScaledMetric(relativeTo:.title2) private var featureHeight: CGFloat = UIDevice.current.userInterfaceIdiom == .phone ? 404 : 420
    @State private var featuredPage = 0
    @State private var homeWidth: CGFloat = 1024
    @State private var homeResult: (key:HomeRowsKey,rows:HomeLibraryRows)?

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
        guard chrome.selectedDestination == .home else { return nil }
        let key = homeRowsKey
        return homeResult?.key == key ? nil : key
    }

    var body: some View {
        ScrollView { home }
            .ignoresSafeArea(.container,edges:.top)
            .navigationTitle(ShelfDestination.home.title)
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
    }

    private var home: some View {
        VStack(alignment:.leading,spacing:UIDevice.current.userInterfaceIdiom == .phone ? 16 : 36) {
            let featured = Array(MediaLanguage.merge(tracker.recent.map(\.0),tracker.homeRecommendations).prefix(5))
            if !featured.isEmpty {
                ZStack(alignment:.bottomTrailing) {
                    TabView(selection:$featuredPage) {
                        ForEach(Array(featured.enumerated()),id:\.element.id) { index, work in
                            HomeFeature(work:work) {
                                if let workTransition { workTransition.open(work,"featured:\(work.id)") }
                                else { tracker.selected = work }
                            }
                            .modifier(WorkTransitionSource(id:"featured:\(work.id)",namespace:workTransition?.namespace))
                            .tag(index)
                        }
                    }.tabViewStyle(.page(indexDisplayMode:.never)).frame(height:chrome.wideNavigation ? min(560,max(420,homeWidth * 0.42)) : featureHeight)

                    if featured.count > 1 {
                        HStack(spacing:6) {
                            ForEach(featured.indices,id:\.self) { index in
                                Button {
                                    withAnimation(.snappy(duration:0.25)) { featuredPage = index }
                                } label: {
                                    Capsule().fill(Color.white.opacity(featuredPage == index ? 1 : 0.48))
                                        .frame(width:featuredPage == index ? 16 : 6,height:6)
                                        .frame(minWidth:16,minHeight:22)
                                        .contentShape(.rect)
                                }.buttonStyle(.plain)
                                    .accessibilityLabel("第 \(index + 1) 页，共 \(featured.count) 页")
                                    .accessibilityAddTraits(featuredPage == index ? [.isSelected] : [])
                            }
                        }
                        .padding(.horizontal,8).padding(.vertical,2)
                        .tqGlass(.media,interactive:true,tint:.black.opacity(0.24))
                        .padding(.trailing,tier.inset).padding(.bottom,20)
                    }
                }
                .onGeometryChange(for:CGFloat.self,of:{ $0.size.width }) { homeWidth = $0 }
                .onChange(of:featured.map(\.id)) { _, _ in featuredPage = 0 }
            } else {
                ContentUnavailableView {
                    Label("发现电影与剧集", systemImage: "sparkles.tv")
                } description: { Text("搜索各平台作品，加入你的资料库。") } actions: {
                    Button("发现作品") { chrome.openDiscover?() }.buttonStyle(.glassProminent)
                }.frame(height:420)
            }
            VStack(alignment:.leading,spacing:chrome.wideNavigation ? 40 : 32) {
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
        }
    }

    @ViewBuilder private func homeRow(_ title:String,works:[Work],personal:Bool = false,recent:Bool = false) -> some View {
        if !works.isEmpty {
            VStack(alignment:.leading,spacing:16) {
                TQSectionHeader(title)
                WorkShelf(works:works,personal:personal,recent:recent,horizontal:true)
            }
        }
    }
}
private struct LibraryTabView: View {
    @Environment(TrackingStore.self) private var tracker
    @Environment(WorkspaceChromeState.self) private var chrome
    @Environment(\.tqLayoutTier) private var tier
    @State private var libraryMedia = "影视"
    @State private var selecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var deletingIDs: Set<String> = []
    @State private var libraryFilter = "全部"
    @State private var matchingFilter = ""
    @State private var libraryQuery = ""
    @State private var librarySort: LibrarySort = .added
    @State private var bookFilter: BookFilter = .all
    @State private var libraryResult: (key:LibraryQuery,works:[Work])?
    @FocusState private var searchFocused: Bool

    private struct LibraryQuery: Equatable {
        let revision:[UUID]
        let media:String
        let book:BookFilter
        let status:String
        let matching:String
        let search:String
        let sort:LibrarySort
    }

    private var libraryRequest: LibraryQuery {
        LibraryQuery(revision:tracker.libraryListRevision,media:libraryMedia,book:bookFilter,status:libraryFilter,matching:matchingFilter,search:libraryQuery,sort:librarySort)
    }
    private var pendingLibraryRequest: LibraryQuery? {
        guard chrome.selectedDestination == .library else { return nil }
        let key = libraryRequest
        return libraryResult?.key == key ? nil : key
    }
    private var records: [Work] { libraryResult?.works ?? [] }
    private var libraryResultsCurrent: Bool { libraryResult?.key == libraryRequest }

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                if tier == .regular {
                    TQInlineSearchField(query:$libraryQuery,prompt:"搜索资料库",focus:$searchFocused)
                        .tqPageInset()
                }
                libraryFilters
                library.tqPageInset(.horizontal).padding(.bottom,TQ.Spacing.xl)
            }
            .padding(.top,TQ.Spacing.xs)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.soft,for:.top)
        .modifier(TQPageSearch(query:$libraryQuery,prompt:"搜索资料库",focus:$searchFocused))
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
        .navigationTitle(selecting ? "已选择 \(selectedIDs.count) 部" : ShelfDestination.library.title)
        .navigationSubtitle("\(records.count) 部作品")
        .toolbar {
            if !chrome.wideNavigation && UIDevice.current.userInterfaceIdiom != .phone {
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
        .onChange(of:chrome.selectedDestination) { _,value in
            if value != .library { selecting = false; selectedIDs = [] }
        }
        .task(id:"\(libraryMedia):\(bookFilter.rawValue)") {
            if libraryMedia == "书籍" && bookFilter != .all { await tracker.resolveLibraryBookFormats() }
        }
        .task(id:pendingLibraryRequest) {
            guard let request = pendingLibraryRequest else { return }
            let works = await tracker.filteredWorks(media:request.media,bookFilter:request.book,status:request.status,matching:request.matching,query:request.search,sort:request.sort)
            guard !Task.isCancelled, request == libraryRequest else { return }
            libraryResult = (request,works)
            selectedIDs.formIntersection(Set(works.map(\.id)))
            if works.isEmpty { selecting = false }
        }
    }

    private var library: some View {
        VStack(alignment:.leading,spacing:18) {
            if !chrome.wideNavigation && UIDevice.current.userInterfaceIdiom == .phone {
                HStack(spacing:12) {
                    phonePlatformLink(.anilist)
                    phonePlatformLink(.trakt)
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
        VStack(alignment:.leading,spacing:6) {
            ShelfTabs(values:["影视","书籍"],selection:$libraryMedia,title:{ $0 })
                .frame(maxWidth:tier == .compact ? .infinity : 280,alignment:.leading)
                .onChange(of:libraryMedia) { _,_ in selectedIDs = []; selecting = false; matchingFilter = "" }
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
                        .font(.subheadline).frame(minHeight:44)
                }
            }
        }.tqPageInset()
    }

    private var libraryBatchBar: some View {
        TQFloatingActionBar {
            Menu {
                ForEach(["计划中","进行中","已完成","已暂停","已放弃","重温中"],id:\.self) { status in
                    Button { let ids = selectedIDs; Task { await tracker.updateStatus(ids,to:status) } } label: { StatusMenuLabel(status:status) }
                }
            } label: {
                Label("状态",systemImage:"circle.grid.2x2")
                    .padding(.horizontal,10).frame(minHeight:40).contentShape(.capsule)
            }
            if let platform = Catalog(rawValue:matchingFilter) {
                Button {
                    let ids = selectedIDs.intersection(Set(records.map(\.id)))
                    Task { await tracker.setNoEntry(ids,platform:platform) }
                } label: {
                    Label("将 " + platform.title + " 设为无条目",systemImage:"minus.circle")
                        .padding(.horizontal,10).frame(minHeight:40).contentShape(.capsule)
                }
            }
            Spacer(minLength:0)
            Button(role:.destructive) { deletingIDs = selectedIDs } label: {
                Label("删除所选",systemImage:"trash")
                    .padding(.horizontal,10).frame(minHeight:40).contentShape(.capsule)
            }.foregroundStyle(.red)
        }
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
            .background(Color(.secondarySystemBackground),in:.rect(cornerRadius:TQ.Radius.still))
            .overlay { RoundedRectangle(cornerRadius:TQ.Radius.still).strokeBorder(.primary.opacity(0.06),lineWidth:0.5) }
            .contentShape(.rect(cornerRadius:TQ.Radius.still))
        }.buttonStyle(.plain).accessibilityIdentifier("library.platform." + source.rawValue)
    }

    private func phonePlatform(_ source:Catalog) -> some View {
        PlatformShelfView(source:source)
            .background(Color(.systemBackground)).navigationTitle(source.title).inlineNavigationTitle()
            .refreshable { await tracker.refreshLibrary() }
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
            MediaHero(work:tracker.display(work),backdrop:backdrop,compact:true,detailCTA:"查看详情")
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottom)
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
