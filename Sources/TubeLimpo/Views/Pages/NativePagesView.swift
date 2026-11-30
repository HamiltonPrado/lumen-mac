import SwiftUI
import WebKit

struct NativePageView: View {
    @EnvironmentObject var browser: Browser
    let page: NativePage
    @ObservedObject var model: PageModel

    private let columns = [GridItem(.adaptive(minimum: 260, maximum: 400), spacing: 24, alignment: .top)]

    var body: some View {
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
                }

                switch model.phase {
                case .failed(let msg):
                    ContentUnavailableView {
                        Label("Não foi possível carregar \(page.title)", systemImage: "wifi.exclamationmark")
                    } description: { Text(msg) } actions: {
                        Button("Tentar novamente") { browser.reload() }.buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 40)
                case .loaded where model.videos.isEmpty && model.shelves.isEmpty && model.channels.isEmpty:
                    ContentUnavailableView(emptyTitle, systemImage: emptySymbol, description: Text(emptyText))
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
                                    ScrollView(.horizontal) {
                                        LazyHStack(alignment: .top, spacing: 16) {
                                            ForEach(mine) { VideoCard(video: $0, width: 240) }
                                        }
                                        .padding(.horizontal, 40)
                                        .padding(.vertical, 8)
                                    }
                                    .scrollIndicators(.never)
                                }
                            }
                            if !model.channels.isEmpty {
                                ChannelResultsRow(channels: Array(model.channels.prefix(3)))
                            }
                        }
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                            ForEach(model.videos) { VideoCard(video: $0, width: nil) }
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
                    .padding(.horizontal, 40)
                }
            }
            .padding(.top, 16)
            .padding(.bottom, 40)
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
        case .search(let q): return "Sem resultados para “\(q)”"
        case .subscriptions: return "Sem vídeos novos"
        case .library: return "A tua biblioteca está vazia"
        case .list(let t, _): return "\(t) está vazio"
        case .channel: return "Este canal ainda não tem vídeos"
        }
    }
    private var emptySymbol: String {
        if case .search = page { return "magnifyingglass" }
        return signedOut ? "person.crop.circle" : "tray"
    }
    private var emptyText: String {
        if signedOut {
            return "Para veres as tuas subscrições, histórico e listas. Usa o botão Biblioteca e depois Iniciar sessão."
        }
        switch page {
        case .search: return "Experimenta outras palavras."
        case .subscriptions: return "Os vídeos dos canais que segues aparecem aqui."
        case .library: return "O que vires, guardares ou marcares com Gosto aparece aqui."
        case .list(_, let p) where p.contains("WL"): return "Os vídeos que guardares para ver depois aparecem aqui."
        case .list(_, let p) where p.contains("LL"): return "Os vídeos em que carregares em Gosto aparecem aqui."
        case .list: return "Os vídeos que vires aparecem aqui."
        case .channel: return "Abre a página completa para veres o resto do canal."
        }
    }
}


/// Cabeçalho de canal: banner com degradê, avatar, nome, subscritores e ações.
private struct ChannelHeader: View {
    @EnvironmentObject var browser: Browser
    let info: ChannelInfo?
    let fallbackTitle: String
    let path: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottom) {
                if let banner = info?.banner {
                    RemoteImage(urls: [banner], maxPixel: 2048)
                        .frame(height: 200)
                        .clipShape(.rect(cornerRadius: 16))
                        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .center, endPoint: .bottom)
                            .clipShape(.rect(cornerRadius: 16)))
                }
            }
            .padding(.horizontal, 40)
            .padding(.bottom, info?.banner == nil ? 40 : 0) // sem banner: espaço para o avatar

            HStack(alignment: .center, spacing: 16) {
                Group {
                    if let avatar = info?.avatar {
                        RemoteImage(urls: [avatar], maxPixel: 240)
                    } else {
                        Circle().fill(.primary.opacity(0.08))
                    }
                }
                .frame(width: 96, height: 96)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.appBackground, lineWidth: 4))
                .offset(y: -32)
                .padding(.bottom, -32)

                VStack(alignment: .leading, spacing: 4) {
                    Text(info?.title ?? fallbackTitle)
                        .font(.system(size: 28, weight: .bold))
                        .tracking(-0.6)
                        .lineLimit(1)
                    if let sub = info?.subtitle, !sub.isEmpty {
                        Text(sub).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                Button("Página completa", systemImage: "arrow.up.right.square") { browser.openWebPath(path) }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .help("Abre o canal no YouTube, com separadores, comunidade e o botão Subscrever. Usa mais memória.")
            }
            .padding(.horizontal, 56)
            .padding(.top, 12)

            if let about = info?.about, !about.isEmpty {
                Text(about)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: 720, alignment: .leading)
                    .padding(.horizontal, 56)
                    .padding(.top, 12)
            }

            Text("Vídeos")
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.4)
                .padding(.horizontal, 40)
                .padding(.top, 24)
        }
    }
}


/// "Canais" no topo dos resultados de pesquisa.
private struct ChannelResultsRow: View {
    let channels: [ChannelResult]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Canais")
                .font(.system(size: 17, weight: .semibold))
                .padding(.horizontal, 40)
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(channels) { ChannelResultCard(channel: $0) }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.never)
        }
        .padding(.bottom, 8)
    }
}

private struct ChannelResultCard: View {
    @EnvironmentObject var browser: Browser
    let channel: ChannelResult
    @StateObject private var hover = HoverState()

    var body: some View {
        Button { browser.openChannel(channel.path, name: channel.name) } label: {
            HStack(spacing: 12) {
                Group {
                    if let a = channel.avatar { RemoteImage(urls: [a], maxPixel: 128) }
                    else { Circle().fill(.primary.opacity(0.1)) }
                }
                .frame(width: 56, height: 56)
                .clipShape(Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(channel.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text([channel.handle, channel.subscribers].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .padding(.trailing, 4)
            .frame(minWidth: 260, maxWidth: 340, alignment: .leading)
            .background(.primary.opacity(hover.on ? 0.09 : 0.05), in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(CardPressStyle())
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .help("Abrir o canal \(channel.name)")
    }
}

/// Filtros da pesquisa: tipo, data e duração (menus compactos, como no YouTube).
private struct SearchFilterBar: View {
    @EnvironmentObject var browser: Browser
    let filter: SearchFilter

    var body: some View {
        HStack(spacing: 8) {
            menu(filter.kind.title, active: filter.kind != .all, symbol: "square.stack") {
                ForEach(SearchFilter.Kind.allCases, id: \.self) { k in
                    option(k.title, on: filter.kind == k) { var f = filter; f.kind = k; return f }
                }
            }
            if filter.kind != .channels {
                menu(filter.upload.title, active: filter.upload != .any, symbol: "calendar") {
                    ForEach(SearchFilter.Upload.allCases, id: \.self) { u in
                        option(u.title, on: filter.upload == u) { var f = filter; f.upload = u; return f }
                    }
                }
                menu(filter.length.title, active: filter.length != .any, symbol: "timer") {
                    ForEach([SearchFilter.Length.any, .short, .medium, .long], id: \.self) { l in
                        option(l.title, on: filter.length == l) { var f = filter; f.length = l; return f }
                    }
                }
            }
            if !filter.isDefault {
                Button("Limpar filtros") { browser.setSearchFilter(SearchFilter()) }
                    .buttonStyle(.borderless)
                    .font(.system(size: 13))
            }
        }
    }

    private func menu<C: View>(_ title: String, active: Bool, symbol: String, @ViewBuilder content: () -> C) -> some View {
        Menu { content() } label: { Label(title, systemImage: symbol) }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .tint(active ? .accentColor : nil)
            .fixedSize()
    }

    private func option(_ title: String, on: Bool, _ make: @escaping () -> SearchFilter) -> some View {
        Button { browser.setSearchFilter(make()) } label: {
            if on { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}

/// Página Histórico: estado do histórico do YouTube e botão para pausar/retomar.
private struct HistoryBar: View {
    @EnvironmentObject var browser: Browser

    var body: some View {
        HStack(spacing: 12) {
            if let paused = browser.historyPaused {
                Label(paused ? "O histórico está pausado: o YouTube não guarda o que vês" : "Clica com o botão direito num vídeo para o remover do histórico",
                      systemImage: paused ? "pause.circle.fill" : "info.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(paused ? Color.orange : .secondary)
                Button(paused ? "Retomar histórico" : "Pausar histórico",
                       systemImage: paused ? "play.fill" : "pause.fill") { browser.toggleHistoryPaused() }
                    .buttonStyle(.bordered)
            }
        }
        .onAppear { browser.refreshHistoryState() }
    }
}
