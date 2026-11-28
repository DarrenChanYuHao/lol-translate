import AppKit
import CoreGraphics
import Foundation
import InGameTranslateCore
import Observation

public enum CaptureState: Equatable, Sendable {
    case idle
    case waitingForLeague
    case attached(AttachedCaptureInfo)

    public var isCapturing: Bool { self != .idle }
    public var isWaitingForGame: Bool { self == .waitingForLeague }
    public var attachedInfo: AttachedCaptureInfo? {
        if case .attached(let info) = self { return info }
        return nil
    }
}

/// Owns ScreenCaptureKit stream lifecycle, League match auto-attach polling, and ROI updates.
@MainActor
@Observable
public final class CaptureSessionController {
    public private(set) var state: CaptureState = .idle
    public private(set) var statusMessage: String = "Ready"
    public private(set) var lastError: String?
    public private(set) var hasScreenRecordingPermission: Bool = ScreenCaptureManager.hasScreenRecordingPermission()

    private let captureManager = ScreenCaptureManager()
    private let settings: AppSettings
    private var leagueWatchTask: Task<Void, Never>?

    public init(settings: AppSettings) {
        self.settings = settings
    }

    public func refreshPermissionStatus() {
        hasScreenRecordingPermission = ScreenCaptureManager.hasScreenRecordingPermission()
    }

    public func requestPermission() {
        ScreenCaptureManager.requestScreenRecordingPermission()
        refreshPermissionStatus()
    }

    public func start(
        onFrame: @escaping @Sendable (CGImage) -> Void,
        onMatchReset: @escaping @MainActor () -> Void
    ) async {
        await stop()
        lastError = nil
        refreshPermissionStatus()

        guard ScreenCaptureManager.hasScreenRecordingPermission() else {
            ScreenCaptureManager.requestScreenRecordingPermission()
            refreshPermissionStatus()
            lastError = CaptureError.permissionDenied.localizedDescription
            statusMessage = "Screen Recording permission required"
            return
        }

        if settings.captureMode == .screenRegion {
            do {
                let info = try await attachStream(mode: .screenRegion, onFrame: onFrame, onMatchReset: onMatchReset)
                state = .attached(info)
                statusMessage = "Listening to screen region…"
            } catch {
                state = .idle
                lastError = error.localizedDescription
                statusMessage = "Could not start capture"
            }
            return
        }

        if await tryAttachLeagueGame(onFrame: onFrame, onMatchReset: onMatchReset) {
            statusMessage = "Listening to League match…"
        } else {
            state = .waitingForLeague
            statusMessage = "Waiting for League match to start…"
        }
        startLeagueWatchLoop(onFrame: onFrame, onMatchReset: onMatchReset)
    }

    public func stop() async {
        leagueWatchTask?.cancel()
        leagueWatchTask = nil
        await captureManager.stop()
        state = .idle
        statusMessage = "Paused"
    }

    public func applyUpdatedROI(_ roi: NormalizedRect, for size: CGSize) async {
        settings.roiStore.setROI(roi, for: size)
        guard let attached = state.attachedInfo else { return }
        let activeSize = attached.contentSize.width > 0 ? attached.contentSize : size
        let resolved = settings.roiStore.roi(for: activeSize)
        await captureManager.updateROI(resolved, fps: settings.captureFPS)
    }

    public func applyUpdatedFPS() async {
        guard let attached = state.attachedInfo else { return }
        let resolved = attached.contentSize.width > 0
            ? settings.roiStore.roi(for: attached.contentSize)
            : settings.roiStore.fallbackROI
        await captureManager.updateROI(resolved, fps: settings.captureFPS)
    }

    public func resolveCalibrationScreen() async -> NSScreen? {
        if settings.captureMode == .leagueWindow,
           let leagueDisplayID = await captureManager.locateLeagueGameDisplayID(),
           let leagueScreen = DisplayManager.screen(for: leagueDisplayID) {
            return leagueScreen
        }
        if let preferredID = settings.preferredCaptureDisplayID,
           let preferred = DisplayManager.screen(for: preferredID) {
            return preferred
        }
        return DisplayManager.primaryScreen() ?? NSScreen.main
    }

    private func attachStream(
        mode: CaptureTargetMode,
        onFrame: @escaping @Sendable (CGImage) -> Void,
        onMatchReset: @escaping @MainActor () -> Void
    ) async throws -> AttachedCaptureInfo {
        let storeSnapshot = settings.roiStore
        return try await captureManager.start(
            mode: mode,
            preferredDisplayID: settings.preferredCaptureDisplayID,
            roiResolver: { size in storeSnapshot.roi(for: size) },
            fps: settings.captureFPS,
            onFrame: onFrame,
            onError: { [weak self] error in
                Task { @MainActor [weak self] in
                    await self?.handleStreamStopped(error: error, onMatchReset: onMatchReset)
                }
            }
        )
    }

    private func tryAttachLeagueGame(
        onFrame: @escaping @Sendable (CGImage) -> Void,
        onMatchReset: @escaping @MainActor () -> Void
    ) async -> Bool {
        do {
            var info = try await attachStream(mode: .leagueWindow, onFrame: onFrame, onMatchReset: onMatchReset)
            let inspection = await captureManager.inspectAttachedLeagueWindow()
            if let frameSize = inspection.frameSize, frameSize.width > 0, frameSize.height > 0 {
                info = AttachedCaptureInfo(
                    contentSize: frameSize,
                    displayID: info.displayID,
                    displayName: info.displayName,
                    scaleFactor: info.scaleFactor
                )
            }
            state = .attached(info)
            lastError = nil
            return true
        } catch CaptureError.leagueWindowNotFound {
            return false
        } catch CaptureError.permissionDenied {
            lastError = CaptureError.permissionDenied.localizedDescription
            state = .idle
            statusMessage = "Screen Recording permission required"
            leagueWatchTask?.cancel()
            leagueWatchTask = nil
            return false
        } catch {
            return false
        }
    }

    private func handleStreamStopped(error: Error, onMatchReset: @escaping @MainActor () -> Void) async {
        guard state.isCapturing else { return }

        if settings.captureMode == .leagueWindow {
            await transitionToWaitingForLeague(onMatchReset: onMatchReset)
        } else {
            state = .idle
            lastError = error.localizedDescription
            statusMessage = "Capture stopped"
        }
    }

    private func transitionToWaitingForLeague(onMatchReset: @escaping @MainActor () -> Void) async {
        await captureManager.stop()
        state = .waitingForLeague
        statusMessage = "Match ended — waiting for next League match…"
        onMatchReset()
    }

    private func startLeagueWatchLoop(
        onFrame: @escaping @Sendable (CGImage) -> Void,
        onMatchReset: @escaping @MainActor () -> Void
    ) {
        leagueWatchTask?.cancel()
        leagueWatchTask = Task { @MainActor [weak self] in
            var wasOnScreen = false
            var onScreenWithoutFramesSince: Date?
            var frameCountWhenBecameOnScreen = 0

            while let self, !Task.isCancelled, self.state.isCapturing, self.settings.captureMode == .leagueWindow {
                switch self.state {
                case .idle:
                    return

                case .waitingForLeague:
                    wasOnScreen = false
                    onScreenWithoutFramesSince = nil
                    frameCountWhenBecameOnScreen = 0
                    if await self.tryAttachLeagueGame(onFrame: onFrame, onMatchReset: onMatchReset) {
                        self.statusMessage = "Listening to League match…"
                    }
                    try? await Task.sleep(for: .seconds(1.5))

                case .attached(let currentInfo):
                    let inspection = await self.captureManager.inspectAttachedLeagueWindow()
                    if !inspection.alive {
                        if inspection.replacementWindowID != nil,
                           await self.tryAttachLeagueGame(onFrame: onFrame, onMatchReset: onMatchReset) {
                            wasOnScreen = false
                            onScreenWithoutFramesSince = nil
                            frameCountWhenBecameOnScreen = 0
                            self.statusMessage = "Listening to League match…"
                        } else {
                            await self.transitionToWaitingForLeague(onMatchReset: onMatchReset)
                        }
                    } else if inspection.replacementWindowID != nil {
                        // Loading screen window was replaced by a newer GameClient match window.
                        if await self.tryAttachLeagueGame(onFrame: onFrame, onMatchReset: onMatchReset) {
                            wasOnScreen = false
                            onScreenWithoutFramesSince = nil
                            frameCountWhenBecameOnScreen = 0
                            self.statusMessage = "Listening to League match…"
                        }
                    } else {
                        if let newSize = inspection.frameSize,
                           newSize.width > 0, newSize.height > 0,
                           (abs(newSize.width - currentInfo.contentSize.width) > 2
                            || abs(newSize.height - currentInfo.contentSize.height) > 2) {
                            let updated = AttachedCaptureInfo(
                                contentSize: newSize,
                                displayID: currentInfo.displayID,
                                displayName: currentInfo.displayName,
                                scaleFactor: currentInfo.scaleFactor
                            )
                            self.state = .attached(updated)
                            let resolvedROI = self.settings.roiStore.roi(for: newSize)
                            await self.captureManager.updateROI(
                                resolvedROI,
                                fps: self.settings.captureFPS,
                                contentSizeOverride: newSize
                            )
                        }

                        // Self-heal stalled SCStream after League's loading-screen -> fullscreen transition
                        // or after returning from Alt-Tab: if GameClient is on-screen for >= 4s with no new frames,
                        // transparently re-attach a fresh SCStream without wiping match state.
                        let health = self.captureManager.streamHealth()
                        if inspection.isOnScreen {
                            if !wasOnScreen {
                                wasOnScreen = true
                                frameCountWhenBecameOnScreen = health.framesReceived
                                onScreenWithoutFramesSince = Date()
                            } else if health.framesReceived > frameCountWhenBecameOnScreen {
                                onScreenWithoutFramesSince = nil
                            } else if let stalledSince = onScreenWithoutFramesSince,
                                      Date().timeIntervalSince(stalledSince) >= 4.0 {
                                if await self.tryAttachLeagueGame(onFrame: onFrame, onMatchReset: onMatchReset) {
                                    wasOnScreen = false
                                    onScreenWithoutFramesSince = nil
                                    frameCountWhenBecameOnScreen = 0
                                }
                            }
                        } else {
                            wasOnScreen = false
                            onScreenWithoutFramesSince = nil
                        }
                    }
                    try? await Task.sleep(for: .seconds(2.0))
                }
            }
        }
    }
}
