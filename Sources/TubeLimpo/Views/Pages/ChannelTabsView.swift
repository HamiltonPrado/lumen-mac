import SwiftUI
import WebKit

@MainActor
private final class TabBarState: ObservableObject {
    @Published var searching = false
}

/// Separadores do canal, como no site: Início, Vídeos, Shorts, Em direto, Playlists, Podcasts… e a lupa
struct ChannelTabBar: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: PageModel
    @StateObject private var state = TabBarState()
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ArrowStrip(height: 42, spacing: 24) {
                ForEach(model.tabs) { t in
                    let on = model.tab == t.name && model.channelResults == nil
                    Button { model.selectTab(t.name, store: store) } label: {
                        Text(t.title)
                            .font(.system(size: 15, weight: on ? .semibold : .medium))
                            .foregroundStyle(on ? .primary : .secondary)
                            .padding(.vertical, 10)
                            .overlay(alignment: .bottom) {
                                Capsule().fill(.primary).frame(height: 2).opacity(on ? 1 : 0)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                if model.canSearchChannel { search }
            }
            Divider().padding(.horizontal, 40)
        }
        .animation(.smooth(duration: 0.2), value: model.tab)
        .animation(.smooth(duration: 0.2), value: state.searching)
    }

    @ViewBuilder private var search: some View {
        if state.searching || model.channelResults != nil {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Pesquisar no canal", text: $model.channelQuery)
                    .textFieldStyle(.plain)
                    .focused($fieldFocused)
                    .onSubmit { model.searchChannel(store: store) }
                    .frame(width: 200)
                Button {
                    model.clearChannelSearch(); state.searching = false
                } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .help("Fechar a pesquisa")
                    .accessibilityLabel("Fechar a pesquisa")
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.fieldFill, in: Capsule())
            .onAppear { fieldFocused = true }
        } else {
            Button { state.searching = true } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Pesquisar no canal")
            .accessibilityLabel("Pesquisar no canal")
        }
    }

    private var store: WKWebsiteDataStore { browser.webView.configuration.websiteDataStore }
}

/// O espaço dos separadores enquanto o canal carrega: a página não desce quando eles chegam
struct ChannelTabBarPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 24) {
                ForEach([44, 52, 48, 60], id: \.self) { w in
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: CGFloat(w), height: 14)
                }
            }
            .frame(height: 42)
            .padding(.horizontal, 40)
            .shimmer()
            Divider().padding(.horizontal, 40)
        }
        .accessibilityHidden(true)
    }
}

/// O conteúdo do separador escolhido
struct ChannelTabContent: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: PageModel
    let columns: [GridItem]

    private var current: ChannelTab? { model.tabs.first { $0.name == model.tab } }

    var body: some View {
        if let results = model.channelResults {
            if model.searchingChannel {
                placeholderGrid
            } else if results.isEmpty {
                StateView(symbol: "magnifyingglass", title: L("Sem resultados para “%@”", model.channelQuery),
                          message: L("Experimenta outras palavras.")) { EmptyView() }
                    .padding(.top, 24)
            } else {
                grid(results, shorts: false)
            }
        } else if let page = model.tabPages[model.tab] {
            if !page.sections.isEmpty {
                VStack(alignment: .leading, spacing: 40) {
                    ForEach(Array(page.sections.enumerated()), id: \.element.id) { row, section in
                        ChannelShelf(section: section, row: row)
                            .environment(\.keyRowActive, browser.keyPosition?.row == row)
                            .id("shelf-\(row)")
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    let hides = ["videos", "streams"].contains(model.tab)
                    let shown = hides ? model.unwatched(page.videos) : page.videos
                    if page.sorts.count > 1 || hides {
                        HStack(spacing: 8) {
                            if page.sorts.count > 1 {
                                ForEach(page.sorts, id: \.token) { s in
                                    FilterChip(title: s.title, on: s.selected) { model.sort(s, store: store) }
                                }
                                if hides { Divider().frame(height: 18).padding(.horizontal, 4) }
                            }
                            if hides { HideWatchedChip(model: model) }
                        }
                        .padding(.horizontal, 40)
                    }
                    if model.sorting {
                        placeholderGrid   // a mudar de ordenação
                    } else if page.videos.isEmpty {
                        StateView(symbol: "rectangle.stack", title: L("Nada para ver aqui"),
                                  message: L("Este separador do canal está vazio.")) { EmptyView() }
                            .padding(.top, 24)
                    } else {
                        grid(shown, shorts: current?.isShorts ?? false, more: page.next != nil)
                        if shown.count < 12, shown.count < page.videos.count, page.next != nil, !model.loadingMore {
                            Button("Carregar mais") { model.loadMore(store: store) }.buttonStyle(.bordered).buttonBorderShape(.capsule).frame(maxWidth: .infinity)
                        } else if shown.isEmpty, !model.loadingMore {
                            StateView(symbol: "checkmark.circle", title: L("Já viste tudo o que está aqui"),
                                      message: L("Os vídeos vistos estão escondidos.")) {
                                Button("Mostrar os vistos") { model.hideWatched = false }.buttonStyle(.bordered)
                            }
                        }
                        if model.loadingMore {
                            ProgressView()
                                .controlSize(.small)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        }
                    }
                }
            }
        } else if model.failedTabs.contains(model.tab) {
            StateView(symbol: "wifi.exclamationmark", title: L("Não foi possível carregar %@", current?.title ?? ""),
                      message: L("Verifica a ligação à Internet e tenta novamente."), tint: .orange) {
                Button("Tentar novamente", systemImage: "arrow.clockwise") { model.selectTab(model.tab, store: store) }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.top, 24)
        } else {
            placeholderGrid
        }
    }

    /// - Parameter more: há mais páginas; pede a seguinte quando um dos últimos cartões aparece no ecrã
    ///   (só as grelhas "lazy" criam os cartões ao aparecerem: um indicador no fim da página aparecia logo
    ///   e pedia páginas sem parar)
    @ViewBuilder private func grid(_ videos: [Video], shorts: Bool, more: Bool = false) -> some View {
        let trigger = Set(videos.suffix(4).map(\.id))
        if shorts {
            ShortsGrid(videos: videos) { v in if more, trigger.contains(v.id) { model.loadMore(store: store) } }
        } else {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                ForEach(videos) { v in
                    VideoCard(video: v, width: nil).id(v.id)
                        .onAppear { if more, trigger.contains(v.id) { model.loadMore(store: store) } }
                }
            }
            .padding(.horizontal, 40)
        }
    }

    @ViewBuilder private var placeholderGrid: some View {
        if current?.isShorts ?? false, model.channelResults == nil { ShortsPlaceholder() } else { GridPlaceholder(columns: columns) }
    }

    private var store: WKWebsiteDataStore { browser.webView.configuration.websiteDataStore }
}

/// Uma fila do Início do canal (vídeos ou Shorts)
private struct ChannelShelf: View {
    @EnvironmentObject var browser: Browser
    let section: ChannelSection
    let row: Int
    @Environment(\.pageChannel) private var pageChannel
    @AppStorage(Pref.cardSize, store: TestMode.defaults) private var cardSize = CardSize.medium
    /// Filas com vídeos de outros canais mostram o nome em todos, para os cartões ficarem iguais
    private var ownChannel: String? { pageChannel.flatMap { p in section.videos.allSatisfy { $0.isFrom(p) } ? p : nil } }

    /// Coluna escolhida com as setas, se for nesta fila
    private var selectedCol: Int? { browser.keyPosition?.row == row && browser.keySelection != nil ? browser.keyPosition?.col : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !section.title.isEmpty {
                Text(section.title)
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.4)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 40)
            }
            ArrowScrollRow(count: section.videos.count, arrowBottomPadding: section.shorts ? 50 : ownChannel == nil ? 64 : 48, selected: selectedCol) { i in
                if section.shorts {
                    ShortTile(video: section.videos[i], width: cardSize.short) { browser.openShorts(section.videos, at: i) }
                } else {
                    VideoCard(video: section.videos[i], width: cardSize.shelf).environment(\.pageChannel, ownChannel)
                }
            }
        }
    }
}
