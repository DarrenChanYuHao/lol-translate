import CoreGraphics
import Foundation
import InGameTranslateCore

public enum FrameOCRResult: Sendable {
    case skipped
    case processed(rawLines: [String], confirmedLines: [ParsedChatLine])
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
        let confirmed = stabilizer.confirmStableLines(from: parsed)
        return .processed(rawLines: rawLines, confirmedLines: confirmed)
    }

    public func confirmManualLines(_ rawLines: [String]) -> [ParsedChatLine] {
        let parsed = rawLines.compactMap { parser.parse($0) }
        return stabilizer.confirmStableLines(from: parsed)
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
