import SwiftUI
import UIKit

/// Consola de activación: estado del motor, componentes preparados, progreso de
/// las operaciones y acciones del ritual. 0.10.20: rediseño profesional del
/// sistema de activado y del feedback al preparar la selección.
///
/// No cambia la semántica del motor: los botones llaman a las mismas acciones
/// (`activateAimAt40`, `deactivatePatches`, `discardPreparation`, …).
struct ActivationBar: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A-3: confirmación destructiva para la desactivación forzada.
    @State private var confirmForceDeactivate = false
    /// Momento en el que empezó la operación en curso (para el tiempo real).
    @State private var busyStartedAt: Date?

    private func t(_ key: String) -> String {
        L10n.t(key, state.language)
    }

    // MARK: - Estado

    private var isBusy: Bool {
        state.activationState.isBusy
    }

    private var busyTitle: String {
        switch state.activationState {
        case .preparing: return t("PREPARANDO EL PAQUETE")
        case .activating: return t("ACTIVANDO EN EL JUEGO")
        case .deactivating: return t("RESTAURANDO ORIGINALES")
        default: return t(state.activationState.titleKey)
        }
    }

    private var stateColor: Color {
        switch state.activationState {
        case .active: return Tokens.success
        case .ready: return Tokens.warning
        case .failed, .unsupported: return Tokens.danger
        case .preparing, .activating, .deactivating: return Tokens.warning
        case .inactive: return Tokens.textTertiary
        }
    }

    private var stateIcon: String {
        switch state.activationState {
        case .active: return "checkmark.seal.fill"
        case .ready: return "tray.and.arrow.down.fill"
        case .failed, .unsupported: return "exclamationmark.triangle.fill"
        case .preparing, .activating, .deactivating: return "gearshape.2.fill"
        case .inactive: return "circle.dashed"
        }
    }

    /// Paso actual del ritual (1…4) para la guía inferior.
    private var currentStep: Int {
        switch state.activationState {
        case .active, .deactivating:
            return 4
        case .ready, .activating:
            return 3
        case .preparing:
            return 2
        case .failed, .unsupported:
            return 2
        case .inactive:
            return state.hasActivationSelection ? 2 : 1
        }
    }

    private var stepTitles: [String] {
        [t("Elegir"), t("Preparar"), t("Activar"), t("Desactivar")]
    }

    private func stepIcon(_ index: Int) -> String {
        switch index {
        case 1: return "hand.tap.fill"
        case 2: return "shippingbox.fill"
        case 3: return "bolt.fill"
        default: return "arrow.uturn.backward"
        }
    }

    // MARK: - Cuerpo

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            components
            if state.fluoritePrepared || state.fluoriteActive || state.fluoriteStatus.lowercased().contains("error") {
                fluoriteRow
            }
            progressSection
            actions
            if !isBusy {
                lastActionRow
                stepsRow
            }
            extras
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Tokens.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Tokens.stroke, lineWidth: 1)
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: state.activationState)
        .onChange(of: state.activationState) { _, newValue in
            updateBusyClock(newValue)
            playStateHaptic(newValue)
        }
        .onAppear {
            updateBusyClock(state.activationState)
        }
        .confirmationDialog(
            "¿Forzar la desactivación?",
            isPresented: $confirmForceDeactivate,
            titleVisibility: .visible
        ) {
            Button("Forzar desactivación", role: .destructive) {
                state.forceDeactivatePatches()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Devuelve los archivos originales aunque el juego los haya modificado o el parche quedara a medias. Esos cambios del juego se perderán; el estado actual queda guardado en la carpeta de recuperación del motor.")
        }
    }

    // MARK: - Cabecera

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: stateIcon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(stateColor)
                .frame(width: 26, height: 26)
                .background(stateColor.opacity(0.12), in: Circle())
                .overlay(Circle().strokeBorder(stateColor.opacity(0.28), lineWidth: 1))

            VStack(alignment: .leading, spacing: 1) {
                Text(isBusy ? busyTitle : t(state.activationState.titleKey))
                    .font(.system(size: 11, weight: .heavy))
                    .kerning(1.0)
                    .foregroundStyle(stateColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(state.hasActivationSelection
                     ? t(state.activationState.detailKey)
                     : t("Selecciona una zona de Aim o un Holo para preparar el paquete."))
                    .font(Typography.caption)
                    .foregroundStyle(Tokens.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            if let started = busyStartedAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(elapsedText(from: started, now: context.date))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Tokens.textTertiary)
                        .monospacedDigit()
                }
            }

            Button {
                state.present(.logs)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 10, weight: .semibold))
                    Text(t("REGISTRO"))
                        .font(.system(size: 8.5, weight: .heavy))
                        .kerning(0.6)
                }
                .foregroundStyle(Tokens.textSecondary)
                .padding(.horizontal, 8)
                .frame(minHeight: 30)
                .background(Tokens.surfaceStrong, in: Capsule())
                .overlay(Capsule().strokeBorder(Tokens.stroke, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t("Abrir registro de activación"))
        }
    }

    // MARK: - Componentes (Aim / Holo)

    private var components: some View {
        HStack(spacing: 8) {
            componentChip(
                icon: "scope",
                title: t("AIM"),
                value: state.selectedAim == .none
                    ? t("SIN AIM")
                    : state.selectedAim.title.uppercased(),
                phase: componentPhase(includesAim: true, selected: state.selectedAim != .none),
                tint: Tokens.accentHi
            )
            componentChip(
                icon: "sparkles",
                title: t("HOLO"),
                value: state.holoEnabled
                    ? "\(state.selectedHoloArt.title) · \(state.selectedHoloGame.title)"
                    : t("SIN HOLO"),
                phase: componentPhase(includesAim: false, selected: state.holoEnabled),
                tint: Tokens.accentHi
            )
        }
    }

    // MARK: - Fluorite (owner)

    private var fluoriteRow: some View {
        let failed = state.fluoriteStatus.lowercased().contains("error")
        let tint = state.fluoriteActive ? Tokens.success : (failed ? Tokens.danger : Tokens.warning)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Image(systemName: state.fluoriteActive ? "bolt.fill" : (failed ? "exclamationmark.triangle.fill" : "tray.and.arrow.down.fill"))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(tint)
                Text("FLUORITE")
                    .font(.system(size: 9, weight: .heavy))
                    .kerning(0.9)
                    .foregroundStyle(Tokens.textPrimary)
                Spacer(minLength: 4)
                Text(state.fluoriteActive ? "ACTIVO" : (failed ? "ERROR" : "PREPARADO"))
                    .font(.system(size: 7.5, weight: .heavy))
                    .kerning(0.6)
                    .foregroundStyle(tint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(tint.opacity(0.12), in: Capsule())
                    .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 1))
            }

            Text(state.fluoriteStatus)
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            if state.fluoritePrepared {
                Text("Cierra Free Fire del todo y activa. El code patch se carga al iniciar el juego.")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Tokens.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if state.fluoriteActive {
                Text("Fluorite quedó escrito. Abre Free Fire y espera el menú interno.")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Tokens.success)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if state.fluoriteActive {
                SecondaryButton("DESACTIVAR FLUORITE", systemImage: "arrow.uturn.backward") {
                    state.deactivateFluorite()
                }
            } else if state.fluoritePrepared {
                PrimaryButton("ACTIVAR FLUORITE", systemImage: "bolt.fill") {
                    state.activateFluorite()
                }
            } else {
                PrimaryButton("REINTENTAR FLUORITE", systemImage: "arrow.clockwise") {
                    state.prepareFluorite()
                }
            }
        }
        .padding(10)
        .background(Tokens.bgElevated.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(0.28), lineWidth: 1)
        )
    }

    private enum ComponentPhase: Equatable {
        case none
        case chosen
        case preparing
        case ready
        case active
        case failed
    }

    private func componentPhase(includesAim: Bool, selected: Bool) -> ComponentPhase {
        guard selected else { return .none }
        switch state.activationState {
        case .preparing: return .preparing
        case .ready: return .ready
        case .activating: return .preparing
        case .deactivating: return .active
        case .active:
            let included = includesAim ? state.activeIncludesAim : state.activeIncludesHolo
            return included ? .active : .chosen
        case .failed, .unsupported: return .failed
        case .inactive: return .chosen
        }
    }

    private func componentChip(icon: String, title: String, value: String, phase: ComponentPhase, tint: Color) -> some View {
        let phaseColor: Color = {
            switch phase {
            case .none: return Tokens.textTertiary
            case .chosen: return Tokens.textSecondary
            case .preparing: return Tokens.warning
            case .ready: return Tokens.warning
            case .active: return Tokens.success
            case .failed: return Tokens.danger
            }
        }()
        let phaseText: String = {
            switch phase {
            case .none: return t("SIN ELEGIR")
            case .chosen: return t("ELEGIDO")
            case .preparing: return t("PREPARANDO")
            case .ready: return t("LISTO")
            case .active: return t("ACTIVO")
            case .failed: return t("ERROR")
            }
        }()
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(phase == .none ? Tokens.textTertiary : tint)
                Text(title)
                    .font(.system(size: 8.5, weight: .heavy))
                    .kerning(0.8)
                    .foregroundStyle(Tokens.textTertiary)
                Spacer(minLength: 2)
                Circle()
                    .fill(phaseColor)
                    .frame(width: 6, height: 6)
                Text(phaseText)
                    .font(.system(size: 7.5, weight: .heavy))
                    .kerning(0.5)
                    .foregroundStyle(phaseColor)
            }
            Text(value)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(phase == .none ? Tokens.textTertiary : Tokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.bgElevated.opacity(0.55), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    phase == .active ? Tokens.success.opacity(0.35) : Tokens.stroke,
                    lineWidth: 1
                )
        )
    }

    // MARK: - Progreso / tiempo real

    private func elapsedText(from start: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(start))
        return String(format: "%.1f s", seconds)
    }

    private func updateBusyClock(_ value: ActivationState) {
        if value.isBusy {
            if busyStartedAt == nil { busyStartedAt = Date() }
        } else {
            busyStartedAt = nil
        }
    }

    private func playStateHaptic(_ value: ActivationState) {
        switch value {
        case .ready, .active:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .failed, .unsupported:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .preparing, .activating, .deactivating:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .inactive:
            break
        }
    }

    @ViewBuilder
    private var progressSection: some View {
        if isBusy {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(stateColor)
                    Text(progressDetail)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Tokens.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                progressBar
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private var progressDetail: String {
        switch state.activationState {
        case .preparing:
            return t("Generando el paquete en el Estudio y respaldando originales…")
        case .activating:
            return t("Escribiendo y verificando los archivos del juego…")
        case .deactivating:
            return t("Restaurando los originales y verificando hashes…")
        default:
            return t("Procesando…")
        }
    }

    private var progressBar: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Tokens.surfaceStrong)
                if reduceMotion {
                    Capsule()
                        .fill(stateColor.opacity(0.85))
                        .frame(width: width * 0.42)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                        let duration: Double = 1.6
                        let raw = context.date.timeIntervalSinceReferenceDate
                        let phase = (raw.truncatingRemainder(dividingBy: duration)) / duration
                        let barWidth = max(56.0, width * 0.38)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Tokens.accent.opacity(0.15),
                                        stateColor.opacity(0.95),
                                        Tokens.accent.opacity(0.15)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: barWidth)
                            .offset(x: CGFloat(phase) * (width + barWidth) - barWidth)
                    }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 4)
        .accessibilityLabel(t("Progreso de activación"))
    }

    // MARK: - Acciones principales

    private var actions: some View {
        HStack(spacing: 8) {
            aimButton
            deactivateButton
            voiceButton
        }
    }

    /// AIM · 40%: un solo gesto. Inactivo → prepara y activa SOLO el Aim.
    /// Activo sin Aim → prepara el delta (si falta) y lo añade solo.
    private var aimButton: some View {
        let activeAim = state.activationState == .active && state.activeIncludesAim
        let staged = state.hasStagedIncrementalForCurrentSelection
        let needsDelta = state.needsIncrementalPrepareForCurrentSelection
        let titleKey: String = {
            switch state.activationState {
            case .preparing: return "PREPARANDO…"
            case .activating: return "ACTIVANDO…"
            case .deactivating: return "DESACTIVANDO…"
            case .failed: return "REINTENTAR"
            case .ready where !activeAim: return "ACTIVAR AIM"
            case .active where activeAim: return "AIM ACTIVO"
            case .active where staged || needsDelta: return "AÑADIR AIM"
            default: return "AIM · 40%"
            }
        }()
        let blocked = state.activationState.isBusy
            || state.selectedAim == .none
            || state.forceDeactivateAvailable
            || (state.activationState == .active && activeAim && !staged && !needsDelta)
        return Button {
            state.activateAimAt40()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: activeAim ? "checkmark.circle.fill" : "scope")
                    .font(.system(size: 12, weight: .bold))
                Text(t(titleKey))
                    .font(.system(size: 11, weight: .heavy))
                    .kerning(0.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if state.activationState.isBusy {
                    ProgressView().controlSize(.mini).tint(.white)
                }
            }
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 46)
            .background(
                activeAim
                    ? AnyShapeStyle(Tokens.success)
                    : AnyShapeStyle(Tokens.buttonGradient),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(blocked)
        .opacity(blocked ? 0.55 : 1)
        .accessibilityLabel(t(titleKey))
        .accessibilityHint("Activa o añade solo el Aim; el Holo se prepara desde su tarjeta en Aim")
    }

    private var deactivateButton: some View {
        let canDeactivate = state.activationState == .active || state.forceDeactivateAvailable
        return Button {
            state.deactivatePatches()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 12, weight: .bold))
                Text(t("DESACTIVAR"))
                    .font(.system(size: 11, weight: .heavy))
                    .kerning(0.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(Tokens.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 46)
            .background(Tokens.surfaceStrong, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Tokens.stroke, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canDeactivate || state.activationState.isBusy)
        .opacity(canDeactivate ? 1 : 0.45)
        .accessibilityLabel(t("DESACTIVAR"))
    }

    private var voiceButton: some View {
        Button {
            state.toggleVoiceCommands()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: state.voiceEnabled ? "mic.fill" : "mic")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(state.voiceEnabled ? Tokens.accentHi : Tokens.textSecondary)
                Text(t("VOZ"))
                    .font(.system(size: 8, weight: .heavy))
                    .kerning(0.8)
                    .foregroundStyle(state.voiceEnabled ? Tokens.accentHi : Tokens.textTertiary)
            }
            .frame(width: 56, height: 46)
            .background(
                state.voiceEnabled ? Tokens.accentSoft : Tokens.surface,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        state.voiceEnabled ? Tokens.accent.opacity(0.45) : Tokens.stroke,
                        lineWidth: 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t("Comandos de voz"))
    }

    // MARK: - Última acción y pasos

    @ViewBuilder
    private var lastActionRow: some View {
        if let last = state.logs.last {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Tokens.textTertiary)
                    .padding(.top, 1)
                Text("\(t("ÚLTIMA ACCIÓN")) · \(last.text)")
                    .font(Typography.caption)
                    .foregroundStyle(Tokens.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Text(Formatting.timestamp(last.date))
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Tokens.textTertiary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var stepsRow: some View {
        HStack(spacing: 5) {
            ForEach(1...4, id: \.self) { index in
                let isCurrent = index == currentStep
                let isDone = index < currentStep
                HStack(spacing: 4) {
                    Image(systemName: isDone ? "checkmark" : stepIcon(index))
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(isCurrent ? Tokens.accentHi : (isDone ? Tokens.success : Tokens.textTertiary))
                        .frame(width: 15, height: 15)
                        .background(
                            (isCurrent ? Tokens.accentSoft : Tokens.surfaceStrong),
                            in: Circle()
                        )
                        .overlay(
                            Circle().strokeBorder(
                                isCurrent ? Tokens.accent.opacity(0.5) : Tokens.stroke,
                                lineWidth: 1
                            )
                        )
                    Text(stepTitles[index - 1])
                        .font(.system(size: 8, weight: isCurrent ? .heavy : .medium))
                        .foregroundStyle(isCurrent ? Tokens.textPrimary : Tokens.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                if index < 4 {
                    Rectangle()
                        .fill(Tokens.separator)
                        .frame(height: 0.8)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityLabel("\(t("PASO")) \(currentStep) \(t("de")) 4")
    }

    // MARK: - Filas extra (kernel, forzado, descartar, auto-restore)

    @ViewBuilder
    private var extras: some View {
        if ExploitSupport.backend == .kernel {
            kernelRow
        }
        if state.forceDeactivateAvailable {
            forceDeactivateButton
        }
        if state.activationState.isReady {
            discardButton
        }
        if state.activationState.isActive {
            Toggle(isOn: $state.autoRestoreOnReturn) {
                Text(t("Restaurar al volver a JARVIS"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Tokens.textSecondary)
            }
            .toggleStyle(.switch)
            .tint(Tokens.success)
        }
    }

    /// Fila exclusiva del backend kernel (iOS 17 / 18.0–18.7.1): hay que
    /// desbloquear el motor una vez por lanzamiento antes de preparar nada.
    private var kernelRow: some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider().overlay(Tokens.separator)
            HStack(spacing: 8) {
                Image(systemName: state.kernelUnlocked ? "checkmark.shield.fill" : "lock.shield.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(state.kernelUnlocked ? Tokens.success : Tokens.warning)
                Text(state.kernelUnlocked ? t("KERNEL ACTIVO") : t("KERNEL BLOQUEADO"))
                    .font(.system(size: 10, weight: .heavy))
                    .kerning(1.0)
                    .foregroundStyle(state.kernelUnlocked ? Tokens.success : Tokens.warning)
                Spacer(minLength: 0)
                if state.kernelUnlockRunning {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Tokens.warning)
                } else if !state.kernelUnlocked {
                    Button {
                        state.unlockKernel()
                    } label: {
                        Text(t("DESBLOQUEAR"))
                            .font(.system(size: 10, weight: .heavy))
                            .kerning(0.9)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 30)
                            .background(Tokens.buttonGradient, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(state.kernelUnlockMessage.isEmpty
                 ? t("iOS 17/18: desbloquea el motor una vez por lanzamiento (10–30 s).")
                 : state.kernelUnlockMessage)
                .font(Typography.caption)
                .foregroundStyle(Tokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error = state.kernelUnlockError {
                Text(error)
                    .font(Typography.caption)
                    .foregroundStyle(Tokens.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A-3: salida desde Aim cuando DESACTIVAR falló (destinos cambiados o
    /// sesión a medias), sin obligar a navegar a Funciones → Diagnóstico.
    private var forceDeactivateButton: some View {
        Button {
            confirmForceDeactivate = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 12, weight: .bold))
                Text(t("FORZAR DESACTIVACIÓN"))
                    .font(.system(size: 10, weight: .heavy))
                    .kerning(0.8)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Tokens.danger)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 38)
            .background(
                Tokens.danger.opacity(0.10),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Tokens.danger.opacity(0.30), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state.activationState.isBusy)
        .accessibilityLabel(t("Forzar desactivación"))
    }

    /// Descarta el paquete preparado sin tocar el juego (no confundir con DESACTIVAR).
    private var discardButton: some View {
        Button {
            state.discardPreparation()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 10, weight: .bold))
                Text(t("DESCARTAR"))
                    .font(.system(size: 10, weight: .heavy))
                    .kerning(1.0)
            }
            .foregroundStyle(Tokens.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 34)
            .background(Tokens.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Tokens.stroke, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t("Descartar preparación"))
    }
}
