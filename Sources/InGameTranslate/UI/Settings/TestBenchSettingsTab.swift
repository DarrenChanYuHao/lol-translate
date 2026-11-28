import InGameTranslateCore
import SwiftUI

struct TestBenchSettingsTab: View {
    @Bindable var coordinator: TranslationPipelineCoordinator
    @State private var customTestLine: String = "[14:22] FakerVN (Yasuo): giúp mid với rừng ơi"

    private let sampleSEALines: [(language: SEALanguage, line: String)] = [
        (.vietnamese, "[12:04] Minh (Lee Sin): giúp mình ăn rồng với anh em"),
        (.thai, "[13:18] Somchai (Ahri): ป่ามาช่วยกลางหน่อย ไม่มีแฟลช"),
        (.indonesian, "[15:40] Budi (Jinx): bantu bot dong jangan farm terus"),
        (.malay, "[16:05] Amir (Thresh): jom ambik baron sekarang diorang mati"),
        (.tagalog, "[17:22] Jun (Zed): tulong sa mid lods walang flash kalaban"),
        (.chineseSimplified, "[18:10] 小明 (Lux): 打野来中路抓一下，对面没闪现"),
        (.chineseTraditional, "[19:02] 阿凱 (Ezreal): 幫忙控一下小龍，我去推下路"),
        (.korean, "[14:05] Faker (Ahri): 미드 갱 좀 와주세요 플래시 없어요")
    ]

    var body: some View {
        Form {
            Section("Custom Line") {
                HStack(spacing: 8) {
                    TextField("", text: $customTestLine, prompt: Text("Paste a League chat line…"))
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            send(customTestLine)
                        }

                    Button("Translate") {
                        send(customTestLine)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .disabled(customTestLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if let latest = coordinator.messages.last {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("Latest Output")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            if let lang = latest.detectedLanguage {
                                LanguageBadge(language: lang, style: .adaptive, fontSize: 9.5)
                            }
                            Spacer()
                        }
                        MessageTranslationText(message: latest, theme: .adaptive)
                            .font(.callout.weight(.medium))
                            .textSelection(.enabled)
                        Text(latest.originalText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                ForEach(sampleSEALines, id: \.language) { sample in
                    HStack(spacing: 10) {
                        LanguageBadge(language: sample.language, style: .fixedColumn, fontSize: 10)

                        Text(sample.line)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 8)

                        Button("Send") {
                            send(sample.line)
                        }
                        .controlSize(.small)
                    }
                }
            } header: {
                HStack {
                    Text("Sample Chat Lines")
                    Spacer()
                    Button("Send All") {
                        coordinator.setOverlayVisible(true)
                        Task {
                            for sample in sampleSEALines {
                                await coordinator.ingestManualLine(sample.line, bypassDeduplication: true)
                            }
                        }
                    }
                    .controlSize(.small)

                    Button("Clear Feed") {
                        coordinator.clearMessages()
                    }
                    .controlSize(.small)
                    .disabled(coordinator.messages.isEmpty)
                }
            } footer: {
                if !coordinator.lastRawOCRLines.isEmpty {
                    Text("Last OCR capture read \(coordinator.lastRawOCRLines.count) lines.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func send(_ line: String) {
        coordinator.setOverlayVisible(true)
        Task {
            await coordinator.ingestManualLine(line, bypassDeduplication: true)
        }
    }
}
