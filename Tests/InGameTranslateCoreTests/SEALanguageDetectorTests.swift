import Foundation
import Testing
@testable import InGameTranslateCore

@Suite("SEALanguageDetector")
struct SEALanguageDetectorTests {
    let detector = SEALanguageDetector()

    @Test("Detects Korean Hangul and code-switched Korean chat")
    func detectsKorean() {
        #expect(detector.detect("미드 갱 좀 와주세요 플래시 없어요") == .sea(.korean))
        #expect(detector.detect("mid gank 좀") == .sea(.korean))
        #expect(detector.detect("ㅋㅋㅋ") == .sea(.korean))
    }

    @Test("Detects Thai script")
    func detectsThai() {
        #expect(detector.detect("ป่ามาช่วยกลางหน่อย ไม่มีแฟลช") == .sea(.thai))
    }

    @Test("Detects Vietnamese diacritics")
    func detectsVietnamese() {
        #expect(detector.detect("giúp mình ăn rồng với anh em") == .sea(.vietnamese))
    }

    @Test("Detects Simplified and Traditional Chinese")
    func detectsChinese() {
        #expect(detector.detect("打野来中路抓一下，对面没闪现") == .sea(.chineseSimplified))
        #expect(detector.detect("幫忙控一下小龍，我去推下路") == .sea(.chineseTraditional))
    }

    @Test("Detects Indonesian, Malay, and Tagalog chat")
    func detectsLatinSEALanguages() {
        #expect(detector.detect("bantu bot dong jangan farm terus") == .sea(.indonesian))
        #expect(detector.detect("jom ambik baron sekarang korang") == .sea(.malay))
        #expect(detector.detect("tulong sa mid lods walang flash kalaban") == .sea(.tagalog))
        #expect(detector.detect("hoy") == .sea(.tagalog))
        #expect(detector.detect("tamngina ka") == .sea(.tagalog))
        #expect(detector.detect("tangina mo") == .sea(.tagalog))
        #expect(detector.detect("pinapatay moko be") == .sea(.tagalog))
        #expect(detector.detect("nagfafarm lang jungler") == .sea(.tagalog))
        #expect(detector.detect("magpush ka na bot") == .sea(.tagalog))
        #expect(detector.detect("pakigank mid pls") == .sea(.tagalog))
        #expect(detector.detect("diko kaya 1v2 dito") == .sea(.tagalog))

        let glossary = SEASlangGlossary()
        #expect(glossary.lookup("hoy", language: .tagalog) == "Hey!")
        #expect(glossary.lookup("tamngina ka", language: .tagalog) == "F*** you")
        #expect(glossary.lookup("putangina mo", language: .tagalog) == "F*** you")
        #expect(glossary.lookup("mga potangina", language: .tagalog) == "You f***ers")
        #expect(glossary.lookup("mga yawa", language: .tagalog) == "You bastards / devils (Bisaya)")
        #expect(glossary.lookup("mga bobo", language: .tagalog) == "You idiots")
    }

    @Test("Detects code-switched half-English / half-SEA messages")
    func detectsCodeSwitchedMessages() {
        #expect(detector.detect("testing 一下") == .sea(.chineseSimplified))
        #expect(detector.detect("mid gank 一下") == .sea(.chineseSimplified))
        #expect(detector.detect("gank mid หน่อย") == .sea(.thai))
        #expect(detector.detect("bantu dragon pls") == .sea(.indonesian))
        #expect(detector.detect("tulong mid please") == .sea(.tagalog))
        #expect(detector.detect("jom baron now") == .sea(.malay))
        #expect(detector.detect("help mid đi bro") == .sea(.vietnamese))
    }

    @Test("Detects plain English and short English gaming slang without misclassifying as SEA")
    func detectsEnglish() {
        let englishSamples = [
            "please come help me take dragon right now",
            "bro wtf",
            "nah",
            "mb bro",
            "im lagging",
            "pls help",
            "stfu",
            "bruh",
            "idk",
            "tbh",
            "wp guys",
            "lol ok",
            "may I come mid",
            "full power teamfight",
            "wait for me dont fight yet",
            "nice try guys",
            "play safe top",
            "i am jst gon roam",
            "veigar is still too weak",
            "Ekko used Ignite",
            "build magic resist",
            "mages are broken",
            "pre 6 dont fight",
            "he ate my wave",
            "stop nagging me",
            "LeBlanc",
            "Katarina",
            "no flash Kai'Sa"
        ]
        for sample in englishSamples {
            let result = detector.detect(sample)
            #expect(result == .english || result == .unknown, "Expected English/unknown for '\(sample)', got \(result)")
        }
    }

    @Test("Respects explicit user-locked language while still skipping obvious English when requested")
    func respectsPreferredSource() {
        #expect(detector.detect("giup mid di", preferredSource: .vietnamese) == .sea(.vietnamese))
        #expect(detector.detect("wait for me dont fight", preferredSource: .indonesian, skipEnglishEvenWhenLocked: true) == .english)
        #expect(detector.detect("wait for me dont fight", preferredSource: .indonesian, skipEnglishEvenWhenLocked: false) == .sea(.indonesian))
    }

    @Test("LatinLanguageClassifier matches Python Int8 golden parity vectors")
    func matchesPythonGoldenParity() throws {
        let classifier = try #require(LatinLanguageClassifier.shared)

        let cases: [(String, LatinLanguageClass, Float)] = [
            ("pinapatay moko be", .tagalog, 0.99928),
            ("i am jst gon roam", .english, 0.99950),
            ("veigar is still too weak", .english, 0.99984),
            ("nagfafarm lang jungler", .tagalog, 0.97300),
            ("anjing jungler gak pernah gank", .indonesian, 0.94034),
            ("jom ambush kat bush ni", .malay, 0.98866),
            ("giup mid voi rung oi", .vietnamese, 0.99984),
            ("mages are broken this patch", .english, 0.99951)
        ]

        for (text, expectedClass, expectedProb) in cases {
            let pred = try #require(classifier.predict(text))
            #expect(pred.topClass == expectedClass, "Mismatch class for '\(text)': got \(pred.topClass)")
            #expect(abs(pred.probability(for: expectedClass) - expectedProb) < 0.0005,
                    "Parity drift for '\(text)': swift=\(pred.probability(for: expectedClass)) python=\(expectedProb)")
        }
    }
}
