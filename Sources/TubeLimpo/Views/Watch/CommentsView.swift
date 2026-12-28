import SwiftUI

/// Comentários nativos por baixo do vídeo. Escala: espaçamento 4/8/12/16/24 · tipo 12/13/14/20.
struct CommentsSection: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: CommentsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header

            switch model.phase {
            case .loading, .idle:
                ForEach(0..<3, id: \.self) { _ in CommentSkeleton() }
            case .disabled:
                Label("Os comentários estão desativados neste vídeo.", systemImage: "text.bubble")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            case .failed:
                HStack(spacing: 12) {
                    Label("Não foi possível carregar os comentários.", systemImage: "exclamationmark.bubble")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Button("Tentar novamente") { model.retry() }
                    Button("Página completa") { browser.openFullPage() }
                }
                .controlSize(.small)
            case .loaded:
                if browser.home.loggedIn {
                    CommentComposer(placeholder: L("Adicionar um comentário…"), button: L("Comentar")) { text in
                        await model.post(text, store: browser.webView.configuration.websiteDataStore)
                    } onStart: {
                        model.preparePosting(store: browser.webView.configuration.websiteDataStore)
                    }
                }
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(model.comments) { c in
                        CommentRow(comment: c, model: model)
                            .onAppear { if c.id == model.comments.last?.id { model.loadMore() } }
                    }
                    if model.loadingMore {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                    } else if !model.hasMore, model.comments.count > 5 {
                        Text("Não há mais comentários.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) { title; Spacer(); sort }
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Comentários")
                .font(.system(size: 20, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .tracking(-0.3)
            if !model.count.isEmpty {
                Text(model.count)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize()
    }

    @ViewBuilder private var sort: some View {
            if model.sortTitles.count > 1 {
                Picker("Ordenar", selection: Binding(get: { model.sortIndex }, set: { model.setSort($0) })) {
                    // pelos títulos (não pelos índices): ao mudar de vídeo a lista esvazia e um índice antigo fechava a app
                    ForEach(Array(model.sortTitles.enumerated()), id: \.offset) { i, t in Text(t).tag(i) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .controlSize(.small)
                .help("Ordenar comentários")
            }
    }
}

/// Comentários dos Shorts: um cartão ao lado do vídeo. Cabeçalho discreto, lista leve e a caixa de escrever sempre em baixo.
struct CommentsCard: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: CommentsModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("Comentários").font(.system(size: 14, weight: .semibold))
                Text(model.count).font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer()
                if model.sortTitles.count > 1 {
                    Menu {
                        Picker("Ordenar", selection: Binding(get: { model.sortIndex }, set: { model.setSort($0) })) {
                            ForEach(Array(model.sortTitles.enumerated()), id: \.offset) { i, t in Text(t).tag(i) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } label: {
                        HStack(spacing: 4) {
                            Text(model.sortTitles.indices.contains(model.sortIndex) ? model.sortTitles[model.sortIndex] : "")
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                        }
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                    .fixedSize()
                    .help("Ordenar comentários")
                }
            }
            .frame(height: 20)
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if model.phase == .loaded, browser.home.loggedIn {
                CommentComposer(placeholder: L("Adicionar um comentário…"), button: L("Comentar"), compact: true) { text in
                    await model.post(text, store: browser.webView.configuration.websiteDataStore)
                } onStart: {
                    model.preparePosting(store: browser.webView.configuration.websiteDataStore)
                }
                .padding(12)
            }
        }
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 16))
        .clipShape(.rect(cornerRadius: 16))
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading, .idle:
            VStack(spacing: 20) { ForEach(0..<4, id: \.self) { _ in CommentSkeleton(compact: true) } }
                .padding(.horizontal, 16).padding(.top, 8)
                .frame(maxHeight: .infinity, alignment: .top)
                .clipped()
        case .disabled:
            message("text.bubble", L("Sem comentários neste Short"))
        case .failed:
            VStack(spacing: 12) {
                message("exclamationmark.bubble", L("Não foi possível carregar os comentários."))
                Button("Tentar novamente") { model.retry() }.buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
        case .loaded:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(model.comments) { c in
                        CommentRow(comment: c, model: model, compact: true)
                            .onAppear { if c.id == model.comments.last?.id { model.loadMore() } }
                    }
                    if model.loadingMore { ProgressView().controlSize(.small).frame(maxWidth: .infinity) }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 20)
            }
            // a lista desvanece nas pontas em vez de cortar as letras a meio
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 20)
                }
            }
        }
    }

    private func message(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(.tertiary)
            Text(text).font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
    }
}

private struct CommentRow: View {
    @EnvironmentObject var browser: Browser
    let comment: Comment
    @ObservedObject var model: CommentsModel
    var isReply = false
    /// Coluna dos Shorts: letra mais pequena, sem azul, e "Responder" só com o rato em cima
    var compact = false
    @StateObject private var hover = HoverState()
    @StateObject private var replying = ExpandState()

    /// Sem gostos nem respostas, "Responder" fica sempre à vista: escondido, deixava uma linha vazia
    private var aloneInRow: Bool {
        let likes = comment.likes.trimmingCharacters(in: .whitespaces)
        return (likes.isEmpty || likes == "0") && (comment.replyCount == 0 || comment.replyToken == nil)
    }

    var body: some View {
        HStack(alignment: .top, spacing: compact ? 10 : 12) {
            ChannelAvatar(url: comment.avatar, name: comment.author.trimmingCharacters(in: CharacterSet(charactersIn: "@")),
                          size: compact ? (isReply ? 22 : 28) : isReply ? AvatarSize.row : AvatarSize.card)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(comment.author)
                        .font(.system(size: compact ? 12 : 13, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, comment.creator ? 8 : 0)
                        .padding(.vertical, comment.creator ? 2 : 0)
                        .background(comment.creator ? Color.accentColor.opacity(0.18) : .clear, in: Capsule())
                        .foregroundStyle(comment.creator ? Color.accentColor : compact ? .secondary : .primary)
                        .help(comment.creator ? L("Autor do vídeo") : "")
                    if comment.verified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Verificado")
                    }
                    Text(comment.time)
                        .font(.system(size: compact ? 11 : 12))
                        .foregroundStyle(compact ? .tertiary : .secondary)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
                ExpandableText(text: comment.text, size: compact ? 13 : 14)

                HStack(spacing: 16) {
                    let likes = comment.likes.trimmingCharacters(in: .whitespaces)
                    if !likes.isEmpty, likes != "0" {
                        Label(likes, systemImage: "hand.thumbsup")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("\(likes) gostos")
                    }
                    if comment.replyCount > 0, comment.replyToken != nil, !isReply {
                        let open = model.replies[comment.id] != nil
                        Button {
                            withAnimation(.smooth(duration: 0.25)) { model.toggleReplies(comment) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.down")
                                    .rotationEffect(.degrees(open ? 180 : 0))
                                Text(open ? (compact ? L("Esconder") : L("Esconder respostas"))
                                     : comment.replyCount == 1 ? L("Ver 1 resposta") : L("Ver %lld respostas", comment.replyCount))
                                    .lineLimit(1)
                                    .contentTransition(.opacity)
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(compact ? Color.secondary : Color.accentColor)
                        }
                        .buttonStyle(.plain)
                        if model.loadingReplies.contains(comment.id) { ProgressView().controlSize(.mini) }
                    }
                    if !isReply, browser.home.loggedIn, comment.author != "Tu", model.canReply(to: comment) {
                        Button("Responder") {
                            withAnimation(.smooth(duration: 0.2)) { replying.expanded.toggle() }
                            model.preparePosting(store: browser.webView.configuration.websiteDataStore)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .opacity(!compact || hover.on || replying.expanded || aloneInRow ? 1 : 0)   // guarda o lugar: a linha não salta
                    }
                }
                .padding(.top, 2)

                if replying.expanded {
                    CommentComposer(placeholder: L("Responder a %@…", comment.author), button: L("Responder"), startOpen: true, compact: compact) { text in
                        let ok = await model.reply(to: comment, text, store: browser.webView.configuration.websiteDataStore)
                        if ok { withAnimation(.smooth(duration: 0.2)) { replying.expanded = false } }
                        return ok
                    } onStart: {} onCancel: {
                        withAnimation(.smooth(duration: 0.2)) { replying.expanded = false }
                    }
                    .padding(.top, 4)
                    .transition(.opacity)
                }

                if let rs = model.replies[comment.id], !isReply {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(rs) { CommentRow(comment: $0, model: model, isReply: true, compact: compact) }
                    }
                    .padding(.top, 8)
                    // linha do fio: liga as respostas ao comentário, por baixo da foto dele
                    .overlay(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.1))
                            .frame(width: 2)
                            .padding(.vertical, 6)
                            .offset(x: compact ? -25 : -31)
                    }
                    .transition(.opacity.combined(with: .offset(y: -6)))
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { h in if compact { withAnimation(.smooth(duration: 0.15)) { hover.on = h } } }
        .accessibilityElement(children: .contain)
    }
}

/// Texto que corta em 4 linhas, com "Mostrar mais".
private struct ExpandableText: View {
    let text: String
    var size: CGFloat = 14
    @StateObject private var state = ExpandState()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.system(size: size))
                .lineSpacing(2.5)
                .lineLimit(state.expanded ? nil : 4)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if text.count > 260 || text.filter({ $0 == "\n" }).count > 3 {
                Button(state.expanded ? "Mostrar menos" : "Mostrar mais") {
                    withAnimation(.smooth(duration: 0.2)) { state.expanded.toggle() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            }
        }
    }
}

private final class ExpandState: ObservableObject { @Published var expanded = false }

private struct CommentSkeleton: View {
    var compact = false
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle().fill(.primary.opacity(0.08)).frame(width: compact ? 28 : 36, height: compact ? 28 : 36)
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.08)).frame(width: 140, height: 12)
                RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(height: 12)
                RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: compact ? 160 : 260, height: 12)
            }
        }
        .shimmer()
    }
}

/// Caixa para escrever um comentário ou resposta: Comentar/Cancelar aparecem ao escrever.
private final class ComposerState: ObservableObject {
    @Published var text = ""
    @Published var sending = false
    @Published var error: String?
}

private struct CommentComposer: View {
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
                .background(compact ? AnyShapeStyle(.primary.opacity(0.07)) : AnyShapeStyle(Color.fieldFill), in: .rect(cornerRadius: compact ? 17 : 10))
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
