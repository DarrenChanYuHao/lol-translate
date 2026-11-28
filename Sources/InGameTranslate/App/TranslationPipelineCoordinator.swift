import AppKit
import CoreGraphics
import Foundation
import InGameTranslateCore
import Observation

@MainActor
@Observable
public final class TranslationPipelineCoordinator {
    public let settings: AppSettings
    public let translationService: AppleTranslationService

    public private(set) var isCapturing: Bool = false
    public private(set) var isWaitingForGame: Bool = false
    public private(set) var isOverlayVisible: Bool = true
    public private(set) var messages: [ChatMessage] = []
    public private(set) var statusMessage: String = "Ready"
    public private(set) var lastError: String?
    public private(set) var lastRawOCRLines: [String] = []
    public private(set) var framesProcessed: Int = 0
    public private(set) var framesSkipped: Int = 0
    public private(set) var hasScreenRecordingPermission: Bool = ScreenCaptureManager.hasScreenRecordingPermission()
    public private(set) var appleIntelligenceStatus: AppleIntelligenceStatus = .unavailable("Checking…")
    public private(set) var argosStatus: ArgosStatus = .checking
    public private(set) var ollamaStatus: OllamaHealthStatus = .unknown
    public private(set) var activeCaptureDisplayID: CGDirectDisplayID?
    public private(set) var activeCaptureDisplayName: String?
    public private(set) var activeCaptureResolution: String?

    /// Invoked whenever capture/overlay state changes (including background auto-attach when a League match starts).
    public var onOverlayStateChanged: (() -> Void)?

    private let captureManager = ScreenCaptureManager()
    private let preprocessor = ImagePreprocessor()
    private let ocrService = ChatOCRService()
    private let foundationModels = FoundationModelsTranslator()
    private let argos = ArgosTranslator()
    private let ollama = OllamaTranslator()
    private let parser = ChatLineParser()
    private let detector = SEALanguageDetector()
    private let slangGlossary = SEASlangGlossary()
    private let cache = TranslationCache(capacity: 500)
    private var frameDiffer = FrameDiffer(sampleWidth: 32, sampleHeight: 16, changeThreshold: 1.8)
    private var stabilizer = LineStabilizer(similarityThreshold: 0.85)
    private var deduplicator = LineDeduplicator(maxHistory: 300, similarityThreshold: 0.78, expirationInterval: 3600)
    private var lastFrameNormalizedLines: [String] = []
    private var isProcessingFrame: Bool = false
    private var leagueWatchTask: Task<Void, Never>?
    private var lastAttachedGameSize: CGSize = .zero

    public init(
        settings: AppSettings = AppSettings(),
        translationService: AppleTranslationService = AppleTranslationService()
    ) {
        self.settings = settings
        self.translationService = translationService
    }

    public func bootstrap() async {
        hasScreenRecordingPermission = ScreenCaptureManager.hasScreenRecordingPermission()
        appleIntelligenceStatus = foundationModels.status()
        await translationService.refreshPackStatuses()
        await refreshArgosStatus()
        if settings.ollamaEnabled {
            await checkOllamaHealth()
        }
    }

    public func refreshAppleIntelligenceStatus() {
        appleIntelligenceStatus = foundationModels.status()
    }

    public func refreshArgosStatus() async {
        argosStatus = .checking
        argosStatus = await argos.checkStatus()
    }

    public func shutdownWorkers() async {
        await stopCapture()
        await argos.shutdown()
    }

    public func appleIntelligenceSupports(_ language: SEALanguage) -> Bool {
        foundationModels.supports(language)
    }

    public func checkOllamaHealth() async {
        ollamaStatus = .checking
        ollamaStatus = await ollama.checkHealth(baseURL: settings.ollamaBaseURL)
    }

    public func refreshPermissionStatus() {
        hasScreenRecordingPermission = ScreenCaptureManager.hasScreenRecordingPermission()
    }

    public func requestPermission() {
        ScreenCaptureManager.requestScreenRecordingPermission()
        refreshPermissionStatus()
    }

    public func toggleCapture() async {
        if isCapturing {
            await stopCapture()
        } else {
            await startCapture()
        }
    }

    public func startCapture() async {
        await stopCapture()
        lastError = nil
        refreshPermissionStatus()

        guard ScreenCaptureManager.hasScreenRecordingPermission() else {
            ScreenCaptureManager.requestScreenRecordingPermission()
            refreshPermissionStatus()
            lastError = CaptureError.permissionDenied.localizedDescription
            statusMessage = "Screen Recording permission required"
            onOverlayStateChanged?()
            return
        }

        frameDiffer.reset()
        stabilizer.reset()
        lastFrameNormalizedLines.removeAll()

        if settings.captureMode == .screenRegion {
            do {
                try await attachCaptureStream(mode: .screenRegion)
                isCapturing = true
                isWaitingForGame = false
                isOverlayVisible = true
                statusMessage = "Listening to screen region…"
                onOverlayStateChanged?()
            } catch {
                isCapturing = false
                isWaitingForGame = false
                lastError = error.localizedDescription
                statusMessage = "Could not start capture"
                onOverlayStateChanged?()
            }
            return
        }

        // League of Legends Window mode: stay armed and automatically detect/attach when a match launches!
        isCapturing = true
        isOverlayVisible = true

        if await tryAttachLeagueGame() {
            statusMessage = "Listening to League match…"
        } else {
            isWaitingForGame = true
            statusMessage = "Waiting for League match to start…"
        }
        onOverlayStateChanged?()
        startLeagueWatchLoop()
    }

    public func stopCapture() async {
        leagueWatchTask?.cancel()
        leagueWatchTask = nil
        await captureManager.stop()
        isCapturing = false
        isWaitingForGame = false
        lastAttachedGameSize = .zero
        activeCaptureDisplayID = nil
        activeCaptureDisplayName = nil
        activeCaptureResolution = nil
        statusMessage = "Paused"
        onOverlayStateChanged?()
    }

    /// Resolves which `NSScreen` should host the calibration overlay:
    /// prefers the monitor League is currently running on, then the user's preferred Capture Display, then Primary.
    public func resolveCalibrationScreen() async -> NSScreen? {
        if settings.captureMode == .leagueWindow,
           let leagueDisplayID = await captureManager.locateLeagueGameDisplayID(),
           let leagueScreen = DisplayManager.screen(for: leagueDisplayID) {
            return leagueScreen
        }
        if settings.preferredCaptureDisplayID != 0,
           let preferred = DisplayManager.screen(for: settings.preferredCaptureDisplayID) {
            return preferred
        }
        return DisplayManager.primaryScreen() ?? NSScreen.main
    }

    private func attachCaptureStream(mode: CaptureTargetMode) async throws {
        let storeSnapshot = settings.roiStore
        let preferredID: CGDirectDisplayID? = settings.preferredCaptureDisplayID == 0
            ? nil
            : settings.preferredCaptureDisplayID

        let info = try await captureManager.start(
            mode: mode,
            preferredDisplayID: preferredID,
            roiResolver: { size in
                storeSnapshot.roi(for: size)
            },
            fps: settings.captureFPS,
            onFrame: { [weak self] cgImage in
                Task { @MainActor [weak self] in
                    await self?.handleCapturedFrame(cgImage)
                }
            },
            onError: { [weak self] error in
                Task { @MainActor [weak self] in
                    await self?.handleStreamStopped(error: error)
                }
            }
        )

        lastAttachedGameSize = info.contentSize
        activeCaptureDisplayID = info.displayID
        activeCaptureDisplayName = info.displayName
        activeCaptureResolution = ResolutionROIStore.resolutionKey(for: info.contentSize)
    }

    private func tryAttachLeagueGame() async -> Bool {
        do {
            try await attachCaptureStream(mode: .leagueWindow)
            isWaitingForGame = false
            lastError = nil
            frameDiffer.reset()
            stabilizer.reset()
            lastFrameNormalizedLines.removeAll()
            let inspection = await captureManager.inspectAttachedLeagueWindow()
            lastAttachedGameSize = inspection.frameSize ?? .zero
            return true
        } catch CaptureError.leagueWindowNotFound {
            return false
        } catch CaptureError.permissionDenied {
            lastError = CaptureError.permissionDenied.localizedDescription
            isCapturing = false
            isWaitingForGame = false
            statusMessage = "Screen Recording permission required"
            leagueWatchTask?.cancel()
            leagueWatchTask = nil
            onOverlayStateChanged?()
            return false
        } catch {
            // Game window may still be initializing during loading screen; keep retrying in watch loop.
            return false
        }
    }

    private func handleStreamStopped(error: Error) async {
        guard isCapturing else { return }

        if settings.captureMode == .leagueWindow {
            // Match ended or window closed — transition back to waiting for the next match automatically.
            await captureManager.stop()
            isWaitingForGame = true
            lastAttachedGameSize = .zero
            frameDiffer.reset()
            stabilizer.reset()
            deduplicator.reset()
            lastFrameNormalizedLines.removeAll()
            statusMessage = "Match ended — waiting for next League match…"
            onOverlayStateChanged?()
        } else {
            isCapturing = false
            isWaitingForGame = false
            lastError = error.localizedDescription
            statusMessage = "Capture stopped"
            onOverlayStateChanged?()
        }
    }

    private func startLeagueWatchLoop() {
        leagueWatchTask?.cancel()
        leagueWatchTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.isCapturing, self.settings.captureMode == .leagueWindow {
                if self.isWaitingForGame {
                    if await self.tryAttachLeagueGame() {
                        self.statusMessage = "Listening to League match…"
                        self.onOverlayStateChanged?()
                    }
                    try? await Task.sleep(for: .seconds(1.5))
                } else {
                    let inspection = await self.captureManager.inspectAttachedLeagueWindow()
                    if !inspection.alive {
                        await self.captureManager.stop()
                        self.isWaitingForGame = true
                        self.lastAttachedGameSize = .zero
                        self.activeCaptureDisplayID = nil
                        self.activeCaptureDisplayName = nil
                        self.activeCaptureResolution = nil
                        self.frameDiffer.reset()
                        self.stabilizer.reset()
                        self.deduplicator.reset()
                        self.lastFrameNormalizedLines.removeAll()
                        self.statusMessage = "Match ended — waiting for next League match…"
                        self.onOverlayStateChanged?()
                    } else if let newSize = inspection.frameSize,
                              newSize.width > 0, newSize.height > 0,
                              (abs(newSize.width - self.lastAttachedGameSize.width) > 2
                               || abs(newSize.height - self.lastAttachedGameSize.height) > 2) {
                        self.lastAttachedGameSize = newSize
                        self.activeCaptureResolution = ResolutionROIStore.resolutionKey(for: newSize)
                        let resolvedROI = self.settings.roiStore.roi(for: newSize)
                        await self.captureManager.updateROI(
                            resolvedROI,
                            fps: self.settings.captureFPS,
                            contentSizeOverride: newSize
                        )
                    }
                    try? await Task.sleep(for: .seconds(2.5))
                }
            }
        }
    }

    public func applyUpdatedROI(_ roi: NormalizedRect, for size: CGSize) async {
        settings.roiStore.setROI(roi, for: size)
        frameDiffer.reset()
        if isCapturing && !isWaitingForGame {
            let activeSize = lastAttachedGameSize.width > 0 ? lastAttachedGameSize : size
            let resolved = settings.roiStore.roi(for: activeSize)
            await captureManager.updateROI(resolved, fps: settings.captureFPS)
        }
    }

    public func applyUpdatedFPS() async {
        if isCapturing && !isWaitingForGame {
            let resolved = lastAttachedGameSize.width > 0
                ? settings.roiStore.roi(for: lastAttachedGameSize)
                : settings.captureROI
            await captureManager.updateROI(resolved, fps: settings.captureFPS)
        }
    }

    public func clearMessages() {
        messages.removeAll()
        deduplicator.reset()
        stabilizer.reset()
        lastRawOCRLines.removeAll()
        lastFrameNormalizedLines.removeAll()
    }

    public func setOverlayVisible(_ visible: Bool) {
        isOverlayVisible = visible
    }

    public func toggleOverlayVisibility() {
        isOverlayVisible.toggle()
    }

    public func toggleOverlayClickThrough() {
        settings.isOverlayClickThrough.toggle()
    }

    /// Feeds a synthetic or pasted chat line through the exact same parser, detector, cache, and Apple Translation pipeline.
    public func ingestManualLine(_ rawLine: String, bypassDeduplication: Bool = true) async {
        if bypassDeduplication {
            guard let parsed = parser.parse(rawLine) else { return }
            await processParsedLine(parsed)
        } else {
            await processRecognizedLines([rawLine])
        }
    }

    private func handleCapturedFrame(_ image: CGImage) async {
        guard isCapturing, !isProcessingFrame else { return }

        let changed = frameDiffer.hasChanged(image)
        if !changed && !stabilizer.hasPendingConfirmation {
            framesSkipped += 1
            return
        }

        isProcessingFrame = true
        defer { isProcessingFrame = false }
        framesProcessed += 1

        let enhance = settings.enhanceContrastForOCR
        let sourceLang = settings.sourceLanguage

        do {
            let processedImage = preprocessor.prepareForOCR(image, enhanceContrast: enhance)
            let lines = try await ocrService.recognizeLines(in: processedImage, sourceLanguage: sourceLang)
            lastRawOCRLines = lines

            let normalizedSnapshot = lines.map { LineDeduplicator.normalize($0) }.filter { !$0.isEmpty }
            if !stabilizer.hasPendingConfirmation && normalizedSnapshot == lastFrameNormalizedLines {
                return
            }
            lastFrameNormalizedLines = normalizedSnapshot

            await processRecognizedLines(lines)
        } catch {
            lastError = "OCR error: \(error.localizedDescription)"
        }
    }

    private func processRecognizedLines(_ rawLines: [String]) async {
        let parsedLines = rawLines.compactMap { parser.parse($0) }
        let confirmedLines = stabilizer.confirmStableLines(from: parsedLines)

        for parsed in confirmedLines {
            if settings.filterSystemMessages && parsed.isSystemMessage {
                continue
            }
            guard deduplicator.acceptIfNew(parsed) else { continue }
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
            if settings.skipEnglishMessages {
                return
            }
            appendMessage(
                ChatMessage(
                    gameTimestamp: parsed.gameTimestamp,
                    channel: parsed.channel,
                    sender: parsed.sender,
                    champion: parsed.champion,
                    originalText: parsed.body,
                    translatedText: parsed.body,
                    detectedLanguage: nil,
                    status: .skippedEnglish
                )
            )
            return

        case .unknown:
            // If we couldn't identify a SEA language in auto mode, skip noise instead of polluting the overlay.
            if settings.sourceLanguage == .auto {
                return
            }
            return

        case .sea(let language):
            let message = ChatMessage(
                gameTimestamp: parsed.gameTimestamp,
                channel: parsed.channel,
                sender: parsed.sender,
                champion: parsed.champion,
                originalText: parsed.body,
                translatedText: nil,
                detectedLanguage: language,
                status: .translating
            )
            appendMessage(message)
            await translateMessage(id: message.id, body: parsed.body, language: language)
        }
    }

    private func translateMessage(id: UUID, body: String, language: SEALanguage) async {
        if let cached = await cache.get(source: language, text: body) {
            applyTranslationResult(id: id, originalBody: body, translated: cached)
            return
        }

        do {
            let translated = try await performLocalTranslation(body, from: language)
            await cache.set(source: language, text: body, translation: translated)
            applyTranslationResult(id: id, originalBody: body, translated: translated)
        } catch let error as LocalTranslationError {
            switch error {
            case .packNotInstalled(let missingLang):
                updateMessage(id: id) { msg in
                    msg.status = .packNotInstalled(missingLang)
                }
            case .unsupportedLanguage(let unsupportedLang):
                updateMessage(id: id) { msg in
                    msg.status = .unsupported(unsupportedLang)
                }
            case .sessionUnavailable(let reason), .translationFailed(let reason):
                updateMessage(id: id) { msg in
                    msg.status = .failed(reason)
                }
            }
        } catch {
            updateMessage(id: id) { msg in
                msg.status = .failed(error.localizedDescription)
            }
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

    private func performLocalTranslation(_ text: String, from language: SEALanguage) async throws -> String {
        // 1. Optional Ollama-for-all mode (best overall SEA + LoL slang coverage when user runs Ollama locally)
        if settings.ollamaEnabled && settings.useOllamaForAllLanguages {
            return try await ollama.translate(
                text,
                from: language,
                baseURL: settings.ollamaBaseURL,
                model: settings.ollamaModel
            )
        }

        // 2. Tagalog: check LoL slang glossary first (fixes OPUS/Argos mistranslating Tagalog profanity/slang),
        //    then offline Argos Translate (CPU NMT), then optional Ollama fallback
        if language == .tagalog {
            if let slangHit = slangGlossary.lookup(text, language: .tagalog) {
                return slangHit
            }
            if argosStatus.supports(.tagalog) {
                return try await argos.translate(text, from: .tagalog)
            }
            if settings.ollamaEnabled {
                return try await ollama.translate(
                    text,
                    from: language,
                    baseURL: settings.ollamaBaseURL,
                    model: settings.ollamaModel
                )
            }
            throw LocalTranslationError.unsupportedLanguage(.tagalog)
        }

        // 3. Malay: prefer offline Argos Translate (dedicated ms->en model), then Ollama, then Apple Indonesian pack
        if language == .malay {
            if argosStatus.supports(.malay) {
                return try await argos.translate(text, from: .malay)
            }
            if settings.ollamaEnabled {
                return try await ollama.translate(
                    text,
                    from: language,
                    baseURL: settings.ollamaBaseURL,
                    model: settings.ollamaModel
                )
            }
            if settings.fallbackMalayToIndonesian {
                return try await translationService.translate(
                    text,
                    from: .indonesian,
                    preferLowLatency: settings.preferLowLatency
                )
            }
            throw LocalTranslationError.unsupportedLanguage(.malay)
        }

        // 4. Primary (when enabled & supported): Apple Intelligence (`FoundationModels`) with @Generable structured output
        //    Handles LoL slang & code-switching (ZH, VI, KR), seamlessly falling back to Apple Translation pack on any error/guardrail.
        if settings.useAppleIntelligenceForSlang && foundationModels.supports(language) {
            if let aiTranslated = try? await foundationModels.translate(text, from: language) {
                let cleaned = aiTranslated.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty && !Self.containsUntranslatedNonEnglishScript(cleaned) {
                    return cleaned
                }
            }
        }

        // 5. Fallback / Default (TH, ID, and fallback for ZH, VI, KR): Apple on-device Translation pack
        return try await translationService.translate(
            text,
            from: language,
            preferLowLatency: settings.preferLowLatency
        )
    }

    private func applyTranslationResult(id: UUID, originalBody: String, translated: String) {
        let trimmedTranslated = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTranslated.isEmpty else {
            removeMessage(id: id)
            return
        }

        // Guard 0: Drop system/ping messages that slipped past pre-filter due to an OCR glitch (e.g. "Xin Zhao is on his way.")
        if settings.filterSystemMessages && parser.isSystemText(trimmedTranslated) {
            removeMessage(id: id)
            return
        }

        // Guard 1: Drop garbled untranslated outputs that still contain CJK/Thai or Vietnamese diacritics (e.g. "Leeiâiề")
        if Self.containsUntranslatedNonEnglishScript(trimmedTranslated) {
            removeMessage(id: id)
            return
        }

        let normSource = LineDeduplicator.normalize(originalBody)
        let normTranslated = LineDeduplicator.normalize(trimmedTranslated)

        // Guard 2: If a Latin-script message translated back into virtually identical text,
        // it was almost certainly already English/slang or OCR noise — drop it when skipEnglishMessages is enabled.
        if settings.skipEnglishMessages
            && Self.isPureLatinOrASCII(originalBody)
            && LineDeduplicator.similarity(normSource, normTranslated) >= 0.88 {
            removeMessage(id: id)
            return
        }

        // Guard 3: If an OCR-jittered re-read of an old line produced the exact same translation
        // already sitting in the overlay, drop the duplicate row.
        if hasDuplicateTranslation(normTranslated, excluding: id) {
            removeMessage(id: id)
            return
        }

        updateMessage(id: id) { msg in
            msg.translatedText = trimmedTranslated
            msg.status = .translated
        }
    }

    private func updateMessage(id: UUID, mutate: (inout ChatMessage) -> Void) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        mutate(&messages[index])
    }

    private func removeMessage(id: UUID) {
        messages.removeAll { $0.id == id }
    }

    private func hasDuplicateTranslation(_ normalizedTranslated: String, excluding id: UUID) -> Bool {
        guard !normalizedTranslated.isEmpty else { return false }
        return messages.contains { existing in
            guard existing.id != id,
                  let existingTranslated = existing.translatedText else {
                return false
            }
            let normExisting = LineDeduplicator.normalize(existingTranslated)
            if LineDeduplicator.similarity(normExisting, normalizedTranslated) >= 0.86 {
                return true
            }
            let shorter = normExisting.count <= normalizedTranslated.count ? normExisting : normalizedTranslated
            let longer = normExisting.count <= normalizedTranslated.count ? normalizedTranslated : normExisting
            return shorter.count >= 6 && longer.contains(shorter)
        }
    }

    private static func isPureLatinOrASCII(_ text: String) -> Bool {
        !text.unicodeScalars.contains { scalar in
            (0x0E00...0x0E7F).contains(scalar.value)
                || (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
                || (0xAC00...0xD7AF).contains(scalar.value)
                || (0x1100...0x11FF).contains(scalar.value)
                || (0x3130...0x318F).contains(scalar.value)
        }
    }

    private static let untranslatedVietnameseDiacritics: Set<UnicodeScalar> = Set(
        "ăâđêôơưĂÂĐÊÔƠƯấầẩẫậắằẳẵặếềểễệốồổỗộớờởỡợứừửữựảãạẻẽẹỉĩịỏõọủũụỷỹỵ".unicodeScalars
    )

    private static func containsUntranslatedNonEnglishScript(_ text: String) -> Bool {
        var vietnameseHits = 0
        for scalar in text.unicodeScalars {
            if (0x0E00...0x0E7F).contains(scalar.value)
                || (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
                || (0xAC00...0xD7AF).contains(scalar.value)
                || (0x1100...0x11FF).contains(scalar.value)
                || (0x3130...0x318F).contains(scalar.value) {
                return true
            }
            if untranslatedVietnameseDiacritics.contains(scalar) {
                vietnameseHits += 1
                if vietnameseHits >= 1 { return true }
            }
        }
        return false
    }
}
