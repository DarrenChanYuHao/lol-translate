import CoreGraphics
import InGameTranslateCore
import SwiftUI

struct CaptureSettingsTab: View {
    @Bindable var coordinator: TranslationPipelineCoordinator
    @Binding var displays: [DisplayInfo]
    let onCalibrate: () -> Void

    var body: some View {
        @Bindable var settings = coordinator.settings

        Form {
            Section("Status & Permissions") {
                HStack {
                    Label(
                        coordinator.hasScreenRecordingPermission
                            ? "Screen Recording Permission Granted"
                            : "Screen Recording Permission Needed",
                        systemImage: coordinator.hasScreenRecordingPermission
                            ? "checkmark.seal.fill"
                            : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(coordinator.hasScreenRecordingPermission ? .green : .orange)

                    Spacer()

                    if !coordinator.hasScreenRecordingPermission {
                        Button("Grant Access") {
                            coordinator.requestPermission()
                        }
                    }
                    Button("Refresh") {
                        coordinator.refreshPermissionStatus()
                    }
                }

                HStack {
                    Button(coordinator.isCapturing ? "Stop Capture" : "Start Capture") {
                        Task { await coordinator.toggleCapture() }
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Calibrate Chat Box…") {
                        onCalibrate()
                    }

                    Spacer()

                    Text(coordinator.statusMessage)
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }

                if let error = coordinator.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Capture Target & Monitor") {
                Picker("Mode", selection: $settings.captureMode) {
                    ForEach(CaptureTargetMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .onChange(of: settings.captureMode) { _, _ in
                    if coordinator.isCapturing {
                        Task { await coordinator.startCapture() }
                    }
                }

                HStack {
                    Picker("Game / Calibration Display", selection: $settings.preferredCaptureDisplayID) {
                        Text("Auto (Follow League / Primary)").tag(CGDirectDisplayID?.none)
                        ForEach(displays) { display in
                            Text(display.displayLabel).tag(Optional(display.id))
                        }
                    }
                    .onChange(of: settings.preferredCaptureDisplayID) { _, _ in
                        if coordinator.isCapturing && settings.captureMode == .screenRegion {
                            Task { await coordinator.startCapture() }
                        }
                    }

                    Button {
                        displays = DisplayManager.availableDisplays()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Refresh connected displays")
                }

                Text(settings.captureMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !settings.roiStore.sortedSavedKeys.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Saved Chat Regions by Resolution:")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        ForEach(settings.roiStore.sortedSavedKeys, id: \.self) { key in
                            HStack {
                                Label(key, systemImage: "checkmark.rectangle")
                                    .font(.caption.monospaced())
                                Spacer()
                                Button("Remove") {
                                    settings.roiStore.removeROI(forKey: key)
                                }
                                .controlSize(.mini)
                            }
                        }
                    }
                } else {
                    Text("No custom chat region calibrated yet — using default League bottom-left chat area.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("OCR & Filtering") {
                HStack {
                    Text("Scan Rate")
                    Slider(value: $settings.captureFPS, in: 1.0...5.0, step: 0.5)
                        .onChange(of: settings.captureFPS) { _, _ in
                            Task { await coordinator.applyUpdatedFPS() }
                        }
                    Text(String(format: "%.1f FPS", settings.captureFPS))
                        .font(.system(.body, design: .monospaced))
                        .frame(width: 62, alignment: .trailing)
                }

                Toggle("Enhance chat contrast before OCR", isOn: $settings.enhanceContrastForOCR)
                Toggle("Filter League system messages & pings", isOn: $settings.filterSystemMessages)
                Toggle("Skip English lines & universal LoL shorthand (gg, ff15, omw)", isOn: $settings.skipEnglishMessages)

                HStack {
                    Text("Frames OCR'd: \(coordinator.framesProcessed)")
                    Spacer()
                    Text("Unchanged frames skipped: \(coordinator.framesSkipped)")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
