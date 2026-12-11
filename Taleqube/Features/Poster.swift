import SwiftUI
import CryptoKit
import ImageIO
#if canImport(UIKit)
import UIKit
#endif
#if canImport(CoreImage)
import CoreImage
import CoreImage.CIFilterBuiltins
#endif

// NSCache shares prepared images between loaders; each view owns its displayed image.
final class DecodedArtworkCache: @unchecked Sendable {
    static let buckets = [256,384,512,768,1024,1536,2048,4096,8192]
    private let storage = NSCache<NSString,UIImage>()
    init() { storage.totalCostLimit = 128 * 1_048_576 }
    func image(for address:String) -> UIImage? { storage.object(forKey:address as NSString) }
    func bestImage(for address:String,pixels:Int) -> UIImage? {
        if let exact = storage.object(forKey:"\(address)|\(pixels)" as NSString) { return exact }
        guard pixels > 0 else { return nil }
        if let index = Self.buckets.firstIndex(of:pixels) {
            if index + 1 < Self.buckets.count, let larger = storage.object(forKey:"\(address)|\(Self.buckets[index + 1])" as NSString) { return larger }
            if index > 0, let smaller = storage.object(forKey:"\(address)|\(Self.buckets[index - 1])" as NSString) { return smaller }
        }
        return nil
    }
    func store(_ image:UIImage,for address:String,cost:Int) { storage.setObject(image,forKey:address as NSString,cost:cost) }
    func remove(_ address:String) {
        storage.removeObject(forKey:"\(address)|0" as NSString)
        for size in Self.buckets { storage.removeObject(forKey:"\(address)|\(size)" as NSString) }
    }
    func clear() { storage.removeAllObjects() }
}

/// CPU decoding has a bounded pool separate from cache metadata and disk coordination.
private enum ArtworkDecoder {
    static let queue:OperationQueue = {
        let queue = OperationQueue(); queue.name = "Taleqube.ImageDecode"
        queue.maxConcurrentOperationCount = 4; queue.qualityOfService = .userInitiated
        return queue
    }()
    static func isValidImageData(_ data:Data) -> Bool {
        guard !data.isEmpty else { return false }
        #if canImport(UIKit)
        guard let source = CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary) else { return false }
        return CGImageSourceGetCount(source) > 0
        #else
        return UIImage(data:data) != nil
        #endif
    }
    static func decode(_ data:Data,pixels:Int) async throws -> UIImage {
        try await withCheckedThrowingContinuation { continuation in
            queue.addOperation {
                autoreleasepool {
                    #if canImport(UIKit)
                    let image:UIImage?
                    if pixels > 0, let source = CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
                       let thumbnail = CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:pixels,kCGImageSourceShouldCacheImmediately:true] as CFDictionary) {
                        let raw = UIImage(cgImage:thumbnail)
                        image = raw.preparingForDisplay() ?? raw
                    } else { image = UIImage(data:data)?.preparingForDisplay() }
                    #else
                    let image = UIImage(data:data)?.preparingForDisplay()
                    #endif
                    if let image { continuation.resume(returning:image) }
                    else { continuation.resume(throwing:URLError(.cannotDecodeContentData)) }
                }
            }
        }
    }
}

enum ArtworkRetention: Sendable { case standard, preferred }

actor PosterCache {
    static let shared = PosterCache()
    #if canImport(UIKit)
    private final class NotificationObserverBox: @unchecked Sendable {
        private let lock = NSLock()
        private var tokens: [NSObjectProtocol] = []
        func store(_ newTokens: [NSObjectProtocol]) {
            lock.lock()
            tokens.append(contentsOf: newTokens)
            lock.unlock()
        }
        deinit {
            lock.lock()
            let current = tokens
            tokens.removeAll()
            lock.unlock()
            for token in current {
                NotificationCenter.default.removeObserver(token)
            }
        }
    }
    private nonisolated let lifecycleObservers = NotificationObserverBox()
    #endif
    init() {
        #if canImport(UIKit)
        let center = NotificationCenter.default
        let memoryToken = center.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.decoded.clear()
            BlurredArtworkCache.shared.clear()
        }
        let resignToken = center.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            Task.detached(priority: .utility) {
                await self.flushOwnersNow()
            }
        }
        lifecycleObservers.store([memoryToken, resignToken])
        #endif
    }
    nonisolated static func pixelBucket(_ pixels:Int) -> Int {
        pixels <= 0 ? 0 : DecodedArtworkCache.buckets.first(where:{ $0 >= pixels }) ?? 8192
    }
    static let limitKey = "artwork.cacheLimitMB"
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpMaximumConnectionsPerHost = 16
        return URLSession(configuration:configuration)
    }()
    private var pending: [String:Task<Data,Error>] = [:]
    private var decoding: [String:Task<UIImage,Error>] = [:]
    private var lastDiskTouch:[URL:Date] = [:]
    nonisolated let decoded = DecodedArtworkCache()
    private let directory = URL.cachesDirectory.appending(path:"AniShelf/Posters")
    // App-managed artwork survives the system's purgeable Caches cleanup.
    private let preferredDirectory = URL.applicationSupportDirectory.appending(path:"AniShelf/PreferredArtwork")
    private var preferredKeys = Set<String>()
    private var generation = UUID()
    private var addressVersions: [String:UUID] = [:]
    private var removals: [String:UUID] = [:]
    private var diskEntries: [URL:(size:Int,date:Date)]?
    private var diskBytes = 0
    private struct Ownership: Codable {
        var addresses: [String:Set<String>]
        var invalidated: [String:Date]
    }
    private var owners: [String:Set<String>] = [:]
    private var invalidated: [String:Date] = [:]
    private var ownersLoaded = false
    private var ownerFile: URL { preferredDirectory.deletingLastPathComponent().appending(path:"artwork-owners.json") }
    private var legacyOwnerFile: URL { directory.deletingLastPathComponent().appending(path:"artwork-owners.json") }
    private func preparePreferredDirectory() throws {
        try FileManager.default.createDirectory(at:preferredDirectory,withIntermediateDirectories:true)
        var folder = preferredDirectory
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }
    private func key(for address:String) -> String {
        SHA256.hash(data:Data(address.utf8)).map { String(format:"%02x",$0) }.joined()
    }
    private func file(for key:String) -> URL {
        (preferredKeys.contains(key) ? preferredDirectory : directory).appending(path:key)
    }
    private func register(_ address:String,retention:ArtworkRetention) throws {
        loadDiskIndex()
        let key = key(for:address)
        guard retention == .preferred else { return }
        preferredKeys.insert(key)
        let old = directory.appending(path:key), target = preferredDirectory.appending(path:key)
        if FileManager.default.fileExists(atPath:old.path) {
            try preparePreferredDirectory()
            if FileManager.default.fileExists(atPath:target.path) { try FileManager.default.removeItem(at:old) }
            else { try FileManager.default.moveItem(at:old,to:target) }
            let entry = diskEntries?[old]
            forgetFile(old)
            if let entry { rememberFile(target,size:entry.size,date:entry.date) }
        }
    }
    private func touch(_ address:String) {
        let file = file(for:key(for:address)), now = Date()
        guard let entry = diskEntries?[file] else { return }
        // Keep eviction recency exact in memory; throttle filesystem metadata writes.
        if now.timeIntervalSince(lastDiskTouch[file] ?? .distantPast) >= 60 {
            try? FileManager.default.setAttributes([.modificationDate:now],ofItemAtPath:file.path)
            lastDiskTouch[file] = now
        }
        rememberFile(file,size:entry.size,date:now)
    }
    private func loadOwners() {
        guard !ownersLoaded else { return }; ownersLoaded = true
        if let data = (try? Data(contentsOf:ownerFile)) ?? (try? Data(contentsOf:legacyOwnerFile)) {
            if let saved = try? JSONDecoder().decode(Ownership.self,from:data) { owners = saved.addresses; invalidated = saved.invalidated }
            else if let saved = try? JSONDecoder().decode([String:Set<String>].self,from:data) { owners = saved }
        }
    }
    private func saveOwners() throws {
        try FileManager.default.createDirectory(at:ownerFile.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(Ownership(addresses:owners,invalidated:invalidated)).write(to:ownerFile,options:.atomic)
    }
    private var ownerWrite:Task<Void,Never>?
    private var ownerWriteRevision = UUID()
    private func registerOwner(_ owner:String?,address:String) {
        loadOwners()
        guard let owner, owners[owner,default:[]].insert(address).inserted else { return }
        ownerWrite?.cancel()
        let revision = UUID()
        ownerWriteRevision = revision
        ownerWrite = Task { [weak self] in
            try? await Task.sleep(for:.seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            await self.flushOwners(revision:revision)
        }
    }
    private func flushOwners(revision:UUID) async {
        guard ownerWriteRevision == revision else { return }
        ownerWrite = nil
        do { try saveOwners() }
        catch { await DiagnosticLog.shared.record("warning",component:"artwork-cache",message:"图片缓存索引写入失败：" + error.localizedDescription) }
    }
    func flushOwnersNow() async {
        guard ownerWrite != nil else { return }
        ownerWrite?.cancel()
        ownerWrite = nil
        ownerWriteRevision = UUID()
        do { try saveOwners() }
        catch { await DiagnosticLog.shared.record("warning",component:"artwork-cache",message:"图片缓存索引写入失败：" + error.localizedDescription) }
    }
    private var limit: Int { max(0, UserDefaults.standard.object(forKey:Self.limitKey) as? Int ?? 512) * 1_048_576 }
    func data(for address:String,owner:String? = nil,retention:ArtworkRetention = .standard) async throws -> Data {
        try await loadData(for:address,owner:owner,retention:retention,validateDisk:true).data
    }
    private func loadData(for address:String,owner:String?,retention:ArtworkRetention,validateDisk:Bool) async throws -> (data:Data,fromDisk:Bool) {
        #if targetEnvironment(simulator) || DEBUG
        if DemoPreview.isActive, let local = DemoPreview.imageData(for:address) {
            return (local,true)
        }
        #endif
        registerOwner(owner,address:address)
        try Task.checkCancellation()
        do { try register(address,retention:retention); try trim() }
        catch { await DiagnosticLog.shared.record("warning",component:"artwork-cache",message:"图片缓存整理失败：" + error.localizedDescription) }
        guard let url = URL(string:address), url.scheme == "https" else { throw URLError(.badURL) }
        let key = key(for:address)
        let file = file(for:key)
        if let owner, let reset = invalidated[owner],
           let created = try? file.resourceValues(forKeys:[.creationDateKey]).creationDate, created < reset {
            try? FileManager.default.removeItem(at:file)
            forgetFile(file)
        }
        if let data = try? Data(contentsOf:file), !data.isEmpty, (!validateDisk || ArtworkDecoder.isValidImageData(data)) {
            rememberFile(file,size:data.count,date:diskEntries?[file]?.date ?? Date())
            touch(address)
            return (data,true)
        }
        // A partial or obsolete disk entry must not make this URL fail forever.
        if FileManager.default.fileExists(atPath:file.path) {
            try? FileManager.default.removeItem(at:file)
            forgetFile(file)
        }
        if let task = pending[address] { return (try await task.value,false) }
        let revision = generation
        let version = UUID(); addressVersions[address] = version
        let session = self.session
        let task = Task<Data,Error> {
            // All artwork uses this bounded cache, without a second URLCache copy.
            let request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData)
            for attempt in 0..<3 {
                do {
                    let (data,response) = try await session.data(for:request)
                    guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                    if (response.statusCode == 429 || (500..<600).contains(response.statusCode)), attempt < 2 {
                        try await Task.sleep(for:.seconds(attempt + 1))
                        continue
                    }
                    guard (200..<300).contains(response.statusCode), ArtworkDecoder.isValidImageData(data) else { throw URLError(.cannotDecodeContentData) }
                    return data
                } catch {
                    try Task.checkCancellation()
                    let transient = (error as? URLError).map {
                        [.timedOut, .networkConnectionLost, .notConnectedToInternet,
                         .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains($0.code)
                    } ?? false
                    guard transient, attempt < 2 else { throw error }
                    try await Task.sleep(for:.seconds(attempt + 1))
                }
            }
            throw URLError(.badServerResponse)
        }
        pending[address] = task
        defer { if generation == revision && addressVersions[address] == version { pending[address] = nil } }
        let data = try await task.value
        guard !task.isCancelled, generation == revision, addressVersions[address] == version else { throw CancellationError() }
        if !task.isCancelled, generation == revision, addressVersions[address] == version, limit > 0, data.count <= limit {
            do {
                // A second consumer may promote the URL while its download is pending.
                let file = self.file(for:key)
                if preferredKeys.contains(key) { try preparePreferredDirectory() }
                else { try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true) }
                try data.write(to:file,options:.atomic)
                rememberFile(file,size:data.count,date:Date())
                try trim()
            } catch {
                await DiagnosticLog.shared.record("warning",component:"artwork-cache",message:"图片缓存写入失败：" + error.localizedDescription)
            }
        }
        return (data,false)
    }
    private func decodeImage(_ bytes:Data,address:String,cacheKey:String,pixels:Int,revision:UUID,removal:UUID?) async throws -> UIImage {
        let task:Task<UIImage,Error>
        let ownsTask:Bool
        if let existing = decoding[cacheKey] { task = existing; ownsTask = false }
        else {
            task = Task { try await ArtworkDecoder.decode(bytes,pixels:pixels) }
            decoding[cacheKey] = task; ownsTask = true
        }
        defer { if ownsTask, generation == revision, removals[address] == removal { decoding[cacheKey] = nil } }
        return try await task.value
    }
    /// Decode and prepare bitmap storage on the cache actor, away from SwiftUI.
    func image(for address:String,owner:String? = nil,retention:ArtworkRetention = .standard,maxPixelSize:Int = 0) async throws -> UIImage {
        let pixels = Self.pixelBucket(maxPixelSize)
        let cacheKey = "\(address)|\(pixels)"
        registerOwner(owner,address:address)
        try Task.checkCancellation()
        do { try register(address,retention:retention) }
        catch { await DiagnosticLog.shared.record("warning",component:"artwork-cache",message:"图片缓存升级失败：" + error.localizedDescription) }
        if let image = decoded.image(for:cacheKey) { touch(address); return image }
        let revision = generation, removal = removals[address]
        var loaded = try await loadData(for:address,owner:owner,retention:retention,validateDisk:false)
        guard generation == revision, removals[address] == removal else { throw CancellationError() }
        if let image = decoded.image(for:cacheKey) { return image }
        let prepared: UIImage
        do {
            prepared = try await decodeImage(loaded.data,address:address,cacheKey:cacheKey,pixels:pixels,revision:revision,removal:removal)
        } catch where loaded.fromDisk && !(error is CancellationError) {
            try Task.checkCancellation()
            guard generation == revision, removals[address] == removal else { throw CancellationError() }
            let diskFile = file(for:key(for:address))
            if FileManager.default.fileExists(atPath:diskFile.path) {
                try? FileManager.default.removeItem(at:diskFile)
                forgetFile(diskFile)
            }
            loaded = try await loadData(for:address,owner:owner,retention:retention,validateDisk:true)
            guard generation == revision, removals[address] == removal else { throw CancellationError() }
            prepared = try await decodeImage(loaded.data,address:address,cacheKey:cacheKey,pixels:pixels,revision:revision,removal:removal)
        }
        try Task.checkCancellation()
        guard generation == revision, removals[address] == removal else { throw CancellationError() }
        if limit > 0 { decoded.store(prepared,for:cacheKey,cost:prepared.cgImage.map { $0.bytesPerRow * $0.height } ?? loaded.data.count) }
        return prepared
    }
    nonisolated func prefetch(_ addresses: [String], owner: String? = nil, retention: ArtworkRetention = .standard, maxPixelSize: Int = 0) {
        let pixels = Self.pixelBucket(maxPixelSize)
        var seen = Set<String>()
        var pendingAddresses: [String] = []
        pendingAddresses.reserveCapacity(min(8, addresses.count))
        for address in addresses where !address.isEmpty {
            guard seen.insert(address).inserted else { continue }
            guard decoded.image(for: "\(address)|\(pixels)") == nil else { continue }
            pendingAddresses.append(address)
            if pendingAddresses.count >= 8 { break }
        }
        guard !pendingAddresses.isEmpty else { return }
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            await withTaskGroup(of: Void.self) { group in
                var iterator = pendingAddresses.makeIterator()
                for _ in 0..<min(3, pendingAddresses.count) {
                    if let next = iterator.next() {
                        group.addTask(priority: .utility) {
                            _ = try? await self.image(for: next, owner: owner, retention: retention, maxPixelSize: maxPixelSize)
                        }
                    }
                }
                while await group.next() != nil {
                    if let next = iterator.next() {
                        group.addTask(priority: .utility) {
                            _ = try? await self.image(for: next, owner: owner, retention: retention, maxPixelSize: maxPixelSize)
                        }
                    }
                }
            }
        }
    }
    func remove(_ addresses:[String],owners identities:Set<String> = []) throws {
        loadOwners()
        let registered = identities.flatMap { owners[$0] ?? [] }
        for id in identities { owners[id] = nil; invalidated[id] = Date() }
        ownerWrite?.cancel(); ownerWrite = nil; ownerWriteRevision = UUID()
        try saveOwners()
        for address in Set(addresses + registered) where !address.isEmpty {
            addressVersions[address] = UUID(); removals[address] = UUID()
            decoded.remove(address)
            #if canImport(UIKit)
            ArtworkPaletteCache.shared.remove(address)
            #endif
            for key in Array(decoding.keys) where key.hasPrefix(address + "|") { decoding.removeValue(forKey:key)?.cancel() }
            pending.removeValue(forKey:address)?.cancel()
            let key = key(for:address)
            for folder in [directory,preferredDirectory] {
                let file = folder.appending(path:key)
                if FileManager.default.fileExists(atPath:file.path) { try FileManager.default.removeItem(at:file) }
                forgetFile(file)
            }
            preferredKeys.remove(key)
        }
    }
    func usage() -> Int { loadDiskIndex(); return diskBytes }
    func setLimit(megabytes:Int) throws {
        UserDefaults.standard.set(max(0,megabytes),forKey:Self.limitKey)
        if megabytes <= 0 { decoded.clear() }
        try trim()
    }
    func clear() throws {
        generation = UUID()
        decoded.clear(); addressVersions.removeAll(); removals.removeAll()
        #if canImport(UIKit)
        ArtworkPaletteCache.shared.clear()
        BlurredArtworkCache.shared.clear()
        #endif
        decoding.values.forEach { $0.cancel() }; decoding.removeAll(); lastDiskTouch.removeAll()
        pending.values.forEach { $0.cancel() }; pending.removeAll()
        ownerWrite?.cancel(); ownerWrite = nil; ownerWriteRevision = UUID()
        owners = [:]; invalidated = [:]; ownersLoaded = true
        if FileManager.default.fileExists(atPath:ownerFile.path) { try FileManager.default.removeItem(at:ownerFile) }
        for path in [directory,preferredDirectory,legacyOwnerFile] {
            if FileManager.default.fileExists(atPath:path.path) { try FileManager.default.removeItem(at:path) }
        }
        preferredKeys.removeAll()
        diskEntries = nil; diskBytes = 0
    }
    private func entries() -> [(url:URL,size:Int,date:Date)] {
        let files = [directory,preferredDirectory].flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? []).map { folder.appending(path:$0) }
        }
        return files.compactMap { file in
            guard let values = try? file.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey]) else { return nil }
            return (file,values.fileSize ?? 0,values.contentModificationDate ?? .distantPast)
        }
    }
    private func loadDiskIndex() {
        guard diskEntries == nil else { return }
        let files = entries()
        preferredKeys.formUnion((try? FileManager.default.contentsOfDirectory(atPath:preferredDirectory.path)) ?? [])
        diskEntries = Dictionary(uniqueKeysWithValues:files.map { ($0.url,(size:$0.size,date:$0.date)) })
        diskBytes = files.reduce(0) { $0 + $1.size }
    }
    private func forgetFile(_ file:URL) {
        if let old = diskEntries?.removeValue(forKey:file) { diskBytes -= old.size }
    }
    private func rememberFile(_ file:URL,size:Int,date:Date) {
        loadDiskIndex()
        forgetFile(file)
        diskEntries?[file] = (size,date); diskBytes += size
    }
    private func trim() throws {
        loadDiskIndex()
        let budget = limit
        guard diskBytes > budget else { return }
        let files = (diskEntries ?? [:]).sorted {
            let leftPreferred = preferredKeys.contains($0.key.lastPathComponent)
            let rightPreferred = preferredKeys.contains($1.key.lastPathComponent)
            if leftPreferred != rightPreferred { return !leftPreferred }
            return $0.value.date < $1.value.date
        }
        for file in files {
            guard diskBytes > budget else { break }
            // iOS may purge cache files independently of this process.
            if FileManager.default.fileExists(atPath:file.key.path) { try FileManager.default.removeItem(at:file.key) }
            forgetFile(file.key)
        }
    }
}

// A dense color backing keeps the lettering independent of the poster beneath
// the glass. Apply glass to the backing only, preserving the exact ink color.
private struct CoverBadge: View {
    let text: String
    let fill: Color
    let ink: Color
    var body: some View {
        Text(text).font(.caption2.bold()).lineLimit(1)
            .foregroundStyle(ink)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .frame(minHeight: 20)
            .background(fill, in: Capsule())
            .overlay { Capsule().strokeBorder(ink.opacity(0.18), lineWidth: 0.5) }
    }
}

struct BookBadge: View {
    var isNovel = false
    @Environment(\.colorScheme) private var colorScheme
    private var fill: Color {
        if colorScheme == .dark {
            return isNovel ? Color(red:0.08,green:0.27,blue:0.16) : Color("BrandWarm")
        }
        return isNovel ? Color(red:0.66,green:0.88,blue:0.65) : Color("BrandWarm")
    }
    private var ink: Color {
        if colorScheme == .dark {
            return isNovel ? Color(red:0.80,green:1.0,blue:0.81) : Color(red:0.29,green:0.13,blue:0.01)
        }
        return isNovel ? Color(red:0.06,green:0.23,blue:0.10) : Color(red:0.29,green:0.13,blue:0.01)
    }
    var body: some View {
        CoverBadge(text:isNovel ? "文" : "漫",fill:fill,ink:ink)
            .padding(6)
            .accessibilityLabel(isNovel ? "小说" : "漫画")
    }
}

enum StatusAppearance {
    case active, completed, planned, paused, dropped, repeating, rated

    init(_ status: String) {
        switch status {
        case "进行中", "观看中", "阅读中", "在看", "在读", "连载中", "播出中": self = .active
        case "已完成", "已观看", "已完结", "完成": self = .completed
        case "已暂停", "搁置", "待确认": self = .paused
        case "已放弃", "放弃": self = .dropped
        case "重温中", "重温": self = .repeating
        case "已评分", "评分": self = .rated
        default: self = .planned
        }
    }
    private var hue: Double {
        switch self {
        case .active: 0.60
        case .completed: 0.39
        case .planned: 0.61
        case .paused: 0.10
        case .dropped: 0.00
        case .repeating: 0.76
        case .rated: 0.50
        }
    }
    func ink(dark: Bool) -> Color {
        Color(hue:hue,saturation:self == .planned ? 0 : (dark ? 0.30 : 0.85),brightness:dark ? 1 : 0.40)
    }
    func fill(dark: Bool) -> Color {
        Color(hue:hue,saturation:self == .planned ? 0 : (dark ? 0.55 : 0.10),brightness:dark ? 0.22 : 0.98)
    }
    func menuDot(dark: Bool) -> Color {
        // Solid menu dots share the badge hues, with a brighter, softer tone.
        Color(hue:hue,saturation:self == .planned ? 0 : (dark ? 0.30 : 0.62),
              brightness:dark ? 1 : (self == .planned ? 0.62 : 0.85))
    }
}

// Original-rendering images retain each status color in native menus.
struct StatusMenuLabel: View {
    let status: String
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Label {
            Text(status)
        } icon: {
            Image(uiImage:(UIImage(systemName:"circle.fill") ?? UIImage())
                .withTintColor(UIColor(StatusAppearance(status).menuDot(dark:scheme == .dark)),renderingMode:.alwaysOriginal))
                .renderingMode(.original)
        }
    }
}

// Both badge locations share the same opaque surface so poster artwork cannot
// shift the status color. Only the shape and spacing vary by location.
struct CoverStatusBadge: View {
    let status: String
    var isBook = false
    var body: some View { TQStatusPill(status:status,compact:true,isBook:isBook).padding(6) }
}
struct Poster: View {
    let work: Work
    var showsBookBadge = true
    var isPinching = false
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var loadedAddress: String?
    @State private var frozenPixels: Int?
    var body: some View {
        GeometryReader { geometry in
            let livePixels = PosterCache.pixelBucket(Int(max(geometry.size.width,geometry.size.height) * displayScale))
            let pixels = isPinching ? (frozenPixels ?? livePixels) : livePixels
            let cache = PosterCache.shared.decoded
            let exactHit = work.image.isEmpty ? nil : cache.image(for:"\(work.image)|\(pixels)")
            let displayedImage = exactHit
                ?? (loadedAddress == work.image ? image : nil)
                ?? (work.image.isEmpty ? nil : cache.bestImage(for:work.image,pixels:pixels))
            ZStack {
                Color(.tertiarySystemFill)
                if let image = displayedImage {
                    Image(uiImage:image).resizable().scaledToFill()
                        .frame(width:geometry.size.width,height:geometry.size.height)
                }
                else { Image(systemName:work.kind == .manga ? "book.closed" : "film").font(.largeTitle).foregroundStyle(.tertiary) }
            }.frame(width:geometry.size.width,height:geometry.size.height).clipped()
            .onChange(of:isPinching) { _,pinching in
                frozenPixels = pinching ? livePixels : nil
            }
            .task(id:"\(work.image)|\(pixels)") {
                guard !work.image.isEmpty else { return }
                if PosterCache.shared.decoded.image(for:"\(work.image)|\(pixels)") != nil { return }
                do {
                    let cached = try await PosterCache.shared.image(for:work.image,owner:work.id,retention:.preferred,maxPixelSize:pixels)
                    try Task.checkCancellation()
                    var transaction = Transaction(); transaction.disablesAnimations = true
                    withTransaction(transaction) { image = cached; loadedAddress = work.image }
                } catch {
                    guard !Task.isCancelled else { return }
                    DiagnosticLog.shared.record("warning",component:"artwork",message:"封面加载失败（\(work.id)）：" + error.localizedDescription)
                }
            }
        }
        .clipShape(.rect(cornerRadius:12))
        .overlay { RoundedRectangle(cornerRadius:12).strokeBorder(.white.opacity(0.12),lineWidth:0.5) }
        .overlay(alignment:.bottomTrailing) { if showsBookBadge && (work.isNovel || work.isComic) { BookBadge(isNovel:work.isNovel) } }
        .accessibilityHidden(true)

    }
}

enum ArtworkTransition {
    static let topBlurRadius: CGFloat = 32
    static let bottomHeight: CGFloat = 140
    static var fadeStops: [Gradient.Stop] {
        (0...16).map { index in
            let t = Double(index) / 16
            let smooth = t * t * (3 - 2 * t)
            return .init(color:.white.opacity(1 - smooth),location:t)
        }
    }
}

final class BlurredArtworkCache: @unchecked Sendable {
    static let shared = BlurredArtworkCache()
    private final class Box {
        weak var source: UIImage?
        let blurred: UIImage
        init(source:UIImage,blurred:UIImage) {
            self.source = source
            self.blurred = blurred
        }
    }
    private let storage: NSCache<NSString,Box> = {
        let cache = NSCache<NSString,Box>()
        cache.totalCostLimit = 32 * 1_048_576
        return cache
    }()
    #if canImport(CoreImage)
    private let context = CIContext(options:[.useSoftwareRenderer:false])
    #endif
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Taleqube.ArtworkBlur"
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()

    private func cacheKey(for image:UIImage,radius:CGFloat) -> NSString {
        "\(ObjectIdentifier(image).hashValue)|\(Int((radius * 10).rounded()))" as NSString
    }

    func cached(for image:UIImage,radius:CGFloat) -> UIImage? {
        guard let box = storage.object(forKey:cacheKey(for:image,radius:radius)),
              box.source === image else { return nil }
        return box.blurred
    }

    func blurred(_ image:UIImage,radius:CGFloat) async -> UIImage? {
        let keyString = "\(ObjectIdentifier(image).hashValue)|\(Int((radius * 10).rounded()))"
        if let box = storage.object(forKey:keyString as NSString), box.source === image { return box.blurred }
        return await withCheckedContinuation { continuation in
            queue.addOperation { [weak self] in
                autoreleasepool {
                    guard let self else { continuation.resume(returning:nil); return }
                    let key = keyString as NSString
                    if let box = self.storage.object(forKey:key), box.source === image {
                        continuation.resume(returning:box.blurred)
                        return
                    }
                    guard let rendered = self.render(image,radius:radius) else {
                        continuation.resume(returning:nil)
                        return
                    }
                    let cost = rendered.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
                    self.storage.setObject(Box(source:image,blurred:rendered),forKey:key,cost:cost)
                    continuation.resume(returning:rendered)
                }
            }
        }
    }

    func clear() { storage.removeAllObjects() }

    private func render(_ image:UIImage,radius:CGFloat) -> UIImage? {
        #if canImport(CoreImage)
        guard radius > 0, let cgImage = image.cgImage else { return nil }
        let source = CIImage(cgImage:cgImage)
        let extent = source.extent
        guard extent.width > 0, extent.height > 0 else { return nil }
        let maxDimension: CGFloat = 512
        let scale = min(1,maxDimension / max(extent.width,extent.height))
        let working = scale < 1 ? source.transformed(by:CGAffineTransform(scaleX:scale,y:scale)) : source
        let workingExtent = working.extent
        let pixelScale = max(1,min(3,max(extent.width,extent.height) / 400))
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = working.clampedToExtent()
        filter.radius = max(0.5,Float(radius * scale * pixelScale))
        guard let output = filter.outputImage?.cropped(to:workingExtent),
              let rendered = context.createCGImage(output,from:workingExtent) else { return nil }
        let raw = UIImage(cgImage:rendered,scale:image.scale,orientation:image.imageOrientation)
        return raw.preparingForDisplay() ?? raw
        #else
        return nil
        #endif
    }
}

/// The banner keeps its own crop; only blurred artwork fills the space above it.
struct TopExtendedArtwork: View {
    let image: UIImage
    let extensionHeight: CGFloat
    private let transitionHeight: CGFloat = 40
    @State private var renderedTop: (id:ObjectIdentifier,image:UIImage)?
    @State private var renderedSeam: (id:ObjectIdentifier,image:UIImage)?

    private var blurredTop: UIImage? {
        let id = ObjectIdentifier(image)
        if renderedTop?.id == id { return renderedTop?.image }
        return BlurredArtworkCache.shared.cached(for:image,radius:ArtworkTransition.topBlurRadius)
    }

    private var blurredSeam: UIImage? {
        let id = ObjectIdentifier(image)
        if renderedSeam?.id == id { return renderedSeam?.image }
        return BlurredArtworkCache.shared.cached(for:image,radius:14)
    }

    var body: some View {
        let topImage = blurredTop
        let seamImage = blurredSeam
        GeometryReader { proxy in
            let bannerHeight = max(1,proxy.size.height - extensionHeight)
            ZStack(alignment:.bottom) {
                if let topImage {
                    Image(uiImage:topImage).resizable().scaledToFill()
                        .frame(width:proxy.size.width,height:proxy.size.height).clipped()
                } else {
                    Image(uiImage:image).resizable().scaledToFill()
                        .frame(width:proxy.size.width,height:proxy.size.height)
                        .clipped().blur(radius:ArtworkTransition.topBlurRadius,opaque:true)
                }
                ZStack(alignment:.top) {
                    Image(uiImage:image).resizable().scaledToFill()
                        .frame(width:proxy.size.width,height:bannerHeight).clipped()
                    if let seamImage {
                        Image(uiImage:seamImage).resizable().scaledToFill()
                            .frame(width:proxy.size.width,height:bannerHeight).clipped()
                            .mask {
                                LinearGradient(stops:ArtworkTransition.fadeStops,startPoint:.top,endPoint:.bottom)
                                    .frame(height:transitionHeight)
                                    .frame(maxHeight:.infinity,alignment:.top)
                            }
                    }
                }
                .frame(width:proxy.size.width,height:bannerHeight)
                .mask {
                    VStack(spacing:0) {
                        LinearGradient(stops:ArtworkTransition.fadeStops,startPoint:.bottom,endPoint:.top)
                            .frame(height:min(20,bannerHeight))
                        Color.white
                    }
                }
            }
            .frame(width:proxy.size.width,height:proxy.size.height).clipped()
        }
        .task(id:ObjectIdentifier(image)) {
            let id = ObjectIdentifier(image)
            async let top = BlurredArtworkCache.shared.blurred(image,radius:ArtworkTransition.topBlurRadius)
            async let seam = BlurredArtworkCache.shared.blurred(image,radius:14)
            let (topResult,seamResult) = await (top,seam)
            guard !Task.isCancelled else { return }
            if let topResult { renderedTop = (id,topResult) }
            if let seamResult { renderedSeam = (id,seamResult) }
        }
    }
}

/// Blur is masked after filtering so it cannot spread above the bottom band.
struct ProgressiveArtwork: View {
    let image: UIImage
    var strength: CGFloat = 12
    @State private var renderedBlur: (id:ObjectIdentifier,strength:CGFloat,image:UIImage)?

    private var blurredImage: UIImage? {
        let id = ObjectIdentifier(image)
        if let renderedBlur, renderedBlur.id == id, renderedBlur.strength == strength { return renderedBlur.image }
        return BlurredArtworkCache.shared.cached(for:image,radius:strength)
    }

    var body: some View {
        let blurred = blurredImage
        GeometryReader { proxy in
            ZStack {
                artwork(image,size:proxy.size)
                if let blurred {
                    artwork(blurred,size:proxy.size)
                        .mask {
                            LinearGradient(stops:[.init(color:.clear,location:0.08),.init(color:.white,location:0.82)],startPoint:.top,endPoint:.bottom)
                                .frame(height:min(ArtworkTransition.bottomHeight,proxy.size.height))
                                .frame(maxHeight:.infinity,alignment:.bottom)
                        }
                } else {
                    artwork(image,size:proxy.size).blur(radius:strength)
                        .mask {
                            LinearGradient(stops:[.init(color:.clear,location:0.12),.init(color:.white,location:0.82)],startPoint:.top,endPoint:.bottom)
                                .frame(height:min(ArtworkTransition.bottomHeight,proxy.size.height))
                                .frame(maxHeight:.infinity,alignment:.bottom)
                        }
                }
            }.clipped()
        }
        .task(id:"\(ObjectIdentifier(image).hashValue)|\(Int((strength * 10).rounded()))") {
            let id = ObjectIdentifier(image)
            guard let result = await BlurredArtworkCache.shared.blurred(image,radius:strength), !Task.isCancelled else { return }
            renderedBlur = (id,strength,result)
        }
    }
    private func artwork(_ source:UIImage,size:CGSize) -> some View {
        Image(uiImage:source).resizable().scaledToFill().frame(width:size.width,height:size.height).clipped()
    }
}

extension ArtworkColor {
    var color: Color { Color(red:red,green:green,blue:blue) }
}

struct ArtworkThemeBackground: View {
    let theme: ArtworkTheme
    var body: some View {
        ZStack {
            LinearGradient(colors:[theme.canvas.color,theme.bottom.color],startPoint:.top,endPoint:.bottom)
            RadialGradient(colors:[theme.accent.color.opacity(0.08),.clear],
                           center:.topTrailing,startRadius:0,endRadius:560)
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

final class ArtworkPaletteCache: @unchecked Sendable {
    static let shared = ArtworkPaletteCache()
    private final class Box {
        let palette: ArtworkPalette
        init(_ palette:ArtworkPalette) { self.palette = palette }
    }
    private let storage: NSCache<NSString,Box> = {
        let cache = NSCache<NSString,Box>()
        cache.countLimit = 256
        return cache
    }()
    func palette(for address:String) -> ArtworkPalette? {
        storage.object(forKey:address as NSString)?.palette
    }
    func store(_ palette:ArtworkPalette,for address:String) {
        storage.setObject(Box(palette),forKey:address as NSString)
    }
    func remove(_ address:String) {
        storage.removeObject(forKey:address as NSString)
    }
    func clear() { storage.removeAllObjects() }
}

extension ArtworkPalette {
    func color(dark:Bool,intensity:Double = 1) -> Color {
        let (r,g,b) = components(dark:dark,intensity:intensity)
        return Color(red:r,green:g,blue:b)
    }
}
struct ArtworkAmbientBackground: View {
    let address:String
    var intensity:Double = 1
    var cacheOwner:String?
    @Environment(\.colorScheme) private var scheme
    @State private var palette = ArtworkPalette.neutral
    @State private var loadedAddress = ""
    private var currentPalette: ArtworkPalette {
        if loadedAddress == address { return palette }
        return ArtworkPaletteCache.shared.palette(for:address) ?? .neutral
    }
    var body: some View {
        let active = currentPalette
        LinearGradient(colors:[active.color(dark:scheme == .dark,intensity:intensity),Color(.systemGroupedBackground)],startPoint:.topLeading,endPoint:.bottomTrailing)
            .ignoresSafeArea()
            .animation(.easeInOut(duration:0.5),value:active)
            .task(id:address) {
                if address.isEmpty {
                    palette = .neutral; loadedAddress = ""
                    return
                }
                if let cached = ArtworkPaletteCache.shared.palette(for:address) {
                    palette = cached; loadedAddress = address
                    return
                }
                palette = .neutral; loadedAddress = ""
                guard let data = try? await PosterCache.shared.data(for:address,owner:cacheOwner,retention:.preferred) else { return }
                let sampled = await Task.detached(priority:.utility) { ArtworkPalette.extract(data) }.value
                guard !Task.isCancelled else { return }
                ArtworkPaletteCache.shared.store(sampled,for:address)
                palette = sampled; loadedAddress = address
            }
    }
}

struct StatusBadge: View {
    let text: String
    var body: some View {
        TQStatusPill(status:text)
    }
}
