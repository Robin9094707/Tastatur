import Foundation
import Combine
import WhisperKit

enum LocalWhisperModel: String, CaseIterable, Identifiable {
    case base = "openai_whisper-base"
    case turbo = "openai_whisper-large-v3-v20240930_turbo_632MB"
    case large = "openai_whisper-large-v3-v20240930"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .base: return "Whisper Base"
        case .turbo: return "Whisper Large v3 Turbo"
        case .large: return "Whisper Large v3"
        }
    }

    var detail: String {
        switch self {
        case .base: return "Kompakt · für ältere iPhones"
        case .turbo: return "Ca. 630 MB · guter Kompromiss für aktuelle iPhones"
        case .large: return "Vollmodell · mehr Speicher und Rechenzeit"
        }
    }
}

@MainActor
final class LocalWhisper: ObservableObject {
    @Published private(set) var progress: Double?
    @Published private(set) var installing: LocalWhisperModel?
    @Published private(set) var installed: Set<LocalWhisperModel> = []
    @Published private(set) var error: String?

    private var download: Task<Void, Never>?
    private var loaded: (model: LocalWhisperModel, engine: WhisperKit)?
    private let repo = "argmaxinc/whisperkit-coreml"
    private let directory = URL.applicationSupportDirectory.appendingPathComponent("WhisperKit", isDirectory: true)

    init() {
        installed = Set(LocalWhisperModel.allCases.filter { hasFiles(for: $0) })
    }

    func install(_ model: LocalWhisperModel) {
        guard download == nil, !installed.contains(model) else { return }
        installing = model
        progress = 0
        error = nil
        loaded = nil
        download = Task {
            defer {
                download = nil
                installing = nil
                progress = nil
            }
            do {
                var root = root(for: model)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try root.setResourceValues(values)
                let downloaded = try await WhisperKit.download(variant: model.rawValue, downloadBase: root, from: repo) { [weak self] update in
                    let fraction = update.fractionCompleted
                    Task { @MainActor in
                        guard let self, self.installing == model, let previous = self.progress else { return }
                        self.progress = max(previous, min(0.99, fraction))
                    }
                }
                try Task.checkCancellation()
                progress = nil
                // Beim Installieren auch die Tokenizer-Dateien laden und die Core-ML-Modelle prüfen.
                _ = try await makeEngine(for: model, folder: downloaded)
                try Task.checkCancellation()
                try Data().write(to: marker(for: model), options: .atomic)
                installed.insert(model)
            } catch {
                try? FileManager.default.removeItem(at: root(for: model))
                if !Task.isCancelled {
                    self.error = "Installation fehlgeschlagen. Prüfe Verbindung und freien Speicher. \(error.localizedDescription)"
                }
            }
        }
    }

    func cancelDownload() { download?.cancel() }

    func remove(_ model: LocalWhisperModel) {
        if loaded?.model == model { loaded = nil }
        do {
            try FileManager.default.removeItem(at: root(for: model))
            installed.remove(model)
            error = nil
        } catch {
            if !hasFiles(for: model) { installed.remove(model) }
            self.error = "Modell konnte nicht gelöscht werden. \(error.localizedDescription)"
        }
    }

    func release() { loaded = nil }

    func transcribe(file: URL, model: LocalWhisperModel, language: String?) async throws -> String {
        guard hasFiles(for: model) else {
            throw DictationError.message("Installiere das gewählte Whisper-Modell in Tastatur KI.")
        }
        let engine: WhisperKit
        if let loaded, loaded.model == model {
            engine = loaded.engine
        } else {
            loaded = nil
            engine = try await makeEngine(for: model, folder: modelFolder(for: model))
            try Task.checkCancellation()
            loaded = (model, engine)
        }
        let options = DecodingOptions(
            language: language, detectLanguage: language == nil, skipSpecialTokens: true,
            suppressBlank: true, concurrentWorkerCount: 1, chunkingStrategy: .vad
        )
        let results = try await engine.transcribe(audioPath: file.path, decodeOptions: options)
        return results.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func makeEngine(for model: LocalWhisperModel, folder: URL) async throws -> WhisperKit {
        let config = WhisperKitConfig(modelFolder: folder.path, tokenizerFolder: root(for: model),
                                      verbose: false, prewarm: true, load: true, download: false)
        return try await WhisperKit(config)
    }

    private func hasFiles(for model: LocalWhisperModel) -> Bool {
        FileManager.default.fileExists(atPath: marker(for: model).path)
            && FileManager.default.fileExists(atPath: modelFolder(for: model).path)
    }

    private func root(for model: LocalWhisperModel) -> URL {
        directory.appendingPathComponent(model.rawValue, isDirectory: true)
    }

    private func marker(for model: LocalWhisperModel) -> URL { root(for: model).appendingPathComponent("installed") }

    private func modelFolder(for model: LocalWhisperModel) -> URL {
        root(for: model).appending(path: "models/\(repo)/\(model.rawValue)", directoryHint: .isDirectory)
    }
}
