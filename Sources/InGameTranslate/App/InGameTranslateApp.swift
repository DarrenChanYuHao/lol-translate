import AppKit
import InGameTranslateCore
import Observation
import SwiftUI

@MainActor
final class AppController {
    let coordinator: TranslationPipelineCoordinator
    let overlayController: OverlayPanelController
    let calibrationController: ROICalibrationController

    private(set) lazy var companionController: CompanionWindowController = CompanionWindowController(
        coordinator: coordinator,
        onOpenSettings: { [weak self] in self?.openSettings() },
        onCalibrate: { [weak self] in self?.startCalibration() }
    )

    private(set) lazy var settingsController: SettingsWindowController = SettingsWindowController(
        coordinator: coordinator,
        onCalibrate: { [weak self] in self?.startCalibration() },
        onMoveToSecondMonitor: { [weak self] in self?.moveToSecondaryMonitor() },
        onResetOverlayPosition: { [weak self] in self?.resetOverlayPosition() }
    )

    var onStatusIconRefresh: (() -> Void)?

    init() {
        let coordinator = TranslationPipelineCoordinator()
        self.coordinator = coordinator
        self.overlayController = OverlayPanelController(coordinator: coordinator)
        self.calibrationController = ROICalibrationController()

        startObservingWindowState()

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
        settingsController.syncAppearance()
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
        let gameDisplayID = coordinator.activeCaptureDisplayID ?? coordinator.settings.preferredCaptureDisplayID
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

    private func startObservingWindowState() {
        withObservationTracking {
            _ = coordinator.captureState
            _ = coordinator.isOverlayVisible
            _ = coordinator.messages.isEmpty
            _ = coordinator.settings.presentationMode
            _ = coordinator.settings.appAppearance
            _ = coordinator.settings.isOverlayClickThrough
            _ = coordinator.settings.companionAlwaysOnTop
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.syncDisplayWindows()
                self.startObservingWindowState()
            }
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
        appController?.coordinator.terminateWorkersImmediately()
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

    private func makeMenuItem(
        title: String,
        action: Selector? = nil,
        key: String = "",
        modifiers: NSEvent.ModifierFlags = [],
        representedObject: Any? = nil,
        state: NSControl.StateValue = .off
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !modifiers.isEmpty {
            item.keyEquivalentModifierMask = modifiers
        }
        if action != nil {
            item.target = self
        }
        item.representedObject = representedObject
        item.state = state
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let controller = appController else { return }
        let coordinator = controller.coordinator
        menu.removeAllItems()

        let statusLine = makeMenuItem(title: "Status: \(coordinator.statusMessage)")
        statusLine.isEnabled = false
        menu.addItem(statusLine)

        menu.addItem(makeMenuItem(
            title: coordinator.isCapturing ? "Stop Capture" : "Start Capture",
            action: #selector(toggleCaptureAction),
            key: "T",
            modifiers: [.command, .shift]
        ))

        menu.addItem(.separator())

        let modeLabel = coordinator.settings.presentationMode == .companionWindow ? "2nd Monitor" : "Overlay"
        let displayMenu = NSMenu()
        for mode in DisplayPresentationMode.allCases {
            displayMenu.addItem(makeMenuItem(
                title: mode.displayName,
                action: #selector(selectDisplayMode(_:)),
                representedObject: mode,
                state: coordinator.settings.presentationMode == mode ? .on : .off
            ))
        }
        let displayMenuItem = makeMenuItem(title: "Display Mode: \(modeLabel)")
        displayMenuItem.submenu = displayMenu
        menu.addItem(displayMenuItem)

        menu.addItem(makeMenuItem(
            title: coordinator.isOverlayVisible ? "Hide Chat Window" : "Show Chat Window",
            action: #selector(toggleOverlayVisibilityAction)
        ))

        if coordinator.settings.presentationMode == .floatingOverlay {
            menu.addItem(makeMenuItem(
                title: coordinator.settings.isOverlayClickThrough ? "Unlock Overlay (Move / Resize)" : "Lock Overlay (Click-Through)",
                action: #selector(toggleClickThroughAction)
            ))
        } else {
            menu.addItem(makeMenuItem(
                title: coordinator.settings.companionAlwaysOnTop ? "Unpin Companion Window" : "Pin Companion Always on Top",
                action: #selector(togglePinCompanionAction)
            ))
        }

        if DisplayManager.availableDisplays().count >= 2 {
            menu.addItem(makeMenuItem(
                title: "Move Chat Window to 2nd Monitor",
                action: #selector(moveToSecondMonitorAction)
            ))
        }

        menu.addItem(makeMenuItem(title: "Calibrate Chat Region…", action: #selector(calibrateAction)))
        menu.addItem(makeMenuItem(title: "Clear Chat Feed", action: #selector(clearFeedAction)))

        menu.addItem(.separator())

        let langMenu = NSMenu()
        for lang in SEALanguage.allCases {
            langMenu.addItem(makeMenuItem(
                title: lang.displayName,
                action: #selector(selectSourceLanguage(_:)),
                representedObject: lang,
                state: coordinator.settings.sourceLanguage == lang ? .on : .off
            ))
        }
        let langMenuItem = makeMenuItem(title: "Source Language: \(coordinator.settings.sourceLanguage.shortBadge)")
        langMenuItem.submenu = langMenu
        menu.addItem(langMenuItem)

        menu.addItem(makeMenuItem(
            title: "Settings & SEA Language Packs…",
            action: #selector(openSettingsAction),
            key: ","
        ))

        menu.addItem(.separator())

        menu.addItem(makeMenuItem(title: "Quit LOL Translate", action: #selector(quitAction), key: "q"))
    }

    // MARK: - Main Application Menu (enables Cmd+C/V/A, Cmd+W, Cmd+,, Cmd+Q)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(makeMenuItem(title: "Settings…", action: #selector(openSettingsAction), key: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide LOL Translate", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(.separator())
        appMenu.addItem(makeMenuItem(title: "Quit LOL Translate", action: #selector(quitAction), key: "q"))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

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
        Task { await appController.coordinator.toggleCapture() }
    }

    @objc private func selectDisplayMode(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? DisplayPresentationMode else { return }
        appController.coordinator.settings.presentationMode = mode
        appController.coordinator.setOverlayVisible(true)
    }

    @objc private func toggleOverlayVisibilityAction() {
        appController.coordinator.toggleOverlayVisibility()
    }

    @objc private func toggleClickThroughAction() {
        appController.coordinator.toggleOverlayClickThrough()
    }

    @objc private func togglePinCompanionAction() {
        appController.coordinator.settings.companionAlwaysOnTop.toggle()
    }

    @objc private func moveToSecondMonitorAction() {
        appController.moveToSecondaryMonitor()
    }

    @objc private func calibrateAction() {
        appController.startCalibration()
    }

    @objc private func clearFeedAction() {
        appController.coordinator.clearMessages()
    }

    @objc private func selectSourceLanguage(_ sender: NSMenuItem) {
        guard let lang = sender.representedObject as? SEALanguage else { return }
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
        #if DEBUG
        if let idx = CommandLine.arguments.firstIndex(of: "--ui-snapshot"),
           idx + 1 < CommandLine.arguments.count {
            let outDir = CommandLine.arguments[idx + 1]
            let delegate = UISnapshotDelegate(outputDirectory: outDir)
            app.delegate = delegate
            withExtendedLifetime(delegate) {
                app.run()
            }
            return
        }
        #endif
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
