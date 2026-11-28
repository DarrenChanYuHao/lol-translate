import InGameTranslateCore
import SwiftUI

struct LanguagesSettingsTab: View {
    @Bindable var coordinator: TranslationPipelineCoordinator

    var body: some View {
        @Bindable var settings = coordinator.settings

        Form {
            Section {
                ForEach(SEALanguage.concreteLanguages) { lang in
                    HStack(spacing: 10) {
                        LanguageBadge(language: lang, style: .fixedColumn, fontSize: 10.5)

                        Text(lang.displayName)
                            .font(.body)

                        Spacer()

                        routeBadge(for: coordinator.route(for: lang), requestedLanguage: lang)
                    }
                }
            } header: {
                HStack {
                    Text("Language Backends")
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
            }

            Section("Engines and Routing") {
                Picker("Chat Language", selection: $settings.sourceLanguage) {
                    ForEach(SEALanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }

                LabeledContent("Apple Intelligence") {
                    StatusPill(
                        text: coordinator.appleIntelligenceStatus.label,
                        tone: coordinator.appleIntelligenceStatus.isAvailable ? .positive : .neutral,
                        systemImage: coordinator.appleIntelligenceStatus.isAvailable ? "sparkles" : nil
                    )
                }

                LabeledContent("Apple MLX") {
                    StatusPill(
                        text: coordinator.mlxStatus.label,
                        tone: coordinator.mlxStatus.isReady ? .positive : .neutral,
                        systemImage: coordinator.mlxStatus.isReady ? "bolt.fill" : nil
                    )
                }

                Picker("MLX Model", selection: $settings.mlxModel) {
                    ForEach(MLXModelPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .onChange(of: settings.mlxModel) { _, _ in
                    Task { await coordinator.handleTranslationBackendSettingChanged(refreshMLX: true) }
                }

                Toggle("Low-latency Apple Translation", isOn: $settings.preferLowLatency)

                Toggle("Use Apple Intelligence for ZH, VI, and KR", isOn: $settings.useAppleIntelligenceForSlang)
                    .disabled(!coordinator.appleIntelligenceStatus.isAvailable)
                    .onChange(of: settings.useAppleIntelligenceForSlang) { _, _ in
                        Task { await coordinator.handleTranslationBackendSettingChanged() }
                    }

                Toggle("Use Apple MLX for all languages", isOn: $settings.useMLXForAllLanguages)
                    .disabled(!coordinator.mlxStatus.isReady)
                    .onChange(of: settings.useMLXForAllLanguages) { _, _ in
                        Task { await coordinator.handleTranslationBackendSettingChanged() }
                    }

                Toggle("Fallback Malay to Indonesian pack", isOn: $settings.fallbackMalayToIndonesian)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func routeBadge(for route: TranslationRoute, requestedLanguage: SEALanguage) -> some View {
        switch route {
        case .mlx(_, let isGlobalOverride):
            StatusPill(
                text: "Apple MLX",
                tone: .positive,
                systemImage: isGlobalOverride ? "bolt.fill" : "checkmark.circle.fill"
            )

        case .needsMLXSetup:
            Text("Run scripts/setup_mlx.sh")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)

        case .appleIntelligence(let packStatus):
            switch packStatus {
            case .installed:
                StatusPill(text: "Apple AI + Pack", tone: .positive, systemImage: "checkmark.circle.fill")
            case .downloadable:
                HStack(spacing: 8) {
                    StatusPill(text: "Apple AI", tone: .positive, systemImage: "sparkles")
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
                StatusPill(text: "Apple AI", tone: .positive, systemImage: "sparkles")
            }

        case .applePack(let effectiveLanguage, let status):
            if effectiveLanguage != requestedLanguage {
                let installed = status == .installed
                StatusPill(
                    text: installed ? "Indonesian Pack" : "Needs Indonesian Pack",
                    tone: installed ? .positive : .warning,
                    systemImage: installed ? "checkmark.circle.fill" : "exclamationmark.circle"
                )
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
            StatusPill(text: "Apple Pack", tone: .positive, systemImage: "checkmark.circle.fill")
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
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
