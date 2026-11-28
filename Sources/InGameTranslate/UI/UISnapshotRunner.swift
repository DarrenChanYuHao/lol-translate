#if DEBUG
import AppKit
import Foundation
import InGameTranslateCore
import SwiftUI

/// Renders real AppKit windows (with native macOS traffic lights, materials, and shadows) to PNGs for visual UI auditing.
@MainActor
final class UISnapshotDelegate: NSObject, NSApplicationDelegate {
    private let outputDirectory: String
    private var retainedWindows: [NSWindow] = []

    init(outputDirectory: String) {
        self.outputDirectory = outputDirectory
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        Task { @MainActor in
            await runSnapshots()
            NSApp.terminate(nil)
        }
    }

    private func runSnapshots() async {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)

        let suiteName = "com.darren.ingametranslate.snapshot.\(UUID().uuidString)"
        guard let tempDefaults = UserDefaults(suiteName: suiteName) else { return }
        defer { tempDefaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: tempDefaults)
        settings.presentationMode = .companionWindow
        settings.showOriginalText = true
        settings.overlayFontSize = 13
        settings.roiStore.setROI(.defaultLeagueChat, for: CGSize(width: 2560, height: 1440))
        settings.roiStore.setROI(.defaultLeagueChat, for: CGSize(width: 1920, height: 1080))

        let coordinator = TranslationPipelineCoordinator(settings: settings)
        await coordinator.bootstrap()

        let sampleMessages: [ChatMessage] = [
            ChatMessage(
                channel: .team,
                sender: "FakerVN",
                champion: "Ahri",
                originalText: "打野来中路抓一下，对面没闪现",
                translatedText: "Jungler come gank mid, enemy has no flash",
                detectedLanguage: .chineseSimplified,
                status: .translated
            ),
            ChatMessage(
                channel: .team,
                sender: "Lee Sin",
                champion: "Lee Sin",
                originalText: "giúp mình ăn rồng với anh em",
                translatedText: "Help me take dragon guys",
                detectedLanguage: .vietnamese,
                status: .translated
            ),
            ChatMessage(
                channel: .team,
                sender: "Somchai",
                champion: "Lux",
                originalText: "ป่ามาช่วยกลางหน่อย ไม่มีแฟลช",
                translatedText: "Jungler come help mid, enemy has no flash",
                detectedLanguage: .thai,
                status: .translated
            ),
            ChatMessage(
                channel: .party,
                sender: "Budi",
                champion: "Jinx",
                originalText: "bantu bot dong jangan farm terus",
                translatedText: "Help bot please, stop farming",
                detectedLanguage: .indonesian,
                status: .translated
            ),
            ChatMessage(
                channel: .team,
                sender: "Jun",
                champion: "Zed",
                originalText: "tulong sa mid lods walang flash kalaban",
                translatedText: "Help mid bro, enemy has no flash",
                detectedLanguage: .tagalog,
                status: .translated
            ),
            ChatMessage(
                channel: .all,
                sender: "Hide on bush",
                champion: "Yasuo",
                originalText: "미드 갱 좀 와주세요 플래시 없어요",
                translatedText: "Please come gank mid, no flash",
                detectedLanguage: .korean,
                status: .translated
            )
        ]

        // 1. Companion Window — Dark & Light (populated + empty)
        let companion = CompanionWindowController(
            coordinator: coordinator,
            onOpenSettings: {},
            onCalibrate: {}
        )
        let companionFrame = CGRect(x: 120, y: 180, width: 460, height: 610)
        if let compWindow = NSApp.windows.first {
            compWindow.setFrame(companionFrame, display: true)
            retainedWindows.append(compWindow)
            NSApp.activate(ignoringOtherApps: true)

            settings.appAppearance = .dark
            NSApp.appearance = AppAppearance.dark.nsAppearance
            coordinator.seedPreviewMessages([])
            companion.syncWithState()
            compWindow.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(350))
            capture(window: compWindow, name: "01_companion_empty_dark.png")

            coordinator.seedPreviewMessages(sampleMessages)
            companion.syncWithState()
            compWindow.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(450))
            capture(window: compWindow, name: "02_companion_populated_dark.png")

            settings.appAppearance = .light
            NSApp.appearance = AppAppearance.light.nsAppearance
            companion.syncWithState()
            compWindow.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(350))
            capture(window: compWindow, name: "03_companion_populated_light.png")

            compWindow.orderOut(nil)
        }

        // 2. Settings Window — all 4 tabs in Dark Mode + Languages in Light Mode
        let sections: [(SettingsSection, AppAppearance, String)] = [
            (.capture, .dark, "04_settings_capture_dark.png"),
            (.languages, .dark, "05_settings_languages_dark.png"),
            (.display, .dark, "06_settings_display_dark.png"),
            (.testBench, .dark, "07_settings_testbench_dark.png"),
            (.languages, .light, "08_settings_languages_light.png")
        ]

        for (section, appearance, filename) in sections {
            settings.appAppearance = appearance
            NSApp.appearance = appearance.nsAppearance
            let win = HideOnCloseWindow(
                contentRect: NSRect(x: 160, y: 120, width: 780, height: 660),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            win.backgroundColor = .windowBackgroundColor
            win.appearance = appearance.nsAppearance
            let view = SettingsView(
                coordinator: coordinator,
                initialSection: section,
                onCalibrate: {},
                onMoveToSecondMonitor: {},
                onResetOverlayPosition: {}
            )
            let hosting = NSHostingView(rootView: view)
            hosting.safeAreaRegions = []
            hosting.frame = win.contentView?.bounds ?? NSRect(x: 0, y: 0, width: 780, height: 660)
            hosting.autoresizingMask = [.width, .height]
            win.contentView = hosting
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
            retainedWindows.append(win)
            try? await Task.sleep(for: .milliseconds(400))
            capture(window: win, name: filename)
            win.orderOut(nil)
        }

        // 3. Settings Display tab in Floating Overlay mode (shows Overlay Style swatches + ColorPicker)
        settings.appAppearance = .dark
        NSApp.appearance = AppAppearance.dark.nsAppearance
        settings.presentationMode = .floatingOverlay
        settings.overlayBackgroundColor = .hudNavy
        settings.overlayTextColor = .textWarm
        settings.overlayOpacity = 0.82
        do {
            let win = HideOnCloseWindow(
                contentRect: NSRect(x: 160, y: 120, width: 780, height: 680),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            win.backgroundColor = .windowBackgroundColor
            win.appearance = AppAppearance.dark.nsAppearance
            let hosting = NSHostingView(rootView: SettingsView(
                coordinator: coordinator,
                initialSection: .display,
                onCalibrate: {},
                onMoveToSecondMonitor: {},
                onResetOverlayPosition: {}
            ))
            hosting.safeAreaRegions = []
            hosting.frame = win.contentView?.bounds ?? NSRect(x: 0, y: 0, width: 780, height: 680)
            hosting.autoresizingMask = [.width, .height]
            win.contentView = hosting
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
            retainedWindows.append(win)
            try? await Task.sleep(for: .milliseconds(400))
            capture(window: win, name: "06b_settings_display_overlay_dark.png")
            win.orderOut(nil)
        }

        // 4. Floating Overlay — Unlocked with custom Navy + Cream colors
        settings.isOverlayClickThrough = false
        settings.overlayFrame = CGRect(x: 160, y: 240, width: 440, height: 280)
        let overlay = OverlayPanelController(coordinator: coordinator)
        overlay.syncWithState()
        if let panel = NSApp.windows.first(where: { $0 is NSPanel }) {
            retainedWindows.append(panel)
            try? await Task.sleep(for: .milliseconds(350))
            capture(window: panel, name: "09_overlay_unlocked_dark.png")
            panel.orderOut(nil)
        }
    }

    private func capture(window: NSWindow, name: String) {
        let path = (outputDirectory as NSString).appendingPathComponent(name)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        proc.arguments = ["-l", "\(window.windowNumber)", "-x", path]
        try? proc.run()
        proc.waitUntilExit()
    }
}
#endif
