import Foundation
import NaturalLanguage

public enum DetectedLanguageResult: Equatable, Sendable {
    case sea(SEALanguage)
    case english
    case unknown
}

/// Fast, 100% offline detector tailored for short SEA League of Legends chat messages.
/// Prioritizes zero false-positives on English/gaming chat while accurately catching
/// Thai, Vietnamese, Indonesian, Malay, Tagalog, Chinese, and Korean.
public struct SEALanguageDetector: Sendable {
    // Unambiguous non-English SEA lexicons (curated to avoid collisions with English words).
    private static let tagalogHints: Set<String> = [
        "ang", "mga", "ako", "ikaw", "siya", "kami", "tayo", "kayo", "sila", "ka", "mo", "ko", "niya", "namin", "natin", "niyo", "nila",
        "hindi", "wala", "walang", "meron", "dito", "dyan", "doon", "bakit", "paano", "saan", "sino", "ano", "asan", "nasaan",
        "hoy", "uy", "teka", "sandali", "bilis", "dali", "sana", "ayos", "galing", "yung", "halika", "atras", "sabay", "takbo", "tulak",
        "sige", "tara", "tulog", "tulong", "tulungan", "bobo", "vovo", "bubu", "tanga", "tnga", "gago", "ggo", "ulol", "inutil", "kupal",
        "tarantado", "hayop", "bwisit", "leche", "pakyu", "puta", "pota", "putang", "putangina", "ptangina", "ptngina",
        "tangina", "tamngina", "tngina", "tngna", "kingina", "kngina", "putanginamo", "tanginamo",
        "yawa", "pisti", "piste", "giatay", "amaw", "bugo",
        "awit", "grabe", "sayang", "wag", "huwag", "naman",
        "lang", "talaga", "kasi", "pero", "kaya", "pare", "lods",
        "bawi", "laban", "galaw", "talo", "panalo", "lakas", "hina", "sakit", "kalaban", "kampi"
    ]

    private static let indonesianHints: Set<String> = [
        "aku", "kamu", "dia", "kita", "kalian", "mereka", "yang", "tidak", "gak",
        "nggak", "bisa", "mau", "jangan", "tolong", "bantu", "sini", "situ", "kenapa",
        "gimana", "wkwk", "wkwkwk", "anjir", "anjing", "bangsat", "goblok", "tolol",
        "bacot", "kontol", "memek", "cok", "cuk", "asu", "banget", "bgt", "aja", "dong",
        "sih", "nih", "kok", "udah", "belum", "lagi", "terus", "kalau", "kalo", "sama",
        "buat", "dari", "untuk", "juga", "tapi", "emang", "parah", "mantap", "keren", "sabar"
    ]

    private static let malayHints: Set<String> = [
        "awak", "saya", "hang", "korang", "diorang", "tak", "takde", "tiada", "macam",
        "kenape", "jom", "wei", "weh", "lah", "kot", "jer", "saje", "saja", "ambik", "ambil",
        "bodoh", "babi", "pukimak", "kimak", "ccb", "lancau", "sohai", "cibai",
        "bengap", "teruk", "padu", "rilek", "sabarlah", "tolonglah",
        "bantulah", "dekat", "nak", "hendak", "boleh", "janganlah", "sekarang", "mati"
    ]

    private static let vietnameseASCIIHints: Set<String> = [
        "khong", "duoc", "nha", "nhe", "giup", "ngu", "vkl", "vcl", "dcm", "clm", "dmm",
        "thang", "tao", "minh", "anh", "chua", "danh", "giet", "chay", "lui", "thua",
        "rung", "rong", "xong", "qua", "roi", "het", "nhanh", "choi", "ve", "len", "xuong"
    ]

    // Common English words and contractions, unioned with single-word universal LoL shorthand from ChatLineParser.
    private static let commonEnglishWords: Set<String> = {
        let base: Set<String> = [
            "i", "im", "ive", "id", "ill", "me", "my", "mine", "we", "us", "our", "you", "u", "ur", "your",
            "he", "him", "his", "she", "her", "it", "its", "they", "them", "their", "this", "that", "these", "those",
            "a", "an", "the", "and", "or", "but", "if", "so", "for", "of", "to", "in", "on", "at", "by", "with", "from", "up", "down", "out", "off", "over", "into",
            "is", "am", "are", "was", "were", "be", "been", "being", "do", "does", "did", "done", "have", "has", "had",
            "can", "could", "will", "would", "shall", "should", "may", "might", "must",
            "not", "dont", "cant", "wont", "didnt", "isnt", "arent", "wasnt", "werent", "havent", "hasnt", "never", "nothing", "nobody",
            "okay", "sure", "fine", "alright", "true", "false",
            "goodbye", "welcome", "signals", "signal", "pinged", "here",
            "what", "why", "where", "when", "who", "how", "which",
            "all", "some", "any", "one", "two", "three", "more", "most", "much", "many", "very", "too", "just", "only", "still", "already", "yet", "now", "then", "there", "soon", "again", "always",
            "going", "gone", "come", "coming", "waiting", "helping", "play", "playing", "fight", "fighting",
            "kill", "killed", "die", "died", "dying", "dead", "running", "stay", "leave", "follow", "chase",
            "pushing", "pull", "clear", "farm", "farming", "take", "taking", "get", "getting", "got", "give", "let", "make", "need", "want", "try", "trying", "use", "using",
            "watch", "look", "see", "know", "think", "feel", "say", "said", "tell", "ask", "win", "winning", "won", "lose", "losing", "lost", "ending",
            "good", "bad", "great", "best", "worst", "safe", "careful", "fast", "slow", "free", "easy", "hard", "close", "far", "low", "full", "big", "small", "new", "old", "next", "last", "first", "right", "left", "wrong", "real", "crazy", "insane", "thanks", "thank", "please",
            "team", "enemy", "player", "champ", "champion",
            "jungle", "jungler", "support", "lane", "wave", "minion", "minions",
            "tower", "turret", "inhib", "nexus", "dragon", "blue", "red", "buff", "crab", "scuttle", "river", "bush", "wards", "vision",
            "ignite", "teleport", "smite", "heal", "barrier", "exhaust", "cleanse", "ghost", "ultimate", "cooldown", "cd", "mana", "hp", "health", "damage", "dmg", "armor", "mr", "item", "items", "build", "boots",
            "roam", "engage", "split", "group", "defend", "bait", "dodge", "miss", "missed", "missing",
            "feed", "feeding", "troll", "trolling", "lagging", "muted", "mute", "relax", "calm", "fault",
            "omfg", "af"
        ]
        let singleWordShorthand = ChatLineParser.universalGamingTokens.filter { !$0.contains(" ") }
        return base.union(singleWordShorthand)
    }()

    // High-frequency Traditional-only vs Simplified-only Han characters.
    private static let traditionalOnlyChars: Set<Character> = Set(
        "這為來個時會們說學對開關點頭經動發見進過還問應實當體樣從與讓給邊無萬業義機書車長門電馬鳥魚龍幫趕別買賣輸贏隊殺輔野藍紅"
    )
    private static let simplifiedOnlyChars: Set<Character> = Set(
        "这为来个时会们说学对开关点头经动发见进过还问应实当体样从与让给边无万业义机书车长门电马鸟鱼龙帮赶别买卖输赢队杀辅野蓝红"
    )

    public init() {}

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
                let tokens = Self.extractTokens(trimmed)
                if isClearlyEnglish(trimmed, tokens: tokens) {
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

        let tokens = Self.extractTokens(trimmed)
        guard !tokens.isEmpty else { return .unknown }

        let tlExact = tokens.filter { Self.tagalogHints.contains($0) }.count
        let tlFuzzy = tokens.filter { token in
            !Self.tagalogHints.contains(token) && TagalogSwearMatcher.matches(token, roots: TagalogSwearMatcher.detectionRoots)
        }.count
        let tlScore = tlExact + tlFuzzy
        let idScore = tokens.filter { Self.indonesianHints.contains($0) }.count
        let msScore = tokens.filter { Self.malayHints.contains($0) }.count
        let viScore = tokens.filter { Self.vietnameseASCIIHints.contains($0) }.count
        let enScore = tokens.filter { Self.commonEnglishWords.contains($0) }.count

        let maxSEAScore = max(tlScore, idScore, msScore, viScore)

        if enScore > 0 && maxSEAScore == 0 {
            let englishRatio = Double(enScore) / Double(tokens.count)
            if englishRatio >= 0.45 || (tokens.count <= 2 && enScore >= 1) {
                return .english
            }
        }

        if maxSEAScore >= 2 || (maxSEAScore == 1 && tokens.count <= 5) {
            if tlScore == maxSEAScore && tlScore > idScore && tlScore > msScore {
                return .sea(.tagalog)
            }
            if idScore == maxSEAScore && idScore >= msScore && idScore >= viScore {
                return .sea(.indonesian)
            }
            if msScore == maxSEAScore && msScore > idScore && msScore >= viScore {
                return .sea(.malay)
            }
            if viScore == maxSEAScore && (viScore >= 2 || (viScore == 1 && tokens.count <= 4)) {
                return .sea(.vietnamese)
            }
        }

        if enScore > maxSEAScore && Double(enScore) / Double(tokens.count) >= 0.5 {
            return .english
        }

        let letterCount = tokens.reduce(0) { $0 + $1.count }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [
            .english,
            .vietnamese,
            .thai,
            .indonesian,
            .malay,
            .simplifiedChinese,
            .traditionalChinese
        ]
        recognizer.processString(trimmed)

        let hypotheses = recognizer.languageHypotheses(withMaximum: 3)
        let enConfidence = hypotheses[.english] ?? 0.0
        guard let (topLang, confidence) = hypotheses.max(by: { $0.value < $1.value }) else {
            return .unknown
        }

        if topLang == .english || enConfidence >= 0.25 {
            return .english
        }

        guard tokens.count >= 3, letterCount >= 12, confidence >= 0.78 else {
            return .unknown
        }

        switch topLang {
        case .indonesian:
            return .sea(.indonesian)
        case .malay:
            return .sea(.malay)
        case .vietnamese:
            return viScore >= 1 ? .sea(.vietnamese) : .unknown
        case .thai:
            return .sea(.thai)
        case .simplifiedChinese:
            return .sea(.chineseSimplified)
        case .traditionalChinese:
            return .sea(.chineseTraditional)
        default:
            return .unknown
        }
    }

    private func isClearlyEnglish(_ text: String, tokens: [String]) -> Bool {
        guard !tokens.isEmpty else { return false }
        let enScore = tokens.filter { Self.commonEnglishWords.contains($0) }.count
        let seaHits = tokens.filter {
            Self.tagalogHints.contains($0)
                || Self.indonesianHints.contains($0)
                || Self.malayHints.contains($0)
                || Self.vietnameseASCIIHints.contains($0)
        }.count

        if seaHits == 0 && enScore > 0 && Double(enScore) / Double(tokens.count) >= 0.5 {
            return true
        }

        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.english, .vietnamese, .indonesian, .malay]
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        return (hypotheses[.english] ?? 0) >= 0.65 && seaHits == 0
    }

    private static func extractTokens(_ text: String) -> [String] {
        text
            .lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { !$0.isEmpty }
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
