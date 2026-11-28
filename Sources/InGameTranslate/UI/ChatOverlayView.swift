import InGameTranslateCore
import SwiftUI

public struct ChatOverlayView: View {
    @Bindable var coordinator: TranslationPipelineCoordinator
    let onLockOverlay: () -> Void

    public init(
        coordinator: TranslationPipelineCoordinator,
        onLockOverlay: @escaping () -> Void = {}
    ) {
        self.coordinator = coordinator
        self.onLockOverlay = onLockOverlay
    }

    private var scrollTrigger: String {
        let count = coordinator.messages.count
        let lastID = coordinator.messages.last?.id.uuidString ?? ""
        let lastTranslated = coordinator.messages.last?.translatedText ?? ""
        return "\(count)|\(lastID)|\(lastTranslated)"
    }

    public var body: some View {
        let settings = coordinator.settings

        VStack(alignment: .leading, spacing: 6) {
            if !settings.isOverlayClickThrough {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Overlay Unlocked — Drag or Resize")
                        .font(.system(size: 11, weight: .semibold))
                    Spacer()
                    Button("Lock") {
                        coordinator.toggleOverlayClickThrough()
                        onLockOverlay()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.cyan.opacity(0.28), in: RoundedRectangle(cornerRadius: 6))
            }

            if coordinator.messages.isEmpty {
                HStack(spacing: 6) {
                    Circle()
                        .fill(
                            coordinator.isCapturing
                                ? (coordinator.isWaitingForGame ? Color.yellow : Color.green)
                                : Color.orange
                        )
                        .frame(width: 7, height: 7)
                    Text(coordinator.isCapturing ? coordinator.statusMessage : "LOL Translate Paused")
                        .font(.system(size: max(11, settings.overlayFontSize - 1), weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: !settings.isOverlayClickThrough) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(coordinator.messages) { message in
                                ChatMessageRow(
                                    message: message,
                                    fontSize: settings.overlayFontSize,
                                    showOriginal: settings.showOriginalText
                                )
                                .id(message.id)
                            }
                            Color.clear
                                .frame(height: 1)
                                .id("overlay-bottom-anchor")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: scrollTrigger) { _, _ in
                        Task { @MainActor in
                            await Task.yield()
                            withAnimation(.easeOut(duration: 0.15)) {
                                proxy.scrollTo("overlay-bottom-anchor", anchor: .bottom)
                            }
                        }
                    }
                    .onAppear {
                        proxy.scrollTo("overlay-bottom-anchor", anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(settings.overlayOpacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    settings.isOverlayClickThrough ? Color.white.opacity(0.14) : Color.cyan.opacity(0.85),
                    lineWidth: settings.isOverlayClickThrough ? 1 : 2
                )
        )
        .padding(2)
    }
}

private struct ChatMessageRow: View {
    let message: ChatMessage
    let fontSize: Double
    let showOriginal: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if let lang = message.detectedLanguage {
                    Text(lang.shortBadge)
                        .font(.system(size: max(9, fontSize - 3.5), weight: .bold, design: .monospaced))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(badgeColor(for: lang), in: RoundedRectangle(cornerRadius: 3))
                }

                if let channelBadge = message.channel.badge {
                    Text("[\(channelBadge)]")
                        .font(.system(size: max(10, fontSize - 2), weight: .bold))
                        .foregroundStyle(message.channel == .all ? Color.red.opacity(0.95) : Color.mint)
                }

                if let sender = message.displaySender {
                    Text("\(sender):")
                        .font(.system(size: fontSize, weight: .semibold))
                        .foregroundStyle(Color(red: 0.62, green: 0.84, blue: 1.0))
                }

                translatedContent
                    .font(.system(size: fontSize, weight: .medium))
            }

            if showOriginal {
                Text(message.originalText)
                    .font(.system(size: max(10, fontSize - 2)))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var translatedContent: some View {
        switch message.status {
        case .translating:
            Text("Translating…")
                .italic()
                .foregroundStyle(.white.opacity(0.6))
        case .translated, .skippedEnglish:
            Text(message.translatedText ?? message.originalText)
                .foregroundStyle(.white)
        case .packNotInstalled(let lang):
            Text("Install \(lang.displayName) pack in Settings → SEA Languages")
                .foregroundStyle(.yellow)
        case .unsupported(let lang):
            Text("\(lang.displayName) requires Local Ollama (Settings → SEA Languages)")
                .foregroundStyle(.orange)
        case .failed(let reason):
            Text("Error: \(reason)")
                .foregroundStyle(.red.opacity(0.9))
        }
    }

    private func badgeColor(for language: SEALanguage) -> Color {
        switch language {
        case .vietnamese: return Color(red: 1.0, green: 0.78, blue: 0.35)
        case .thai: return Color(red: 0.68, green: 0.85, blue: 1.0)
        case .indonesian: return Color(red: 1.0, green: 0.56, blue: 0.56)
        case .malay: return Color(red: 0.55, green: 0.92, blue: 0.75)
        case .tagalog: return Color(red: 0.86, green: 0.72, blue: 1.0)
        case .chineseSimplified, .chineseTraditional: return Color(red: 1.0, green: 0.67, blue: 0.45)
        case .korean: return Color(red: 0.65, green: 0.72, blue: 1.0)
        case .auto: return .gray
        }
    }
}
