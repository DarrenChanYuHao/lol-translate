import InGameTranslateCore
import SwiftUI

struct DisplaySettingsTab: View {
    @Bindable var coordinator: TranslationPipelineCoordinator
    let displays: [DisplayInfo]
    let onMoveToSecondMonitor: () -> Void
    let onResetOverlayPosition: () -> Void

    var body: some View {
        @Bindable var settings = coordinator.settings

        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Preview")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 2)

                LiveMessagePreviewCard(
                    presentationMode: settings.presentationMode,
                    fontSize: settings.overlayFontSize,
                    opacity: settings.overlayOpacity,
                    backgroundColor: settings.overlayBackgroundColor,
                    textColor: settings.overlayTextColor,
                    showOriginal: settings.showOriginalText
                )
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()
                .opacity(0.5)

            Form {
                Section("Window Mode") {
                    Picker("Presentation", selection: $settings.presentationMode) {
                        ForEach(DisplayPresentationMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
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
                        Toggle("Keep Companion Window on Top", isOn: $settings.companionAlwaysOnTop)

                        HStack(spacing: 8) {
                            if displays.count >= 2 {
                                Button("Move to 2nd Monitor", action: onMoveToSecondMonitor)
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                            }
                            Button("Reset Position", action: onResetOverlayPosition)
                                .controlSize(.small)
                        }
                    } else {
                        Toggle("Click-Through Mode", isOn: $settings.isOverlayClickThrough)

                        HStack(spacing: 8) {
                            Button(settings.isOverlayClickThrough ? "Unlock Overlay" : "Lock Click-Through") {
                                coordinator.toggleOverlayClickThrough()
                            }
                            .controlSize(.small)
                            if displays.count >= 2 {
                                Button("Move to 2nd Monitor", action: onMoveToSecondMonitor)
                                    .controlSize(.small)
                            }
                            Button("Reset Position", action: onResetOverlayPosition)
                                .controlSize(.small)
                        }
                    }
                }

                if settings.presentationMode == .floatingOverlay {
                    Section {
                        ColorSwatchPickerRow(
                            title: "Background Color",
                            presets: RGBColor.backgroundPresets,
                            selection: $settings.overlayBackgroundColor
                        )

                        ColorSwatchPickerRow(
                            title: "Text Color",
                            presets: RGBColor.textPresets,
                            selection: $settings.overlayTextColor
                        )

                        HStack(spacing: 12) {
                            Text("Background Opacity")
                            Slider(value: $settings.overlayOpacity, in: 0.0...0.95, step: 0.05)
                            Text("\(Int(round(settings.overlayOpacity * 100)))%")
                                .font(.system(.callout, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }

                        Stepper("Max Visible Lines: \(settings.maxDisplayedMessages)", value: $settings.maxDisplayedMessages, in: 4...25)
                    } header: {
                        HStack {
                            Text("Overlay Colors and Opacity")
                            Spacer()
                            Button("Reset Colors") {
                                settings.overlayBackgroundColor = .hudMidnight
                                settings.overlayTextColor = .textWhite
                                settings.overlayOpacity = 0.78
                            }
                            .controlSize(.small)
                        }
                    }
                }

                Section("Appearance") {
                    Picker("Theme", selection: $settings.appAppearance) {
                        ForEach(AppAppearance.allCases) { appearance in
                            Text(appearance.displayName).tag(appearance)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 12) {
                        Text("Font Size")
                        Slider(value: $settings.overlayFontSize, in: 10...20, step: 1)
                        Text("\(Int(settings.overlayFontSize)) pt")
                            .font(.system(.callout, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }

                    Toggle("Show Original Text Beneath Translation", isOn: $settings.showOriginalText)
                }
            }
            .formStyle(.grouped)
        }
    }
}

private struct ColorSwatchPickerRow: View {
    let title: String
    let presets: [(name: String, color: RGBColor)]
    @Binding var selection: RGBColor

    var body: some View {
        HStack(spacing: 8) {
            Text(title)

            Spacer()

            HStack(spacing: 7) {
                ForEach(presets, id: \.name) { preset in
                    let isSelected = isClose(selection, preset.color)
                    Button {
                        selection = preset.color
                    } label: {
                        Circle()
                            .fill(preset.color.swiftUIColor)
                            .frame(width: 18, height: 18)
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        preset.color.isLight ? Color.black.opacity(0.28) : Color.white.opacity(0.28),
                                        lineWidth: 0.75
                                    )
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.accentColor, lineWidth: isSelected ? 2 : 0)
                                    .padding(-2.5)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(preset.name)
                }
            }

            Divider()
                .frame(height: 16)
                .padding(.horizontal, 2)

            ColorPicker(
                "",
                selection: Binding(
                    get: { selection.swiftUIColor },
                    set: { selection = RGBColor(swiftUIColor: $0) }
                ),
                supportsOpacity: false
            )
            .labelsHidden()
            .help("Custom \(title.lowercased())")
        }
    }

    private func isClose(_ lhs: RGBColor, _ rhs: RGBColor) -> Bool {
        abs(lhs.red - rhs.red) < 0.02
            && abs(lhs.green - rhs.green) < 0.02
            && abs(lhs.blue - rhs.blue) < 0.02
    }
}

private struct LiveMessagePreviewCard: View {
    let presentationMode: DisplayPresentationMode
    let fontSize: Double
    let opacity: Double
    let backgroundColor: RGBColor
    let textColor: RGBColor
    let showOriginal: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isHUD = presentationMode == .floatingOverlay
        let isLightHUD = backgroundColor.isLight && opacity >= 0.35
        let effectiveFont = isHUD ? fontSize : fontSize + 1
        let hudInk = textColor.swiftUIColor

        let content = VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 6) {
                LanguageBadge(
                    language: .chineseSimplified,
                    style: (isHUD && !isLightHUD) ? .hud : .adaptive,
                    fontSize: max(9, effectiveFont - 4.5)
                )
                ChannelTag(channel: .all, isHUD: isHUD && !isLightHUD)
                Text("FakerVN")
                    .font(.system(size: max(11.5, effectiveFont - 1.5), weight: .semibold))
                    .foregroundStyle(isHUD ? hudInk.opacity(0.80) : Color.primary.opacity(0.84))
                Text("Ahri")
                    .font(.system(size: max(10.5, effectiveFont - 2.5), weight: .medium))
                    .foregroundStyle(isHUD ? hudInk.opacity(0.55) : .secondary)
                Spacer()
                Text("14:22")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(isHUD ? hudInk.opacity(0.45) : Color.secondary.opacity(0.6))
            }

            Text("Jungler come gank mid, enemy has no flash")
                .font(.system(size: effectiveFont, weight: .medium))
                .foregroundStyle(isHUD ? hudInk : .primary)

            if showOriginal {
                Text("打野来中路抓一下，对面没闪现")
                    .font(.system(size: max(10.5, effectiveFont - 2)))
                    .foregroundStyle(isHUD ? hudInk.opacity(0.60) : .secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)

        if isHUD {
            content
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(backgroundColor.swiftUIColor.opacity(opacity))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            (isLightHUD ? Color.black : Color.white).opacity(opacity > 0.02 ? 0.16 : 0.08),
                            lineWidth: 0.75
                        )
                )
                .environment(\.colorScheme, isLightHUD ? .light : .dark)
        } else {
            content
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.045) : Color.black.opacity(0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
        }
    }
}
