import InGameTranslateCore
import SwiftUI

extension SEALanguage {
    func badgeColor(for colorScheme: ColorScheme) -> Color {
        if colorScheme == .dark {
            switch self {
            case .vietnamese: return Color(red: 1.0, green: 0.78, blue: 0.35)
            case .thai: return Color(red: 0.68, green: 0.85, blue: 1.0)
            case .indonesian: return Color(red: 1.0, green: 0.56, blue: 0.56)
            case .malay: return Color(red: 0.55, green: 0.92, blue: 0.75)
            case .tagalog: return Color(red: 0.86, green: 0.72, blue: 1.0)
            case .chineseSimplified, .chineseTraditional: return Color(red: 1.0, green: 0.67, blue: 0.45)
            case .korean: return Color(red: 0.65, green: 0.72, blue: 1.0)
            case .auto: return .gray
            }
        } else {
            switch self {
            case .vietnamese: return Color(red: 0.82, green: 0.50, blue: 0.05)
            case .thai: return Color(red: 0.14, green: 0.48, blue: 0.82)
            case .indonesian: return Color(red: 0.80, green: 0.22, blue: 0.24)
            case .malay: return Color(red: 0.12, green: 0.58, blue: 0.40)
            case .tagalog: return Color(red: 0.52, green: 0.28, blue: 0.78)
            case .chineseSimplified, .chineseTraditional: return Color(red: 0.85, green: 0.40, blue: 0.12)
            case .korean: return Color(red: 0.28, green: 0.36, blue: 0.82)
            case .auto: return .gray
            }
        }
    }
}

extension CaptureState {
    var indicatorColor: Color {
        switch self {
        case .idle: return .orange
        case .waitingForLeague: return .yellow
        case .attached: return .green
        }
    }
}

enum ChatFeedTheme {
    case darkHUD
    case adaptive
}

struct MessageTranslationText: View {
    let message: ChatMessage
    let theme: ChatFeedTheme

    var body: some View {
        switch message.status {
        case .translating:
            Text("Translating…")
                .italic()
                .foregroundStyle(theme == .darkHUD ? AnyShapeStyle(Color.white.opacity(0.6)) : AnyShapeStyle(.secondary))
        case .translated, .skippedEnglish:
            Text(message.translatedText ?? message.originalText)
                .foregroundStyle(theme == .darkHUD ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
        case .packNotInstalled(let lang):
            Text("Install \(lang.displayName) pack in Settings → SEA Languages")
                .foregroundStyle(theme == .darkHUD ? Color.yellow : Color.orange)
        case .unsupported(let lang):
            Text("\(lang.displayName) requires Apple MLX (run scripts/setup_mlx.sh)")
                .foregroundStyle(.orange)
        case .failed(let reason):
            Text("Error: \(reason)")
                .foregroundStyle(theme == .darkHUD ? Color.red.opacity(0.9) : Color.red)
        }
    }
}

struct AutoScrollingMessageList<RowContent: View>: View {
    let messages: [ChatMessage]
    let showsIndicators: Bool
    let spacing: CGFloat
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let anchorID: String
    @ViewBuilder let rowContent: (ChatMessage) -> RowContent

    private var scrollTrigger: String {
        let last = messages.last
        return "\(messages.count)|\(last?.id.uuidString ?? "")|\(last?.translatedText ?? "")"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: showsIndicators) {
                VStack(alignment: .leading, spacing: spacing) {
                    ForEach(messages) { message in
                        rowContent(message)
                            .id(message.id)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(anchorID)
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: scrollTrigger) { _, _ in
                Task { @MainActor in
                    await Task.yield()
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(anchorID, anchor: .bottom)
                    }
                }
            }
            .onAppear {
                proxy.scrollTo(anchorID, anchor: .bottom)
            }
        }
    }
}
