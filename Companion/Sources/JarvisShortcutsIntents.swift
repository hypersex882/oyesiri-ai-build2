import AppIntents
import Foundation

struct ActivateJarvisPatchesIntent: AppIntent {
    static var title: LocalizedStringResource = "Activar parches JARVIS"
    static var description = IntentDescription("Activa AIM/Holo y los parches preparados en JARVIS, sin abrir JARVIS.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            _ = try await JarvisControlClient.call("/patches/activate")
            return .result(dialog: "Parches JARVIS activados")
        } catch {
            return .result(dialog: "\(error.localizedDescription)")
        }
    }
}

struct DeactivateJarvisPatchesIntent: AppIntent {
    static var title: LocalizedStringResource = "Desactivar parches JARVIS"
    static var description = IntentDescription("Restaura los originales y desactiva los parches de JARVIS, sin abrir JARVIS.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            _ = try await JarvisControlClient.call("/patches/deactivate")
            return .result(dialog: "Parches JARVIS desactivados")
        } catch {
            return .result(dialog: "\(error.localizedDescription)")
        }
    }
}

struct ActivateFluoriteIntent: AppIntent {
    static var title: LocalizedStringResource = "Activar Fluorite"
    static var description = IntentDescription("Activa Fluorite en Free Fire sin abrir JARVIS.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            _ = try await JarvisControlClient.call("/fluorite/activate")
            return .result(dialog: "Fluorite activado")
        } catch {
            return .result(dialog: "\(error.localizedDescription)")
        }
    }
}

struct DeactivateFluoriteIntent: AppIntent {
    static var title: LocalizedStringResource = "Desactivar Fluorite"
    static var description = IntentDescription("Desactiva Fluorite y restaura los originales, sin abrir JARVIS.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            _ = try await JarvisControlClient.call("/fluorite/deactivate")
            return .result(dialog: "Fluorite desactivado")
        } catch {
            return .result(dialog: "\(error.localizedDescription)")
        }
    }
}

struct PrepareFluoriteIntent: AppIntent {
    static var title: LocalizedStringResource = "Preparar Fluorite"
    static var description = IntentDescription("Prepara el paquete Fluorite en JARVIS, sin abrir JARVIS.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            _ = try await JarvisControlClient.call("/fluorite/prepare")
            return .result(dialog: "Preparando Fluorite")
        } catch {
            return .result(dialog: "\(error.localizedDescription)")
        }
    }
}

struct JarvisShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ActivateJarvisPatchesIntent(),
            phrases: [
                "Activar parches en \(.applicationName)",
                "Activar los parches de \(.applicationName)"
            ],
            shortTitle: "Activar parches",
            systemImageName: "bolt.fill"
        )
        AppShortcut(
            intent: DeactivateJarvisPatchesIntent(),
            phrases: [
                "Desactivar parches en \(.applicationName)",
                "Desactivar los parches de \(.applicationName)"
            ],
            shortTitle: "Desactivar parches",
            systemImageName: "bolt.slash.fill"
        )
        AppShortcut(
            intent: ActivateFluoriteIntent(),
            phrases: [
                "Activar Fluorite en \(.applicationName)",
                "Activar el code patch Fluorite en \(.applicationName)"
            ],
            shortTitle: "Activar Fluorite",
            systemImageName: "flame.fill"
        )
        AppShortcut(
            intent: DeactivateFluoriteIntent(),
            phrases: [
                "Desactivar Fluorite en \(.applicationName)"
            ],
            shortTitle: "Desactivar Fluorite",
            systemImageName: "xmark.circle"
        )
        AppShortcut(
            intent: PrepareFluoriteIntent(),
            phrases: [
                "Preparar Fluorite en \(.applicationName)"
            ],
            shortTitle: "Preparar Fluorite",
            systemImageName: "square.and.arrow.down"
        )
    }
}
