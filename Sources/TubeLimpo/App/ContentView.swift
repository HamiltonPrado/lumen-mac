import CoreSpotlight
import SwiftUI
import WebKit

struct ContentView: View {
    /// Com "Reduzir movimento" ligado no Mac, as páginas só aparecem, sem deslizar
    static var pageTransition: AnyTransition {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 10)).combined(with: .scale(scale: 0.995, anchor: .top)),
            removal: .opacity)
    }

    @EnvironmentObject var browser: Browser
    @ObservedObject private var whatsNew = WhatsNew.shared
    @StateObject private var suggest = SearchSuggestModel()
    @AppStorage(Pref.sidebar, store: TestMode.defaults) private var sidebarOn = false
    @AppStorage(Pref.theater, store: TestMode.defaults) private var theaterOn = false

    /// A barra lateral sai do caminho no ecrã de vídeo (o vídeo fica o maior possível)
    private var showSidebar: Bool { (sidebarOn || TestMode.flag("SIDEBAR")) && (browser.lightVideo == nil || browser.miniPlayer) }

    var body: some View {
        HStack(spacing: 0) {
        if showSidebar {
            LibrarySidebar()
                .transition(.move(edge: .leading).combined(with: .opacity))
            Divider()
        }
        GeometryReader { geo in
            let mini = browser.miniPlayer && browser.lightVideo != nil
            let light = browser.lightVideo != nil && !mini
            let fs = light && browser.playerFullscreen
            let theater = (theaterOn || TestMode.flag("THEATER")) && !browser.shortsMode
            let layout = LightLayout(size: geo.size, fullscreen: fs, theater: theater)
            let chatWidth = min(LightLayout.sideWidth, geo.size.width * 0.4)   // em ecrã inteiro, por cima do vídeo
            let shortsUI = light && !fs && browser.shortsMode
            let shortSize = ShortsLayout.playerSize(in: geo.size)
            let miniMax = max(MiniPlayerOverlay.minWidth, min(720, geo.size.width * 0.55, (geo.size.height - 120) * 16 / 9))
            let miniW = min(browser.miniWidth, miniMax)
            let next = browser.lightVideo.map { browser.upNext(excluding: $0.id) } ?? []
            let afterQueue = browser.lightVideo.map { browser.upNextAfterQueue(excluding: $0.id) } ?? []
            ZStack(alignment: .top) {
                // Uma só WebView, sempre no mesmo sítio da hierarquia: no ecrã de vídeo encolhe para
                // o tamanho do leitor (com os controlos da app por cima); nas páginas do YouTube ocupa tudo.
                HStack(alignment: .top, spacing: fs ? 0 : 24) {
                    VStack(alignment: .leading, spacing: 0) {
                        WebView(webView: browser.webView)
                            .id(browser.webGeneration) // troca de WKWebView quando a memória é libertada
                            // ecrã inteiro: sem tamanho fixo — ocupa o ecrã todo (o tamanho calculado
                            // não contava com a barra escondida e deixava uma faixa em baixo)
                            .frame(width: mini ? miniW : (shortsUI ? shortSize.width : (light && !fs ? layout.playerWidth : nil)),
                                   height: mini ? miniW * 9 / 16 : (shortsUI ? shortSize.height : (light && !fs ? layout.playerHeight : nil)))
                            .frame(maxWidth: fs ? .infinity : nil, maxHeight: fs ? .infinity : nil)
                            .allowsHitTesting(!browser.nativeVisible && !light && !mini) // leitor: os cliques são da app
                            .overlay {
                                if shortsUI { ShortsOverlay(player: browser.player, shorts: browser.shorts) }
                                else if light { PlayerOverlay(player: browser.player, chatInset: fs && browser.liveChatShown ? chatWidth : 0) }
                                else if mini { MiniPlayerOverlay(player: browser.player, maxWidth: miniMax) }
                            }
                            .background(.black)
                            .clipShape(.rect(cornerRadius: mini ? 12 : (light && !fs ? 16 : 0)))
                            .overlay {   // no escuro: um contorno subtil (preto sobre preto não tinha limites)
                                if (light && !fs) || mini {
                                    RoundedRectangle(cornerRadius: mini ? 12 : 16).strokeBorder(Color.playerEdge, lineWidth: 1)
                                        .allowsHitTesting(false)
                                }
                            }
                            .shadow(color: .black.opacity(mini ? 0.45 : (shortsUI ? 0.28 : light && !fs ? 0.6 : 0)), radius: mini ? 24 : 30, y: mini ? 10 : 16)
                            .modifier(HiddenInFlight())
                            .onGeometryChange(for: CGRect.self) { light && !fs && !shortsUI ? $0.frame(in: .global) : .zero } action: { CardFlight.shared.playerMoved($0) }
                            .padding(.top, light && !fs ? 16 : 0)
                            .ignoresSafeArea(.container, edges: fs ? .all : ((light || mini) ? [] : .top))
                            .opacity(browser.nativeVisible && !mini ? 0 : 1)
                            .offset(mini ? browser.miniDrag : .zero)
                            .scaleEffect(mini && browser.miniDrag != .zero ? 1.03 : 1)   // "levanta" ao arrastar
                            .animation(.smooth(duration: 0.2), value: browser.miniDrag == .zero)
                        if light, let v = browser.lightVideo, !fs, !browser.shortsMode {
                            // o vídeo fica fixo; informação e comentários deslizam por baixo dele
                            ScrollViewReader { proxy in
                            ScrollView(.vertical) {
                                WatchBelowPlayer(video: v, upNext: next, afterQueue: afterQueue, width: layout.playerWidth,
                                                 showUpNextRow: layout.showUpNextRow, sideColumnShown: layout.wide, theater: theater)
                                    .frame(width: layout.playerWidth, alignment: .leading)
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
                            .frame(width: layout.playerWidth + 16)
                            .padding(.trailing, -16)   // a barra de deslizar fica no intervalo, sem empurrar a coluna do lado
                            .transition(.opacity)
                        }
                    }
                    if shortsUI, let v = browser.lightVideo {
                        ShortsSidePanel(shorts: browser.shorts, video: v, height: shortSize.height, width: ShortsLayout.panelWidth(in: geo.size))
                            .transition(.opacity)
                    } else if light && (layout.wide || fs) && browser.liveChatShown, let v = browser.lightVideo {
                        // o mesmo sítio na janela e em ecrã inteiro: o chat não recarrega ao mudar (só no tema claro)
                        LiveChatColumn(videoId: v.id, replay: browser.isLiveNow ? nil : browser.chatReplay, width: fs ? chatWidth : LightLayout.sideWidth,
                                       height: fs ? geo.size.height * 0.7 : nil, fullscreen: fs)
                            .padding(.top, fs ? 0 : 16)
                            .padding(.leading, fs ? -chatWidth : 0)   // não ocupa espaço: flutua sobre o vídeo
                            .transition(.opacity)
                    } else if light && layout.wide && !fs && browser.inMix {
                        // Mix: todas as músicas, a atual destacada
                        UpNextColumn(videos: browser.queue, title: browser.queueTitle.isEmpty ? "Mix" : browser.queueTitle,
                                     subtitle: browser.mixSubtitle,
                                     currentID: browser.lightVideo?.id, queued: browser.userQueue)
                            .padding(.top, 16)
                            .transition(.opacity)
                    } else if light && layout.wide && !fs && !next.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            if browser.hasChat {   // chat escondido: botão para o voltar a mostrar
                                Button(browser.isLiveNow ? L("Mostrar chat em direto") : L("Mostrar o chat"), systemImage: "bubble.left.and.bubble.right") { browser.setLiveChatVisible(true) }
                                    .buttonStyle(.bordered)
                                    .padding(.horizontal, 8)
                            }
                            UpNextColumn(videos: afterQueue, queued: browser.userQueue)
                        }
                        .padding(.top, 16)
                        .transition(.opacity)
                    } else if light && layout.wide && !fs {
                        // a coluna ainda não chegou: guarda-se o lugar, senão o vídeo começava ao centro e saltava para o lado
                        Color.clear.frame(width: LightLayout.sideWidth, height: 1)
                    }
                }
                .padding(.horizontal, light && !fs ? 32 : (mini ? 24 : 0))
                .padding(.vertical, mini ? 24 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: mini ? browser.miniCorner : .top)
                .accessibilityHidden(browser.musicShown)   // tapado pelo modo música
                .zIndex(mini ? 2 : 0)   // o mini-leitor fica por cima do Início e das páginas
                .animation(CardFlight.shared.flight == nil ? .smooth(duration: 0.3) : nil, value: light)   // a imagem precisa do sítio final logo
                .animation(.smooth(duration: 0.3), value: fs)
                .animation(.smooth(duration: 0.35), value: mini)
                .animation(.smooth(duration: 0.3), value: shortsUI)

                if browser.shortsMode, !browser.nativeVisible { ShortsLoading(shorts: browser.shorts, size: geo.size).zIndex(1) }

                if light, browser.musicShown, let v = browser.lightVideo {
                    MusicModeView(player: browser.player, actions: browser.actions, video: v, size: geo.size)
                        .transition(.opacity)
                        .zIndex(1)
                }

                // mudar de separador: a página nova sobe ligeiramente e aparece; a antiga só desvanece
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

                CardFlightLayer(origin: geo.frame(in: .global).origin).zIndex(3)
            }
            .overlay(alignment: .top) {
                LoadingBar(progress: browser.progress, isLoading: browser.isLoading && !browser.nativeVisible && !light)
                    .padding(.top, geo.safeAreaInsets.top)
            }
            .overlay(alignment: .top) {
                UpdateBanner(checker: UpdateChecker.shared)
                    .padding(.top, geo.safeAreaInsets.top + 12)
            }
            .overlay(alignment: .top) {
                if browser.offline {
                    OfflineBanner(watching: browser.lightVideo != nil && !browser.isCastingYouTube)
                        .padding(.top, geo.safeAreaInsets.top + 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .overlay(alignment: .top) {
                LimitNotice().padding(.top, geo.safeAreaInsets.top + 12)
            }
            .overlay(alignment: .top) {
                SecurityKeyHint()
                    .padding(.top, geo.safeAreaInsets.top + 12)
                    .animation(.smooth(duration: 0.25), value: browser.url)
            }
            .overlay(alignment: .bottom) {
                if browser.selection != nil, browser.nativeVisible {
                    // com o mini-leitor em baixo, a barra fica no espaço ao lado dele
                    let mini = browser.miniPlayer && browser.lightVideo != nil && browser.miniCorner.vertical == .bottom
                    let left = browser.miniCorner.horizontal == .leading
                    SelectionBar()
                        .frame(maxWidth: .infinity)
                        .padding(mini && left ? .leading : .trailing, mini ? miniW + 24 : 0)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if let tv = browser.castingTo, !light {
                    if !browser.showTVRemote {   // com o comando aberto em cima, seria o mesmo duas vezes
                        CastBar(tv: tv, width: geo.size.width)
                            .padding(.bottom, 24)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                } else if let s = browser.continueOffer, browser.showingHome, browser.lightVideo == nil {
                    ContinueBar(saved: s)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if !browser.userQueue.isEmpty, !browser.queueBarHidden, browser.showingHome, browser.lightVideo == nil {
                    QueueBar()
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .overlay(alignment: .top) {
                // zonas vazias da barra de cima: duplo clique amplia, arrastar move a janela
                if geo.safeAreaInsets.top > 0 {
                    TitlebarBand()
                        .frame(height: geo.safeAreaInsets.top)
                        .ignoresSafeArea(.container, edges: .top)
                }
            }
            .overlay(alignment: .top) {
                if let t = browser.toast {
                    Label(t, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .glassEffect(.regular, in: .capsule)
                        .padding(.top, geo.safeAreaInsets.top + (browser.offline ? 56 : 12))   // por baixo do aviso sem rede
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
        }
        }
        .animation(.smooth(duration: 0.25), value: showSidebar)
        .background((browser.playerFullscreen && browser.lightVideo != nil && !browser.miniPlayer
                     ? Color.black : Color.appBackground)
                        .overlay {
                            VideoTintBackground(video: browser.miniPlayer || browser.playerFullscreen || browser.shortsMode || browser.nativeVisible
                                                ? nil : browser.lightVideo)
                        }
                        .gesture(WindowDragGesture())   // o fundo vazio (à volta do vídeo) também arrasta a janela
                        .allowsWindowActivationEvents(true)
                        .ignoresSafeArea())   // ecrã inteiro: fundo preto
        .background(WindowReader { w in
            WindowMemory.attach(w)
            browser.hookMinimizeButton(w)
            BackgroundLaunch.shared?.current = w
        })
        .navigationTitle(browser.title)           // continua no menu Janela / Mission Control
        .toolbar(removing: .title)                // mas não repete o separador na barra
        .toolbar { Toolbar() }
        // uma só regra para a barra (duas regras seguidas: a de baixo ganhava e a barra ficava no ecrã inteiro)
        .toolbar(hideToolbar ? .hidden : .visible, for: .windowToolbar)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .searchable(text: $browser.query, isPresented: $browser.focusSearch,
                    placement: .toolbar,
                    prompt: "Pesquisar")
        .searchSuggestions {
            if !suggest.personal.isEmpty {
                Section("Do teu histórico") {
                    ForEach(suggest.personal) { v in SuggestVideoRow(video: v) { pick(video: v) } }
                }
            }
            if !suggest.recents.isEmpty {
                Section("Pesquisas recentes") {
                    ForEach(suggest.recents, id: \.self) { t in
                        Button { pick(text: t) } label: { Label(t, systemImage: "clock.arrow.circlepath") }
                    }
                }
            }
            if !suggest.videos.isEmpty {
                Section("Vídeos") {
                    ForEach(suggest.videos) { v in SuggestVideoRow(video: v) { pick(video: v) } }
                }
            }
            if !suggest.texts.isEmpty {
                Section("Sugestões") {
                    ForEach(suggest.texts, id: \.self) { t in
                        Button { pick(text: t) } label: { Label(t, systemImage: "magnifyingglass") }
                    }
                }
            }
            if !suggest.channels.isEmpty {
                Section("Canais") {
                    ForEach(suggest.channels) { c in
                        Button {
                            suggest.clear(); browser.focusSearch = false
                            browser.openChannel(c.path, name: c.name)
                        } label: {
                            HStack(spacing: 8) {
                                Group {
                                    if let a = c.avatar { RemoteImage(urls: [a], maxPixel: 64) }
                                    else { Circle().fill(.primary.opacity(0.1)) }
                                }
                                .frame(width: 24, height: 24)
                                .clipShape(Circle())
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(c.name).lineLimit(1)
                                    Text([c.handle, c.subscribers].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if browser.showProfiles {
                ProfilePickerView().transition(.opacity)
            }
        }
        .overlay {
            if browser.couchBrowsing {
                CouchView(home: browser.home).transition(.opacity)
            }
        }
        // largar um link do YouTube em qualquer sítio da janela abre-o
        .onDrop(of: [.url, .plainText], isTargeted: $browser.dropTargeted) { browser.handleDrop($0) }
        .overlay {
            if browser.dropTargeted {
                RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor, lineWidth: 4)
                    .overlay {
                        Label("Larga para abrir", systemImage: "link")
                            .font(.system(size: 17, weight: .semibold))
                            .padding(.horizontal, 20).padding(.vertical, 12)
                            .glassEffect(.regular, in: .capsule)
                    }
                    .padding(6)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.15), value: browser.dropTargeted)
        .sheet(isPresented: $browser.showShortcuts) { ShortcutsView() }
        // depois de atualizar: o que mudou (no Início, sem interromper um vídeo)
        .sheet(isPresented: Binding(get: { whatsNew.showing && browser.showingHome && browser.lightVideo == nil && !browser.showProfiles && !browser.couchMode },
                                    set: { if !$0 { whatsNew.dismiss() } })) {
            WhatsNewSheet(model: whatsNew)
        }
        .task {
            try? await Task.sleep(for: .seconds(2))
            whatsNew.checkOnLaunch()
        }
        .onOpenURL { browser.handleLink($0) }   // lumen://… (Atalhos, Siri)
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            // resultado do Spotlight: abre o vídeo
            guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
            if let e = browser.library.entries[id] { browser.open(e.video) } else { browser.openWatch(id: id, playlistId: nil) }
        }
        .sheet(item: $browser.saveTarget) { t in
            SaveToPlaylistView(videos: t.videos).environmentObject(browser)
        }
        .onChange(of: browser.musicShown) { browser.pictureHiddenChanged() }
        .onChange(of: browser.query) { suggest.update(browser.query, library: browser.library) }
        .onChange(of: browser.focusSearch) { if browser.focusSearch { suggest.update(browser.query, library: browser.library) } }
        .onSubmit(of: .search) { suggest.clear(); browser.search(browser.query) }
    }

    /// Sem barra: vídeo em ecrã inteiro, ou o ecrã "Quem está a ver?"
    private var hideToolbar: Bool {
        browser.showProfiles || browser.couchMode || (browser.lightVideo != nil && !browser.miniPlayer && browser.playerFullscreen)
    }

    private func pick(video v: Video) {
        suggest.clear(); browser.focusSearch = false
        browser.open(v)
    }

    private func pick(text t: String) {
        suggest.clear(); browser.query = t; browser.focusSearch = false
        browser.search(t)
    }
}

