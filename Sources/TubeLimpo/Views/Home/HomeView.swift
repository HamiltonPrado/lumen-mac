import SwiftUI

// Início nativo ao estilo da app TV: destaque grande + filas horizontais.
// Escala: espaçamento 8/12/16/24/40 · tipo 13/15/22/34 · raio 12.

struct HomeView: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var home: HomeModel

    var body: some View {
        Group {
            switch home.phase {
            case .failed(let message):
                ContentUnavailableView {
                    Label("Não foi possível carregar o Início", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Tentar novamente") { browser.reload() }
                        .buttonStyle(.borderedProminent)
                }
            case .loaded where home.hero.isEmpty && home.shelves.isEmpty:
                ContentUnavailableView {
                    Label(home.loggedIn ? "Ainda sem recomendações" : "Inicia sessão no YouTube",
                          systemImage: home.loggedIn ? "sparkles.tv" : "person.crop.circle")
                } description: {
                    Text(home.loggedIn
                         ? "Ativa o histórico do YouTube para receberes recomendações aqui."
                         : "Para veres recomendações, subscrições e o que estavas a ver.")
                } actions: {
                    Button(home.loggedIn ? "Ver subscrições" : "Iniciar sessão") {
                        browser.go(home.loggedIn ? .subscriptions : .you)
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
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 40) {
                if home.phase == .loading {
                    HeroPlaceholder(height: HeroCarousel.height(for: geo.size.height + geo.safeAreaInsets.top, card: false))
                    ForEach(0..<2, id: \.self) { _ in ShelfPlaceholder() }
                } else {
                    if !home.hero.isEmpty { HeroCarousel(home: home, windowHeight: geo.size.height + geo.safeAreaInsets.top) }
                    if home.chips.count > 1 { ChipBar(home: home) }
                    if home.chipIndex == 0 {
                        ForEach(home.shelves) { shelf in
                            ShelfRow(shelf: shelf)
                        }
                    } else {
                        ChipGrid(home: home)
                    }
                }
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.automatic)
        .ignoresSafeArea(.container, edges: .top) // o destaque passa por baixo da barra de vidro
        }
    }
}

// MARK: - Destaque

private struct HeroCarousel: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var home: HomeModel
    /// Altura da janela: o destaque ocupa cerca de 60% dela (entre um mínimo e o tamanho cheio)
    var windowHeight: CGFloat = 880
    @Environment(\.colorScheme) private var scheme
    /// No claro o destaque é um cartão com margens; no escuro ocupa a largura toda (app TV).
    private var card: Bool { scheme == .light }

    static func height(for window: CGFloat, card: Bool) -> CGFloat {
        let full: CGFloat = card ? 480 : 560
        return min(full, max(card ? 240 : 280, window * (card ? 0.52 : 0.6)))
    }
    private var heroHeight: CGFloat { Self.height(for: windowHeight, card: card) }
    /// Destaque baixo (janelas pequenas): letra e margens mais pequenas
    private var compact: Bool { heroHeight < 420 }

    var body: some View {
        GeometryReader { geo in
            let video = home.currentHero
            ZStack(alignment: .bottomLeading) {
                if let video {
                    RemoteImage(urls: [video.heroImage, video.heroFallback], maxPixel: 1920)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .id(video.id)
                        .transition(.opacity)
                }
                // legibilidade: escurece por baixo e à esquerda, onde está o texto
                LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.9), .black],
                               startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .leading, endPoint: .center)

                if let video {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(video.channel.uppercased())
                            .font(.system(size: 13, weight: .semibold))
                            .tracking(1)
                            .foregroundStyle(.white.opacity(0.75))
                        Text(video.title)
                            .font(.system(size: compact ? 24 : 34, weight: .bold))
                            .tracking(compact ? -0.4 : -0.7)
                            .lineLimit(2)
                            .foregroundStyle(.white)
                            .frame(maxWidth: 640, alignment: .leading)
                        if !video.meta.isEmpty || video.badge != nil {
                            Text([video.badge, video.meta.isEmpty ? nil : video.meta].compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 15))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        Button {
                            browser.open(video)
                        } label: {
                            Label("Ver", systemImage: "play.fill")
                        }
                        .buttonStyle(PlayButtonStyle())
                        .keyboardShortcut(.defaultAction)
                        .padding(.top, 8)
                    }
                    .id("t-" + video.id)
                    .transition(.opacity.combined(with: .offset(y: 8)))
                    .padding(.leading, compact ? 24 : 40)
                    .padding(.bottom, compact ? 20 : 40)
                }

                // indicador de página + setas + pausa (só com mais de um destaque)
                if home.hero.count > 1 {
                HStack(spacing: 16) {
                    Spacer()
                    Button { home.userPaused.toggle() } label: {
                        Image(systemName: home.userPaused || home.autoPaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(HeroArrowStyle())
                    .help(home.userPaused || home.autoPaused ? "Retomar a passagem automática" : "Pausar a passagem automática")
                    .accessibilityLabel(home.userPaused || home.autoPaused ? "Retomar destaques" : "Pausar destaques")
                    Button { home.showHero(home.heroIndex - 1) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(HeroArrowStyle())
                        .help("Anterior")
                        .accessibilityLabel("Destaque anterior")
                    HStack(spacing: 8) {
                        ForEach(home.hero.indices, id: \.self) { i in
                            Capsule()
                                .fill(.white.opacity(i == home.heroIndex ? 1 : 0.35))
                                .frame(width: i == home.heroIndex ? 20 : 8, height: 8)
                                .onTapGesture { home.showHero(i) }
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Destaque \(home.heroIndex + 1) de \(home.hero.count)")
                    Button { home.showHero(home.heroIndex + 1) } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(HeroArrowStyle())
                        .help("Seguinte")
                        .accessibilityLabel("Destaque seguinte")
                }
                .padding(.trailing, compact ? 24 : 40)
                .padding(.bottom, compact ? 24 : 44)
                .animation(.smooth(duration: 0.3), value: home.heroIndex)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { if let video { browser.open(video) } }
        }
        .frame(height: heroHeight)
        .animation(.smooth(duration: 0.2), value: compact)
        .clipShape(.rect(cornerRadius: card ? 20 : 0))
        .shadow(color: .black.opacity(card ? 0.18 : 0), radius: 24, y: 12)
        .padding(.horizontal, card ? 24 : 0)
        .padding(.top, card ? 64 : 0)
        .onHover { home.heroPaused = $0 }
    }
}

/// Botão principal do destaque: cápsula branca com texto preto (como na app TV),
/// igual com a janela ativa ou inativa.
struct PlayButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(.white.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

struct HeroArrowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(.white.opacity(configuration.isPressed ? 0.3 : 0.15), in: Circle())
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Filas

final class ShelfScroll: ObservableObject {
    @Published var visible: [String] = []
}

struct ShelfRow: View {
    @EnvironmentObject var browser: Browser
    let shelf: Shelf
    @StateObject private var scroll = ShelfScroll()

    private var cardWidth: CGFloat { shelf.kind == .continueWatching ? 360 : 300 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(shelf.title)
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.4)
                Spacer()
                Button("Ver tudo") { browser.openPath(shelf.seeAllPath) }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 40)

            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 24) {
                        ForEach(shelf.videos) { v in
                            VideoCard(video: v, width: cardWidth).id(v.id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 40)
                    .padding(.vertical, 12) // espaço para a elevação ao passar o rato
                }
                .scrollIndicators(.never) // nunca, mesmo com "Mostrar barras de deslocamento: Sempre"
                .scrollTargetBehavior(.viewAligned)
                .onScrollTargetVisibilityChange(idType: String.self) { scroll.visible = $0 }
                .overlay(alignment: .leading) { pageButton(proxy, forward: false) }
                .overlay(alignment: .trailing) { pageButton(proxy, forward: true) }
            }
        }
    }

    /// Setas para quem usa rato (sem scroll horizontal): avança uma "página" de cartões.
    @ViewBuilder
    private func pageButton(_ proxy: ScrollViewProxy, forward: Bool) -> some View {
        let ids = shelf.videos.map(\.id)
        let firstIdx = scroll.visible.compactMap { ids.firstIndex(of: $0) }.min() ?? 0
        let lastIdx = scroll.visible.compactMap { ids.firstIndex(of: $0) }.max() ?? 0
        let canMove = forward ? lastIdx < ids.count - 1 : firstIdx > 0
        if canMove {
            Button {
                let page = max(1, lastIdx - firstIdx)
                let target = forward ? min(ids.count - 1, firstIdx + page) : max(0, firstIdx - page)
                withAnimation(.smooth(duration: 0.45)) { proxy.scrollTo(ids[target], anchor: .leading) }
            } label: {
                Image(systemName: forward ? "chevron.right" : "chevron.left")
            }
            .buttonStyle(HeroArrowStyle())
            .padding(.horizontal, 8)
            .padding(.bottom, 64)
            .help(forward ? "Mais" : "Anteriores")
        }
    }
}

// MARK: - Cartão de vídeo

final class HoverState: ObservableObject { @Published var on = false }

struct VideoCard: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    /// nil = ocupa a largura da coluna da grelha
    let width: CGFloat?
    @StateObject private var hover = HoverState()

    var body: some View {
        Button { browser.open(video) } label: {
            VStack(alignment: .leading, spacing: 12) {
                thumbnail
                HStack(alignment: .top, spacing: 8) {
                    if let avatar = video.avatar {
                        RemoteImage(urls: [avatar], maxPixel: 64)
                            .frame(width: 28, height: 28)
                            .clipShape(Circle())
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(video.title)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(2, reservesSpace: true)
                            .foregroundStyle(.primary)
                        if !video.channel.isEmpty {
                            Text(video.channel)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if !video.meta.isEmpty {
                            Text(video.meta)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    VideoMoreButton(video: video, visible: hover.on)
                        .padding(.top, -4)
                }
            }
            .frame(width: width, alignment: .leading)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .onHover { h in withAnimation(.smooth(duration: 0.3)) { hover.on = h } }
        .contextMenu { VideoMenuItems(video: video) }
        .help(video.title)
    }

    private var thumbnail: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(width: width)
            .overlay {
                RemoteImage(urls: [video.thumbnail ?? Video.fallbackThumb(video.id)], maxPixel: Int((width ?? 360) * 2))
            }
            .overlay(alignment: .bottomTrailing) {
                if let badge = video.badge {
                    Text(badge)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(badge == "EM DIRETO" ? Color.red : Color.black.opacity(0.7),
                                    in: .rect(cornerRadius: 6))
                        .padding(8)
                }
            }
            .overlay(alignment: .bottom) {
                if let p = video.progress ?? ResumeStore.fraction(video.id), p > 0.01 {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.3))
                            Capsule().fill(.white).frame(width: g.size.width * min(p, 1))
                        }
                    }
                    .frame(height: 4)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .shadow(color: .black.opacity(hover.on ? 0.55 : 0), radius: 20, y: 12)
            .scaleEffect(hover.on ? 1.04 : 1, anchor: .center)
    }
}

struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Esqueletos de carregamento

private struct HeroPlaceholder: View {
    var height: CGFloat = 560
    var body: some View {
        Rectangle().fill(.primary.opacity(0.04)).frame(height: height)
    }
}

private struct ShelfPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.08)).frame(width: 200, height: 22)
            HStack(spacing: 24) {
                ForEach(0..<5, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 12) {
                        RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.06)).frame(width: 300, height: 169)
                        RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: 240, height: 15)
                        RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.04)).frame(width: 140, height: 13)
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .padding(.horizontal, 40)
    }
}


// MARK: - Categorias

/// Fila de categorias do YouTube (Todos, Música, Jogos…) por baixo do destaque.
private struct ChipBar: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var home: HomeModel

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(home.chips.indices, id: \.self) { i in
                    let selected = i == home.chipIndex
                    Button {
                        home.selectChip(i, store: browser.webView.configuration.websiteDataStore)
                    } label: {
                        Text(home.chips[i].title)
                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.appBackground : Color.primary)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(selected ? Color.primary : Color.primary.opacity(0.08), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(CardPressStyle())
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.never) // nunca, mesmo com "Mostrar barras de deslocamento: Sempre"
        // desvanece nas pontas: percebe-se que há mais categorias para o lado
        .mask(
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                   .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        )
    }
}

/// Vídeos da categoria escolhida, em grelha.
private struct ChipGrid: View {
    @ObservedObject var home: HomeModel
    private let columns = [GridItem(.adaptive(minimum: 260, maximum: 400), spacing: 24, alignment: .top)]

    var body: some View {
        Group {
            if home.chipLoading {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                    ForEach(0..<8, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 12) {
                            RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.06)).aspectRatio(16 / 9, contentMode: .fit)
                            RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: 200, height: 15)
                        }
                    }
                }
            } else if home.chipVideos.isEmpty {
                ContentUnavailableView("Sem vídeos nesta categoria", systemImage: "square.grid.2x2",
                                       description: Text("Experimenta outra categoria."))
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                    ForEach(home.chipVideos) { VideoCard(video: $0, width: nil) }
                }
            }
        }
        .padding(.horizontal, 40)
    }
}
