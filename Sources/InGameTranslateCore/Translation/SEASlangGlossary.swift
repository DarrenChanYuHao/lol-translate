import Foundation

/// Lightweight offline glossary for high-frequency Tagalog/Filipino & SEA LoL chat slang
/// (including Riot-filter-evading typos like "tamngina") that formal NMT models like OPUS/Argos mistranslate.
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

    public init() {}

    /// Returns an immediate idiomatic English translation if the text matches a known Tagalog/SEA LoL slang phrase
    /// (including 1-character chat-filter typos like "tamngina ka").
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

        // Handle minor 1-character typos on short 1-2 word Tagalog profanity/slang (e.g. "tamngina ka", "putanginamo")
        let tokens = normalized.split(separator: " ").map(String.init)
        if tokens.count <= 2, let first = tokens.first {
            let swearRoots = ["tangina", "putangina", "kingina", "putanginamo"]
            if swearRoots.contains(where: { root in
                first == root || (first.count >= 6 && LineDeduplicator.similarity(first, root) >= 0.80)
            }) {
                let directedAtPlayer = tokens.count == 2 && ["ka", "mo", "nyo", "niyo"].contains(tokens[1])
                return (directedAtPlayer || first.hasSuffix("mo")) ? "F*** you" : "F*** / damn"
            }
        }

        return nil
    }
}
