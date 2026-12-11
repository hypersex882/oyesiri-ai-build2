import SwiftUI

/// Pestaña IA (0.10.36): sustituye a ESP.
///
/// Primera version del Copilot: chat local por reglas, contexto de la app y
/// accesos rápidos. El servidor/LLM se conectará detrás de `CopilotEngine`.
struct CopilotView: View {
    @EnvironmentObject private var state: AppState
    @State private var messages: [CopilotMessage] = []
    @State private var input: String = ""
    @State private var isThinking = false
    @FocusState private var inputFocused: Bool

    private let quickPrompts = [
        "No me funciona",
        "Me dio 502",
        "Recomiéndame AIM",
        "Estado del servidor",
        "¿Cómo restauro?"
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        ScreenHeader(
                            eyebrow: "JARVIS · IA",
                            title: "Copilot",
                            subtitle: "Diagnóstico, recomendaciones y ayuda de JARVIS."
                        )
                        statusCard
                        quickPromptsView
                        messagesView
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.count) { _, _ in
                    guard let last = messages.last else { return }
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }

            inputBar
        }
        .onAppear(perform: bootstrap)
    }

    // MARK: - Estado

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Tokens.accent)
                Text("COPILOT LOCAL")
                    .font(Typography.micro)
                    .kerning(1.4)
                    .foregroundStyle(Tokens.accent)
                Spacer()
                Text("IA BETA")
                    .font(Typography.micro)
                    .foregroundStyle(Tokens.textSecondary)
            }

            statusRow("IA", value: isThinking ? "Pensando…" : "Conectada", good: true)
            statusRow("Parches", value: state.activationState.titleKey, good: state.activationState.isActive)
            statusRow("Licencia", value: licenseShort, good: state.remoteSession?.license?.isActive ?? false)
            statusRow("UID FF", value: state.ffIdentity?.displayName ?? "Sin vincular", good: state.ffIdentity != nil)
            statusRow("Servidor", value: RemoteConfig.studioBase.host ?? "—", good: true)
        }
        .padding(16)
        .background(Tokens.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Tokens.stroke, lineWidth: 1)
        )
    }

    private var licenseShort: String {
        guard let license = state.remoteSession?.license else { return "Sin sesión" }
        return license.isActive ? "Activa · \(license.remainingText)" : "Vencida"
    }

    private func statusRow(_ label: String, value: String, good: Bool) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(good ? Color.green.opacity(0.9) : Tokens.warning)
                .frame(width: 7, height: 7)
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Tokens.textSecondary)
                .frame(width: 62, alignment: .leading)
            Text(value)
                .font(Typography.caption)
                .foregroundStyle(Tokens.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Accesos rápidos

    private var quickPromptsView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ATAJOS")
                .font(Typography.micro)
                .kerning(1.4)
                .foregroundStyle(Tokens.textSecondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickPrompts, id: \.self) { prompt in
                        Button {
                            send(prompt)
                        } label: {
                            Text(prompt)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Tokens.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(Tokens.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(Tokens.stroke, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Mensajes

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
                    Text("JARVIS está pensando…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Tokens.textSecondary)
                    Spacer()
                }
                .padding(.horizontal, 6)
            }
        }
    }

    // MARK: - Entrada

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Pregúntale a JARVIS…", text: $input, axis: .vertical)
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
                .disabled(isThinking)
                .onSubmit { send() }

            Button(action: { send() }) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 42, height: 42)
                    .background(Tokens.buttonGradient, in: Circle())
                    .shadow(color: Tokens.accent.opacity(0.28), radius: 10, x: 0, y: 5)
            }
            .buttonStyle(.plain)
            .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    // MARK: - Acciones

    private func bootstrap() {
        guard messages.isEmpty else { return }
        messages.append(CopilotMessage(role: .assistant, text: CopilotEngine.greeting(state: state)))
    }

    private func send(_ fixed: String? = nil) {
        guard !isThinking else { return }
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
        let context = CopilotEngine.contextSummary(state)

        Task { @MainActor in
            let answer: String
            do {
                answer = try await CopilotService.reply(history: history, context: context)
            } catch {
                // Sin red o límite de la IA: el diagnóstico local sigue funcionando.
                answer = CopilotEngine.reply(to: text, state: state)
            }
            isThinking = false
            withAnimation(.easeOut(duration: 0.2)) {
                messages.append(CopilotMessage(role: .assistant, text: answer))
            }
        }
    }
}

// MARK: - Modelos de UI

private enum CopilotRole: Equatable {
    case user
    case assistant
}

private struct CopilotMessage: Identifiable {
    let id = UUID()
    let role: CopilotRole
    let text: String
}

private struct CopilotBubble: View {
    let message: CopilotMessage

    private var isUser: Bool { message.role == .user }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if isUser { Spacer(minLength: 34) }

            if !isUser {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Tokens.accent)
                    .frame(width: 26, height: 26)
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
