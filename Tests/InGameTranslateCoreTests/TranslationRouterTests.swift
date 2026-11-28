import Foundation
import Testing
@testable import InGameTranslateCore

@Suite("TranslationRouter & TranslationValidator")
struct TranslationRouterTests {
    @Test("Routes Tagalog and Malay to MLX when ready, and falls back consistently when unavailable")
    func routesTagalogAndMalay() {
        let readyCaps = TranslationCapabilities(
            mlxReady: true,
            mlxModelID: "mlx-community/HY-MT1.5-1.8B-4bit",
            appleIntelligenceSupported: [.vietnamese, .chineseSimplified, .korean],
            packStatuses: [.indonesian: .installed]
        )

        #expect(
            TranslationRouter.route(
                for: .tagalog,
                useMLXForAll: false,
                useAppleIntelligence: true,
                fallbackMalayToIndonesian: true,
                capabilities: readyCaps
            ) == .mlx(modelID: "mlx-community/HY-MT1.5-1.8B-4bit", isGlobalOverride: false)
        )

        let missingCaps = TranslationCapabilities(
            mlxReady: false,
            mlxModelID: "mlx-community/HY-MT1.5-1.8B-4bit",
            appleIntelligenceSupported: [],
            packStatuses: [.indonesian: .installed]
        )

        #expect(
            TranslationRouter.route(
                for: .tagalog,
                useMLXForAll: false,
                useAppleIntelligence: true,
                fallbackMalayToIndonesian: true,
                capabilities: missingCaps
            ) == .needsMLXSetup(.tagalog)
        )

        #expect(
            TranslationRouter.route(
                for: .malay,
                useMLXForAll: false,
                useAppleIntelligence: true,
                fallbackMalayToIndonesian: true,
                capabilities: missingCaps
            ) == .applePack(effectiveLanguage: .indonesian, status: .installed)
        )

        #expect(
            TranslationRouter.route(
                for: .malay,
                useMLXForAll: false,
                useAppleIntelligence: true,
                fallbackMalayToIndonesian: false,
                capabilities: missingCaps
            ) == .needsMLXSetup(.malay)
        )
    }

    @Test("Routes Apple Intelligence consistently even when the fallback Apple pack is not installed")
    func routesAppleIntelligenceBeforePackCheck() {
        let caps = TranslationCapabilities(
            mlxReady: false,
            mlxModelID: "mlx-community/HY-MT1.5-1.8B-4bit",
            appleIntelligenceSupported: [.chineseSimplified, .vietnamese, .korean],
            packStatuses: [.chineseSimplified: .downloadable, .thai: .installed]
        )

        #expect(
            TranslationRouter.route(
                for: .chineseSimplified,
                useMLXForAll: false,
                useAppleIntelligence: true,
                fallbackMalayToIndonesian: true,
                capabilities: caps
            ) == .appleIntelligence(packStatus: .downloadable)
        )

        #expect(
            TranslationRouter.route(
                for: .thai,
                useMLXForAll: false,
                useAppleIntelligence: true,
                fallbackMalayToIndonesian: true,
                capabilities: caps
            ) == .applePack(effectiveLanguage: .thai, status: .installed)
        )
    }

    @Test("TranslationValidator rejects untranslated scripts, system pings, and unchanged Latin lines")
    func validatesTranslationsBeforeCaching() {
        #expect(
            TranslationValidator.validate(
                original: "打野来中路",
                translated: "Jungler come mid",
                filterSystemMessages: true,
                skipEnglishMessages: true
            ) == "Jungler come mid"
        )

        #expect(
            TranslationValidator.validate(
                original: "Xin Zhao on way",
                translated: "Xin Zhao is on his way.",
                filterSystemMessages: true,
                skipEnglishMessages: true
            ) == nil
        )

        #expect(
            TranslationValidator.validate(
                original: "打野来中路",
                translated: "Jungler 来中路",
                filterSystemMessages: true,
                skipEnglishMessages: true
            ) == nil
        )

        #expect(
            TranslationValidator.validate(
                original: "bro wait mid",
                translated: "bro wait mid",
                filterSystemMessages: true,
                skipEnglishMessages: true
            ) == nil
        )

        #expect(
            TranslationValidator.validate(
                original: "LeBlanc",
                translated: "Le Blanc",
                filterSystemMessages: true,
                skipEnglishMessages: true
            ) == nil
        )
    }

    @Test("SEASlangGlossary handles plural swears without swallowing gameplay callouts")
    func glossaryPluralSwearsPreserveContext() {
        let glossary = SEASlangGlossary()
        #expect(glossary.lookup("mga potangina", language: .tagalog) == "You f***ers")
        #expect(glossary.lookup("mga potangina nyo", language: .tagalog) == "F*** you guys")
        #expect(glossary.lookup("mga potangina mid", language: .tagalog) == nil)
    }
}
