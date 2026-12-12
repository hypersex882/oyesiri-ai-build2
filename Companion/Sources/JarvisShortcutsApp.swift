import AppIntents
import SwiftUI

@main
struct JarvisShortcutsApp: App {
    init() {
        if #available(iOS 17.0, *) {
            JarvisShortcutsProvider.updateAppShortcutParameters()
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("JARVIS Atajos")
                    .font(.largeTitle.weight(.bold))
                Text("Esta app solo sirve para que Atajos/AssistiveTouch encuentren las acciones de JARVIS. No abre Free Fire.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 10) {
                    Label("Activar parches (AIM/Holo)", systemImage: "bolt.fill")
                    Label("Desactivar parches", systemImage: "bolt.slash.fill")
                    Label("Activar Fluorite", systemImage: "flame.fill")
                    Label("Desactivar Fluorite", systemImage: "xmark.circle")
                    Label("Preparar Fluorite", systemImage: "square.and.arrow.down")
                }
                .font(.body.weight(.medium))

                Text("Abre JARVIS una vez y déjalo en segundo plano. Luego crea los atajos desde la app Atajos y asígnalos a AssistiveTouch.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(24)
            .navigationTitle("JARVIS Atajos")
        }
    }
}
