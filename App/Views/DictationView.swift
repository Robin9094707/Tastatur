import SwiftUI

struct DictationView: View {
    @EnvironmentObject private var store: SharedStore
    @EnvironmentObject private var service: DictationService
    @EnvironmentObject private var models: LocalWhisper
    @AppStorage("voiceSessionMinutes") private var minutes = 15

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                sessionCard
                GlassCard {
                    CardHeader(title: "Sprache und Anbieter", symbol: "waveform")
                    Picker("Diktiermodus", selection: $store.dictationMode) {
                        ForEach(DictationMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    Picker("Sprache", selection: $store.dictationLanguageCode) {
                        Text("Automatisch").tag("auto")
                        Text("Deutsch").tag("de")
                        Text("Englisch").tag("en")
                    }
                    Text("Halte das Mikrofon in der Tastatur gedrückt, um den Anbieter zu wechseln.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if store.dictationMode != .local {
                        Text("Im OpenAI-Modus wird die Aufnahme nach dem Stopp an OpenAI gesendet. Dafür brauchst du einen OpenAI-API-Schlüssel mit Guthaben. Ein ChatGPT-Abo allein reicht dafür nicht.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if store.dictationMode == .whisper {
                        Text("OpenAI stellt das Cloud-Modell whisper-1 am 26. Februar 2027 ein. Für weitere Cloud-Diktate gibt es OpenAI GPT.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                modelsCard
            }
            .padding(16)
        }
        .glassBackground()
        .navigationTitle("Diktat")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var sessionCard: some View {
        GlassCard {
            CardHeader(title: "Diktatsitzung", symbol: "mic.fill")
            if let endsAt = service.endsAt {
                Label {
                    Text("Mikrofon bereit bis \(endsAt.formatted(date: .omitted, time: .shortened))")
                } icon: {
                    Image(systemName: "mic.fill").foregroundStyle(.red)
                }
                .font(.subheadline.weight(.semibold))
                GlassButton(title: "Sitzung beenden", symbol: "stop.fill") { service.end() }
            } else {
                Picker("Sitzungsdauer", selection: $minutes) {
                    Text("5 Min.").tag(5)
                    Text("15 Min.").tag(15)
                    Text("30 Min.").tag(30)
                }
                .pickerStyle(.segmented)
                GlassButton(title: service.starting ? "Mikrofon wird aktiviert …" : "Diktatsitzung aktivieren",
                            symbol: "mic.fill", prominent: true) {
                    Task { await service.start(minutes: minutes) }
                }
                .disabled(service.starting || !service.hasBridge || models.installing != nil)
            }
            Text("Aktiviere die Sitzung hier und wechsle dann in deine Schreib-App. Das Mikrofon bleibt bereit. Die App speichert Audio nur während eines Diktats und löscht die Aufnahme nach der Verarbeitung.")
                .font(.footnote).foregroundStyle(.secondary)
            Label(service.hasBridge ? "App-Gruppe verfügbar" : "App-Gruppe fehlt in der Signatur",
                  systemImage: service.hasBridge ? "checkmark.circle" : "exclamationmark.triangle")
                .font(.footnote).foregroundStyle(service.hasBridge ? Color.secondary : Color.orange)
            Text(SharedStore.appGroup)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if !service.hasBridge {
                Text("Prüfe, ob die Provisioning-Profile für App und Tastatur diese Gruppe erlauben und ob das Signierprogramm sie in beide Signaturen übernimmt.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let error = service.error {
                Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange)
            }
        }
        .disabled(service.starting)
    }

    private var modelsCard: some View {
        DictationModelsView(models: models, sessionActive: service.endsAt != nil)
    }
}

private struct DictationModelsView: View {
    @EnvironmentObject private var store: SharedStore
    @ObservedObject var models: LocalWhisper
    let sessionActive: Bool
    @State private var removeModel: LocalWhisperModel?

    var body: some View {
        GlassCard {
            CardHeader(title: "Whisper auf dem Gerät", symbol: "iphone")
            ForEach(LocalWhisperModel.allCases) { model in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.title).font(.subheadline.weight(.semibold))
                        Text(model.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if models.installing == model {
                        Button("Abbrechen") { models.cancelDownload() }
                    } else if models.installed.contains(model) {
                        Button {
                            store.localWhisperModelID = model.rawValue
                        } label: {
                            Image(systemName: store.localWhisperModelID == model.rawValue ? "checkmark.circle.fill" : "circle")
                        }
                        .accessibilityLabel("\(model.title) auswählen")
                        Button(role: .destructive) { removeModel = model } label: { Image(systemName: "trash") }
                            .accessibilityLabel("\(model.title) löschen")
                            .disabled(sessionActive || models.installing != nil)
                    } else {
                        Button { models.install(model) } label: { Image(systemName: "arrow.down.circle") }
                            .accessibilityLabel("\(model.title) herunterladen")
                            .disabled(sessionActive || models.installing != nil)
                    }
                }
                if models.installing == model {
                    if let progress = models.progress {
                        ProgressView(value: progress)
                    } else {
                        ProgressView("Modell wird vorbereitet …")
                    }
                }
            }
            if let error = models.error { Text(error).font(.footnote).foregroundStyle(.orange) }
            Text("Nach der Installation läuft die Erkennung offline. Für ältere iPhones ist Base die leichtere Wahl.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .onChange(of: models.installed) { old, new in
            if let model = new.subtracting(old).first { store.localWhisperModelID = model.rawValue }
            if !new.contains(where: { $0.rawValue == store.localWhisperModelID }),
               let available = LocalWhisperModel.allCases.first(where: new.contains) {
                store.localWhisperModelID = available.rawValue
            }
        }
        .confirmationDialog("Lokales Modell löschen?", isPresented: Binding(
            get: { removeModel != nil },
            set: { if !$0 { removeModel = nil } }
        ), presenting: removeModel) { model in
            Button("\(model.title) löschen", role: .destructive) { models.remove(model) }
        }
    }
}
