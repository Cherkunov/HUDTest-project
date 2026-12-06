import AVFoundation
import SwiftUI

@main
struct HUDTestApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

@MainActor
struct ContentView: View {
    @StateObject private var audio = TestAudio(session: .sharedInstance())
    @State private var testTitle = "HUD TEST 01"

    private var titleToSend: String {
        testTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Воспроизведение") {
                    Button("Запустить базовый трек") { audio.start() }
                    Button("Стоп", role: .destructive) { audio.stop() }
                        .disabled(!audio.hasTrack)
                    Text(audio.status)
                        .accessibilityLabel("Состояние: \(audio.status)")
                    if let title = audio.publishedTitle {
                        LabeledContent("Передано в iOS", value: title)
                        LabeledContent("Аудиофайл", value: audio.track.rawValue)
                    }
                }

                Section {
                    TextField("Тестовое название", text: $testTitle)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)

                    ForEach(["HUD TEST 01", "ТЕСТ 02", "テスト03"], id: \.self) { preset in
                        Button(preset) { testTitle = preset }
                    }

                    Button("A · Обновить название") { audio.updateTitle(titleToSend) }
                        .disabled(!audio.isPlaying || titleToSend.isEmpty)
                    Button("B · Сменить трек") { audio.changeTrack(title: titleToSend) }
                        .disabled(!audio.isPlaying || titleToSend.isEmpty)
                } header: {
                    Text("Тестовое название")
                } footer: {
                    Text("Готовые названия заполняют поле. Кнопки A и B отправляют текст в Now Playing.")
                }

                Section {
                    Toggle("Вибрация при A и B", isOn: $audio.hapticsEnabled)
                } footer: {
                    Text("Проверяйте только на стоянке, в положении P. Для начала уменьшите громкость.")
                }
            }
            .navigationTitle("HUD Test")
        }
    }
}
