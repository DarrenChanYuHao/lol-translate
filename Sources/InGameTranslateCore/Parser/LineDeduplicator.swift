import Foundation

/// Rolling fuzzy deduplicator that prevents re-translating scrolled chat lines,
/// single-character OCR jitter, dropped colons, or partially clipped lines across frames.
public struct LineDeduplicator: Sendable {
    public struct Entry: Sendable {
        public let normalizedBody: String
        public let tokens: Set<String>
        public let seenAt: Date
    }

    private var entries: [Entry] = []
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

    /// Returns `true` if `line` is genuinely new and records it; `false` if it matches a recently seen line.
    public mutating func acceptIfNew(_ line: ParsedChatLine, now: Date = Date()) -> Bool {
        pruneExpired(now: now)

        let bodyKey = Self.makeKey(for: line)
        guard !bodyKey.isEmpty else { return false }
        let candidateTokens = Self.tokenize(bodyKey)

        for existing in entries {
            if isDuplicate(candidate: bodyKey, candidateTokens: candidateTokens, existing: existing) {
                return false
            }
        }

        entries.append(Entry(normalizedBody: bodyKey, tokens: candidateTokens, seenAt: now))
        if entries.count > maxHistory {
            entries.removeFirst(entries.count - maxHistory)
        }
        return true
    }

    /// Checks whether a normalized text (such as a translated output) is already virtually identical to a recently seen entry.
    public func containsSimilarText(_ text: String, threshold: Double = 0.84) -> Bool {
        let normalized = Self.normalize(text)
        guard !normalized.isEmpty else { return false }
        let candidateTokens = Self.tokenize(normalized)

        return entries.contains { existing in
            if existing.normalizedBody == normalized { return true }
            if Self.similarity(existing.normalizedBody, normalized) >= threshold { return true }
            return Self.isContainmentOrTokenOverlap(
                a: existing.normalizedBody,
                aTokens: existing.tokens,
                b: normalized,
                bTokens: candidateTokens
            )
        }
    }

    public mutating func reset() {
        entries.removeAll()
    }

    private mutating func pruneExpired(now: Date) {
        entries.removeAll { now.timeIntervalSince($0.seenAt) > expirationInterval }
    }

    private func isDuplicate(candidate: String, candidateTokens: Set<String>, existing: Entry) -> Bool {
        if existing.normalizedBody == candidate {
            return true
        }
        if Self.similarity(existing.normalizedBody, candidate) >= similarityThreshold {
            return true
        }
        return Self.isContainmentOrTokenOverlap(
            a: existing.normalizedBody,
            aTokens: existing.tokens,
            b: candidate,
            bTokens: candidateTokens
        )
    }

    /// Catches lines that scrolled partially off-edge or whose `Sender:` colon flickered in OCR.
    private static func isContainmentOrTokenOverlap(
        a: String,
        aTokens: Set<String>,
        b: String,
        bTokens: Set<String>
    ) -> Bool {
        let shorter = a.count <= b.count ? a : b
        let longer = a.count <= b.count ? b : a

        // Substring containment (handles dropped `:` where sender merged into body, or edge clipping on scroll)
        if shorter.count >= 6 && longer.contains(shorter) {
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
