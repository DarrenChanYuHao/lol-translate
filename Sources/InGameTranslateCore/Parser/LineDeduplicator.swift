import Foundation

/// Rolling fuzzy deduplicator that prevents re-translating scrolled chat lines,
/// single-character OCR jitter, dropped colons, or partially clipped lines across frames.
public struct LineDeduplicator: Sendable {
    public struct Entry: Sendable {
        public let normalizedBody: String
        public let normalizedSender: String?
        public let tokens: Set<String>
        public let seenAt: Date
    }

    private struct SlotSuccessor: Sendable {
        let normalizedSender: String?
        let normalizedBody: String
    }

    private var entries: [Entry] = []
    private var slotSuccessors: [String: SlotSuccessor] = [:]
    private let maxHistory: Int
    private let similarityThreshold: Double
    private let expirationInterval: TimeInterval

    public init(
        maxHistory: Int = 300,
        similarityThreshold: Double = 0.78,
        expirationInterval: TimeInterval = 3600
    ) {
        self.maxHistory = maxHistory
        self.similarityThreshold = similarityThreshold
        self.expirationInterval = expirationInterval
    }

    /// Returns `true` if `line` is genuinely new and records it; `false` if it matches a recently seen line
    /// or occupies the exact same append-only chat slot right below an already-followed predecessor line
    /// (catching severe multi-character OCR mutations like `这么了` -> `泣厶了` during chat fade/reopen).
    public mutating func acceptIfNew(
        _ line: ParsedChatLine,
        precededBy predecessor: ParsedChatLine? = nil,
        now: Date = Date()
    ) -> Bool {
        pruneExpired(now: now)

        let bodyKey = Self.makeKey(for: line)
        guard !bodyKey.isEmpty else { return false }
        let candidateTokens = Self.tokenize(bodyKey)
        let speakerRaw = line.champion ?? line.sender
        let candidateSender = speakerRaw.map { Self.normalize($0) }.flatMap { $0.isEmpty ? nil : $0 }

        let predecessorSlotKey = predecessor.flatMap { Self.makeSlotKey(for: $0) }
        if let predecessorSlotKey, let occupied = slotSuccessors[predecessorSlotKey] {
            let sameSpeaker = (candidateSender != nil && candidateSender == occupied.normalizedSender)
                || (candidateSender == nil && occupied.normalizedSender == nil)
            let maxAllowedLenDelta = max(2, occupied.normalizedBody.count / 2)
            if sameSpeaker && abs(bodyKey.count - occupied.normalizedBody.count) <= maxAllowedLenDelta {
                return false
            }
        }

        for existing in entries {
            if isDuplicate(
                candidate: bodyKey,
                candidateSender: candidateSender,
                candidateTokens: candidateTokens,
                existing: existing
            ) {
                return false
            }
        }

        entries.append(
            Entry(
                normalizedBody: bodyKey,
                normalizedSender: candidateSender,
                tokens: candidateTokens,
                seenAt: now
            )
        )
        if let predecessorSlotKey {
            slotSuccessors[predecessorSlotKey] = SlotSuccessor(
                normalizedSender: candidateSender,
                normalizedBody: bodyKey
            )
        }
        if entries.count > maxHistory {
            entries.removeFirst(entries.count - maxHistory)
        }
        return true
    }

    /// Checks whether two normalized strings are near-duplicates by edit similarity or substring containment.
    public static func areNearDuplicates(_ a: String, _ b: String, threshold: Double = 0.86) -> Bool {
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b || similarity(a, b) >= threshold {
            return true
        }
        let shorter = a.count <= b.count ? a : b
        let longer = a.count <= b.count ? b : a
        return shorter.count >= 6 && longer.contains(shorter)
    }

    public mutating func reset() {
        entries.removeAll()
        slotSuccessors.removeAll()
    }

    private static func makeSlotKey(for line: ParsedChatLine) -> String? {
        let body = makeKey(for: line)
        guard !body.isEmpty else { return nil }
        let speaker = (line.champion ?? line.sender).map { normalize($0) } ?? ""
        return "\(speaker)|\(body)"
    }

    private mutating func pruneExpired(now: Date) {
        entries.removeAll { now.timeIntervalSince($0.seenAt) > expirationInterval }
    }

    private func isDuplicate(
        candidate: String,
        candidateSender: String?,
        candidateTokens: Set<String>,
        existing: Entry
    ) -> Bool {
        if existing.normalizedBody == candidate {
            return true
        }
        let sim = Self.similarity(existing.normalizedBody, candidate)
        if sim >= similarityThreshold {
            return true
        }

        // Short CJK/non-ASCII lines (e.g. 3-5 chars like "你在说啥" vs "你在说哈" or "舍呢么" vs "啥呢么")
        // drop below 0.78 similarity on a single OCR glyph flip; treat 1-char jitter from the same sender
        // as a duplicate when chat reopens.
        let sameSender = candidateSender != nil && candidateSender == existing.normalizedSender
        let hasNonASCII = candidate.unicodeScalars.contains { $0.value > 0x7F }
            || existing.normalizedBody.unicodeScalars.contains { $0.value > 0x7F }
        if sameSender && hasNonASCII && max(candidate.count, existing.normalizedBody.count) <= 6 && sim >= 0.65 {
            return true
        }

        return Self.isContainmentOrTokenOverlap(
            a: existing.normalizedBody,
            aTokens: existing.tokens,
            b: candidate,
            bTokens: candidateTokens,
            hasNonASCII: hasNonASCII
        )
    }

    /// Catches lines that scrolled partially off-edge or whose `Sender:` colon flickered in OCR.
    private static func isContainmentOrTokenOverlap(
        a: String,
        aTokens: Set<String>,
        b: String,
        bTokens: Set<String>,
        hasNonASCII: Bool
    ) -> Bool {
        let shorter = a.count <= b.count ? a : b
        let longer = a.count <= b.count ? b : a

        // Substring containment (handles dropped `:` where sender merged into body, or edge clipping on scroll).
        // CJK/non-ASCII messages are much denser per character than Latin, so allow >= 2-char containment there.
        let minContainmentLength = hasNonASCII ? 2 : 6
        if shorter.count >= minContainmentLength && longer.contains(shorter) {
            return true
        }

        // Token overlap for multi-word lines (handles 1-2 words clipped/garbled while scrolling)
        let minTokenCount = min(aTokens.count, bTokens.count)
        if minTokenCount >= 2 {
            let shared = aTokens.intersection(bTokens).count
            let overlapRatio = Double(shared) / Double(minTokenCount)
            if overlapRatio >= 0.75 {
                return true
            }
        }

        return false
    }

    /// Deduplicates on the normalized message body (ignoring volatile timestamps/sender OCR jitter).
    public static func makeKey(for line: ParsedChatLine) -> String {
        normalize(line.body)
    }

    public static func tokenize(_ normalized: String) -> Set<String> {
        Set(
            normalized
                .split(separator: " ")
                .map(String.init)
                .filter { $0.count >= 2 }
        )
    }

    public static func normalize(_ text: String) -> String {
        let folded = text
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Keep letters and numbers (including all Unicode scripts like Thai, Vietnamese, Han)
        var scalars: [UnicodeScalar] = []
        scalars.reserveCapacity(folded.unicodeScalars.count)
        var lastWasSpace = false

        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || CharacterSet.nonBaseCharacters.contains(scalar) {
                scalars.append(scalar)
                lastWasSpace = false
            } else if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                if !lastWasSpace && !scalars.isEmpty {
                    scalars.append(" ")
                    lastWasSpace = true
                }
            }
        }

        return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespaces)
    }

    /// Normalized Levenshtein similarity in `[0, 1]`.
    public static func similarity(_ a: String, _ b: String) -> Double {
        if a == b { return 1.0 }
        let lhs = Array(a)
        let rhs = Array(b)
        let maxLen = max(lhs.count, rhs.count)
        guard maxLen > 0 else { return 1.0 }

        // Fast length-ratio short-circuit
        let lenDiff = abs(lhs.count - rhs.count)
        if Double(maxLen - lenDiff) / Double(maxLen) < 0.5 {
            return Double(maxLen - lenDiff) / Double(maxLen)
        }

        var prev = Array(0...rhs.count)
        var curr = Array(repeating: 0, count: rhs.count + 1)

        for i in 1...lhs.count {
            curr[0] = i
            for j in 1...rhs.count {
                let cost = lhs[i - 1] == rhs[j - 1] ? 0 : 1
                curr[j] = min(
                    prev[j] + 1,
                    curr[j - 1] + 1,
                    prev[j - 1] + cost
                )
            }
            swap(&prev, &curr)
        }

        let distance = prev[rhs.count]
        return 1.0 - (Double(distance) / Double(maxLen))
    }
}
