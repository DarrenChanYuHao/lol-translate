import InGameTranslateCore
import SwiftUI
@preconcurrency import Translation

public struct SettingsView: View {
    @Bindable var coordinator: TranslationPipelineCoordinator
    let onCalibrate: () -> Void
    let onMoveToSecondMonitor: () -> Void
    let onResetOverlayPosition: () -> Void
    let onSyncOverlay: () -> Void

    @State private var customTestLine: String = "[14:22] FakerVN (Yasuo): giúp mid với rừng ơi"
    @State private var displays: [DisplayInfo] = DisplayManager.availableDisplays()

    private let sampleSEALines: [(label: String, line: String)] = [
        ("Vietnamese", "[12:04] Minh (Lee Sin): giúp mình ăn rồng với anh em"),
        ("Thai", "[13:18] Somchai (Ahri): ป่ามาช่วยกลางหน่อย ไม่มีแฟลช"),
        ("Indonesian", "[15:40] Budi (Jinx): bantu bot dong jangan farm terus"),
        ("Malay", "[16:05] Amir (Thresh): jom ambik baron sekarang diorang mati"),
        ("Tagalog", "[17:22] Jun (Zed): tulong sa mid lods walang flash kalaban"),
        ("Chinese (Simplified)", "[18:10] 小明 (Lux): 打野来中路抓一下，对面没闪现"),
        ("Chinese (Traditional)", "[19:02] 阿凱 (Ezreal): 幫忙控一下小龍，我去推下路"),
        ("Korean", "[14:05] Faker (Ahri): 미드 갱 좀 와주세요 플래시 없어요")
    ]

    public init(
        coordinator: TranslationPipelineCoordinator,
        onCalibrate: @escaping () -> Void,
        onMoveToSecondMonitor: @escaping () -> Void,
        onResetOverlayPosition: @escaping () -> Void,
        onSyncOverlay: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.onCalibrate = onCalibrate
        self.onMoveToSecondMonitor = onMoveToSecondMonitor
        self.onResetOverlayPosition = onResetOverlayPosition
        self.onSyncOverlay = onSyncOverlay
    }

    public var body: some View {
        TabView {
            captureTab
                .tabItem { Label("Capture", systemImage: "viewfinder") }

            languagesTab
                .tabItem { Label("SEA Languages", systemImage: "globe.asia.australia") }

            overlayTab
                .tabItem { Label("Display & Overlay", systemImage: "display.2") }

            testBenchTab
                .tabItem { Label("Test Bench", systemImage: "text.bubble") }
        }
        .padding(16)
        .frame(width: 640, height: 570)
        .preferredColorScheme(coordinator.settings.appAppearance.colorScheme)
        // Hosts Apple's system prompt for downloading missing on-device translation language packs.
        .translationTask(coordinator.translationService.downloadConfiguration) { session in
            await coordinator.translationService.handlePreparationTask(session: session)
        }
        .task {
            displays = DisplayManager.availableDisplays()
            await coordinator.bootstrap()
        }
    }

    private var captureTab: some View {
        @Bindable var settings = coordinator.settings

        return Form {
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
                        Task {
                            await coordinator.toggleCapture()
                            onSyncOverlay()
                        }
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
                        Text("Auto (Follow League / Primary)").tag(UInt32(0))
                        ForEach(displays) { display in
                            Text(display.displayLabel).tag(display.id)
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

    private var languagesTab: some View {
        @Bindable var settings = coordinator.settings

        return Form {
            Section("Source Language & On-Device Engines") {
                Picker("Incoming Chat Language", selection: $settings.sourceLanguage) {
                    ForEach(SEALanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }

                Toggle("Prefer Low-Latency Apple Translation (macOS 26.4+)", isOn: $settings.preferLowLatency)

                Toggle("Use Apple Intelligence first (Chinese, Vietnamese & Korean)", isOn: $settings.useAppleIntelligenceForSlang)
                    .disabled(!coordinator.appleIntelligenceStatus.isAvailable)

                HStack {
                    Text("Apple Intelligence")
                    Spacer()
                    Text(coordinator.appleIntelligenceStatus.label)
                        .font(.callout)
                        .foregroundStyle(coordinator.appleIntelligenceStatus.isAvailable ? .green : .secondary)
                }

                HStack {
                    Text("Argos Translate (Offline Tagalog & Malay)")
                    Spacer()
                    Text(coordinator.argosStatus.label)
                        .font(.callout)
                        .foregroundStyle(coordinator.argosStatus.installedCodes.isEmpty ? Color.secondary : Color.green)
                }

                Toggle("Fallback Malay to Apple's Indonesian pack if Argos isn't installed", isOn: $settings.fallbackMalayToIndonesian)
            }

            Section {
                ForEach(SEALanguage.concreteLanguages) { lang in
                    let status = coordinator.translationService.packStatuses[lang] ?? .checking
                    HStack {
                        Text(lang.shortBadge)
                            .font(.system(.caption, design: .monospaced).bold())
                            .frame(width: 44)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))

                        Text("\(lang.displayName) → English")

                        Spacer()

                        statusBadge(for: status, language: lang)
                    }
                }
            } header: {
                HStack {
                    Text("SEA Language Backends (100% Local)")
                    Spacer()
                    Button("Refresh") {
                        coordinator.refreshAppleIntelligenceStatus()
                        Task {
                            await coordinator.translationService.refreshPackStatuses()
                            await coordinator.refreshArgosStatus()
                        }
                    }
                    .controlSize(.small)
                }
            } footer: {
                Text("Apple on-device packs cover VI, TH, ID, and ZH; Argos Translate provides 100% offline CPU translation for Tagalog & Malay (no LLM required).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Local Ollama Fallback (Tagalog, Malay & Slang)") {
                Toggle("Enable Local Ollama Fallback", isOn: $settings.ollamaEnabled)
                    .onChange(of: settings.ollamaEnabled) { _, enabled in
                        if enabled {
                            Task { await coordinator.checkOllamaHealth() }
                        }
                    }

                if settings.ollamaEnabled {
                    TextField("Ollama URL", text: $settings.ollamaBaseURL)
                    TextField("Model (e.g. qwen2.5:1.5b or gemma3:4b)", text: $settings.ollamaModel)
                    Toggle("Use Ollama for ALL SEA languages (instead of only Tagalog / Malay)", isOn: $settings.useOllamaForAllLanguages)

                    HStack {
                        Text(coordinator.ollamaStatus.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Test Connection") {
                            Task { await coordinator.checkOllamaHealth() }
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func statusBadge(for status: LanguagePackStatus, language: SEALanguage) -> some View {
        let settings = coordinator.settings

        if settings.ollamaEnabled && settings.useOllamaForAllLanguages {
            Label("Local Ollama", systemImage: "cpu")
                .foregroundStyle(.cyan)
                .font(.callout)
        } else if (language == .tagalog || language == .malay) && coordinator.argosStatus.supports(language) {
            Label("Argos (Offline)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.callout)
        } else if settings.ollamaEnabled && (language == .tagalog || language == .malay) {
            Label("Local Ollama", systemImage: "cpu")
                .foregroundStyle(.cyan)
                .font(.callout)
        } else if language == .malay && settings.fallbackMalayToIndonesian {
            let idInstalled = coordinator.translationService.packStatuses[.indonesian] == .installed
            Label(idInstalled ? "Via Indonesian Pack" : "Needs Indonesian Pack", systemImage: idInstalled ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(idInstalled ? .green : .orange)
                .font(.callout)
        } else if language == .tagalog {
            Text("Run scripts/setup_argos.sh")
                .foregroundStyle(.secondary)
                .font(.callout)
        } else {
            switch status {
            case .checking:
                ProgressView().controlSize(.small)
            case .installed:
                let usingAI = settings.useAppleIntelligenceForSlang && coordinator.appleIntelligenceSupports(language)
                Label(usingAI ? "Apple AI (Pack fallback)" : "Installed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
            case .downloadable:
                if coordinator.translationService.downloadingLanguage == language {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Download Pack") {
                        coordinator.translationService.requestPackDownload(for: language)
                    }
                    .controlSize(.small)
                }
            case .unsupported:
                Text("Unsupported")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        }
    }

    private var overlayTab: some View {
        @Bindable var settings = coordinator.settings

        return Form {
            Section("Display Mode") {
                Picker("Chat Window Style", selection: $settings.presentationMode) {
                    ForEach(DisplayPresentationMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .onChange(of: settings.presentationMode) { _, _ in
                    coordinator.setOverlayVisible(true)
                    onSyncOverlay()
                }

                Text(settings.presentationMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Show Translated Chat Window", isOn: Binding(
                    get: { coordinator.isOverlayVisible },
                    set: {
                        coordinator.setOverlayVisible($0)
                        onSyncOverlay()
                    }
                ))

                if settings.presentationMode == .companionWindow {
                    Toggle("Keep Companion Window Always on Top", isOn: $settings.companionAlwaysOnTop)
                        .onChange(of: settings.companionAlwaysOnTop) { _, _ in
                            onSyncOverlay()
                        }

                    HStack {
                        if displays.count >= 2 {
                            Button("Move to 2nd Monitor") {
                                onMoveToSecondMonitor()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        Button("Reset Window Position") {
                            onResetOverlayPosition()
                        }
                    }
                } else {
                    Toggle("Click-Through Mode (Clicks pass straight to League)", isOn: $settings.isOverlayClickThrough)
                        .onChange(of: settings.isOverlayClickThrough) { _, _ in
                            onSyncOverlay()
                        }

                    HStack {
                        Button(settings.isOverlayClickThrough ? "Unlock to Drag / Resize" : "Lock Click-Through") {
                            coordinator.toggleOverlayClickThrough()
                            onSyncOverlay()
                        }
                        if displays.count >= 2 {
                            Button("Move to 2nd Monitor") {
                                onMoveToSecondMonitor()
                            }
                        }
                        Button("Reset Position") {
                            onResetOverlayPosition()
                        }
                    }
                }
            }

            Section("Appearance") {
                Picker("Theme", selection: $settings.appAppearance) {
                    ForEach(AppAppearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance)
                    }
                }
                .onChange(of: settings.appAppearance) { _, _ in
                    onSyncOverlay()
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

    private var testBenchTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Test Parser, SEA Language Detection & On-Device Translation")
                .font(.headline)

            HStack {
                TextField("Paste a sample LoL chat line…", text: $customTestLine)
                    .textFieldStyle(.roundedBorder)

                Button("Translate") {
                    coordinator.setOverlayVisible(true)
                    Task {
                        await coordinator.ingestManualLine(customTestLine, bypassDeduplication: true)
                        onSyncOverlay()
                    }
                }
                .buttonStyle(.borderedProminent)
            }

            Text("Quick SEA Samples:")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(sampleSEALines, id: \.label) { sample in
                        HStack {
                            Text(sample.label)
                                .font(.caption.bold())
                                .frame(width: 120, alignment: .leading)
                            Text(sample.line)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button("Send") {
                                coordinator.setOverlayVisible(true)
                                Task {
                                    await coordinator.ingestManualLine(sample.line, bypassDeduplication: true)
                                    onSyncOverlay()
                                }
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }

            Divider()

            HStack {
                Button("Send All Samples") {
                    coordinator.setOverlayVisible(true)
                    Task {
                        for sample in sampleSEALines {
                            await coordinator.ingestManualLine(sample.line, bypassDeduplication: true)
                            onSyncOverlay()
                        }
                    }
                }
                Button("Clear Overlay") {
                    coordinator.clearMessages()
                    onSyncOverlay()
                }
                Spacer()
                if !coordinator.lastRawOCRLines.isEmpty {
                    Text("Last OCR: \(coordinator.lastRawOCRLines.count) lines")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(4)
    }
}
