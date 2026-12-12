import Combine
import Foundation
import SwiftUI
import UIKit

/// Tipos de AIM (los mismos del Estudio: cabeza, cuello, pecho, drag y balas mágicas).
enum AimType: String, CaseIterable, Identifiable {
    case none
    case cabeza
    case cuello
    case pecho
    case drag
    case balasMagicas = "balas_magicas"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "None"
        case .cabeza: return "Cabeza"
        case .cuello: return "Cuello"
        case .pecho: return "Pecho"
        case .drag: return "Drag"
        case .balasMagicas: return "Balas mágicas"
        }
    }

    var subtitle: String {
        switch self {
        case .none: return "sin AIM"
        case .cabeza: return "sobre la cabeza"
        case .cuello: return "al cuello"
        case .pecho: return "al pecho"
        case .drag: return "arrastre del punto de mira"
        case .balasMagicas: return "fuera del cuerpo"
        }
    }

    var detail: String {
        switch self {
        case .none: return "Sin Aim seleccionado no se aplicará ningún parche de puntería."
        case .cabeza: return "El punto de mira se coloca por encima de la cabeza real del avatar."
        case .cuello: return "El punto de mira cae en el cuello, a la altura de la cabeza real."
        case .pecho: return "El punto de mira apunta al pecho, entre la columna y el cuello."
        case .drag: return "El punto de mira se arrastra de lado a lado, como el aim drag del juego."
        case .balasMagicas: return "El hueso falso sale del cuerpo: las balas buscan al objetivo."
        }
    }

    /// Posición del check dentro de la tarjeta (0...1).
    var checkAnchor: CGPoint {
        switch self {
        case .none: return CGPoint(x: 0.5, y: 0.92)
        case .cabeza: return CGPoint(x: 0.13, y: 0.155)
        case .cuello: return CGPoint(x: 0.82, y: 0.205)
        case .pecho: return CGPoint(x: 0.11, y: 0.465)
        case .drag: return CGPoint(x: 0.82, y: 0.385)
        case .balasMagicas: return CGPoint(x: 0.68, y: 0.645)
        }
    }

    /// Punto del avatar al que apunta la línea del check (0...1).
    var targetAnchor: CGPoint {
        switch self {
        case .none: return CGPoint(x: 0.5, y: 0.92)
        case .cabeza: return CGPoint(x: 0.50, y: 0.165)
        case .cuello: return CGPoint(x: 0.50, y: 0.235)
        case .pecho: return CGPoint(x: 0.50, y: 0.345)
        case .drag: return CGPoint(x: 0.50, y: 0.165)
        case .balasMagicas: return CGPoint(x: 0.66, y: 0.345)
        }
    }
}

/// Publica la posicion proyectada (puntos dentro de la tarjeta) de cada zona
/// para que las lineas de los checks sigan al personaje mientras se mueve.
final class AimZoneTracker: ObservableObject {
    @Published var positions: [AimType: CGPoint] = [:]
}

/// Acentos enterprise de la pestaña AIM: esmeralda + teal sobre el rojo de marca.
enum AimEnterprise {
    static let green = Color(red: 0.22, green: 0.88, blue: 0.65)
    static let greenHi = Color(red: 0.52, green: 1.0, blue: 0.82)
    static let teal = Color(red: 0.18, green: 0.70, blue: 0.80)
    static let greenSoft = green.opacity(0.12)

    static var borderGradient: LinearGradient {
        LinearGradient(
            colors: [green.opacity(0.62), teal.opacity(0.28), Tokens.stroke],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

/// Versión real del dispositivo (no mock).
enum RealDevice {
    static var modelLabel: String {
        UIDevice.current.model
    }

    static var systemVersion: String {
        UIDevice.current.systemVersion
    }

    static var systemLine: String {
        "iOS \(systemVersion)"
    }
}

/// Pestaña Aim: tarjeta grande con el personaje 3D real (de frente, levitando
/// y con partículas) y los checks AIM colocados alrededor, dentro de la tarjeta.
/// Esquinas: versión real del dispositivo (izquierda) y LIVE en verde (derecha).
struct AimView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var state: AppState
    @StateObject private var tracker = AimZoneTracker()
    /// Outfit de Free Fire: descarga/caché del GLB y estado para el chip.
    @StateObject private var outfit = OutfitViewModel()
    @State private var aim: AimType = AimView.launchAim
    @State private var showAssistiveGuide = false
    @State private var showFFLink = false
    @State private var showClothes = false
    @State private var showFluoriteAlert = false

    /// Estado inicial por argumento (capturas automaticas): -aim cabeza|cuello|pecho|drag|balas_magicas
    private static var launchAimArg: AimType? {
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-aim"),
           index + 1 < args.count,
           let value = AimType(rawValue: args[index + 1]) {
            return value
        }
        return nil
    }

    private static var launchAim: AimType {
        launchAimArg ?? .none
    }

    var body: some View {
        GeometryReader { geo in
            // 0.10.18: las zonas Aim vuelven dentro del preview (pills + líneas)
            // y la mini-tarjeta de Holo queda debajo, como selector.
            let previewHeight = max(340, geo.size.height * 0.56)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    header
                    deviceStatus
                    previewCard
                        .frame(height: previewHeight)
                    HoloMiniCard()
                    ActivationBar()
                        caption
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear {
            if let launch = AimView.launchAimArg {
                aim = launch
                state.selectedAim = launch
            } else {
                aim = state.selectedAim
            }
        }
        .onChange(of: aim) { value in
            // Al recrear la vista, onAppear sincroniza im con el estado; eso
            // NO debe lanzar una preparación (solo un cambio real del usuario).
            guard state.selectedAim != value else { return }
            state.selectedAim = value
            state.scheduleActivationPrepare()
        }
        .task(id: outfitTaskKey) {
            await outfit.load(
                uid: state.ffIdentity?.uid,
                region: state.ffIdentity?.region,
                session: state.remoteSession
            )
        }
        .onDisappear {
            outfit.cancel()
        }
        .sheet(isPresented: $showAssistiveGuide) {
            AssistiveTouchGuideSheet()
                .environmentObject(state)
        }
        .sheet(isPresented: $showFFLink) {
            FFLinkSheet()
                .environmentObject(state)
        }
        .sheet(isPresented: $showClothes) {
            EquippedClothesSheet(
                clothes: outfit.outfit?.clothes ?? [],
                renderableCount: outfit.renderedCount,
                language: state.language
            )
        }
        .alert("Fluorite · Code Patch", isPresented: $showFluoriteAlert) {
            Button("Cancelar", role: .cancel) {}
            Button("Preparar", role: .destructive) {
                state.prepareFluorite()
            }
        } message: {
            Text("Parche de código de terceros. Requiere licencia Fluorite y cuenta de prueba. Riesgo de ban. Solo para el dueño; no se publica a clientes.")
        }
    }

    /// Clave de recarga del outfit: identidad FF + sesión. Si cambia (vincular,
    /// desvincular, otra cuenta) `.task(id:)` cancela y vuelve a empezar.
    private var outfitTaskKey: String {
        let uid = state.ffIdentity?.uid ?? "-"
        let region = state.ffIdentity?.region ?? "-"
        let session = state.remoteSession?.sessionId ?? "-"
        return "\(uid)|\(region)|\(session)"
    }

    // MARK: - Cabecera

    private var header: some View {
        ScreenHeader(
            eyebrow: "AIM · PRECISION",
            title: "Aim",
            subtitle: "Ajusta la zona de apuntado y comprueba el estado del motor.",
            tint: Tokens.accentHi
        ) {
            livePill
        }
    }

    private var deviceStatus: some View {
        HStack(spacing: 6) {
            Image(systemName: "iphone")
                .font(.system(size: 9, weight: .semibold))
            Text(RealDevice.modelLabel)
                .font(.system(size: 9.5, weight: .semibold))
            Text("·")
            Text(RealDevice.systemLine)
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
            Spacer(minLength: 0)
        }
        .foregroundStyle(Tokens.textTertiary)
    }

    private var livePill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(AimEnterprise.green)
                .frame(width: 7, height: 7)
                .shadow(color: AimEnterprise.green.opacity(0.9), radius: 5)
            Text("LIVE")
                .font(.system(size: 10, weight: .heavy))
                .kerning(1.6)
                .foregroundStyle(AimEnterprise.green)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(AimEnterprise.green.opacity(0.10), in: Capsule())
        .overlay(Capsule().strokeBorder(AimEnterprise.green.opacity(0.35), lineWidth: 1))
        .accessibilityLabel("Estado LIVE")
    }

    // MARK: - Tarjeta con el personaje

    private var previewCard: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                AimStudioBackdrop()

                AimPreview3DView(
                    aim: aim,
                    tracker: tracker,
                    characterURL: outfit.modelURL,
                    characterRevision: outfit.revision,
                    animates: !reduceMotion,
                    onLoadFailure: { error in
                        // 0.8.2: diagnóstico del GLB en el servidor + aviso al usuario.
                        let name = outfit.modelURL?.lastPathComponent ?? "sin-url"
                        let total = outfit.outfit?.clothes.count ?? 0
                        let detail = "\(error.localizedDescription) | file=\(name) | 3d=\(outfit.renderedCount)/\(total)"
                        SecurityEventReporter.report("ff_glb_load_failed", detail: detail, severity: "info")
                        state.showToast("No se pudo cargar el outfit 3D (personaje de la app).", style: .error)
                    }
                )
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

                // 0.8.1: sin overlay de preview 2D (arte promocional genérico del API):
                // el preview es siempre el personaje/GLB 3D. Si no hay GLB, el chip de
                // estado lo indica y se mantiene el personaje de la app.

                badges
                    .padding(12)

                zoneOverlay(in: geometry.size)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Tokens.stroke, lineWidth: 1)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Tokens.heroBorderGradient, lineWidth: 1.4)
                    .opacity(0.75)
            }
            .overlay(alignment: .bottomLeading) {
                outfitChip
                    .padding(12)
            }
            .shadow(color: Color.black.opacity(0.45), radius: 30, x: 0, y: 18)
            .shadow(color: Tokens.accent.opacity(0.10), radius: 24, x: 0, y: 10)
        }
    }

    // MARK: - Chip del outfit

    @ViewBuilder
    private var outfitChip: some View {
        switch outfit.state {
        case .idle:
            if state.ffNeedsLink {
                Button {
                    showFFLink = true
                } label: {
                    outfitChipLabel(
                        L10n.t("VINCULAR UID", state.language),
                        icon: "person.badge.plus",
                        tint: AimEnterprise.greenHi
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("Vincular UID de Free Fire", state.language))
            }
        case .notLinked:
            Button {
                showFFLink = true
            } label: {
                outfitChipLabel(
                    L10n.t("VINCULAR UID", state.language),
                    icon: "person.badge.plus",
                    tint: AimEnterprise.greenHi
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.t("Vincular UID de Free Fire", state.language))
        case .loading:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .tint(AimEnterprise.greenHi)
                outfitChipLabel(
                    L10n.t("OUTFIT…", state.language),
                    icon: "cube.transparent",
                    tint: AimEnterprise.greenHi
                )
            }
        case .ready:
            // `demo` es un éxito del servidor (modo DEMO explícito), no un
            // error. El chip es interactivo para revincular la cuenta cuando
            // el Estudio ya tiene API real (salir de DEMO sin cerrar sesión).
            Button {
                showFFLink = true
            } label: {
                outfitChipLabel(
                    L10n.t(outfit.chipTitle, state.language),
                    icon: outfit.isDemo ? "testtube.2" : "checkmark.seal.fill",
                    tint: outfit.isDemo ? AimEnterprise.teal : AimEnterprise.green
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.t("Vincular o actualizar la cuenta de Free Fire", state.language))
        case .fallback:
            Button {
                outfit.retry()
            } label: {
                outfitChipLabel(
                    L10n.t(outfit.chipTitle, state.language),
                    icon: "arrow.clockwise",
                    tint: Tokens.warning
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.t("Reintentar la descarga del outfit", state.language))
        }
    }

    private func outfitChipLabel(_ title: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 8.5, weight: .bold))
            Text(title)
                .font(.system(size: 8.5, weight: .heavy))
                .kerning(0.8)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Tokens.bgElevated.opacity(0.72), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.32), lineWidth: 1))
    }

    private var badges: some View {
        HStack(spacing: 6) {
            badge("3D LIVE", icon: "cube", tint: Tokens.accentHi)
            Spacer(minLength: 8)
            badge(
                aim == .none
                    ? L10n.t("SIN AIM", state.language)
                    : L10n.t(aim.title, state.language).uppercased(),
                icon: aim == .none ? "nosign" : "scope",
                tint: aim == .none ? Tokens.textTertiary : Tokens.success
            )
        }
    }

    private func badge(_ text: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 8.5, weight: .bold))
            Text(text)
                .font(.system(size: 8.5, weight: .heavy))
                .kerning(1.0)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 4.5)
        .background(tint.opacity(0.10), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.30), lineWidth: 1))
    }

    // MARK: - Checks dentro del preview

    private func zoneOverlay(in size: CGSize) -> some View {
        ZStack {
            ForEach(AimType.allCases.filter { $0 != .none }) { option in
                connectorLine(for: option, in: size)
            }
            ForEach(AimType.allCases) { option in
                zonePill(option)
                    .position(
                        x: size.width * option.checkAnchor.x,
                        y: size.height * option.checkAnchor.y
                    )
            }
            assistiveShortcutButton
                .position(x: size.width * 0.78, y: size.height * 0.92)
            fluoriteButton
                .position(x: size.width * 0.50, y: size.height * 0.085)
        }
    }

    // MARK: - Fluorite (solo dueño)

    @ViewBuilder
    private var fluoriteButton: some View {
        if state.canUseOwnerFeatures {
            Button(action: handleFluoriteTap) {
                HStack(spacing: 5) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text(fluoriteLabel)
                        .font(.system(size: 8, weight: .heavy))
                        .kerning(0.8)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(fluoriteTint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Tokens.bgElevated.opacity(0.92), in: Capsule())
                .overlay(Capsule().strokeBorder(fluoriteTint.opacity(0.55), lineWidth: 1))
                .shadow(color: fluoriteTint.opacity(0.25), radius: 8, x: 0, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fluorite code patch")
        }
    }

    private var fluoriteLabel: String {
        if state.fluoriteStatus.contains("ACTIVO") { return "FLUORITE ACTIVO" }
        if state.fluoriteStatus.lowercased().contains("error") { return "FLUORITE ERROR" }
        if state.hasPreparedFluorite { return "ACTIVAR FLUORITE" }
        return "FLUORITE"
    }

    private var fluoriteTint: Color {
        if state.fluoriteStatus.contains("ACTIVO") { return Tokens.success }
        if state.fluoriteStatus.lowercased().contains("error") { return Tokens.danger }
        return Color(red: 0.78, green: 0.58, blue: 1.0)
    }

    private func handleFluoriteTap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if state.fluoriteStatus.contains("ACTIVO") {
            state.deactivateFluorite()
        } else if state.hasPreparedFluorite {
            state.activateFluorite()
        } else {
            showFluoriteAlert = true
        }
    }

    private var assistiveShortcutButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showAssistiveGuide = true
        } label: {
            VStack(spacing: 2) {
                ShortcutsGlyph(size: 24)
                Text("ATAJOS")
                    .font(.system(size: 5.8, weight: .heavy))
                    .kerning(0.5)
                    .foregroundStyle(Tokens.textSecondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Tokens.surface.opacity(0.94))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(AimEnterprise.green.opacity(0.55), lineWidth: 1)
            )
            .shadow(color: AimEnterprise.green.opacity(0.22), radius: 8, x: 0, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Crear accesos de AssistiveTouch")
    }

    /// Color de la guía según la zona (mismo lenguaje visual del Estudio).
    private func guideColor(for option: AimType) -> Color {
        switch option {
        case .none: return Tokens.textTertiary
        case .cabeza: return AimEnterprise.green
        case .cuello: return AimEnterprise.teal
        case .pecho: return Color(red: 0.95, green: 0.72, blue: 0.30)
        case .drag: return AimEnterprise.greenHi
        case .balasMagicas: return Color(red: 0.62, green: 0.82, blue: 1.0)
        }
    }

    private func connectorLine(for option: AimType, in size: CGSize) -> some View {
        guard option != .none else { return AnyView(EmptyView().frame(width: 0, height: 0)) }
        let start = CGPoint(
            x: size.width * option.checkAnchor.x,
            y: size.height * option.checkAnchor.y
        )
        let fallbackTarget = CGPoint(
            x: size.width * option.targetAnchor.x,
            y: size.height * option.targetAnchor.y
        )
        // La punta sigue la posicion real proyectada de la zona (el preview
        // levita y la mira se mueve con el drag).
        let projected = tracker.positions[option]
        let end = projected.map { CGPoint(x: $0.x, y: $0.y) } ?? fallbackTarget
        let selected = option == aim
        let tint = guideColor(for: option)

        // Curva suave con un arco ligero hacia un lado (aspecto de instrumento).
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = max(1.0, sqrt(dx * dx + dy * dy))
        let nx = -dy / length
        let ny = dx / length
        let bow = min(34.0, length * 0.18) * (selected ? 1.0 : 0.7)
        let c1 = CGPoint(x: start.x + dx * 0.32 + nx * bow,
                         y: start.y + dy * 0.32 + ny * bow)
        let c2 = CGPoint(x: start.x + dx * 0.68 + nx * bow * 0.7,
                         y: start.y + dy * 0.68 + ny * bow * 0.7)

        let guide = Path { path in
            path.move(to: start)
            path.addCurve(to: end, control1: c1, control2: c2)
        }
        let opacity = selected ? 1.0 : 0.42
        return AnyView(
            ZStack {
                // halo suave
                guide
                    .stroke(tint.opacity(0.12 * opacity), style: StrokeStyle(lineWidth: selected ? 6 : 4, lineCap: .round))
                // línea principal con degradado
                guide
                    .stroke(
                        LinearGradient(
                            colors: [tint.opacity(0.85 * opacity), tint.opacity(0.22 * opacity)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(
                            lineWidth: selected ? 1.6 : 1.0,
                            lineCap: .round,
                            dash: selected ? [] : [4, 4]
                        )
                    )
                // marca de inicio
                Circle()
                    .fill(tint.opacity(0.55 * opacity))
                    .frame(width: 5, height: 5)
                    .position(start)
                // punta: anillo + punto (estilo visor)
                ZStack {
                    Circle()
                        .strokeBorder(tint.opacity(0.85 * opacity), lineWidth: selected ? 1.4 : 1.0)
                        .frame(width: selected ? 15 : 11, height: selected ? 15 : 11)
                    Circle()
                        .fill(tint.opacity(0.95 * opacity))
                        .frame(width: 4, height: 4)
                }
                .position(end)
                // halo del punto final
                Circle()
                    .fill(tint.opacity(0.16 * opacity))
                    .frame(width: selected ? 26 : 18, height: selected ? 26 : 18)
                    .position(end)
            }
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
        )
    }

    private func zonePill(_ option: AimType) -> some View {
        let selected = option == aim
        return Button {
            if reduceMotion {
                aim = option
            } else {
                withAnimation(.easeOut(duration: 0.16)) { aim = option }
            }
            _ = option
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(selected ? AimEnterprise.green : Color.clear)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(selected ? AimEnterprise.green : Tokens.textTertiary.opacity(0.6), lineWidth: 1.3)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7.5, weight: .black))
                            .foregroundStyle(AimEnterprise.greenHi)
                    }
                }
                .frame(width: 14, height: 14)
                Text(L10n.t(option.title, state.language))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(selected ? Tokens.textPrimary : Tokens.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                (selected ? AimEnterprise.greenSoft : Tokens.bg.opacity(0.55)),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    selected ? AimEnterprise.green.opacity(0.55) : Tokens.stroke,
                    lineWidth: 1
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(minHeight: 32)
        .disabled(optionLocked)
        .opacity(optionLocked ? 0.55 : 1)
        .accessibilityLabel("AIM \(option.title)")
        .accessibilityAddTraits(selected ? .isSelected : AccessibilityTraits())
    }

    // MARK: - Pie

    @ViewBuilder
    private var aimSyncIndicator: some View {
        if state.remoteSession != nil, !state.isDemoSession {
            switch state.aimSync {
            case .syncing:
                ProgressView()
                    .controlSize(.small)
                    .tint(Tokens.accentHi)
            case .applied:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Tokens.success)
                    .accessibilityLabel(L10n.t("Aplicado en el servidor", state.language))
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Tokens.warning)
            case .idle:
                EmptyView()
            }
        }
    }

    /// Con restauración forzada pendiente no se permite cambiar de Aim. Con
    /// sesión ACTIVA solo se desbloquea si aún no hay Aim (adición pura al
    /// 40% sobre un Holo activado en frío). En PREPARADO sí: el motor
    /// invalida el paquete y re-prepara solo.
    private var optionLocked: Bool {
        if state.forceDeactivateAvailable { return true }
        if state.activationState.isActive { return !state.canAddAimWhileActive }
        return false
    }

    private var lockReason: String {
        state.forceDeactivateAvailable
            ? "Primero fuerza la desactivación en Aim."
            : "Parches activos: desactiva en Aim para cambiar la selección."
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 6) {
            if optionLocked {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Tokens.warning)
                        .padding(.top, 1)
                    Text(L10n.t(lockReason, state.language))
                        .font(Typography.caption)
                        .foregroundStyle(Tokens.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "info.circle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Tokens.textTertiary)
                    .padding(.top, 1)
                Text(L10n.t(aim.detail, state.language))
                    .font(Typography.caption)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                aimSyncIndicator
            }
            if outfit.isDemo {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "testtube.2")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AimEnterprise.teal)
                        .padding(.top, 1)
                    Text(L10n.t("Vista previa de demostración. Cuando la cuenta de Free Fire esté configurada en el Estudio, toca el chip DEMO · OUTFIT para vincular tu cuenta real.", state.language))
                        .font(Typography.caption)
                        .foregroundStyle(Tokens.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if let model = outfit.outfit, !model.clothes.isEmpty {
                Button {
                    showClothes = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tshirt")
                            .font(.system(size: 10, weight: .bold))
                        Text(L10n.t("ROPA EQUIPADA", state.language))
                            .font(.system(size: 9.5, weight: .heavy))
                            .kerning(0.8)
                        Text("·")
                            .foregroundStyle(Tokens.textTertiary)
                        Text("\(model.clothes.count) · \(model.renderableCount) 3D")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Tokens.textSecondary)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Tokens.textTertiary)
                    }
                    .foregroundStyle(Tokens.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Tokens.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("Ver la ropa equipada", state.language))

                if model.partial {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Tokens.warning)
                            .padding(.top, 1)
                        Text("\(model.clothes.count - model.renderableCount) · " + L10n.t("prendas sin malla 3D todavía. El catálogo sigue ampliándose.", state.language))
                            .font(Typography.caption)
                            .foregroundStyle(Tokens.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

/// Fondo del estudio del preview 3D: neutro, con foco cenital y viñeta, para
/// que el personaje (outfit real) sea lo único saturado del cuadro.
private struct AimStudioBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.055, green: 0.050, blue: 0.070),
                    Color(red: 0.020, green: 0.017, blue: 0.028)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [Color.white.opacity(0.075), Color.clear],
                center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 4,
                endRadius: 230
            )
            RadialGradient(
                colors: [Color.clear, Color.black.opacity(0.46)],
                center: .center,
                startRadius: 120,
                endRadius: 430
            )
            LinearGradient(
                colors: [Color.clear, Tokens.accent.opacity(0.05)],
                startPoint: .center,
                endPoint: .bottom
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}
