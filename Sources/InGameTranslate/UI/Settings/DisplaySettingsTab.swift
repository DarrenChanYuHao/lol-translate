import SwiftUI

struct DisplaySettingsTab: View {
    @Bindable var coordinator: TranslationPipelineCoordinator
    let displays: [DisplayInfo]
    let onMoveToSecondMonitor: () -> Void
    let onResetOverlayPosition: () -> Void

    var body: some View {
        @Bindable var settings = coordinator.settings

        Form {
            Section("Display Mode") {
                Picker("Chat Window Style", selection: $settings.presentationMode) {
                    ForEach(DisplayPresentationMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .onChange(of: settings.presentationMode) { _, _ in
                    coordinator.setOverlayVisible(true)
                }

                Text(settings.presentationMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Show Translated Chat Window", isOn: Binding(
                    get: { coordinator.isOverlayVisible },
                    set: { coordinator.setOverlayVisible($0) }
                ))

                if settings.presentationMode == .companionWindow {
                    Toggle("Keep Companion Window Always on Top", isOn: $settings.companionAlwaysOnTop)

                    HStack {
                        if displays.count >= 2 {
                            Button("Move to 2nd Monitor", action: onMoveToSecondMonitor)
                                .buttonStyle(.borderedProminent)
                        }
                        Button("Reset Window Position", action: onResetOverlayPosition)
                    }
                } else {
                    Toggle("Click-Through Mode (Clicks pass straight to League)", isOn: $settings.isOverlayClickThrough)

                    HStack {
                        Button(settings.isOverlayClickThrough ? "Unlock to Drag / Resize" : "Lock Click-Through") {
                            coordinator.toggleOverlayClickThrough()
                        }
                        if displays.count >= 2 {
                            Button("Move to 2nd Monitor", action: onMoveToSecondMonitor)
                        }
                        Button("Reset Position", action: onResetOverlayPosition)
                    }
                }
            }

            Section("Appearance") {
                Picker("Theme", selection: $settings.appAppearance) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance)
                    }
                }

                if settings.presentationMode == .floatingOverlay {
                    HStack {
                        Text("Background Opacity")
                        Slider(value: $settings.overlayOpacity, in: 0.25...0.95)
                        Text("\(Int(settings.overlayOpacity * 100))%")
                            .frame(width: 42, alignment: .trailing)
                    }

                    Stepper("Max Lines Shown: \(settings.maxDisplayedMessages)", value: $settings.maxDisplayedMessages, in: 4...25)
                }

                HStack {
                    Text("Font Size")
                    Slider(value: $settings.overlayFontSize, in: 10...20, step: 1)
                    Text("\(Int(settings.overlayFontSize)) pt")
                        .frame(width: 42, alignment: .trailing)
                }

                Toggle("Show Original Text Beneath Translation", isOn: $settings.showOriginalText)
            }
        }
        .formStyle(.grouped)
    }
}
