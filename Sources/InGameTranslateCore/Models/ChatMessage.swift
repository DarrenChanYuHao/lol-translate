import Foundation

public enum ChatChannel: String, Codable, Sendable {
    case team
    case all
    case party
    case unknown

    public var badge: String? {
        switch self {
        case .all: return "ALL"
        case .party: return "PARTY"
        case .team, .unknown: return nil
        }
    }
}

public enum MessageTranslationStatus: Equatable, Sendable {
    case translating
    case translated
    case skippedEnglish
    case packNotInstalled(SEALanguage)
    case unsupported(SEALanguage)
    case failed(String)
}

public struct ParsedChatLine: Equatable, Sendable {
    public let rawLine: String
    public let gameTimestamp: String?
    public let channel: ChatChannel
    public let sender: String?
    public let champion: String?
    public let body: String
    public let isSystemMessage: Bool

    public init(
        rawLine: String,
        gameTimestamp: String? = nil,
        channel: ChatChannel = .unknown,
        sender: String? = nil,
        champion: String? = nil,
        body: String,
        isSystemMessage: Bool = false
    ) {
        self.rawLine = rawLine
        self.gameTimestamp = gameTimestamp
        self.channel = channel
        self.sender = sender
        self.champion = champion
        self.body = body
        self.isSystemMessage = isSystemMessage
    }

    public var displaySender: String? {
        ChatMessage.formatDisplaySender(sender: sender, champion: champion)
    }
}

public struct ChatMessage: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let gameTimestamp: String?
    public let channel: ChatChannel
    public let sender: String?
    public let champion: String?
    public let originalText: String
    public var translatedText: String?
    public var detectedLanguage: SEALanguage?
    public var status: MessageTranslationStatus

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        gameTimestamp: String? = nil,
        channel: ChatChannel = .unknown,
        sender: String? = nil,
        champion: String? = nil,
        originalText: String,
        translatedText: String? = nil,
        detectedLanguage: SEALanguage? = nil,
        status: MessageTranslationStatus = .translating
    ) {
        self.id = id
        self.createdAt = createdAt
        self.gameTimestamp = gameTimestamp
        self.channel = channel
        self.sender = sender
        self.champion = champion
        self.originalText = originalText
        self.translatedText = translatedText
        self.detectedLanguage = detectedLanguage
        self.status = status
    }

    public init(
        from parsed: ParsedChatLine,
        translatedText: String? = nil,
        detectedLanguage: SEALanguage? = nil,
        status: MessageTranslationStatus = .translating
    ) {
        self.init(
            gameTimestamp: parsed.gameTimestamp,
            channel: parsed.channel,
            sender: parsed.sender,
            champion: parsed.champion,
            originalText: parsed.body,
            translatedText: translatedText,
            detectedLanguage: detectedLanguage,
            status: status
        )
    }

    public var displaySender: String? {
        Self.formatDisplaySender(sender: sender, champion: champion)
    }

    /// Returns the champion name only when it is distinct from `sender` (avoiding `"Ahri (Ahri)"`).
    public var distinctChampion: String? {
        guard let c = champion?.trimmingCharacters(in: .whitespaces), !c.isEmpty else { return nil }
        guard let s = sender?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        return s.caseInsensitiveCompare(c) == .orderedSame ? nil : c
    }

    /// Primary sender label (prefers `sender`, falling back to `champion`).
    public var primarySenderName: String? {
        if let s = sender?.trimmingCharacters(in: .whitespaces), !s.isEmpty {
            return s
        }
        if let c = champion?.trimmingCharacters(in: .whitespaces), !c.isEmpty {
            return c
        }
        return nil
    }

    public static func formatDisplaySender(sender: String?, champion: String?) -> String? {
        let cleanSender = sender?.trimmingCharacters(in: .whitespaces)
        let cleanChampion = champion?.trimmingCharacters(in: .whitespaces)
        switch (cleanSender, cleanChampion) {
        case let (s?, c?) where !s.isEmpty && !c.isEmpty:
            if s.caseInsensitiveCompare(c) == .orderedSame {
                return s
            }
            return "\(s) (\(c))"
        case let (s?, _) where !s.isEmpty:
            return s
        case let (_, c?) where !c.isEmpty:
            return c
        default:
            return nil
        }
    }
}
