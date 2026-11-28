import CoreGraphics
import Foundation
import InGameTranslateCore

public struct ConfirmedChatLine: Sendable {
    public let line: ParsedChatLine
    public let precedingLine: ParsedChatLine?
}

public enum FrameOCRResult: Sendable {
    case skipped
    case processed(rawLines: [String], confirmedLines: [ConfirmedChatLine])
}

/// Executes pixel diffing, optional Core Image preprocessing, Vision OCR, parsing, and 2-frame stabilization off `@MainActor`.
public actor FrameOCRProcessor {
    private let preprocessor = ImagePreprocessor()
    private let ocrService = ChatOCRService()
    private let parser = ChatLineParser()
    private var frameDiffer = FrameDiffer(sampleWidth: 32, sampleHeight: 16, changeThreshold: 1.8)
    private var stabilizer = LineStabilizer(similarityThreshold: 0.85)
    private var isProcessing = false

    public init() {}

    public func process(
        image: CGImage,
        enhanceContrast: Bool,
        sourceLanguage: SEALanguage
    ) async throws -> FrameOCRResult {
        guard !isProcessing else { return .skipped }

        let changed = frameDiffer.hasChanged(image)
        if !changed && !stabilizer.hasPendingConfirmation {
            return .skipped
        }

        isProcessing = true
        defer { isProcessing = false }

        let prepared = preprocessor.prepareForOCR(image, enhanceContrast: enhanceContrast)
        let rawLines = try await ocrService.recognizeLines(in: prepared, sourceLanguage: sourceLanguage)
        let parsed = rawLines.compactMap { parser.parse($0) }
        let confirmed = attachPredecessors(stabilizer.confirmStableLines(from: parsed), in: parsed)
        return .processed(rawLines: rawLines, confirmedLines: confirmed)
    }

    public func confirmManualLines(_ rawLines: [String]) -> [ConfirmedChatLine] {
        let parsed = rawLines.compactMap { parser.parse($0) }
        return attachPredecessors(stabilizer.confirmStableLines(from: parsed), in: parsed)
    }

    private func attachPredecessors(_ confirmed: [ParsedChatLine], in frameLines: [ParsedChatLine]) -> [ConfirmedChatLine] {
        var searchStart = 0
        return confirmed.map { line in
            var matchedIndex: Int?
            for idx in searchStart ..< frameLines.count {
                if frameLines[idx].rawLine == line.rawLine {
                    matchedIndex = idx
                    searchStart = idx + 1
                    break
                }
            }
            let preceding = matchedIndex.flatMap { $0 > 0 ? frameLines[$0 - 1] : nil }
            return ConfirmedChatLine(line: line, precedingLine: preceding)
        }
    }

    public func resetAll() {
        frameDiffer.reset()
        stabilizer.reset()
    }

    public func resetFrameDiffer() {
        frameDiffer.reset()
    }

    public func resetStabilizer() {
        stabilizer.reset()
    }
}
