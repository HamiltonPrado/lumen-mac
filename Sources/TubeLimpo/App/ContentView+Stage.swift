import SwiftUI

/// As medidas do ecrã principal para o que está à vista: página, vídeo, Shorts, mini-leitor ou ecrã inteiro.
@MainActor
struct StageLayout {
    let size: CGSize
    let mini: Bool
    let light: Bool              // ecrã do vídeo
    let fs: Bool                 // vídeo em ecrã inteiro
    let theater: Bool
    let shortsUI: Bool
    let layout: LightLayout
    let chatWidth: CGFloat       // em ecrã inteiro, por cima do vídeo
    let shortSize: CGSize
    let miniMax: CGFloat
    let miniW: CGFloat
    let next: [Video]
    let afterQueue: [Video]

    init(_ browser: Browser, size: CGSize, theaterOn: Bool) {
        self.size = size
        mini = browser.miniPlayer && browser.lightVideo != nil
        light = browser.lightVideo != nil && !mini
        fs = light && browser.playerFullscreen
        theater = (theaterOn || TestMode.flag("THEATER")) && !browser.shortsMode
        shortsUI = light && !fs && browser.shortsMode
        layout = LightLayout(size: size, fullscreen: fs, theater: theater)
        chatWidth = min(LightLayout.sideWidth, size.width * 0.4)
        shortSize = ShortsLayout.playerSize(in: size)
        miniMax = max(MiniPlayerOverlay.minWidth, min(720, size.width * 0.55, (size.height - 120) * 16 / 9))
        miniW = min(browser.miniWidth, miniMax)
        next = browser.lightVideo.map { browser.upNext(excluding: $0.id) } ?? []
        afterQueue = browser.lightVideo.map { browser.upNextAfterQueue(excluding: $0.id) } ?? []
    }

    /// Tamanho do leitor; nil = ocupa o que houver. Em ecrã inteiro não se fixa: o tamanho calculado
    /// não contava com a barra escondida e deixava uma faixa em baixo.
    var playerWidth: CGFloat? { mini ? miniW : shortsUI ? shortSize.width : light && !fs ? layout.playerWidth : nil }
    var playerHeight: CGFloat? { mini ? miniW * 9 / 16 : shortsUI ? shortSize.height : light && !fs ? layout.playerHeight : nil }
}

/// O palco: o leitor, o que fica por baixo e ao lado dele, e as páginas por cima.
/// São funções e não vistas à parte para a WebView ficar sempre no mesmo sítio da hierarquia (senão o vídeo recarregava).
extension ContentView {
    /// Tudo o que enche a janela, por camadas
    func stage(_ s: StageLayout, origin: CGPoint) -> some View {
        ZStack(alignment: .top) {
            // Uma só WebView, sempre no mesmo sítio da hierarquia: no ecrã de vídeo encolhe para
            // o tamanho do leitor (com os controlos da app por cima); nas páginas do YouTube ocupa tudo.
            HStack(alignment: .top, spacing: s.fs ? 0 : 24) {
                VStack(alignment: .leading, spacing: 0) {
                    player(s)
                    belowPlayer(s)
                }
                sideColumn(s)
            }
            .padding(.horizontal, s.light && !s.fs ? 32 : (s.mini ? 24 : 0))
            .padding(.vertical, s.mini ? 24 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: s.mini ? browser.miniCorner : .top)
            .accessibilityHidden(browser.musicShown)   // tapado pelo modo música
            .zIndex(s.mini ? 2 : 0)   // o mini-leitor fica por cima do Início e das páginas
            .animation(CardFlight.shared.flight == nil ? .smooth(duration: 0.3) : nil, value: s.light)   // a imagem precisa do sítio final logo
            .animation(.smooth(duration: 0.3), value: s.fs)
            .animation(.smooth(duration: 0.35), value: s.mini)
            .animation(.smooth(duration: 0.3), value: s.shortsUI)

            if browser.shortsMode, !browser.nativeVisible { ShortsLoading(shorts: browser.shorts, size: s.size).zIndex(1) }

            if s.light, browser.musicShown, let v = browser.lightVideo {
                MusicModeView(player: browser.player, actions: browser.actions, video: v, size: s.size)
                    .transition(.opacity)
                    .zIndex(1)
            }

            // mudar de separador: a página nova sobe ligeiramente e aparece; a antiga só desvanece
            pages

            CardFlightLayer(origin: origin).zIndex(3)
        }
    }

    /// A WebView com os controlos da app por cima: leitor, Shorts, mini-leitor ou página do YouTube
    private func player(_ s: StageLayout) -> some View {
        WebView(webView: browser.webView)
            .id(browser.webGeneration) // troca de WKWebView quando a memória é libertada
            .frame(width: s.playerWidth, height: s.playerHeight)
            .frame(maxWidth: s.fs ? .infinity : nil, maxHeight: s.fs ? .infinity : nil)
            .allowsHitTesting(!browser.nativeVisible && !s.light && !s.mini) // leitor: os cliques são da app
            .overlay {
                if s.shortsUI { ShortsOverlay(player: browser.player, shorts: browser.shorts) }
                else if s.light { PlayerOverlay(player: browser.player, chatInset: s.fs && browser.liveChatShown ? s.chatWidth : 0) }
                else if s.mini { MiniPlayerOverlay(player: browser.player, maxWidth: s.miniMax) }
            }
            .background(.black)
            .clipShape(.rect(cornerRadius: s.mini ? 12 : (s.light && !s.fs ? 16 : 0)))
            .overlay {   // no escuro: um contorno subtil (preto sobre preto não tinha limites)
                if (s.light && !s.fs) || s.mini {
                    RoundedRectangle(cornerRadius: s.mini ? 12 : 16).strokeBorder(Color.playerEdge, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .shadow(color: .black.opacity(s.mini ? 0.45 : (s.shortsUI ? 0.28 : s.light && !s.fs ? 0.6 : 0)), radius: s.mini ? 24 : 30, y: s.mini ? 10 : 16)
            .modifier(HiddenInFlight())
            .onGeometryChange(for: CGRect.self) { s.light && !s.fs && !s.shortsUI ? $0.frame(in: .global) : .zero } action: { CardFlight.shared.playerMoved($0) }
            .padding(.top, s.light && !s.fs ? 16 : 0)
            .ignoresSafeArea(.container, edges: s.fs ? .all : ((s.light || s.mini) ? [] : .top))
            .opacity(browser.nativeVisible && !s.mini ? 0 : 1)
            .offset(s.mini ? browser.miniDrag : .zero)
            .scaleEffect(s.mini && browser.miniDrag != .zero ? 1.03 : 1)   // "levanta" ao arrastar
            .animation(.smooth(duration: 0.2), value: browser.miniDrag == .zero)
    }

    /// Informação e comentários, por baixo do vídeo
    @ViewBuilder private func belowPlayer(_ s: StageLayout) -> some View {
        if s.light, let v = browser.lightVideo, !s.fs, !browser.shortsMode {
            // o vídeo fica fixo; informação e comentários deslizam por baixo dele
            ScrollViewReader { proxy in
            ScrollView(.vertical) {
                WatchBelowPlayer(video: v, upNext: s.next, afterQueue: s.afterQueue, width: s.layout.playerWidth,
                                 showUpNextRow: s.layout.showUpNextRow, sideColumnShown: s.layout.wide, theater: s.theater)
                    .frame(width: s.layout.playerWidth, alignment: .leading)
                    .padding(.bottom, 40)
                    .frame(maxWidth: .infinity, alignment: .leading)   // alinhado com o vídeo (ficava 8 pt para a direita)
            }
            .onChange(of: browser.belowScrollTarget) {
                guard let t = browser.belowScrollTarget else { return }
                browser.belowScrollTarget = nil
                withAnimation(.smooth(duration: 0.35)) { proxy.scrollTo(t, anchor: .top) }
            }
            }
            .scrollIndicators(.automatic)
            .frame(width: s.layout.playerWidth + 16)
            .padding(.trailing, -16)   // a barra de deslizar fica no intervalo, sem empurrar a coluna do lado
            .transition(.opacity)
        }
    }

    /// À direita do vídeo: painel dos Shorts, chat, Mix ou A seguir
    @ViewBuilder private func sideColumn(_ s: StageLayout) -> some View {
        if s.shortsUI, let v = browser.lightVideo {
            ShortsSidePanel(shorts: browser.shorts, video: v, height: s.shortSize.height, width: ShortsLayout.panelWidth(in: s.size))
                .transition(.opacity)
        } else if s.light && (s.layout.wide || s.fs) && browser.liveChatShown, let v = browser.lightVideo {
            // o mesmo sítio na janela e em ecrã inteiro: o chat não recarrega ao mudar (só no tema claro)
            LiveChatColumn(videoId: v.id, replay: browser.isLiveNow ? nil : browser.chatReplay, width: s.fs ? s.chatWidth : LightLayout.sideWidth,
                           height: s.fs ? s.size.height * 0.7 : nil, fullscreen: s.fs)
                .padding(.top, s.fs ? 0 : 16)
                .padding(.leading, s.fs ? -s.chatWidth : 0)   // não ocupa espaço: flutua sobre o vídeo
                .transition(.opacity)
        } else if s.light && s.layout.wide && !s.fs && browser.inMix {
            // Mix: todas as músicas, a atual destacada
            UpNextColumn(videos: browser.queue, title: browser.queueTitle.isEmpty ? "Mix" : browser.queueTitle,
                         subtitle: browser.mixSubtitle,
                         currentID: browser.lightVideo?.id, queued: browser.userQueue)
                .padding(.top, 16)
                .transition(.opacity)
        } else if s.light && s.layout.wide && !s.fs && !s.next.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if browser.hasChat {   // chat escondido: botão para o voltar a mostrar
                    Button(browser.isLiveNow ? L("Mostrar chat em direto") : L("Mostrar o chat"), systemImage: "bubble.left.and.bubble.right") { browser.setLiveChatVisible(true) }
                        .buttonStyle(.bordered)
                        .padding(.horizontal, 8)
                }
                UpNextColumn(videos: s.afterQueue, queued: browser.userQueue)
            }
            .padding(.top, 16)
            .transition(.opacity)
        } else if s.light && s.layout.wide && !s.fs {
            // a coluna ainda não chegou: guarda-se o lugar, senão o vídeo começava ao centro e saltava para o lado
            Color.clear.frame(width: LightLayout.sideWidth, height: 1)
        }
    }

    /// Início e páginas nativas
    private var pages: some View {
        Group {
            if browser.showingHome {
                HomeView(home: browser.home)
                    .transition(Self.pageTransition)
            } else if let page = browser.nativePage {
                NativePageView(page: page, model: browser.pages)
                    .id(page.key)
                    .transition(Self.pageTransition)
            }
        }
        .animation(.smooth(duration: 0.28), value: browser.showingHome)
        .animation(.smooth(duration: 0.28), value: browser.nativePage?.key)
        .zIndex(1)
    }
}
