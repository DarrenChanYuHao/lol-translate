import Foundation
import Testing
@testable import InGameTranslateCore

@Suite("LoLTerminologyGlossary")
struct LoLTerminologyGlossaryTests {
    let glossary = LoLTerminologyGlossary()

    @Test("Matches Chinese Simplified and Traditional LoL terms longest-first without duplicate sub-matches")
    func matchesChineseTerms() {
        let simp = glossary.matchedTerms(in: "打野来中路抓一下，对面没闪现", language: .chineseSimplified)
        #expect(simp.contains(TermHint(source: "打野", target: "jungler")))
        #expect(simp.contains(TermHint(source: "中路", target: "mid")))
        #expect(simp.contains(TermHint(source: "抓一下", target: "gank")))
        #expect(simp.contains(TermHint(source: "没闪现", target: "no flash")))
        // Shorter sub-terms "抓" and "闪现" should be skipped because "抓一下" and "没闪现" already matched.
        #expect(!simp.contains(TermHint(source: "抓", target: "gank")))
        #expect(!simp.contains(TermHint(source: "闪现", target: "flash")))

        let trad = glossary.matchedTerms(in: "對面打野在上路，趕緊拿大龍", language: .chineseTraditional)
        #expect(trad.contains(TermHint(source: "打野", target: "jungler")))
        #expect(trad.contains(TermHint(source: "上路", target: "top")))
        #expect(trad.contains(TermHint(source: "大龍", target: "baron")))
    }

    @Test("Pre-normalizes verified literal-trap MOBA terms on non-Chinese languages while leaving Chinese intact")
    func preNormalizesNonChineseLiteralTraps() {
        #expect(
            glossary.preNormalizeForNonChineseHYMT("打野来中路抓一下", language: .chineseSimplified)
                == "打野来中路抓一下"
        )
        #expect(
            glossary.preNormalizeForNonChineseHYMT("giúp mình ăn rồng với anh em", language: .vietnamese)
                == "giúp mình take dragon với anh em"
        )
        #expect(
            glossary.preNormalizeForNonChineseHYMT("ป่ามาช่วยกลางหน่อย ไม่มีแฟลช", language: .thai)
                == "jungler มาช่วย mid หน่อย no flash"
        )
        #expect(
            glossary.preNormalizeForNonChineseHYMT("정글 차이 개심하네 서렌 치자", language: .korean)
                == "jungle diff 개심하네 surrender 치자"
        )
        #expect(
            glossary.preNormalizeForNonChineseHYMT("tulong sa mid lods walang flash kalaban", language: .tagalog)
                == "tulong sa mid bro no flash kalaban"
        )
        #expect(
            glossary.preNormalizeForNonChineseHYMT("pinapatay moko be", language: .tagalog)
                == "pinapatay mo ko be"
        )
    }

    @Test("Respects ASCII word boundaries when matching and pre-normalizing Latin slang")
    func respectsASCIIWordBoundaries() {
        // "lods" must not match inside "melods" and "bobo" must not match inside "abobora"
        #expect(glossary.matchedTerms(in: "melods abobora", language: .tagalog).isEmpty)
        #expect(glossary.preNormalizeForNonChineseHYMT("melods abobora", language: .tagalog) == "melods abobora")
    }
}
