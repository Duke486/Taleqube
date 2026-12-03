import SwiftUI

/// Compact `文/A` toggle button for switching between translated and original text.
struct TQTranslationToggleButton: View {
    @Binding var showingOriginal: Bool
    var tint: Color? = nil

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                showingOriginal.toggle()
            }
        } label: {
            Image(systemName: "translate")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(showingOriginal ? (tint ?? Color.accentColor) : Color.secondary)
                .frame(width: 34, height: 34)
                .background((tint ?? Color.accentColor).opacity(showingOriginal ? 0.14 : 0.06), in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("切换原文与译文")
        .accessibilityValue(showingOriginal ? "原文" : "译文")
    }
}

/// Subtle Apple Intelligence-style luminous left-to-right sweep triggered ONLY when
/// a live (non-cached) translation arrives. Local cache hits render at 0ms with zero animation.
struct TQTranslationSweepModifier: ViewModifier {
    let revealToken: Int
    var accent: Color = .accentColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var sweepProgress: CGFloat = 1.6
    @State private var sheenOpacity: Double = 0

    func body(content: Content) -> some View {
        content
            .overlay {
                if !reduceMotion && sheenOpacity > 0.001 {
                    GeometryReader { proxy in
                        let w = max(proxy.size.width, 1)
                        let bandW = max(56, w * 0.42)
                        let isDark = colorScheme == .dark
                        LinearGradient(
                            colors: [
                                .clear,
                                accent.opacity(isDark ? 0.16 : 0.10),
                                (isDark ? Color.white : accent).opacity(isDark ? 0.24 : 0.14),
                                accent.opacity(isDark ? 0.16 : 0.10),
                                .clear,
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: bandW, height: proxy.size.height)
                        .offset(x: sweepProgress * (w + bandW) - bandW)
                        .opacity(sheenOpacity)
                    }
                    .allowsHitTesting(false)
                    .mask(content)
                }
            }
            .onChange(of: revealToken) { _, newValue in
                guard newValue > 0, !reduceMotion else { return }
                sweepProgress = -0.15
                sheenOpacity = 1
                withAnimation(.timingCurve(0.25, 0.9, 0.35, 1.0, duration: 0.54)) {
                    sweepProgress = 1.25
                }
                withAnimation(.easeOut(duration: 0.22).delay(0.34)) {
                    sheenOpacity = 0
                }
            }
    }
}

extension View {
    func tqTranslationSweep(token: Int, accent: Color = .accentColor) -> some View {
        modifier(TQTranslationSweepModifier(revealToken: token, accent: accent))
    }
}

/// Self-contained per-card / per-row title or short-text translator.
/// - 0ms synchronous L1 memory hit (no flicker, no Task allocation)
/// - Viewport dwell debounce + automatic cancellation when scrolled off screen
/// - O(1) local state updates (never triggers global `displayRevision` broadcasts)
struct TQTranslatedText: View {
    let sourceText: String
    var overrideText: String? = nil
    var scope: String = "title"
    var priority: TranslationPriority = .normal
    var context: TranslationContext = .none
    var debounceMs: Int = 180
    var suffix: String = ""
    var accent: Color = .accentColor

    @State private var translatedText: String?
    @State private var translatedSource: String = ""
    @State private var revealToken = 0
    @State private var cacheGeneration = 0

    private var cleanSource: String {
        MediaLanguage.plainText(sourceText)
    }

    private var effectiveText: String {
        if let overrideText, !overrideText.isEmpty {
            return overrideText + suffix
        }
        if translatedSource == cleanSource, let translatedText, !translatedText.isEmpty {
            return translatedText + suffix
        }
        if TranslationService.shared.canTranslate,
           TranslationLocalFilter.shouldTranslateToChinese(cleanSource),
           let syncHit = TranslationService.shared.cachedTranslationSync(for: cleanSource, scope: scope, context: context) {
            return syncHit + suffix
        }
        return cleanSource + suffix
    }

    private var taskKey: String {
        "\(cleanSource)|\(overrideText ?? "")|\(scope)|\(context.fingerprint)|\(TranslationService.shared.canTranslate)|\(cacheGeneration)"
    }

    var body: some View {
        Text(effectiveText)
            .tqTranslationSweep(token: revealToken, accent: accent)
            .onReceive(NotificationCenter.default.publisher(for: .talequbeTranslationCacheDidClear)) { _ in
                translatedText = nil
                translatedSource = ""
                cacheGeneration += 1
            }
            .task(id: taskKey) {
                guard overrideText == nil || overrideText?.isEmpty == true else { return }
                let source = cleanSource
                guard !source.isEmpty,
                      TranslationService.shared.canTranslate,
                      TranslationLocalFilter.shouldTranslateToChinese(source) else {
                    return
                }
                if TranslationService.shared.cachedTranslationSync(for: source, scope: scope, context: context) != nil {
                    return
                }
                let box = HandleBox()
                let resumed = ResumeOnce()
                await withTaskCancellationHandler {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        resumed.attach(continuation)
                        let handle = TranslationService.shared.translate(
                            text: source,
                            scope: scope,
                            priority: priority,
                            context: context,
                            debounceMs: debounceMs
                        ) { result in
                            if case .translated(let out, let fromCache) = result, !out.isEmpty {
                                if !fromCache {
                                    revealToken += 1
                                }
                                translatedSource = source
                                translatedText = out
                            }
                            resumed.resumeIfNeeded()
                        }
                        box.set(handle)
                        if Task.isCancelled {
                            handle.cancel()
                            resumed.resumeIfNeeded()
                        }
                    }
                } onCancel: {
                    box.cancel()
                    resumed.resumeIfNeeded()
                }
            }
    }
}

/// Progressive long-text translator (Main synopsis, Season overview, Episode overview).
/// Streams Chunk 0 at P0 (`critical`) immediately while remaining chunks translate concurrently at P1,
/// paired with a compact `文/A` toggle button and smooth sweep reveal.
struct TQTranslatedLongText: View {
    let sourceText: String
    var savedTranslation: String? = nil
    var scope: String = "overview"
    var context: TranslationContext = .none
    var lineLimit: Int? = 5
    var ink: Color = .secondary
    var accent: Color = .accentColor
    var headerTitle: String? = nil
    var onManualFallbackTranslate: (() -> Void)? = nil
    var manualBusy: Bool = false

    @State private var streamedText: String?
    @State private var streamedSource: String = ""
    @State private var showingOriginal = false
    @State private var isTranslating = false
    @State private var revealToken = 0
    @State private var cacheGeneration = 0

    private var cleanSource: String {
        MediaLanguage.plainText(sourceText)
    }

    private var activeTranslation: String? {
        if let savedTranslation, !savedTranslation.isEmpty {
            return MediaLanguage.plainText(savedTranslation)
        }
        if streamedSource == cleanSource, let streamedText, !streamedText.isEmpty {
            return streamedText
        }
        if TranslationService.shared.canTranslate,
           TranslationLocalFilter.shouldTranslateToChinese(cleanSource),
           let syncHit = TranslationService.shared.cachedTranslationSync(for: cleanSource, scope: scope, context: context) {
            return syncHit
        }
        return nil
    }

    private var displayedText: String {
        if showingOriginal { return cleanSource }
        return activeTranslation ?? cleanSource
    }

    private var taskKey: String {
        "\(cleanSource)|\(savedTranslation ?? "")|\(scope)|\(context.fingerprint)|\(TranslationService.shared.canTranslate)|\(cacheGeneration)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let headerTitle {
                TQSectionHeader(headerTitle) {
                    accessoryControl
                }
            } else if activeTranslation != nil || isTranslating {
                HStack(spacing: 6) {
                    if isTranslating && activeTranslation == nil {
                        ProgressView().controlSize(.mini)
                    }
                    Spacer(minLength: 0)
                    if activeTranslation != nil {
                        TQTranslationToggleButton(showingOriginal: $showingOriginal, tint: accent)
                    }
                }
            }

            Group {
                if let lineLimit {
                    ExpandableSynopsis(text: displayedText, lineLimit: lineLimit, ink: ink)
                } else {
                    Text(displayedText.isEmpty ? "暂无简介" : displayedText)
                        .font(.body)
                        .foregroundStyle(ink)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .tqTranslationSweep(token: revealToken, accent: accent)
        }
        .onChange(of: cleanSource) { _, _ in
            showingOriginal = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .talequbeTranslationCacheDidClear)) { _ in
            streamedText = nil
            streamedSource = ""
            showingOriginal = false
            cacheGeneration += 1
        }
        .task(id: taskKey) {
            guard savedTranslation == nil || savedTranslation?.isEmpty == true else { return }
            let source = cleanSource
            guard !source.isEmpty,
                  TranslationService.shared.canTranslate,
                  TranslationLocalFilter.shouldTranslateToChinese(source) else {
                isTranslating = false
                return
            }
            if TranslationService.shared.cachedTranslationSync(for: source, scope: scope, context: context) != nil {
                if isTranslating { isTranslating = false }
                return
            }

            isTranslating = true
            let box = HandleBox()
            let resumed = ResumeOnce()
            await withTaskCancellationHandler {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    resumed.attach(continuation)
                    let handle = TranslationService.shared.translateLongText(
                        text: source,
                        scope: scope,
                        context: context,
                        onUpdate: { assembled, fromCache, isFinal in
                            if !fromCache && (streamedSource != source || streamedText == nil) {
                                revealToken += 1
                            }
                            streamedSource = source
                            streamedText = assembled
                            if isFinal {
                                isTranslating = false
                            }
                        },
                        onComplete: {
                            isTranslating = false
                            resumed.resumeIfNeeded()
                        }
                    )
                    box.set(handle)
                    if Task.isCancelled {
                        handle.cancel()
                        isTranslating = false
                        resumed.resumeIfNeeded()
                    }
                }
            } onCancel: {
                box.cancel()
                resumed.resumeIfNeeded()
                Task { @MainActor in isTranslating = false }
            }
        }
    }

    @ViewBuilder private var accessoryControl: some View {
        if activeTranslation != nil {
            HStack(spacing: 4) {
                if isTranslating {
                    ProgressView().controlSize(.mini)
                }
                TQTranslationToggleButton(showingOriginal: $showingOriginal, tint: accent)
            }
        } else if isTranslating || manualBusy {
            ProgressView().controlSize(.small).frame(minWidth: 44, minHeight: 44)
        } else if !cleanSource.isEmpty, TranslationLocalFilter.shouldTranslateToChinese(cleanSource) {
            if let onManualFallbackTranslate {
                Button("翻译", action: onManualFallbackTranslate)
                    .font(.subheadline)
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
    }
}

private final class HandleBox: @unchecked Sendable {
    private let lock = NSLock()
    private var handle: TranslationHandle?
    private var cancelled = false

    func set(_ handle: TranslationHandle) {
        lock.lock()
        let alreadyCancelled = cancelled
        if !alreadyCancelled { self.handle = handle }
        lock.unlock()
        if alreadyCancelled { handle.cancel() }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let h = handle
        handle = nil
        lock.unlock()
        h?.cancel()
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private var continuation: CheckedContinuation<Void, Never>?

    func attach(_ continuation: CheckedContinuation<Void, Never>) {
        lock.lock()
        if done {
            lock.unlock()
            continuation.resume()
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func resumeIfNeeded() {
        lock.lock()
        guard !done else {
            lock.unlock()
            return
        }
        done = true
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume()
    }
}
