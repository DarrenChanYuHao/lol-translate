import AppKit
import InGameTranslateCore
import SwiftUI

/// Dedicated second-monitor companion window designed for playing League of Legends in Fullscreen
/// on the primary display while reading a clean live translated chat feed on Monitor 2.
@MainActor
public final class CompanionWindowController: NSObject, NSWindowDelegate {
    private let window: HideOnCloseWindow
    private let coordinator: TranslationPipelineCoordinator

    public init(
        coordinator: TranslationPipelineCoordinator,
        onOpenSettings: @escaping () -> Void,
        onCalibrate: @escaping () -> Void
    ) {
        self.coordinator = coordinator

        let initialFrame = coordinator.settings.companionFrame
            ?? DisplayManager.defaultCompanionFrame()

        let window = HideOnCloseWindow(
            contentRect: initialFrame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "LOL Translate"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.minSize = NSSize(width: 340, height: 280)
        window.backgroundColor = .windowBackgroundColor
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        self.window = window
        super.init()
        self.window.delegate = self
        self.window.onHide = { [weak self] in
            guard let self else { return }
            if self.coordinator.settings.presentationMode == .companionWindow {
                self.coordinator.setOverlayVisible(false)
            }
        }

        let rootView = CompanionChatView(
            coordinator: coordinator,
            onMoveToSecondMonitor: { [weak self] in
                self?.moveToSecondaryMonitor()
            },
            onCalibrate: onCalibrate,
            onOpenSettings: onOpenSettings
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.safeAreaRegions = []
        hostingView.frame = window.contentView?.bounds ?? initialFrame
        hostingView.autoresizingMask = [.width, .height]
        window.contentView = hostingView

        syncWithState()
    }

    public func syncWithState() {
        let shouldShow = coordinator.settings.presentationMode == .companionWindow
            && coordinator.isOverlayVisible

        window.appearance = coordinator.settings.appAppearance.nsAppearance
        window.level = coordinator.settings.companionAlwaysOnTop ? .floating : .normal

        if shouldShow {
            window.orderFrontRegardless()
        } else {
            window.orderOut(nil)
        }
    }

    public func moveToSecondaryMonitor(avoiding gameDisplayID: CGDirectDisplayID? = nil) {
        let gameScreen = gameDisplayID.flatMap { DisplayManager.screen(for: $0) }
        let frame = DisplayManager.defaultCompanionFrame(avoiding: gameScreen)
        coordinator.settings.companionFrame = frame
        window.setFrame(frame, display: true, animate: true)
        if coordinator.settings.presentationMode == .companionWindow {
            coordinator.setOverlayVisible(true)
            window.orderFrontRegardless()
        }
    }

    public func windowDidMove(_ notification: Notification) {
        coordinator.settings.companionFrame = window.frame
    }

    public func windowDidResize(_ notification: Notification) {
        coordinator.settings.companionFrame = window.frame
    }
}

private struct CompanionChatView: View {
    @Bindable var coordinator: TranslationPipelineCoordinator
    let onMoveToSecondMonitor: () -> Void
    let onCalibrate: () -> Void
    let onOpenSettings: () -> Void

    @State private var copiedMessageID: UUID?
    @State private var hasMultipleDisplays: Bool = DisplayManager.availableDisplays().count >= 2

    var body: some View {
        let settings = coordinator.settings

        VStack(spacing: 0) {
            unifiedTitleBar

            Divider()
                .opacity(0.6)

            if coordinator.messages.isEmpty {
                emptyState
            } else {
                AutoScrollingMessageList(
                    messages: coordinator.messages,
                    showsIndicators: true,
                    spacing: 0,
                    horizontalPadding: 8,
                    verticalPadding: 6,
                    anchorID: "companion-bottom-anchor"
                ) { message, showDivider in
                    CompanionMessageRow(
                        message: message,
                        fontSize: settings.overlayFontSize + 1,
                        showOriginal: settings.showOriginalText,
                        showDivider: showDivider,
                        isCopied: copiedMessageID == message.id,
                        onCopy: { copyMessage(message) }
                    )
                }
            }

            Divider()
                .opacity(0.6)

            footerBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(settings.appAppearance.colorScheme)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            hasMultipleDisplays = DisplayManager.availableDisplays().count >= 2
        }
    }

    private func copyMessage(_ message: ChatMessage) {
        let text = message.translatedText ?? message.originalText
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedMessageID = message.id
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            if copiedMessageID == message.id {
                copiedMessageID = nil
            }
        }
    }

    /// Unified macOS titlebar combining traffic-light clearance, live capture status, and primary controls in one 42pt bar.
    private var unifiedTitleBar: some View {
        HStack(alignment: .center, spacing: 8) {
            StatusIndicatorDot(state: coordinator.captureState, size: 7)

            VStack(alignment: .leading, spacing: 0.5) {
                Text(headerTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let detail = headerDetail {
                    Text(detail)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .truncationMode(.tail)

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                Button {
                    Task { await coordinator.toggleCapture() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: coordinator.isCapturing ? "stop.fill" : "play.fill")
                            .font(.system(size: 9, weight: .bold))
                        Text(coordinator.isCapturing ? "Stop" : "Start")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                }
                .buttonStyle(
                    ToolbarProminentButtonStyle(
                        tint: coordinator.isCapturing ? Color.red.opacity(0.88) : Color.accentColor,
                        height: 24
                    )
                )

                Button {
                    coordinator.settings.companionAlwaysOnTop.toggle()
                } label: {
                    Image(systemName: coordinator.settings.companionAlwaysOnTop ? "pin.fill" : "pin")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(coordinator.settings.companionAlwaysOnTop ? Color.accentColor : .secondary)
                }
                .buttonStyle(
                    ToolbarGhostButtonStyle(
                        height: 24,
                        minWidth: 26,
                        horizontalPadding: 4,
                        isActive: coordinator.settings.companionAlwaysOnTop
                    )
                )
                .help(coordinator.settings.companionAlwaysOnTop ? "Pinned on top (click to unpin)" : "Pin window on top")

                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(ToolbarGhostButtonStyle(height: 24, minWidth: 26, horizontalPadding: 4))
                .help("Open Settings (⌘,)")
            }
        }
        .padding(.leading, 74)
        .padding(.trailing, 10)
        .frame(height: 36)
        .background(.bar)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.primary.opacity(0.05))
                    .frame(width: 52, height: 52)
                Image(systemName: emptyStateSymbol)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(coordinator.isCapturing ? Color.accentColor : .secondary)
            }

            VStack(spacing: 5) {
                Text(emptyTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)

                Text(emptyHint)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .frame(maxWidth: 270)
            }

            if !coordinator.isCapturing {
                HStack(spacing: 8) {
                    Button("Calibrate Chat Box…", action: onCalibrate)
                        .buttonStyle(.bordered)
                        .controlSize(.regular)

                    Button("Settings…", action: onOpenSettings)
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                }
                .padding(.top, 2)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            Picker("", selection: Binding(
                get: { coordinator.settings.sourceLanguage },
                set: { coordinator.settings.sourceLanguage = $0 }
            )) {
                ForEach(SEALanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(maxWidth: 168)

            if !coordinator.messages.isEmpty {
                Text("\(coordinator.messages.count)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.05), in: Capsule())
                    .help("\(coordinator.messages.count) messages in feed")
            }

            Spacer()

            if hasMultipleDisplays {
                Button(action: onMoveToSecondMonitor) {
                    Image(systemName: "rectangle.righthalf.inset.filled.arrow.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(ToolbarGhostButtonStyle(height: 24, minWidth: 26, horizontalPadding: 4))
                .help("Snap to 2nd Monitor")
            }

            Button {
                coordinator.clearMessages()
            } label: {
                Text("Clear")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(ToolbarGhostButtonStyle(height: 24, minWidth: 44, horizontalPadding: 8))
            .disabled(coordinator.messages.isEmpty)
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(.bar)
    }

    private var headerTitle: String {
        switch coordinator.captureState {
        case .idle: return "LOL Translate"
        case .waitingForLeague: return "Waiting for Match"
        case .attached: return "Live Translation"
        }
    }

    private var headerDetail: String? {
        switch coordinator.captureState {
        case .idle:
            return coordinator.statusMessage == "Ready" ? nil : coordinator.statusMessage
        case .waitingForLeague:
            return "Auto-attaches when League loads"
        case .attached:
            if let display = coordinator.activeCaptureDisplayName,
               let res = coordinator.activeCaptureResolution {
                return "\(display) · \(res)"
            }
            return nil
        }
    }

    private var emptyStateSymbol: String {
        switch coordinator.captureState {
        case .idle: return "captions.bubble"
        case .waitingForLeague: return "hourglass"
        case .attached: return "waveform.badge.magnifyingglass"
        }
    }

    private var emptyTitle: String {
        switch coordinator.captureState {
        case .idle: return "Ready to Translate"
        case .waitingForLeague: return "Waiting for League Match"
        case .attached: return "Listening to Chat"
        }
    }

    private var emptyHint: String {
        switch coordinator.captureState {
        case .idle:
            return "Start capture before or during a match. Keep this window on your second monitor while playing fullscreen."
        case .waitingForLeague:
            return "Launch a match in the League client. Capture attaches automatically once the game window opens."
        case .attached:
            return "Translated messages from Vietnamese, Thai, Indonesian, Malay, Tagalog, Chinese, and Korean will appear here."
        }
    }
}

private struct CompanionMessageRow: View {
    let message: ChatMessage
    let fontSize: Double
    let showOriginal: Bool
    let showDivider: Bool
    let isCopied: Bool
    let onCopy: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 6) {
                    if let lang = message.detectedLanguage {
                        LanguageBadge(language: lang, style: .adaptive, fontSize: max(9, fontSize - 4.5))
                    }

                    ChannelTag(channel: message.channel)

                    if let name = message.primarySenderName {
                        HStack(spacing: 4) {
                            Text(name)
                                .font(.system(size: max(11.5, fontSize - 1.5), weight: .semibold))
                                .foregroundStyle(senderColor)
                                .lineLimit(1)

                            if let champ = message.distinctChampion {
                                Text(champ)
                                    .font(.system(size: max(10.5, fontSize - 2.5), weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer(minLength: 8)

                    ZStack(alignment: .trailing) {
                        Text(message.createdAt, format: .dateTime.hour().minute().second())
                            .font(.system(size: 10, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                            .opacity(isHovering || isCopied ? 0 : 1)

                        Button(action: onCopy) {
                            HStack(spacing: 3) {
                                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 10, weight: .medium))
                                if isCopied {
                                    Text("Copied")
                                        .font(.system(size: 10, weight: .medium))
                                }
                            }
                            .foregroundStyle(isCopied ? .green : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.primary.opacity(isCopied ? 0.08 : 0.06))
                            )
                        }
                        .buttonStyle(.plain)
                        .opacity(isHovering || isCopied ? 1 : 0)
                        .help("Copy translation")
                    }
                }

                MessageTranslationText(message: message, theme: .adaptive)
                    .font(.system(size: fontSize, weight: .medium))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                if showOriginal {
                    Text(message.originalText)
                        .font(.system(size: max(10.5, fontSize - 2)))
                        .foregroundStyle(.secondary)
                        .lineSpacing(1.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.cornerRadiusM, style: .continuous)
                    .fill(hoverFill)
            )
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovering = hovering
                }
            }

            if showDivider {
                Divider()
                    .opacity(isHovering ? 0 : 0.45)
                    .padding(.horizontal, 10)
            }
        }
    }

    private var senderColor: Color {
        colorScheme == .dark
            ? Color.primary.opacity(0.86)
            : Color.primary.opacity(0.82)
    }

    private var hoverFill: Color {
        guard isHovering else { return .clear }
        return colorScheme == .dark
            ? Color.white.opacity(0.055)
            : Color.black.opacity(0.04)
    }
}
