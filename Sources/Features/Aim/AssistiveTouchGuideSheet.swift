import SwiftUI
import UIKit

/// Icono estilo app Atajos: dos tarjetas blancas sobre un degradado azul.
struct ShortcutsGlyph: View {
    var size: CGFloat = 26

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.25, green: 0.48, blue: 1.0),
                            Color(red: 0.12, green: 0.28, blue: 0.85)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: size * 0.10, style: .continuous)
                .fill(Color.white.opacity(0.95))
                .frame(width: size * 0.42, height: size * 0.17)
                .offset(x: -size * 0.10, y: -size * 0.10)
                .rotationEffect(.degrees(-8))
            RoundedRectangle(cornerRadius: size * 0.10, style: .continuous)
                .fill(Color.white.opacity(0.78))
                .frame(width: size * 0.42, height: size * 0.17)
                .offset(x: size * 0.10, y: size * 0.10)
                .rotationEffect(.degrees(8))
        }
        .frame(width: size, height: size)
        .shadow(color: Color(red: 0.18, green: 0.38, blue: 0.95).opacity(0.45), radius: size * 0.22, x: 0, y: size * 0.10)
        .accessibilityHidden(true)
    }
}

/// Asistente ordenado para los 3 accesos de AssistiveTouch. iOS no permite
/// crear los atajos automáticamente desde otra app, así que el asistente deja
/// cada paso claro, guarda el progreso y abre Atajos/Ajustes con un toque.
struct AssistiveTouchGuideSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var state: AppState

    @AppStorage("jarvis.setup.freefire") private var didFreeFire = false
    @AppStorage("jarvis.setup.activate") private var didActivate = false
    @AppStorage("jarvis.setup.deactivate") private var didDeactivate = false
    @AppStorage("jarvis.setup.assistive") private var didAssistive = false

    private let accent = Color(red: 0.93, green: 0.12, blue: 0.22)

    private var completed: Int {
        [didFreeFire, didActivate, didDeactivate, didAssistive].filter { $0 }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    progress
                    note
                    shortcutSection
                    fluoriteSection
                    assistiveSection
                    voiceNote
                    actionButtons
                }
                .padding(20)
                .padding(.bottom, 28)
            }
            .background(AppBackground().ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Tokens.textSecondary)
                            .frame(width: 30, height: 30)
                            .background(Tokens.surface, in: Circle())
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(Tokens.accent)
    }

    private var header: some View {
        HStack(spacing: 14) {
            ShortcutsGlyph(size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text("CONFIGURACIÓN")
                    .font(.system(size: 8, weight: .heavy))
                    .kerning(2.0)
                    .foregroundStyle(Tokens.accentHi)
                Text("AssistiveTouch")
                    .font(.system(size: 22, weight: .black))
                    .foregroundStyle(Tokens.textPrimary)
                Text("3 accesos rápidos · sin Siri")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Tokens.textSecondary)
            }
        }
    }

    private var note: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Tokens.accentHi)
                .padding(.top, 1)
            Text("iOS no permite crear atajos automáticamente desde otra app. Marca cada paso al completarlo; el progreso se guarda.")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(Tokens.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(completed == 4 ? "LISTO PARA USAR" : "PASO \(min(completed + 1, 4)) DE 4")
                    .font(.system(size: 8, weight: .heavy))
                    .kerning(1.6)
                    .foregroundStyle(completed == 4 ? Tokens.success : Tokens.textTertiary)
                Spacer()
                Text("\(completed)/4")
                    .font(.system(size: 11, weight: .black, design: .monospaced))
                    .foregroundStyle(Tokens.textPrimary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: completed == 4
                                    ? [Tokens.success, Tokens.success.opacity(0.7)]
                                    : [accent, Color(red: 1.0, green: 0.36, blue: 0.42)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(8, geo.size.width * Double(completed) / 4.0))
                }
            }
            .frame(height: 4)
        }
        .padding(12)
        .background(Tokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Tokens.stroke, lineWidth: 1)
        )
    }

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("CREAR LOS 3 ATAJOS")
            shortcutCard(
                number: "01",
                icon: "gamecontroller.fill",
                title: "Abrir Free Fire",
                detail: "Cierra Free Fire antes. Debe verse «Activando parches…»; si solo abre el juego, recrea el atajo con JARVIS.",
                tint: Color(red: 0.40, green: 0.78, blue: 0.48),
                done: $didFreeFire
            )
            shortcutCard(
                number: "02",
                icon: "bolt.fill",
                title: "Activar parches",
                detail: "Al 40%: pulsa AIM · 40% en JARVIS (o este atajo). Añade el Aim sobre el Holo activo.",
                tint: Tokens.accentHi,
                done: $didActivate
            )
            shortcutCard(
                number: "03",
                icon: "bolt.slash.fill",
                title: "Desactivar parches",
                detail: "Restaura los originales de Aim y Holo; si el juego cambió los archivos, el atajo lo fuerza.",
                tint: Tokens.warning,
                done: $didDeactivate
            )
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Tokens.textTertiary)
                    .padding(.top, 1)
                Text("Si no aparece “Activar”, crea el atajo con **JARVIS → Controlar parches JARVIS** y elige la acción **Activar**.")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Tokens.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 3)
        }
    }

    private var fluoriteSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("FLUORITE · SOLO OWNER")
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(red: 0.78, green: 0.58, blue: 1.0))
                    .padding(.top, 1)
                Text("Para controlar Fluorite desde AssistiveTouch, crea dos atajos nuevos en **Atajos → JARVIS → Activar Fluorite** y **Desactivar Fluorite**, y asígnalos a AssistiveTouch. Si las acciones no aparecen, usa **Abrir URL**: jarvis://fluorite/activate o jarvis://fluorite/deactivate. Actívalo al 40 % o con Free Fire cerrado; desactívalo en el lobby.")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(Tokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color(red: 0.78, green: 0.58, blue: 1.0).opacity(0.28), lineWidth: 1)
            )
        }
    }

    private func shortcutCard(
        number: String,
        icon: String,
        title: String,
        detail: String,
        tint: Color,
        done: Binding<Bool>
    ) -> some View {
        HStack(spacing: 11) {
            Text(number)
                .font(.system(size: 8.5, weight: .black, design: .monospaced))
                .foregroundStyle(tint)
                .frame(width: 23)
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 31, height: 31)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(Tokens.textPrimary)
                Text(detail)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Tokens.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Button {
                done.wrappedValue.toggle()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } label: {
                Image(systemName: done.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(done.wrappedValue ? Tokens.success : Tokens.textTertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(done.wrappedValue ? "Marcar pendiente" : "Marcar hecho")
        }
        .padding(11)
        .background(Tokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(done.wrappedValue ? Tokens.success.opacity(0.35) : Tokens.stroke, lineWidth: 1)
        )
        .opacity(done.wrappedValue ? 0.86 : 1)
    }

    private var assistiveSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("AÑADIR A ASSISTIVETOUCH")
            VStack(alignment: .leading, spacing: 9) {
                stepLine("1", "Ajustes → Accesibilidad → Toque → AssistiveTouch.")
                stepLine("2", "Menú personalizado → añade los 3 atajos.")
                stepLine("3", "Comprueba que aparezcan los 3 iconos.")
                HStack {
                    Spacer()
                    Button {
                        didAssistive.toggle()
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: didAssistive ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14, weight: .semibold))
                            Text(didAssistive ? "Configurado" : "Marcar como configurado")
                                .font(.system(size: 10.5, weight: .bold))
                        }
                        .foregroundStyle(didAssistive ? Tokens.success : Tokens.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(Tokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Tokens.stroke, lineWidth: 1)
            )
        }
    }

    private var voiceNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Tokens.success)
            Text("JARVIS confirmará por voz al activar o desactivar, sin depender de Siri.")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(Tokens.success.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var actionButtons: some View {
        VStack(spacing: 9) {
            Button {
                open("shortcuts://")
            } label: {
                HStack(spacing: 8) {
                    ShortcutsGlyph(size: 20)
                    Text("Abrir Atajos")
                        .font(.system(size: 13, weight: .bold))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.24, green: 0.45, blue: 1.0), Color(red: 0.10, green: 0.25, blue: 0.78)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                )
            }
            .buttonStyle(.plain)

            Button {
                open(UIApplication.openSettingsURLString)
            } label: {
                HStack {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Abrir Ajustes")
                        .font(.system(size: 12, weight: .bold))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(Tokens.textPrimary)
                .padding(.horizontal, 14)
                .frame(height: 42)
                .background(Tokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Tokens.stroke, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            HStack(spacing: 18) {
                Button {
                    UIPasteboard.general.string = guideText
                    state.showToast("Guía copiada", style: .success)
                } label: {
                    Label("Copiar guía", systemImage: "doc.on.doc")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Tokens.textSecondary)
                }
                .buttonStyle(.plain)

                Button {
                    didFreeFire = false
                    didActivate = false
                    didDeactivate = false
                    didAssistive = false
                    state.showToast("Checklist reiniciado", style: .info)
                } label: {
                    Label("Reiniciar", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Tokens.textTertiary)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
    }

    private var guideText: String {
        """
        JARVIS · AssistiveTouch
        1) Abrir Free Fire: cierra el juego por completo (desliza arriba). Atajos → JARVIS → Abrir Free Fire.
        Debe verse «Activando parches y abriendo Free Fire». Si solo se abre el juego, el atajo es «Abrir app»: bórralo y créalo con la acción de JARVIS.
        Si no aparece Activar: JARVIS → Controlar parches JARVIS → Acción: Activar.
        Ritual por fases: primero solo Holo con FF cerrado (pinta al entrar); al 40% añade el Aim.
        2) Activar (al 40% de la carga): vuelve a JARVIS y pulsa AIM · 40% (o Atajos → JARVIS → Activar parches). Añade el Aim sobre el Holo activo.
        3) Desactivar: en el lobby, Atajos → JARVIS → Desactivar parches. Restaura los originales de Aim y Holo; si el juego tocó los archivos, el atajo fuerza la restauración.
        4) Ajustes → Accesibilidad → Toque → AssistiveTouch → Menú personalizado → añadir los 3.
        iOS no permite crear los atajos automáticamente desde otra app.
        """
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 7.5, weight: .heavy))
            .kerning(1.8)
            .foregroundStyle(Tokens.textTertiary)
            .padding(.top, 2)
    }

    private func stepLine(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(number)
                .font(.system(size: 8, weight: .black, design: .monospaced))
                .foregroundStyle(Color.white)
                .frame(width: 17, height: 17)
                .background(accent, in: Circle())
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func open(_ string: String) {
        guard let url = URL(string: string) else { return }
        UIApplication.shared.open(url)
    }
}
