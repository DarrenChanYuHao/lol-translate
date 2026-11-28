import AppKit
import SwiftUI

/// Window subclass whose close button / Cmd+W hides the window cleanly instead of tearing it down
/// or triggering macOS last-window-closed termination.
@MainActor
public final class HideOnCloseWindow: NSWindow {
    public var onHide: (() -> Void)?

    public override func performClose(_ sender: Any?) {
        orderOut(sender)
        onHide?()
    }

    public override func close() {
        orderOut(nil)
        onHide?()
    }
}

/// AppKit-hosted Settings window controller with native macOS sidebar chrome.
@MainActor
public final class SettingsWindowController {
    private let window: HideOnCloseWindow
    private let coordinator: TranslationPipelineCoordinator

    public init(
        coordinator: TranslationPipelineCoordinator,
        onCalibrate: @escaping () -> Void,
        onMoveToSecondMonitor: @escaping () -> Void,
        onResetOverlayPosition: @escaping () -> Void
    ) {
        self.coordinator = coordinator

        let window = HideOnCloseWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "LOL Translate Settings"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.minSize = NSSize(width: 700, height: 540)
        window.backgroundColor = .windowBackgroundColor
        window.center()

        let rootView = SettingsView(
            coordinator: coordinator,
            onCalibrate: onCalibrate,
            onMoveToSecondMonitor: onMoveToSecondMonitor,
            onResetOverlayPosition: onResetOverlayPosition
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.safeAreaRegions = []
        hostingView.frame = window.contentView?.bounds ?? NSRect(x: 0, y: 0, width: 780, height: 660)
        hostingView.autoresizingMask = [.width, .height]
        window.contentView = hostingView

        self.window = window
        syncAppearance()
    }

    public func syncAppearance() {
        window.appearance = coordinator.settings.appAppearance.nsAppearance
    }

    public func show() {
        syncAppearance()
        NSApp.activate(ignoringOtherApps: true)
        if !window.isVisible {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}
