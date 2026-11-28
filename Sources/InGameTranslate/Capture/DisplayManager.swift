import AppKit
import CoreGraphics
import Foundation

public struct DisplayInfo: Identifiable, Equatable, Sendable {
    public let id: CGDirectDisplayID
    public let name: String
    public let frame: CGRect
    public let visibleFrame: CGRect
    public let scaleFactor: CGFloat
    public let isPrimary: Bool

    public var resolutionLabel: String {
        "\(Int(round(frame.width)))×\(Int(round(frame.height)))"
    }

    public var displayLabel: String {
        let suffix = isPrimary ? " · Primary" : ""
        return "\(name) (\(resolutionLabel))\(suffix)"
    }
}

@MainActor
public enum DisplayManager {
    public static func availableDisplays() -> [DisplayInfo] {
        let screens = NSScreen.screens
        let primaryID = screens.first.flatMap(displayID(for:))
        return screens.compactMap { screen in
            guard let id = displayID(for: screen) else { return nil }
            return DisplayInfo(
                id: id,
                name: screen.localizedName,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame,
                scaleFactor: screen.backingScaleFactor,
                isPrimary: id == primaryID
            )
        }
    }

    public static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    public static func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        guard displayID != 0 else { return NSScreen.screens.first }
        return NSScreen.screens.first { Self.displayID(for: $0) == displayID }
    }

    public static func primaryScreen() -> NSScreen? {
        NSScreen.screens.first
    }

    /// Finds the `NSScreen` containing a top-left-origin global CGWindow/SCWindow frame.
    public static func screen(containingCGFrame cgFrame: CGRect) -> NSScreen? {
        guard let primary = primaryScreen() else { return nil }
        let primaryHeight = primary.frame.height
        // Convert top-left global CG coordinate center into AppKit bottom-left coordinate space.
        let centerX = cgFrame.midX
        let centerY = primaryHeight - cgFrame.midY
        let point = CGPoint(x: centerX, y: centerY)

        if let exact = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            return exact
        }

        // Fallback to screen with largest overlap
        let appKitRect = CGRect(
            x: cgFrame.origin.x,
            y: primaryHeight - cgFrame.origin.y - cgFrame.height,
            width: cgFrame.width,
            height: cgFrame.height
        )
        return NSScreen.screens.max { lhs, rhs in
            let lArea = lhs.frame.intersection(appKitRect).area
            let rArea = rhs.frame.intersection(appKitRect).area
            return lArea < rArea
        }
    }

    /// Picks a secondary monitor (different from `avoidingScreen` or the primary display) if connected.
    public static func secondaryScreen(avoiding gameScreen: NSScreen? = nil) -> NSScreen? {
        let screens = NSScreen.screens
        guard screens.count >= 2 else { return nil }
        let avoidID = (gameScreen ?? primaryScreen()).flatMap(displayID(for:))
        return screens.first { displayID(for: $0) != avoidID } ?? screens.last
    }

    public static func defaultCompanionFrame(avoiding gameScreen: NSScreen? = nil) -> CGRect {
        let targetScreen = secondaryScreen(avoiding: gameScreen) ?? primaryScreen()
        let visible = targetScreen?.visibleFrame ?? CGRect(x: 80, y: 120, width: 1280, height: 800)
        let width: CGFloat = min(520, max(380, visible.width * 0.34))
        let height: CGFloat = min(680, max(420, visible.height * 0.65))
        let originX = visible.maxX - width - 28
        let originY = visible.minY + (visible.height - height) / 2
        return CGRect(x: originX, y: originY, width: width, height: height)
    }
}

private extension CGRect {
    var area: CGFloat {
        isNull || isEmpty ? 0 : width * height
    }
}
