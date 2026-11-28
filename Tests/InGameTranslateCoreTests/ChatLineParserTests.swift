import Foundation
import Testing
@testable import InGameTranslateCore

@Suite("ChatLineParser")
struct ChatLineParserTests {
    let parser = ChatLineParser()

    @Test("Parses timestamp, channel, sender, champion, and body")
    func parsesFullLeagueChatLine() {
        let parsed = parser.parse("[14:22] [All] FakerVN (Yasuo): giúp mid với rừng ơi")
        #expect(parsed != nil)
        #expect(parsed?.gameTimestamp == "14:22")
        #expect(parsed?.channel == .all)
        #expect(parsed?.sender == "FakerVN")
        #expect(parsed?.champion == "Yasuo")
        #expect(parsed?.body == "giúp mid với rừng ơi")
        #expect(parsed?.isSystemMessage == false)
    }

    @Test("Parses team chat without channel tag")
    func parsesStandardTeamChat() {
        let parsed = parser.parse("08:15 Somchai (Ahri): ป่ามาช่วยกลางหน่อย")
        #expect(parsed != nil)
        #expect(parsed?.gameTimestamp == "08:15")
        #expect(parsed?.channel == .unknown)
        #expect(parsed?.sender == "Somchai")
        #expect(parsed?.champion == "Ahri")
        #expect(parsed?.body == "ป่ามาช่วยกลางหน่อย")
    }

    @Test("Flags League system announcements and pings")
    func detectsSystemMessages() {
        let kill = parser.parse("[10:01] Faker (Ahri) has slain Caps (Orianna)!")
        #expect(kill?.isSystemMessage == true)

        let ping = parser.parse("Budi (Lee Sin) signals that enemies are missing")
        #expect(ping?.isSystemMessage == true)

        let cooldown = parser.parse("Minh (Thresh) - Flash - 140s")
        #expect(cooldown?.isSystemMessage == true)

        let visionPing = parser.parse("Diana (Diana) signals enemy has vision here")
        #expect(visionPing?.isSystemMessage == true)

        let retreatPing = parser.parse("Darius (Darius) signals to retreat")
        #expect(retreatPing?.isSystemMessage == true)

        let firstBlood = parser.parse("Diana (Diana) has drawn first blood!")
        #expect(firstBlood?.isSystemMessage == true)

        let helpTip = parser.parse("Type /help for a list of commands")
        #expect(helpTip?.isSystemMessage == true)

        let midQuest = parser.parse("Diana (Diana) Mid Quest Complete!")
        #expect(midQuest?.isSystemMessage == true)

        let topQuest = parser.parse("Aatrox (Aatrox) Top Quest Complete!")
        #expect(topQuest?.isSystemMessage == true)

        let unknownEvent = parser.parse("Ekko (Ekko) claimed Feats of Strength!")
        #expect(unknownEvent?.isSystemMessage == true)

        let allChat = parser.parse("[All] Diana (Diana): putang 1100")
        #expect(allChat?.isSystemMessage == false)
        #expect(allChat?.sender == "Diana")
        #expect(allChat?.body == "putang 1100")

        #expect(parser.isSystemText("Xin Zhao is on his way.") == true)
    }

    @Test("Strips OCR-garbled [Team] prefixes cleanly")
    func stripsGarbledTeamPrefixes() {
        for raw in [
            "［Team」 Diana （Diana）：不要玩了",
            "[Teami Diana (Diana): hello",
            "iTeami Diana (Diana): hello",
            "[TeamJ Diana (Diana): 你好吗",
            "[Teari Diana (Diana): 你好吗",
            "ITeamJ Diana (Diana): 你好吗",
            "iream Diana (Diana): 你好吗",
            "[Team] Diana: (Diana): 有没有搞错",
            "Teamnj Diana (Diana): 舍呢么",
            "[Tearnj] Diana (Diana): 你在说啥",
            "[Tearni Diana (Diana): 大佬",
            "[earnj Diana (Diana): 你才是傻逼",
            "eami Diana (Diana): 舍呢么"
        ] {
            let parsed = parser.parse(raw)
            #expect(parsed != nil)
            #expect(parsed?.channel == .team)
            #expect(parsed?.sender == "Diana")
            #expect(parsed?.champion == "Diana")
        }

        // Plain chat starting with "tear " (no brackets and no sender colon) must not be stripped as a channel tag.
        let plainTear = parser.parse("tear is fully stacked")
        #expect(plainTear?.channel == .unknown)
        #expect(plainTear?.body == "tear is fully stacked")
    }

    @Test("Recognizes universal short LoL shorthand")
    func detectsUniversalShorthand() {
        #expect(parser.isUniversalGamingShorthand("gg wp"))
        #expect(parser.isUniversalGamingShorthand("ff15"))
        #expect(parser.isUniversalGamingShorthand("no f mid"))
        #expect(parser.isUniversalGamingShorthand("omw bot"))
        #expect(parser.isUniversalGamingShorthand("LeBlanc"))
        #expect(parser.isUniversalGamingShorthand("Katarina"))
        #expect(parser.isUniversalGamingShorthand("no flash Kai'Sa"))
        #expect(!parser.isUniversalGamingShorthand("giúp mid với rừng ơi"))
        #expect(!parser.isUniversalGamingShorthand("bantu bot dong jangan farm terus"))
    }

    @Test("Parses Chinese lines with fullwidth Vision OCR punctuation")
    func parsesFullwidthPunctuation() {
        let parsed = parser.parse("［18:10］ 小明 （Lux）：打野来中路抓一下")
        #expect(parsed != nil)
        #expect(parsed?.gameTimestamp == "18:10")
        #expect(parsed?.sender == "小明")
        #expect(parsed?.champion == "Lux")
        #expect(parsed?.body == "打野来中路抓一下")
    }

    @Test("Rejects pure numeric/punctuation OCR noise and senderless HUD fragments")
    func rejectsNoise() {
        #expect(parser.parse("12:34") == nil)
        #expect(parser.parse("---") == nil)
        #expect(parser.parse(" ") == nil)
        #expect(parser.parse("26(now)") == nil)
        #expect(parser.parse("LeBlanc") == nil)
        #expect(parser.parse("Diana") == nil)
    }
}
