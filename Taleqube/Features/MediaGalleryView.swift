import SwiftUI

struct CachedArtwork: View {
    let address: String
    @Environment(\.displayScale) private var displayScale
    var fit = false
    var fullResolution = false
    var progressive = false
    var topBlurExtension: CGFloat? = nil
    var fullyBlurred = false
    var cacheOwner:String?
    var retention:ArtworkRetention = .standard
    var background: Color = Color(.secondarySystemFill)
    var imageCornerRadius: CGFloat = 0
    @State private var image: UIImage?
    @State private var failed = false
    @State private var loadedAddress: String?
    private var displayedImage: UIImage? {
        loadedAddress == address ? image : nil
    }
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                background
                if let image = displayedImage {
                    if fullyBlurred {
                        Image(uiImage:image).resizable().scaledToFill()
                            .frame(width:proxy.size.width,height:proxy.size.height).clipped()
                            .blur(radius:ArtworkTransition.topBlurRadius,opaque:true)
                    }
                    else if let topBlurExtension { TopExtendedArtwork(image:image,extensionHeight:topBlurExtension) }
                    else if progressive { ProgressiveArtwork(image:image) }
                    else {
                        Image(uiImage:image).resizable().aspectRatio(contentMode:fit ? .fit : .fill)
                            .clipShape(.rect(cornerRadius:imageCornerRadius))
                    }
                } else if failed || address.isEmpty {
                    Image(systemName:"photo").font(.title).foregroundStyle(.secondary)
                } else { ProgressView() }
            }.frame(width:proxy.size.width,height:proxy.size.height).clipped()
            .task(id:"\(address)|\((fullResolution ? 0 : PosterCache.pixelBucket(Int(max(proxy.size.width,proxy.size.height) * displayScale))))") {
                failed = false
                guard !address.isEmpty else { return }
                do {
                    let cached = try await PosterCache.shared.image(for:address,owner:cacheOwner,retention:retention,maxPixelSize:(fullResolution ? 0 : PosterCache.pixelBucket(Int(max(proxy.size.width,proxy.size.height) * displayScale))))
                    try Task.checkCancellation()
                    var transaction = Transaction(); transaction.disablesAnimations = true
                    withTransaction(transaction) { image = cached; loadedAddress = address }
                } catch { if !Task.isCancelled { failed = true } }
            }
        }

    }
}
struct MediaHero: View {
    let work: Work
    var backdrop: String
    var showsRating = true
    var compact = false
    var immersive = false
    var topBleed: CGFloat = 0
    var detailCTA: String? = nil
    var theme: ArtworkTheme? = nil
    var editTitle: (() -> Void)? = nil
    var findTitle: (() -> Void)? = nil
    var titleBusy = false
    @State private var heroWidth: CGFloat = 440
    @Environment(\.colorScheme) private var scheme
    @Environment(\.tqLayoutTier) private var tier
    @State private var palette = ArtworkPalette.neutral
    private var banner: String { backdrop.isEmpty ? (work.backdrop ?? "") : backdrop }
    private var colorSource: String { banner.isEmpty ? work.image : banner }
    private var surface: Color { theme?.canvas.color ?? palette.color(dark:scheme == .dark,intensity:immersive ? 1.25 : 1) }
    var body: some View {
        Group {
            if immersive { layeredHero }
            else if compact { compactHero }
            else { standardHero }
        }
        .animation(.easeInOut(duration:0.5),value:palette)
        .task(id:colorSource) {
            guard theme == nil else { return }
            palette = .neutral
            guard !colorSource.isEmpty, let data = try? await PosterCache.shared.data(for:colorSource,owner:work.id,retention:.preferred) else { return }
            let sampled = await Task.detached(priority:.utility) { ArtworkPalette.extract(data) }.value
            guard !Task.isCancelled else { return }; palette = sampled
        }
    }
    private var layeredHero: some View {
        let phoneBook = UIDevice.current.userInterfaceIdiom == .phone && work.kind == .manga
        let coverWidth: CGFloat = phoneBook ? min(144,max(120,heroWidth * 0.34)) : (UIDevice.current.userInterfaceIdiom == .phone ? (heroWidth < 390 ? 92 : 104) : (heroWidth < 360 ? 104 : 120) * (work.kind == .manga ? 1.35 : 1.18))
        let coverHeight = coverWidth * 1.5
        let coverOverlap = coverHeight * (phoneBook ? 0.32 : 0.48)
        let baseEdge = work.kind == .manga ? (banner.isEmpty ? min(180,max(148,heroWidth * 0.28)) : min(240,max(180,heroWidth * 0.38))) : min(330,max(220,heroWidth * 0.50))
        let edge = baseEdge + topBleed
        return HStack(alignment:.top,spacing:16) {
            Poster(work:work).frame(width:coverWidth,height:coverHeight)
                .shadow(color:.black.opacity(scheme == .dark ? 0.42 : 0.18),radius:14,y:8)
            heroTitle
                // Keep wrapped titles below the artwork and its floating navigation bar.
                .padding(.top,coverOverlap + 10)
                .frame(maxWidth:.infinity,alignment:.leading)
        }
        .padding(.horizontal,TQ.Spacing.sheetInset)
        .padding(.top,max(64 + topBleed,edge - coverOverlap))
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(alignment:.top) {
            GeometryReader { geometry in
                ZStack(alignment:.top) {
                    CachedArtwork(address:colorSource,
                                  fullyBlurred:work.kind == .manga && banner.isEmpty,cacheOwner:work.id,retention:.preferred)
                        .frame(width:geometry.size.width,height:edge)
                        .clipped()
                    LinearGradient(colors:[.black.opacity(0.28),.clear],startPoint:.top,endPoint:.bottom)
                        .frame(height:min(92,edge * 0.45))
                    VStack(spacing:0) {
                        Spacer(minLength:0)
                        LinearGradient(stops:[
                            .init(color:.clear,location:0),
                            .init(color:(theme?.canvas.color ?? Color(.systemBackground)).opacity(0.75),location:0.65),
                            .init(color:theme?.canvas.color ?? Color(.systemBackground),location:1)
                        ],startPoint:.top,endPoint:.bottom)
                        .frame(height:edge * 0.48)
                    }
                    .frame(height:edge)
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
        .onGeometryChange(for:CGFloat.self,of:{ $0.size.width },action:{ heroWidth = $0 })
    }
    private var compactHero: some View {
        GeometryReader { geometry in
            let phone = UIDevice.current.userInterfaceIdiom == .phone
            let coverWidth: CGFloat = phone ? 96 : 120
            ZStack(alignment:.bottomLeading) {
                CachedArtwork(address:colorSource,cacheOwner:work.id,retention:.preferred)
                    .frame(width:geometry.size.width,height:geometry.size.height)
                    .clipped()
                VStack(spacing:0) {
                    LinearGradient(colors:[.black.opacity(0.34),.clear],startPoint:.top,endPoint:.bottom)
                        .frame(height:phone ? 104 : 88)
                    Spacer(minLength:0)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
                LinearGradient(stops:[
                    .init(color:.clear,location:0.28),
                    .init(color:Color(.systemBackground).opacity(0.78),location:0.78),
                    .init(color:Color(.systemBackground),location:1)
                ],startPoint:.top,endPoint:.bottom)
                .allowsHitTesting(false).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:14) {
                    HStack(alignment:.bottom,spacing:16) {
                        Poster(work:work).frame(width:coverWidth,height:coverWidth * 1.5)
                            .shadow(color:.black.opacity(scheme == .dark ? 0.38 : 0.16),radius:12,y:6)
                        heroTitle.frame(maxWidth:.infinity,alignment:.leading)
                    }
                    if let detailCTA {
                        Label(detailCTA,systemImage:"play.rectangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal,14).padding(.vertical,9)
                            .tqGlass(.control,interactive:false)
                    }
                }
                .padding(.horizontal,tier.inset)
                .padding(.bottom,18)
            }
        }
    }

    private var standardHero: some View {
        ZStack(alignment:.bottomLeading) {
            GeometryReader { proxy in
                ZStack {
                    surface
                    if !banner.isEmpty { CachedArtwork(address:banner,progressive:immersive,cacheOwner:work.id,retention:.preferred) }
                    else if !work.image.isEmpty {
                        CachedArtwork(address:work.image,cacheOwner:work.id,retention:.preferred).scaleEffect(1.35).blur(radius:48,opaque:true)
                        Color.black.opacity(0.38)
                    }
                    LinearGradient(stops:[.init(color:.clear,location:0),.init(color:surface.opacity(0.25),location:0.48),.init(color:surface.opacity(0.85),location:0.82),.init(color:surface,location:1)],startPoint:.top,endPoint:.bottom)
                }.frame(width:proxy.size.width,height:proxy.size.height).clipped()
            }
            ViewThatFits(in:.horizontal) {
                HStack(alignment:.bottom,spacing:16) {
                    heroCover
                    heroTitle.frame(minWidth:140,maxWidth:.infinity,alignment:.leading)
                }
                VStack(alignment:.leading,spacing:12) { heroCover; heroTitle }
            }.padding(TQ.Spacing.sheetInset)
                .padding(.top,banner.isEmpty ? 16 : 100)
        }.frame(minHeight:banner.isEmpty ? 200 : 300).clipped()

    }
    private var heroCover: some View {
        Poster(work:work).frame(width:88,height:132).shadow(color:.black.opacity(scheme == .dark ? 0.3 : 0.14),radius:16,y:8)
    }
    private var heroTitle: some View {
        VStack(alignment:.leading,spacing:8) {
            let phone = UIDevice.current.userInterfaceIdiom == .phone
            let layout = phone ? AnyLayout(VStackLayout(alignment:.leading,spacing:6)) : AnyLayout(HStackLayout(alignment:.firstTextBaseline,spacing:10))
            layout {
                Text(work.title).font(compact ? (phone ? Font.title2.bold() : Font.largeTitle.bold()) : (phone ? Font.title2.bold() : Font.title.bold()))
                    .lineLimit(compact ? 2 : nil).fixedSize(horizontal:false,vertical:true)
                if editTitle != nil || findTitle != nil {
                    HStack(spacing:2) {
                        if let editTitle {
                            Button(action:editTitle) {
                                Image(systemName:"pencil").font(.subheadline.weight(.medium)).frame(width:36,height:32)
                            }.accessibilityLabel("编辑中文名")
                        }
                        if let findTitle {
                            Button(action:findTitle) {
                                Group { if titleBusy { ProgressView().controlSize(.mini) } else { Image(systemName:"sparkles").font(.subheadline.weight(.medium)) } }
                                    .frame(width:36,height:32)
                            }.disabled(titleBusy).accessibilityLabel("AI 查找中文名")
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme?.secondary.color ?? Color.secondary)
                    .padding(.horizontal,4)
                    .background(theme?.raised.color ?? Color(.tertiarySystemFill),in:Capsule())
                    .overlay { Capsule().strokeBorder((theme?.secondary.color ?? Color.secondary).opacity(0.16),lineWidth:0.5) }
                }
            }
            if !work.original.isEmpty && work.original != work.title { Text(work.original).font(.caption).foregroundStyle(theme?.secondary.color ?? Color.secondary).lineLimit(compact ? 1 : 2) }
            Text([work.kind.title,work.year].filter { !$0.isEmpty }.joined(separator:" · ")).font(.subheadline).foregroundStyle(theme?.secondary.color ?? Color.secondary)
            if showsRating, let rating = work.rating { Label("\(work.source.title) \((rating * 10).formatted(.number.precision(.fractionLength(0...1))))",systemImage:"star.fill").font(.caption.bold()) }
        }.foregroundStyle(.primary)
    }

}

private struct BrowserThemeKey: EnvironmentKey {
    static let defaultValue: ArtworkTheme? = nil
}
extension EnvironmentValues {
    var browserTheme: ArtworkTheme? {
        get { self[BrowserThemeKey.self] }
        set { self[BrowserThemeKey.self] = newValue }
    }
}
struct MediaBrowserTheme: ViewModifier {
    let theme: ArtworkTheme
    func body(content: Content) -> some View {
        content
            .environment(\.browserTheme,theme)
            .environment(\.colorScheme,theme.dark ? .dark : .light)
            .tint(theme.accent.color)
            .accentColor(theme.accent.color)
            .presentationBackground {
                Rectangle().fill(.ultraThinMaterial)
                    .overlay(theme.canvas.color.opacity(0.08))
                    .environment(\.colorScheme,theme.dark ? .dark : .light)
            }
    }
}

private enum MediaBrowserLayout {
    static let inset: CGFloat = 20
    static let contentWidth: CGFloat = 800
    static let imageRadius: CGFloat = TQ.Radius.still
}

private struct MediaBrowserPanel<Item: Identifiable, Page: View>: View where Item.ID == String {
    let title: String
    let items: [Item]
    let previousLabel: String
    let nextLabel: String
    let imageCacheOwner: String?
    @ViewBuilder let page: (Item, CGSize, @escaping (GalleryImage) -> Void) -> Page
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var selection: String?
    @Environment(\.browserTheme) private var theme
    @State private var fullScreenImage: GalleryImage?
    @Namespace private var imageTransition

    init(title: String, items: [Item], initialID: String,
         previousLabel: String, nextLabel: String, imageCacheOwner:String? = nil,
         @ViewBuilder page: @escaping (Item, CGSize, @escaping (GalleryImage) -> Void) -> Page) {
        self.title = title; self.items = items
        self.previousLabel = previousLabel; self.nextLabel = nextLabel
        self.imageCacheOwner = imageCacheOwner
        self.page = page
        _selection = State(initialValue:items.first(where:{ $0.id == initialID })?.id ?? items.first?.id)
    }

    private var index: Int { items.firstIndex(where:{ $0.id == selection }) ?? 0 }

    var body: some View {
        panel
            .frame(idealWidth:860,idealHeight:760)
            .presentationSizing(.form)
            .presentationDetents([.fraction(0.9),.large])
            .presentationDragIndicator(.visible)
            .fullScreenCover(item:$fullScreenImage) { image in
                FullScreenArtwork(address:image.url,caption:image.caption,cacheOwner:imageCacheOwner)
                    .navigationTransition(.zoom(sourceID:image.url,in:imageTransition))
            }
        .onChange(of:items.map(\.id)) { _,ids in
            if !ids.contains(selection ?? "") { selection = ids.first }
        }
        .accessibilityAction(named:Text(previousLabel)) { move(-1) }
        .accessibilityAction(named:Text(nextLabel)) { move(1) }
    }

    private var panel: some View {
        Group {
            if items.isEmpty {
                ContentUnavailableView("暂无内容",systemImage:"photo.on.rectangle")
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                GeometryReader { geometry in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing:0) {
                            ForEach(Array(items.enumerated()),id:\.element.id) { number,item in
                                ScrollView(.vertical) {
                                    if abs(number - index) <= 1 {
                                        page(item,geometry.size) { fullScreenImage = $0 }
                                            .environment(\.artworkTransition,imageTransition)
                                            .padding(.horizontal,MediaBrowserLayout.inset)
                                            .padding(.vertical,12)
                                            .frame(maxWidth:MediaBrowserLayout.contentWidth,alignment:.leading)
                                            .frame(maxWidth:.infinity,alignment:.top)
                                    }
                                }
                                .scrollIndicators(.hidden)
                                .frame(width:geometry.size.width,height:geometry.size.height)
                                .contentShape(.rect)
                                .clipped()
                                .id(item.id)
                                .accessibilityHidden(number != index)
                            }
                        }.scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id:$selection)
                    .scrollIndicators(.hidden)
                    .contentShape(.rect)
                    .clipped()
                }
            }
        }
        .safeAreaBar(edge:.top,spacing:0) {
            ZStack {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName:"xmark").font(.body.weight(.semibold)).padding(4)
                    }
                    .buttonStyle(.glass).buttonBorderShape(.circle)
                    .accessibilityLabel("关闭")
                    .keyboardShortcut(.cancelAction)
                    Spacer()
                }
            }
            .padding(.horizontal,MediaBrowserLayout.inset)
            .padding(.top,12)
            .padding(.bottom,6)
        }
        .safeAreaBar(edge:.bottom,spacing:0) {
            HStack(spacing:20) {
                Button { move(-1) } label: {
                    Image(systemName:"chevron.left").frame(width:44,height:44).contentShape(.rect)
                }
                .disabled(items.isEmpty || index == 0)
                .accessibilityLabel(previousLabel)
                .keyboardShortcut(.leftArrow,modifiers:[])
                Text("\(items.isEmpty ? 0 : index + 1) / \(items.count)")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(theme?.secondary.color ?? .secondary)
                    .frame(minWidth:64)
                    .accessibilityLabel("共 \(items.count) 项，当前第 \(items.isEmpty ? 0 : index + 1) 项")
                Button { move(1) } label: {
                    Image(systemName:"chevron.right").frame(width:44,height:44).contentShape(.rect)
                }
                .disabled(index + 1 >= items.count)
                .accessibilityLabel(nextLabel)
                .keyboardShortcut(.rightArrow,modifiers:[])
            }
            .buttonStyle(.plain)
            .font(.body.weight(.medium)).padding(.horizontal,8).tqGlass()
            .frame(maxWidth:.infinity)
            .padding(.vertical,10)
        }
        .scrollEdgeEffectStyle(.soft,for:.top)
        .scrollEdgeEffectStyle(.soft,for:.bottom)
        .foregroundStyle(theme?.primary.color ?? .primary,theme?.secondary.color ?? .secondary)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    private func move(_ offset: Int) {
        guard items.indices.contains(index + offset) else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration:0.25)) {
            selection = items[index + offset].id
        }
    }
}

struct GalleryViewer: View {
    let images: [GalleryImage]
    let initial: String
    var cacheOwner:String?

    var body: some View {
        MediaBrowserPanel(title:"剧照",items:images,initialID:initial,
                          previousLabel:"上一张",nextLabel:"下一张",imageCacheOwner:cacheOwner) { image,size,showImage in
            VStack(alignment:.leading,spacing:20) {
                BrowserArtworkPreview(address:image.url,caption:image.caption.isEmpty ? "剧照" : image.caption,cacheOwner:cacheOwner,showImage:showImage)
                    .frame(height:max(180,size.height - 2 * MediaBrowserLayout.inset - 64))
                if !image.caption.isEmpty {
                    Text(image.caption).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                }
            }
        }
    }
}

private struct ArtworkTransitionKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }
private extension EnvironmentValues {
    var artworkTransition: Namespace.ID? {
        get { self[ArtworkTransitionKey.self] }
        set { self[ArtworkTransitionKey.self] = newValue }
    }
}
private struct BrowserArtworkPreview: View {
    let address: String
    let caption: String
    var cacheOwner:String?
    let showImage: (GalleryImage) -> Void
    @Environment(\.artworkTransition) private var transition

    var body: some View {
        Button { showImage(GalleryImage(url:address,caption:caption)) } label: {
            CachedArtwork(address:address,fit:true,fullResolution:true,cacheOwner:cacheOwner,background:.clear,
                          imageCornerRadius:MediaBrowserLayout.imageRadius)
        }
        .buttonStyle(.plain)
        .modifier(WorkTransitionSource(id:address,namespace:transition))
        .accessibilityLabel(caption)
        .accessibilityHint("点击全屏查看图片")
    }
}

private struct FullScreenArtwork: View {
    let address: String
    let caption: String
    var cacheOwner:String?
    @Environment(\.dismiss) private var dismiss
    @State private var backdropOpacity: Double = 1

    var body: some View {
        ZStack {
            Color.black.opacity(backdropOpacity).ignoresSafeArea()
            ZoomableArtwork(address:address,caption:caption,cacheOwner:cacheOwner,backdropOpacity:$backdropOpacity)
                .accessibilityLabel(caption)
                .accessibilityHint("双指缩放，双击放大或还原，下拉关闭")
        }
        .overlay(alignment:.topLeading) {
            Button { dismiss() } label: {
                Image(systemName:"xmark").font(.body.weight(.semibold)).padding(4)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle)
            .opacity(backdropOpacity)
            .accessibilityLabel("关闭全屏图片")
            .keyboardShortcut(.cancelAction)
            .padding(16)
        }
        .environment(\.colorScheme,.dark)
        .presentationBackground(.clear)
    }
}

private struct ZoomableArtwork: View {
    let address: String
    let caption: String
    var cacheOwner:String?
    @Binding var backdropOpacity: Double
    @State private var scale: CGFloat = 1
    @GestureState private var magnification: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var drag: CGSize = .zero
    @State private var dismissDrag: CGFloat = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geometry in
            let zoom = min(4,max(1,scale * magnification))
            let dismissProgress = min(1,max(0,dismissDrag / 220))
            CachedArtwork(address:address,fit:true,fullResolution:true,cacheOwner:cacheOwner,background:.clear)
                .scaleEffect(zoom * (1 - dismissProgress * 0.14))
                .offset(x:clamp(offset.width + drag.width,limit:geometry.size.width * (zoom-1)/2),
                        y:scale <= 1 ? dismissDrag : clamp(offset.height + drag.height,limit:geometry.size.height * (zoom-1)/2))
                .gesture(MagnifyGesture().updating($magnification) { value,state,_ in state = value.magnification }
                    .onEnded {
                        let target = min(4,max(1,scale * $0.magnification))
                        withAnimation(reduceMotion ? nil : .snappy(duration:0.22)) {
                            scale = target
                            if scale == 1 { offset = .zero }
                        }
                    })
                .simultaneousGesture(DragGesture()
                    .updating($drag) { value,state,_ in if scale > 1 { state = value.translation } }
                    .onChanged { value in
                        guard scale <= 1 else { return }
                        let vertical = max(0,value.translation.height)
                        dismissDrag = vertical
                        backdropOpacity = 1 - min(1,vertical / 260) * 0.65
                    }
                    .onEnded { value in
                        if scale <= 1 {
                            if value.translation.height > 100 && abs(value.translation.height) > abs(value.translation.width) * 1.3 {
                                dismiss()
                            } else {
                                withAnimation(reduceMotion ? nil : .interactiveSpring(response:0.3,dampingFraction:0.82)) {
                                    dismissDrag = 0
                                    backdropOpacity = 1
                                }
                            }
                            return
                        }
                        offset = CGSize(width:clamp(offset.width + value.translation.width,limit:geometry.size.width * (scale-1)/2),
                                        height:clamp(offset.height + value.translation.height,limit:geometry.size.height * (scale-1)/2))
                    })
                .onTapGesture(count:2) {
                    withAnimation(reduceMotion ? nil : .snappy(duration:0.25)) {
                        scale = scale > 1 ? 1 : 2
                        offset = .zero
                    }
                }
                .clipped()
        }
        .overlay(alignment:.bottom) {
            VStack(spacing:8) {
                if !caption.isEmpty {
                    Text(caption).font(.footnote).foregroundStyle(.white.opacity(0.8))
                }
                HStack(spacing:12) {
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration:0.22)) {
                            scale = max(1,scale - 0.5)
                            if scale == 1 { offset = .zero }
                        }
                    } label: { Image(systemName:"minus.magnifyingglass").frame(width:36,height:36) }
                        .accessibilityLabel("缩小图片").disabled(scale <= 1)
                    Button("还原") {
                        withAnimation(reduceMotion ? nil : .snappy(duration:0.22)) {
                            scale = 1; offset = .zero
                        }
                    }.font(.subheadline.weight(.medium)).padding(.horizontal,6)
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration:0.22)) {
                            scale = min(4,scale + 0.5)
                        }
                    } label: { Image(systemName:"plus.magnifyingglass").frame(width:36,height:36) }
                        .accessibilityLabel("放大图片").disabled(scale >= 4)
                }.buttonStyle(.borderless).padding(.horizontal,8).padding(.vertical,4).tqGlass(.media)
            }.opacity(backdropOpacity).padding(20)
        }
    }
    private func clamp(_ value:CGFloat,limit:CGFloat) -> CGFloat { min(limit,max(-limit,value)) }
}

struct EpisodeStrip: View {
    let episodes: [MediaEpisode]
    var cacheOwner:String?
    var transitionNamespace: Namespace.ID
    var play: ((MediaEpisode) -> Void)? = nil
    let select: (MediaEpisode) -> Void
    @State private var window: Range<Int> = 0..<0
    @State private var width: CGFloat = 0
    @State private var offset: CGFloat = 0
    @AppStorage(UIDevice.current.userInterfaceIdiom == .phone ? "shelf.phoneEpisodeWidth" : "shelf.episodeWidth")
    private var preferredWidth: Double = UIDevice.current.userInterfaceIdiom == .phone ? 190 : 220
    @GestureState private var pinch: CGFloat = 1
    @State private var isPinching = false
    @State private var suppressTapUntil = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var cardWidth: CGFloat {
        let desired = min(440,max(120,preferredWidth * pinch))
        guard width > 0 else { return desired }
        if UIDevice.current.userInterfaceIdiom == .phone { return min(desired,width) }
        let count = max(1,Int((width + 14) / (desired + 14)))
        return (width - CGFloat(count - 1) * 14) / CGFloat(count)
    }
    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment:.top,spacing:14) {
                ForEach(Array(episodes.enumerated()),id:\.element.id) { index,episode in
                    Button {
                        guard !isPinching, pinch == 1, Date() >= suppressTapUntil else { return }
                        select(episode)
                    } label: {
                        VStack(alignment:.leading,spacing:6) {
                            if window.contains(index) {
                                CachedArtwork(address:episode.image,cacheOwner:cacheOwner).frame(width:cardWidth,height:cardWidth * 9 / 16).clipShape(.rect(cornerRadius:TQ.Radius.still))
                                Text("第 \(episode.number) 集").font(.caption).foregroundStyle(.secondary)
                                Text(episode.title).font(.subheadline.weight(.semibold)).lineLimit(2).foregroundStyle(.primary)
                                Text(MediaLanguage.plainText(episode.overview)).font(.footnote).lineLimit(3).foregroundStyle(.secondary)
                            } else {
                                RoundedRectangle(cornerRadius:12).fill(.quaternary).frame(width:cardWidth,height:cardWidth * 9 / 16)
                                Color.clear.frame(height:110)
                            }
                        }.frame(width:cardWidth,alignment:.topLeading).contentShape(Rectangle())
                    }.buttonStyle(.plain).hoverEffect(.highlight)
                        .overlay(alignment:.topTrailing) {
                            if let play, window.contains(index) {
                                Button {
                                    guard !isPinching, pinch == 1, Date() >= suppressTapUntil else { return }
                                    play(episode)
                                } label: {
                                    Image(systemName:"play.fill").font(.system(size:14,weight:.semibold)).frame(width:36,height:36)
                                        .tqGlass(.media,in:Circle(),tint:.black.opacity(0.35))
                                        .frame(width:44,height:44).contentShape(.rect)
                                }.buttonStyle(.plain).foregroundStyle(.white)
                                    .offset(x:-4,y:cardWidth * 9 / 16 - 48)
                                    .accessibilityLabel("在 Infuse 中打开第 \(episode.number) 集")
                            }
                        }
                        .id(episode.id)
                        .matchedTransitionSource(id:episode.id,in:transitionNamespace)
                        .accessibilityLabel("第 \(episode.number) 集，\(episode.title)")
                }
            }.padding(.bottom,20).scrollTargetLayout().singleFingerScrollPan()
        }
        .scrollDisabled(isPinching)
        .highPriorityGesture(MagnifyGesture()
            .updating($pinch) { value,state,transaction in
                transaction.disablesAnimations = true
                state = value.magnification
            }
            .onChanged { _ in
                if !isPinching { isPinching = true }
                suppressTapUntil = Date().addingTimeInterval(0.45)
            }
            .onEnded { value in
                isPinching = false
                suppressTapUntil = Date().addingTimeInterval(0.35)
                withAnimation(reduceMotion ? nil : .snappy(duration:0.22)) {
                    preferredWidth = min(440,max(120,preferredWidth * value.magnification))
                }
            })
        .onChange(of:pinch == 1) { _,ended in
            if ended && isPinching {
                isPinching = false
                suppressTapUntil = Date().addingTimeInterval(0.35)
            }
        }
        #if targetEnvironment(macCatalyst)
        .safeAreaBar(edge:.top,alignment:.trailing,spacing:0) {
            ControlGroup {
                Button { preferredWidth = max(120,preferredWidth - 24) } label: { Image(systemName:"minus.magnifyingglass") }
                    .accessibilityLabel("缩小剧集封面").disabled(preferredWidth <= 120)
                Button { preferredWidth = min(440,preferredWidth + 24) } label: { Image(systemName:"plus.magnifyingglass") }
                    .accessibilityLabel("放大剧集封面").disabled(preferredWidth >= 440)
            }.buttonStyle(.glass)
        }
        #endif
        .onChange(of:cardWidth) { _,_ in updateWindow() }
        .horizontalShelfScrolling().scrollIndicators(.visible,axes:.horizontal)
        .onGeometryChange(for:CGFloat.self,of:{ $0.size.width }) { value in
            width = value; updateWindow()
        }
        .onScrollGeometryChange(for:CGFloat.self,of:{ $0.contentOffset.x }) { _,value in
            offset = value; updateWindow()
        }
        .onChange(of:episodes) { _,_ in updateWindow() }
        .task(id:window) {
            // Scroll gestures cancel stale prefetch work before the next request.
            do { try await Task.sleep(for:.milliseconds(100)) } catch { return }
            for index in window where episodes.indices.contains(index) {
                guard !Task.isCancelled else { return }
                let address = episodes[index].image
                if !address.isEmpty { _ = try? await PosterCache.shared.data(for:address,owner:cacheOwner) }
            }
        }
    }
    private func updateWindow() { window = EpisodeWindow.range(offset:Double(offset),viewport:Double(width),count:episodes.count,cardWidth:Double(cardWidth)) }
}

struct EpisodeGallery: View {
    @Environment(\.browserTheme) private var theme
    let episodes: [MediaEpisode]
    let initialID: String
    var cacheOwner:String?
    var play: ((MediaEpisode) -> Void)? = nil

    var body: some View {
        MediaBrowserPanel(title:"剧集详情",items:episodes,initialID:initialID,
                          previousLabel:"上一集",nextLabel:"下一集",imageCacheOwner:cacheOwner) { episode,_,showImage in
            VStack(alignment:.leading,spacing:20) {
                BrowserArtworkPreview(address:episode.image,caption:"第 \(episode.number) 集剧照",cacheOwner:cacheOwner,showImage:showImage)
                    .aspectRatio(16/9,contentMode:.fit)
                (UIDevice.current.userInterfaceIdiom == .phone ? AnyLayout(VStackLayout(alignment:.leading,spacing:16)) : AnyLayout(HStackLayout(alignment:.center,spacing:16))) {
                VStack(alignment:.leading,spacing:8) {
                    Text(String(format:"S%02dE%02d",episode.season,episode.number))
                        .font(.subheadline).foregroundStyle(theme?.secondary.color ?? .secondary)
                    Text(episode.title).font(.title2.bold())
                        .fixedSize(horizontal:false,vertical:true)
                        .accessibilityAddTraits(.isHeader)
                }
                if UIDevice.current.userInterfaceIdiom != .phone { Spacer(minLength:0) }
                if let play {
                    Button { play(episode) } label: {
                        Label("在 Infuse 中打开",systemImage:"play.fill").foregroundStyle((theme?.accent.luminance ?? 0) > 0.179 ? Color.black : Color.white).font(.headline).padding(.horizontal,20).frame(maxWidth:UIDevice.current.userInterfaceIdiom == .phone ? .infinity : nil,minHeight:48)
                    }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).fixedSize(horizontal:UIDevice.current.userInterfaceIdiom != .phone,vertical:true)
                }
                }
                Text(episode.overview.isEmpty ? "暂无简介" : MediaLanguage.plainText(episode.overview))
                    .font(.body).lineSpacing(5)
                    .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
            }
        }
    }
}
