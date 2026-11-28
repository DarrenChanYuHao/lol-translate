import AppKit
import InGameTranslateCore
import SwiftUI

/// Fullscreen translucent calibration sheet that lets the user drag a rectangle over the LoL chat box.
@MainActor
public final class ROICalibrationController {
    private var window: NSWindow?

    public init() {}

    public func present(
        on targetScreen: NSScreen? = nil,
        initialROI: NormalizedRect,
        onSave: @escaping (NormalizedRect, CGSize) -> Void,
        onCancel: @escaping () -> Void = {}
    ) {
        dismiss()

        guard let screen = targetScreen ?? DisplayManager.primaryScreen() ?? NSScreen.main else { return }
        let frame = screen.frame
        let screenTitle = "\(screen.localizedName) · \(Int(round(frame.width)))×\(Int(round(frame.height)))"

        let window = CalibrationOverlayWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // Float above League's shielding window level too so you can calibrate even over a live game!
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 2)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = false

        let view = ROICalibrationView(
            screenSize: frame.size,
            screenTitle: screenTitle,
            initialROI: initialROI,
            onSave: { [weak self] newROI in
                self?.dismiss()
                onSave(newROI, frame.size)
            },
            onCancel: { [weak self] in
                self?.dismiss()
                onCancel()
            }
        )

        window.contentView = NSHostingView(rootView: view)
        window.setFrame(frame, display: true)
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    public func dismiss() {
        window?.orderOut(nil)
        window = nil
    }
}

private final class CalibrationOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private struct ROICalibrationView: View {
    let screenSize: CGSize
    let screenTitle: String
    let onSave: (NormalizedRect) -> Void
    let onCancel: () -> Void

    @State private var selectionRect: CGRect
    @State private var dragStart: CGPoint?

    init(
        screenSize: CGSize,
        screenTitle: String,
        initialROI: NormalizedRect,
        onSave: @escaping (NormalizedRect) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.screenSize = screenSize
        self.screenTitle = screenTitle
        self.onSave = onSave
        self.onCancel = onCancel
        // SwiftUI coordinates inside GeometryReader are top-left origin!
        self._selectionRect = State(initialValue: initialROI.toTopLeftRect(in: screenSize))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // Dim backdrop with cutout around selection
                Canvas { context, size in
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.45)))
                    context.blendMode = .destinationOut
                    context.fill(Path(selectionRect), with: .color(.white))
                }
                .compositingGroup()

                // Selection rectangle border + label
                Rectangle()
                    .strokeBorder(Color.cyan, lineWidth: 2.5)
                    .background(Color.cyan.opacity(0.08))
                    .frame(width: max(selectionRect.width, 1), height: max(selectionRect.height, 1))
                    .position(x: selectionRect.midX, y: selectionRect.midY)

                // Top instruction bar
                VStack(spacing: 10) {
                    Text("Drag a box over the League of Legends chat area")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Calibrating display: \(screenTitle) — saved automatically for this resolution.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.82))

                    HStack(spacing: 12) {
                        Text(String(format: "%.0f × %.0f pt", selectionRect.width, selectionRect.height))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.cyan)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.6), in: Capsule())

                        Button("Reset Default LoL Chat") {
                            selectionRect = NormalizedRect.defaultLeagueChat.toTopLeftRect(in: geo.size)
                        }
                        .buttonStyle(.bordered)

                        Button("Cancel") {
                            onCancel()
                        }
                        .buttonStyle(.bordered)
                        .keyboardShortcut(.escape, modifiers: [])

                        Button("Save Chat Area") {
                            let normalized = NormalizedRect(
                                x: selectionRect.origin.x / max(geo.size.width, 1),
                                y: selectionRect.origin.y / max(geo.size.height, 1),
                                width: selectionRect.width / max(geo.size.width, 1),
                                height: selectionRect.height / max(geo.size.height, 1)
                            ).clamped()
                            onSave(normalized)
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: [])
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity)
                .padding(.top, 44)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        let start = dragStart ?? value.startLocation
                        dragStart = start
                        let minX = min(start.x, value.location.x)
                        let minY = min(start.y, value.location.y)
                        let w = max(24, abs(value.location.x - start.x))
                        let h = max(24, abs(value.location.y - start.y))
                        selectionRect = CGRect(x: minX, y: minY, width: w, height: h)
                    }
                    .onEnded { _ in
                        dragStart = nil
                    }
            )
        }
        .ignoresSafeArea()
    }
}
