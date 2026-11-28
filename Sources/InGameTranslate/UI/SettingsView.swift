import InGameTranslateCore
import SwiftUI
@preconcurrency import Translation

public struct SettingsView: View {
    @Bindable var coordinator: TranslationPipelineCoordinator
    let onCalibrate: () -> Void
    let onMoveToSecondMonitor: () -> Void
    let onResetOverlayPosition: () -> Void

    @State private var displays: [DisplayInfo] = DisplayManager.availableDisplays()

    public init(
        coordinator: TranslationPipelineCoordinator,
        onCalibrate: @escaping () -> Void,
        onMoveToSecondMonitor: @escaping () -> Void,
        onResetOverlayPosition: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.onCalibrate = onCalibrate
        self.onMoveToSecondMonitor = onMoveToSecondMonitor
        self.onResetOverlayPosition = onResetOverlayPosition
    }

    public var body: some View {
        TabView {
            CaptureSettingsTab(
                coordinator: coordinator,
                displays: $displays,
                onCalibrate: onCalibrate
            )
            .tabItem { Label("Capture", systemImage: "viewfinder") }

            LanguagesSettingsTab(coordinator: coordinator)
                .tabItem { Label("SEA Languages", systemImage: "globe.asia.australia") }

            DisplaySettingsTab(
                coordinator: coordinator,
                displays: displays,
                onMoveToSecondMonitor: onMoveToSecondMonitor,
                onResetOverlayPosition: onResetOverlayPosition
            )
            .tabItem { Label("Display & Overlay", systemImage: "display.2") }

            TestBenchSettingsTab(coordinator: coordinator)
                .tabItem { Label("Test Bench", systemImage: "text.bubble") }
        }
        .padding(16)
        .frame(width: 640, height: 570)
        .preferredColorScheme(coordinator.settings.appAppearance.colorScheme)
        .translationTask(coordinator.translationService.downloadConfiguration) { session in
            await coordinator.translationService.handlePreparationTask(session: session)
        }
        .onAppear {
            displays = DisplayManager.availableDisplays()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = DisplayManager.availableDisplays()
        }
    }
}
