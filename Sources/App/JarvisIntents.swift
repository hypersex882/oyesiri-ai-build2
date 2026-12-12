import AppIntents
import Foundation
import ObjectiveC

/// Puente entre los Atajos/Siri y el AppState que está vivo en segundo plano.
final class JarvisCommandCenter {
    static let shared = JarvisCommandCenter()
    private static let pendingKey = "jarvis.pending.command"

    private weak var appState: AppState?

    private init() {}

    func attach(_ state: AppState) {
        appState = state
        guard let raw = UserDefaults.standard.string(forKey: Self.pendingKey),
              let command = VoiceCommand(rawValue: raw) else { return }
        UserDefaults.standard.removeObject(forKey: Self.pendingKey)
        DispatchQueue.main.async {
            state.performExternalCommand(command)
        }
    }

    /// `true` si el comando se entregó a un AppState vivo; `false` si la app
    /// no está corriendo. `persistIfIdle = false` evita dejar el comando
    /// pendiente (se dispararía en una apertura futura, fuera de contexto).
    @discardableResult
    func enqueue(_ command: VoiceCommand, persistIfIdle: Bool = true) -> Bool {
        let live = appState != nil
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let appState = self.appState {
                appState.performExternalCommand(command)
            } else if persistIfIdle {
                UserDefaults.standard.set(command.rawValue, forKey: Self.pendingKey)
            }
        }
        return live
    }
}

@available(iOS 17.0, *)
struct ActivateJarvisIntent: AppIntent {
    static var title: LocalizedStringResource = "Activar parches en JARVIS"
    static var description = IntentDescription("Aplica los parches preparados de JARVIS sin abrir la app.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        JarvisCommandCenter.shared.enqueue(.activate)
        return .result()
    }
}

@available(iOS 17.0, *)
struct DeactivateJarvisIntent: AppIntent {
    static var title: LocalizedStringResource = "Desactivar parches en JARVIS"
    static var description = IntentDescription("Restaura el juego original de JARVIS sin abrir la app.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        JarvisCommandCenter.shared.enqueue(.deactivate)
        return .result()
    }
}

@available(iOS 17.0, *)
struct ActivateFluoriteIntent: AppIntent {
    static var title: LocalizedStringResource = "Activar Fluorite en JARVIS"
    static var description = IntentDescription("Activa el code patch Fluorite preparado, al 40 % o antes de abrir Free Fire.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        JarvisCommandCenter.shared.enqueue(.activateFluorite)
        return .result()
    }
}

@available(iOS 17.0, *)
struct DeactivateFluoriteIntent: AppIntent {
    static var title: LocalizedStringResource = "Desactivar Fluorite en JARVIS"
    static var description = IntentDescription("Restaura los originales y desactiva Fluorite desde el lobby.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        JarvisCommandCenter.shared.enqueue(.deactivateFluorite)
        return .result()
    }
}


/// Abre Free Fire desde una acción de Atajos/AssistiveTouch. iOS no ofrece una
/// API pública para abrir otra app, así que se usa el espacio de trabajo del
/// sistema (el mismo que usa SpringBoard) y se prueban NORMAL y MAX.
enum FreeFireLauncher {
    private static let bundleIDs = ["com.dts.freefireth", "com.dts.freefiremax"]

    static func open() -> Bool {
        guard let cls = NSClassFromString("LSApplicationWorkspace") else { return false }
        let defaultSelector = NSSelectorFromString("defaultWorkspace")
        guard let meta = object_getClass(cls),
              let defaultIMP = class_getMethodImplementation(meta, defaultSelector) else { return false }
        typealias ClassGetter = @convention(c) (AnyClass, Selector) -> AnyObject?
        let getWorkspace = unsafeBitCast(defaultIMP, to: ClassGetter.self)
        guard let workspace = getWorkspace(cls, defaultSelector) as? NSObject else { return false }

        let openSelector = NSSelectorFromString("openApplicationWithBundleID:")
        guard let openIMP = class_getMethodImplementation(type(of: workspace), openSelector) else { return false }
        typealias Opener = @convention(c) (AnyObject, Selector, NSString) -> Bool
        let open = unsafeBitCast(openIMP, to: Opener.self)
        for bundleID in bundleIDs {
            if open(workspace, openSelector, bundleID as NSString) {
                return true
            }
        }
        return false
    }
}

@available(iOS 17.0, *)
struct OpenFreeFireIntent: AppIntent {
    static var title: LocalizedStringResource = "Abrir Free Fire"
    static var description = IntentDescription("Activa los parches preparados (si los hay) y abre Free Fire.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        // Fase A: con Free Fire cerrado, activar PRIMERO (el Holo se lee al
        // arrancar el juego) y lanzarlo en cuanto la escritura termine.
        let live = await MainActor.run {
            JarvisCommandCenter.shared.enqueue(.activateThenOpen, persistIfIdle: false)
        }
        if live {
            return .result(dialog: "Activando parches y abriendo Free Fire")
        }
        // JARVIS no está corriendo: no hay dónde activar; se abre el juego
        // directamente (comportamiento antiguo) sin dejar nada pendiente.
        let opened = await MainActor.run { FreeFireLauncher.open() }
        if opened {
            return .result(dialog: "Abriendo Free Fire (JARVIS no estaba activo)")
        }
        return .result(dialog: "No se pudo abrir Free Fire. Añade la app en Atajos.")
    }
}


@available(iOS 17.0, *)
enum JarvisActionOption: String, AppEnum, CaseIterable {
    case activate
    case deactivate

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Acción")
    static var caseDisplayRepresentations: [JarvisActionOption: DisplayRepresentation] = [
        .activate: DisplayRepresentation(title: "Activar"),
        .deactivate: DisplayRepresentation(title: "Desactivar")
    ]
}

/// Acción combinada para cuando iOS no indexa una de las acciones individuales.
@available(iOS 17.0, *)
struct ControlJarvisIntent: AppIntent {
    static var title: LocalizedStringResource = "Controlar parches JARVIS"
    static var description = IntentDescription("Activa o desactiva los parches preparados de JARVIS.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Acción", default: .activate)
    var action: JarvisActionOption

    static var parameterSummary: some ParameterSummary {
        Summary("Controlar parches JARVIS: \(\.$action)")
    }

    func perform() async throws -> some IntentResult {
        let command: VoiceCommand = action == .activate ? .activate : .deactivate
        JarvisCommandCenter.shared.enqueue(command)
        if action == .activate {
            return .result(dialog: "Activando parches")
        }
        return .result(dialog: "Desactivando parches")
    }
}

@available(iOS 17.0, *)
struct JarvisAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ActivateJarvisIntent(),
            phrases: [
                "Activar parches en \(.applicationName)",
                "Activar los parches de \(.applicationName)"
            ],
            shortTitle: "Activar parches",
            systemImageName: "bolt.fill"
        )
        AppShortcut(
            intent: DeactivateJarvisIntent(),
            phrases: [
                "Desactivar parches en \(.applicationName)",
                "Desactivar los parches de \(.applicationName)"
            ],
            shortTitle: "Desactivar parches",
            systemImageName: "bolt.slash.fill"
        )
        AppShortcut(
            intent: OpenFreeFireIntent(),
            phrases: [
                "Abrir Free Fire con \(.applicationName)"
            ],
            shortTitle: "Abrir Free Fire",
            systemImageName: "gamecontroller.fill"
        )
        AppShortcut(
            intent: ControlJarvisIntent(),
            phrases: [
                "Controlar parches en \(.applicationName)"
            ],
            shortTitle: "Controlar JARVIS",
            systemImageName: "bolt.circle.fill"
        )
        AppShortcut(
            intent: ActivateFluoriteIntent(),
            phrases: [
                "Activar Fluorite en \(.applicationName)",
                "Activar el code patch Fluorite en \(.applicationName)"
            ],
            shortTitle: "Activar Fluorite",
            systemImageName: "bolt.fill"
        )
        AppShortcut(
            intent: DeactivateFluoriteIntent(),
            phrases: [
                "Desactivar Fluorite en \(.applicationName)"
            ],
            shortTitle: "Desactivar Fluorite",
            systemImageName: "bolt.slash.fill"
        )
    }
}
