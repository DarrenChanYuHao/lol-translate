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

/// Reliable AppKit-hosted Settings window controller so Settings always opens and comes to front
/// from the Menu Bar, the Companion Window gear button, or clicking the Dock icon,
/// and closing it only hides Settings without affecting the rest of the app.
@MainActor
public final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let window: HideOnCloseWindow
    private let coordinator: TranslationPipelineCoordinator

    public init(
        coordinator: TranslationPipelineCoordinator,
        onCalibrate: @escaping () -> Void,
        onMoveToSecondMonitor: @escaping () -> Void,
        onResetOverlayPosition: @escaping () -> Void,
        onSyncOverlay: @escaping () -> Void
    ) {
        self.coordinator = coordinator

        let window = HideOnCloseWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 570),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "LOL Translate"
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.center()

        let rootView = SettingsView(
            coordinator: coordinator,
            onCalibrate: onCalibrate,
            onMoveToSecondMonitor: onMoveToSecondMonitor,
            onResetOverlayPosition: onResetOverlayPosition,
            onSyncOverlay: onSyncOverlay
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = window.contentLayoutRect
        hostingView.autoresizingMask = [.width, .height]
        window.contentView = hostingView

        self.window = window
        super.init()
        self.window.delegate = self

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

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}
