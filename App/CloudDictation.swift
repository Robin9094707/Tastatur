import Foundation

enum CloudDictation {
    static func transcribe(file: URL, model: String, language: String?, key: String) async throws -> String {
        let boundary = UUID().uuidString
        let url = URL(string: "https://api.openai.com/v1/audio/transcriptions")!
        var request = URLRequest(url: url, timeoutInterval: 45)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(contentsOf: "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8)
        }
        field("model", model)
        if let language {
            field(model == "gpt-transcribe" ? "languages[]" : "language", language)
        }
        body.append(contentsOf: "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"diktat.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n".utf8)
        body.append(try Data(contentsOf: file))
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 55
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.upload(for: request, from: body)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200...299: return try JSONDecoder().decode(Transcript.self, from: data).text
        case 401, 403: throw DictationError.message("OpenAI hat den API-Schlüssel abgelehnt.")
        case 404: throw DictationError.message("Das OpenAI-Modell ist für diesen API-Zugang nicht verfügbar.")
        case 429: throw DictationError.message("OpenAI-Limit erreicht. Prüfe dein API-Guthaben.")
        default: throw DictationError.message("OpenAI konnte das Diktat gerade nicht verarbeiten.")
        }
    }

    private struct Transcript: Decodable { let text: String }
}

enum DictationError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
}
