import AppKit
import InGameTranslateCore
import SwiftUI

@MainActor
@Observable
final class AppController {
    let coordinator: TranslationPipelineCoordinator
    let overlayController: OverlayPanelController
    let companionController: CompanionWindowController
    let calibrationController: ROICalibrationController
    private(set) var settingsController: SettingsWindowController!

    var onStatusIconRefresh: (() -> Void)?

    init() {
        let coordinator = TranslationPipelineCoordinator()
        self.coordinator = coordinator
        let overlayController = OverlayPanelController(coordinator: coordinator)
        self.overlayController = overlayController
        self.calibrationController = ROICalibrationController()

        var openSettingsClosure: (() -> Void)?
        let companionController = CompanionWindowController(
            coordinator: coordinator,
            onOpenSettings: {
                openSettingsClosure?()
            }
        )
        self.companionController = companionController

        self.settingsController = SettingsWindowController(
            coordinator: coordinator,
            onCalibrate: { [weak self] in self?.startCalibration() },
            onMoveToSecondMonitor: { [weak self] in self?.moveToSecondaryMonitor() },
            onResetOverlayPosition: { [weak self] in self?.resetOverlayPosition() },
            onSyncOverlay: { [weak self] in self?.syncDisplayWindows() }
        )

        openSettingsClosure = { [weak self] in
            self?.openSettings()
        }

        coordinator.onOverlayStateChanged = { [weak self] in
            self?.syncDisplayWindows()
        }

        Task {
            await coordinator.bootstrap()
            self.syncDisplayWindows()
        }
    }

    func openSettings() {
        settingsController.show()
    }

    func syncDisplayWindows() {
        NSApp.appearance = coordinator.settings.appAppearance.nsAppearance
        settingsController?.syncAppearance()
        overlayController.syncWithState()
        companionController.syncWithState()
        onStatusIconRefresh?()
    }

    func startCalibration() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let targetScreen = await self.coordinator.resolveCalibrationScreen()
            let screenSize = targetScreen?.frame.size ?? CGSize(width: 1920, height: 1080)
            let initialROI = self.coordinator.settings.roiStore.roi(for: screenSize)

            self.calibrationController.present(
                on: targetScreen,
                initialROI: initialROI,
                onSave: { [weak self] newROI, calibratedSize in
                    guard let self else { return }
                    Task {
                        await self.coordinator.applyUpdatedROI(newROI, for: calibratedSize)
                    }
                }
            )
        }
    }

    func moveToSecondaryMonitor() {
        let gameDisplayID = coordinator.activeCaptureDisplayID
            ?? (coordinator.settings.preferredCaptureDisplayID == 0 ? nil : coordinator.settings.preferredCaptureDisplayID)
        switch coordinator.settings.presentationMode {
        case .companionWindow:
            companionController.moveToSecondaryMonitor(avoiding: gameDisplayID)
        case .floatingOverlay:
            overlayController.moveToSecondaryMonitor(avoiding: gameDisplayID)
        }
    }

    func resetOverlayPosition() {
        switch coordinator.settings.presentationMode {
        case .companionWindow:
            moveToSecondaryMonitor()
        case .floatingOverlay:
            overlayController.resetPosition()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var appController: AppController!
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu!

    func applicationDidFinishLaunching(_ notification: Notification) {
        ProcessInfo.processInfo.disableAutomaticTermination("InGameTranslate runs continuously in the menu bar and companion window")
        ProcessInfo.processInfo.disableSuddenTermination()

        NSApp.setActivationPolicy(.regular)
        setupMainMenu()

        let controller = AppController()
        self.appController = controller
        controller.onStatusIconRefresh = { [weak self] in
            self?.updateStatusIcon()
        }

        setupStatusItem()
        controller.syncDisplayWindows()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let controller = appController else { return true }
        if controller.coordinator.settings.presentationMode == .companionWindow {
            controller.coordinator.setOverlayVisible(true)
            controller.syncDisplayWindows()
        } else {
            controller.openSettings()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let controller = appController {
            let coordinator = controller.coordinator
            Task { @MainActor in
                await coordinator.shutdownWorkers()
            }
        }
    }

    // MARK: - Menu Bar Status Item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
        self.statusMenu = menu
        updateStatusIcon()
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let symbol = appController?.coordinator.isCapturing == true ? "captions.bubble.fill" : "captions.bubble"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "LOL Translate")
        image?.isTemplate = true
        button.image = image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let controller = appController else { return }
        let coordinator = controller.coordinator
        menu.removeAllItems()

        let statusLine = NSMenuItem(title: "Status: \(coordinator.statusMessage)", action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)

        let captureItem = NSMenuItem(
            title: coordinator.isCapturing ? "Stop Capture" : "Start Capture",
            action: #selector(toggleCaptureAction),
            keyEquivalent: "T"
        )
        captureItem.keyEquivalentModifierMask = [.command, .shift]
        captureItem.target = self
        menu.addItem(captureItem)

        menu.addItem(.separator())

        // Display Mode submenu
        let modeLabel = coordinator.settings.presentationMode == .companionWindow ? "2nd Monitor" : "Overlay"
        let displayMenu = NSMenu()
        for mode in DisplayPresentationMode.allCases {
            let item = NSMenuItem(title: mode.displayName, action: #selector(selectDisplayMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = coordinator.settings.presentationMode == mode ? .on : .off
            displayMenu.addItem(item)
        }
        let displayMenuItem = NSMenuItem(title: "Display Mode: \(modeLabel)", action: nil, keyEquivalent: "")
        displayMenuItem.submenu = displayMenu
        menu.addItem(displayMenuItem)

        let showHideItem = NSMenuItem(
            title: coordinator.isOverlayVisible ? "Hide Chat Window" : "Show Chat Window",
            action: #selector(toggleOverlayVisibilityAction),
            keyEquivalent: ""
        )
        showHideItem.target = self
        menu.addItem(showHideItem)

        if coordinator.settings.presentationMode == .floatingOverlay {
            let lockItem = NSMenuItem(
                title: coordinator.settings.isOverlayClickThrough ? "Unlock Overlay (Move / Resize)" : "Lock Overlay (Click-Through)",
                action: #selector(toggleClickThroughAction),
                keyEquivalent: ""
            )
            lockItem.target = self
            menu.addItem(lockItem)
        } else {
            let pinItem = NSMenuItem(
                title: coordinator.settings.companionAlwaysOnTop ? "Unpin Companion Window" : "Pin Companion Always on Top",
                action: #selector(togglePinCompanionAction),
                keyEquivalent: ""
            )
            pinItem.target = self
            menu.addItem(pinItem)
        }

        if DisplayManager.availableDisplays().count >= 2 {
            let moveItem = NSMenuItem(
                title: "Move Chat Window to 2nd Monitor",
                action: #selector(moveToSecondMonitorAction),
                keyEquivalent: ""
            )
            moveItem.target = self
            menu.addItem(moveItem)
        }

        let calibrateItem = NSMenuItem(
            title: "Calibrate Chat Region…",
            action: #selector(calibrateAction),
            keyEquivalent: ""
        )
        calibrateItem.target = self
        menu.addItem(calibrateItem)

        let clearItem = NSMenuItem(
            title: "Clear Chat Feed",
            action: #selector(clearFeedAction),
            keyEquivalent: ""
        )
        clearItem.target = self
        menu.addItem(clearItem)

        menu.addItem(.separator())

        // Source Language submenu
        let langMenu = NSMenu()
        for lang in SEALanguage.allCases {
            let item = NSMenuItem(title: lang.displayName, action: #selector(selectSourceLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = lang.rawValue
            item.state = coordinator.settings.sourceLanguage == lang ? .on : .off
            langMenu.addItem(item)
        }
        let langMenuItem = NSMenuItem(title: "Source Language: \(coordinator.settings.sourceLanguage.shortBadge)", action: nil, keyEquivalent: "")
        langMenuItem.submenu = langMenu
        menu.addItem(langMenuItem)

        let settingsItem = NSMenuItem(
            title: "Settings & SEA Language Packs…",
            action: #selector(openSettingsAction),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit LOL Translate",
            action: #selector(quitAction),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Main Application Menu (enables Cmd+C/V/A, Cmd+W, Cmd+,, Cmd+Q)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide LOL Translate", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit LOL Translate", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit Menu (for copy/paste inside Settings & Companion Window)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Window Menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowMenu.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Actions

    @objc private func toggleCaptureAction() {
        Task {
            await appController.coordinator.toggleCapture()
            appController.syncDisplayWindows()
        }
    }

    @objc private func selectDisplayMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = DisplayPresentationMode(rawValue: raw) else { return }
        appController.coordinator.settings.presentationMode = mode
        appController.coordinator.setOverlayVisible(true)
        appController.syncDisplayWindows()
    }

    @objc private func toggleOverlayVisibilityAction() {
        appController.coordinator.toggleOverlayVisibility()
        appController.syncDisplayWindows()
    }

    @objc private func toggleClickThroughAction() {
        appController.coordinator.toggleOverlayClickThrough()
        appController.syncDisplayWindows()
    }

    @objc private func togglePinCompanionAction() {
        appController.coordinator.settings.companionAlwaysOnTop.toggle()
        appController.syncDisplayWindows()
    }

    @objc private func moveToSecondMonitorAction() {
        appController.moveToSecondaryMonitor()
    }

    @objc private func calibrateAction() {
        appController.startCalibration()
    }

    @objc private func clearFeedAction() {
        appController.coordinator.clearMessages()
        appController.syncDisplayWindows()
    }

    @objc private func selectSourceLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let lang = SEALanguage(rawValue: raw) else { return }
        appController.coordinator.settings.sourceLanguage = lang
    }

    @objc private func openSettingsAction() {
        appController.openSettings()
    }

    @objc private func quitAction() {
        Task {
            await appController.coordinator.shutdownWorkers()
            NSApp.terminate(nil)
        }
    }
}

@main
enum InGameTranslateEntryPoint {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
