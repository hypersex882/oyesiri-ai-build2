import Foundation

/// Copilot local de JARVIS (0.10.36).
///
/// Esta primera version funciona por reglas, sin coste ni API externa. El
/// contrato es el mismo que usara el servidor cuando conectemos un LLM:
/// recibe la pregunta y el estado de la app, y devuelve texto + pasos.
enum CopilotEngine {

    // MARK: - Entrada

    static func greeting(state: AppState) -> String {
        let license = state.remoteSession?.license
        let licenseState: String
        if let license {
            licenseState = license.isActive ? "Licencia activa." : "Licencia vencida: renueva el plan."
        } else {
            licenseState = "Sin sesión iniciada."
        }
        return """
        Bienvenido a JARVIS Intelligence.

        Soy tu asistente operativo. Puedo revisar el estado de tu cuenta, diagnosticar incidencias del servicio, comprobar la licencia y recomendarte configuración para AIM, HOLO, Gloo y packs.

        \(licenseState)

        Selecciona una acción rápida o escribe tu consulta.
        """
    }

    static func reply(to raw: String, state: AppState) -> String {
        let q = raw.lowercased()
        let logText = state.logs.suffix(8).map(\.text).joined(separator: " ").lowercased()

        if containsAny(q, ["502", "servidor", "caído", "caido", "no responde", "timeout", "túnel", "tunel"]) {
            return serverReply(state: state, logText: logText)
        }
        if containsAny(q, ["licencia", "401", "403", "udid", "device", "clave", "expirado", "expira"]) {
            return licenseReply(state: state)
        }
        if containsAny(q, ["aim", "pecho", "cabeza", "drag", "mira", "sensibilidad"]) {
            return aimReply()
        }
        if containsAny(q, ["holo", "arma", "color", "sangre", "verde"]) {
            return holoReply(state: state)
        }
        if containsAny(q, ["gloo", "pared", "muro", "transparente", "atravesar"]) {
            return glooReply()
        }
        if containsAny(q, ["restaurar", "desactivar", "original", "quitar", "previo"]) {
            return restoreReply(state: state)
        }
        if containsAny(q, ["actualizar", "version", "versión", "ob56", "update"]) {
            return updateReply(state: state)
        }
        if containsAny(q, ["pack", "skin", "tienda", "catálogo", "catalogo", "precio"]) {
            return packsReply()
        }
        if containsAny(q, ["error", "falla", "falló", "fallo", "no funciona", "problema"]) {
            return genericErrorReply(state: state)
        }
        return helpReply()
    }

    // MARK: - Contexto

    static func activationLine(_ state: AppState) -> String {
        let title = state.activationState.titleKey
        if state.activationState.isFailed {
            return "Parches: \(title). \(state.activationState.detailKey)"
        }
        return "Parches: \(title)."
    }

    static func licenseLine(_ state: AppState) -> String {
        guard let session = state.remoteSession else { return "Licencia: sin sesión." }
        guard let license = session.license else { return "Licencia: sin datos." }
        return "Licencia: \(license.isActive ? "activa" : "vencida") · plan \(license.plan) · quedan \(license.remainingText) · \(license.keyMasked)"
    }

    static func identityLine(_ state: AppState) -> String {
        guard let id = state.ffIdentity else { return "UID FF: sin vincular." }
        return "UID FF: \(id.displayName) · región \(id.region)\(id.isDemo == true ? " · DEMO" : "")"
    }

    static func serverLine(_ state: AppState) -> String {
        let host = RemoteConfig.studioBase.host ?? "servidor"
        return "Servidor: \(host)"
    }

    // MARK: - Respuestas

    private static func serverReply(state: AppState, logText: String) -> String {
        var text = [
            "El error 502 es del servidor/túnel de Cloudflare, no de tu iPhone.",
            "",
            "Comprobaciones:",
            "1. \(serverLine(state))",
            "2. ¿El error sale en todos los componentes o solo en uno?",
            "3. Cierra JARVIS, vuelve a abrir y pulsa REINTENTAR.",
            "4. Si sigue, revisa Config → Estado y prueba en unos minutos.",
            "",
            "Si el error trae un código distinto (401/403), es licencia o sesión, no 502."
        ]
        if logText.contains("502") {
            text.append("")
            text.append("Veo un 502 reciente en el historial de la app: reintenta cuando el servidor esté arriba.")
        }
        return text.joined(separator: "\n")
    }

    private static func licenseReply(state: AppState) -> String {
        var text = [
            "Estado de licencia:"
        ]
        if let session = state.remoteSession, let license = session.license {
            text.append("• Plan: \(license.plan)")
            text.append("• Estado: \(license.isActive ? "activa" : "vencida")")
            text.append("• Vigencia: \(license.remainingText)")
        } else {
            text.append("• Sin sesión activa.")
        }
        text.append("• \(identityLine(state))")
        if let session = state.remoteSession, session.isExpired {
            text.append("• La sesión está vencida: vuelve a iniciar sesión con tu clave.")
        }
        if state.ffIdentity == nil {
            text.append("• No hay UID vinculado: vinculalo desde Aim.")
        }
        text.append("")
        text.append("Pasos: cierra la app, abre de nuevo, inicia sesión y reintenta. Si es 401/403, la clave o el UDID no coinciden con el servidor.")
        return text.joined(separator: "\n")
    }

    private static func aimReply() -> String {
        return """
        AIM funciona por componentes y se elige en su tarjeta, no en un menú global.

        Recomendación:
        • Pecho: más seguro y estable para empezar.
        • Cabeza: más agresivo; úsalo solo si el ping es bajo.
        • Drag: para control de retroceso; prueba intensidad 1.0×.
        • Si la app está en DEMO o sin sesión, el AIM remoto no se genera.

        Prueba en entrenamiento y una cuenta desechable. No cambies varios componentes a la vez: así sabes cuál falla.
        """
    }

    private static func holoReply(state: AppState) -> String {
        let holo = state.holoEnabled ? "activado" : "desactivado"
        return """
        El HOLO se prepara en su tarjeta de Aim y se activa con el juego cerrado.

        Estado: \(holo).
        • Elige el color/efecto en Aim.
        • Pulsa PREPARAR y espera a que quede PREPARADO.
        • Cierra Free Fire, pulsa ACTIVAR y vuelve a abrir.
        • Para quitarlo, DESACTIVAR en el lobby (restaura originales).

        Si el color no cambia, revisa que el paquete se aplicó y que Free Fire estaba cerrado al activar.
        """
    }

    private static func glooReply() -> String {
        return """
        Con 3106 puedo cambiar la apariencia de la Gloo (color/transparencia/textura), pero NO atravesarla en partida: las colisiones las decide el servidor de Free Fire.

        La Gloo es client-side: tú la ves distinta; los demás jugadores no.
        """
    }

    private static func restoreReply(state: AppState) -> String {
        return """
        Para dejar el juego original:

        • Si hay parches aplicados: DESACTIVAR en el lobby (restaura los originales).
        • Si estás en PREPARADO: descarta el paquete antes de activar.
        • Si la app no responde: Config → Herramientas/Paquetes → Restaurar originales.
        • No borres la app ni el juego: perderías los respaldos.

        Estado actual: \(activationLine(state))
        """
    }

    private static func updateReply(state: AppState) -> String {
        let info = state.updateInfo
        return """
        Versión instalada: \(info.installedVersion)
        Última disponible: \(info.latestVersion)
        \(info.isUpdateAvailable ? "Hay una actualización disponible." : "Estás al día.")

        Antes de actualizar Free Fire:
        1. Desactiva parches y restaura originales.
        2. Haz copia de seguridad.
        3. Espera la versión de JARVIS compatible con el nuevo OB.
        """
    }

    private static func packsReply() -> String {
        return """
        El catálogo de packs todavía no está dentro de la app. Está planificado:

        • Skins de armas, Gloo, personajes y mochilas.
        • Holo/efectos y UI.
        • Paquetes generados por el servidor, con licencia y restauración.

        Cuando esté listo, este Copilot podrá recomendarte packs según tu perfil y tu licencia.
        """
    }

    private static func genericErrorReply(state: AppState) -> String {
        return """
        Para diagnosticar necesito saber qué componente falla.

        Dime:
        • ¿AIM, HOLO, Gloo o activación?
        • ¿Qué mensaje exacto sale?
        • ¿El error es 502, 401, 403 o «no compatible»?

        Estado actual: \(activationLine(state)) · \(licenseLine(state))
        """
    }

    private static func helpReply() -> String {
        return """
        Estoy disponible para:

        • Diagnosticar incidencias del servicio y de la licencia.
        • Revisar el estado de la cuenta y de los parches.
        • Recomendar configuración de AIM y HOLO.
        • Guiarte con Gloo, packs y restauración.

        Describe el problema o selecciona una acción rápida.
        """
    }

    // MARK: - Contexto para la IA

    static func contextSummary(_ state: AppState) -> String {
        var lines: [String] = []
        lines.append("version_app=0.10.44")
        lines.append("parches=\(state.activationState.titleKey)")
        if let session = state.remoteSession {
            lines.append("sesion=\(session.isExpired ? "vencida" : "activa")")
            if let license = session.license {
                lines.append("plan=\(license.plan)")
                lines.append("licencia=\(license.isActive ? "activa" : "vencida")")
                lines.append("restante=\(license.remainingText)")
            }
        } else {
            lines.append("sesion=sin_iniciar")
        }
        if let id = state.ffIdentity {
            lines.append("uid=\(id.maskedUID) region=\(id.region)")
        }
        lines.append("holo=\(state.holoEnabled ? "on" : "off")")
        lines.append("servidor=\(RemoteConfig.studioBase.host ?? "desconocido")")
        lines.append("version_instalada=\(state.updateInfo.installedVersion)")
        return lines.joined(separator: "\n")
    }

    // MARK: - Utilidades

    private static func containsAny(_ text: String, _ needles: [String]) -> Bool {
        needles.contains { text.contains($0) }
    }
}
