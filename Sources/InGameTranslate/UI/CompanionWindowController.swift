import AppKit
import InGameTranslateCore
import SwiftUI

/// Dedicated second-monitor companion window designed for playing League of Legends in Fullscreen
/// on your primary monitor while keeping a full scrollable, interactive translated chat feed on Monitor 2.
@MainActor
public final class CompanionWindowController: NSObject, NSWindowDelegate {
    private let window: HideOnCloseWindow
    private let coordinator: TranslationPipelineCoordinator

    public init(
        coordinator: TranslationPipelineCoordinator,
        onOpenSettings: @escaping () -> Void
    ) {
        self.coordinator = coordinator

        let initialFrame = coordinator.settings.companionFrame
            ?? DisplayManager.defaultCompanionFrame()

        let window = HideOnCloseWindow(
            contentRect: initialFrame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "LOL Translate"
        window.titlebarAppearsTransparent = false
        window.titleVisibility = .visible
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.minSize = NSSize(width: 320, height: 240)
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
            onOpenSettings: onOpenSettings
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = window.contentLayoutRect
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
    let onOpenSettings: () -> Void

    @State private var copiedMessageID: UUID?
    @State private var hasMultipleDisplays: Bool = DisplayManager.availableDisplays().count >= 2

    var body: some View {
        let settings = coordinator.settings

        VStack(spacing: 0) {
            headerBar

            Divider()

            if coordinator.messages.isEmpty {
                emptyState
            } else {
                AutoScrollingMessageList(
                    messages: coordinator.messages,
                    showsIndicators: true,
                    spacing: 8,
                    horizontalPadding: 14,
                    verticalPadding: 12,
                    anchorID: "companion-bottom-anchor"
                ) { message in
                    CompanionMessageRow(
                        message: message,
                        fontSize: settings.overlayFontSize + 1,
                        showOriginal: settings.showOriginalText,
                        isCopied: copiedMessageID == message.id,
                        onCopy: { copyMessage(message) }
                    )
                }
            }

            Divider()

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

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 8) {
            Circle()
                .fill(coordinator.captureState.indicatorColor)
                .frame(width: 8, height: 8)

            Text(headerSubtitle)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            Button {
                Task { await coordinator.toggleCapture() }
            } label: {
                Label(
                    coordinator.isCapturing ? "Stop" : "Start",
                    systemImage: coordinator.isCapturing ? "stop.fill" : "play.fill"
                )
                .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(coordinator.isCapturing ? .red : .accentColor)
            .controlSize(.small)

            Button {
                coordinator.settings.companionAlwaysOnTop.toggle()
            } label: {
                Image(systemName: coordinator.settings.companionAlwaysOnTop ? "pin.fill" : "pin.slash")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(coordinator.settings.companionAlwaysOnTop ? Color.accentColor : .secondary)
                    .frame(width: 24, height: 22)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(coordinator.settings.companionAlwaysOnTop ? "Pinned Always on Top (click to unpin)" : "Pin Always on Top")

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 22)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Open Settings")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: coordinator.isCapturing ? "captions.bubble.fill" : "display.2")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)

            Text(coordinator.statusMessage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)

            Text(emptyHint)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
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
            .frame(maxWidth: 165)

            Spacer()

            if hasMultipleDisplays {
                Button(action: onMoveToSecondMonitor) {
                    Image(systemName: "rectangle.righthalf.inset.filled.arrow.right")
                }
                .buttonStyle(.borderless)
                .help("Snap to 2nd Monitor")
            }

            Button("Clear") {
                coordinator.clearMessages()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(coordinator.messages.isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var headerSubtitle: String {
        if let display = coordinator.activeCaptureDisplayName,
           let res = coordinator.activeCaptureResolution {
            return "Live · \(display) (\(res))"
        }
        return coordinator.statusMessage
    }

    private var emptyHint: String {
        switch coordinator.captureState {
        case .idle:
            return "Click Start before or during a League match. Keep this window on your 2nd monitor while playing in Fullscreen."
        case .waitingForLeague:
            return "Start a match in the League client — translation will attach automatically when the game loads."
        case .attached:
            return "Listening for Southeast Asian chat lines. Translated English messages will appear here automatically."
        }
    }
}

private struct CompanionMessageRow: View {
    let message: ChatMessage
    let fontSize: Double
    let showOriginal: Bool
    let isCopied: Bool
    let onCopy: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let lang = message.detectedLanguage {
                    Text(lang.shortBadge)
                        .font(.system(size: max(9.5, fontSize - 4), weight: .bold, design: .monospaced))
                        .foregroundStyle(colorScheme == .dark ? .black : .white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(lang.badgeColor(for: colorScheme), in: RoundedRectangle(cornerRadius: 4))
                }

                if let channelBadge = message.channel.badge {
                    Text("[\(channelBadge)]")
                        .font(.system(size: max(10, fontSize - 2), weight: .bold))
                        .foregroundStyle(message.channel == .all ? Color.red : Color.teal)
                }

                if let sender = message.displaySender {
                    Text("\(sender):")
                        .font(.system(size: fontSize, weight: .semibold))
                        .foregroundStyle(senderColor)
                }

                Spacer(minLength: 4)

                if isHovering || isCopied {
                    Button(action: onCopy) {
                        Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5))
                            .foregroundStyle(isCopied ? .green : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Copy translation")
                } else {
                    Text(message.createdAt, format: .dateTime.hour().minute().second())
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }

            MessageTranslationText(message: message, theme: .adaptive)
                .font(.system(size: fontSize, weight: .medium))
                .textSelection(.enabled)

            if showOriginal {
                Text(message.originalText)
                    .font(.system(size: max(10.5, fontSize - 2)))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 0.75)
        )
        .onHover { hovering in
            isHovering = hovering
        }
    }

    private var senderColor: Color {
        colorScheme == .dark
            ? Color(red: 0.56, green: 0.80, blue: 1.0)
            : Color(red: 0.08, green: 0.42, blue: 0.78)
    }

    private var cardBackground: Color {
        if colorScheme == .dark {
            return Color.white.opacity(isHovering ? 0.08 : 0.045)
        } else {
            return isHovering
                ? Color(nsColor: .controlBackgroundColor)
                : Color(nsColor: .controlBackgroundColor).opacity(0.75)
        }
    }

    private var cardBorder: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.08)
            : Color.black.opacity(0.07)
    }
}
