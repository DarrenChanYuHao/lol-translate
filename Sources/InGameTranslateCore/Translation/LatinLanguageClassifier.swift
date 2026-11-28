import Foundation

public enum LatinLanguageClass: Int, CaseIterable, Sendable {
    case english = 0
    case tagalog = 1
    case indonesian = 2
    case malay = 3
    case vietnamese = 4

    public var code: String {
        switch self {
        case .english: return "en"
        case .tagalog: return "tl"
        case .indonesian: return "id"
        case .malay: return "ms"
        case .vietnamese: return "vi"
        }
    }

    public var seaLanguage: SEALanguage? {
        switch self {
        case .english: return nil
        case .tagalog: return .tagalog
        case .indonesian: return .indonesian
        case .malay: return .malay
        case .vietnamese: return .vietnamese
        }
    }
}

public struct LatinLanguagePrediction: Equatable, Sendable {
    public let topClass: LatinLanguageClass
    public let confidence: Float
    public let secondBestConfidence: Float
    public let englishProbability: Float
    public let probabilities: [Float]

    public var margin: Float {
        confidence - secondBestConfidence
    }

    public func probability(for language: LatinLanguageClass) -> Float {
        probabilities[language.rawValue]
    }
}

/// Fast local Type 1 decision model for 5-way Latin-script language identification
/// (English, Tagalog, Indonesian, Malay, and ASCII Vietnamese).
///
/// Runs quantized Int8 multinomial logistic regression over hashed character 2..5 grams,
/// word unigrams, and word bigrams with exact parity to `scripts/train_latin_lid.py`.
public final class LatinLanguageClassifier: Sendable {
    public static let shared: LatinLanguageClassifier? = {
        guard let url = defaultModelURL() else { return nil }
        return try? LatinLanguageClassifier(contentsOf: url)
    }()

    public let numClasses: Int
    public let numBuckets: Int
    public let minNgram: Int
    public let maxNgram: Int
    public let wordWeight: Float
    public let bigramWeight: Float

    private let bucketMask: UInt32
    private let biases: [Float]
    private let scales: [Float]
    private let weights: [Int8]

    public enum LoadError: Error {
        case invalidHeader
        case unsupportedVersion(UInt32)
        case invalidShape
        case truncatedFile
    }

    public static func defaultModelURL() -> URL? {
        if let mainURL = Bundle.main.url(forResource: "latin_lid_model", withExtension: "bin") {
            return mainURL
        }
        #if SWIFT_PACKAGE
        return Bundle.module.url(forResource: "latin_lid_model", withExtension: "bin")
        #else
        return nil
        #endif
    }

    public convenience init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        try self.init(data: data)
    }

    public init(data: Data) throws {
        guard data.count >= 32 else { throw LoadError.invalidHeader }
        guard data[0] == 0x4C, data[1] == 0x49, data[2] == 0x44, data[3] == 0x31 else {
            throw LoadError.invalidHeader
        }

        func readUInt32(_ offset: Int) -> UInt32 {
            var value: UInt32 = 0
            _ = withUnsafeMutableBytes(of: &value) { dst in
                data.copyBytes(to: dst, from: offset ..< (offset + 4))
            }
            return UInt32(littleEndian: value)
        }

        func readFloat32(_ offset: Int) -> Float {
            Float(bitPattern: readUInt32(offset))
        }

        let version = readUInt32(4)
        guard version == 1 else { throw LoadError.unsupportedVersion(version) }

        let numClasses = Int(readUInt32(8))
        let numBuckets = Int(readUInt32(12))
        let minNgram = Int(readUInt32(16))
        let maxNgram = Int(readUInt32(20))
        let wordWeightX100 = readUInt32(24)
        let bigramWeightX100 = readUInt32(28)

        guard numClasses == LatinLanguageClass.allCases.count,
              numBuckets > 0,
              (numBuckets & (numBuckets - 1)) == 0,
              minNgram >= 1,
              maxNgram >= minNgram else {
            throw LoadError.invalidShape
        }

        let metadataBytes = numClasses * 8
        let weightBytes = numBuckets * numClasses
        let expectedSize = 32 + metadataBytes + weightBytes
        guard data.count >= expectedSize else { throw LoadError.truncatedFile }

        var biases = [Float](repeating: 0, count: numClasses)
        var scales = [Float](repeating: 0, count: numClasses)
        for c in 0 ..< numClasses {
            biases[c] = readFloat32(32 + c * 4)
            scales[c] = readFloat32(32 + numClasses * 4 + c * 4)
        }

        let weightStart = 32 + metadataBytes
        var weights = [Int8](repeating: 0, count: weightBytes)
        _ = weights.withUnsafeMutableBytes { dst in
            data.copyBytes(to: dst, from: weightStart ..< (weightStart + weightBytes))
        }

        self.numClasses = numClasses
        self.numBuckets = numBuckets
        self.bucketMask = UInt32(numBuckets - 1)
        self.minNgram = minNgram
        self.maxNgram = maxNgram
        self.wordWeight = Float(wordWeightX100) / 100.0
        self.bigramWeight = Float(bigramWeightX100) / 100.0
        self.biases = biases
        self.scales = scales
        self.weights = weights
    }

    public func predict(_ text: String) -> LatinLanguagePrediction? {
        let tokens = Self.extractNormalizedASCIITokens(text)
        guard !tokens.isEmpty else { return nil }
        return predict(normalizedTokens: tokens)
    }

    func predict(normalizedTokens tokens: [[UInt8]]) -> LatinLanguagePrediction? {
        guard !tokens.isEmpty else { return nil }

        // Accumulate signed hashed features into a compact bucket map.
        var features: [Int: Float] = [:]
        features.reserveCapacity(min(256, tokens.count * 24))
        let mask = bucketMask

        @inline(__always)
        func accumulate(_ hash: UInt32, weight: Float) {
            let bucket = Int(hash & mask)
            let signedWeight: Float = (hash >> 31) == 0 ? weight : -weight
            features[bucket, default: 0] += signedWeight
        }

        var padded: [UInt8] = []
        padded.reserveCapacity(32)

        for tok in tokens {
            // Word unigram: "w:" + tok
            accumulate(Self.fnv1a32Mixed(prefix0: 0x77, prefix1: 0x3A, bytes: tok), weight: wordWeight)

            // Word-bounded char n-grams: "c:" + slice of (" " + tok + " ")
            padded.removeAll(keepingCapacity: true)
            padded.append(0x20)
            padded.append(contentsOf: tok)
            padded.append(0x20)
            let plen = padded.count
            let upperN = min(maxNgram, plen)
            if minNgram <= upperN {
                for n in minNgram ... upperN {
                    let limit = plen - n
                    for i in 0 ... limit {
                        let h = Self.fnv1a32MixedSlice(prefix0: 0x63, prefix1: 0x3A, buffer: padded, start: i, count: n)
                        accumulate(h, weight: 1.0)
                    }
                }
            }
        }

        // Word bigrams: "b:" + tok[i] + " " + tok[i+1]
        if tokens.count >= 2 {
            for i in 0 ..< (tokens.count - 1) {
                let h = Self.fnv1a32MixedBigram(first: tokens[i], second: tokens[i + 1])
                accumulate(h, weight: bigramWeight)
            }
        }

        var normSq: Float = 0
        for value in features.values {
            normSq += value * value
        }
        guard normSq > 0 else { return nil }
        let invNorm = 1.0 / sqrtf(normSq)

        // Bucket-major dot product across all 5 classes in one cache-local pass.
        var l0 = biases[0]
        var l1 = biases[1]
        var l2 = biases[2]
        var l3 = biases[3]
        var l4 = biases[4]
        let s0 = scales[0]
        let s1 = scales[1]
        let s2 = scales[2]
        let s3 = scales[3]
        let s4 = scales[4]

        weights.withUnsafeBufferPointer { wBuf in
            for (bucket, rawVal) in features {
                if fabsf(rawVal) <= 1e-12 { continue }
                let val = rawVal * invNorm
                let base = bucket * 5
                l0 += val * (Float(wBuf[base]) * s0)
                l1 += val * (Float(wBuf[base + 1]) * s1)
                l2 += val * (Float(wBuf[base + 2]) * s2)
                l3 += val * (Float(wBuf[base + 3]) * s3)
                l4 += val * (Float(wBuf[base + 4]) * s4)
            }
        }

        let maxLogit = max(l0, max(l1, max(l2, max(l3, l4))))
        let e0 = expf(l0 - maxLogit)
        let e1 = expf(l1 - maxLogit)
        let e2 = expf(l2 - maxLogit)
        let e3 = expf(l3 - maxLogit)
        let e4 = expf(l4 - maxLogit)
        let sumExp = e0 + e1 + e2 + e3 + e4

        let probs = [e0 / sumExp, e1 / sumExp, e2 / sumExp, e3 / sumExp, e4 / sumExp]

        var bestIdx = 0
        var bestVal = probs[0]
        var secondVal: Float = 0
        for i in 1 ..< 5 {
            let p = probs[i]
            if p > bestVal {
                secondVal = bestVal
                bestVal = p
                bestIdx = i
            } else if p > secondVal {
                secondVal = p
            }
        }

        return LatinLanguagePrediction(
            topClass: LatinLanguageClass(rawValue: bestIdx) ?? .english,
            confidence: bestVal,
            secondBestConfidence: secondVal,
            englishProbability: probs[LatinLanguageClass.english.rawValue],
            probabilities: probs
        )
    }

    public static func extractNormalizedASCIITokens(_ text: String) -> [[UInt8]] {
        var tokens: [[UInt8]] = []
        tokens.reserveCapacity(8)
        var current: [UInt8] = []
        current.reserveCapacity(16)
        var hasLetter = false

        @inline(__always)
        func flush() {
            if !current.isEmpty {
                if hasLetter {
                    tokens.append(current)
                }
                current.removeAll(keepingCapacity: true)
                hasLetter = false
            }
        }

        // Fast path for pure ASCII (avoids Foundation NSString bridging for NFD decomposition).
        var isPureASCII = true
        for b in text.utf8 {
            if b >= 0x80 {
                isPureASCII = false
                break
            }
        }

        if isPureASCII {
            for b in text.utf8 {
                if b >= 0x61 && b <= 0x7A {
                    current.append(b)
                    hasLetter = true
                } else if b >= 0x41 && b <= 0x5A {
                    current.append(b + 32)
                    hasLetter = true
                } else if b >= 0x30 && b <= 0x39 {
                    current.append(b)
                } else if b == 0x27 || b == 0x60 {
                    continue
                } else {
                    flush()
                }
            }
            flush()
            return tokens
        }

        let prepared = text
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
            .lowercased()
            .decomposedStringWithCanonicalMapping

        for scalar in prepared.unicodeScalars {
            let v = scalar.value
            // Drop combining nonspacing marks (Unicode category Mn)
            if v >= 0x0300 && scalar.properties.generalCategory == .nonspacingMark {
                continue
            }
            // Strip apostrophes / backticks matching Python preprocessing
            if v == 0x27 || v == 0x2019 || v == 0x60 {
                continue
            }
            if v >= 0x61 && v <= 0x7A {
                current.append(UInt8(v))
                hasLetter = true
            } else if v >= 0x30 && v <= 0x39 {
                current.append(UInt8(v))
            } else {
                flush()
            }
        }
        flush()
        return tokens
    }

    @inline(__always)
    private static func finishHash(_ hIn: UInt32) -> UInt32 {
        var h = hIn
        h ^= h >> 16
        h = h &* 0x85EBCA6B
        h ^= h >> 13
        h = h &* 0xC2B2AE35
        h ^= h >> 16
        return h
    }

    @inline(__always)
    private static func fnv1a32Mixed(prefix0: UInt8, prefix1: UInt8, bytes: [UInt8]) -> UInt32 {
        var h: UInt32 = 0x811C9DC5
        h ^= UInt32(prefix0); h = h &* 0x01000193
        h ^= UInt32(prefix1); h = h &* 0x01000193
        for b in bytes {
            h ^= UInt32(b)
            h = h &* 0x01000193
        }
        return finishHash(h)
    }

    @inline(__always)
    private static func fnv1a32MixedSlice(prefix0: UInt8, prefix1: UInt8, buffer: [UInt8], start: Int, count: Int) -> UInt32 {
        var h: UInt32 = 0x811C9DC5
        h ^= UInt32(prefix0); h = h &* 0x01000193
        h ^= UInt32(prefix1); h = h &* 0x01000193
        let end = start + count
        for i in start ..< end {
            h ^= UInt32(buffer[i])
            h = h &* 0x01000193
        }
        return finishHash(h)
    }

    @inline(__always)
    private static func fnv1a32MixedBigram(first: [UInt8], second: [UInt8]) -> UInt32 {
        var h: UInt32 = 0x811C9DC5
        h ^= 0x62; h = h &* 0x01000193 // 'b'
        h ^= 0x3A; h = h &* 0x01000193 // ':'
        for b in first {
            h ^= UInt32(b)
            h = h &* 0x01000193
        }
        h ^= 0x20; h = h &* 0x01000193 // ' '
        for b in second {
            h ^= UInt32(b)
            h = h &* 0x01000193
        }
        return finishHash(h)
    }
}
