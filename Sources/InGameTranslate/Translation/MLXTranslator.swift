import Darwin
import Foundation
import InGameTranslateCore
import os

public enum MLXModelPreset: String, CaseIterable, Identifiable, Sendable {
    case hymt18B = "mlx-community/HY-MT1.5-1.8B-4bit"
    case qwen25_3B = "mlx-community/Qwen2.5-3B-Instruct-4bit"
    case translateGemma4B = "mlx-community/translategemma-4b-it-4bit"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .hymt18B: return "HY-MT1.5 1.8B (4-bit · ~1.0 GB · Fastest)"
        case .qwen25_3B: return "Qwen2.5 3B (4-bit · ~1.8 GB · Best Slang & Taglish)"
        case .translateGemma4B: return "TranslateGemma 4B (4-bit · ~2.2 GB · High Accuracy)"
        }
    }
}

public enum MLXStatus: Equatable, Sendable {
    case checking
    case ready(modelID: String, cached: Bool)
    case notInstalled
    case error(String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .checking:
            return "Checking…"
        case .ready(let modelID, let cached):
            let short = modelID.split(separator: "/").last.map(String.init) ?? modelID
            return cached ? "Ready (\(short))" : "Will download \(short) on first use"
        case .notInstalled:
            return "Not installed (run scripts/setup_mlx.sh)"
        case .error(let reason):
            return "Error (\(reason))"
        }
    }
}

private enum WorkerRequest: Encodable {
    case status(model: String)
    case translate(
        model: String,
        fromName: String,
        fromCode: String,
        text: String,
        preNormalizedText: String?,
        terms: [TermHint],
        context: [String]
    )
    case quit

    private enum CodingKeys: String, CodingKey {
        case op
        case model
        case fromName = "from_name"
        case fromCode = "from_code"
        case text
        case preNormalizedText = "pre_text"
        case terms
        case context
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .status(let model):
            try container.encode("status", forKey: .op)
            try container.encode(model, forKey: .model)
        case .translate(let model, let fromName, let fromCode, let text, let preText, let terms, let context):
            try container.encode("translate", forKey: .op)
            try container.encode(model, forKey: .model)
            try container.encode(fromName, forKey: .fromName)
            try container.encode(fromCode, forKey: .fromCode)
            try container.encode(text, forKey: .text)
            if let preText, preText != text {
                try container.encode(preText, forKey: .preNormalizedText)
            }
            if !terms.isEmpty {
                try container.encode(terms, forKey: .terms)
            }
            if !context.isEmpty {
                try container.encode(context, forKey: .context)
            }
        case .quit:
            try container.encode("quit", forKey: .op)
        }
    }
}

private struct WorkerResponse: Decodable {
    let ok: Bool
    let cached: Bool?
    let translation: String?
    let error: String?
}

private final class ActiveProcessBox: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<Process?>(initialState: nil)

    func set(_ process: Process?) {
        lock.withLock { $0 = process }
    }

    func terminateImmediately() {
        let proc = lock.withLock { current -> Process? in
            let existing = current
            current = nil
            return existing
        }
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }
}

/// Manages a lightweight, lazy-loaded persistent local Apple MLX (`mlx-lm`) translation worker
/// running directly on Apple Silicon unified memory with serialized JSON-lines IPC.
public actor MLXTranslator {
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let processBox = ActiveProcessBox()

    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutHandle: FileHandle?
    private var readBuffer = Data()
    private var isRequestInFlight = false
    private var requestWaiters: [CheckedContinuation<Void, Never>] = []

    public init() {}

    public func checkStatus(modelID: String) async -> MLXStatus {
        guard let pythonURL = Self.resolvePythonURL(),
              let workerURL = Self.resolveWorkerScriptURL()
        else {
            return .notInstalled
        }

        await acquireTurn()
        defer { releaseTurn() }

        do {
            try ensureWorkerRunning(pythonURL: pythonURL, workerURL: workerURL)
            let response = try await sendCommand(.status(model: modelID))
            if response.ok {
                return .ready(modelID: modelID, cached: response.cached ?? false)
            }
            return .error(response.error ?? "Unexpected response")
        } catch {
            tearDownWorker()
            return .error(error.localizedDescription)
        }
    }

    public func translate(
        _ text: String,
        from source: SEALanguage,
        modelID: String,
        preNormalizedText: String? = nil,
        terms: [TermHint] = [],
        context: [String] = []
    ) async throws -> String {
        guard let pythonURL = Self.resolvePythonURL(),
              let workerURL = Self.resolveWorkerScriptURL()
        else {
            throw LocalTranslationError.translationFailed("MLX venv not installed (run scripts/setup_mlx.sh)")
        }

        await acquireTurn()
        defer { releaseTurn() }

        do {
            try ensureWorkerRunning(pythonURL: pythonURL, workerURL: workerURL)
            let response = try await sendCommand(
                .translate(
                    model: modelID,
                    fromName: source.displayName,
                    fromCode: source.localeIdentifier ?? "tl",
                    text: text,
                    preNormalizedText: preNormalizedText,
                    terms: terms,
                    context: context
                )
            )
            if response.ok, let translated = response.translation {
                return translated.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            throw LocalTranslationError.translationFailed(response.error ?? "MLX translation failed")
        } catch {
            tearDownWorker()
            throw error
        }
    }

    public func shutdown() async {
        await acquireTurn()
        defer { releaseTurn() }
        tearDownWorker()
    }

    /// Synchronously terminates the Python worker during `applicationWillTerminate` so the child is never orphaned.
    public nonisolated func terminateImmediately() {
        processBox.terminateImmediately()
    }

    private func acquireTurn() async {
        if !isRequestInFlight {
            isRequestInFlight = true
            return
        }
        await withCheckedContinuation { continuation in
            requestWaiters.append(continuation)
        }
    }

    private func releaseTurn() {
        if !requestWaiters.isEmpty {
            let next = requestWaiters.removeFirst()
            next.resume()
        } else {
            isRequestInFlight = false
        }
    }

    private func tearDownWorker() {
        if let proc = process, proc.isRunning {
            if let handle = stdinHandle, var quitData = try? encoder.encode(WorkerRequest.quit) {
                quitData.append(0x0A)
                try? handle.write(contentsOf: quitData)
            }
            proc.terminate()
        }
        processBox.set(nil)
        try? stdinHandle?.close()
        try? stdoutHandle?.close()
        process = nil
        stdinHandle = nil
        stdoutHandle = nil
        readBuffer.removeAll()
    }

    private func ensureWorkerRunning(pythonURL: URL, workerURL: URL) throws {
        if let proc = process, proc.isRunning {
            return
        }
        tearDownWorker()

        let proc = Process()
        proc.executableURL = pythonURL
        proc.arguments = ["-u", workerURL.path]

        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        var env = ProcessInfo.processInfo.environment
        env["PYTHONUNBUFFERED"] = "1"
        env["PYTHONIOENCODING"] = "utf-8"
        env["TOKENIZERS_PARALLELISM"] = "false"
        proc.environment = env

        try proc.run()

        self.process = proc
        self.processBox.set(proc)
        self.stdinHandle = inPipe.fileHandleForWriting
        self.stdoutHandle = outPipe.fileHandleForReading
        self.readBuffer.removeAll()
    }

    private func sendCommand(_ request: WorkerRequest) async throws -> WorkerResponse {
        guard let stdinHandle, let stdoutHandle else {
            throw LocalTranslationError.translationFailed("MLX worker pipe closed")
        }

        var data = try encoder.encode(request)
        data.append(0x0A)
        try stdinHandle.write(contentsOf: data)

        let fd = stdoutHandle.fileDescriptor
        let initialBuffer = self.readBuffer
        let (lineData, remainingBuffer) = try await Self.readLine(from: fd, existingBuffer: initialBuffer)
        self.readBuffer = remainingBuffer

        return try decoder.decode(WorkerResponse.self, from: lineData)
    }

    private static func readLine(from fd: Int32, existingBuffer: Data) async throws -> (Data, Data) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var buffer = existingBuffer
                var chunk = [UInt8](repeating: 0, count: 4096)

                while true {
                    if let newlineIdx = buffer.firstIndex(of: 0x0A) {
                        let lineData = Data(buffer.prefix(upTo: newlineIdx))
                        buffer.removeSubrange(...newlineIdx)
                        continuation.resume(returning: (lineData, buffer))
                        return
                    }

                    let bytesRead = Darwin.read(fd, &chunk, chunk.count)
                    if bytesRead > 0 {
                        buffer.append(contentsOf: chunk[0..<bytesRead])
                    } else if bytesRead == 0 {
                        continuation.resume(throwing: LocalTranslationError.translationFailed("MLX worker exited unexpectedly"))
                        return
                    } else {
                        if errno == EINTR { continue }
                        continuation.resume(throwing: LocalTranslationError.translationFailed("MLX pipe read error (\(errno))"))
                        return
                    }
                }
            }
        }
    }

    public static func resolvePythonURL() -> URL? {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let candidates: [URL?] = [
            appSupport?.appendingPathComponent("InGameTranslate/mlx-venv/bin/python"),
            appSupport?.appendingPathComponent("InGameTranslate/mlx-venv/bin/python3")
        ]
        for candidate in candidates.compactMap({ $0 }) {
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    public static func resolveWorkerScriptURL() -> URL? {
        let fm = FileManager.default
        if let bundled = Bundle.main.url(forResource: "mlx_worker", withExtension: "py"),
           fm.fileExists(atPath: bundled.path) {
            return bundled
        }
        let devPath = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/mlx_worker.py")
        if fm.fileExists(atPath: devPath.path) {
            return devPath
        }
        return nil
    }
}
