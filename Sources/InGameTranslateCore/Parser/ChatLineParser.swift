import Foundation

/// Parses raw OCR lines from League of Legends chat into structured `ParsedChatLine` values
/// and filters out non-conversational system/ping spam.
public struct ChatLineParser: Sendable {
    private static let systemSubstrings: [String] = [
        "has slain",
        "has been slain",
        "was executed",
        "double kill",
        "triple kill",
        "quadra kill",
        "penta kill",
        "first blood",
        "has drawn first blood",
        "killing spree",
        "rampage",
        "unstoppable",
        "dominating",
        "godlike",
        "legendary",
        "shut down",
        "signals ",
        "signals that enemies are missing",
        "enemies are missing",
        "signals to be careful",
        "signals to fall back",
        "signals to retreat",
        "signals enemy has vision",
        "has vision here",
        "is on the way",
        "is on his way",
        "is on her way",
        "on the way",
        "asks for assistance",
        "has targeted",
        "purchased",
        "minions have spawned",
        "welcome to summoner",
        "type /help",
        "list of commands",
        "turret has been destroyed",
        "inhibitor has been destroyed",
        "inhibitor is respawning",
        "has disconnected",
        "has reconnected",
        "has quit",
        "unpaused the game",
        "paused the game",
        "agreed to surrender",
        "voted to surrender",
        "surrender vote",
        "baron nashor",
        "rift herald",
        "voidgrubs",
        "infernal drake",
        "ocean drake",
        "mountain drake",
        "cloud drake",
        "hextech drake",
        "chemtech drake",
        "elder dragon",
        "alive -",
        "ready -",
        "respawning in"
    ]

    /// Very short universal LoL chat tokens & English gaming slang that don't need translation.
    private static let universalGamingTokens: Set<String> = [
        "gg", "ggwp", "bg", "wp", "glhf", "gl", "hf", "ff", "ff15", "ff20", "go next",
        "mb", "ty", "thx", "np", "yw", "omw", "brb", "afk", "ss", "mia",
        "top", "jg", "jng", "mid", "bot", "adc", "sup", "supp",
        "b", "ok", "kk", "k", "yes", "no", "y", "n", "yea", "yeah", "yep", "nah", "nope",
        "lol", "lmao", "lmfao", "rofl", "haha", "hahaha", "hehe", "xd", "ez",
        "bro", "bruh", "dude", "man", "guys", "wtf", "wth", "omg", "stfu", "idk", "idc", "tbh", "rn", "ngl", "fr", "oof", "rip",
        "diff", "gap", "jg diff", "mid diff", "top diff", "bot diff", "sup diff",
        "gank", "leash", "push", "freeze", "baron", "drake", "drag", "herald", "grubs",
        "ward", "pink", "tp", "ult", "r", "f", "flash", "no f", "no flash", "no ult", "no r",
        "care", "def", "end", "rush", "reset", "recall", "swap", "dive", "peel", "focus",
        "int", "inting", "fed", "lag", "ping", "ms", "report", "rep", "honor",
        "gj", "nj", "nt", "ns", "mbad", "sry", "sorry", "pls", "plz", "nice", "chill", "wait", "help", "run", "go", "back", "stop", "1v1", "2v2",
        "hello", "hi", "hey", "yo", "bye", "gn", "gm"
    ]

    public init() {}

    public func parse(_ raw: String) -> ParsedChatLine? {
        let trimmed = raw
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "［", with: "[")
            .replacingOccurrences(of: "］", with: "]")
            .replacingOccurrences(of: "「", with: "[")
            .replacingOccurrences(of: "」", with: "]")
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .replacingOccurrences(of: "：", with: ":")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard trimmed.count >= 2 else { return nil }

        var remaining = trimmed
        var gameTimestamp: String?
        var channel: ChatChannel = .unknown

        // 1. Extract leading game timestamp like "[12:34]" or "12:34 "
        if let tsMatch = remaining.firstMatch(of: /^\[?(\d{1,2}:\d{2})\]?\s+/) {
            gameTimestamp = String(tsMatch.output.1)
            remaining = String(remaining[tsMatch.range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }

        // 2. Extract channel prefix like "[All]", "[Party]", "[Team]" — case-insensitive & resilient to OCR bracket glitches
        //    such as "[Teami", "iTeami", "[Teamil", "[Team|", "[Team!", "[TeamJ", "[Teari", "ITeamJ", "iream", "Ireami"
        if let chMatch = remaining.firstMatch(of: /^[\[\(iI1l|!]?(all|party|team[iIlJ1!|]*|tear[iIl1]|iream[iIl1]?)[\]\)\|!iIlJ1]*\s+/.ignoresCase()) {
            let tag = chMatch.output.1.lowercased()
            if tag.hasPrefix("all") {
                channel = .all
            } else if tag.hasPrefix("party") {
                channel = .party
            } else {
                channel = .team
            }
            remaining = String(remaining[chMatch.range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }

        // 3. Detect system messages before colon parsing (some pings contain colons like "Ahri (R): Ready")
        let lowerRemaining = remaining.lowercased()
        let isSystem = Self.isLikelySystemMessage(lowerRemaining)

        // 4. Parse "Sender (Champion): message" (including stray colon glitches like "Sender: (Champion): message") or "Sender: message"
        var sender: String?
        var champion: String?
        var body = remaining

        if let champMatch = remaining.firstMatch(of: /^(.{1,36}?):?\s*\(([^()]{2,24})\)\s*:\s*(.+)$/) {
            sender = String(champMatch.output.1).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ":")))
            champion = String(champMatch.output.2).trimmingCharacters(in: .whitespaces)
            body = String(champMatch.output.3).trimmingCharacters(in: .whitespaces)
        } else if let colonIndex = remaining.firstIndex(of: ":") {
            let prefix = String(remaining[..<colonIndex]).trimmingCharacters(in: .whitespaces)
            let afterColon = String(remaining[remaining.index(after: colonIndex)...]).trimmingCharacters(in: .whitespaces)

            // Guard against mis-parsing colons inside a sentence (LoL names/tags are short)
            if !prefix.isEmpty, prefix.count <= 42, !afterColon.isEmpty {
                if let parenMatch = prefix.firstMatch(of: /^(.+?)\s*\(([^()]{2,24})\)$/) {
                    sender = String(parenMatch.output.1).trimmingCharacters(in: .whitespaces)
                    champion = String(parenMatch.output.2).trimmingCharacters(in: .whitespaces)
                } else {
                    sender = prefix
                }
                body = afterColon
            }
        }

        guard !body.isEmpty else { return nil }

        // Reject pure numbers/punctuation noise (e.g. "00:15", "---", "12/3/4")
        let letterScalars = body.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letterScalars.isEmpty else { return nil }

        // If there is no sender prefix at all, reject tiny mostly-numeric HUD/timer fragments like "26(now)" or "12s"
        if sender == nil && champion == nil && !isSystem {
            let hasNonASCII = body.unicodeScalars.contains { $0.value > 0x7F }
            let digitCount = body.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) }.count
            if !hasNonASCII && (letterScalars.count < 4 || digitCount >= letterScalars.count) {
                return nil
            }
        }

        return ParsedChatLine(
            rawLine: trimmed,
            gameTimestamp: gameTimestamp,
            channel: channel,
            sender: sender,
            champion: champion,
            body: body,
            isSystemMessage: isSystem
        )
    }

    /// Public helper so the coordinator can also filter system/ping lines after translation if OCR glitched a ping.
    public func isSystemText(_ text: String) -> Bool {
        Self.isLikelySystemMessage(text.lowercased())
    }

    /// Returns true if the message body consists only of universal short LoL shorthand / ASCII gaming callouts.
    public func isUniversalGamingShorthand(_ body: String) -> Bool {
        let normalized = body
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))

        if normalized.isEmpty { return true }
        if Self.universalGamingTokens.contains(normalized) { return true }

        // Check if every space-separated token is a universal gaming token or pure number (e.g. "baron 30", "no f mid", "gg wp")
        let tokens = normalized.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).map(String.init)
        guard !tokens.isEmpty, tokens.count <= 4 else { return false }

        return tokens.allSatisfy { token in
            Self.universalGamingTokens.contains(token) || token.allSatisfy(\.isNumber)
        }
    }

    private static func isLikelySystemMessage(_ lower: String) -> Bool {
        if systemSubstrings.contains(where: { lower.contains($0) }) {
            return true
        }
        // Ping-style messages like "Player (Champion) - Flash - 240s" or "Player: Alive"
        if lower.hasSuffix(" - ready") || lower.hasSuffix(" - alive") || lower.hasSuffix(" - on cooldown") {
            return true
        }
        if lower.firstMatch(of: /\s-\s\d+s$/) != nil {
            return true
        }
        return false
    }
}
