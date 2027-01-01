import SwiftUI

/// Caixa para escrever um comentário ou resposta: Comentar/Cancelar aparecem ao escrever.
final class ComposerState: ObservableObject {
    @Published var text = ""
    @Published var sending = false
    @Published var error: String?
}

struct CommentComposer: View {
    @EnvironmentObject var browser: Browser
    let placeholder: String
    let button: String
    var startOpen = false
    var compact = false
    let send: (String) async -> Bool
    var onStart: () -> Void = {}
    var onCancel: () -> Void = {}
    @StateObject private var state = ComposerState()

    private var trimmed: String { state.text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextField(placeholder, text: $state.text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: compact ? 13 : 14))
                .lineLimit(1...(compact ? 5 : 8))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.primary.opacity(0.07), in: .rect(cornerRadius: 17))
                .disabled(state.sending)
                .onChange(of: state.text) { if !state.text.isEmpty { onStart() } }
                .accessibilityLabel(placeholder)
            if !trimmed.isEmpty || startOpen {
                HStack(spacing: 8) {
                    if let e = state.error {
                        Text(e).font(.system(size: 12)).foregroundStyle(.red)
                    }
                    Spacer()
                    if state.sending { ProgressView().controlSize(.small) }
                    Button("Cancelar") { state.text = ""; state.error = nil; browser.releaseTextFocus(); onCancel() }
                        .buttonStyle(.borderless)
                    Button(button) { submit() }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .disabled(trimmed.isEmpty || state.sending)
                        .keyboardShortcut(.return, modifiers: .command)
                }
                .font(.system(size: 13))
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.2), value: trimmed.isEmpty)
    }

    private func submit() {
        let t = trimmed
        guard !t.isEmpty else { return }
        state.sending = true; state.error = nil
        Task {
            let ok = await send(t)
            state.sending = false
            if ok {
                state.text = ""
                browser.releaseTextFocus()   // o teclado volta para os atalhos do leitor
                browser.showToast(button == L("Comentar") ? L("Comentário publicado") : L("Resposta publicada"))
            } else {
                state.error = L("Não foi possível publicar. O canal pode ter limitado os comentários.")
            }
        }
    }
}
