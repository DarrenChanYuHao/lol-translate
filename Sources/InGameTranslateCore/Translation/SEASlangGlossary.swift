import Foundation

/// Shared fuzzy matcher for Tagalog profanity roots (including 1-character Riot-filter-evading typos).
public enum TagalogSwearMatcher {
    public static let profanityRoots: [String] = [
        "tangina", "putangina", "potangina", "kingina", "putanginamo"
    ]

    public static let detectionRoots: [String] = profanityRoots + ["tarantado"]

    public static func matches(_ token: String, roots: [String] = profanityRoots) -> Bool {
        roots.contains { root in
            token == root || (token.count >= 6 && LineDeduplicator.similarity(token, root) >= 0.80)
        }
    }
}

/// Lightweight offline glossary for high-frequency Tagalog/Filipino & Bisaya LoL chat slang
/// (including Riot-filter-evading typos like "tamngina" and plural swears like "mga potangina").
public struct SEASlangGlossary: Sendable {
    private static let tagalogExactPhrases: [String: String] = [
        "hoy": "Hey!",
        "uy": "Hey!",
        "tangina": "F*** / damn",
        "tamngina": "F*** / damn",
        "tngina": "F*** / damn",
        "tngna": "F*** / damn",
        "putangina": "F*** / son of a b****",
        "ptangina": "F*** / son of a b****",
        "ptngina": "F*** / son of a b****",
        "kingina": "F*** / damn",
        "kngina": "F*** / damn",
        "puta": "F*** / b****",
        "pota": "F*** / damn",
        "pakyu": "F*** you",
        "tangina mo": "F*** you",
        "tangina ka": "F*** you",
        "tamngina ka": "F*** you",
        "tamngina mo": "F*** you",
        "tngina mo": "F*** you",
        "tngina ka": "F*** you",
        "putangina mo": "F*** you",
        "putangina ka": "F*** you",
        "ptangina mo": "F*** you",
        "kingina mo": "F*** you",
        "kingina ka": "F*** you",
        "mga yawa": "You bastards / devils (Bisaya)",
        "mga pisti": "You bastards (Bisaya)",
        "mga piste": "You bastards (Bisaya)",
        "mga bobo": "You idiots",
        "mga vovo": "You idiots",
        "mga tanga": "You fools",
        "mga gago": "You idiots",
        "mga ulol": "You idiots",
        "mga kupal": "You jerks",
        "mga inutil": "You're all useless",
        "mga bugo": "You idiots (Bisaya)",
        "bobo": "Stupid / idiot",
        "vovo": "Stupid / idiot",
        "bubu": "Stupid / idiot",
        "bobo ka": "You're stupid",
        "vovo ka": "You're stupid",
        "bobo mo": "You're so stupid",
        "tanga": "Idiot / dumb",
        "tnga": "Idiot / dumb",
        "tanga ka": "You're an idiot",
        "tanga mo": "You're so dumb",
        "gago": "Idiot / fool",
        "ggo": "Idiot / fool",
        "gago ka": "You're an idiot",
        "ulol": "Crazy / idiot",
        "ulol ka": "You're an idiot",
        "kupal": "Jerk / scumbag",
        "kupal ka": "You're a jerk",
        "inutil": "Useless",
        "inutil ka": "You're useless",
        "tarantado": "Idiot / bastard",
        "tarantado ka": "You're a bastard",
        "bwisit": "Annoying / damn it",
        "leche": "Damn it",
        "yawa": "Damn / f*** (Bisaya)",
        "pisti": "Damn / f*** (Bisaya)",
        "piste": "Damn / f*** (Bisaya)",
        "giatay": "Damn / f*** (Bisaya)",
        "bugo": "Stupid (Bisaya)",
        "bugo ka": "You're stupid (Bisaya)",
        "amaw": "Crazy / idiot (Bisaya)",
        "tara": "Let's go",
        "bawi": "Let's come back / recover",
        "bawi tayo": "We can still come back",
        "kaya pa": "Still winnable",
        "kaya pa yan": "We can still win this",
        "awit": "Oof / unlucky",
        "sayang": "So close / what a waste",
        "teka": "Wait a sec",
        "teka lang": "Hold on a sec",
        "wait lang": "Wait a second",
        "atras": "Fall back / retreat",
        "sabay": "Go together",
        "galaw": "Move / do something",
        "galaw naman": "Come on, move / do something",
        "tulong": "Help",
        "tulong naman": "Help please",
        "bilis": "Hurry up",
        "dali": "Quick / hurry",
        "sige": "Okay / sure",
        "wag": "Don't",
        "huwag": "Don't",
        "wala": "None / nothing",
        "walang flash": "No flash",
        "no flash kalaban": "Enemy has no flash",
        "asan ka": "Where are you?",
        "nasaan ka": "Where are you?",
        "lods": "Bro / mate"
    ]

    private static let singularPronouns: Set<String> = ["ka", "mo", "nyo", "niyo"]
    private static let pluralPronouns: Set<String> = ["nyo", "niyo"]

    public init() {}

    /// Returns an immediate idiomatic English translation if the text matches a known Tagalog/Bisaya LoL slang phrase.
    public func lookup(_ text: String, language: SEALanguage) -> String? {
        guard language == .tagalog else { return nil }

        let normalized = text
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")

        if let direct = Self.tagalogExactPhrases[normalized] {
            return direct
        }

        let tokens = normalized.split(separator: " ").map(String.init)
        guard !tokens.isEmpty else { return nil }

        if tokens.first == "mga", tokens.count >= 2, TagalogSwearMatcher.matches(tokens[1]) {
            if tokens.count == 2 {
                return "You f***ers"
            }
            if tokens.count == 3 && Self.pluralPronouns.contains(tokens[2]) {
                return "F*** you guys"
            }
            return nil
        }

        if tokens.count <= 2, let first = tokens.first, TagalogSwearMatcher.matches(first) {
            let directedAtPlayer = tokens.count == 2 && Self.singularPronouns.contains(tokens[1])
            if tokens.count == 1 || directedAtPlayer {
                return (directedAtPlayer || first.hasSuffix("mo")) ? "F*** you" : "F*** / damn"
            }
        }

        return nil
    }
}
