import Foundation

enum JarvisControlError: LocalizedError {
    case unavailable
    case badResponse

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "No se pudo conectar con JARVIS. Abre JARVIS y déjalo en segundo plano."
        case .badResponse:
            return "JARVIS no respondió correctamente."
        }
    }
}

enum JarvisControlClient {
    static let base = "http://127.0.0.1:18765"

    static func call(_ path: String) async throws -> String {
        guard let url = URL(string: base + path) else { throw JarvisControlError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 5
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw JarvisControlError.unavailable
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
