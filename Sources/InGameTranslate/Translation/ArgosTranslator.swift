import Darwin
import Foundation
import InGameTranslateCore

public enum ArgosStatus: Equatable, Sendable {
    case checking
    case ready(installedCodes: Set<String>)
    case notInstalled
    case error(String)

    public var installedCodes: Set<String> {
        if case .ready(let codes) = self { return codes }
        return []
    }

    public func supports(_ language: SEALanguage) -> Bool {
        guard let code = language.argosCode else { return false }
        return installedCodes.contains(code)
    }

    public var label: String {
        switch self {
        case .checking:
            return "Checking…"
        case .ready(let codes):
            if codes.isEmpty {
                return "Installed (no models downloaded)"
            }
            return "Ready (\(codes.sorted().map { $0.uppercased() }.joined(separator: ", ")))"
        case .notInstalled:
            return "Not installed"
        case .error(let reason):
            return "Error (\(reason))"
        }
    }
}

public extension SEALanguage {
    var argosCode: String? {
        switch self {
        case .tagalog: return "tl"
        case .malay: return "ms"
        case .indonesian: return "id"
        case .vietnamese: return "vi"
        case .thai: return "th"
        case .chineseSimplified: return "zh"
        case .chineseTraditional: return "zt"
        case .korean: return "ko"
        case .auto: return nil
        }
    }
}

/// Manages a lightweight persistent local Python worker running offline Argos Translate (CPU-only NMT, no LLM).
public actor ArgosTranslator {
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutHandle: FileHandle?
    private var readBuffer = Data()
    private var cachedInstalledCodes: Set<String> = []

    public init() {}

    public func checkStatus() async -> ArgosStatus {
        guard let pythonURL = Self.resolvePythonURL(),
              let workerURL = Self.resolveWorkerScriptURL()
        else {
            cachedInstalledCodes = []
            return .notInstalled
        }

        do {
            try ensureWorkerRunning(pythonURL: pythonURL, workerURL: workerURL)
            let response = try await sendCommand(["op": "status"])
            if response["ok"] as? Bool == true,
               let codes = response["installed"] as? [String] {
                let set = Set(codes)
                cachedInstalledCodes = set
                return .ready(installedCodes: set)
            }
            let message = (response["error"] as? String) ?? "Unexpected response"
            return .error(message)
        } catch {
            shutdown()
            return .error(error.localizedDescription)
        }
    }

    public func translate(_ text: String, from source: SEALanguage) async throws -> String {
        guard let code = source.argosCode else {
            throw LocalTranslationError.unsupportedLanguage(source)
        }
        guard let pythonURL = Self.resolvePythonURL(),
              let workerURL = Self.resolveWorkerScriptURL()
        else {
            throw LocalTranslationError.translationFailed("Argos Translate venv not installed")
        }

        try ensureWorkerRunning(pythonURL: pythonURL, workerURL: workerURL)
        let response = try await sendCommand([
            "op": "translate",
            "from": code,
            "to": "en",
            "text": text
        ])

        if response["ok"] as? Bool == true,
           let translated = response["translation"] as? String {
            return translated.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let err = (response["error"] as? String) ?? "Argos translation failed"
        throw LocalTranslationError.translationFailed(err)
    }

    public func shutdown() {
        if let proc = process, proc.isRunning {
            if let handle = stdinHandle,
               let quitData = "{\"op\":\"quit\"}\n".data(using: .utf8) {
                try? handle.write(contentsOf: quitData)
            }
            proc.terminate()
        }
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
        shutdown()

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
        proc.environment = env

        try proc.run()

        self.process = proc
        self.stdinHandle = inPipe.fileHandleForWriting
        self.stdoutHandle = outPipe.fileHandleForReading
        self.readBuffer.removeAll()
    }

    private func sendCommand(_ payload: [String: Any]) async throws -> [String: Any] {
        guard let stdinHandle, let stdoutHandle else {
            throw LocalTranslationError.translationFailed("Argos worker pipe closed")
        }

        var data = try JSONSerialization.data(withJSONObject: payload, options: [])
        data.append(0x0A) // '\n'
        try stdinHandle.write(contentsOf: data)

        // Read incrementally via POSIX read() on a background queue so we return as soon as '\n' arrives
        // (FileHandle.read(upToCount:) blocks until either count bytes or EOF!).
        let fd = stdoutHandle.fileDescriptor
        let initialBuffer = self.readBuffer
        let (lineData, remainingBuffer) = try await Self.readLine(from: fd, existingBuffer: initialBuffer)
        self.readBuffer = remainingBuffer

        guard let obj = try JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
            throw LocalTranslationError.translationFailed("Invalid JSON from Argos worker")
        }
        return obj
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
                        continuation.resume(throwing: LocalTranslationError.translationFailed("Argos worker exited unexpectedly"))
                        return
                    } else {
                        if errno == EINTR { continue }
                        continuation.resume(throwing: LocalTranslationError.translationFailed("Argos pipe read error (\(errno))"))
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
            appSupport?.appendingPathComponent("InGameTranslate/argos-venv/bin/python"),
            appSupport?.appendingPathComponent("InGameTranslate/argos-venv/bin/python3")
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
        if let bundled = Bundle.main.url(forResource: "argos_worker", withExtension: "py"),
           fm.fileExists(atPath: bundled.path) {
            return bundled
        }
        let devPath = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/argos_worker.py")
        if fm.fileExists(atPath: devPath.path) {
            return devPath
        }
        return nil
    }
}
