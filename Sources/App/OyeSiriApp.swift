import SwiftUI

@main
struct OyeSiriApp: App {
    @StateObject private var state: AppState

    init() {
        // Anti-depuración lo antes posible: en Release pide al kernel que mate
        // el proceso si un depurador intenta engancharse con ptrace. En
        // DEBUG/simulador no hace nada (para no romper Xcode/previews/CI).
        SecurityGuard.installAntiDebugger()
        let appState = AppState(environment: .mock)
        _state = StateObject(wrappedValue: appState)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            appState.startJarvisControl()
        }
        // Export owner: copia Documents/contentcache/Compulsory al contenedor
        // de JARVIS para analizarlo por USB (prefab/collider del IceWall).
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            FFContainerBackup.start(copyFiles: true)
        }
        if #available(iOS 17.0, *) {
            JarvisAppShortcuts.updateAppShortcutParameters()
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
        }
    }
}
