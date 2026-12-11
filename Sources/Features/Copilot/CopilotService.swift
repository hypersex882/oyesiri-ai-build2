import Foundation

/// Puente de IA de JARVIS Intelligence.
///
/// Antes de llamar al modelo, la app recopila el estado real (servidor, cuenta,
/// catálogo y guía) y lo inyecta en el contexto. Así la IA no inventa el estado
/// y no necesita una segunda petición (el plan gratuito limita a 1/45 s).
///
/// El contexto está saneado: nunca incluye la clave de licencia ni el UDID
/// completo.
enum CopilotService {

    private static let endpoint = URL(string: "https://text.pollinations.ai/openai")!

    struct Turn {
        let role: String // "user" | "assistant"
        let content: String
    }

    enum CopilotError: Error {
        case badResponse
        case badPayload
    }

    static func reply(history: [Turn], context: String) async throws -> String {
        let system = """
        Eres JARVIS Intelligence, el asistente enterprise de la app JARVIS para iOS.
        Tu objetivo es resolver, no lucirte: diagnóstico preciso, recomendación segura y pasos claros.

        ESTILO
        - Español profesional y directo. Sin relleno.
        - Primero la conclusión; después pasos numerados.
        - Usa negritas solo para estados/acciones.
        - Si falta un dato, haz una sola pregunta.

        REGLAS
        - Usa los DATOS REALES del contexto; no inventes el estado de la cuenta.
        - Si el servicio no responde, dilo y sugiere reintentar.
        - AIM se prepara y activa por componente.
        - HOLO se activa con Free Fire cerrado; se desactiva para restaurar.
        - GLOO 3106 es solo apariencia: no atraviesa paredes en partida.
        - 3106 solo toca contentcache; no daño, vida, colisión ni servidor.
        - 502 = túnel/servidor. 401/403 = licencia, sesión o UDID.
        - Licencia vencida o sin sesión: indícalo antes de recomendar parches.
        - No prometas ventajas de gameplay ni evasión de anti-cheat.
        - Nunca pidas ni repitas claves, contraseñas, UDID completo ni tokens.

        CONTEXTO Y DATOS REALES
        \(context)
        """

        var messages: [[String: Any]] = [["role": "system", "content": system]]
        for turn in history {
            messages.append(["role": turn.role, "content": turn.content])
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("JARVIS-Intelligence/0.10.43", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": "openai-fast",
            "messages": messages,
            "temperature": 0.3,
            "max_tokens": 1100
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
}
