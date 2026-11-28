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
            Section("Status and Permissions") {
                HStack(spacing: 10) {
                    StatusPill(
                        text: coordinator.hasScreenRecordingPermission ? "Screen Recording Allowed" : "Permission Needed",
                        tone: coordinator.hasScreenRecordingPermission ? .positive : .warning,
                        systemImage: coordinator.hasScreenRecordingPermission ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )

                    Spacer()

                    if !coordinator.hasScreenRecordingPermission {
                        Button("Grant Access") {
                            coordinator.requestPermission()
                        }
                        .controlSize(.small)
                    }

                    Button {
                        coordinator.refreshPermissionStatus()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .help("Refresh permission status")
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await coordinator.toggleCapture() }
                    } label: {
                        Label(
                            coordinator.isCapturing ? "Stop Capture" : "Start Capture",
                            systemImage: coordinator.isCapturing ? "stop.fill" : "play.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(coordinator.isCapturing ? .red : .accentColor)

                    Button("Calibrate Chat Box…", action: onCalibrate)

                    Spacer()

                    Text(coordinator.statusMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let error = coordinator.lastError {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section {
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

                Picker("Target Display", selection: $settings.preferredCaptureDisplayID) {
                    Text("Auto (Follow League or Primary)").tag(CGDirectDisplayID?.none)
                    ForEach(displays) { display in
                        Text(display.displayLabel).tag(Optional(display.id))
                    }
                }
                .onChange(of: settings.preferredCaptureDisplayID) { _, _ in
                    if coordinator.isCapturing && settings.captureMode == .screenRegion {
                        Task { await coordinator.startCapture() }
                    }
                }

                Text(settings.captureMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                HStack {
                    Text("Capture Target")
                    Spacer()
                    Button {
                        displays = DisplayManager.availableDisplays()
                    } label: {
                        Label("Refresh Displays", systemImage: "arrow.clockwise")
                    }
                    .controlSize(.small)
                }
            }

            Section("Saved Chat Regions") {
                if settings.roiStore.sortedSavedKeys.isEmpty {
                    HStack {
                        Text("Using default League bottom-left chat box")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Calibrate…", action: onCalibrate)
                            .controlSize(.small)
                    }
                } else {
                    ForEach(settings.roiStore.sortedSavedKeys, id: \.self) { key in
                        HStack {
                            Label(key, systemImage: "rectangle.dashed")
                                .font(.system(.callout, design: .monospaced))
                                .monospacedDigit()
                            Spacer()
                            Button(role: .destructive) {
                                settings.roiStore.removeROI(forKey: key)
                            } label: {
                                Text("Remove")
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            Section("OCR and Filtering") {
                HStack(spacing: 12) {
                    Text("Scan Rate")
                    Slider(value: $settings.captureFPS, in: 1.0...5.0, step: 0.5)
                        .onChange(of: settings.captureFPS) { _, _ in
                            Task { await coordinator.applyUpdatedFPS() }
                        }
                    Text(String(format: "%.1f FPS", settings.captureFPS))
                        .font(.system(.callout, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 58, alignment: .trailing)
                }

                Toggle("Boost chat contrast before OCR", isOn: $settings.enhanceContrastForOCR)
                Toggle("Hide League system messages and pings", isOn: $settings.filterSystemMessages)
                Toggle("Skip English lines and callouts", isOn: $settings.skipEnglishMessages)

                HStack {
                    Text("OCR telemetry")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(coordinator.framesProcessed) processed · \(coordinator.framesSkipped) skipped")
                        .font(.system(.caption, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .formStyle(.grouped)
    }
}
