import Foundation

public enum DetectedLanguageResult: Equatable, Sendable {
    case sea(SEALanguage)
    case english
    case unknown
}

/// Fast, 100% offline detector tailored for short SEA League of Legends chat messages.
///
/// Two-stage architecture:
/// - Stage 0 (deterministic): Unicode script checks for Korean Hangul, Thai, Chinese Han
///   (Simplified vs Traditional), and accented Vietnamese.
/// - Stage 1 (local Type 1 decision model): 5-class quantized character n-gram + word
///   logistic regression (`LatinLanguageClassifier`) separating English, Tagalog/Taglish,
///   Indonesian, Malay, and unaccented ASCII Vietnamese in microseconds.
public struct SEALanguageDetector: Sendable {
    private static let singleWordUniversalGamingTokens: Set<String> = Set(
        ChatLineParser.universalGamingTokens.filter { !$0.contains(" ") }
    ).union(ChatLineParser.championNames)

    // High-frequency Traditional-only vs Simplified-only Han characters.
    private static let traditionalOnlyChars: Set<Character> = Set(
        "這為來個時會們說學對開關點頭經動發見進過還問應實當體樣從與讓給邊無萬業義機書車長門電馬鳥魚龍幫趕別買賣輸贏隊殺輔野藍紅"
    )
    private static let simplifiedOnlyChars: Set<Character> = Set(
        "这为来个时会们说学对开关点头经动发见进过还问应实当体样从与让给边无万业义机书车长门电马鸟鱼龙帮赶别买卖输赢队杀辅野蓝红"
    )

    private let latinClassifier: LatinLanguageClassifier?

    public init(latinClassifier: LatinLanguageClassifier? = LatinLanguageClassifier.shared) {
        self.latinClassifier = latinClassifier
    }

    public func detect(
        _ text: String,
        preferredSource: SEALanguage = .auto,
        skipEnglishEvenWhenLocked: Bool = true
    ) -> DetectedLanguageResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .unknown }

        var hangulCount = 0
        var thaiCount = 0
        var hanCount = 0
        var uniqueVietnameseCount = 0
        var generalVietnameseCount = 0

        for scalar in trimmed.unicodeScalars {
            if ScriptClassifier.isHangul(scalar) {
                hangulCount += 1
            } else if ScriptClassifier.isThai(scalar) {
                thaiCount += 1
            } else if ScriptClassifier.isHan(scalar) {
                hanCount += 1
            } else if ScriptClassifier.uniquelyVietnameseScalars.contains(scalar) {
                uniqueVietnameseCount += 1
                generalVietnameseCount += 1
            } else if ScriptClassifier.generalVietnameseScalars.contains(scalar) {
                generalVietnameseCount += 1
            }
        }

        if preferredSource != .auto {
            if skipEnglishEvenWhenLocked && hangulCount == 0 && thaiCount == 0 && hanCount == 0 && generalVietnameseCount == 0 {
                if isClearlyEnglish(trimmed) {
                    return .english
                }
            }
            return .sea(preferredSource)
        }

        if hangulCount >= 1 {
            return .sea(.korean)
        }
        if thaiCount >= 1 {
            return .sea(.thai)
        }
        if hanCount >= 1 {
            return .sea(detectChineseScript(trimmed))
        }
        if generalVietnameseCount >= 2 || uniqueVietnameseCount >= 1 {
            return .sea(.vietnamese)
        }

        let tokenBytes = LatinLanguageClassifier.extractNormalizedASCIITokens(trimmed)
        guard !tokenBytes.isEmpty else { return .unknown }

        if isPureUniversalGamingShorthand(tokenBytes) {
            return .english
        }

        guard let classifier = latinClassifier,
              let prediction = classifier.predict(normalizedTokens: tokenBytes) else {
            return .unknown
        }

        if prediction.topClass == .english || prediction.englishProbability >= 0.45 {
            return .english
        }

        let seaMass = 1.0 - prediction.englishProbability
        if prediction.confidence >= 0.45, seaMass >= 0.55, let seaLang = prediction.topClass.seaLanguage {
            return .sea(seaLang)
        }

        return .unknown
    }

    private func isClearlyEnglish(_ text: String) -> Bool {
        let tokenBytes = LatinLanguageClassifier.extractNormalizedASCIITokens(text)
        guard !tokenBytes.isEmpty else { return false }
        if isPureUniversalGamingShorthand(tokenBytes) {
            return true
        }
        guard let classifier = latinClassifier,
              let prediction = classifier.predict(normalizedTokens: tokenBytes) else {
            return false
        }
        return prediction.topClass == .english && prediction.confidence >= 0.72
    }

    private func isPureUniversalGamingShorthand(_ tokenBytes: [[UInt8]]) -> Bool {
        for bytes in tokenBytes {
            guard let word = String(bytes: bytes, encoding: .ascii),
                  Self.singleWordUniversalGamingTokens.contains(word) else {
                return false
            }
        }
        return true
    }

    private func detectChineseScript(_ text: String) -> SEALanguage {
        var tradHits = 0
        var simpHits = 0
        for ch in text {
            if Self.traditionalOnlyChars.contains(ch) { tradHits += 1 }
            if Self.simplifiedOnlyChars.contains(ch) { simpHits += 1 }
        }
        return tradHits > simpHits ? .chineseTraditional : .chineseSimplified
    }
}
