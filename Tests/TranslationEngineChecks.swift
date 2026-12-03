import Foundation

/// Thread-safe mock backend for deterministic, zero-network `TranslationScheduler` testing.
private final class MockTranslationBackend: TranslationBackend, @unchecked Sendable {
    typealias Handler = @Sendable (
        _ items: [(id: Int, text: String)],
        _ scope: String,
        _ context: TranslationContext,
        _ config: TranslationConfigSnapshot,
        _ onPartialItem: (@Sendable (Int, String) -> Void)?
    ) async throws -> TranslationBatchResponse

    private let lock = NSLock()
    private var _callCount = 0
    private var _currentInFlight = 0
    private var _maxObservedInFlight = 0
    private var _handler: Handler

    init(handler: @escaping Handler) {
        self._handler = handler
    }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _callCount
    }

    var maxObservedInFlight: Int {
        lock.lock()
        defer { lock.unlock() }
        return _maxObservedInFlight
    }

    func resetMetrics() {
        lock.lock()
        _callCount = 0
        _currentInFlight = 0
        _maxObservedInFlight = 0
        lock.unlock()
    }

    func setHandler(_ handler: @escaping Handler) {
        lock.lock()
        _handler = handler
        lock.unlock()
    }

    private func beginCall() -> Handler {
        lock.lock()
        defer { lock.unlock() }
        _callCount += 1
        _currentInFlight += 1
        if _currentInFlight > _maxObservedInFlight {
            _maxObservedInFlight = _currentInFlight
        }
        return _handler
    }

    private func endCall() {
        lock.lock()
        _currentInFlight -= 1
        lock.unlock()
    }

    func translateBatch(
        items: [(id: Int, text: String)],
        scope: String,
        context: TranslationContext,
        config: TranslationConfigSnapshot,
        onPartialItem: (@Sendable (Int, String) -> Void)?
    ) async throws -> TranslationBatchResponse {
        let handler = beginCall()
        defer { endCall() }
        return try await handler(items, scope, context, config, onPartialItem)
    }

    func testConnection(config: TranslationConfigSnapshot) async throws -> TranslationConnectionTestResult {
        TranslationConnectionTestResult(latencyMs: 1, model: config.model, sampleOutput: "进击的巨人")
    }
}

private final class AtomicCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return _value
    }

    @discardableResult
    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        _value += 1
        return _value
    }
}

private final class LockedList<Element: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Element] = []

    func append(_ element: Element) {
        lock.lock()
        items.append(element)
        lock.unlock()
    }

    var snapshot: [Element] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

private final class ContinuationOnce<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?
    private var resolved: Value?
    private var deliveryCount = 0

    var deliveries: Int {
        lock.lock()
        defer { lock.unlock() }
        return deliveryCount
    }

    func attach(_ cont: CheckedContinuation<Value, Never>) {
        lock.lock()
        if let value = resolved {
            lock.unlock()
            cont.resume(returning: value)
            return
        }
        continuation = cont
        lock.unlock()
    }

    func resolve(_ value: Value) {
        lock.lock()
        deliveryCount += 1
        guard resolved == nil else {
            lock.unlock()
            return
        }
        resolved = value
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(returning: value)
    }
}

@main
struct TranslationEngineChecks {
    @MainActor
    static func main() async throws {
        var passed = 0
        func check(_ condition: Bool, _ label: String) {
            precondition(condition, "FAILED: \(label)")
            passed += 1
            print("PASS: \(label)")
        }

        // MARK: 1. TranslationLocalFilter
        check(TranslationLocalFilter.shouldTranslateToChinese("進撃の巨人"), "Filter translates Japanese kana title")
        check(TranslationLocalFilter.shouldTranslateToChinese("ソードアート・オンライン"), "Filter translates katakana title")
        check(TranslationLocalFilter.shouldTranslateToChinese("東京駅"), "Filter catches Japanese Shinjitai kanji 東京駅")
        check(TranslationLocalFilter.shouldTranslateToChinese("黒執事"), "Filter catches Japanese Shinjitai kanji 黒執事")
        check(TranslationLocalFilter.shouldTranslateToChinese("桜戦記"), "Filter catches Japanese Shinjitai kanji 桜戦記")
        check(TranslationLocalFilter.shouldTranslateToChinese("劇場版"), "Filter catches Japanese media marker 劇場版")
        check(TranslationLocalFilter.japaneseSpecificKanji.count >= 190, "Japanese Shinjitai/Kokuji kanji set is populated")

        check(TranslationLocalFilter.shouldTranslateToChinese("Attack on Titan"), "Filter translates English title")
        check(TranslationLocalFilter.shouldTranslateToChinese("Dune: Part Two"), "Filter translates English subtitle")

        check(!TranslationLocalFilter.shouldTranslateToChinese("这是中文简介，包含 English 名字。"), "Filter skips Chinese prose with embedded English")
        check(!TranslationLocalFilter.shouldTranslateToChinese("进击的巨人 最终季"), "Filter skips pure Simplified Chinese title")
        check(!TranslationLocalFilter.shouldTranslateToChinese(""), "Filter skips empty string")
        check(!TranslationLocalFilter.shouldTranslateToChinese("   \n\t  "), "Filter skips whitespace-only string")
        check(!TranslationLocalFilter.shouldTranslateToChinese("2024-05-01"), "Filter skips pure dates/numbers")
        check(!TranslationLocalFilter.shouldTranslateToChinese("123456"), "Filter skips pure digits")
        check(!TranslationLocalFilter.shouldTranslateToChinese("!!! ??? ★☆ 🎬"), "Filter skips pure symbols and emoji")
        check(!TranslationLocalFilter.shouldTranslateToChinese("https://example.com/anime/123"), "Filter skips standalone URL")
        check(!TranslationLocalFilter.shouldTranslateToChinese("@studio_trigger #42"), "Filter skips handles and numeric tags")
        check(!TranslationLocalFilter.shouldTranslateToChinese("TMDB"), "Filter skips non-translatable platform token")

        let urlSample = "Official site: https://example.com/a?x=1 and www.example.org/b for details."
        let protected = TranslationLocalFilter.protectLinks(in: urlSample)
        check(protected.masked.contains("⟦U0⟧") && protected.masked.contains("⟦U1⟧"), "URL protector replaces URLs with ⟦U0⟧/⟦U1⟧ placeholders")
        check(!protected.masked.contains("https://example.com/a") && !protected.masked.contains("www.example.org/b"), "URL protector strips raw URLs from masked text")
        let restored = protected.restore("官方网站：⟦U0⟧ 与 ⟦U1⟧ 查看详情。")
        check(restored == "官方网站：https://example.com/a?x=1 与 www.example.org/b 查看详情。", "URL protector restores exact original URLs verbatim")

        // MARK: 2. TranslationRefusalDetector
        check(
            TranslationRefusalDetector.looksLikeRefusal(
                original: "Some edgy synopsis",
                output: "抱歉，我无法翻译这段文本，因为它违反了内容政策。"
            ),
            "Refusal detector catches Chinese policy refusal"
        )
        check(
            TranslationRefusalDetector.looksLikeRefusal(
                original: "Some anime overview",
                output: "As an AI language model, I cannot translate explicit content due to safety guidelines."
            ),
            "Refusal detector catches English policy refusal"
        )
        check(
            TranslationRefusalDetector.looksLikeRefusal(
                original: "ある作品のあらすじ",
                output: "申し訳ありませんが、コンテンツポリシーにより翻訳できません。"
            ),
            "Refusal detector catches Japanese policy refusal"
        )
        check(
            TranslationRefusalDetector.looksLikeRefusal(original: "Valid title", output: "   \n "),
            "Refusal detector rejects empty/whitespace output"
        )
        check(
            !TranslationRefusalDetector.looksLikeRefusal(
                original: "He whispered sorry, unable to stop the disaster.",
                output: "他低声说抱歉，却无法阻止这场突如其来的灾难。"
            ),
            "Refusal detector does not false-positive on story prose with 抱歉/无法"
        )
        check(
            !TranslationRefusalDetector.looksLikeRefusal(
                original: "Even though she cannot turn back, the girl walks on.",
                output: "即使不能回头，少女依然决定踏上寻找真相的旅程。"
            ),
            "Refusal detector does not false-positive on story prose with 不能"
        )

        // MARK: 3. TranslationChunker
        let shortText = "A short synopsis under two hundred characters."
        let shortChunks = TranslationChunker.split(shortText)
        check(shortChunks.count == 1 && shortChunks[0].index == 0 && shortChunks[0].trailingSeparator == "", "Chunker keeps short text in a single chunk")

        let multiParagraph = [
            "Paragraph one introduces a quiet seaside town where strange clockwork towers begin chiming at midnight every winter.",
            "Paragraph two follows two siblings investigating the old observatory perched above the harbor cliffs, uncovering notebooks left behind decades ago.",
            "Paragraph three describes how their discovery draws the attention of a secretive guild determined to rewrite the town's forgotten history before the festival ends."
        ].joined(separator: "\n\n") + "\nSingle-newline footnote line appended at the end."
        let paraChunks = TranslationChunker.split(multiParagraph)
        check(paraChunks.count >= 2, "Chunker splits multi-paragraph text into multiple chunks")
        check(paraChunks[0].text.count <= 200, "Chunker keeps Chunk 0 <= 200 chars for fast P0 reveal")
        check(paraChunks.enumerated().allSatisfy { $0.offset == $0.element.index }, "Chunker assigns sequential chunk indices")
        check(
            TranslationChunker.reassemble(chunks: paraChunks, translatedByIndex: [:]) == multiParagraph,
            "Chunker reassembly preserves exact single and double newlines"
        )

        var translatedMap: [Int: String] = [:]
        for chunk in paraChunks {
            translatedMap[chunk.index] = "译文段\(chunk.index)"
        }
        let reassembledTranslated = TranslationChunker.reassemble(chunks: paraChunks, translatedByIndex: translatedMap)
        let expectedTranslated = paraChunks.map { "译文段\($0.index)" + $0.trailingSeparator }.joined()
        check(reassembledTranslated == expectedTranslated, "Chunker reassembles translated chunks with original trailing separators")

        let longSingleParagraph = (1...8).map { i in
            "Sentence number \(i) continues the adventure across sunlit valleys and ancient ruins with vivid detail."
        }.joined(separator: " ")
        let sentenceChunks = TranslationChunker.split(longSingleParagraph)
        check(sentenceChunks.count >= 3, "Chunker splits long single paragraph along sentence boundaries")
        check(sentenceChunks[0].text.count <= 200, "Long single-paragraph Chunk 0 stays <= 200 chars")
        check(
            TranslationChunker.reassemble(chunks: sentenceChunks, translatedByIndex: [:]) == longSingleParagraph,
            "Long single-paragraph reassembly matches original text verbatim"
        )

        // MARK: 4. TranslationCacheStore
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("tq_tr_checks_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dbPath = tempDir.appendingPathComponent("cache.sqlite3").path

        let cache1 = TranslationCacheStore(databasePath: dbPath)
        let keyA = TranslationCacheStore.cacheKey(text: "Attack on Titan", scope: "title")
        let keyNeg = TranslationCacheStore.cacheKey(text: "Refused Sample", scope: "overview")

        check(cache1.lookupMemorySync(key: keyA) == .miss, "Fresh cache reports sync L1 miss")
        check(await cache1.entryCount() == 0, "Fresh cache starts with 0 SQLite entries")

        await cache1.storePositive(key: keyA, translatedText: "进击的巨人")
        check(cache1.lookupMemorySync(key: keyA) == .positive("进击的巨人"), "Positive store warms 0ms synchronous L1 hit")
        check(await cache1.entryCount() == 1, "Positive store persists to SQLite (entryCount == 1)")

        await cache1.storeTransientNegative(key: keyNeg, reason: "refused", ttl: 60)
        check(cache1.lookupMemorySync(key: keyNeg) == .negative(reason: "refused"), "Transient negative caches in L1 memory")
        check(await cache1.entryCount() == 1, "Transient negative does not increase SQLite entryCount")

        // Open a brand-new cache store against the same SQLite path to prove L2 persistence.
        let cache2 = TranslationCacheStore(databasePath: dbPath)
        check(cache2.lookupMemorySync(key: keyA) == .miss, "Fresh instance starts with cold L1 memory")
        check(await cache2.lookup(key: keyA) == .positive("进击的巨人"), "Fresh instance loads positive entry from L2 SQLite")
        check(cache2.lookupMemorySync(key: keyA) == .positive("进击的巨人"), "L2 SQLite hit promotes entry into L1 memory")
        check(await cache2.lookup(key: keyNeg) == .miss, "Transient negative entry does NOT persist to SQLite")

        await cache2.clearAll()
        check(cache2.lookupMemorySync(key: keyA) == .miss, "clearAll evicts L1 memory")
        check(await cache2.lookup(key: keyA) == .miss, "clearAll evicts L2 SQLite")
        check(await cache2.entryCount() == 0, "clearAll resets entryCount to 0")

        // MARK: 5. TranslationScheduler
        let schedDBPath = tempDir.appendingPathComponent("scheduler.sqlite3").path
        let schedCache = TranslationCacheStore(databasePath: schedDBPath)
        let localHits = AtomicCounter()
        let circuitBreaks = LockedList<String>()

        let mockBackend = MockTranslationBackend { items, _, _, _, onPartialItem in
            var map: [Int: String] = [:]
            for item in items {
                let translated = "译:\(item.text)"
                map[item.id] = translated
                onPartialItem?(item.id, translated)
            }
            return TranslationBatchResponse(translationsByID: map, refusedIDs: [], usage: .zero)
        }

        let scheduler = TranslationScheduler(
            backend: mockBackend,
            cache: schedCache,
            onUsageRecorded: { _ in },
            onLocalCacheHit: { localHits.increment() },
            onCircuitBroken: { msg in circuitBreaks.append(msg) }
        )

        let config = TranslationConfigSnapshot(
            isEnabled: true,
            baseURL: "https://mock.local",
            model: "mock-fast",
            maxConcurrency: 4,
            apiKey: "sk-test-key"
        )

        func runEnqueue(
            text: String,
            scope: String = "title",
            priority: TranslationPriority = .critical,
            context: TranslationContext = .none,
            cfg: TranslationConfigSnapshot = config,
            subscriberID: UUID = UUID()
        ) async -> (result: TranslationResult, deliveries: Int) {
            let box = ContinuationOnce<TranslationResult>()
            let result = await withCheckedContinuation { (cont: CheckedContinuation<TranslationResult, Never>) in
                box.attach(cont)
                Task {
                    await scheduler.enqueue(
                        text: text,
                        scope: scope,
                        priority: priority,
                        context: context,
                        config: cfg,
                        subscriberID: subscriberID
                    ) { res in
                        box.resolve(res)
                    }
                }
            }
            return (result, box.deliveries)
        }

        // 5a. P0 immediate dispatch + SSE onPartialItem delivery without race loss
        let p0Run = await runEnqueue(text: "Steins;Gate", priority: .critical)
        check(
            p0Run.result == .translated(text: "译:Steins;Gate", fromCache: false) && p0Run.deliveries == 1,
            "Scheduler P0 dispatches immediately and delivers SSE onPartialItem once without race loss"
        )
        check(mockBackend.callCount == 1, "P0 translation performs exactly 1 backend call")

        // 5b. Second request hits local cache with 0 backend calls
        let secondRun = await runEnqueue(text: "Steins;Gate", priority: .critical)
        check(
            secondRun.result == .translated(text: "译:Steins;Gate", fromCache: true),
            "Second identical request returns cached translation"
        )
        check(mockBackend.callCount == 1 && localHits.value == 1, "Cached second request makes 0 backend calls and records local cache hit")

        // 5c. Duplicate request coalescing (2 subscribers -> 1 backend call)
        mockBackend.resetMetrics()
        mockBackend.setHandler { items, _, _, _, _ in
            try await Task.sleep(nanoseconds: 70_000_000)
            var map: [Int: String] = [:]
            for item in items {
                map[item.id] = "钢之炼金术师"
            }
            return TranslationBatchResponse(translationsByID: map, refusedIDs: [], usage: .zero)
        }

        let coalesceA = ContinuationOnce<TranslationResult>()
        let coalesceB = ContinuationOnce<TranslationResult>()
        async let resA: TranslationResult = withCheckedContinuation { cont in
            coalesceA.attach(cont)
            Task {
                await scheduler.enqueue(
                    text: "Fullmetal Alchemist",
                    scope: "title",
                    priority: .critical,
                    context: .none,
                    config: config,
                    subscriberID: UUID()
                ) { coalesceA.resolve($0) }
            }
        }
        async let resB: TranslationResult = withCheckedContinuation { cont in
            coalesceB.attach(cont)
            Task {
                // Slight stagger so subscriber A is already in-flight when B arrives.
                try? await Task.sleep(nanoseconds: 15_000_000)
                await scheduler.enqueue(
                    text: "Fullmetal Alchemist",
                    scope: "title",
                    priority: .critical,
                    context: .none,
                    config: config,
                    subscriberID: UUID()
                ) { coalesceB.resolve($0) }
            }
        }
        let (outA, outB) = await (resA, resB)
        check(
            outA == .translated(text: "钢之炼金术师", fromCache: false)
                && outB == .translated(text: "钢之炼金术师", fromCache: false),
            "Coalesced subscribers both receive translated result"
        )
        check(mockBackend.callCount == 1, "Duplicate concurrent subscribers coalesce into 1 backend call")

        // 5d. Off-screen subscriber cancellation cancels pending work
        mockBackend.resetMetrics()
        let offscreenSub = UUID()
        await scheduler.enqueue(
            text: "Offscreen Unseen Title",
            scope: "title",
            priority: .normal,
            context: .none,
            config: config,
            subscriberID: offscreenSub
        ) { _ in }
        await scheduler.cancel(subscriberID: offscreenSub)
        try await Task.sleep(nanoseconds: 100_000_000)
        check(mockBackend.callCount == 0, "Cancelling off-screen subscriber before flush prevents backend call")

        // 5e. 401 circuit breaker trips, blocks subsequent calls, and resets after resetCircuitBreaker()
        mockBackend.resetMetrics()
        mockBackend.setHandler { _, _, _, _, _ in
            throw TranslationClientError.unauthorized(statusCode: 401, message: "Invalid API key")
        }
        let breakerTrip = await runEnqueue(text: "Trip Circuit Breaker", priority: .critical)
        check(breakerTrip.result == .fallbackOriginal, "401 unauthorized falls back to original")
        check(mockBackend.callCount == 1 && circuitBreaks.snapshot == ["Invalid API key"], "401 trips circuit breaker and notifies callback")

        let blockedCall = await runEnqueue(text: "Blocked While Open", priority: .critical)
        check(blockedCall.result == .fallbackOriginal && mockBackend.callCount == 1, "Open circuit breaker blocks subsequent calls with 0 backend requests")

        await scheduler.resetCircuitBreaker()
        mockBackend.setHandler { items, _, _, _, _ in
            var map: [Int: String] = [:]
            for item in items { map[item.id] = "已恢复" }
            return TranslationBatchResponse(translationsByID: map, refusedIDs: [], usage: .zero)
        }
        let recovered = await runEnqueue(text: "Recovered After Reset", priority: .critical)
        check(
            recovered.result == .translated(text: "已恢复", fromCache: false) && mockBackend.callCount == 2,
            "resetCircuitBreaker re-enables backend translation requests"
        )

        // 5f. 429 AIMD throttle reduces concurrency without crashing
        mockBackend.resetMetrics()
        let throttleAttempt = AtomicCounter()
        mockBackend.setHandler { items, _, _, _, _ in
            if throttleAttempt.increment() == 1 {
                throw TranslationClientError.rateLimited(retryAfter: 0.05)
            }
            try await Task.sleep(nanoseconds: 60_000_000)
            var map: [Int: String] = [:]
            for item in items { map[item.id] = "限流后:\(item.text)" }
            return TranslationBatchResponse(translationsByID: map, refusedIDs: [], usage: .zero)
        }

        let throttled = await runEnqueue(text: "Rate Limited Title", priority: .critical)
        check(
            throttled.result == .translated(text: "限流后:Rate Limited Title", fromCache: false),
            "429 rate-limited request retries and completes without crashing"
        )

        // After 429 AIMD throttle, effectiveConcurrencyLimit drops from 4 -> 2.
        // Dispatch 4 concurrent P0 items and confirm observed concurrency never exceeds 2.
        mockBackend.resetMetrics()
        let burstTitles = ["Burst Alpha", "Burst Beta", "Burst Gamma", "Burst Delta"]
        let burstResults = await withTaskGroup(of: TranslationResult.self) { group in
            for title in burstTitles {
                group.addTask {
                    await runEnqueue(text: title, priority: .critical).result
                }
            }
            var collected: [TranslationResult] = []
            for await r in group {
                collected.append(r)
            }
            return collected
        }
        check(
            burstResults.allSatisfy { if case .translated(_, false) = $0 { return true }; return false },
            "All throttled burst items complete after AIMD backoff"
        )
        check(
            mockBackend.maxObservedInFlight <= 2 && mockBackend.callCount == 4,
            "AIMD throttle caps concurrency at <= 2 after 429 (observed max in-flight: \(mockBackend.maxObservedInFlight))"
        )

        // MARK: 6. TrackingStore.browseCache cap <= 32
        let storeDir = tempDir.appendingPathComponent("tracking_store", isDirectory: true)
        let store = TrackingStore(directory: storeDir)
        for i in 1...40 {
            let key = "page-\(i)"
            store.browseCache[key] = (works: [], terms: [], notices: [], more: false, page: i)
        }
        check(store.browseCache.count == 32, "TrackingStore.browseCache stays capped at 32 entries")
        check(store.browseCache["page-40"] != nil, "TrackingStore.browseCache keeps most recently written entry")
        check(store.browseCache["page-1"] == nil, "TrackingStore.browseCache evicts oldest entry when full")

        print("All \(passed) translation engine checks passed.")
    }
}
