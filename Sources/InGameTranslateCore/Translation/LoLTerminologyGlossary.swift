import Foundation

public struct TermHint: Codable, Equatable, Sendable {
    public let source: String
    public let target: String

    public init(source: String, target: String) {
        self.source = source
        self.target = target
    }
}

/// Curated 8-language League of Legends terminology table used for:
/// 1. Native `HY-MT1.5` Terminology Intervention (`参考下面的翻译：`) on Simplified & Traditional Chinese.
/// 2. Inline glossary hints on instruction models (`Qwen2.5`).
/// 3. Verified literal-trap lexical normalization on non-Chinese `HY-MT1.5` lines (e.g., VN `rừng` -> `jungler`, TH `ป่า` -> `jungler`, KR `서렌` -> `surrender`).
public struct LoLTerminologyGlossary: Sendable {
    private struct Entry: Sendable {
        let source: String
        let target: String
        let isASCIIWord: Bool
        /// True when pre-substituting the term into English before `HY-MT1.5` non-Chinese translation
        /// empirically fixes literal mistranslations without breaking surrounding grammar.
        let preNormalizeForNonChineseHYMT: Bool

        init(_ source: String, _ target: String, preNormalize: Bool = false) {
            self.source = source
            self.target = target
            self.isASCIIWord = source.unicodeScalars.allSatisfy { $0.value < 0x80 }
            self.preNormalizeForNonChineseHYMT = preNormalize
        }
    }

    private static let entriesByLanguage: [SEALanguage: [Entry]] = [
        .chineseSimplified: [
            Entry("峡谷先锋", "rift herald"),
            Entry("对位差距", "lane diff"),
            Entry("打野差距", "jungle diff"),
            Entry("中路差距", "mid diff"),
            Entry("下路差距", "bot diff"),
            Entry("上路差距", "top diff"),
            Entry("没闪现", "no flash"),
            Entry("没大招", "no ult"),
            Entry("送人头", "feed"),
            Entry("远古龙", "elder dragon"),
            Entry("河道蟹", "scuttle crab"),
            Entry("红buff", "red buff"),
            Entry("蓝buff", "blue buff"),
            Entry("抓一下", "gank"),
            Entry("点了吧", "ff"),
            Entry("打野", "jungler"),
            Entry("上单", "top laner"),
            Entry("上路", "top"),
            Entry("中单", "mid laner"),
            Entry("中路", "mid"),
            Entry("下路", "bot"),
            Entry("辅助", "support"),
            Entry("射手", "adc"),
            Entry("闪现", "flash"),
            Entry("没闪", "no flash"),
            Entry("传送", "tp"),
            Entry("引燃", "ignite"),
            Entry("点燃", "ignite"),
            Entry("惩戒", "smite"),
            Entry("大招", "ult"),
            Entry("没大", "no ult"),
            Entry("来抓", "come gank"),
            Entry("反蹲", "counter-gank"),
            Entry("别送", "stop feeding"),
            Entry("发育", "farm"),
            Entry("补刀", "cs"),
            Entry("推塔", "push turret"),
            Entry("推线", "push wave"),
            Entry("控线", "freeze wave"),
            Entry("兵线", "wave"),
            Entry("打团", "teamfight"),
            Entry("开团", "engage"),
            Entry("接团", "take the fight"),
            Entry("拉扯", "kite"),
            Entry("小龙", "dragon"),
            Entry("大龙", "baron"),
            Entry("巢虫", "voidgrubs"),
            Entry("真眼", "control ward"),
            Entry("插眼", "ward"),
            Entry("排眼", "clear wards"),
            Entry("视野", "vision"),
            Entry("回城", "recall"),
            Entry("越塔", "tower dive"),
            Entry("投降", "surrender"),
            Entry("挂机", "afk"),
            Entry("抓", "gank"),
            Entry("送", "feed")
        ],
        .chineseTraditional: [
            Entry("打野差距", "jungle diff"),
            Entry("中路差距", "mid diff"),
            Entry("下路差距", "bot diff"),
            Entry("上路差距", "top diff"),
            Entry("遠古巨龍", "elder dragon"),
            Entry("虛空幼蟲", "voidgrubs"),
            Entry("沒閃現", "no flash"),
            Entry("沒大招", "no ult"),
            Entry("預示者", "rift herald"),
            Entry("打野", "jungler"),
            Entry("上路", "top"),
            Entry("中路", "mid"),
            Entry("下路", "bot"),
            Entry("輔助", "support"),
            Entry("閃現", "flash"),
            Entry("沒閃", "no flash"),
            Entry("傳送", "tp"),
            Entry("點燃", "ignite"),
            Entry("重擊", "smite"),
            Entry("大招", "ult"),
            Entry("沒大", "no ult"),
            Entry("來抓", "come gank"),
            Entry("反蹲", "counter-gank"),
            Entry("送頭", "feed"),
            Entry("別送", "stop feeding"),
            Entry("發育", "farm"),
            Entry("吃兵", "farm"),
            Entry("推塔", "push turret"),
            Entry("推線", "push wave"),
            Entry("控線", "freeze wave"),
            Entry("兵線", "wave"),
            Entry("會戰", "teamfight"),
            Entry("打團", "teamfight"),
            Entry("開團", "engage"),
            Entry("拉打", "kite"),
            Entry("小龍", "dragon"),
            Entry("巴龍", "baron"),
            Entry("大龍", "baron"),
            Entry("河蟹", "scuttle crab"),
            Entry("紅眼", "control ward"),
            Entry("插眼", "ward"),
            Entry("拆眼", "clear wards"),
            Entry("視野", "vision"),
            Entry("回補", "recall"),
            Entry("塔殺", "tower dive"),
            Entry("投降", "surrender"),
            Entry("點了", "ff"),
            Entry("掛機", "afk"),
            Entry("中離", "afk"),
            Entry("抓", "gank")
        ],
        .korean: [
            Entry("정글 차이", "jungle diff", preNormalize: true),
            Entry("미드 차이", "mid diff", preNormalize: true),
            Entry("탑 차이", "top diff", preNormalize: true),
            Entry("원딜 차이", "adc diff", preNormalize: true),
            Entry("서폿 차이", "support diff", preNormalize: true),
            Entry("바텀 차이", "bot diff", preNormalize: true),
            Entry("플 없음", "no flash", preNormalize: true),
            Entry("궁 없음", "no ult", preNormalize: true),
            Entry("라인전", "laning phase"),
            Entry("플래시", "flash", preNormalize: true),
            Entry("억제기", "inhibitor"),
            Entry("넥서스", "nexus"),
            Entry("오브젝트", "objective"),
            Entry("프리징", "freeze wave"),
            Entry("서렌", "surrender", preNormalize: true),
            Entry("한타", "teamfight", preNormalize: true),
            Entry("노플", "no flash", preNormalize: true),
            Entry("노궁", "no ult", preNormalize: true),
            Entry("갱킹", "gank", preNormalize: true),
            Entry("역갱", "counter-gank", preNormalize: true),
            Entry("로밍", "roam"),
            Entry("다이브", "dive"),
            Entry("바론", "baron", preNormalize: true),
            Entry("전령", "rift herald"),
            Entry("유충", "voidgrubs"),
            Entry("장로", "elder dragon"),
            Entry("카정", "counter-jungle"),
            Entry("핑와", "control ward"),
            Entry("와드", "ward"),
            Entry("시야", "vision"),
            Entry("귀환", "recall"),
            Entry("트롤", "troll"),
            Entry("잠수", "afk"),
            Entry("갱", "gank", preNormalize: true)
        ],
        .vietnamese: [
            Entry("không có tốc biến", "no flash", preNormalize: true),
            Entry("hết tốc biến", "no flash", preNormalize: true),
            Entry("hết chiêu cuối", "no ult", preNormalize: true),
            Entry("mở giao tranh", "engage", preNormalize: true),
            Entry("đánh an toàn", "play safe", preNormalize: true),
            Entry("ăn sứ giả", "take herald", preNormalize: true),
            Entry("ăn baron", "take baron", preNormalize: true),
            Entry("ăn rồng", "take dragon", preNormalize: true),
            Entry("đường trên", "top lane"),
            Entry("đường giữa", "mid lane"),
            Entry("đường dưới", "bot lane"),
            Entry("tốc biến", "flash", preNormalize: true),
            Entry("chiêu cuối", "ult", preNormalize: true),
            Entry("giao tranh", "teamfight", preNormalize: true),
            Entry("đi rừng", "jungler", preNormalize: true),
            Entry("đẩy lẻ", "split push", preNormalize: true),
            Entry("đẩy trụ", "push turret"),
            Entry("phá trụ", "destroy turret"),
            Entry("cắm mắt", "place ward", preNormalize: true),
            Entry("phá mắt", "clear ward", preNormalize: true),
            Entry("tầm nhìn", "vision"),
            Entry("biến về", "recall"),
            Entry("đầu hàng", "surrender"),
            Entry("bùa đỏ", "red buff", preNormalize: true),
            Entry("bùa xanh", "blue buff", preNormalize: true),
            Entry("sứ giả", "rift herald", preNormalize: true),
            Entry("xạ thủ", "adc"),
            Entry("hỗ trợ", "support"),
            Entry("óc chó", "braindead idiot", preNormalize: true),
            Entry("rừng", "jungler", preNormalize: true),
            Entry("ngu", "stupid", preNormalize: true),
            Entry("vkl", "as fuck", preNormalize: true),
            Entry("vcl", "as fuck", preNormalize: true),
            Entry("dcm", "fuck", preNormalize: true),
            Entry("đcm", "fuck", preNormalize: true)
        ],
        .thai: [
            Entry("ไม่มีแฟลช", "no flash", preNormalize: true),
            Entry("ไม่มีอัลติ", "no ult", preNormalize: true),
            Entry("เล่นเซฟ", "play safe"),
            Entry("เปิดไฟต์", "engage", preNormalize: true),
            Entry("ทีมไฟต์", "teamfight", preNormalize: true),
            Entry("เลนกลาง", "mid lane", preNormalize: true),
            Entry("เลนบน", "top lane", preNormalize: true),
            Entry("เลนล่าง", "bot lane", preNormalize: true),
            Entry("ดันป้อม", "push turret"),
            Entry("ตีป้อม", "hit turret"),
            Entry("กลับบ้าน", "recall"),
            Entry("ยอมแพ้", "surrender"),
            Entry("เฮรัลด์", "rift herald", preNormalize: true),
            Entry("บารอน", "baron", preNormalize: true),
            Entry("มังกร", "dragon", preNormalize: true),
            Entry("แฟลช", "flash", preNormalize: true),
            Entry("อัลติ", "ult", preNormalize: true),
            Entry("วอร์ด", "ward", preNormalize: true),
            Entry("แครี่", "adc", preNormalize: true),
            Entry("ซัพ", "support", preNormalize: true),
            Entry("เซฟ", "safe", preNormalize: true),
            Entry("กลาง", "mid", preNormalize: true),
            Entry("ป่า", "jungler", preNormalize: true),
            Entry("แจก", "feed", preNormalize: true)
        ],
        .tagalog: [
            Entry("no flash kalaban", "enemy has no flash", preNormalize: true),
            Entry("mga putangina", "fuckers", preNormalize: true),
            Entry("mga potangina", "fuckers", preNormalize: true),
            Entry("mga tangina", "fuckers", preNormalize: true),
            Entry("walang flash", "no flash", preNormalize: true),
            Entry("walang ult", "no ult", preNormalize: true),
            Entry("bawi tayo", "we can still come back", preNormalize: true),
            Entry("moko", "mo ko", preNormalize: true),
            Entry("diko", "hindi ko", preNormalize: true),
            Entry("dimo", "hindi mo", preNormalize: true),
            Entry("dina", "hindi na", preNormalize: true),
            Entry("nako", "na ko", preNormalize: true),
            Entry("nalang", "na lang", preNormalize: true),
            Entry("sakin", "sa akin", preNormalize: true),
            Entry("sayo", "sa iyo", preNormalize: true),
            Entry("hndi", "hindi", preNormalize: true),
            Entry("wlang", "walang", preNormalize: true),
            Entry("wla", "wala", preNormalize: true),
            Entry("putangina", "fuck", preNormalize: true),
            Entry("potangina", "fuck", preNormalize: true),
            Entry("tamngina", "fuck", preNormalize: true),
            Entry("tangina", "fuck", preNormalize: true),
            Entry("kalaban", "enemy"),
            Entry("kampi", "teammate"),
            Entry("atras", "retreat"),
            Entry("sabay", "go together"),
            Entry("bobo", "idiot", preNormalize: true),
            Entry("vovo", "idiot", preNormalize: true),
            Entry("bubu", "idiot", preNormalize: true),
            Entry("tanga", "idiot", preNormalize: true),
            Entry("tnga", "idiot", preNormalize: true),
            Entry("gago", "idiot", preNormalize: true),
            Entry("ulol", "idiot", preNormalize: true),
            Entry("kupal", "jerk", preNormalize: true),
            Entry("inutil", "useless", preNormalize: true),
            Entry("yawa", "bastard", preNormalize: true),
            Entry("pisti", "bastard", preNormalize: true),
            Entry("piste", "bastard", preNormalize: true),
            Entry("bugo", "stupid", preNormalize: true),
            Entry("amaw", "idiot", preNormalize: true),
            Entry("bano", "noob", preNormalize: true),
            Entry("lods", "bro", preNormalize: true)
        ],
        .indonesian: [
            Entry("jangan maju", "don't overextend"),
            Entry("kontol", "asshole", preNormalize: true),
            Entry("bangsat", "bastard", preNormalize: true),
            Entry("goblok", "idiot", preNormalize: true),
            Entry("tolol", "idiot", preNormalize: true),
            Entry("bacot", "shut up", preNormalize: true),
            Entry("anjing", "bastard"),
            Entry("anjir", "damn"),
            Entry("beban", "dead weight"),
            Entry("cupu", "noob", preNormalize: true),
            Entry("naga", "dragon"),
            Entry("mundur", "retreat"),
            Entry("kumpul", "group up"),
            Entry("menyerah", "surrender")
        ],
        .malay: [
            Entry("takde flash", "no flash", preNormalize: true),
            Entry("takde ult", "no ult", preNormalize: true),
            Entry("pukimak", "motherfucker", preNormalize: true),
            Entry("lancau", "dick", preNormalize: true),
            Entry("cibai", "fuck", preNormalize: true),
            Entry("sohai", "idiot", preNormalize: true),
            Entry("kimak", "motherfucker", preNormalize: true),
            Entry("bengap", "stupid"),
            Entry("diorang", "they"),
            Entry("korang", "you guys"),
            Entry("ambik", "take"),
            Entry("undur", "retreat"),
            Entry("kumpul", "group up")
        ]
    ]

    public init() {}

    /// Returns up to `maxCount` glossary terms that appear in `text`, ordered longest-first.
    public func matchedTerms(
        in text: String,
        language: SEALanguage,
        maxCount: Int = 8
    ) -> [TermHint] {
        guard let entries = Self.entriesByLanguage[language], !entries.isEmpty else {
            return []
        }

        let lowered = text.lowercased()
        var matches: [TermHint] = []
        var consumedSources: [String] = []

        for entry in entries {
            guard matches.count < maxCount else { break }
            let needle = entry.source.lowercased()
            // Skip shorter sub-terms already covered by a longer matched phrase (e.g., skip "抓" if "来抓" matched).
            if consumedSources.contains(where: { $0.contains(needle) }) {
                continue
            }
            if Self.containsTerm(needle, in: lowered, isASCIIWord: entry.isASCIIWord) {
                matches.append(TermHint(source: entry.source, target: entry.target))
                consumedSources.append(needle)
            }
        }

        return matches
    }

    /// Replaces empirically verified literal-trap MOBA terms with English equivalents for non-Chinese `HY-MT1.5` inputs.
    /// Chinese is returned untouched because `HY-MT1.5` supports native Terminology Intervention on Chinese.
    public func preNormalizeForNonChineseHYMT(_ text: String, language: SEALanguage) -> String {
        guard language != .chineseSimplified,
              language != .chineseTraditional,
              let entries = Self.entriesByLanguage[language]
        else {
            return text
        }

        var result = text
        let padForNoSpaceScript = (language == .thai)
        for entry in entries where entry.preNormalizeForNonChineseHYMT {
            let replacement = padForNoSpaceScript ? " \(entry.target) " : entry.target
            result = Self.replaceTerm(entry.source, with: replacement, in: result, isASCIIWord: entry.isASCIIWord)
        }
        if padForNoSpaceScript {
            result = result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        return result
    }

    private static func containsTerm(_ needle: String, in loweredText: String, isASCIIWord: Bool) -> Bool {
        if !isASCIIWord {
            return loweredText.contains(needle)
        }
        let escaped = NSRegularExpression.escapedPattern(for: needle)
        guard let regex = try? NSRegularExpression(pattern: "(?<![a-z0-9])\(escaped)(?![a-z0-9])", options: [.caseInsensitive]) else {
            return loweredText.contains(needle)
        }
        let range = NSRange(loweredText.startIndex..., in: loweredText)
        return regex.firstMatch(in: loweredText, options: [], range: range) != nil
    }

    private static func replaceTerm(
        _ source: String,
        with target: String,
        in text: String,
        isASCIIWord: Bool
    ) -> String {
        let escaped = NSRegularExpression.escapedPattern(for: source)
        let pattern = isASCIIWord
            ? "(?<![A-Za-z0-9])\(escaped)(?![A-Za-z0-9])"
            : escaped
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return text
        }
        let range = NSRange(text.startIndex..., in: text)
        let safeReplacement = NSRegularExpression.escapedTemplate(for: target)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: safeReplacement)
    }
}
