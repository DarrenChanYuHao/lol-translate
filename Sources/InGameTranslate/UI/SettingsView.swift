import InGameTranslateCore
import SwiftUI
@preconcurrency import Translation

public enum SettingsSection: String, CaseIterable, Identifiable, Sendable {
    case capture
    case languages
    case display
    case testBench

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .capture: return "Capture"
        case .languages: return "Languages"
        case .display: return "Display"
        case .testBench: return "Test Bench"
        }
    }

    var subtitle: String {
        switch self {
        case .capture: return "Screen capture, chat region, and OCR filters"
        case .languages: return "On-device engines and language packs"
        case .display: return "Companion window, HUD overlay, and theme"
        case .testBench: return "Verify parsing, detection, and local backends"
        }
    }

    var systemImage: String {
        switch self {
        case .capture: return "viewfinder"
        case .languages: return "globe.asia.australia"
        case .display: return "macwindow.on.rectangle"
        case .testBench: return "text.bubble"
        }
    }
}

public struct SettingsView: View {
    @Bindable var coordinator: TranslationPipelineCoordinator
    let onCalibrate: () -> Void
    let onMoveToSecondMonitor: () -> Void
    let onResetOverlayPosition: () -> Void

    @State private var selectedSection: SettingsSection
    @State private var displays: [DisplayInfo] = DisplayManager.availableDisplays()

    public init(
        coordinator: TranslationPipelineCoordinator,
        initialSection: SettingsSection = .capture,
        onCalibrate: @escaping () -> Void,
        onMoveToSecondMonitor: @escaping () -> Void,
        onResetOverlayPosition: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self._selectedSection = State(initialValue: initialSection)
        self.onCalibrate = onCalibrate
        self.onMoveToSecondMonitor = onMoveToSecondMonitor
        self.onResetOverlayPosition = onResetOverlayPosition
    }

    public var body: some View {
        HStack(spacing: 0) {
            sidebar

            Rectangle()
                .fill(Color.primary.opacity(0.09))
                .frame(width: 0.75)

            detailPane
        }
        .frame(minWidth: 680, minHeight: 500)
        .background(Color(nsColor: .windowBackgroundColor))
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

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Clearance for macOS traffic-light buttons in full-size content view
            Spacer()
                .frame(height: 44)

            HStack(spacing: 8) {
                Image(systemName: "captions.bubble.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text("LOL Translate")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)

            VStack(spacing: 3) {
                ForEach(SettingsSection.allCases) { section in
                    SidebarNavRow(
                        section: section,
                        isSelected: selectedSection == section,
                        onSelect: { selectedSection = section }
                    )
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            Divider()
                .opacity(0.5)
                .padding(.horizontal, 12)

            HStack(spacing: 7) {
                StatusIndicatorDot(state: coordinator.captureState, size: 6.5)
                Text(coordinator.statusMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
        .frame(width: 192)
        .background(.ultraThinMaterial)
    }

    private var detailPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(selectedSection.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(selectedSection.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider()
                .opacity(0.55)

            Group {
                switch selectedSection {
                case .capture:
                    CaptureSettingsTab(
                        coordinator: coordinator,
                        displays: $displays,
                        onCalibrate: onCalibrate
                    )
                case .languages:
                    LanguagesSettingsTab(coordinator: coordinator)
                case .display:
                    DisplaySettingsTab(
                        coordinator: coordinator,
                        displays: displays,
                        onMoveToSecondMonitor: onMoveToSecondMonitor,
                        onResetOverlayPosition: onResetOverlayPosition
                    )
                case .testBench:
                    TestBenchSettingsTab(coordinator: coordinator)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct SidebarNavRow: View {
    let section: SettingsSection
    let isSelected: Bool
    let onSelect: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 9) {
                Image(systemName: section.systemImage)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 18, alignment: .center)

                Text(section.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)

                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(rowBackground)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
    }

    private var rowBackground: Color {
        if isSelected {
            return colorScheme == .dark
                ? Color.white.opacity(0.11)
                : Color.black.opacity(0.08)
        }
        if isHovering {
            return colorScheme == .dark
                ? Color.white.opacity(0.05)
                : Color.black.opacity(0.04)
        }
        return .clear
    }
}
