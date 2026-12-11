import SwiftUI
import UIKit

/// Pestaña IA (0.10.40): JARVIS Intelligence.
///
/// Rediseño enterprise: panel de operaciones, acciones rápidas y asistente.
/// La conversación usa IA real con fallback local si la red falla.
struct CopilotView: View {
    @EnvironmentObject private var state: AppState
    @State private var messages: [CopilotMessage] = []
    @State private var input: String = ""
    @State private var isThinking = false
    @State private var isTyping = false
    @State private var keyboardVisible = false
    @StateObject private var voice = CopilotVoice()
    @FocusState private var inputFocused: Bool

    private let quickActions: [CopilotAction] = [
        CopilotAction(icon: "stethoscope", title: "Diagnóstico", hint: "Revisar cuenta", prompt: "Revisa mi estado y dime si hay algún problema."),
        CopilotAction(icon: "server.rack", title: "Servidor", hint: "Comprobar conexión", prompt: "¿El servidor está funcionando bien?"),
        CopilotAction(icon: "target", title: "AIM", hint: "Recomendar ajustes", prompt: "Recomiéndame una configuración de AIM."),
        CopilotAction(icon: "arrow.counterclockwise", title: "Restaurar", hint: "Volver a originales", prompt: "¿Cómo restauro los archivos originales?"),
        CopilotAction(icon: "key.fill", title: "Licencia", hint: "Estado del plan", prompt: "¿Cómo está mi licencia?"),
        CopilotAction(icon: "shippingbox.fill", title: "Packs", hint: "Catálogo y skins", prompt: "¿Qué packs puedo usar?")
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        operationsCard
                        actionsSection
                        conversationHeader
                        messagesView
                        Color.clear
                            .frame(height: 1)
                            .id("bottom")
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 18)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.count) { _, _ in
                    scrollToBottom(proxy)
                }
                .onChange(of: messages.last?.text) { _, _ in
                    scrollToBottom(proxy, delay: 20_000_000)
                }
                .onChange(of: isThinking) { _, _ in
                    scrollToBottom(proxy, delay: 180_000_000)
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                    keyboardVisible = true
                    scrollToBottom(proxy, delay: 420_000_000)
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                    keyboardVisible = false
                }
            }

            composer
        }
        .onAppear(perform: bootstrap)
        .onDisappear { voice.stop() }
        .onChange(of: voice.transcript) { _, transcript in
            if !transcript.isEmpty { input = transcript }
        }
    }

    // MARK: - Cabecera

    private var header: some View {
        ScreenHeader(
            eyebrow: "JARVIS · INTELLIGENCE",
            title: "Copilot",
            subtitle: "Asistente operativo y diagnóstico para tu cuenta."
        ) {
            StatusPill(text: "Enterprise", kind: .accent)
        }
    }

    // MARK: - Panel de operaciones

    private var operationsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("PANEL DE OPERACIONES")
                        .font(Typography.micro)
                        .kerning(1.4)
                        .foregroundStyle(Tokens.accent)
                    Text("JARVIS Intelligence")
                        .font(.system(size: 21, weight: .bold, design: .default))
                        .foregroundStyle(Tokens.textPrimary)
                    Text("Todo lo importante de tu cuenta, en un solo lugar.")
                        .font(Typography.caption)
                        .foregroundStyle(Tokens.textSecondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Tokens.accent)
                    .frame(width: 54, height: 54)
                    .background(Tokens.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                MetricTile(
                    systemImage: "checkmark.seal.fill",
                    title: "Servicio",
                    value: "Operativo",
                    hint: isThinking ? "Consultando datos reales" : (isTyping ? "Redactando respuesta" : "IA conectada")
                )
                MetricTile(
                    systemImage: "key.fill",
                    title: "Licencia",
                    value: licenseValue,
                    hint: licenseHint
                )
                MetricTile(
                    systemImage: "shield.lefthalf.filled",
                    title: "Parches",
                    value: patchesValue,
                    hint: patchesHint
                )
                MetricTile(
                    systemImage: "person.text.rectangle.fill",
                    title: "Cuenta FF",
                    value: identityValue,
                    hint: identityHint
                )
            }

            HStack(spacing: 7) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Tokens.success)
                Text(RemoteConfig.studioBase.host ?? "servidor del estudio")
                    .font(Typography.caption)
                    .foregroundStyle(Tokens.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text("CONEXIÓN SEGURA")
                    .font(Typography.micro)
                    .foregroundStyle(Tokens.textTertiary)
            }
        }
        .padding(16)
        .background(Tokens.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Tokens.stroke, lineWidth: 1)
        )
    }

    private var licenseValue: String {
        guard let license = state.remoteSession?.license else { return "Sin sesión" }
        return license.isActive ? "Activa" : "Vencida"
    }

    private var licenseHint: String {
        guard let license = state.remoteSession?.license else { return "Inicia sesión" }
        let plan = license.plan.trimmingCharacters(in: .whitespacesAndNewlines)
        if plan.isEmpty { return license.isActive ? "Renovación automática" : "Renueva tu plan" }
        return "\(plan) · \(license.remainingText)"
    }

    private var patchesValue: String {
        switch state.activationState {
        case .active: return "Activos"
        case .inactive: return "Sin parches"
        case .ready: return "Listos"
        case .preparing: return "Preparando"
        case .activating: return "Activando"
        case .deactivating: return "Restaurando"
        case .unsupported(_): return "No compatible"
        case .failed(_): return "Con error"
        }
    }

    private var patchesHint: String {
        switch state.activationState {
        case .active: return "Aplicados al juego"
        case .inactive: return "Juego original"
        case .ready: return "Pulsa activar"
        case .preparing: return "Generando paquete"
        case .activating: return "Escribiendo parches"
        case .deactivating: return "Recuperando originales"
        case .unsupported(let message): return message
        case .failed(_): return "Revisa el diagnóstico"
        }
    }

    private var identityValue: String {
        state.ffIdentity?.displayName ?? "No vinculada"
    }

    private var identityHint: String {
        guard let id = state.ffIdentity else { return "Vincula tu UID en Aim" }
        return "Región \(id.region)"
    }

    // MARK: - Acciones rápidas

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ACCIONES RÁPIDAS")
                .font(Typography.micro)
                .kerning(1.4)
                .foregroundStyle(Tokens.textSecondary)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(quickActions) { action in
                    Button {
                        send(action.prompt)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: action.icon)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Tokens.accent)
                                .frame(width: 34, height: 34)
                                .background(Tokens.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(action.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Tokens.textPrimary)
                                Text(action.hint)
                                    .font(Typography.caption)
                                    .foregroundStyle(Tokens.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(11)
                        .background(Tokens.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Tokens.stroke, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isThinking || isTyping)
                }
            }
        }
    }

    // MARK: - Conversación

    private var conversationHeader: some View {
        HStack {
            Text("CONVERSACIÓN")
                .font(Typography.micro)
                .kerning(1.4)
                .foregroundStyle(Tokens.textSecondary)
            Spacer()
            HStack(spacing: 5) {
                Circle()
                    .fill(Tokens.success)
                    .frame(width: 5, height: 5)
                Text("ASISTENTE IA")
                    .font(Typography.micro)
                    .foregroundStyle(Tokens.textTertiary)
            }

            Button(action: newConversation) {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Tokens.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(Tokens.surface, in: Circle())
                    .overlay(Circle().strokeBorder(Tokens.stroke, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Nueva conversación")
        }
        .padding(.top, 2)
    }

    private var messagesView: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(messages) { message in
                CopilotBubble(message: message)
                    .id(message.id)
            }
            if isThinking {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Tokens.accent)
                    Text("JARVIS está analizando…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Tokens.textSecondary)
                    Spacer()
                }
                .padding(.horizontal, 6)
            }
        }
    }

    // MARK: - Entrada

    private var composer: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Escribe tu consulta…", text: $input, axis: .vertical)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Tokens.textPrimary)
                    .lineLimit(1...4)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Tokens.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Tokens.stroke, lineWidth: 1)
                    )
                    .focused($inputFocused)
                    .disabled(isThinking || isTyping)
                    .onSubmit { send() }

                Button {
                    voice.toggle()
                } label: {
                    Image(systemName: voice.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(voice.isRecording ? Color.white : Tokens.textSecondary)
                        .frame(width: 42, height: 42)
                        .background(voice.isRecording ? Tokens.accent : Tokens.surface, in: Circle())
                        .overlay(Circle().strokeBorder(voice.isRecording ? Color.clear : Tokens.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(isThinking || isTyping)
                .accessibilityLabel(voice.isRecording ? "Detener dictado" : "Dictar por voz")

                Button(action: { send() }) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 42, height: 42)
                        .background(Tokens.buttonGradient, in: Circle())
                        .shadow(color: Tokens.accent.opacity(0.22), radius: 10, x: 0, y: 5)
                }
                .buttonStyle(.plain)
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isThinking || isTyping)
                .opacity(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isThinking || isTyping ? 0.5 : 1)
            }

            if let error = voice.error {
                Text(error)
                    .font(Typography.micro)
                    .foregroundStyle(Tokens.warning)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else if voice.isRecording {
                Text("Escuchando… pulsa stop cuando termines")
                    .font(Typography.micro)
                    .foregroundStyle(Tokens.accent)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else {
                Text("JARVIS Intelligence · No compartas claves ni datos personales.")
                    .font(Typography.micro)
                    .foregroundStyle(Tokens.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 9)
        .padding(.bottom, 6)
    }

    // MARK: - Scroll

    private func scrollToBottom(_ proxy: ScrollViewProxy, delay: UInt64 = 120_000_000) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: delay)
            withAnimation(.easeOut(duration: 0.25)) {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    // MARK: - Acciones

    private func bootstrap() {
        guard messages.isEmpty else { return }
        messages.append(CopilotMessage(role: .assistant, text: CopilotEngine.greeting(state: state)))
    }

    private func newConversation() {
        guard !isThinking && !isTyping else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            messages.removeAll()
        }
        bootstrap()
    }

    private func send(_ fixed: String? = nil) {
        guard !isThinking && !isTyping else { return }
        let text = (fixed ?? input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        input = ""
        inputFocused = false
        withAnimation(.easeOut(duration: 0.2)) {
            messages.append(CopilotMessage(role: .user, text: text))
        }
        isThinking = true

        let history = messages.suffix(10).map { message in
            CopilotService.Turn(
                role: message.role == .user ? "user" : "assistant",
                content: message.text
            )
        }
        let baseContext = CopilotEngine.contextSummary(state)

        Task { @MainActor in
            let preflight = await CopilotToolbox.preflight(state: state)
            let context = baseContext + "\n" + preflight
            let answer: String
            do {
                answer = try await CopilotService.reply(history: history, context: context)
            } catch {
                answer = CopilotEngine.reply(to: text, state: state)
            }
            isThinking = false
            let assistant = CopilotMessage(role: .assistant, text: "")
            withAnimation(.easeOut(duration: 0.2)) {
                messages.append(assistant)
            }
            await typeAnswer(answer, id: assistant.id)
        }
    }

    /// Efecto de escritura: hace que la respuesta larga se sienta viva sin
    /// bloquear la interfaz. El autoscroll sigue el texto mientras crece.
    private func typeAnswer(_ text: String, id: UUID) async {
        isTyping = true
        let characters = Array(text)
        let chunk = max(2, characters.count / 90)
        var index = 0
        var rendered = ""

        while index < characters.count {
            let end = min(index + chunk, characters.count)
            rendered += String(characters[index..<end])
            if let position = messages.firstIndex(where: { $0.id == id }) {
                messages[position].text = rendered
            }
            index = end
            try? await Task.sleep(nanoseconds: 16_000_000)
        }

        isTyping = false
    }
}

// MARK: - Modelos de UI

private struct CopilotAction: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let hint: String
    let prompt: String
}

private enum CopilotRole: Equatable {
    case user
    case assistant
}

private struct CopilotMessage: Identifiable {
    let id = UUID()
    let role: CopilotRole
    var text: String
}

private struct CopilotBubble: View {
    let message: CopilotMessage

    private var isUser: Bool { message.role == .user }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if isUser { Spacer(minLength: 38) }

            if !isUser {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Tokens.accent)
                    .frame(width: 28, height: 28)
                    .background(Tokens.accent.opacity(0.12), in: Circle())
            }

            Text(message.text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isUser ? Color.white : Tokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .background(
                    isUser ? AnyShapeStyle(Tokens.buttonGradient)
                           : AnyShapeStyle(Tokens.surface),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(isUser ? Color.clear : Tokens.stroke, lineWidth: 1)
                )

            if !isUser { Spacer(minLength: 24) }
        }
    }
}
