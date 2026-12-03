import AVFoundation
import Combine
import UIKit

@MainActor
final class DictationService: ObservableObject {
    @Published private(set) var endsAt: Date?
    @Published private(set) var starting = false
    @Published private(set) var error: String?

    private struct Recording {
        let request: UUID
        let file: URL
        let mode: DictationMode
        let startedAt: Date
    }

    private let bridge = DictationBridge()
    private let writer = DictationAudioWriter()
    private let tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("TastaturVoice", isDirectory: true)
    private let store = SharedStore.shared
    let models = LocalWhisper()

    private var engine: AVAudioEngine?
    private var timer: Timer?
    private var session: UUID?
    private var recording: Recording?
    private var processing: Task<Void, Never>?
    private var request: UUID?
    private var lastCommand: UUID?
    private var phase: DictationBridge.Phase = .ready
    private var text: String?
    private var nextHeartbeat = Date.distantPast
    private var clearResultAt = Date.distantFuture

    init() {
        bridge?.clearStatus()
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    var hasBridge: Bool { bridge != nil }
    private var localModel: LocalWhisperModel { LocalWhisperModel(rawValue: store.localWhisperModelID) ?? .base }

    func start(minutes: Int) async {
        guard session == nil, !starting, processing == nil, models.installing == nil, let bridge else { return }
        starting = true
        error = nil
        defer { starting = false }
        guard await AVAudioApplication.requestRecordPermission() else {
            error = "Erlaube den Mikrofonzugriff in den iOS-Einstellungen für Tastatur KI."
            return
        }
        guard UIApplication.shared.applicationState != .background else { return }
        do {
            try bridge.prepare()
            try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
            try startEngine()
            session = UUID()
            lastCommand = nil
            endsAt = Date().addingTimeInterval(TimeInterval(minutes * 60))
            publish(.ready)
            guard session != nil else { return }
            let timer = Timer(timeInterval: 0.18, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } catch {
            end(message: "Diktatsitzung konnte nicht starten. \(error.localizedDescription)")
        }
    }

    func end(message: String? = nil) {
        timer?.invalidate()
        timer = nil
        clearRequest()
        session = nil
        endsAt = nil
        bridge?.clearStatus()
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            self.engine = nil
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        models.release()
        error = message
    }

    private func startEngine() throws {
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
        try audioSession.setActive(true)
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw DictationError.message("Es ist kein Audioeingang verfügbar.")
        }
        let writer = self.writer
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in writer.write(buffer) }
        self.engine = engine
        engine.prepare()
        try engine.start()
    }

    private func tick() {
        guard let session, let endsAt else { return }
        guard engine?.isRunning == true else {
            end(message: "Die Mikrofonsitzung wurde unterbrochen.")
            return
        }
        let now = Date()
        if endsAt <= now, request == nil {
            end()
            return
        }
        if let command = bridge?.command(),
           command.session == session, command.id != lastCommand,
           abs(now.timeIntervalSince(command.sentAt)) < 3 {
            lastCommand = command.id
            handle(command)
        }
        if let recording, now.timeIntervalSince(recording.startedAt) > 60 {
            clearRequest()
            end(message: "Die Aufnahme wurde nach 60 Sekunden beendet.")
            return
        }
        if now >= clearResultAt {
            clearRequest()
            publish(.ready)
        } else if now >= nextHeartbeat {
            publish(phase, text: text)
        }
    }

    private func handle(_ command: DictationBridge.Command) {
        if command.action == .start {
            guard let endsAt, endsAt > Date() else { return }
            if processing != nil {
                if request == nil {
                    request = command.request
                    publish(.failed, text: "Das vorige Diktat wird noch beendet. Versuche es gleich erneut.")
                }
                return
            }
            clearRequest()
            request = command.request
            do {
                try beginRecording(mode: command.mode, request: command.request)
                publish(.recording)
            } catch {
                publish(.failed, text: error.localizedDescription)
            }
        } else if request == command.request {
            switch command.action {
            case .stop: finishRecording()
            case .cancel, .acknowledge:
                clearRequest()
                publish(.ready)
            case .start: break
            }
        }
    }

    private func beginRecording(mode: DictationMode, request: UUID) throws {
        store.reload()
        if mode == .local {
            guard models.installed.contains(localModel), models.installing == nil else {
                throw DictationError.message("Installiere zuerst ein Whisper-Modell in Tastatur KI.")
            }
        } else if !store.hasKey {
            throw DictationError.message("Für OpenAI-Diktate brauchst du einen aktiven API-Schlüssel.")
        }

        guard let format = engine?.inputNode.outputFormat(forBus: 0), format.channelCount > 0, format.sampleRate > 0 else {
            throw DictationError.message("Mikrofon nicht verfügbar.")
        }
        let url = tempDirectory.appendingPathComponent(request.uuidString).appendingPathExtension("m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVEncoderBitRateKey: 96000,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings,
                                   commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        writer.begin(file)
        recording = Recording(request: request, file: url, mode: mode, startedAt: Date())
    }

    private func finishRecording() {
        guard let recording else { return }
        self.recording = nil
        let usable = writer.finish()
        guard usable else {
            try? FileManager.default.removeItem(at: recording.file)
            publish(.failed, text: "Keine Sprache erkannt. Sprich etwas länger und deutlicher.")
            return
        }
        let language = store.dictationLanguageCode == "auto" ? nil : store.dictationLanguageCode
        let key = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = localModel
        publish(.processing)
        guard session != nil else {
            try? FileManager.default.removeItem(at: recording.file)
            return
        }
        processing = Task {
            defer {
                try? FileManager.default.removeItem(at: recording.file)
                processing = nil
            }
            do {
                let raw: String
                if let cloudModel = recording.mode.cloudModel {
                    raw = try await CloudDictation.transcribe(file: recording.file, model: cloudModel, language: language, key: key)
                } else {
                    raw = try await models.transcribe(file: recording.file, model: model, language: language)
                }
                let transcript = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !Task.isCancelled, request == recording.request else { return }
                if transcript.isEmpty {
                    publish(.failed, text: "Keine Sprache erkannt.")
                } else {
                    publish(.finished, text: transcript)
                }
            } catch {
                guard !Task.isCancelled, request == recording.request else { return }
                publish(.failed, text: error.localizedDescription)
            }
        }
    }

    private func clearRequest() {
        if let recording {
            _ = writer.finish()
            try? FileManager.default.removeItem(at: recording.file)
            self.recording = nil
        }
        processing?.cancel()
        request = nil
        phase = .ready
        text = nil
        clearResultAt = .distantFuture
    }

    private func publish(_ phase: DictationBridge.Phase, text: String? = nil) {
        guard let session, let bridge else { return }
        let now = Date()
        if (phase == .finished || phase == .failed), clearResultAt == .distantFuture {
            clearResultAt = now.addingTimeInterval(8)
        }
        self.phase = phase
        self.text = text
        nextHeartbeat = now.addingTimeInterval(1)
        do {
            try bridge.publish(.init(session: session, request: request, phase: phase, text: text,
                                     validUntil: min(clearResultAt, now.addingTimeInterval(4))))
        } catch {
            end(message: "Die Verbindung zur Tastatur wurde getrennt.")
        }
    }
}

/// Der Audio-Tap schreibt erst nach einem Startbefehl. In der Bereitschaft werden Puffer verworfen.
private final class DictationAudioWriter: @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var frames: AVAudioFramePosition = 0
    private var peak: Float = 0
    private var failed = false

    func begin(_ file: AVAudioFile) {
        lock.withLock {
            self.file = file
            frames = 0
            peak = 0
            failed = false
        }
    }

    func write(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard let file, !failed else { return }
            do {
                try file.write(from: buffer)
                frames += AVAudioFramePosition(buffer.frameLength)
            } catch {
                failed = true
            }
            if let samples = buffer.floatChannelData?[0] {
                for index in stride(from: 0, to: Int(buffer.frameLength) * buffer.stride, by: 4 * buffer.stride) {
                    peak = max(peak, abs(samples[index]))
                }
            }
        }
    }

    func finish() -> Bool {
        lock.withLock {
            defer { file = nil }
            guard let file, !failed else { return false }
            let duration = Double(frames) / file.fileFormat.sampleRate
            return duration >= 0.3 && (file.processingFormat.commonFormat != .pcmFormatFloat32 || peak >= 0.002)
        }
    }
}
