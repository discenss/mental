import SwiftUI

struct MapAssistantButton: View {
    let map: LifeMapSession
    @Environment(\.theme) private var t
    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            Label(map.assistant?.name.map { "Помощник · " + $0 } ?? "Уточнения с ИИ",
                  systemImage: map.assistant == nil ? "sparkles" : "checkmark.circle")
                .font(t.font.bodyEmphasized)
                .foregroundStyle(t.action)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("lifeMap.assistant")
        .sheet(isPresented: $show) { MapAssistantView(map: map) }
    }
}

struct MapAssistantView: View {
    let map: LifeMapSession
    @Environment(\.theme) private var t
    @Environment(\.dismiss) private var dismiss
    @State private var option: MapAssistant?
    @State private var loading = true
    @State private var confirm = false
    var body: some View {
        NavigationStack {
            LifeMapPage {
                Text("Если хочется уточнить").font(t.font.displaySerif(27))
                Text("Когда смысл неясен, помощник может задать один вопрос. Его можно пропустить. Короткого ответа иногда достаточно.")
                if loading {
                    ProgressView()
                } else if let name = option?.name {
                    if option?.provider == "local" {
                        Text("Qwen работает на этом Mac. По кнопке «Отправить с ИИ» модель получит только текущий вопрос, ответ и уточнение. Разбор сохранённых ответов включается отдельно в «Итогах».")
                    } else if name == "Демо" {
                        PageCard {
                            Text("Демо без внешнего ИИ").font(t.font.stepTitle)
                            Text("Здесь работают подготовленные примеры. На первый вопрос ответь «Нормально», а на уточнение — «Люблю работу, но тревожусь из-за сроков». Нажми «Пауза» и открой «Рисунок».")
                        }
                    } else {
                        Text("По кнопке «Отправить с ИИ» Verge передаст вопрос, твой ответ и уточнение через свой сервер в \(name). Прошлые записи и черновики не отправляются.")
                    }
                    Text("Вместе с картой на устройстве сохраняются условные отметки для рисунка. В текстовую выгрузку они не входят. Твоя отметка в сфере всегда важнее.")
                    if map.assistant == nil {
                        AccentButton(title: name == "Демо" ? "Включить демо" : "Разрешить до закрытия карты") {
                            map.enable(option)
                            dismiss()
                        }.accessibilityIdentifier("lifeMap.enableAssistant")
                    }
                } else {
                    Text("Помощник сейчас недоступен. Можно ответить самостоятельно и заполнить рисунок по своим отметкам.")
                    Button("Проверить ещё раз") { Task { await check() } }
                }
                GhostButton(title: map.assistant == nil ? "Продолжить без ИИ" : "Выключить помощника") {
                    map.enable(nil)
                    dismiss()
                }.accessibilityIdentifier("lifeMap.disableAssistant")
                if map.book.review != nil || map.book.answers.contains(where: { $0.reading != nil }) {
                    Button("Удалить отметки помощника", role: .destructive) { confirm = true }
                        .confirmationDialog("Удалить отметки помощника со всех ответов?", isPresented: $confirm,
                                            titleVisibility: .visible) {
                            Button("Удалить только отметки помощника", role: .destructive) {
                                map.book.clearReadings()
                                if !map.book.hasDrawing && map.tab == .portrait { map.tab = .areas }
                                map.enable(nil)
                                map.flush()
                                dismiss()
                            }
                        }
                }
            }
            .navigationTitle("Помощник")
            .toolbar { Button("Закрыть") { dismiss() } }
            .task { await check() }
        }
        .tint(t.action)
    }
    private func check() async {
        loading = true
        option = await map.availableAssistant()
        loading = false
    }
}
