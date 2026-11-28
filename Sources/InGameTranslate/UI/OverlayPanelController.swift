import AppKit
import SwiftUI

/// Hosts the floating, click-through translucent overlay panel above League of Legends.
@MainActor
public final class OverlayPanelController: NSObject, NSWindowDelegate {
    private let panel: NSPanel
    private let coordinator: TranslationPipelineCoordinator

    public init(coordinator: TranslationPipelineCoordinator) {
        self.coordinator = coordinator

        let initialFrame = coordinator.settings.overlayFrame
        let panel = NSPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        // Float above League of Legends' shielding-level game window (CGShieldingWindowLevel = 2147483628).
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .ignoresCycle,
            .stationary
        ]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 240, height: 90)

        self.panel = panel
        super.init()
        self.panel.delegate = self

        let hostingView = NSHostingView(
            rootView: ChatOverlayView(
                coordinator: coordinator,
                onLockOverlay: { [weak self] in
                    self?.syncWithState()
                }
            )
        )
        hostingView.frame = panel.contentLayoutRect
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView

        syncWithState()
    }

    public func syncWithState() {
        guard coordinator.settings.presentationMode == .floatingOverlay else {
            panel.orderOut(nil)
            return
        }

        let clickThrough = coordinator.settings.isOverlayClickThrough
        panel.ignoresMouseEvents = clickThrough
        panel.isMovableByWindowBackground = !clickThrough

        let activelyAttached = coordinator.isCapturing && !coordinator.isWaitingForGame
        let hasContentToShow = activelyAttached
            || !coordinator.messages.isEmpty
            || !clickThrough

        if coordinator.isOverlayVisible && hasContentToShow {
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    public func moveToSecondaryMonitor(avoiding gameDisplayID: CGDirectDisplayID? = nil) {
        let gameScreen = gameDisplayID.flatMap { DisplayManager.screen(for: $0) }
        guard let screen = DisplayManager.secondaryScreen(avoiding: gameScreen) ?? DisplayManager.primaryScreen() else {
            return
        }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        let target = CGRect(
            x: visible.maxX - size.width - 32,
            y: visible.minY + 120,
            width: size.width,
            height: size.height
        )
        coordinator.settings.overlayFrame = target
        panel.setFrame(target, display: true, animate: true)
    }

    public func resetPosition() {
        let defaultFrame = CGRect(x: 40, y: 380, width: 420, height: 220)
        coordinator.settings.overlayFrame = defaultFrame
        panel.setFrame(defaultFrame, display: true)
    }

    public func windowDidMove(_ notification: Notification) {
        coordinator.settings.overlayFrame = panel.frame
    }

    public func windowDidResize(_ notification: Notification) {
        coordinator.settings.overlayFrame = panel.frame
    }
}
