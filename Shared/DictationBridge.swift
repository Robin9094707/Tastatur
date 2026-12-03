import Foundation

enum DictationMode: String, Codable, CaseIterable, Identifiable {
    case local, openAI, whisper

    var id: String { rawValue }

    var title: String {
        switch self {
        case .local: return "Whisper offline"
        case .openAI: return "OpenAI GPT"
        case .whisper: return "OpenAI Whisper"
        }
    }

    var cloudModel: String? {
        switch self {
        case .local: return nil
        case .openAI: return "gpt-transcribe"
        case .whisper: return "whisper-1"
        }
    }
}

/// Es werden nur Steuerung und Ergebnis geteilt. Die Audiodatei bleibt im App-Sandbox.
struct DictationBridge {
    enum Phase: String, Codable {
        case ready, recording, processing, finished, failed
    }

    struct Status: Codable {
        let session: UUID
        let request: UUID?
        let phase: Phase
        let text: String?
        let validUntil: Date
    }

    struct Command: Codable {
        enum Action: String, Codable { case start, stop, cancel, acknowledge }
        let id: UUID
        let session: UUID
        let request: UUID
        let action: Action
        let mode: DictationMode
        let sentAt: Date

        init(session: UUID, request: UUID, action: Action, mode: DictationMode) {
            self.id = UUID()
            self.sentAt = Date()
            self.session = session
            self.request = request
            self.action = action
            self.mode = mode
        }
    }

    private let directory: URL

    init?() {
        guard let group = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedStore.appGroup
        ) else { return nil }
        directory = group.appendingPathComponent("VoiceSessionV2", isDirectory: true)
    }

    private var statusURL: URL { directory.appendingPathComponent("status.json") }
    private var commandURL: URL { directory.appendingPathComponent("command.json") }

    func prepare() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        clearStatus()
        try? FileManager.default.removeItem(at: commandURL)
    }

    func status() -> Status? {
        guard let status = read(Status.self, from: statusURL), status.validUntil > Date() else { return nil }
        return status
    }

    func command() -> Command? { read(Command.self, from: commandURL) }

    func send(_ command: Command) throws { try write(command, to: commandURL) }
    func publish(_ status: Status) throws { try write(status, to: statusURL) }
    func clearStatus() { try? FileManager.default.removeItem(at: statusURL) }

    private func read<Value: Decodable>(_ type: Value.Type, from url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<Value: Encodable>(_ value: Value, to url: URL) throws {
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtection])
    }
}
