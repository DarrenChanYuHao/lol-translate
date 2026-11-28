import Foundation
import InGameTranslateCore
import Observation
@preconcurrency import Translation

public enum LanguagePackStatus: Equatable, Sendable {
    case checking
    case installed
    case downloadable
    case unsupported

    public var label: String {
        switch self {
        case .checking: return "Checking…"
        case .installed: return "Installed"
        case .downloadable: return "Not Downloaded"
        case .unsupported: return "Unsupported on this macOS"
        }
    }
}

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
    private var pendingFallbackContinuation: CheckedContinuation<String, Error>?
    private var pendingFallbackText: String?

    public init() {}

    public func refreshPackStatuses() async {
        for lang in SEALanguage.concreteLanguages {
            guard let sourceLocale = lang.localeLanguage else {
                packStatuses[lang] = .unsupported
                continue
            }
            let status = await availability.status(from: sourceLocale, to: SEALanguage.englishTarget)
            switch status {
            case .installed:
                packStatuses[lang] = .installed
            case .supported:
                packStatuses[lang] = .downloadable
            case .unsupported:
                packStatuses[lang] = .unsupported
            @unknown default:
                packStatuses[lang] = .unsupported
            }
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
            // If a macOS 15 fallback translation was waiting for this session, fulfill it now.
            if let text = pendingFallbackText, let continuation = pendingFallbackContinuation {
                pendingFallbackText = nil
                pendingFallbackContinuation = nil
                do {
                    let response = try await session.translate(text)
                    continuation.resume(returning: response.targetText)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        } catch {
            if let continuation = pendingFallbackContinuation {
                pendingFallbackText = nil
                pendingFallbackContinuation = nil
                continuation.resume(throwing: error)
            }
        }

        downloadingLanguage = nil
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
                // Invalidate cached session on error in case language pack state changed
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
            // macOS 15 fallback: reuse any prepared session or route through the SwiftUI .translationTask bridge
            if let existing = cachedSessions[source] {
                let response = try await existing.translate(text)
                return response.targetText
            }

            return try await withCheckedThrowingContinuation { continuation in
                pendingFallbackText = text
                pendingFallbackContinuation = continuation
                downloadingLanguage = source
                downloadConfiguration = TranslationSession.Configuration(
                    source: sourceLocale,
                    target: SEALanguage.englishTarget
                )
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
