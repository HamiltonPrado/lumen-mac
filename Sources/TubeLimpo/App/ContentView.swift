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
    @StateObject var suggest = SearchSuggestModel()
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
            let s = StageLayout(browser, size: geo.size, theaterOn: theaterOn)
            let top = geo.safeAreaInsets.top
            stage(s, origin: geo.frame(in: .global).origin)
                .overlay(alignment: .top) { topNotices(s, top: top) }
                .overlay(alignment: .bottom) { bottomBar(s) }
                .overlay(alignment: .top) {
                    // zonas vazias da barra de cima: duplo clique amplia, arrastar move a janela
                    if top > 0 { TitlebarBand().frame(height: top).ignoresSafeArea(.container, edges: .top) }
                }
                .overlay(alignment: .top) { toast(top: top) }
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
        .searchSuggestions { searchSuggestionList }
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
        .overlay { dropHint }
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
}
