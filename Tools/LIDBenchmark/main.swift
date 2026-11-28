import Foundation
import InGameTranslateCore

struct EvalSample {
    let label: String // "en", "tl", "id", "ms", "vi"
    let text: String
}

let classes = ["en", "tl", "id", "ms", "vi"]
let classIndex: [String: Int] = ["en": 0, "tl": 1, "id": 2, "ms": 3, "vi": 4]

func loadTSV(_ path: String, hasCategory: Bool) -> [EvalSample] {
    guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
        fputs("Failed to read \(path)\n", stderr)
        return []
    }
    var rows: [EvalSample] = []
    for (idx, line) in content.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
        if idx == 0 && line.hasPrefix("label\t") { continue }
        let parts = line.split(separator: "\t", maxSplits: hasCategory ? 2 : 1, omittingEmptySubsequences: false)
        if hasCategory && parts.count == 3 {
            rows.append(EvalSample(label: String(parts[0]), text: String(parts[2])))
        } else if !hasCategory && parts.count == 2 {
            rows.append(EvalSample(label: String(parts[0]), text: String(parts[1])))
        }
    }
    return rows
}

func mapResult(_ res: DetectedLanguageResult) -> String {
    switch res {
    case .english: return "en"
    case .unknown: return "unk"
    case .sea(let lang):
        switch lang {
        case .tagalog: return "tl"
        case .indonesian: return "id"
        case .malay: return "ms"
        case .vietnamese: return "vi"
        default: return lang.rawValue
        }
    }
}

func evaluateAccuracy(name: String, datasetName: String, samples: [EvalSample], detect: (String) -> DetectedLanguageResult, printErrors: Bool = false) {
    var exactCorrect = 0
    var enTotal = 0
    var enFalsePosSEA = 0
    var seaTotal = 0
    var seaDropped = 0 // SEA misclassified as en or unknown
    var seaMisroutedLang = 0 // SEA detected as another SEA lang

    var tp = [Int](repeating: 0, count: 5)
    var fp = [Int](repeating: 0, count: 5)
    var fn = [Int](repeating: 0, count: 5)
    var errors: [(String, String, String)] = []

    for s in samples {
        let pred = mapResult(detect(s.text))
        let trueIdx = classIndex[s.label] ?? -1
        let predIdx = classIndex[pred] ?? -1

        if pred == s.label {
            exactCorrect += 1
        } else if printErrors {
            errors.append((s.label, pred, s.text))
        }

        if trueIdx >= 0 {
            if predIdx == trueIdx {
                tp[trueIdx] += 1
            } else {
                fn[trueIdx] += 1
                if predIdx >= 0 {
                    fp[predIdx] += 1
                }
            }
        }

        if s.label == "en" {
            enTotal += 1
            if pred != "en" && pred != "unk" {
                enFalsePosSEA += 1
            }
        } else {
            seaTotal += 1
            if pred == "en" || pred == "unk" {
                seaDropped += 1
            } else if pred != s.label {
                seaMisroutedLang += 1
            }
        }
    }

    var macroF1 = 0.0
    var perClassParts: [String] = []
    for i in 0 ..< 5 {
        let p = (tp[i] + fp[i]) > 0 ? Double(tp[i]) / Double(tp[i] + fp[i]) : 0.0
        let r = (tp[i] + fn[i]) > 0 ? Double(tp[i]) / Double(tp[i] + fn[i]) : 0.0
        let f1 = (p + r) > 0 ? 2 * p * r / (p + r) : 0.0
        macroF1 += f1
        perClassParts.append(String(format: "%@=%.3f(R=%.3f)", classes[i], f1, r))
    }
    macroF1 /= 5.0

    let exactAcc = Double(exactCorrect) / Double(max(1, samples.count)) * 100.0
    let enFPR = Double(enFalsePosSEA) / Double(max(1, enTotal)) * 100.0
    let seaMiss = Double(seaDropped) / Double(max(1, seaTotal)) * 100.0
    let routingAcc = Double(samples.count - enFalsePosSEA - seaDropped) / Double(max(1, samples.count)) * 100.0

    print("[\(datasetName)] \(name)")
    print(String(format: "  5-class acc: %.2f%% (%d/%d) | macro-F1: %.4f", exactAcc, exactCorrect, samples.count, macroF1))
    print(String(format: "  Binary SEA-vs-EN routing acc: %.2f%% | EN false-pos: %.2f%% (%d/%d) | SEA dropped: %.2f%% (%d/%d) | SEA wrong-lang: %d",
                 routingAcc, enFPR, enFalsePosSEA, enTotal, seaMiss, seaDropped, seaTotal, seaMisroutedLang))
    print("  Per-class F1(Recall): " + perClassParts.joined(separator: "  "))

    if printErrors && !errors.isEmpty {
        print("  Errors (\(errors.count)):")
        for (t, p, txt) in errors {
            print("    true=\(t) pred=\(p) | \(txt)")
        }
    }
}

func checksum(_ res: DetectedLanguageResult) -> Int {
    switch res {
    case .english: return 1
    case .unknown: return 2
    case .sea(let l):
        switch l {
        case .tagalog: return 3
        case .indonesian: return 5
        case .malay: return 7
        case .vietnamese: return 11
        default: return 13
        }
    }
}

func median(_ values: [Double]) -> Double {
    let s = values.sorted()
    let mid = s.count / 2
    return s.count % 2 == 0 ? (s[mid - 1] + s[mid]) / 2.0 : s[mid]
}

// --- Main ---
let modelURL = URL(fileURLWithPath: "Sources/InGameTranslateCore/Resources/latin_lid_model.bin")
guard let classifier = try? LatinLanguageClassifier(contentsOf: modelURL) else {
    fputs("Error: could not load \(modelURL.path)\n", stderr)
    exit(1)
}

let legacy = LegacyHeuristicDetector()
let decisionModel = SEALanguageDetector(latinClassifier: classifier)

let lolEval = loadTSV("scripts/eval_lol_chat.tsv", hasCategory: true)
let tatoebaShort = loadTSV("/tmp/lid_data/heldout_tatoeba_short.tsv", hasCategory: false)
let tatoebaFull = loadTSV("/tmp/lid_data/heldout_tatoeba_full.tsv", hasCategory: false)

print("=== ACCURACY BENCHMARK (Old Heuristic+NLLanguageRecognizer vs New Type 1 Decision Model) ===")
evaluateAccuracy(name: "Legacy (9f0167f)", datasetName: "LoL Chat Eval 150", samples: lolEval, detect: { legacy.detect($0) }, printErrors: true)
evaluateAccuracy(name: "Type 1 Model", datasetName: "LoL Chat Eval 150", samples: lolEval, detect: { decisionModel.detect($0) }, printErrors: true)

if !tatoebaShort.isEmpty {
    evaluateAccuracy(name: "Legacy (9f0167f)", datasetName: "Tatoeba Short 5000", samples: tatoebaShort, detect: { legacy.detect($0) })
    evaluateAccuracy(name: "Type 1 Model", datasetName: "Tatoeba Short 5000", samples: tatoebaShort, detect: { decisionModel.detect($0) })
}
if !tatoebaFull.isEmpty {
    evaluateAccuracy(name: "Legacy (9f0167f)", datasetName: "Tatoeba Full 7101", samples: tatoebaFull, detect: { legacy.detect($0) })
    evaluateAccuracy(name: "Type 1 Model", datasetName: "Tatoeba Full 7101", samples: tatoebaFull, detect: { decisionModel.detect($0) })
}

// --- Latency Benchmark (alternating A/B, 7 runs per side, Release build) ---
print("\n=== LATENCY BENCHMARK (7 interleaved A/B runs, Release build) ===")

// Cold load timing for binary model (5 runs)
var loadTimesMs: [Double] = []
for _ in 0 ..< 5 {
    let t0 = ContinuousClock.now
    let loaded = try! LatinLanguageClassifier(contentsOf: modelURL)
    let dt = t0.duration(to: .now)
    let ms = Double(dt.components.seconds) * 1000.0 + Double(dt.components.attoseconds) / 1e15
    loadTimesMs.append(ms)
    precondition(loaded.numBuckets == 65536)
}
print(String(format: "Model cold load (320 KB Int8 binary, 5 runs): median %.3f ms (range %.3f..%.3f ms)",
             median(loadTimesMs), loadTimesMs.min()!, loadTimesMs.max()!))

let latencyCorpus = lolEval + tatoebaShort // 5,150 realistic short Latin lines per run
print("Latency corpus size per run: \(latencyCorpus.count) short Latin lines")

// Warmup pass on both sides
var warmA = 0
var warmB = 0
for s in latencyCorpus.prefix(200) {
    warmA &+= checksum(legacy.detect(s.text))
    warmB &+= checksum(decisionModel.detect(s.text))
}

let runs = 7
var timesA: [Double] = []
var timesB: [Double] = []
var checkA = 0
var checkB = 0

for r in 0 ..< runs {
    let t0A = ContinuousClock.now
    var sumA = 0
    for s in latencyCorpus {
        sumA &+= checksum(legacy.detect(s.text))
    }
    let dtA = t0A.duration(to: .now)
    let msA = Double(dtA.components.seconds) * 1000.0 + Double(dtA.components.attoseconds) / 1e15
    timesA.append(msA)
    checkA = sumA

    let t0B = ContinuousClock.now
    var sumB = 0
    for s in latencyCorpus {
        sumB &+= checksum(decisionModel.detect(s.text))
    }
    let dtB = t0B.duration(to: .now)
    let msB = Double(dtB.components.seconds) * 1000.0 + Double(dtB.components.attoseconds) / 1e15
    timesB.append(msB)
    checkB = sumB

    print(String(format: "  Run %d: Legacy=%.2f ms (%.1f us/line) | Type1=%.2f ms (%.1f us/line)",
                 r + 1, msA, msA * 1000.0 / Double(latencyCorpus.count),
                 msB, msB * 1000.0 / Double(latencyCorpus.count)))
}

let medA = median(timesA)
let medB = median(timesB)
let usA = medA * 1000.0 / Double(latencyCorpus.count)
let usB = medB * 1000.0 / Double(latencyCorpus.count)
let speedup = medA / medB

print(String(format: "Legacy (9f0167f): median %.2f ms (range %.2f..%.2f ms) -> %.2f us/line (%.0f lines/s) [checksum=%d, warm=%d]",
             medA, timesA.min()!, timesA.max()!, usA, Double(latencyCorpus.count) / (medA / 1000.0), checkA, warmA))
print(String(format: "Type 1 Model:     median %.2f ms (range %.2f..%.2f ms) -> %.2f us/line (%.0f lines/s) [checksum=%d, warm=%d]",
             medB, timesB.min()!, timesB.max()!, usB, Double(latencyCorpus.count) / (medB / 1000.0), checkB, warmB))
print(String(format: "Latency delta: %.2fx (%.2f us/line vs %.2f us/line; %.4f%% of 214 ms MLX warm translation)",
             speedup, usB, usA, (usB / 214_000.0) * 100.0))

// Separate non-reported limiter breakdown (tokenization vs full classify)
let tTok0 = ContinuousClock.now
var tokCount = 0
for s in latencyCorpus {
    tokCount &+= LatinLanguageClassifier.extractNormalizedASCIITokens(s.text).count
}
let dtTok = tTok0.duration(to: .now)
let tokMs = Double(dtTok.components.seconds) * 1000.0 + Double(dtTok.components.attoseconds) / 1e15
print(String(format: "Limiter breakdown (Type 1): tokenize=%.2f ms (%.0f%%), hash+dot+softmax=%.2f ms (%.0f%%) [tokens=%d]",
             tokMs, (tokMs / medB) * 100.0, max(0, medB - tokMs), max(0, (medB - tokMs) / medB) * 100.0, tokCount))
