import Foundation

public enum SpeechError: LocalizedError {
    case invalidServer, invalidAudio, unavailable, invalidResponse
    public var errorDescription: String? {
        switch self {
        case .invalidServer: return "Use a Tailscale IPv4 HTTP server or an HTTPS server URL, without credentials, path or query."
        case .invalidAudio: return "Audio must be nonempty and no larger than 25 MiB. The original is retained."
        case .unavailable: return "Transcription unavailable. Check Tailscale and the server, then retry the retained audio. No fallback was used."
        case .invalidResponse: return "The server returned no usable transcript. Audio is retained for retry."
        }
    }
}

public enum SpeechEndpoint {
    public static let defaultURL = "http://100.81.16.55:18778"
    public static func validate(_ value: String) throws -> URL {
        guard let components = URLComponents(string: value), let url = components.url,
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.path.isEmpty || components.path == "/",
              components.port == nil || (1...65535).contains(components.port!) else { throw SpeechError.invalidServer }
        if components.scheme == "https" { return url }
        let pieces = host.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = pieces.compactMap { part -> Int? in
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }),
                  let number = Int(part), (0...255).contains(number), String(number) == part else { return nil }
            return number
        }
        guard components.scheme == "http", pieces.count == 4, numbers.count == 4,
              numbers[0] == 100, (64...127).contains(numbers[1]) else { throw SpeechError.invalidServer }
        return url
    }
}

private final class NoSpeechRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

public struct SpeechHTTPClient: Sendable {
    public init() {}
    public func transcribe(audio: URL, server: String) async throws -> String {
        Diagnostics.shared.record(.network, .requested)
        let base = try SpeechEndpoint.validate(server)
        let size = try audio.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= 25 * 1024 * 1024 else { throw SpeechError.invalidAudio }
        let data = try Data(contentsOf: audio, options: .mappedIfSafe)
        guard !data.isEmpty, data.count <= 25 * 1024 * 1024 else { throw SpeechError.invalidAudio }
        let contentType: String
        switch audio.pathExtension.lowercased() {
        case "m4a": contentType = "audio/mp4"
        case "ogg", "opus": contentType = "audio/ogg"
        case "wav": contentType = "audio/wav"
        case "mp3": contentType = "audio/mpeg"
        default: throw SpeechError.invalidAudio
        }
        var request = URLRequest(url: base.appendingPathComponent("v1/audio/transcriptions"))
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 140
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 140
        config.timeoutIntervalForResource = 150
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.connectionProxyDictionary = [:]
        let session = URLSession(configuration: config, delegate: NoSpeechRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            if let http = response as? HTTPURLResponse { Diagnostics.shared.record(.network, .httpResponse, code: http.statusCode) }
            guard let response = response as? HTTPURLResponse, response.statusCode == 200,
                  response.mimeType == "application/json" else { throw SpeechError.unavailable }
            var body = Data()
            for try await byte in bytes {
                try Task.checkCancellation()
                guard body.count < 2 * 1024 * 1024 else { throw SpeechError.invalidResponse }
                body.append(byte)
            }
            struct Result: Decodable { let text: String }
            let text = try JSONDecoder().decode(Result.self, from: body).text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw SpeechError.invalidResponse }
            return text
        } catch let error as SpeechError { throw error }
        catch is CancellationError { throw CancellationError() }
        catch {
            // The numeric URL-loading error is safe; its description/userInfo can contain secrets.
            Diagnostics.shared.record(.network, .transportError, code: (error as NSError).code)
            throw SpeechError.unavailable
        }
    }
}
