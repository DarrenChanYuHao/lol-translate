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
        // Float above League's shielding window level so calibration works over a live match.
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
        self._selectionRect = State(initialValue: initialROI.toTopLeftRect(in: screenSize))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.48)))
                    context.blendMode = .destinationOut
                    context.fill(Path(selectionRect), with: .color(.white))
                }
                .compositingGroup()

                SelectionReticle(rect: selectionRect)

                // Dimension pill anchored neatly beneath the selection box (or above if near screen bottom)
                let labelY = selectionRect.maxY + 26 < geo.size.height
                    ? selectionRect.maxY + 18
                    : max(selectionRect.minY - 18, 24)
                Text(String(format: "%.0f × %.0f pt", selectionRect.width, selectionRect.height))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.75), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                    .position(x: min(max(selectionRect.midX, 70), geo.size.width - 70), y: labelY)

                // Floating top HUD control bar
                VStack(spacing: 10) {
                    VStack(spacing: 3) {
                        Text("Select the League Chat Area")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("\(screenTitle) · Saved per resolution")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.72))
                    }

                    HStack(spacing: 10) {
                        Button("Reset Default") {
                            withAnimation(.easeOut(duration: 0.16)) {
                                selectionRect = NormalizedRect.defaultLeagueChat.toTopLeftRect(in: geo.size)
                            }
                        }
                        .buttonStyle(.bordered)

                        Button("Cancel", action: onCancel)
                            .buttonStyle(.bordered)
                            .keyboardShortcut(.escape, modifiers: [])

                        Button("Save Region") {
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
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.35), radius: 16, x: 0, y: 8)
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

private struct SelectionReticle: View {
    let rect: CGRect

    var body: some View {
        ZStack {
            Rectangle()
                .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.25)
                .background(Color.accentColor.opacity(0.06))

            // Four corner L-brackets
            Canvas { ctx, size in
                let len = min(14, min(size.width, size.height) * 0.25)
                var path = Path()
                // Top-left
                path.move(to: CGPoint(x: 0, y: len))
                path.addLine(to: .zero)
                path.addLine(to: CGPoint(x: len, y: 0))
                // Top-right
                path.move(to: CGPoint(x: size.width - len, y: 0))
                path.addLine(to: CGPoint(x: size.width, y: 0))
                path.addLine(to: CGPoint(x: size.width, y: len))
                // Bottom-left
                path.move(to: CGPoint(x: 0, y: size.height - len))
                path.addLine(to: CGPoint(x: 0, y: size.height))
                path.addLine(to: CGPoint(x: len, y: size.height))
                // Bottom-right
                path.move(to: CGPoint(x: size.width - len, y: size.height))
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.addLine(to: CGPoint(x: size.width, y: size.height - len))

                ctx.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: max(rect.width, 1), height: max(rect.height, 1))
        .position(x: rect.midX, y: rect.midY)
    }
}
