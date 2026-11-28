import InGameTranslateCore
import SwiftUI

enum ChatFeedTheme {
    case darkHUD
    case adaptive
}

struct MessageTranslationText: View {
    let message: ChatMessage
    let theme: ChatFeedTheme
    var hudTextColor: Color = .white

    var body: some View {
        switch message.status {
        case .translating:
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("Translating…")
                    .italic()
            }
            .foregroundStyle(theme == .darkHUD ? AnyShapeStyle(hudTextColor.opacity(0.62)) : AnyShapeStyle(.secondary))
        case .translated, .skippedEnglish:
            Text(message.translatedText ?? message.originalText)
                .foregroundStyle(theme == .darkHUD ? AnyShapeStyle(hudTextColor) : AnyShapeStyle(.primary))
        case .packNotInstalled(let lang):
            Label("Install \(lang.displayName) pack in Settings", systemImage: "arrow.down.circle")
                .foregroundStyle(theme == .darkHUD ? Color.yellow : Color.orange)
        case .unsupported(let lang):
            Label("\(lang.displayName) needs Apple MLX setup", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        case .failed(let reason):
            Label(reason, systemImage: "exclamationmark.circle")
                .foregroundStyle(theme == .darkHUD ? Color.red.opacity(0.92) : Color.red)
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
    @ViewBuilder let rowContent: (ChatMessage, Bool) -> RowContent

    private var scrollTrigger: String {
        let last = messages.last
        return "\(messages.count)|\(last?.id.uuidString ?? "")|\(last?.translatedText ?? "")"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: showsIndicators) {
                LazyVStack(alignment: .leading, spacing: spacing) {
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        rowContent(message, index < messages.count - 1)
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
                    withAnimation(.easeOut(duration: 0.16)) {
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
