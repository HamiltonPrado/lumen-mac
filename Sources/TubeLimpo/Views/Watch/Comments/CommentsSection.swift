import SwiftUI

/// Comentários por baixo do vídeo, num WatchPanel. O texto é o que se destaca;
/// nomes, datas e botões ficam em cinzento. Escala: espaçamento 4/8/12/16/24 · tipo 12/13/14/15.
struct CommentsSection: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: CommentsModel
    let onClose: () -> Void

    var body: some View {
        WatchPanel(title: L("Comentários"), detail: model.count, onClose: onClose) {
            CommentSortMenu(model: model)
        } content: {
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
                LazyVStack(alignment: .leading, spacing: 24) {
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
}

/// "Principais ⌄": a ordem dos comentários, num menu discreto
struct CommentSortMenu: View {
    @ObservedObject var model: CommentsModel

    var body: some View {
        if model.sortTitles.count > 1 {
            Menu {
                Picker("Ordenar", selection: Binding(get: { model.sortIndex }, set: { model.setSort($0) })) {
                    // pelos títulos (não pelos índices): ao mudar de vídeo a lista esvazia e um índice antigo fechava a app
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
                CommentSortMenu(model: model)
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

struct CommentSkeleton: View {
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
