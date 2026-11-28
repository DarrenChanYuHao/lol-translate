import InGameTranslateCore
import SwiftUI

public struct ChatOverlayView: View {
    @Bindable var coordinator: TranslationPipelineCoordinator

    public init(coordinator: TranslationPipelineCoordinator) {
        self.coordinator = coordinator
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
                        .fill(coordinator.captureState.indicatorColor)
                        .frame(width: 7, height: 7)
                    Text(coordinator.isCapturing ? coordinator.statusMessage : "LOL Translate Paused")
                        .font(.system(size: max(11, settings.overlayFontSize - 1), weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            } else {
                AutoScrollingMessageList(
                    messages: coordinator.messages,
                    showsIndicators: !settings.isOverlayClickThrough,
                    spacing: 6,
                    horizontalPadding: 10,
                    verticalPadding: 8,
                    anchorID: "overlay-bottom-anchor"
                ) { message in
                    ChatMessageRow(
                        message: message,
                        fontSize: settings.overlayFontSize,
                        showOriginal: settings.showOriginalText
                    )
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
                        .background(lang.badgeColor(for: .dark), in: RoundedRectangle(cornerRadius: 3))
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

                MessageTranslationText(message: message, theme: .darkHUD)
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
}
