import Foundation
import NaturalLanguage

public enum DetectedLanguageResult: Equatable, Sendable {
    case sea(SEALanguage)
    case english
    case unknown
}

/// Fast, 100% offline detector tailored for short SEA League of Legends chat messages.
/// Prioritizes zero false-positives on English/gaming chat while accurately catching
/// Thai, Vietnamese, Indonesian, Malay, Tagalog, and Chinese.
public struct SEALanguageDetector: Sendable {
    // Strictly Vietnamese-unique characters (cannot appear in normal English or OCR noise on ASCII)
    private static let uniquelyVietnameseScalars: Set<UnicodeScalar> = Set(
        "ăâđêôơưĂÂĐÊÔƠƯấầẩẫậắằẳẵặếềểễệốồổỗộớờởỡợứừửữựảãạẻẽẹỉĩịỏõọủũụỷỹỵ".unicodeScalars
    )

    // Broader Vietnamese accented letters (require >= 2 to avoid single OCR glitch on English)
    private static let generalVietnameseScalars: Set<UnicodeScalar> = Set(
        "ăâđêôơưĂÂĐÊÔƠƯáàảãạấầẩẫậắằẳẵặéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữựýỳỷỹỵ".unicodeScalars
    )

    // Unambiguous non-English SEA lexicons (carefully curated to avoid collisions with English words!)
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

    private static let fuzzyTagalogSwearRoots: [String] = [
        "tangina", "putangina", "kingina", "tarantado", "putanginamo"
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

    // Common English words, contractions, and gaming slang used to prevent English false positives.
    private static let commonEnglishWords: Set<String> = [
        "i", "im", "ive", "id", "ill", "me", "my", "mine", "we", "us", "our", "you", "u", "ur", "your",
        "he", "him", "his", "she", "her", "it", "its", "they", "them", "their", "this", "that", "these", "those",
        "a", "an", "the", "and", "or", "but", "if", "so", "for", "of", "to", "in", "on", "at", "by", "with", "from", "up", "down", "out", "off", "over", "into",
        "is", "am", "are", "was", "were", "be", "been", "being", "do", "does", "did", "done", "have", "has", "had",
        "can", "could", "will", "would", "shall", "should", "may", "might", "must",
        "not", "no", "dont", "cant", "wont", "didnt", "isnt", "arent", "wasnt", "werent", "havent", "hasnt", "never", "nothing", "nobody",
        "yes", "yeah", "yea", "yep", "nah", "nope", "ok", "okay", "sure", "fine", "alright", "true", "false",
        "hello", "hi", "hey", "yo", "bye", "goodbye", "welcome", "signals", "signal", "pinged", "here",
        "what", "why", "where", "when", "who", "how", "which",
        "all", "some", "any", "one", "two", "three", "more", "most", "much", "many", "very", "too", "just", "only", "still", "already", "yet", "now", "then", "here", "there", "soon", "again", "always",
        "go", "going", "gone", "come", "coming", "wait", "waiting", "help", "helping", "play", "playing", "fight", "fighting",
        "kill", "killed", "die", "died", "dying", "dead", "run", "running", "back", "stop", "stay", "leave", "follow", "chase",
        "push", "pushing", "pull", "freeze", "clear", "farm", "farming", "take", "taking", "get", "getting", "got", "give", "let", "make", "need", "want", "try", "trying", "use", "using",
        "watch", "look", "see", "know", "think", "feel", "say", "said", "tell", "ask", "win", "winning", "won", "lose", "losing", "lost", "end", "ending",
        "good", "bad", "nice", "great", "best", "worst", "safe", "careful", "care", "fast", "slow", "free", "easy", "hard", "close", "far", "low", "full", "big", "small", "new", "old", "next", "last", "first", "right", "left", "wrong", "real", "crazy", "insane", "sorry", "thanks", "thank", "please", "pls", "plz",
        "bro", "bruh", "dude", "man", "guys", "team", "enemy", "player", "champ", "champion",
        "top", "mid", "bot", "jungle", "jungler", "jg", "adc", "support", "sup", "lane", "wave", "minion", "minions",
        "tower", "turret", "inhib", "nexus", "dragon", "drake", "baron", "herald", "grubs", "blue", "red", "buff", "crab", "scuttle", "river", "bush", "ward", "wards", "vision",
        "flash", "ignite", "teleport", "tp", "smite", "heal", "barrier", "exhaust", "cleanse", "ghost", "ult", "ultimate", "cooldown", "cd", "mana", "hp", "health", "damage", "dmg", "armor", "mr", "item", "items", "build", "boots",
        "gank", "roam", "leash", "reset", "recall", "dive", "peel", "engage", "focus", "split", "group", "defend", "def", "bait", "dodge", "miss", "missed", "missing",
        "feed", "feeding", "fed", "int", "inting", "troll", "trolling", "afk", "lag", "lagging", "ping", "report", "muted", "mute", "chill", "relax", "calm", "fault", "diff", "gap",
        "wtf", "wth", "omg", "omfg", "stfu", "idk", "idc", "tbh", "rn", "ngl", "fr", "af", "gg", "wp", "ggwp", "bg", "gl", "hf", "mb", "ty", "thx", "np", "omw", "brb", "lol", "lmao", "lmfao", "haha", "hahaha", "xd", "ez", "oof", "rip"
    ]

    // High-frequency Traditional-only vs Simplified-only Han characters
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

        // 1. Fast Unicode script detection (100% deterministic for Korean Hangul, Thai, Han, Vietnamese diacritics)
        var hangulCount = 0
        var thaiCount = 0
        var hanCount = 0
        var uniqueVietnameseCount = 0
        var generalVietnameseCount = 0
        var latinCount = 0

        for scalar in trimmed.unicodeScalars {
            switch scalar.value {
            case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xD7B0...0xD7FF:
                hangulCount += 1
            case 0x0E00...0x0E7F:
                thaiCount += 1
            case 0x4E00...0x9FFF, 0x3400...0x4DBF:
                hanCount += 1
            default:
                if Self.uniquelyVietnameseScalars.contains(scalar) {
                    uniqueVietnameseCount += 1
                    generalVietnameseCount += 1
                } else if Self.generalVietnameseScalars.contains(scalar) {
                    generalVietnameseCount += 1
                } else if (0x0041...0x005A).contains(scalar.value) || (0x0061...0x007A).contains(scalar.value) {
                    latinCount += 1
                }
            }
        }

        if preferredSource != .auto {
            // Even when a language is locked, skip clearly English ASCII lines if requested
            if skipEnglishEvenWhenLocked && hangulCount == 0 && thaiCount == 0 && hanCount == 0 && generalVietnameseCount == 0 {
                let tokens = Self.extractTokens(trimmed)
                if isClearlyEnglish(trimmed, tokens: tokens) {
                    return .english
                }
            }
            return .sea(preferredSource)
        }

        // Any Hangul, Thai, or Han/Chinese characters in chat indicate Korean/Thai/Chinese
        // (including code-switched messages like "mid gank 좀", "testing 一下", or "gank mid หน่อย").
        if hangulCount >= 1 {
            return .sea(.korean)
        }

        if thaiCount >= 1 {
            return .sea(.thai)
        }

        if hanCount >= 1 {
            return .sea(detectChineseScript(trimmed))
        }

        // Vietnamese with diacritics: either >= 2 accented chars OR >= 1 uniquely Vietnamese char
        if generalVietnameseCount >= 2 || uniqueVietnameseCount >= 1 {
            return .sea(.vietnamese)
        }

        // 2. Pure Latin/ASCII text: check SEA lexicons vs English vocabulary carefully!
        let tokens = Self.extractTokens(trimmed)
        guard !tokens.isEmpty else { return .unknown }

        let tlExact = tokens.filter { Self.tagalogHints.contains($0) }.count
        let tlFuzzy = tokens.filter { token in
            guard token.count >= 6, !Self.tagalogHints.contains(token) else { return false }
            return Self.fuzzyTagalogSwearRoots.contains { root in
                LineDeduplicator.similarity(token, root) >= 0.80
            }
        }.count
        let tlScore = tlExact + tlFuzzy
        let idScore = tokens.filter { Self.indonesianHints.contains($0) }.count
        let msScore = tokens.filter { Self.malayHints.contains($0) }.count
        let viScore = tokens.filter { Self.vietnameseASCIIHints.contains($0) }.count
        let enScore = tokens.filter { Self.commonEnglishWords.contains($0) }.count

        let maxSEAScore = max(tlScore, idScore, msScore, viScore)

        // If the line has clear English words and zero SEA hits, it's English!
        if enScore > 0 && maxSEAScore == 0 {
            let englishRatio = Double(enScore) / Double(tokens.count)
            if englishRatio >= 0.45 || (tokens.count <= 2 && enScore >= 1) {
                return .english
            }
        }

        // Strong unambiguous SEA lexicon match — including code-switched chat like "bantu dragon pls" or "tulong mid"
        // (since SEA lexicon entries are curated to be non-English, even 1 strong hit in a short mixed message is real SEA chat).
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

        // If mostly English tokens even with a stray collision, classify as English
        if enScore > maxSEAScore && Double(enScore) / Double(tokens.count) >= 0.5 {
            return .english
        }

        // 3. Fallback to Apple NaturalLanguage recognizer — strictly gated on pure ASCII text
        // so short English slang ("bro wtf", "nah", "pls help", "idk", "tbh") is NEVER misclassified!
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

        // Require substantial pure-ASCII text and high confidence before trusting NLLanguageRecognizer
        guard tokens.count >= 3, letterCount >= 12, confidence >= 0.78 else {
            return .unknown
        }

        switch topLang {
        case .indonesian:
            return .sea(.indonesian)
        case .malay:
            return .sea(.malay)
        case .vietnamese:
            // Pure-ASCII Vietnamese without diacritics requires lexicon support (handled above)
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
