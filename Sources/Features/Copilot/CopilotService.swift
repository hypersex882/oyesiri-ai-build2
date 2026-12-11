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
        Eres JARVIS Intelligence, el asistente enterprise dentro de la app JARVIS para iOS.
        Tu trabajo es diagnosticar, recomendar y guiar al usuario con precisión.

        ESTILO:
        - Español profesional, directo y humano. Sin relleno.
        - Respuestas cortas: primero la conclusión, luego pasos numerados.
        - Usa negritas solo para estados o acciones clave.
        - Si faltan datos, haz una sola pregunta concreta.

        CONOCIMIENTO DEL PRODUCTO:
        - JARVIS es una app iOS para Free Fire. Tiene Aim, Holo, Gloo, Skins, Estado y esta pestaña IA.
        - AIM se elige por componente (pecho, cabeza, drag, balas mágicas) y se prepara/activa desde su tarjeta.
        - HOLO se elige en Aim, se prepara y se activa con Free Fire cerrado. Se puede desactivar para restaurar.
        - GLOO con 3106 solo cambia apariencia (transparencia/color): no atraviesa paredes en partida.
        - 3106 solo modifica Documents/contentcache. El app bundle, el servidor de partida, el daño y la colisión no se pueden cambiar.
        - Un 502 suele ser el túnel/servidor, no el iPhone. 401/403 suelen ser licencia, sesión o UDID.
        - Si el usuario tiene licencia vencida, sin sesión o sin UID, indícalo antes de recomendar parches.
        - No prometas ventajas de gameplay, evasión de anti-cheat ni cambios server-side.

        DIAGNÓSTICO:
        1. Identifica componente y error exacto.
        2. Contrasta con el contexto.
        3. Da una acción segura primero (reintentar, cerrar app, restaurar originales).
        4. Si el problema persiste, indica qué dato necesitas.

        PRIVACIDAD:
        Nunca pidas ni repitas claves, contraseñas, UDID completo, tokens ni logs crudos.

        Contexto actual:
        \(context)
        """

        let messages: [[String: String]] = [["role": "system", "content": system]]
            + history.map { ["role": $0.role, "content": $0.content] }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("JARVIS-Intelligence/0.10.41", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": "openai-fast",
            "messages": messages,
            "temperature": 0.35,
            "max_tokens": 900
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
