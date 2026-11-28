import AppKit
import CoreGraphics
import CoreImage
import CoreMedia
import Foundation
import InGameTranslateCore
import os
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

public struct LeagueWindowInspection: Sendable {
    public let alive: Bool
    public let isOnScreen: Bool
    public let frameSize: CGSize?
    public let replacementWindowID: CGWindowID?
}

private final class CaptureCallbackBox: Sendable {
    struct State: Sendable {
        var onFrame: (@Sendable (CGImage) -> Void)?
        var onError: (@Sendable (Error) -> Void)?
        var framesReceived: Int = 0
        var lastFrameAt: Date?
    }

    private let lock = OSAllocatedUnfairLock(initialState: State())

    func set(onFrame: (@Sendable (CGImage) -> Void)?, onError: (@Sendable (Error) -> Void)?) {
        lock.withLock { state in
            state.onFrame = onFrame
            state.onError = onError
            state.framesReceived = 0
            state.lastFrameAt = nil
        }
    }

    func emitFrame(_ image: CGImage) {
        let handler = lock.withLock { state -> (@Sendable (CGImage) -> Void)? in
            state.framesReceived += 1
            state.lastFrameAt = Date()
            return state.onFrame
        }
        handler?(image)
    }

    func emitError(_ error: Error) {
        let handler = lock.withLock { $0.onError }
        handler?(error)
    }

    func health() -> (framesReceived: Int, lastFrameAt: Date?) {
        lock.withLock { ($0.framesReceived, $0.lastFrameAt) }
    }
}

private final class PixelBufferRenderer: @unchecked Sendable {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    func makeCGImage(from pixelBuffer: CVPixelBuffer) -> CGImage? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        return ciContext.createCGImage(ciImage, from: ciImage.extent)
    }
}

/// Captures frames from either the League of Legends game window or a calibrated screen region
/// using Apple's ScreenCaptureKit while automatically excluding this app's own windows.
@MainActor
public final class ScreenCaptureManager: NSObject {
    private let videoQueue = DispatchQueue(label: "com.darren.ingametranslate.capture", qos: .userInitiated)
    private let renderer = PixelBufferRenderer()
    private let callbacks = CaptureCallbackBox()

    private var stream: SCStream?
    private var currentContentSize: CGSize = .zero
    private var currentScaleFactor: CGFloat = 2.0
    private var attachedWindowID: CGWindowID?

    public nonisolated static func hasScreenRecordingPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    public nonisolated static func requestScreenRecordingPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    /// Returns the display ID of the monitor currently hosting League of Legends, if a match window is active.
    public func locateLeagueGameDisplayID() async -> CGDirectDisplayID? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false),
              let leagueWindow = Self.findLeagueWindow(in: content.windows)
        else {
            return nil
        }
        guard let screen = DisplayManager.screen(containingCGFrame: leagueWindow.frame) else { return nil }
        return DisplayManager.displayID(for: screen)
    }

    /// Checks whether the currently attached League game window is still alive (even when unfocused/fullscreen),
    /// whether it is currently on-screen, its latest frame size, and if a newer GameClient window replaced it.
    public func inspectAttachedLeagueWindow() async -> LeagueWindowInspection {
        guard let attachedWindowID else {
            return LeagueWindowInspection(alive: false, isOnScreen: false, frameSize: nil, replacementWindowID: nil)
        }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else {
            return LeagueWindowInspection(alive: false, isOnScreen: false, frameSize: nil, replacementWindowID: nil)
        }
        if let match = content.windows.first(where: { $0.windowID == attachedWindowID }) {
            let bestWindow = Self.findLeagueWindow(in: content.windows)
            let replacement = (bestWindow != nil && bestWindow?.windowID != attachedWindowID) ? bestWindow?.windowID : nil
            return LeagueWindowInspection(
                alive: true,
                isOnScreen: match.isOnScreen,
                frameSize: match.frame.size,
                replacementWindowID: replacement
            )
        }
        let replacement = Self.findLeagueWindow(in: content.windows)?.windowID
        return LeagueWindowInspection(alive: false, isOnScreen: false, frameSize: nil, replacementWindowID: replacement)
    }

    public func streamHealth() -> (framesReceived: Int, lastFrameAt: Date?) {
        callbacks.health()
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
            shareableContent = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: mode != .leagueWindow
            )
        } catch {
            throw CaptureError.permissionDenied
        }

        let (filter, info, windowID) = try buildFilter(
            from: shareableContent,
            mode: mode,
            preferredDisplayID: preferredDisplayID
        )

        self.currentContentSize = info.contentSize
        self.currentScaleFactor = info.scaleFactor
        self.attachedWindowID = windowID
        self.callbacks.set(onFrame: onFrame, onError: onError)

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
        callbacks.set(onFrame: nil, onError: nil)
        if let existing {
            try? await existing.stopCapture()
        }
    }

    private func buildFilter(
        from content: SCShareableContent,
        mode: CaptureTargetMode,
        preferredDisplayID: CGDirectDisplayID?
    ) throws -> (SCContentFilter, AttachedCaptureInfo, CGWindowID?) {
        switch mode {
        case .leagueWindow:
            guard let leagueWindow = Self.findLeagueWindow(in: content.windows) else {
                throw CaptureError.leagueWindowNotFound
            }
            let filter = SCContentFilter(desktopIndependentWindow: leagueWindow)
            let frame = leagueWindow.frame
            let size = CGSize(width: frame.width, height: frame.height)
            let screen = DisplayManager.screen(containingCGFrame: frame)
            let info = AttachedCaptureInfo(
                contentSize: size,
                displayID: screen.flatMap(DisplayManager.displayID(for:)),
                displayName: screen?.localizedName,
                scaleFactor: screen?.backingScaleFactor ?? 2.0
            )
            return (filter, info, leagueWindow.windowID)

        case .screenRegion:
            let display: SCDisplay?
            if let preferredDisplayID {
                display = content.displays.first { $0.displayID == preferredDisplayID } ?? content.displays.first
            } else {
                display = content.displays.first
            }
            guard let display else {
                throw CaptureError.noDisplayFound
            }
            let myPID = ProcessInfo.processInfo.processIdentifier
            let excludedApps = content.applications.filter { $0.processID == myPID }
            let filter = SCContentFilter(
                display: display,
                excludingApplications: excludedApps,
                exceptingWindows: []
            )
            let size = CGSize(width: CGFloat(display.width), height: CGFloat(display.height))
            let displayID = display.displayID
            let screen = DisplayManager.screen(for: displayID)
            let info = AttachedCaptureInfo(
                contentSize: size,
                displayID: displayID,
                displayName: screen?.localizedName,
                scaleFactor: screen?.backingScaleFactor ?? 2.0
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

        let targetWidth = min(max(Int(cropRect.width * scaleFactor), 64), 1920)
        let targetHeight = min(max(Int(cropRect.height * scaleFactor), 32), 1080)
        config.width = targetWidth
        config.height = targetHeight
        return config
    }

    public nonisolated static func findLeagueWindow(in windows: [SCWindow]) -> SCWindow? {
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
    public nonisolated func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen,
              sampleBuffer.isValid,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let cgImage = renderer.makeCGImage(from: pixelBuffer)
        else {
            return
        }

        callbacks.emitFrame(cgImage)
    }

    public nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        callbacks.emitError(CaptureError.streamFailed(error.localizedDescription))
    }
}
