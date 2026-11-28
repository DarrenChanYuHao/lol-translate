import AppKit
import CoreGraphics
import CoreImage
import CoreMedia
import Foundation
import InGameTranslateCore
@preconcurrency import ScreenCaptureKit

public enum CaptureError: LocalizedError, Sendable {
    case permissionDenied
    case noDisplayFound
    case leagueWindowNotFound
    case streamFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Screen Recording permission is required. Enable LOL Translate in System Settings → Privacy & Security → Screen & System Audio Recording."
        case .noDisplayFound:
            return "No active display was found for screen capture."
        case .leagueWindowNotFound:
            return "League of Legends game window not found. Start a match (or switch Capture Mode to Screen Region to test on any window)."
        case .streamFailed(let message):
            return "Screen capture failed: \(message)"
        }
    }
}

public struct AttachedCaptureInfo: Equatable, Sendable {
    public let contentSize: CGSize
    public let displayID: CGDirectDisplayID?
    public let displayName: String?
    public let scaleFactor: CGFloat
}

/// Captures frames from either the League of Legends game window or a calibrated screen region
/// using Apple's ScreenCaptureKit while automatically excluding this app's own overlay window.
public final class ScreenCaptureManager: NSObject, @unchecked Sendable {
    private let videoQueue = DispatchQueue(label: "com.darren.ingametranslate.capture", qos: .userInitiated)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private var stream: SCStream?
    private var currentContentSize: CGSize = .zero
    private var currentScaleFactor: CGFloat = 2.0
    private var attachedWindowID: CGWindowID?
    private var onFrame: (@Sendable (CGImage) -> Void)?
    private var onError: (@Sendable (Error) -> Void)?

    public static func hasScreenRecordingPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    public static func requestScreenRecordingPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    /// Checks whether an active League of Legends match window (`GameClient`) is currently on screen.
    public func hasActiveLeagueGameWindow() async -> Bool {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else {
            return false
        }
        return Self.findLeagueWindow(in: content.windows) != nil
    }

    /// Returns the display ID of the monitor currently hosting League of Legends, if a match window is active.
    public func locateLeagueGameDisplayID() async -> CGDirectDisplayID? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let leagueWindow = Self.findLeagueWindow(in: content.windows)
        else {
            return nil
        }
        let frame = leagueWindow.frame
        return await MainActor.run {
            guard let screen = DisplayManager.screen(containingCGFrame: frame) else { return nil }
            return DisplayManager.displayID(for: screen)
        }
    }

    /// Checks if the currently attached League game window is still alive and returns its latest frame size if resized.
    public func inspectAttachedLeagueWindow() async -> (alive: Bool, frameSize: CGSize?) {
        guard let attachedWindowID else { return (false, nil) }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else {
            return (false, nil)
        }
        if let match = content.windows.first(where: { $0.windowID == attachedWindowID && $0.isOnScreen }) {
            return (true, match.frame.size)
        }
        return (false, nil)
    }

    @discardableResult
    public func start(
        mode: CaptureTargetMode,
        preferredDisplayID: CGDirectDisplayID?,
        roiResolver: @Sendable (CGSize) -> NormalizedRect,
        fps: Double,
        onFrame: @escaping @Sendable (CGImage) -> Void,
        onError: @escaping @Sendable (Error) -> Void
    ) async throws -> AttachedCaptureInfo {
        await stop()

        guard Self.hasScreenRecordingPermission() else {
            Self.requestScreenRecordingPermission()
            throw CaptureError.permissionDenied
        }

        let shareableContent: SCShareableContent
        do {
            shareableContent = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw CaptureError.permissionDenied
        }

        let (filter, info, windowID) = try await buildFilter(
            from: shareableContent,
            mode: mode,
            preferredDisplayID: preferredDisplayID
        )

        self.currentContentSize = info.contentSize
        self.currentScaleFactor = info.scaleFactor
        self.attachedWindowID = windowID
        self.onFrame = onFrame
        self.onError = onError

        let resolvedROI = roiResolver(info.contentSize)
        let config = makeStreamConfiguration(
            contentSize: info.contentSize,
            scaleFactor: info.scaleFactor,
            roi: resolvedROI,
            fps: fps
        )

        let newStream = SCStream(filter: filter, configuration: config, delegate: self)
        try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: videoQueue)
        try await newStream.startCapture()
        self.stream = newStream
        return info
    }

    public func updateROI(_ roi: NormalizedRect, fps: Double, contentSizeOverride: CGSize? = nil) async {
        if let override = contentSizeOverride, override.width > 0, override.height > 0 {
            currentContentSize = override
        }
        guard let stream, currentContentSize.width > 0, currentContentSize.height > 0 else { return }
        let config = makeStreamConfiguration(
            contentSize: currentContentSize,
            scaleFactor: currentScaleFactor,
            roi: roi,
            fps: fps
        )
        try? await stream.updateConfiguration(config)
    }

    public func stop() async {
        let existing = stream
        stream = nil
        attachedWindowID = nil
        onFrame = nil
        onError = nil
        if let existing {
            try? await existing.stopCapture()
        }
    }

    private func buildFilter(
        from content: SCShareableContent,
        mode: CaptureTargetMode,
        preferredDisplayID: CGDirectDisplayID?
    ) async throws -> (SCContentFilter, AttachedCaptureInfo, CGWindowID?) {
        switch mode {
        case .leagueWindow:
            guard let leagueWindow = Self.findLeagueWindow(in: content.windows) else {
                throw CaptureError.leagueWindowNotFound
            }
            let filter = SCContentFilter(desktopIndependentWindow: leagueWindow)
            let frame = leagueWindow.frame
            let size = CGSize(width: frame.width, height: frame.height)
            let (displayID, displayName, scale) = await MainActor.run { () -> (CGDirectDisplayID?, String?, CGFloat) in
                guard let screen = DisplayManager.screen(containingCGFrame: frame) else {
                    return (nil, nil, 2.0)
                }
                return (DisplayManager.displayID(for: screen), screen.localizedName, screen.backingScaleFactor)
            }
            let info = AttachedCaptureInfo(
                contentSize: size,
                displayID: displayID,
                displayName: displayName,
                scaleFactor: scale
            )
            return (filter, info, leagueWindow.windowID)

        case .screenRegion:
            let display: SCDisplay?
            if let preferredDisplayID, preferredDisplayID != 0 {
                display = content.displays.first { $0.displayID == preferredDisplayID } ?? content.displays.first
            } else {
                display = content.displays.first
            }
            guard let display else {
                throw CaptureError.noDisplayFound
            }
            // Exclude our own app so the floating overlay / companion window never feeds back into OCR.
            let myPID = ProcessInfo.processInfo.processIdentifier
            let excludedApps = content.applications.filter { $0.processID == myPID }
            let filter = SCContentFilter(
                display: display,
                excludingApplications: excludedApps,
                exceptingWindows: []
            )
            let size = CGSize(width: CGFloat(display.width), height: CGFloat(display.height))
            let displayID = display.displayID
            let (displayName, scale) = await MainActor.run { () -> (String?, CGFloat) in
                guard let screen = DisplayManager.screen(for: displayID) else {
                    return (nil, 2.0)
                }
                return (screen.localizedName, screen.backingScaleFactor)
            }
            let info = AttachedCaptureInfo(
                contentSize: size,
                displayID: displayID,
                displayName: displayName,
                scaleFactor: scale
            )
            return (filter, info, nil)
        }
    }

    private func makeStreamConfiguration(
        contentSize: CGSize,
        scaleFactor: CGFloat,
        roi: NormalizedRect,
        fps: Double
    ) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let clampedFPS = min(max(fps, 0.5), 5.0)
        config.minimumFrameInterval = CMTime(seconds: 1.0 / clampedFPS, preferredTimescale: 600)
        config.queueDepth = 2
        config.showsCursor = false
        config.capturesAudio = false
        config.pixelFormat = kCVPixelFormatType_32BGRA

        let cropRect = roi.toTopLeftRect(in: contentSize)
        config.sourceRect = cropRect

        // Capture at native retina density (capped to keep Vision OCR fast and sharp)
        let targetWidth = min(max(Int(cropRect.width * scaleFactor), 64), 1920)
        let targetHeight = min(max(Int(cropRect.height * scaleFactor), 32), 1080)
        config.width = targetWidth
        config.height = targetHeight
        return config
    }

    /// Locates the active League of Legends match window (`com.riotgames.LeagueofLegends.GameClient`),
    /// explicitly ignoring the Riot launcher and League Lobby (`LeagueClientUx`).
    public static func findLeagueWindow(in windows: [SCWindow]) -> SCWindow? {
        let descriptors = windows.map { window in
            WindowDescriptor(
                windowID: window.windowID,
                bundleIdentifier: window.owningApplication?.bundleIdentifier ?? "",
                applicationName: window.owningApplication?.applicationName ?? "",
                title: window.title ?? "",
                frame: window.frame,
                isOnScreen: window.isOnScreen,
                windowLayer: window.windowLayer
            )
        }
        guard let matched = LeagueWindowMatcher.findGameWindow(in: descriptors) else {
            return nil
        }
        return windows.first { $0.windowID == matched.windowID }
    }
}

extension ScreenCaptureManager: SCStreamOutput, SCStreamDelegate {
    public func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen,
              sampleBuffer.isValid,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else {
            return
        }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
            return
        }

        onFrame?(cgImage)
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        onError?(CaptureError.streamFailed(error.localizedDescription))
    }
}
