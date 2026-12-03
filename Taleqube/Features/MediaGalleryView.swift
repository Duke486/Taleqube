import SwiftUI

private struct FullyBlurredArtwork: View {
    let image: UIImage
    let size: CGSize
    var radius: CGFloat = ArtworkTransition.topBlurRadius
    @State private var renderedBlur: (id: ObjectIdentifier, radius: CGFloat, image: UIImage)?

    private var blurredImage: UIImage? {
        let id = ObjectIdentifier(image)
        if let renderedBlur, renderedBlur.id == id, renderedBlur.radius == radius { return renderedBlur.image }
        return BlurredArtworkCache.shared.cached(for: image, radius: radius)
    }

    var body: some View {
        Group {
            if let blurred = blurredImage {
                Image(uiImage: blurred).resizable().scaledToFill()
                    .frame(width: size.width, height: size.height).clipped()
            } else {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size.width, height: size.height).clipped()
                    .blur(radius: radius, opaque: true)
            }
        }
        .task(id: "\(ObjectIdentifier(image).hashValue)|\(Int((radius * 10).rounded()))") {
            let id = ObjectIdentifier(image)
            if let cached = BlurredArtworkCache.shared.cached(for: image, radius: radius) {
                if renderedBlur?.id != id || renderedBlur?.radius != radius {
                    renderedBlur = (id, radius, cached)
                }
                return
            }
            guard let result = await BlurredArtworkCache.shared.blurred(image, radius: radius), !Task.isCancelled else { return }
            var transaction = Transaction(); transaction.disablesAnimations = true
            withTransaction(transaction) { renderedBlur = (id, radius, result) }
        }
    }
}

struct CachedArtwork: View {
    let address: String
    @Environment(\.displayScale) private var displayScale
    var fit = false
    var fullResolution = false
    var progressive = false
    var topBlurExtension: CGFloat? = nil
    var fullyBlurred = false
    var isPinching = false
    var cacheOwner:String?
    var retention:ArtworkRetention = .standard
    var background: Color = Color(.secondarySystemFill)
    var imageCornerRadius: CGFloat = 0
    @State private var image: UIImage?
    @State private var failed = false
    @State private var loadedAddress: String?
    @State private var frozenPixels: Int?
    var body: some View {
        GeometryReader { proxy in
            let livePixels = fullResolution ? 0 : PosterCache.pixelBucket(Int(max(proxy.size.width,proxy.size.height) * displayScale))
            let pixels = isPinching ? (frozenPixels ?? livePixels) : livePixels
            let cache = PosterCache.shared.decoded
            let exactHit = address.isEmpty ? nil : cache.image(for: "\(address)|\(pixels)")
            let currentImage: UIImage? = address.isEmpty ? nil : (
                exactHit
                    ?? (loadedAddress == address ? image : nil)
                    ?? cache.bestImage(for: address, pixels: pixels)
            )
            ZStack {
                background
                if let image = currentImage {
                    if fullyBlurred {
                        FullyBlurredArtwork(image: image, size: proxy.size, radius: ArtworkTransition.topBlurRadius)
                    }
                    else if let topBlurExtension { TopExtendedArtwork(image:image,extensionHeight:topBlurExtension) }
                    else if progressive { ProgressiveArtwork(image:image) }
                    else if fit {
                        Image(uiImage:image).resizable().aspectRatio(contentMode:.fit)
                            .clipShape(.rect(cornerRadius:imageCornerRadius))
                    } else {
                        Image(uiImage:image).resizable().scaledToFill()
                            .frame(width:proxy.size.width,height:proxy.size.height)
                            .clipShape(.rect(cornerRadius:imageCornerRadius))
                    }
                } else if failed || address.isEmpty {
                    Image(systemName:"photo").font(.title).foregroundStyle(.secondary)
                } else { ProgressView() }
            }
            .frame(width:proxy.size.width,height:proxy.size.height).clipped()
            .transaction { $0.animation = nil }
            .onChange(of:isPinching) { _,pinching in
                frozenPixels = pinching ? livePixels : nil
            }
            .task(id:"\(address)|\(pixels)") {
                failed = false
                guard !address.isEmpty else { return }
                if PosterCache.shared.decoded.image(for:"\(address)|\(pixels)") != nil { return }
                do {
                    let cached = try await PosterCache.shared.image(for:address,owner:cacheOwner,retention:retention,maxPixelSize:pixels)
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
    var containerWidth: CGFloat? = nil
    var suppressPosterFallback = false
    var detailCTA: String? = nil
    var theme: ArtworkTheme? = nil
    var editTitle: (() -> Void)? = nil
    var findTitle: (() -> Void)? = nil
    var titleBusy = false
    @State private var measuredWidth: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.tqLayoutTier) private var tier
    @State private var palette: ArtworkPalette?
    private var banner: String { backdrop.isEmpty ? (work.backdrop ?? "") : backdrop }
    private var colorSource: String { banner.isEmpty ? work.image : banner }
    private var resolvedPalette: ArtworkPalette {
        palette ?? (!colorSource.isEmpty ? ArtworkPaletteCache.shared.palette(for:colorSource) : nil) ?? .neutral
    }
    private var surface: Color { theme?.canvas.color ?? resolvedPalette.color(dark:scheme == .dark,intensity:immersive ? 1.25 : 1) }
    private var heroWidth: CGFloat {
        if let containerWidth, containerWidth > 0 { return containerWidth }
        if measuredWidth > 0 { return measuredWidth }
        return horizontalSizeClass == .compact ? 393 : 700
    }
    private var isCompactLayout: Bool { horizontalSizeClass == .compact || heroWidth < 500 }
    var body: some View {
        Group {
            if immersive { layeredHero }
            else if compact { compactHero }
            else { standardHero }
        }
        .onGeometryChange(for:CGFloat.self,of:{ $0.size.width }) { value in
            guard containerWidth == nil, value > 0, abs(measuredWidth - value) > 0.5 else { return }
            var transaction = Transaction(); transaction.disablesAnimations = true
            withTransaction(transaction) { measuredWidth = value }
        }
        .task(id:colorSource) {
            guard theme == nil else { return }
            guard !colorSource.isEmpty else { palette = .neutral; return }
            if let cached = ArtworkPaletteCache.shared.palette(for:colorSource) {
                palette = cached
                return
            }
            palette = nil
            guard let data = try? await PosterCache.shared.data(for:colorSource,owner:work.id,retention:.preferred) else { return }
            let sampled = await Task.detached(priority:.utility) { ArtworkPalette.extract(data) }.value
            guard !Task.isCancelled else { return }
            ArtworkPaletteCache.shared.store(sampled,for:colorSource)
            palette = sampled
        }
    }
    private var layeredHero: some View {
        let compactBook = isCompactLayout && work.kind == .manga
        let coverWidth: CGFloat = compactBook ? min(144,max(120,heroWidth * 0.34)) : (isCompactLayout ? (heroWidth < 390 ? 92 : 104) : (heroWidth < 360 ? 104 : 120) * (work.kind == .manga ? 1.35 : 1.18))
        let coverHeight = coverWidth * 1.5
        let coverOverlap = coverHeight * (compactBook ? 0.32 : 0.48)
        let baseEdge = work.kind == .manga ? (banner.isEmpty ? min(180,max(148,heroWidth * 0.28)) : min(240,max(180,heroWidth * 0.38))) : min(330,max(220,heroWidth * 0.50))
        let edge = baseEdge + topBleed
        let canvasColor = theme?.canvas.color ?? Color(.systemBackground)
        return HStack(alignment:.top,spacing:16) {
            Poster(work:work).frame(width:coverWidth,height:coverHeight)
                .background {
                    RoundedRectangle(cornerRadius:TQ.Radius.poster)
                        .fill(canvasColor)
                        .shadow(color:.black.opacity(scheme == .dark ? 0.42 : 0.18),radius:14,y:8)
                }
            heroTitle(compactLayout:isCompactLayout)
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
                    if !banner.isEmpty {
                        CachedArtwork(address:banner,cacheOwner:work.id,retention:.preferred,background:canvasColor)
                            .frame(width:geometry.size.width,height:edge)
                            .clipped()
                    } else if !suppressPosterFallback && !work.image.isEmpty {
                        CachedArtwork(address:work.image,fullyBlurred:true,cacheOwner:work.id,retention:.preferred,background:canvasColor)
                            .frame(width:geometry.size.width,height:edge)
                            .clipped()
                    } else {
                        canvasColor.frame(width:geometry.size.width,height:edge)
                    }
                    LinearGradient(colors:[.black.opacity(0.28),.clear],startPoint:.top,endPoint:.bottom)
                        .frame(height:min(92,edge * 0.45))
                    VStack(spacing:0) {
                        Spacer(minLength:0)
                        LinearGradient(stops:[
                            .init(color:.clear,location:0),
                            .init(color:canvasColor.opacity(0.75),location:0.65),
                            .init(color:canvasColor,location:1)
                        ],startPoint:.top,endPoint:.bottom)
                        .frame(height:edge * 0.48)
                    }
                    .frame(height:edge)
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    private var compactHero: some View {
        GeometryReader { geometry in
            let compactLayout = horizontalSizeClass == .compact || geometry.size.width < 500
            let coverWidth: CGFloat = compactLayout ? 96 : 120
            ZStack(alignment:.bottomLeading) {
                CachedArtwork(address:colorSource,cacheOwner:work.id,retention:.preferred)
                    .frame(width:geometry.size.width,height:geometry.size.height)
                    .clipped()
                VStack(spacing:0) {
                    LinearGradient(colors:[.black.opacity(0.34),.clear],startPoint:.top,endPoint:.bottom)
                        .frame(height:compactLayout ? 104 : 88)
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
                            .background {
                                RoundedRectangle(cornerRadius:TQ.Radius.poster)
                                    .fill(Color(.systemBackground))
                                    .shadow(color:.black.opacity(scheme == .dark ? 0.38 : 0.16),radius:12,y:6)
                            }
                        heroTitle(compactLayout:compactLayout).frame(maxWidth:.infinity,alignment:.leading)
                    }
                    if let detailCTA {
                        Label(detailCTA,systemImage:"play.rectangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal,16).frame(minHeight:40)
                            .background(Color(.secondarySystemFill),in:Capsule())
                            .overlay { Capsule().strokeBorder(.primary.opacity(0.10),lineWidth:0.5) }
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
                    surface.animation(.easeInOut(duration:0.5),value:resolvedPalette)
                    if !banner.isEmpty { CachedArtwork(address:banner,progressive:immersive,cacheOwner:work.id,retention:.preferred) }
                    else if !work.image.isEmpty {
                        CachedArtwork(address:work.image,fullyBlurred:true,cacheOwner:work.id,retention:.preferred).scaleEffect(1.35)
                        Color.black.opacity(0.38)
                    }
                    LinearGradient(stops:[.init(color:.clear,location:0),.init(color:surface.opacity(0.25),location:0.48),.init(color:surface.opacity(0.85),location:0.82),.init(color:surface,location:1)],startPoint:.top,endPoint:.bottom)
                }.frame(width:proxy.size.width,height:proxy.size.height).clipped()
            }
            ViewThatFits(in:.horizontal) {
                HStack(alignment:.bottom,spacing:16) {
                    heroCover
                    heroTitle(compactLayout:isCompactLayout).frame(minWidth:140,maxWidth:.infinity,alignment:.leading)
                }
                VStack(alignment:.leading,spacing:12) { heroCover; heroTitle(compactLayout:isCompactLayout) }
            }.padding(TQ.Spacing.sheetInset)
                .padding(.top,banner.isEmpty ? 16 : 100)
        }.frame(minHeight:banner.isEmpty ? 200 : 300).clipped()

    }
    private var heroCover: some View {
        Poster(work:work).frame(width:88,height:132)
            .background {
                RoundedRectangle(cornerRadius:TQ.Radius.poster)
                    .fill(Color(.systemBackground))
                    .shadow(color:.black.opacity(scheme == .dark ? 0.3 : 0.14),radius:16,y:8)
            }
    }
    private func heroTitle(compactLayout: Bool) -> some View {
        VStack(alignment:.leading,spacing:8) {
            let layout = compactLayout ? AnyLayout(VStackLayout(alignment:.leading,spacing:6)) : AnyLayout(HStackLayout(alignment:.firstTextBaseline,spacing:10))
            layout {
                TQTranslatedText(
                    sourceText:work.title,
                    scope:"title",
                    priority:compact ? .high : .critical,
                    context:TranslationContext(kindLabel:work.kind.title,year:work.year),
                    debounceMs:compact ? 120 : 0,
                    accent:theme?.accent.color ?? Color.accentColor
                )
                .font(compact ? (compactLayout ? Font.title2.bold() : Font.largeTitle.bold()) : (compactLayout ? Font.title2.bold() : Font.title.bold()))
                .lineLimit(compact ? 2 : nil).fixedSize(horizontal:false,vertical:true)
                if editTitle != nil || findTitle != nil {
                    HStack(spacing:4) {
                        if let editTitle {
                            Button(action:editTitle) {
                                Image(systemName:"pencil").font(.subheadline.weight(.medium)).frame(width:40,height:36).contentShape(.rect)
                            }.accessibilityLabel("编辑中文名")
                        }
                        if let findTitle {
                            Button(action:findTitle) {
                                Group { if titleBusy { ProgressView().controlSize(.mini) } else { Image(systemName:"sparkles").font(.subheadline.weight(.medium)) } }
                                    .frame(width:40,height:36).contentShape(.rect)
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
            .presentationBackground(theme.canvas.color)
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
    let galleryImages: [GalleryImage]?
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
         galleryImages: [GalleryImage]? = nil,
         @ViewBuilder page: @escaping (Item, CGSize, @escaping (GalleryImage) -> Void) -> Page) {
        self.title = title; self.items = items
        self.previousLabel = previousLabel; self.nextLabel = nextLabel
        self.imageCacheOwner = imageCacheOwner
        self.galleryImages = galleryImages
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
                let allImages = (galleryImages?.contains(where:{ $0.url == image.url }) == true ? galleryImages : nil) ?? [image]
                FullScreenArtwork(images:allImages,initialURL:image.url,cacheOwner:imageCacheOwner)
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
                          previousLabel:"上一张",nextLabel:"下一张",imageCacheOwner:cacheOwner,
                          galleryImages:images) { image,size,showImage in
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
    let images: [GalleryImage]
    let initialURL: String
    var cacheOwner:String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentURL: String?
    @State private var backdropOpacity: Double = 1
    @State private var isZoomed = false
    @State private var isPullingDown = false
    @State private var shareImage: UIImage?

    init(images: [GalleryImage], initialURL: String, cacheOwner: String? = nil) {
        self.images = images
        self.initialURL = initialURL
        self.cacheOwner = cacheOwner
        let resolved = images.first(where:{ $0.url == initialURL })?.url ?? images.first?.url ?? initialURL
        _currentURL = State(initialValue:resolved)
    }

    private var currentIndex: Int { images.firstIndex(where:{ $0.url == currentURL }) ?? 0 }
    private var currentImage: GalleryImage {
        images.indices.contains(currentIndex) ? images[currentIndex] : GalleryImage(url:initialURL,caption:"")
    }

    var body: some View {
        ZStack {
            Color.black.opacity(backdropOpacity).ignoresSafeArea()
            GeometryReader { geometry in
                if images.count > 1 {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing:0) {
                            ForEach(Array(images.enumerated()),id:\.element.url) { number,item in
                                Group {
                                    if abs(number - currentIndex) <= 1 {
                                        ZoomableArtwork(
                                            address:item.url,
                                            caption:item.caption,
                                            cacheOwner:cacheOwner,
                                            backdropOpacity:$backdropOpacity,
                                            isActive:item.url == currentImage.url,
                                            onInteractionChange:{ zoomed,pulling in
                                                if item.url == currentImage.url {
                                                    isZoomed = zoomed
                                                    isPullingDown = pulling
                                                }
                                            }
                                        )
                                        .accessibilityLabel(item.caption.isEmpty ? "剧照" : item.caption)
                                        .accessibilityHint("双指缩放，双击放大或还原，左右滑动切换，下拉关闭")
                                    } else {
                                        Color.clear
                                    }
                                }
                                .frame(width:geometry.size.width,height:geometry.size.height)
                                .id(item.url)
                                .accessibilityHidden(number != currentIndex)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id:$currentURL)
                    .scrollIndicators(.hidden)
                    .scrollDisabled(isZoomed || isPullingDown)
                } else {
                    ZoomableArtwork(
                        address:currentImage.url,
                        caption:currentImage.caption,
                        cacheOwner:cacheOwner,
                        backdropOpacity:$backdropOpacity,
                        isActive:true,
                        onInteractionChange:{ zoomed,pulling in
                            isZoomed = zoomed
                            isPullingDown = pulling
                        }
                    )
                    .accessibilityLabel(currentImage.caption.isEmpty ? "剧照" : currentImage.caption)
                    .accessibilityHint("双指缩放，双击放大或还原，下拉关闭")
                }
            }
        }
        .overlay(alignment:.top) {
            ZStack {
                if images.count > 1 {
                    Text("\(currentIndex + 1) / \(images.count)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal,12)
                        .padding(.vertical,6)
                        .tqGlass(.media,interactive:false)
                        .accessibilityLabel("共 \(images.count) 张，当前第 \(currentIndex + 1) 张")
                }
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName:"xmark").font(.body.weight(.semibold)).padding(4)
                    }
                    .buttonStyle(.glass).buttonBorderShape(.circle)
                    .accessibilityLabel("关闭全屏图片")
                    .keyboardShortcut(.cancelAction)
                    Spacer()
                    if let shareImage {
                        ShareLink(
                            item:Image(uiImage:shareImage),
                            preview:SharePreview(currentImage.caption.isEmpty ? "剧照" : currentImage.caption,image:Image(uiImage:shareImage))
                        ) {
                            Image(systemName:"square.and.arrow.up").font(.body.weight(.semibold)).padding(4)
                        }
                        .buttonStyle(.glass).buttonBorderShape(.circle)
                        .accessibilityLabel("分享或保存图片")
                    }
                }
            }
            .opacity(backdropOpacity)
            .padding(16)
        }
        .background {
            if images.count > 1 {
                Group {
                    Button("上一张") { move(-1) }
                        .keyboardShortcut(.leftArrow,modifiers:[])
                        .disabled(currentIndex <= 0)
                    Button("下一张") { move(1) }
                        .keyboardShortcut(.rightArrow,modifiers:[])
                        .disabled(currentIndex + 1 >= images.count)
                }
                .opacity(0)
                .frame(width:0,height:0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .onChange(of:currentURL) { _,_ in
            isZoomed = false
            isPullingDown = false
            backdropOpacity = 1
        }
        .task(id:currentImage.url) {
            shareImage = nil
            guard !currentImage.url.isEmpty else { return }
            if let loaded = try? await PosterCache.shared.image(for:currentImage.url,owner:cacheOwner,maxPixelSize:0) {
                guard !Task.isCancelled else { return }
                shareImage = loaded
            }
        }
        .task(id:currentIndex) {
            let neighbors = [currentIndex - 1, currentIndex + 1]
                .filter { images.indices.contains($0) }
                .map { images[$0].url }
            PosterCache.shared.prefetch(neighbors, owner: cacheOwner, maxPixelSize: 0)
        }
        .accessibilityAction(named:Text("上一张")) { move(-1) }
        .accessibilityAction(named:Text("下一张")) { move(1) }
        .environment(\.colorScheme,.dark)
        .presentationBackground(.clear)
    }

    private func move(_ offset: Int) {
        let next = currentIndex + offset
        guard images.indices.contains(next) else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration:0.25)) {
            currentURL = images[next].url
        }
    }
}

private struct ZoomableArtwork: View {
    let address: String
    let caption: String
    var cacheOwner:String?
    @Binding var backdropOpacity: Double
    var isActive = true
    var onInteractionChange: ((Bool, Bool) -> Void)? = nil
    @State private var scale: CGFloat = 1
    @GestureState private var magnification: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var drag: CGSize = .zero
    @State private var dismissDrag: CGFloat = 0
    @State private var isPullingDown = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geometry in
            let zoom = min(4,max(1,scale * magnification))
            let dismissProgress = min(1,max(0,dismissDrag / 220))
            CachedArtwork(address:address,fit:true,fullResolution:true,cacheOwner:cacheOwner,background:.clear)
                .scaleEffect(zoom * (1 - dismissProgress * 0.14))
                .offset(x:clamp(offset.width + drag.width,limit:geometry.size.width * (zoom-1)/2),
                        y:zoom <= 1 ? dismissDrag : clamp(offset.height + drag.height,limit:geometry.size.height * (zoom-1)/2))
                .gesture(MagnifyGesture().updating($magnification) { value,state,_ in state = value.magnification }
                    .onEnded {
                        let target = min(4,max(1,scale * $0.magnification))
                        withAnimation(reduceMotion ? nil : .snappy(duration:0.22)) {
                            scale = target
                            offset = target == 1 ? .zero : CGSize(
                                width:clamp(offset.width,limit:geometry.size.width * (target-1)/2),
                                height:clamp(offset.height,limit:geometry.size.height * (target-1)/2)
                            )
                        }
                    })
                .simultaneousGesture(DragGesture()
                    .updating($drag) { value,state,_ in if scale > 1 { state = value.translation } }
                    .onChanged { value in
                        guard scale <= 1 else { return }
                        let vertical = value.translation.height
                        let horizontal = abs(value.translation.width)
                        if isPullingDown || (vertical > 12 && vertical > horizontal * 1.4) {
                            if !isPullingDown { isPullingDown = true }
                            let clamped = max(0,vertical)
                            dismissDrag = clamped
                            backdropOpacity = 1 - min(1,clamped / 260) * 0.65
                        }
                    }
                    .onEnded { value in
                        if scale <= 1 {
                            let wasPulling = isPullingDown
                            isPullingDown = false
                            if wasPulling && value.translation.height > 100 && abs(value.translation.height) > abs(value.translation.width) * 1.3 {
                                dismiss()
                            } else if wasPulling {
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
                .simultaneousGesture(SpatialTapGesture(count:2).onEnded { event in
                    withAnimation(reduceMotion ? nil : .snappy(duration:0.25)) {
                        if scale > 1 {
                            scale = 1
                            offset = .zero
                        } else {
                            let target: CGFloat = 2
                            let dx = (geometry.size.width / 2 - event.location.x) * (target - 1)
                            let dy = (geometry.size.height / 2 - event.location.y) * (target - 1)
                            scale = target
                            offset = CGSize(
                                width:clamp(dx,limit:geometry.size.width * (target-1)/2),
                                height:clamp(dy,limit:geometry.size.height * (target-1)/2)
                            )
                        }
                    }
                })
                .clipped()
        }
        .onChange(of:scale > 1) { _,zoomed in onInteractionChange?(zoomed,isPullingDown) }
        .onChange(of:isPullingDown) { _,pulling in onInteractionChange?(scale > 1,pulling) }
        .onChange(of:isActive) { _,active in
            if !active {
                scale = 1
                offset = .zero
                dismissDrag = 0
                isPullingDown = false
            }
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

private final class EpisodeScrollOffset {
    var x: CGFloat = 0
}

struct EpisodeStrip: View {
    let episodes: [MediaEpisode]
    var cacheOwner:String?
    var workTitle:String? = nil
    var transitionNamespace: Namespace.ID
    var play: ((MediaEpisode) -> Void)? = nil
    let select: (MediaEpisode) -> Void
    @State private var window: Range<Int> = 0..<0
    @State private var width: CGFloat = 0
    @State private var offsetBox = EpisodeScrollOffset()
    @AppStorage(UIDevice.current.userInterfaceIdiom == .phone ? "shelf.phoneEpisodeWidth" : "shelf.episodeWidth")
    private var preferredWidth: Double = UIDevice.current.userInterfaceIdiom == .phone ? 190 : 220
    @GestureState private var pinch: CGFloat = 1
    @State private var isPinching = false
    @State private var suppressTapUntil = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var cardWidth: CGFloat {
        let desired = min(440,max(120,preferredWidth * pinch))
        guard width > 0 else { return desired }
        if width < 480 { return min(desired,width) }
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
                                let epContext = TranslationContext(workTitle:workTitle,kindLabel:"剧集")
                                CachedArtwork(address:episode.image,isPinching:isPinching,cacheOwner:cacheOwner).frame(width:cardWidth,height:cardWidth * 9 / 16).clipShape(.rect(cornerRadius:TQ.Radius.still))
                                Text("第 \(episode.number) 集").font(.caption).foregroundStyle(.secondary)
                                TQTranslatedText(sourceText:episode.title,scope:"episode_title",priority:.high,context:epContext,debounceMs:140)
                                    .font(.subheadline.weight(.semibold)).lineLimit(2).foregroundStyle(.primary)
                                TQTranslatedText(sourceText:episode.overview,scope:"episode_overview",priority:.normal,context:epContext,debounceMs:180)
                                    .font(.footnote).lineLimit(3).foregroundStyle(.secondary)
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
                                        .background(.black.opacity(0.62),in:Circle())
                                        .overlay { Circle().strokeBorder(.white.opacity(0.28),lineWidth:0.5) }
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
        .simultaneousGesture(MagnifyGesture()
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
                Button { adjustWidth(-24) } label: { Image(systemName:"minus.magnifyingglass") }
                    .accessibilityLabel("缩小剧集封面").disabled(preferredWidth <= 120)
                    .keyboardShortcut("-",modifiers:.command)
                Button { adjustWidth(24) } label: { Image(systemName:"plus.magnifyingglass") }
                    .accessibilityLabel("放大剧集封面").disabled(preferredWidth >= 440)
                    .keyboardShortcut("=",modifiers:.command)
            }.buttonStyle(.glass)
        }
        #else
        .background {
            Group {
                Button("缩小剧集封面") { adjustWidth(-24) }.keyboardShortcut("-",modifiers:.command).disabled(preferredWidth <= 120)
                Button("放大剧集封面") { adjustWidth(24) }.keyboardShortcut("=",modifiers:.command).disabled(preferredWidth >= 440)
            }
            .frame(width:0,height:0).opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        }
        #endif
        .onChange(of:cardWidth) { _,_ in if !isPinching { updateWindow() } }
        .onChange(of:isPinching) { _,pinching in if !pinching { updateWindow() } }
        .horizontalShelfScrolling().scrollIndicators(.visible,axes:.horizontal)
        .onGeometryChange(for:CGFloat.self,of:{ $0.size.width }) { value in
            guard abs(width - value) > 0.5 else { return }
            var transaction = Transaction(); transaction.disablesAnimations = true
            withTransaction(transaction) { width = value }
            updateWindow()
        }
        .onScrollGeometryChange(for:CGFloat.self,of:{ $0.contentOffset.x }) { _,value in
            offsetBox.x = value; updateWindow()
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
    private func adjustWidth(_ delta: CGFloat) {
        withAnimation(reduceMotion ? nil : .snappy(duration:0.22)) {
            preferredWidth = min(440,max(120,preferredWidth + Double(delta)))
        }
    }
    private func updateWindow() {
        let next = EpisodeWindow.range(offset:Double(offsetBox.x),viewport:Double(width),count:episodes.count,cardWidth:Double(cardWidth))
        if next != window { window = next }
    }
}

struct EpisodeGallery: View {
    @Environment(\.browserTheme) private var theme
    let episodes: [MediaEpisode]
    let initialID: String
    var cacheOwner:String?
    var workTitle:String? = nil
    var play: ((MediaEpisode) -> Void)? = nil

    var body: some View {
        let epContext = TranslationContext(workTitle:workTitle,kindLabel:"剧集")
        MediaBrowserPanel(title:"剧集详情",items:episodes,initialID:initialID,
                          previousLabel:"上一集",nextLabel:"下一集",imageCacheOwner:cacheOwner) { episode,size,showImage in
            let stacked = size.width < 520
            VStack(alignment:.leading,spacing:20) {
                BrowserArtworkPreview(address:episode.image,caption:"第 \(episode.number) 集剧照",cacheOwner:cacheOwner,showImage:showImage)
                    .aspectRatio(16/9,contentMode:.fit)
                (stacked ? AnyLayout(VStackLayout(alignment:.leading,spacing:16)) : AnyLayout(HStackLayout(alignment:.center,spacing:16))) {
                VStack(alignment:.leading,spacing:8) {
                    Text(String(format:"S%02dE%02d",episode.season,episode.number))
                        .font(.subheadline).foregroundStyle(theme?.secondary.color ?? .secondary)
                    TQTranslatedText(sourceText:episode.title,scope:"episode_title",priority:.critical,context:epContext,debounceMs:0,accent:theme?.accent.color ?? Color.accentColor)
                        .font(.title2.bold())
                        .fixedSize(horizontal:false,vertical:true)
                        .accessibilityAddTraits(.isHeader)
                }
                if !stacked { Spacer(minLength:0) }
                if let play {
                    Button { play(episode) } label: {
                        Label("在 Infuse 中打开",systemImage:"play.fill").foregroundStyle((theme?.accent.luminance ?? 0) > 0.179 ? Color.black : Color.white).font(.headline).padding(.horizontal,20).frame(maxWidth:stacked ? .infinity : nil,minHeight:48)
                    }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).fixedSize(horizontal:!stacked,vertical:true)
                }
                }
                TQTranslatedLongText(
                    sourceText:episode.overview,
                    scope:"episode_overview",
                    context:epContext,
                    lineLimit:nil,
                    ink:theme?.primary.color ?? .primary,
                    accent:theme?.accent.color ?? Color.accentColor
                )
            }
        }
    }
}
