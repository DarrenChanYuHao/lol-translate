import SwiftUI

struct TestBenchSettingsTab: View {
    @Bindable var coordinator: TranslationPipelineCoordinator
    @State private var customTestLine: String = "[14:22] FakerVN (Yasuo): giúp mid với rừng ơi"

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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Test Parser, SEA Language Detection & On-Device Translation")
                .font(.headline)

            HStack {
                TextField("Paste a sample LoL chat line…", text: $customTestLine)
                    .textFieldStyle(.roundedBorder)

                Button("Translate") {
                    coordinator.setOverlayVisible(true)
                    Task { await coordinator.ingestManualLine(customTestLine, bypassDeduplication: true) }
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
                                Task { await coordinator.ingestManualLine(sample.line, bypassDeduplication: true) }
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
                        }
                    }
                }
                Button("Clear Overlay") {
                    coordinator.clearMessages()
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
