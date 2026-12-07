import SwiftUI
import WebKit

struct NativePageView: View {
    @EnvironmentObject var browser: Browser
    let page: NativePage
    @ObservedObject var model: PageModel

    private let columns = [GridItem(.adaptive(minimum: 260, maximum: 400), spacing: 24, alignment: .top)]

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 24) {
                if case .channel = page {
                    ChannelHeader(info: model.channel, fallbackTitle: page.title, path: channelPath)
                } else {
                    Text(page.title)
                        .font(.system(size: 34, weight: .bold))
                        .tracking(-0.7)
                        .lineLimit(1)
                        .padding(.horizontal, 40)
                    if case .search = page { SearchFilterBar(filter: model.filter).padding(.horizontal, 40) }
                    if case .list(_, "/feed/history") = page { HistoryBar().padding(.horizontal, 40) }
                    if page.playlistId != nil, !model.videos.isEmpty {
                        HStack(spacing: 10) {
                            Button { browser.playList(model.videos, title: page.title, listId: page.playlistId, shuffle: false) } label: {
                                Label("Reproduzir tudo", systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            Button { browser.playList(model.videos, title: page.title, listId: page.playlistId, shuffle: true) } label: {
                                Label("Baralhar", systemImage: "shuffle")
                            }
                            .buttonStyle(.bordered)
                            Text("\(model.videos.count) vídeos").font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                        .controlSize(.large)
                        .buttonBorderShape(.capsule)
                        .padding(.horizontal, 40)
                    }
                }

                switch model.phase {
                case .failed(let msg):
                    StateView(symbol: "wifi.exclamationmark", title: L("Não foi possível carregar %@", page.title),
                              message: msg, tint: .orange) {
                        Button("Tentar novamente", systemImage: "arrow.clockwise") { browser.reload() }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 40)
                case .loaded where model.videos.isEmpty && model.shelves.isEmpty && model.channels.isEmpty:
                    StateView(symbol: emptySymbol, title: emptyTitle, message: emptyText) {
                        if signedOut {
                            Button("Iniciar sessão", systemImage: "person.crop.circle") { browser.signIn() }
                                .buttonStyle(.borderedProminent)
                        } else if case .search = page {
                            Button("Voltar ao Início", systemImage: "house") { browser.go(.home) }
                                .buttonStyle(.bordered)
                        }
                    }
                        .padding(.top, 40)
                case .loaded:
                    if !model.shelves.isEmpty {
                        VStack(alignment: .leading, spacing: 40) {
                            ForEach(model.shelves) { ShelfRow(shelf: $0) }
                        }
                    } else if case .search = page, model.filter.kind == .channels {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280, maximum: 420), spacing: 12)], alignment: .leading, spacing: 12) {
                            ForEach(model.channels) { ChannelResultCard(channel: $0) }
                        }
                        .padding(.horizontal, 40)
                    } else {
                        if case .search(let q) = page, model.filter.isDefault {
                            let mine = browser.library.match(q, limit: 10)
                            if !mine.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text("Do teu histórico")
                                        .font(.system(size: 17, weight: .semibold))
                                        .padding(.horizontal, 40)
                                    ArrowScrollRow(count: mine.count, spacing: 16, verticalPadding: 8, arrowBottomPadding: 60) { i in
                                        VideoCard(video: mine[i], width: 240)
                                    }
                                }
                            }
                            if !model.channels.isEmpty {
                                ChannelResultsRow(channels: Array(model.channels.prefix(3)))
                            }
                        }
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                            ForEach(model.videos) { VideoCard(video: $0, width: nil).id($0.id) }
                        }
                        .padding(.horizontal, 40)
                    }
                default:
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                        ForEach(0..<8, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 12) {
                                RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.06)).aspectRatio(16 / 9, contentMode: .fit)
                                RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: 200, height: 15)
                                RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.04)).frame(width: 120, height: 13)
                            }
                        }
                    }
                    .shimmer()
                    .padding(.horizontal, 40)
                }
            }
            .padding(.top, 16)
            .padding(.bottom, 40)
        }
        .onChange(of: browser.keySelection) {
            guard let id = browser.keySelection, model.videos.contains(where: { $0.id == id }) else { return }
            withAnimation(.smooth) { proxy.scrollTo(id, anchor: .center) }
        }
        // quantas colunas cabem (mínimo 260 + espaço 24, margens 40+40): para ↑ ↓ saltarem uma linha
        .onGeometryChange(for: Int.self) { g in max(1, Int((g.size.width - 80 + 24) / (260 + 24))) } action: { browser.gridColumns = $0 }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
    }

    private var channelPath: String { if case .channel(let p, _) = page { p } else { "/" } }

    /// Páginas pessoais (subscrições, biblioteca, listas) precisam de sessão; pesquisa e canais não.
    private var signedOut: Bool {
        !browser.home.loggedIn && !(page.key.hasPrefix("search:") || page.key.hasPrefix("channel:"))
    }

    private var emptyTitle: String {
        if signedOut { return "Inicia sessão no YouTube" }
        switch page {
        case .search(let q): return L("Sem resultados para “%@”", String(describing: q))
        case .subscriptions: return L("Sem vídeos novos")
        case .library: return L("A tua biblioteca está vazia")
        case .list(let t, _): return L("%@ está vazio", String(describing: t))
        case .channel: return L("Este canal ainda não tem vídeos")
        }
    }
    private var emptySymbol: String {
        if case .search = page { return "magnifyingglass" }
        return signedOut ? "person.crop.circle" : "tray"
    }
    private var emptyText: String {
        if signedOut {
            return L("Para veres as tuas subscrições, histórico e listas. Usa o botão Biblioteca e depois Iniciar sessão.")
        }
        switch page {
        case .search: return L("Experimenta outras palavras.")
        case .subscriptions: return L("Os vídeos dos canais que segues aparecem aqui.")
        case .library: return L("O que vires, guardares ou marcares com Gosto aparece aqui.")
        case .list(_, let p) where p.contains("WL"): return L("Os vídeos que guardares para ver depois aparecem aqui.")
        case .list(_, let p) where p.contains("LL"): return L("Os vídeos em que carregares em Gosto aparecem aqui.")
        case .list: return L("Os vídeos que vires aparecem aqui.")
        case .channel: return L("Abre a página completa para veres o resto do canal.")
        }
    }
}
