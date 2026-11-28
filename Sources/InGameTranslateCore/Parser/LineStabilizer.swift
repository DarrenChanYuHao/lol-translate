import Foundation

/// Requires an OCR line to appear stably across consecutive frames before accepting it.
/// Eliminates single-frame hallucinations from fading League of Legends chat text and background spells.
public struct LineStabilizer: Sendable {
    private var previousFrameKeys: [String] = []
    private let similarityThreshold: Double

    /// True when the last frame contained at least one unconfirmed candidate line,
    /// telling the pipeline to run one more OCR confirmation frame even if pixels stop changing.
    public private(set) var hasPendingConfirmation: Bool = false

    public init(similarityThreshold: Double = 0.85) {
        self.similarityThreshold = similarityThreshold
    }

    /// Given all parsed lines from the current OCR frame, returns only lines whose normalized body
    /// also appeared cleanly in the immediately preceding frame.
    public mutating func confirmStableLines(from currentLines: [ParsedChatLine]) -> [ParsedChatLine] {
        let currentPairs: [(line: ParsedChatLine, key: String)] = currentLines.compactMap { line in
            let key = LineDeduplicator.makeKey(for: line)
            guard !key.isEmpty else { return nil }
            return (line, key)
        }

        var confirmed: [ParsedChatLine] = []
        var unconfirmedCount = 0

        for pair in currentPairs {
            let matchedPrevious = previousFrameKeys.contains { prevKey in
                prevKey == pair.key || LineDeduplicator.similarity(prevKey, pair.key) >= similarityThreshold
            }
            if matchedPrevious {
                confirmed.append(pair.line)
            } else {
                unconfirmedCount += 1
            }
        }

        previousFrameKeys = currentPairs.map(\.key)
        hasPendingConfirmation = unconfirmedCount > 0
        return confirmed
    }

    public mutating func reset() {
        previousFrameKeys.removeAll()
        hasPendingConfirmation = false
    }
}
