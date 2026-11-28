import Foundation
import InGameTranslateCore

public enum OllamaHealthStatus: Equatable, Sendable {
    case unknown
    case checking
    case connected(models: [String])
    case unreachable(String)

    public var label: String {
        switch self {
        case .unknown: return "Not checked"
        case .checking: return "Checking…"
        case .connected(let models):
            return models.isEmpty ? "Connected (no models pulled)" : "Connected (\(models.count) model\(models.count == 1 ? "" : "s"))"
        case .unreachable(let reason):
            return "Offline (\(reason))"
        }
    }
}

/// Optional 100% local Ollama translator (`http://127.0.0.1:11434`) for languages Apple doesn't ship
/// (Tagalog/Filipino, Malay) and League-slang-aware SEA chat translation.
public final class OllamaTranslator: Sendable {
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        self.session = URLSession(configuration: config)
    }

    public func checkHealth(baseURL: String) async -> OllamaHealthStatus {
        guard let url = makeURL(baseURL: baseURL, path: "/api/tags") else {
            return .unreachable("Invalid URL")
        }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return .unreachable("Bad status")
            }
            struct TagsResponse: Decodable {
                struct Model: Decodable { let name: String }
                let models: [Model]?
            }
            let decoded = try JSONDecoder().decode(TagsResponse.self, from: data)
            let names = (decoded.models ?? []).map(\.name)
            return .connected(models: names)
        } catch {
            return .unreachable("Start Ollama locally")
        }
    }

    public func translate(
        _ text: String,
        from source: SEALanguage,
        baseURL: String,
        model: String
    ) async throws -> String {
        guard let url = makeURL(baseURL: baseURL, path: "/api/chat") else {
            throw LocalTranslationError.translationFailed("Invalid Ollama URL")
        }

        struct ChatMessagePayload: Encodable {
            let role: String
            let content: String
        }
        struct ChatOptions: Encodable {
            let temperature: Double
            let num_predict: Int
        }
        struct ChatRequest: Encodable {
            let model: String
            let messages: [ChatMessagePayload]
            let stream: Bool
            let options: ChatOptions
        }
        struct ChatResponse: Decodable {
            struct Msg: Decodable { let content: String }
            let message: Msg?
            let error: String?
        }

        let payload = ChatRequest(
            model: model.trimmingCharacters(in: .whitespacesAndNewlines),
            messages: [
                ChatMessagePayload(
                    role: "system",
                    content: """
                    You are a real-time League of Legends in-game chat translator.
                    Translate \(source.displayName) (including slang, profanity, abbreviations, and mixed English) into concise natural English.
                    Keep League terms natural (mid, bot, top, jg, baron, drake, flash, ult, gank, feed, ward).
                    Output ONLY the English translation with no quotes or explanation.
                    """
                ),
                ChatMessagePayload(role: "user", content: text)
            ],
            stream: false,
            options: ChatOptions(temperature: 0.1, num_predict: 80)
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw LocalTranslationError.translationFailed("No response from Ollama")
        }

        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        if let err = decoded.error {
            throw LocalTranslationError.translationFailed("Ollama: \(err)")
        }
        guard (200...299).contains(http.statusCode),
              let content = decoded.message?.content
        else {
            throw LocalTranslationError.translationFailed("Ollama HTTP \(http.statusCode)")
        }

        var cleaned = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("\"") && cleaned.hasSuffix("\"") && cleaned.count >= 2 {
            cleaned = String(cleaned.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let firstLine = cleaned.components(separatedBy: .newlines).first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            cleaned = firstLine.trimmingCharacters(in: .whitespaces)
        }
        return cleaned
    }

    private func makeURL(baseURL: String, path: String) -> URL? {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: trimmed + path)
    }
}
