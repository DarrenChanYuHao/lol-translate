import InGameTranslateCore
import SwiftUI

struct LanguagesSettingsTab: View {
    @Bindable var coordinator: TranslationPipelineCoordinator

    var body: some View {
        @Bindable var settings = coordinator.settings

        Form {
            Section("Source Language & On-Device Engines") {
                Picker("Incoming Chat Language", selection: $settings.sourceLanguage) {
                    ForEach(SEALanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }

                Toggle("Prefer Low-Latency Apple Translation (macOS 26.4+)", isOn: $settings.preferLowLatency)

                Toggle("Use Apple Intelligence first (Chinese, Vietnamese & Korean)", isOn: $settings.useAppleIntelligenceForSlang)
                    .disabled(!coordinator.appleIntelligenceStatus.isAvailable)
                    .onChange(of: settings.useAppleIntelligenceForSlang) { _, _ in
                        Task { await coordinator.handleTranslationBackendSettingChanged() }
                    }

                HStack {
                    Text("Apple Intelligence")
                    Spacer()
                    Text(coordinator.appleIntelligenceStatus.label)
                        .font(.callout)
                        .foregroundStyle(coordinator.appleIntelligenceStatus.isAvailable ? .green : .secondary)
                }

                HStack {
                    Text("Apple MLX (Tagalog & Malay)")
                    Spacer()
                    Text(coordinator.mlxStatus.label)
                        .font(.callout)
                        .foregroundStyle(coordinator.mlxStatus.isReady ? Color.green : Color.secondary)
                }

                Picker("MLX Model", selection: $settings.mlxModel) {
                    ForEach(MLXModelPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .onChange(of: settings.mlxModel) { _, _ in
                    Task { await coordinator.handleTranslationBackendSettingChanged(refreshMLX: true) }
                }

                Toggle("Use Apple MLX for ALL SEA & KR languages (instead of only Tagalog / Malay)", isOn: $settings.useMLXForAllLanguages)
                    .disabled(!coordinator.mlxStatus.isReady)
                    .onChange(of: settings.useMLXForAllLanguages) { _, _ in
                        Task { await coordinator.handleTranslationBackendSettingChanged() }
                    }

                Toggle("Fallback Malay to Apple's Indonesian pack if MLX isn't installed", isOn: $settings.fallbackMalayToIndonesian)
            }

            Section {
                ForEach(SEALanguage.concreteLanguages) { lang in
                    HStack {
                        Text(lang.shortBadge)
                            .font(.system(.caption, design: .monospaced).bold())
                            .frame(width: 44)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))

                        Text("\(lang.displayName) → English")

                        Spacer()

                        routeBadge(for: coordinator.route(for: lang), requestedLanguage: lang)
                    }
                }
            } header: {
                HStack {
                    Text("SEA & KR Language Backends (100% Local)")
                    Spacer()
                    Button("Refresh") {
                        coordinator.refreshAppleIntelligenceStatus()
                        Task {
                            await coordinator.translationService.refreshPackStatuses()
                            await coordinator.refreshMLXStatus()
                        }
                    }
                    .controlSize(.small)
                }
            } footer: {
                Text("Apple Intelligence & on-device packs handle VI, TH, ID, ZH, and KR; Apple MLX runs fast 4-bit translation locally on Apple Silicon for Tagalog & Malay (or all languages if toggled above).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func routeBadge(for route: TranslationRoute, requestedLanguage: SEALanguage) -> some View {
        switch route {
        case .mlx(_, let isGlobalOverride):
            Label("Apple MLX", systemImage: isGlobalOverride ? "bolt.fill" : "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.callout)

        case .needsMLXSetup:
            Text("Run scripts/setup_mlx.sh")
                .foregroundStyle(.secondary)
                .font(.callout)

        case .appleIntelligence(let packStatus):
            switch packStatus {
            case .installed:
                Label("Apple AI (Pack fallback)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
            case .downloadable:
                HStack(spacing: 8) {
                    Label("Apple AI", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.callout)
                    if coordinator.translationService.downloadingLanguage == requestedLanguage {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Download Pack") {
                            coordinator.translationService.requestPackDownload(for: requestedLanguage)
                        }
                        .controlSize(.small)
                    }
                }
            case .checking, .unsupported:
                Label("Apple AI", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
            }

        case .applePack(let effectiveLanguage, let status):
            if effectiveLanguage != requestedLanguage {
                let installed = status == .installed
                Label(
                    installed ? "Via Indonesian Pack" : "Needs Indonesian Pack",
                    systemImage: installed ? "checkmark.circle.fill" : "exclamationmark.circle"
                )
                .foregroundStyle(installed ? .green : .orange)
                .font(.callout)
            } else {
                packStatusBadge(status, for: effectiveLanguage)
            }
        }
    }

    @ViewBuilder
    private func packStatusBadge(_ status: LanguagePackStatus, for language: SEALanguage) -> some View {
        switch status {
        case .checking:
            ProgressView().controlSize(.small)
        case .installed:
            Label("Installed", systemImage: "checkmark.circle.fill")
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
