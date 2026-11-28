import Foundation
import InGameTranslateCore
import os

#if canImport(FoundationModels)
import FoundationModels

@available(macOS 26.0, *)
@Generable
private struct StructuredChatTranslation {
    @Guide(description: "The concise English translation of the chat message only, with no greeting, commentary, or prefix.")
    var englishTranslation: String
}
#endif

public enum AppleIntelligenceStatus: Equatable, Sendable {
    case available
    case unavailable(String)

    public var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .available: return "Ready (Apple Intelligence)"
        case .unavailable(let reason): return reason
        }
    }
}

/// Uses macOS 26's on-device `FoundationModels` (`SystemLanguageModel`) with `@Generable` structured output
/// for League-slang-aware translation on supported languages (Vietnamese, Chinese, Korean).
public final class FoundationModelsTranslator: Sendable {
    private static let chatbotPreamblePatterns: [String] = [
        "sure!",
        "sure,",
        "here's the translation",
        "here is the translation",
        "the translation is",
        "translation:",
        "translated text:",
        "i cannot",
        "i can't translate",
        "as an ai"
    ]

    private let cachedSupportedLanguages = OSAllocatedUnfairLock<Set<SEALanguage>?>(initialState: nil)

    public init() {}

    public func status() -> AppleIntelligenceStatus {
        cachedSupportedLanguages.withLock { $0 = nil }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(let reason):
                return .unavailable("Unavailable (\(reason))")
            }
        }
        #endif
        return .unavailable("Requires macOS 26+")
    }

    public func supportedLanguages() -> Set<SEALanguage> {
        if let cached = cachedSupportedLanguages.withLock({ $0 }) {
            return cached
        }
        var result: Set<SEALanguage> = []
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let codes = Set(SystemLanguageModel.default.supportedLanguages.compactMap { $0.languageCode?.identifier })
            for lang in SEALanguage.concreteLanguages {
                if let code = lang.localeLanguage?.languageCode?.identifier, codes.contains(code) {
                    result.insert(lang)
                }
            }
        }
        #endif
        let computed = result
        cachedSupportedLanguages.withLock { $0 = computed }
        return computed
    }

    public func supports(_ language: SEALanguage) -> Bool {
        supportedLanguages().contains(language)
    }

    public func translate(_ text: String, from source: SEALanguage) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let model = SystemLanguageModel(
                useCase: .general,
                guardrails: .permissiveContentTransformations
            )
            let session = LanguageModelSession(
                model: model,
                instructions: """
                You translate League of Legends in-game chat from \(source.displayName) into natural, concise English.
                Keep League of Legends gaming terms natural (mid, top, bot, jg, sup, adc, baron, drake, flash, ult, gank, feed, ward).
                Handle mixed English + \(source.displayName) chat naturally.
                Put ONLY the translated message in englishTranslation. Never include greetings like "Sure!" or "Here's the translation:".
                """
            )
            let response = try await session.respond(
                to: text,
                generating: StructuredChatTranslation.self,
                options: GenerationOptions(temperature: 0.1, maximumResponseTokens: 80)
            )
            guard let cleaned = Self.sanitize(response.content.englishTranslation) else {
                throw LocalTranslationError.translationFailed("Model returned chatbot preamble instead of translation")
            }
            return cleaned
        }
        #endif
        throw LocalTranslationError.unsupportedLanguage(source)
    }

    private static func sanitize(_ raw: String) -> String? {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let meaningful = lines.filter { line in
            let lower = line.lowercased()
            return !chatbotPreamblePatterns.contains(where: { lower.hasPrefix($0) })
        }

        guard var result = meaningful.first, !result.isEmpty else {
            return nil
        }

        if result.hasPrefix("\"") && result.hasSuffix("\"") && result.count >= 2 {
            result = String(result.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let lowerResult = result.lowercased()
        if chatbotPreamblePatterns.contains(where: { lowerResult.contains($0) }) {
            return nil
        }

        return result.isEmpty ? nil : result
    }
}
