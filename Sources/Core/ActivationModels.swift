import Foundation

/// Estado del sistema de activación de parches.
enum ActivationState: Equatable {
    case inactive
    case preparing
    case ready
    case activating
    case active
    case deactivating
    case unsupported(String)
    case failed(String)

    var isBusy: Bool {
        self == .preparing || self == .activating || self == .deactivating
    }

    var isActive: Bool {
        self == .active
    }

    var isReady: Bool {
        self == .ready
    }

    /// `true` en `.failed` (asociado): `== .failed` no compila porque el caso
    /// lleva payload y en posición de valor es de tipo función.
    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    var titleKey: String {
        switch self {
        case .inactive: return "DESACTIVADO"
        case .preparing: return "PREPARANDO…"
        case .ready: return "PREPARADO"
        case .activating: return "ACTIVANDO…"
        case .active: return "ACTIVO"
        case .deactivating: return "DESACTIVANDO…"
        case .unsupported: return "NO COMPATIBLE"
        case .failed: return "ERROR"
        }
    }

    var detailKey: String {
        switch self {
        case .inactive:
            return "Juego original. HOLO se elige y se activa en su tarjeta de Aim; AIM · 40% añade el Aim cuando quieras."
        case .preparing:
            return "Generando el paquete en el servidor y respaldando originales. No se escribe nada en el juego."
        case .ready:
            return "Paquete preparado y guardado: NO se ha escrito nada en el juego. Pulsa el botón del componente."
        case .activating:
            return "Escribiendo los parches en el juego…"
        case .active:
            return "Parches aplicados. Entra a la partida; desactiva en el lobby para restaurar."
        case .deactivating:
            return "Restaurando los archivos originales…"
        case .unsupported(let message):
            return message
        case .failed(let message):
            return message
        }
    }
}

enum LoginStage {
    case license
    case udid
    /// Paso 3: UID de Free Fire (obligatorio, con salida si el servidor FF no
    /// está configurado o caído).
    case freeFire
}

enum VoiceCommand: String {
    case activate
    case deactivate
    /// Atajo "Abrir Free Fire": activa los parches preparados (si los hay)
    /// y después lanza el juego — el Holo se escribe con el juego cerrado.
    case activateThenOpen
    case activateFluorite
    case deactivateFluorite

    /// Texto para logs y diálogos de los Atajos/Siri.
    var intentLabel: String {
        switch self {
        case .activate: return "activar"
        case .deactivate: return "desactivar"
        case .activateThenOpen: return "activar y abrir Free Fire"
        case .activateFluorite: return "activar Fluorite"
        case .deactivateFluorite: return "desactivar Fluorite"
        }
    }
}
