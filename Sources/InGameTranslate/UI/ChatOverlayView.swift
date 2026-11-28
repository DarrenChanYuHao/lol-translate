import InGameTranslateCore
import SwiftUI

public struct ChatOverlayView: View {
    @Bindable var coordinator: TranslationPipelineCoordinator

    public init(coordinator: TranslationPipelineCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        let settings = coordinator.settings
        let isLightHUD = settings.overlayBackgroundColor.isLight && settings.overlayOpacity >= 0.35
        let chromeInk: Color = isLightHUD ? .black : .white
        let textColor = settings.overlayTextColor.swiftUIColor
        let showRestingBorder = settings.overlayOpacity > 0.02

        VStack(alignment: .leading, spacing: 4) {
            if !settings.isOverlayClickThrough {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(chromeInk.opacity(0.65))
                    Text("Drag or resize overlay")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(chromeInk.opacity(0.88))
                    Spacer()
                    Button {
                        coordinator.toggleOverlayClickThrough()
                    } label: {
                        Text("Lock")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Color.accentColor, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(chromeInk.opacity(0.09))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(chromeInk.opacity(0.12))
                        .frame(height: 0.5)
                }
            }

            if coordinator.messages.isEmpty {
                HStack(spacing: 7) {
                    StatusIndicatorDot(state: coordinator.captureState, size: 6.5)
                    Text(coordinator.isCapturing ? coordinator.statusMessage : "LOL Translate Paused")
                        .font(.system(size: max(11, settings.overlayFontSize - 1), weight: .medium))
                        .foregroundStyle(textColor.opacity(0.84))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            } else {
                AutoScrollingMessageList(
                    messages: coordinator.messages,
                    showsIndicators: !settings.isOverlayClickThrough,
                    spacing: 4,
                    horizontalPadding: 10,
                    verticalPadding: 8,
                    anchorID: "overlay-bottom-anchor"
                ) { message, _ in
                    OverlayMessageRow(
                        message: message,
                        fontSize: settings.overlayFontSize,
                        showOriginal: settings.showOriginalText,
                        textColor: textColor,
                        isLightHUD: isLightHUD
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.cornerRadiusL, style: .continuous)
                .fill(settings.overlayBackgroundColor.swiftUIColor.opacity(settings.overlayOpacity))
        )
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.cornerRadiusL, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.cornerRadiusL, style: .continuous)
                .strokeBorder(
                    settings.isOverlayClickThrough
                        ? (showRestingBorder ? chromeInk.opacity(0.16) : .clear)
                        : Color.accentColor.opacity(0.90),
                    lineWidth: settings.isOverlayClickThrough ? 0.75 : 1.5
                )
        )
        .environment(\.colorScheme, isLightHUD ? .light : .dark)
    }
}

private struct OverlayMessageRow: View {
    let message: ChatMessage
    let fontSize: Double
    let showOriginal: Bool
    let textColor: Color
    let isLightHUD: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if let lang = message.detectedLanguage {
                    LanguageBadge(
                        language: lang,
                        style: isLightHUD ? .adaptive : .hud,
                        fontSize: max(8.5, fontSize - 4)
                    )
                }

                ChannelTag(channel: message.channel, isHUD: !isLightHUD)

                if let sender = message.primarySenderName {
                    Text("\(sender):")
                        .font(.system(size: fontSize, weight: .semibold))
                        .foregroundStyle(textColor.opacity(0.76))
                }

                MessageTranslationText(message: message, theme: .darkHUD, hudTextColor: textColor)
                    .font(.system(size: fontSize, weight: .medium))
                    .shadow(color: isLightHUD ? .clear : .black.opacity(0.55), radius: 1.5, x: 0, y: 1)
            }

            if showOriginal {
                Text(message.originalText)
                    .font(.system(size: max(10, fontSize - 2)))
                    .foregroundStyle(textColor.opacity(0.60))
                    .shadow(color: isLightHUD ? .clear : .black.opacity(0.45), radius: 1, x: 0, y: 0.5)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
