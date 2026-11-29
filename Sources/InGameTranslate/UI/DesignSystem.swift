import InGameTranslateCore
import SwiftUI

/// Shared visual language across Companion Window, Floating Overlay, Settings, and Calibration.
enum DesignTokens {
    static let spacingXS: CGFloat = 4
    static let spacingS: CGFloat = 8
    static let spacingM: CGFloat = 12
    static let spacingL: CGFloat = 16
    static let cornerRadiusS: CGFloat = 5
    static let cornerRadiusM: CGFloat = 8
    static let cornerRadiusL: CGFloat = 12

    static func semanticGreen(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.30, green: 0.85, blue: 0.48)
            : Color(red: 0.08, green: 0.50, blue: 0.24)
    }

    static func semanticOrange(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 1.0, green: 0.66, blue: 0.24)
            : Color(red: 0.76, green: 0.40, blue: 0.02)
    }
}

extension SEALanguage {
    /// Harmonized accent tint used for tinted badges across Light, Dark, and HUD surfaces.
    func accentTint(for colorScheme: ColorScheme) -> Color {
        if colorScheme == .dark {
            switch self {
            case .vietnamese: return Color(red: 0.98, green: 0.76, blue: 0.34)
            case .thai: return Color(red: 0.45, green: 0.76, blue: 0.98)
            case .indonesian: return Color(red: 0.98, green: 0.50, blue: 0.50)
            case .malay: return Color(red: 0.36, green: 0.86, blue: 0.66)
            case .tagalog: return Color(red: 0.78, green: 0.62, blue: 0.98)
            case .chineseSimplified, .chineseTraditional: return Color(red: 0.98, green: 0.62, blue: 0.38)
            case .korean: return Color(red: 0.54, green: 0.66, blue: 0.99)
            case .auto: return .secondary
            }
        } else {
            switch self {
            case .vietnamese: return Color(red: 0.72, green: 0.42, blue: 0.02)
            case .thai: return Color(red: 0.10, green: 0.42, blue: 0.76)
            case .indonesian: return Color(red: 0.76, green: 0.18, blue: 0.20)
            case .malay: return Color(red: 0.07, green: 0.50, blue: 0.34)
            case .tagalog: return Color(red: 0.46, green: 0.24, blue: 0.74)
            case .chineseSimplified, .chineseTraditional: return Color(red: 0.78, green: 0.34, blue: 0.08)
            case .korean: return Color(red: 0.22, green: 0.32, blue: 0.78)
            case .auto: return .secondary
            }
        }
    }
}

enum LanguageBadgeStyle {
    case adaptive
    case fixedColumn
    case hud
}

/// Muted tinted language pill used consistently in Companion rows, Overlay rows, and Settings tables.
struct LanguageBadge: View {
    let language: SEALanguage
    var style: LanguageBadgeStyle = .adaptive
    var fontSize: Double = 10

    @Environment(\.colorScheme) private var colorScheme

    private var effectiveScheme: ColorScheme {
        style == .hud ? .dark : colorScheme
    }

    private var tint: Color {
        language.accentTint(for: effectiveScheme)
    }

    private var fillOpacity: Double {
        switch style {
        case .hud: return 0.22
        case .adaptive, .fixedColumn: return effectiveScheme == .dark ? 0.16 : 0.11
        }
    }

    private var strokeOpacity: Double {
        switch style {
        case .hud: return 0.38
        case .adaptive, .fixedColumn: return effectiveScheme == .dark ? 0.28 : 0.22
        }
    }

    var body: some View {
        Text(language.shortBadge)
            .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
            .foregroundStyle(tint)
            .frame(minWidth: style == .fixedColumn ? 42 : nil)
            .padding(.horizontal, style == .fixedColumn ? 6 : 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.cornerRadiusS, style: .continuous)
                    .fill(tint.opacity(fillOpacity))
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.cornerRadiusS, style: .continuous)
                    .strokeBorder(tint.opacity(strokeOpacity), lineWidth: 0.5)
            )
    }
}

/// Subtle channel pill for `[ALL]` and `[PARTY]` chat lines.
struct ChannelTag: View {
    let channel: ChatChannel
    var isHUD: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    private var tint: Color {
        let dark = isHUD || colorScheme == .dark
        switch channel {
        case .all:
            return dark ? Color(red: 1.0, green: 0.45, blue: 0.43) : Color(red: 0.78, green: 0.16, blue: 0.16)
        case .party:
            return dark ? Color(red: 0.35, green: 0.85, blue: 0.82) : Color(red: 0.08, green: 0.50, blue: 0.52)
        case .team, .unknown:
            return .secondary
        }
    }

    var body: some View {
        if let badge = channel.badge {
            Text(badge)
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .tracking(0.3)
                .foregroundStyle(tint)
                .padding(.horizontal, 4.5)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(tint.opacity(isHUD ? 0.20 : 0.12))
                )
        }
    }
}

/// Calm status indicator dot with a gentle breathing halo when actively attached to a match.
struct StatusIndicatorDot: View {
    let state: CaptureState
    var size: CGFloat = 7.5

    @State private var isPulsing = false

    private var color: Color {
        switch state {
        case .idle: return Color.secondary.opacity(0.55)
        case .waitingForLeague: return .orange
        case .attached: return .green
        }
    }

    var body: some View {
        ZStack {
            if case .attached = state {
                Circle()
                    .fill(color.opacity(isPulsing ? 0.08 : 0.32))
                    .frame(width: size * 2.1, height: size * 2.1)
                    .scaleEffect(isPulsing ? 1.25 : 0.85)
                    .animation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true), value: isPulsing)
                    .onAppear { isPulsing = true }
                    .onDisappear { isPulsing = false }
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.1, height: size * 2.1)
    }
}

/// Compact pill for engine readiness badges inside Settings.
struct StatusPill: View {
    enum Tone {
        case positive
        case warning
        case neutral
    }

    let text: String
    let tone: Tone
    var systemImage: String? = nil

    @Environment(\.colorScheme) private var colorScheme

    private var tint: Color {
        switch tone {
        case .positive: return DesignTokens.semanticGreen(for: colorScheme)
        case .warning: return DesignTokens.semanticOrange(for: colorScheme)
        case .neutral: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(colorScheme == .dark ? 0.14 : 0.11))
        )
    }
}

/// Borderless macOS toolbar button style with uniform height and smooth hover/press animation.
struct ToolbarGhostButtonStyle: ButtonStyle {
    var height: CGFloat = 24
    var minWidth: CGFloat = 26
    var horizontalPadding: CGFloat = 6
    var isActive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        ToolbarGhostButtonBody(
            configuration: configuration,
            height: height,
            minWidth: minWidth,
            horizontalPadding: horizontalPadding,
            isActive: isActive
        )
    }

    private struct ToolbarGhostButtonBody: View {
        let configuration: Configuration
        let height: CGFloat
        let minWidth: CGFloat
        let horizontalPadding: CGFloat
        let isActive: Bool

        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        private var backgroundColor: Color {
            if !isEnabled { return .clear }
            if configuration.isPressed {
                return isActive
                    ? Color.accentColor.opacity(colorScheme == .dark ? 0.24 : 0.18)
                    : Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.12)
            }
            if isHovering {
                return isActive
                    ? Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.13)
                    : Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07)
            }
            return .clear
        }

        var body: some View {
            configuration.label
                .padding(.horizontal, horizontalPadding)
                .frame(minWidth: minWidth, minHeight: height, maxHeight: height)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(backgroundColor)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .opacity(isEnabled ? 1.0 : 0.38)
                .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
                .animation(.easeOut(duration: 0.12), value: isHovering)
                .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
                .onHover { hovering in
                    isHovering = hovering
                }
        }
    }
}

/// Compact prominent toolbar action pill matching `ToolbarGhostButtonStyle`'s exact height with hover/press feedback.
struct ToolbarProminentButtonStyle: ButtonStyle {
    var tint: Color
    var height: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View {
        ToolbarProminentButtonBody(configuration: configuration, tint: tint, height: height)
    }

    private struct ToolbarProminentButtonBody: View {
        let configuration: Configuration
        let tint: Color
        let height: CGFloat

        @State private var isHovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(minHeight: height, maxHeight: height)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(tint)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    Color.white.opacity(
                                        configuration.isPressed ? 0.18 : (isHovering ? 0.10 : 0)
                                    )
                                )
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
                .animation(.easeOut(duration: 0.12), value: isHovering)
                .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
                .onHover { hovering in
                    isHovering = hovering
                }
        }
    }
}
