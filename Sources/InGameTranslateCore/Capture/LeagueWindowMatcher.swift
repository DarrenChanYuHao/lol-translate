import CoreGraphics
import Foundation

/// Lightweight window metadata used to distinguish the actual League of Legends match window
/// (`GameClient`) from the Riot launcher and League Lobby (`LeagueClientUx`).
public struct WindowDescriptor: Equatable, Sendable {
    public let windowID: UInt32
    public let bundleIdentifier: String
    public let applicationName: String
    public let title: String
    public let frame: CGRect
    public let isOnScreen: Bool
    public let windowLayer: Int

    public init(
        windowID: UInt32,
        bundleIdentifier: String,
        applicationName: String,
        title: String,
        frame: CGRect,
        isOnScreen: Bool,
        windowLayer: Int = 0
    ) {
        self.windowID = windowID
        self.bundleIdentifier = bundleIdentifier
        self.applicationName = applicationName
        self.title = title
        self.frame = frame
        self.isOnScreen = isOnScreen
        self.windowLayer = windowLayer
    }
}

public enum LeagueWindowMatcher {
    private static let excludedBundleSubstrings: [String] = [
        "leagueclientux",
        "leagueclient",
        "riotclient",
        "autofill",
        "themewidget"
    ]

    /// Returns `true` only for the actual in-game League of Legends match window (`GameClient`),
    /// explicitly rejecting the League Lobby (`LeagueClientUx`) and Riot Client launcher.
    /// Note: macOS League of Legends renders its game window at `CGShieldingWindowLevel` or layer 1000
    /// and reports `isOnScreen == false` whenever unfocused or on a fullscreen Space, so we intentionally
    /// do not require `windowLayer == 0` or `isOnScreen == true` for the dedicated `GameClient` process.
    public static func isLeagueGameWindow(_ window: WindowDescriptor) -> Bool {
        guard window.frame.width >= 600,
              window.frame.height >= 400
        else {
            return false
        }

        let bundle = window.bundleIdentifier.lowercased()
        let appName = window.applicationName.lowercased()
        let title = window.title.lowercased()

        // Explicitly reject Lobby / Riot Client / macOS helper extensions
        if excludedBundleSubstrings.contains(where: { bundle.contains($0) }) {
            return false
        }

        // Exact match for macOS League of Legends in-game client
        if bundle == "com.riotgames.leagueoflegends.gameclient" || bundle.contains("leagueoflegends.gameclient") {
            return true
        }

        if title.contains("league of legends (tm) client") {
            return true
        }

        // Fallback: executable/bundle name without spaces ("LeagueofLegends") paired with a Riot bundle
        if appName == "leagueoflegends" && (bundle.contains("riotgames") || bundle.isEmpty) {
            return true
        }

        return false
    }

    /// Selects the primary (largest, preferring on-screen) in-game League of Legends match window if one is active.
    public static func findGameWindow(in windows: [WindowDescriptor]) -> WindowDescriptor? {
        windows
            .filter(isLeagueGameWindow)
            .sorted { lhs, rhs in
                if lhs.isOnScreen != rhs.isOnScreen { return lhs.isOnScreen }
                let lhsExact = lhs.bundleIdentifier.lowercased().contains("gameclient")
                let rhsExact = rhs.bundleIdentifier.lowercased().contains("gameclient")
                if lhsExact != rhsExact { return lhsExact }
                return (lhs.frame.width * lhs.frame.height) > (rhs.frame.width * rhs.frame.height)
            }
            .first
    }
}
