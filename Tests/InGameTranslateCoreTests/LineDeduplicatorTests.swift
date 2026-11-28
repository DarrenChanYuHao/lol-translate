import Foundation
import Testing
@testable import InGameTranslateCore

@Suite("LineDeduplicator")
struct LineDeduplicatorTests {
    @Test("Rejects identical and OCR-jittered duplicate lines")
    func rejectsJitteredDuplicates() {
        var deduper = LineDeduplicator(maxHistory: 20, similarityThreshold: 0.84)
        let first = ParsedChatLine(
            rawLine: "[12:00] Minh (Lee Sin): giúp mình ăn rồng với anh em",
            gameTimestamp: "12:00",
            sender: "Minh",
            champion: "Lee Sin",
            body: "giúp mình ăn rồng với anh em"
        )
        let jittered = ParsedChatLine(
            rawLine: "Minh (Lee Sin): giúp minh ăn rồng với anh em.",
            sender: "Minh",
            champion: "Lee Sin",
            body: "giúp minh ăn rồng với anh em."
        )
        let distinct = ParsedChatLine(
            rawLine: "[12:12] Budi (Jinx): bantu bot dong jangan farm terus",
            gameTimestamp: "12:12",
            sender: "Budi",
            champion: "Jinx",
            body: "bantu bot dong jangan farm terus"
        )

        #expect(deduper.acceptIfNew(first) == true)
        #expect(deduper.acceptIfNew(first) == false)
        #expect(deduper.acceptIfNew(jittered) == false)
        #expect(deduper.acceptIfNew(distinct) == true)
    }

    @Test("Rejects scrolled/clipped lines and dropped-colon sender merges")
    func rejectsScrolledAndColonJitterDuplicates() {
        var deduper = LineDeduplicator()
        let full = ParsedChatLine(
            rawLine: "[15:40] Budi (Jinx): bantu bot dong jangan farm terus",
            sender: "Budi",
            champion: "Jinx",
            body: "bantu bot dong jangan farm terus"
        )
        // OCR misses the colon so sender merges into body
        let droppedColon = ParsedChatLine(
            rawLine: "Budi (Jinx) bantu bot dong jangan farm terus",
            sender: nil,
            champion: nil,
            body: "Budi (Jinx) bantu bot dong jangan farm terus"
        )
        // Line scrolls partially off top/right edge of ROI
        let clipped = ParsedChatLine(
            rawLine: "bantu bot dong jangan farm",
            sender: nil,
            champion: nil,
            body: "bantu bot dong jangan farm"
        )
        // Different OCR sender glitch on same body
        let garbledSender = ParsedChatLine(
            rawLine: "Bud1 (J1nx): bantu bot dong jangan farm terus",
            sender: "Bud1",
            champion: "J1nx",
            body: "bantu bot dong jangan farm terus"
        )

        #expect(deduper.acceptIfNew(full) == true)
        #expect(deduper.acceptIfNew(droppedColon) == false)
        #expect(deduper.acceptIfNew(clipped) == false)
        #expect(deduper.acceptIfNew(garbledSender) == false)

        // Short CJK lines with 1-char OCR jitter, repeated overlap, or dropped-colon merges when chat box reopens
        let cjkFirst = ParsedChatLine(rawLine: "[Team] Aurora (Aurora): 舍呢么", sender: "Aurora", champion: "Aurora", body: "舍呢么")
        let cjkJitter = ParsedChatLine(rawLine: "eami Aurora (Aurora): 舍呢公", sender: "eami Aurora", champion: "Aurora", body: "舍呢公")
        let cjkDoubled = ParsedChatLine(rawLine: "[Team] Aurora (Aurora): 舍呢么 舍呢么", sender: "Aurora", champion: "Aurora", body: "舍呢么 舍呢么")
        let cjkDroppedColon = ParsedChatLine(rawLine: "Aurora (Aurora) 舍呢么", sender: nil, champion: nil, body: "Aurora (Aurora) 舍呢么")
        #expect(deduper.acceptIfNew(cjkFirst) == true)
        #expect(deduper.acceptIfNew(cjkJitter) == false)
        #expect(deduper.acceptIfNew(cjkDoubled) == false)
        #expect(deduper.acceptIfNew(cjkDroppedColon) == false)

        // Severe multi-char OCR mutation in the exact same append-only chat slot (e.g. 这么了 -> 泣厶了 right after 傻逼)
        let line1 = ParsedChatLine(rawLine: "[Team] Briar (Briar): putang ina mo", sender: "Briar", champion: "Briar", body: "putang ina mo")
        let line2 = ParsedChatLine(rawLine: "[Team] Briar (Briar): 傻逼", sender: "Briar", champion: "Briar", body: "傻逼")
        let line3 = ParsedChatLine(rawLine: "[Team] Briar (Briar): 这么了", sender: "Briar", champion: "Briar", body: "这么了")
        let line3Mutated = ParsedChatLine(rawLine: "[Team] Briar (Briar): 泣厶了", sender: "Briar", champion: "Briar", body: "泣厶了")
        let line4New = ParsedChatLine(rawLine: "[Team] Briar (Briar): 快点打龙", sender: "Briar", champion: "Briar", body: "快点打龙")

        #expect(deduper.acceptIfNew(line1, precededBy: nil) == true)
        #expect(deduper.acceptIfNew(line2, precededBy: line1) == true)
        #expect(deduper.acceptIfNew(line3, precededBy: line2) == true)
        // Mutated OCR in line3's slot right below line2 must be rejected, even with 2/3 characters changed.
        #expect(deduper.acceptIfNew(line3Mutated, precededBy: line2) == false)
        // A genuinely new 4th message appearing below line3 must still be accepted.
        #expect(deduper.acceptIfNew(line4New, precededBy: line3) == true)
    }

    @Test("Expires old lines after expiration interval")
    func expiresOldEntries() {
        var deduper = LineDeduplicator(maxHistory: 20, similarityThreshold: 0.84, expirationInterval: 60)
        let t0 = Date(timeIntervalSince1970: 1000)
        let line = ParsedChatLine(rawLine: "A: bantu mid", sender: "A", body: "bantu mid")

        #expect(deduper.acceptIfNew(line, now: t0) == true)
        #expect(deduper.acceptIfNew(line, now: t0.addingTimeInterval(30)) == false)
        #expect(deduper.acceptIfNew(line, now: t0.addingTimeInterval(65)) == true)
    }

    @Test("LineStabilizer rejects single-frame fading glitches and confirms 2-frame stable lines")
    func lineStabilizerFiltersFadingNoise() {
        var stabilizer = LineStabilizer()
        let realLine = ParsedChatLine(rawLine: "[Team] Diana (Diana): 不要玩了", sender: "Diana", champion: "Diana", body: "不要玩了")
        let glitch1 = ParsedChatLine(rawLine: "Teami Diana: Hello go", sender: "Diana", body: "Hello go")
        let glitch2 = ParsedChatLine(rawLine: "Teamj Diana: Hello yen", sender: "Diana", body: "Hello yen")
        let glitch3 = ParsedChatLine(rawLine: "Ireami Diana: Hello 1", sender: "Diana", body: "Hello 1")

        // Frame 1: nothing confirmed yet, pending flag set
        #expect(stabilizer.confirmStableLines(from: [realLine, glitch1]).isEmpty)
        #expect(stabilizer.hasPendingConfirmation == true)

        // Frame 2: realLine repeats -> confirmed! glitch1 mutated to glitch2 -> rejected!
        let confirmed2 = stabilizer.confirmStableLines(from: [realLine, glitch2])
        #expect(confirmed2.count == 1)
        #expect(confirmed2.first?.body == "不要玩了")

        // Frame 3: glitch2 mutated to glitch3 -> still rejected!
        let confirmed3 = stabilizer.confirmStableLines(from: [realLine, glitch3])
        #expect(confirmed3.count == 1)
        #expect(confirmed3.first?.body == "不要玩了")
    }
}
