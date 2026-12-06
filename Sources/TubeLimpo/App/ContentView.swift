import CoreSpotlight
import SwiftUI
import WebKit

struct ContentView: View {
    @EnvironmentObject var browser: Browser
    @StateObject private var suggest = SearchSuggestModel()

    var body: some View {
        GeometryReader { geo in
            let mini = browser.miniPlayer && browser.lightVideo != nil
            let light = browser.lightVideo != nil && !mini
            let fs = light && browser.playerFullscreen
            let layout = LightLayout(size: geo.size, fullscreen: fs)
            let next = browser.lightVideo.map { browser.upNext(excluding: $0.id) } ?? []
            let afterQueue = browser.lightVideo.map { browser.upNextAfterQueue(excluding: $0.id) } ?? []
            ZStack(alignment: .top) {
                // Uma só WebView, sempre no mesmo sítio da hierarquia: no ecrã de vídeo encolhe para
                // o tamanho do leitor (com os controlos da app por cima); nas páginas do YouTube ocupa tudo.
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 0) {
                        WebView(webView: browser.webView)
                            .id(browser.webGeneration) // troca de WKWebView quando a memória é libertada
                            // ecrã inteiro: sem tamanho fixo — ocupa o ecrã todo (o tamanho calculado
                            // não contava com a barra escondida e deixava uma faixa em baixo)
                            .frame(width: mini ? 320 : (light && !fs ? layout.playerWidth : nil),
                                   height: mini ? 180 : (light && !fs ? layout.playerHeight : nil))
                            .frame(maxWidth: fs ? .infinity : nil, maxHeight: fs ? .infinity : nil)
                            .allowsHitTesting(!browser.nativeVisible && !light && !mini) // leitor: os cliques são da app
                            .overlay {
                                if light { PlayerOverlay(player: browser.player) }
                                else if mini { MiniPlayerOverlay(player: browser.player) }
                            }
                            .background(.black)
                            .clipShape(.rect(cornerRadius: mini ? 12 : (light && !fs ? 16 : 0)))
                            .shadow(color: .black.opacity(mini ? 0.45 : (light && !fs ? 0.6 : 0)), radius: mini ? 24 : 30, y: mini ? 10 : 16)
                            .padding(.top, light && !fs ? 16 : 0)
                            .ignoresSafeArea(.container, edges: fs ? .all : ((light || mini) ? [] : .top))
                            .opacity(browser.nativeVisible && !mini ? 0 : 1)
                            .offset(mini ? browser.miniDrag : .zero)
                        if light, let v = browser.lightVideo, !fs {
                            // o vídeo fica fixo; informação e comentários deslizam por baixo dele
                            ScrollView(.vertical) {
                                VStack(alignment: .leading, spacing: 32) {
                                    LightInfo(video: v, upNext: next, showUpNextRow: layout.showUpNextRow)
                                    // janelas estreitas: o chat do direto fica aqui, antes dos comentários
                                    if !layout.wide && browser.isLiveNow {
                                        if browser.showLiveChat {
                                            LiveChatColumn(videoId: v.id, width: nil, height: 440)
                                        } else {
                                            Button("Mostrar chat em direto", systemImage: "bubble.left.and.bubble.right") { browser.setLiveChatVisible(true) }
                                                .buttonStyle(.bordered)
                                        }
                                    }
                                    CommentsSection(model: browser.comments)
                                }
                                .frame(width: layout.playerWidth, alignment: .leading)
                                .padding(.bottom, 40)
                            }
                            .scrollIndicators(.automatic)
                            .frame(width: layout.playerWidth + 16)
                            .transition(.opacity)
                        }
                    }
                    if light && layout.wide && !fs && browser.isLiveNow && browser.showLiveChat, let v = browser.lightVideo {
                        LiveChatColumn(videoId: v.id)
                            .padding(.top, 16)
                            .transition(.opacity)
                    } else if light && layout.wide && !fs && browser.inMix {
                        // Mix: todas as músicas, a atual destacada
                        UpNextColumn(videos: browser.queue, title: browser.queueTitle.isEmpty ? "Mix" : browser.queueTitle,
                                     subtitle: L("%lld músicas · tocam por ordem", browser.queue.count),
                                     currentID: browser.lightVideo?.id, queued: browser.userQueue)
                            .padding(.top, 16)
                            .transition(.opacity)
                    } else if light && layout.wide && !fs && !next.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            if browser.isLiveNow {   // chat escondido: botão para o voltar a mostrar
                                Button("Mostrar chat em direto", systemImage: "bubble.left.and.bubble.right") { browser.setLiveChatVisible(true) }
                                    .buttonStyle(.bordered)
                                    .padding(.horizontal, 8)
                            }
                            UpNextColumn(videos: afterQueue, queued: browser.userQueue)
                        }
                        .padding(.top, 16)
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, light && !fs ? 32 : (mini ? 24 : 0))
                .padding(.vertical, mini ? 24 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: mini ? browser.miniCorner : .top)
                .zIndex(mini ? 2 : 0)   // o mini-leitor fica por cima do Início e das páginas
                .animation(.smooth(duration: 0.3), value: light)
                .animation(.smooth(duration: 0.3), value: fs)
                .animation(.smooth(duration: 0.35), value: mini)

                Group {
                    if browser.showingHome {
                        HomeView(home: browser.home)
                            .transition(.opacity)
                    } else if let page = browser.nativePage {
                        NativePageView(page: page, model: browser.pages)
                            .id(page.key)
                            .transition(.opacity)
                    }
                }
                .zIndex(1)
            }
            .overlay(alignment: .top) {
                LoadingBar(progress: browser.progress, isLoading: browser.isLoading && !browser.nativeVisible && !light)
                    .padding(.top, geo.safeAreaInsets.top)
            }
            .overlay(alignment: .top) {
                UpdateBanner(checker: UpdateChecker.shared)
                    .padding(.top, geo.safeAreaInsets.top + 12)
            }
            .overlay(alignment: .bottom) {
                if let s = browser.continueOffer, browser.showingHome, browser.lightVideo == nil {
                    ContinueBar(saved: s)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .overlay(alignment: .top) {
                if let t = browser.toast {
                    Label(t, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .glassEffect(.regular, in: .capsule)
                        .padding(.top, geo.safeAreaInsets.top + 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
        }
        .background((browser.playerFullscreen && browser.lightVideo != nil && !browser.miniPlayer
                     ? Color.black : Color.appBackground).ignoresSafeArea())   // ecrã inteiro: fundo preto
        .navigationTitle(browser.title)           // continua no menu Janela / Mission Control
        .toolbar(removing: .title)                // mas não repete o separador na barra
        .toolbar { Toolbar() }
        // uma só regra para a barra (duas regras seguidas: a de baixo ganhava e a barra ficava no ecrã inteiro)
        .toolbar(hideToolbar ? .hidden : .visible, for: .windowToolbar)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .searchable(text: $browser.query, isPresented: $browser.focusSearch,
                    placement: .toolbar, prompt: "Pesquisar")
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
        .sheet(isPresented: $browser.showShortcuts) { ShortcutsView() }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            // resultado do Spotlight: abre o vídeo
            guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
            if let e = browser.library.entries[id] { browser.open(e.video) } else { browser.openWatch(id: id, playlistId: nil) }
        }
        .sheet(item: $browser.saveTarget) { v in
            SaveToPlaylistView(video: v).environmentObject(browser)
        }
        .onChange(of: browser.query) { suggest.update(browser.query, library: browser.library) }
        .onChange(of: browser.focusSearch) { if browser.focusSearch { suggest.update(browser.query, library: browser.library) } }
        .onSubmit(of: .search) { suggest.clear(); browser.search(browser.query) }
    }

    /// Sem barra: vídeo em ecrã inteiro, ou o ecrã "Quem está a ver?"
    private var hideToolbar: Bool {
        browser.showProfiles || (browser.lightVideo != nil && !browser.miniPlayer && browser.playerFullscreen)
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

// MARK: - Barra de ferramentas (Liquid Glass)

private struct Toolbar: ToolbarContent {
    @EnvironmentObject var browser: Browser
    @AppStorage(Pref.appearance) private var appearance = Appearance.system.rawValue

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button("Voltar", systemImage: "chevron.left") { browser.goBack() }
                .disabled(!browser.backEnabled)
                .help("Voltar (⌘[)")
            Button("Avançar", systemImage: "chevron.right") { browser.goForward() }
                .disabled(!browser.forwardEnabled)
                .help("Avançar (⌘])")
        }

        // Separadores ao centro: onde estou e para onde posso ir
        ToolbarItem(placement: .principal) {
            Picker("Secção", selection: Binding(
                get: { () -> Destination? in
                    if browser.showingHome { return Destination.home }
                    if let p = browser.nativePage { return p.tab }
                    return browser.lightVideo == nil ? Destination.matching(browser.url)?.tab : nil
                },
                set: { (t: Destination?) in if let t { browser.go(t) } }
            )) {
                ForEach(Destination.tabs) { d in
                    Text(d.title).tag(Optional(d))
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }

        // Explorar fica junto dos separadores: também é "para onde ir"
        ToolbarItem(placement: .principal) {
            Menu {
                ForEach(Destination.allCases.filter { $0.group == .explore }) { d in
                    Button(d.title, systemImage: d.symbol) { browser.go(d) }
                }
            } label: {
                Label("Explorar", systemImage: "safari")
            }
            .menuIndicator(.hidden)
            .help("Explorar: Música, Jogos, Notícias, Desporto")
        }

        // Ferramentas: tema (botão próprio), proteção e o resto no "Mais"
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Picker("Tema", selection: $appearance) {
                    ForEach(Appearance.allCases) { a in
                        Label(a.title, systemImage: a.symbol).tag(a.rawValue)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Tema", systemImage: (Appearance(rawValue: appearance) ?? .system).symbol)
                    .contentTransition(.symbolEffect(.replace))
            }
            .menuIndicator(.hidden)
            .help("Tema: \((Appearance(rawValue: appearance) ?? .system).title)")

            Button {
                browser.showProtection.toggle()
            } label: {
                Label("Proteção", systemImage: "checkmark.shield")
                    .symbolEffect(.bounce, value: browser.adsRemoved)
            }
            .help(Browser.adsText(browser.adsRemoved))
            .popover(isPresented: $browser.showProtection, arrowEdge: .bottom) {
                ProtectionPopover()
                    .environmentObject(browser)
            }

            Menu {
                Section("Conta") {
                    ForEach(browser.accounts) { a in
                        Toggle(isOn: Binding(get: { a.id == browser.activeAccountId },
                                             set: { if $0 { browser.switchAccount(to: a.id) } })) {
                            Text(a.handle.isEmpty ? a.name : "\(a.name) · \(a.handle)")
                        }
                    }
                    if browser.accounts.count >= 2 {
                        Button("Mudar de perfil…", systemImage: "person.2") { withAnimation { browser.showProfiles = true } }
                    }
                    Button("Juntar outra conta…", systemImage: "person.badge.plus") { browser.addAccount() }
                }
                Section("Biblioteca") {
                    ForEach(Destination.allCases.filter { $0.group == .library && $0 != .you }) { d in
                        Button(d.title, systemImage: d.symbol) { browser.go(d) }
                    }
                }
                Section("Vídeo") {
                    Button("Copiar link", systemImage: "link") { browser.copyLink() }
                        .disabled(!browser.canCopyLink)
                    Button("Imagem em imagem", systemImage: "pip.enter") { browser.pictureInPicture() }
                        .disabled(!browser.isWatching)
                }
                Section {
                    Toggle("Sempre no topo", systemImage: "pin", isOn: Binding(
                        get: { browser.isFloating }, set: { _ in browser.toggleFloating() }
                    ))
                    Button("Recarregar", systemImage: "arrow.clockwise") { browser.reload() }
                    SettingsLink { Label("Definições…", systemImage: "gearshape") }
                }
            } label: {
                Label("Mais", systemImage: "ellipsis")
            }
            .menuIndicator(.hidden)
            .help("Mais")
        }
    }
}

// MARK: - Proteção (estado + controlo)

private struct ProtectionPopover: View {
    @EnvironmentObject var browser: Browser
    @AppStorage(Pref.hideShorts) private var hideShorts = true
    @AppStorage(Pref.hideComments) private var hideComments = false
    @AppStorage(Pref.hideRelated) private var hideRelated = false
    @AppStorage(Pref.lightPlayer) private var lightPlayer = true

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(.green)
                        .symbolEffect(.bounce, value: browser.adsRemoved)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(browser.adsRemoved, format: .number)
                            .font(.system(size: 24, weight: .semibold))
                            .contentTransition(.numericText(value: Double(browser.adsRemoved)))
                            .animation(.snappy, value: browser.adsRemoved)
                        Text(browser.adsRemoved == 1 ? "anúncio bloqueado nesta sessão" : "anúncios bloqueados nesta sessão")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Esconder nas páginas completas") {
                Toggle("Shorts", isOn: $hideShorts)
                Toggle("Comentários", isOn: $hideComments)
                Toggle("Sugestões ao lado do vídeo", isOn: $hideRelated)
            }
            Section {
                SettingsLink { Label("Mais definições…", systemImage: "gearshape") }
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .controlSize(.small)
        .frame(width: 300)
        .fixedSize(horizontal: false, vertical: true)
        .scrollDisabled(true)
    }
}

// MARK: - Barra de carregamento

private struct LoadingBar: View {
    let progress: Double
    let isLoading: Bool

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(Color.accentColor)
                .frame(width: geo.size.width * max(progress, 0.08))
        }
        .frame(height: 2)
        .opacity(isLoading ? 1 : 0)
        .animation(.smooth(duration: 0.3), value: progress)
        .animation(.easeOut(duration: 0.35), value: isLoading)
        .allowsHitTesting(false)
    }
}

struct WebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}


/// Linha de vídeo nas sugestões: miniatura, título e canal.
private struct SuggestVideoRow: View {
    let video: Video
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Color.clear
                    .frame(width: 48, height: 27)
                    .overlay { RemoteImage(urls: [video.thumbnail ?? Video.fallbackThumb(video.id)], maxPixel: 96) }
                    .clipShape(.rect(cornerRadius: 4))
                VStack(alignment: .leading, spacing: 0) {
                    Text(video.title).lineLimit(1)
                    if !video.channel.isEmpty {
                        Text(video.channel).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
}

/// "Continuar: título · 12:34" no fundo do Início, depois de a app fechar a meio de um vídeo.
private struct ContinueBar: View {
    @EnvironmentObject var browser: Browser
    let saved: LastSession.Saved

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(urls: [saved.video.thumbnail ?? Video.fallbackThumb(saved.id)], maxPixel: 160)
                .frame(width: 80, height: 45)
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text("Continuar a ver").font(.system(size: 12)).foregroundStyle(.secondary)
                Text(saved.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            .frame(maxWidth: 360, alignment: .leading)
            Button {
                browser.resumeLastSession()
            } label: {
                Label("Continuar · \(PlayerState.clock(saved.time))", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            Button { browser.dismissContinueOffer() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Esquecer")
                .accessibilityLabel("Esquecer este vídeo")
        }
        .padding(8)
        .padding(.trailing, 8)
        // fundo opaco: por cima das miniaturas, o vidro deixava o texto ilegível
        .background(.thickMaterial, in: .capsule)
        .overlay(Capsule().stroke(.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
    }
}

/// "Lumen 3.2 disponível": aparece por cima, no Início, quando há versão nova no GitHub.
private struct UpdateBanner: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var checker: UpdateChecker

    var body: some View {
        if let r = checker.available, browser.showingHome {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.app.fill").font(.system(size: 20)).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lumen \(r.version) disponível").font(.system(size: 13, weight: .semibold))
                    Text("Tens a \(checker.current)").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                if let step = checker.installing {
                    ProgressView().controlSize(.small)
                    Text(step).font(.system(size: 12)).foregroundStyle(.secondary)
                } else {
                    Button("Novidades") { NSWorkspace.shared.open(r.url) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    Button(r.dmg == nil ? "Descarregar" : "Atualizar") { checker.install() }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                        .help("Descarrega a versão nova, troca a app e reabre-a")
                }
                Button { checker.skip() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Ignorar esta versão")
                    .accessibilityLabel("Ignorar esta versão")
            }
            .padding(10).padding(.horizontal, 6)
            .background(.thickMaterial, in: .capsule)
            .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
