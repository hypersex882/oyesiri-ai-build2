import Foundation

/// Herramientas que el Copilot puede consultar antes de responder.
///
/// La IA no inventa el estado de la cuenta: pide estas herramientas y recibe
/// datos reales y ya saneados. Nunca se le entrega la clave de licencia ni el
/// UDID completo.
struct CopilotToolbox {

    static let definitions: [[String: Any]] = [
        [
            "type": "function",
            "function": [
                "name": "get_service_health",
                "description": "Comprueba el estado real del servidor JARVIS. Úsala cuando el usuario pregunte por 502, caídas, conexión o disponibilidad.",
                "parameters": ["type": "object", "properties": [:], "required": []]
            ]
        ],
        [
            "type": "function",
            "function": [
                "name": "get_account_state",
                "description": "Devuelve el estado saneado de la cuenta: licencia, plan, vigencia, parches, UID enmascarado y Holo.",
                "parameters": ["type": "object", "properties": [:], "required": []]
            ]
        ],
        [
            "type": "function",
            "function": [
                "name": "get_app_catalog",
                "description": "Devuelve las funciones y packs disponibles en JARVIS para recomendar sin inventar.",
                "parameters": ["type": "object", "properties": [:], "required": []]
            ]
        ],
        [
            "type": "function",
            "function": [
                "name": "get_help_guide",
                "description": "Devuelve la guía oficial de activación, restauración y solución de errores de JARVIS.",
                "parameters": ["type": "object", "properties": [:], "required": []]
            ]
        ]
    ]

    /// Contexto real que se inyecta antes de la llamada a la IA.
    @MainActor
    static func preflight(state: AppState) async -> String {
        let health = await serviceHealth()
        return """
        SERVICIO (en vivo): \(health)
        CUENTA: \(accountState(state))
        CATÁLOGO: \(appCatalog())
        GUÍA: \(helpGuide())
        """
    }

    @MainActor
    static func execute(name: String, arguments: [String: Any], state: AppState) async -> String {
        switch name {
        case "get_service_health":
            return await serviceHealth()
        case "get_account_state":
            return accountState(state)
        case "get_app_catalog":
            return appCatalog()
        case "get_help_guide":
            return helpGuide()
        default:
            return json(["error": "unknown_tool", "name": name])
        }
    }

    // MARK: - Servicio

    private static func serviceHealth() async -> String {
        let url = RemoteConfig.studioBase.appendingPathComponent("api/health")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        request.setValue("JARVIS-Intelligence/1.0", forHTTPHeaderField: "User-Agent")

        let start = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let latency = Int(Date().timeIntervalSince(start) * 1000)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            var result: [String: Any] = [
                "http_status": status,
                "latency_ms": latency,
                "reachable": (200..<300).contains(status)
            ]
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let ok = object["ok"] { result["ok"] = ok }
                if let service = object["service"] { result["service"] = service }
                if let maintenance = object["owner_maintenance"] { result["maintenance"] = maintenance }
            }
            return json(result)
        } catch {
            return json([
                "reachable": false,
                "error": "No se pudo contactar con el servidor",
                "latency_ms": Int(Date().timeIntervalSince(start) * 1000)
            ])
        }
    }

    // MARK: - Cuenta

    @MainActor
    private static func accountState(_ state: AppState) -> String {
        var result: [String: Any] = [
            "activation": state.activationState.titleKey,
            "holo": state.holoEnabled,
            "server": RemoteConfig.studioBase.host ?? "desconocido",
            "app_version": state.updateInfo.installedVersion
        ]
        if let session = state.remoteSession {
            result["session"] = session.isExpired ? "vencida" : "activa"
            if let license = session.license {
                result["license"] = [
                    "plan": license.plan,
                    "active": license.isActive,
                    "remaining": license.remainingText
                ]
            }
        } else {
            result["session"] = "sin_iniciar"
        }
        if let identity = state.ffIdentity {
            result["ff_uid"] = identity.maskedUID
            result["ff_region"] = identity.region
            result["ff_name"] = identity.displayName
        } else {
            result["ff_uid"] = "sin_vincular"
        }
        if state.activationState.isFailed {
            result["activation_error"] = true
        }
        return json(result)
    }

    // MARK: - Catálogo

    private static func appCatalog() -> String {
        return json([
            "modules": [
                "AIM": ["pecho", "cabeza", "cuello", "drag", "balas_magicas"],
                "HOLO": ["colores y efectos por arma", "preparar", "activar", "desactivar"],
                "GLOO": ["transparencia", "color y logo (contentcache)"],
                "SKINS": ["armas", "personajes", "Gloo", "mochilas", "paracaídas"],
                "UI": ["crosshair", "HUD", "pantallas de carga"],
                "ESTADO": ["licencia", "cuenta FF", "estado del servicio"]
            ],
            "limits": [
                "3106 solo cambia contentcache",
                "no atraviesa paredes en partida",
                "no cambia daño, vida, velocidad ni servidor",
                "los cambios visuales son del lado del cliente"
            ]
        ])
    }

    private static func helpGuide() -> String {
        return """
        GUÍA JARVIS
        1. AIM: elige zona, pulsa preparar, espera PREPARADO y activa con el juego cerrado.
        2. HOLO: elige color/efecto en Aim, prepara, activa y reinicia Free Fire.
        3. Para restaurar: desactiva en el lobby; si la app no responde, Config → Herramientas → Restaurar originales.
        4. 502: suele ser túnel/servidor. Reintenta; si persiste, revisa Estado.
        5. 401/403: licencia, sesión o UDID. Cierra sesión y vuelve a entrar.
        6. GLOO: 3106 cambia apariencia; no atraviesa paredes en partida.
        """
    }

    // MARK: - Utilidades

    private static func json(_ object: [String: Any]) -> String {
        guard
            let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
            let text = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return text
    }
}
