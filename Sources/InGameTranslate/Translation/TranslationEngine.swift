import Foundation
import InGameTranslateCore
import Observation

/// Coordinates all local translation backends, routing, terminology hints, validation, and caching.
@MainActor
@Observable
public final class TranslationEngine {
    public let translationService: AppleTranslationService
    public private(set) var appleIntelligenceStatus: AppleIntelligenceStatus = .unavailable("Checking…")
    public private(set) var mlxStatus: MLXStatus = .checking

    private let foundationModels = FoundationModelsTranslator()
    private let mlx = MLXTranslator()
    private let slangGlossary = SEASlangGlossary()
    private let terminologyGlossary = LoLTerminologyGlossary()
    private let cache = TranslationCache(capacity: 500)

    public init(translationService: AppleTranslationService = AppleTranslationService()) {
        self.translationService = translationService
    }

    public func bootstrap(mlxModel: MLXModelPreset) async {
        appleIntelligenceStatus = foundationModels.status()
        async let packs: Void = translationService.refreshPackStatuses()
        async let mlxCheck: Void = refreshMLXStatus(model: mlxModel)
        _ = await (packs, mlxCheck)
    }

    public func refreshAppleIntelligenceStatus() {
        appleIntelligenceStatus = foundationModels.status()
    }

    public func refreshMLXStatus(model: MLXModelPreset) async {
        mlxStatus = .checking
        mlxStatus = await mlx.checkStatus(modelID: model.rawValue)
    }

    public func clearCache() async {
        await cache.clear()
    }

    public func shutdown() async {
        await mlx.shutdown()
    }

    public nonisolated func terminateImmediately() {
        mlx.terminateImmediately()
    }

    public func route(for language: SEALanguage, settings: AppSettings) -> TranslationRoute {
        let capabilities = TranslationCapabilities(
            mlxReady: mlxStatus.isReady,
            mlxModelID: settings.mlxModel.rawValue,
            appleIntelligenceSupported: foundationModels.supportedLanguages(),
            packStatuses: translationService.packStatuses
        )
        return TranslationRouter.route(
            for: language,
            useMLXForAll: settings.useMLXForAllLanguages,
            useAppleIntelligence: settings.useAppleIntelligenceForSlang,
            fallbackMalayToIndonesian: settings.fallbackMalayToIndonesian,
            capabilities: capabilities
        )
    }

    /// Translates `body`, validates the output before caching, and returns `nil` when quality guards drop the line.
    public func translate(
        _ body: String,
        from language: SEALanguage,
        settings: AppSettings,
        parser: ChatLineParser,
        recentContext: [String] = []
    ) async throws -> String? {
        if let cached = await cache.get(source: language, text: body) {
            return cached
        }

        let rawTranslation = try await executeRoute(body, from: language, settings: settings, recentContext: recentContext)
        guard let validated = TranslationValidator.validate(
            original: body,
            translated: rawTranslation,
            filterSystemMessages: settings.filterSystemMessages,
            skipEnglishMessages: settings.skipEnglishMessages,
            parser: parser
        ) else {
            return nil
        }

        await cache.set(source: language, text: body, translation: validated)
        return validated
    }

    private func executeRoute(
        _ text: String,
        from language: SEALanguage,
        settings: AppSettings,
        recentContext: [String]
    ) async throws -> String {
        if language == .tagalog, let slangHit = slangGlossary.lookup(text, language: .tagalog) {
            return slangHit
        }

        switch route(for: language, settings: settings) {
        case .mlx(let modelID, _):
            return try await translateWithMLX(text, from: language, modelID: modelID, recentContext: recentContext)

        case .needsMLXSetup(let missing):
            throw LocalTranslationError.unsupportedLanguage(missing)

        case .appleIntelligence(let packStatus):
            if let aiTranslated = try? await foundationModels.translate(text, from: language) {
                let cleaned = aiTranslated.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty && !ScriptClassifier.containsUntranslatedNonEnglishScript(cleaned) {
                    return cleaned
                }
            }
            if packStatus != .installed && mlxStatus.isReady {
                return try await translateWithMLX(
                    text,
                    from: language,
                    modelID: settings.mlxModel.rawValue,
                    recentContext: recentContext
                )
            }
            return try await translationService.translate(
                text,
                from: language,
                preferLowLatency: settings.preferLowLatency
            )

        case .applePack(let effectiveLanguage, _):
            return try await translationService.translate(
                text,
                from: effectiveLanguage,
                preferLowLatency: settings.preferLowLatency
            )
        }
    }

    private func translateWithMLX(
        _ text: String,
        from language: SEALanguage,
        modelID: String,
        recentContext: [String]
    ) async throws -> String {
        let terms = terminologyGlossary.matchedTerms(in: text, language: language)
        let preNormalized = terminologyGlossary.preNormalizeForNonChineseHYMT(text, language: language)
        return try await mlx.translate(
            text,
            from: language,
            modelID: modelID,
            preNormalizedText: preNormalized,
            terms: terms,
            context: recentContext
        )
    }
}
