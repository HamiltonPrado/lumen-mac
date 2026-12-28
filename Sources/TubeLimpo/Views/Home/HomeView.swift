import SwiftUI

// Início nativo ao estilo da app TV: destaque grande + filas horizontais.
// Escala: espaçamento 8/12/16/24/40 · tipo 13/15/22/34 · raio 12.

struct HomeView: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var home: HomeModel
    @AppStorage(Pref.heroStyle, store: TestMode.defaults) private var heroStyle = HeroStyle.compact

    var body: some View {
        Group {
            switch home.phase {
            case .failed(let message):
                StateView(symbol: "wifi.exclamationmark", title: "Não foi possível carregar o Início",
                          message: message, tint: .orange) {
                    Button("Tentar novamente", systemImage: "arrow.clockwise") { browser.reload() }
                        .buttonStyle(.borderedProminent)
                }
            case .loaded where home.hero.isEmpty && home.shelves.isEmpty:
                StateView(symbol: home.loggedIn ? "sparkles.tv" : "person.crop.circle",
                          title: home.loggedIn ? L("Ainda sem recomendações") : L("Inicia sessão no YouTube"),
                          message: home.loggedIn
                              ? L("Ativa o histórico do YouTube para receberes recomendações aqui.")
                              : L("Para veres recomendações, subscrições e o que estavas a ver.")) {
                    Button(home.loggedIn ? L("Ver subscrições") : L("Iniciar sessão")) {
                        if home.loggedIn { browser.go(.subscriptions) } else { browser.signIn() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            default:
                feed
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
    }

    private var feed: some View {
        // o destaque acompanha a altura da janela: numa janela pequena não tapa o resto do Início
        GeometryReader { geo in
        ScrollViewReader { proxy in
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 40) {
                if heroStyle == .off { Color.clear.frame(height: geo.safeAreaInsets.top - 24) }   // a página passa por baixo da barra
                if home.phase == .loading {
                    if heroStyle != .off { HeroPlaceholder(height: heroStyle.height(window: geo.size.height + geo.safeAreaInsets.top, card: false)) }
                    ForEach(0..<2, id: \.self) { _ in ShelfPlaceholder() }
                } else {
                    if heroStyle != .off, !home.hero.isEmpty { HeroCarousel(home: home, style: heroStyle, windowHeight: geo.size.height + geo.safeAreaInsets.top).id("topo") }
                    if home.chips.count > 1 { ChipBar(home: home) }
                    if home.chipIndex == 0 {
                        ForEach(home.shownShelves) { shelf in
                            ShelfRow(shelf: shelf).id("fila-" + shelf.kind.rawValue)
                        }
                    } else {
                        ChipGrid(home: home)
                    }
                }
            }
            .padding(.bottom, browser.selection == nil ? 40 : 100)
        }
        .remembersScroll(key: "home", ready: home.phase == .loaded)
        .scrollIndicators(.automatic)
        // a barra de deslocamento começa por baixo da barra de cima (senão a pesquisa ficava por cima dela)
        .contentMargins(.top, geo.safeAreaInsets.top, for: .scrollIndicators)
        .ignoresSafeArea(.container, edges: .top) // o destaque passa por baixo da barra de vidro
        .onChange(of: browser.keySelection) {
            guard let id = browser.keySelection else { return }
            if home.shownHero.contains(where: { $0.id == id }) { withAnimation(.smooth) { proxy.scrollTo("topo", anchor: .top) } }
            else if let s = home.shownShelves.first(where: { $0.videos.contains { $0.id == id } }) {
                withAnimation(.smooth) { proxy.scrollTo("fila-" + s.kind.rawValue, anchor: .center) }
            }
        }
        }
        }
    }
}
