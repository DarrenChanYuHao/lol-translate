import Foundation
import InGameTranslateCore
import Observation
@preconcurrency import Translation

public enum LocalTranslationError: LocalizedError, Sendable {
    case packNotInstalled(SEALanguage)
    case unsupportedLanguage(SEALanguage)
    case sessionUnavailable(String)
    case translationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .packNotInstalled(let lang):
            return "\(lang.displayName) pack isn't downloaded yet. Open Settings → SEA Languages to install it."
        case .unsupportedLanguage(let lang):
            return "\(lang.displayName) → English is not supported by Apple Translation on this macOS version."
        case .sessionUnavailable(let reason):
            return "Apple Translation session unavailable: \(reason)"
        case .translationFailed(let reason):
            return "Translation failed: \(reason)"
        }
    }
}

/// Manages Apple's 100% on-device `Translation` framework for SEA → English.
/// Uses `TranslationSession(installedSource:target:)` directly on macOS 26.0+ (with low-latency strategy on 26.4+),
/// and supports SwiftUI `.translationTask` preparation for downloading missing language packs on macOS 15+.
@MainActor
@Observable
public final class AppleTranslationService {
    private struct PendingFallback {
        let source: SEALanguage
        let text: String
        let continuation: CheckedContinuation<String, Error>
    }

    public private(set) var packStatuses: [SEALanguage: LanguagePackStatus] = {
        var initial: [SEALanguage: LanguagePackStatus] = [:]
        for lang in SEALanguage.concreteLanguages {
            initial[lang] = .checking
        }
        return initial
    }()

    public private(set) var downloadingLanguage: SEALanguage?
    public var downloadConfiguration: TranslationSession.Configuration?

    private let availability = LanguageAvailability()
    private var cachedSessions: [SEALanguage: TranslationSession] = [:]
    private var lastLowLatencySetting: Bool = true
    private var pendingFallbacks: [PendingFallback] = []

    public init() {}

    public func refreshPackStatuses() async {
        let availability = self.availability
        let results = await withTaskGroup(of: (SEALanguage, LanguagePackStatus).self) { group in
            for lang in SEALanguage.concreteLanguages {
                group.addTask {
                    guard let sourceLocale = lang.localeLanguage else {
                        return (lang, .unsupported)
                    }
                    let status = await availability.status(from: sourceLocale, to: SEALanguage.englishTarget)
                    let mapped: LanguagePackStatus
                    switch status {
                    case .installed: mapped = .installed
                    case .supported: mapped = .downloadable
                    case .unsupported: mapped = .unsupported
                    @unknown default: mapped = .unsupported
                    }
                    return (lang, mapped)
                }
            }
            var collected: [SEALanguage: LanguagePackStatus] = [:]
            for await (lang, status) in group {
                collected[lang] = status
            }
            return collected
        }
        for (lang, status) in results {
            packStatuses[lang] = status
        }
    }

    /// Triggers Apple's official language pack download prompt via the hosted `.translationTask` modifier.
    public func requestPackDownload(for language: SEALanguage) {
        guard let sourceLocale = language.localeLanguage else { return }
        downloadingLanguage = language
        downloadConfiguration = TranslationSession.Configuration(
            source: sourceLocale,
            target: SEALanguage.englishTarget
        )
    }

    /// Called by the SwiftUI `.translationTask(service.downloadConfiguration)` host view.
    public func handlePreparationTask(session: TranslationSession) async {
        let targetLang = downloadingLanguage
        do {
            try await session.prepareTranslation()
            if let targetLang {
                cachedSessions[targetLang] = session
            }
            if !pendingFallbacks.isEmpty {
                let current = pendingFallbacks.removeFirst()
                do {
                    let response = try await session.translate(current.text)
                    current.continuation.resume(returning: response.targetText)
                } catch {
                    current.continuation.resume(throwing: error)
                }
            }
        } catch {
            if !pendingFallbacks.isEmpty {
                let current = pendingFallbacks.removeFirst()
                current.continuation.resume(throwing: error)
            }
        }

        if let next = pendingFallbacks.first, let locale = next.source.localeLanguage {
            downloadingLanguage = next.source
            downloadConfiguration = TranslationSession.Configuration(
                source: locale,
                target: SEALanguage.englishTarget
            )
        } else {
            downloadingLanguage = nil
        }

        await refreshPackStatuses()
    }

    public func translate(
        _ text: String,
        from source: SEALanguage,
        preferLowLatency: Bool
    ) async throws -> String {
        guard let sourceLocale = source.localeLanguage else {
            throw LocalTranslationError.unsupportedLanguage(source)
        }

        if packStatuses[source] == .checking {
            await refreshPackStatuses()
        }

        switch packStatuses[source] {
        case .unsupported:
            throw LocalTranslationError.unsupportedLanguage(source)
        case .downloadable:
            throw LocalTranslationError.packNotInstalled(source)
        case .installed, .checking, .none:
            break
        }

        if #available(macOS 26.0, *) {
            if lastLowLatencySetting != preferLowLatency {
                cachedSessions.removeAll()
                lastLowLatencySetting = preferLowLatency
            }

            let session: TranslationSession
            if let existing = cachedSessions[source] {
                session = existing
            } else {
                session = makeDirectSession(sourceLocale: sourceLocale, preferLowLatency: preferLowLatency)
                cachedSessions[source] = session
            }

            do {
                let response = try await session.translate(text)
                return response.targetText
            } catch {
                cachedSessions.removeValue(forKey: source)
                if TranslationError.notInstalled ~= error {
                    packStatuses[source] = .downloadable
                    throw LocalTranslationError.packNotInstalled(source)
                }
                if TranslationError.unsupportedLanguagePairing ~= error
                    || TranslationError.unsupportedSourceLanguage ~= error {
                    packStatuses[source] = .unsupported
                    throw LocalTranslationError.unsupportedLanguage(source)
                }
                throw LocalTranslationError.translationFailed(error.localizedDescription)
            }
        } else {
            if let existing = cachedSessions[source] {
                let response = try await existing.translate(text)
                return response.targetText
            }

            return try await withCheckedThrowingContinuation { continuation in
                let shouldKickOff = pendingFallbacks.isEmpty
                pendingFallbacks.append(PendingFallback(source: source, text: text, continuation: continuation))
                if shouldKickOff {
                    downloadingLanguage = source
                    downloadConfiguration = TranslationSession.Configuration(
                        source: sourceLocale,
                        target: SEALanguage.englishTarget
                    )
                }
            }
        }
    }

    @available(macOS 26.0, *)
    private func makeDirectSession(
        sourceLocale: Locale.Language,
        preferLowLatency: Bool
    ) -> TranslationSession {
        if #available(macOS 26.4, *) {
            let strategy: TranslationSession.Strategy = preferLowLatency ? .lowLatency : .highFidelity
            return TranslationSession(
                installedSource: sourceLocale,
                target: SEALanguage.englishTarget,
                preferredStrategy: strategy
            )
        } else {
            return TranslationSession(
                installedSource: sourceLocale,
                target: SEALanguage.englishTarget
            )
        }
    }
}
