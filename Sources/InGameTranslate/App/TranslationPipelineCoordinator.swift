import AppKit
import CoreGraphics
import Foundation
import InGameTranslateCore
import Observation

/// Coordinates capture, off-main-thread OCR, deduplication, language detection, local translation, and chat feed state.
@MainActor
@Observable
public final class TranslationPipelineCoordinator {
    public let settings: AppSettings
    public let captureSession: CaptureSessionController
    public let engine: TranslationEngine

    public private(set) var isOverlayVisible: Bool = true
    public private(set) var messages: [ChatMessage] = []
    public private(set) var lastRawOCRLines: [String] = []
    public private(set) var framesProcessed: Int = 0
    public private(set) var framesSkipped: Int = 0
    private var ocrError: String?

    private struct SeenTranslation {
        let sender: String?
        let normalizedText: String
    }

    private let frameProcessor = FrameOCRProcessor()
    private let parser = ChatLineParser()
    private let detector = SEALanguageDetector()
    private var deduplicator = LineDeduplicator(maxHistory: 300, similarityThreshold: 0.78, expirationInterval: 3600)
    private var seenTranslations: [SeenTranslation] = []

    public init(
        settings: AppSettings = AppSettings(),
        translationService: AppleTranslationService = AppleTranslationService()
    ) {
        self.settings = settings
        self.captureSession = CaptureSessionController(settings: settings)
        self.engine = TranslationEngine(translationService: translationService)
    }

    public var translationService: AppleTranslationService { engine.translationService }
    public var appleIntelligenceStatus: AppleIntelligenceStatus { engine.appleIntelligenceStatus }
    public var mlxStatus: MLXStatus { engine.mlxStatus }

    public var captureState: CaptureState { captureSession.state }
    public var isCapturing: Bool { captureSession.state.isCapturing }
    public var isWaitingForGame: Bool { captureSession.state.isWaitingForGame }
    public var statusMessage: String { captureSession.statusMessage }
    public var lastError: String? { ocrError ?? captureSession.lastError }
    public var hasScreenRecordingPermission: Bool { captureSession.hasScreenRecordingPermission }

    public var activeCaptureDisplayID: CGDirectDisplayID? { captureSession.state.attachedInfo?.displayID }
    public var activeCaptureDisplayName: String? { captureSession.state.attachedInfo?.displayName }
    public var activeCaptureResolution: String? {
        captureSession.state.attachedInfo.map { ResolutionROIStore.resolutionKey(for: $0.contentSize) }
    }

    public func bootstrap() async {
        captureSession.refreshPermissionStatus()
        await engine.bootstrap(mlxModel: settings.mlxModel)
    }

    public func refreshAppleIntelligenceStatus() {
        engine.refreshAppleIntelligenceStatus()
    }

    public func refreshMLXStatus() async {
        await engine.refreshMLXStatus(model: settings.mlxModel)
    }

    public func handleTranslationBackendSettingChanged(refreshMLX: Bool = false) async {
        await engine.clearCache()
        if refreshMLX {
            await engine.refreshMLXStatus(model: settings.mlxModel)
        }
    }

    public func route(for language: SEALanguage) -> TranslationRoute {
        engine.route(for: language, settings: settings)
    }

    public func shutdownWorkers() async {
        await stopCapture()
        await engine.shutdown()
    }

    public nonisolated func terminateWorkersImmediately() {
        engine.terminateImmediately()
    }

    public func refreshPermissionStatus() {
        captureSession.refreshPermissionStatus()
    }

    public func requestPermission() {
        captureSession.requestPermission()
    }

    public func toggleCapture() async {
        if isCapturing {
            await stopCapture()
        } else {
            await startCapture()
        }
    }

    public func startCapture() async {
        ocrError = nil
        await frameProcessor.resetAll()
        await captureSession.start(
            onFrame: { [weak self] cgImage in
                Task { @MainActor [weak self] in
                    await self?.handleCapturedFrame(cgImage)
                }
            },
            onMatchReset: { [weak self] in
                guard let self else { return }
                self.deduplicator.reset()
                self.seenTranslations.removeAll()
                Task { await self.frameProcessor.resetAll() }
            }
        )
        if captureSession.state.isCapturing {
            isOverlayVisible = true
        }
    }

    public func stopCapture() async {
        await captureSession.stop()
    }

    public func resolveCalibrationScreen() async -> NSScreen? {
        await captureSession.resolveCalibrationScreen()
    }

    public func applyUpdatedROI(_ roi: NormalizedRect, for size: CGSize) async {
        await frameProcessor.resetFrameDiffer()
        await captureSession.applyUpdatedROI(roi, for: size)
    }

    public func applyUpdatedFPS() async {
        await captureSession.applyUpdatedFPS()
    }

    public func clearMessages() {
        messages.removeAll()
        deduplicator.reset()
        seenTranslations.removeAll()
        lastRawOCRLines.removeAll()
        Task { await frameProcessor.resetStabilizer() }
    }

    #if DEBUG
    public func seedPreviewMessages(_ previewMessages: [ChatMessage]) {
        messages = previewMessages
    }
    #endif

    public func setOverlayVisible(_ visible: Bool) {
        isOverlayVisible = visible
    }

    public func toggleOverlayVisibility() {
        isOverlayVisible.toggle()
    }

    public func toggleOverlayClickThrough() {
        settings.isOverlayClickThrough.toggle()
    }

    /// Feeds a synthetic or pasted chat line through the same parser, detector, cache, and translation pipeline.
    public func ingestManualLine(_ rawLine: String, bypassDeduplication: Bool = true) async {
        if bypassDeduplication {
            guard let parsed = parser.parse(rawLine) else { return }
            await processParsedLine(parsed)
        } else {
            let confirmed = await frameProcessor.confirmManualLines([rawLine])
            await processConfirmedLines(confirmed)
        }
    }

    private func handleCapturedFrame(_ image: CGImage) async {
        guard isCapturing else { return }

        do {
            let result = try await frameProcessor.process(
                image: image,
                enhanceContrast: settings.enhanceContrastForOCR,
                sourceLanguage: settings.sourceLanguage
            )
            switch result {
            case .skipped:
                framesSkipped += 1
            case .processed(let rawLines, let confirmedLines):
                framesProcessed += 1
                lastRawOCRLines = rawLines
                ocrError = nil
                await processConfirmedLines(confirmedLines)
            }
        } catch {
            ocrError = "OCR error: \(error.localizedDescription)"
        }
    }

    private func processConfirmedLines(_ confirmedLines: [ConfirmedChatLine]) async {
        for item in confirmedLines {
            let parsed = item.line
            if settings.filterSystemMessages && parsed.isSystemMessage {
                continue
            }
            guard deduplicator.acceptIfNew(parsed, precededBy: item.precedingLine) else { continue }
            await processParsedLine(parsed)
        }
    }

    private func processParsedLine(_ parsed: ParsedChatLine) async {
        if settings.filterSystemMessages && parsed.isSystemMessage {
            return
        }

        if settings.skipEnglishMessages && parser.isUniversalGamingShorthand(parsed.body) {
            return
        }

        let detection = detector.detect(
            parsed.body,
            preferredSource: settings.sourceLanguage,
            skipEnglishEvenWhenLocked: settings.skipEnglishMessages
        )

        switch detection {
        case .english:
            guard !settings.skipEnglishMessages else { return }
            appendMessage(ChatMessage(from: parsed, translatedText: parsed.body, status: .skippedEnglish))

        case .unknown:
            return

        case .sea(let language):
            await translateAndAppend(parsed: parsed, language: language)
        }
    }

    private func translateAndAppend(parsed: ParsedChatLine, language: SEALanguage) async {
        let recentContext = recentTranslatedContext()
        do {
            guard let translated = try await engine.translate(
                parsed.body,
                from: language,
                settings: settings,
                parser: parser,
                recentContext: recentContext
            ) else {
                return
            }

            let speaker = parsed.champion ?? parsed.sender
            let normalizedTranslated = LineDeduplicator.normalize(translated)
            if hasSeenDuplicateTranslation(normalizedTranslated, sender: speaker) {
                return
            }

            let normalizedSender = speaker.map { LineDeduplicator.normalize($0) }.flatMap { $0.isEmpty ? nil : $0 }
            seenTranslations.append(SeenTranslation(sender: normalizedSender, normalizedText: normalizedTranslated))
            if seenTranslations.count > 200 {
                seenTranslations.removeFirst(seenTranslations.count - 200)
            }

            appendMessage(
                ChatMessage(
                    from: parsed,
                    translatedText: translated,
                    detectedLanguage: language,
                    status: .translated
                )
            )
        } catch let error as LocalTranslationError {
            switch error {
            case .packNotInstalled(let missingLang):
                appendMessage(ChatMessage(from: parsed, detectedLanguage: language, status: .packNotInstalled(missingLang)))
            case .unsupportedLanguage(let unsupportedLang):
                appendMessage(ChatMessage(from: parsed, detectedLanguage: language, status: .unsupported(unsupportedLang)))
            case .sessionUnavailable(let reason), .translationFailed(let reason):
                appendMessage(ChatMessage(from: parsed, detectedLanguage: language, status: .failed(reason)))
            }
        } catch {
            appendMessage(
                ChatMessage(
                    from: parsed,
                    detectedLanguage: language,
                    status: .failed(error.localizedDescription)
                )
            )
        }
    }

    private func appendMessage(_ message: ChatMessage) {
        messages.append(message)
        let limit = settings.presentationMode == .companionWindow
            ? max(80, settings.maxDisplayedMessages)
            : max(3, settings.maxDisplayedMessages)
        if messages.count > limit {
            messages.removeFirst(messages.count - limit)
        }
    }

    private func recentTranslatedContext(limit: Int = 2, maxAge: TimeInterval = 90) -> [String] {
        let cutoff = Date().addingTimeInterval(-maxAge)
        return messages
            .filter { msg in
                msg.createdAt >= cutoff
                    && (msg.status == .translated || msg.status == .skippedEnglish)
            }
            .compactMap { msg -> String? in
                guard let text = msg.translatedText?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !text.isEmpty else { return nil }
                return text
            }
            .suffix(limit)
            .map { $0 }
    }

    /// Deduplicates re-OCR'd chat history lines across the full match when opening the chat box,
    /// scoped per sender with strict full-string similarity (no substring containment).
    private func hasSeenDuplicateTranslation(_ normalizedTranslated: String, sender: String?) -> Bool {
        guard !normalizedTranslated.isEmpty else { return false }
        let normalizedSender = sender.map { LineDeduplicator.normalize($0) }.flatMap { $0.isEmpty ? nil : $0 }
        return seenTranslations.contains { existing in
            if let normalizedSender, let existingSender = existing.sender, normalizedSender != existingSender {
                return false
            }
            return existing.normalizedText == normalizedTranslated
                || LineDeduplicator.similarity(existing.normalizedText, normalizedTranslated) >= 0.88
        }
    }
}
