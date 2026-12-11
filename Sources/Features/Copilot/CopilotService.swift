import Foundation

/// Puente de IA de JARVIS Copilot (0.10.39).
///
/// Llama a un endpoint OpenAI-compatible sin clave para el modo beta. El
/// contexto que se envía está limpio: nunca incluye la clave de licencia, el
/// UDID completo ni logs crudos.
enum CopilotService {

    private static let endpoint = URL(string: "https://text.pollinations.ai/openai")!

    struct Turn {
        let role: String // "user" | "assistant"
        let content: String
    }

    static func reply(history: [Turn], context: String) async throws -> String {
        let system = """
        Eres JARVIS Copilot, el asistente dentro de la app JARVIS (iOS) para Free Fire.
        Responde en español, claro y breve, con pasos concretos.
        Ayudas con: errores 502/401/403, licencia, UDID, AIM, HOLO, Gloo, packs,
        activar/desactivar/restaurar parches, versiones y compatibilidad.
        No inventes funciones que la app no tiene. No prometas atravesar paredes,
        cambiar el servidor ni ventajas de gameplay: 3106 solo modifica contentcache
        y los cambios visuales son del lado del cliente.
        Nunca pidas ni repitas claves, contraseñas, UDID completo o datos privados.
        Si el problema es de servidor, sugiere reintentar y revisar el estado.
        Contexto actual (puede estar vacío):
        \(context)
        """

        let messages: [[String: String]] = [["role": "system", "content": system]]
            + history.map { ["role": $0.role, "content": $0.content] }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("JARVIS-Copilot/0.10.40", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": "openai",
            "messages": messages,
            "temperature": 0.5
        ])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CopilotError.badResponse
        }
        guard
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = root["choices"] as? [[String: Any]],
            let first = choices.first,
            let message = first["message"] as? [String: Any],
            let content = message["content"] as? String,
            !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw CopilotError.badPayload
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    enum CopilotError: Error {
        case badResponse
        case badPayload
    }
}
