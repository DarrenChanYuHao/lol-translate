import CoreGraphics
import Foundation
import InGameTranslateCore
import Vision

/// Runs Apple's local Vision OCR on captured chat box frames and reconstructs visual chat lines.
public final class ChatOCRService: Sendable {
    public init() {}

    public func recognizeLines(
        in image: CGImage,
        sourceLanguage: SEALanguage
    ) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    request.usesLanguageCorrection = true
                    request.automaticallyDetectsLanguage = (sourceLanguage == .auto)
                    request.customWords = ["[Team]", "[All]", "[Party]"]

                    // Filter recognition languages against what this macOS Vision revision supports
                    let supported = (try? request.supportedRecognitionLanguages()) ?? []
                    let desired = sourceLanguage.ocrRecognitionLanguages
                    let valid = desired.filter { supported.contains($0) }
                    if !valid.isEmpty {
                        request.recognitionLanguages = valid
                    }

                    // Reject tiny background artifacts
                    request.minimumTextHeight = 0.025

                    let handler = VNImageRequestHandler(cgImage: image, options: [:])
                    try handler.perform([request])

                    let observations = request.results ?? []
                    let lines = Self.mergeObservationsIntoLines(observations)
                    continuation.resume(returning: lines)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Groups horizontally aligned Vision observations into logical top-to-bottom chat rows.
    /// Vision's normalized coordinate space has its origin at the bottom-left (`y` increases upward).
    private static func mergeObservationsIntoLines(_ observations: [VNRecognizedTextObservation]) -> [String] {
        struct Fragment {
            let text: String
            let box: CGRect
        }

        let fragments: [Fragment] = observations.compactMap { obs in
            guard let top = obs.topCandidates(1).first else {
                return nil
            }
            let text = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }

            // Ignore half-clipped lines touching the very top or bottom edge of the ROI box.
            let box = obs.boundingBox
            if box.maxY > 0.975 || box.minY < 0.01 {
                return nil
            }

            // Vision legitimately reports ~0.30 confidence on crisp CJK/Thai/Vietnamese lines,
            // whereas faded/noisy Latin-only text drops below 0.60 and hallucinates gibberish.
            let hasNonASCII = text.unicodeScalars.contains { $0.value > 0x7F }
            let minConfidence: Float = hasNonASCII ? 0.25 : 0.60
            guard top.confidence >= minConfidence else {
                return nil
            }

            return Fragment(text: text, box: box)
        }

        guard !fragments.isEmpty else { return [] }

        // Sort top-to-bottom (higher midY first), then left-to-right (lower minX first)
        let sorted = fragments.sorted { lhs, rhs in
            if abs(lhs.box.midY - rhs.box.midY) > 0.015 {
                return lhs.box.midY > rhs.box.midY
            }
            return lhs.box.minX < rhs.box.minX
        }

        var rows: [[Fragment]] = []
        for frag in sorted {
            if let rowIndex = rows.firstIndex(where: { row in
                guard let anchor = row.first else { return false }
                let rowTolerance = max(anchor.box.height, frag.box.height) * 0.65
                return abs(anchor.box.midY - frag.box.midY) <= max(rowTolerance, 0.015)
            }) {
                rows[rowIndex].append(frag)
            } else {
                rows.append([frag])
            }
        }

        return rows
            .sorted { ($0.first?.box.midY ?? 0) > ($1.first?.box.midY ?? 0) }
            .map { row in
                let ordered = row.sorted { $0.box.minX < $1.box.minX }
                var kept: [Fragment] = []
                for frag in ordered {
                    if let prev = kept.last {
                        let overlapWidth = min(prev.box.maxX, frag.box.maxX) - max(prev.box.minX, frag.box.minX)
                        let minWidth = min(prev.box.width, frag.box.width)
                        if minWidth > 0 && (overlapWidth / minWidth) >= 0.50 {
                            if frag.text.count > prev.text.count {
                                kept[kept.count - 1] = frag
                            }
                            continue
                        }
                    }
                    kept.append(frag)
                }
                return kept
                    .map(\.text)
                    .joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }
    }
}
