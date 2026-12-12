import SwiftUI

/// Raíz: login a pantalla completa o shell con pestañas.
struct RootView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Group {
                if state.isLoggedIn {
                    AppShell()
                        .transition(.opacity)
                } else {
                    LoginView()
                        .transition(.opacity)
                }
            }

            if state.showBootSequence {
                JarvisBootView()
                    .transition(.opacity)
                    .zIndex(50)
            }

            if scenePhase != .active {
                PrivacyShield()
                    .zIndex(500)
            }

            if let warning = state.securityWarning {
                SecurityBlockView(message: warning)
                    .zIndex(110)
            } else if let update = state.requiredUpdate {
                UpdateRequiredView(info: update)
                    .zIndex(100)
            } else if state.isLoggedIn, let update = state.availableUpdate {
                VStack {
                    UpdateAvailableBanner(info: update)
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                    Spacer()
                }
                .zIndex(40)
            }
        }
        .preferredColorScheme(state.themeMode.colorScheme)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: state.isLoggedIn)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: state.showBootSequence)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.30), value: state.requiredUpdate)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.30), value: state.availableUpdate)
        .tint(Tokens.accent)
        .onOpenURL { url in
            handleControlURL(url)
        }
        .task {
            if !state.isDemoSession {
                async let manifest: Void = state.checkRemoteManifest()
                async let update: Void = state.checkForUpdate()
                _ = await (manifest, update)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, !state.isDemoSession else { return }
            Task {
                async let manifest: Void = state.checkRemoteManifest()
                async let update: Void = state.checkForUpdate()
                _ = await (manifest, update)
            }
        }
    }

    /// Atajos/AssistiveTouch vía URL scheme (no depende de AppIntents):
    /// jarvis://fluorite/prepare|activate|deactivate
    private func handleControlURL(_ url: URL) {
        guard url.scheme?.lowercased() == "jarvis" else { return }
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        if host == "fluorite" {
            switch path {
            case "/prepare", "prepare":
                state.prepareFluorite()
            case "/activate", "activate":
                if state.fluoritePrepared || state.fluoriteActive {
                    state.activateFluorite()
                } else {
                    state.showToast("Prepara Fluorite primero en Aim", style: .info)
                }
            case "/deactivate", "deactivate":
                state.deactivateFluorite()
            default:
                state.showToast("Acción Fluorite desconocida", style: .info)
            }
        }
    }
}
