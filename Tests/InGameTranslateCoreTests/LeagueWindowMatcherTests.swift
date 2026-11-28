import CoreGraphics
import Testing
@testable import InGameTranslateCore

@Suite("LeagueWindowMatcher")
struct LeagueWindowMatcherTests {
    @Test("Rejects Riot Client and League Lobby (LeagueClientUx) windows")
    func rejectsLobbyAndLauncherWindows() {
        let windows = [
            WindowDescriptor(
                windowID: 1,
                bundleIdentifier: "com.riotgames.RiotGames.RiotClient",
                applicationName: "Riot Client",
                title: "Riot Client",
                frame: CGRect(x: 0, y: 0, width: 1280, height: 720),
                isOnScreen: true
            ),
            WindowDescriptor(
                windowID: 2,
                bundleIdentifier: "com.riotgames.LeagueofLegends.LeagueClientUx",
                applicationName: "League of Legends",
                title: "League of Legends",
                frame: CGRect(x: 0, y: 0, width: 1280, height: 720),
                isOnScreen: true
            ),
            WindowDescriptor(
                windowID: 3,
                bundleIdentifier: "com.riotgames.LeagueofLegends.LeagueClient",
                applicationName: "League of Legends",
                title: "League of Legends",
                frame: CGRect(x: 0, y: 0, width: 1280, height: 720),
                isOnScreen: true
            ),
            WindowDescriptor(
                windowID: 4,
                bundleIdentifier: "com.apple.SafariPlatformSupport.Helper",
                applicationName: "AutoFill (League of Legends)",
                title: "",
                frame: CGRect(x: 0, y: 0, width: 800, height: 600),
                isOnScreen: true
            )
        ]

        #expect(LeagueWindowMatcher.findGameWindow(in: windows) == nil)
    }

    @Test("Selects actual GameClient match window even while LeagueClientUx lobby is open")
    func selectsGameClientOverLobby() {
        let lobby = WindowDescriptor(
            windowID: 10,
            bundleIdentifier: "com.riotgames.LeagueofLegends.LeagueClientUx",
            applicationName: "League of Legends",
            title: "League of Legends",
            frame: CGRect(x: 0, y: 0, width: 1600, height: 900),
            isOnScreen: true
        )
        let game = WindowDescriptor(
            windowID: 1747,
            bundleIdentifier: "com.riotgames.LeagueofLegends.GameClient",
            applicationName: "League Of Legends",
            title: "",
            frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            isOnScreen: true,
            windowLayer: 2147483628
        )

        let found = LeagueWindowMatcher.findGameWindow(in: [lobby, game])
        #expect(found?.windowID == 1747)
    }

    @Test("Matches unfocused or fullscreen-space GameClient window even when isOnScreen is false")
    func matchesOffscreenGameClient() {
        let lobby = WindowDescriptor(
            windowID: 225,
            bundleIdentifier: "com.riotgames.LeagueofLegends.LeagueClientUx",
            applicationName: "League of Legends",
            title: "",
            frame: CGRect(x: 597, y: 377, width: 1280, height: 720),
            isOnScreen: true
        )
        let game = WindowDescriptor(
            windowID: 2273,
            bundleIdentifier: "com.riotgames.LeagueofLegends.GameClient",
            applicationName: "League Of Legends",
            title: "League of Legends (TM) Client",
            frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            isOnScreen: false,
            windowLayer: 1000
        )

        let found = LeagueWindowMatcher.findGameWindow(in: [lobby, game])
        #expect(found?.windowID == 2273)
    }
}
