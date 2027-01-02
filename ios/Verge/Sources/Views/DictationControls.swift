import SwiftUI

struct DictationControls: View {
    @ObservedObject var speech: SpeechRecorder
    let text: String
    let identifier: String
    let beforeRecording: () -> Void
    @Environment(\.theme) private var t
    private let green = Color(light: 0x246958, dark: 0x9DD3BD)

    var body: some View {
        HStack(spacing: 12) {
            Button {
                beforeRecording()
                if speech.isRecording { speech.finishDictation() }
                else { speech.start(locale: Locale(identifier: "ru-RU"), existing: text) }
            } label: {
                HStack(spacing: 8) {
                    if speech.isFinishing || speech.isPreparing { ProgressView().tint(.white) }
                    else { Image(systemName: speech.isRecording ? "stop.fill" : "mic.fill") }
                    Text(speech.isFinishing ? "Распознаю…" : speech.isPreparing ? "Подготовка…" :
                            speech.isRecording ? "Остановить" : "Надиктовать")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(t.font.stepTitle).foregroundStyle(.white)
                .padding(.horizontal, 17).frame(minHeight: 44)
                .background(speech.isRecording ? Color(red: 0.60, green: 0.29, blue: 0.19) :
                                Color(red: 0.14, green: 0.39, blue: 0.33), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(speech.isFinishing || speech.isPreparing)
            .accessibilityIdentifier(identifier)
            if speech.isRecording && !speech.isFinishing {
                HStack(spacing: 3) {
                    ForEach(0..<9, id: \.self) { index in
                        Capsule().fill(index < Int(ceil(speech.level*9)) ? green : t.border)
                            .frame(maxWidth: 4).frame(height: CGFloat(5+index*2))
                    }
                }
                .frame(maxWidth: 62)
                .accessibilityLabel(speech.level > 0.08 ? "Есть звук" : "Тихо")
                Text(String(format: "%d:%02d", speech.seconds / 60, speech.seconds % 60))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(t.inkMuted)
            }
            if speech.isFinishing {
                Button("Отменить") { speech.stop() }.font(t.font.caption).frame(minHeight: 44)
            }
        }
    }
}
