import AppKit
import Combine
import SwiftUI
import WebKit

/// Estado central da app: a única WKWebView, o que está no ecrã e os sub-modelos.
/// As extensões não podem guardar estado, por isso todo ele está aqui, agrupado por tema.
/// O comportamento está nas extensões, por pastas:
///   Core/       — este ficheiro, WebKit (leitor leve, delegados, scripts), sessão e contas
///   Navigation/ — ecrãs, abrir vídeos/canais, voltar, mini-leitor, teclado e setas
///   Playback/   — comandos do leitor, fila, só áudio/chat, temporizador, SponsorBlock, Ver na TV
///   Library/    — gosto/subscrição/Ver mais tarde, playlists, histórico, recomendações
///   Testing/Browser+SelfTest*.swift — só nas compilações de teste
@MainActor
final class Browser: NSObject, ObservableObject {
    // MARK: - WebView

    /// Pode ser trocada por uma nova (ver `releaseWebMemory`), por isso é publicada.
    @Published private(set) var webView: WKWebView
    @Published private(set) var webGeneration = 0
    private(set) var config: WKWebViewConfiguration
    /// Regras de bloqueio compiladas (juntam-se a cada configuração nova, ao mudar de conta)
    var ruleList: WKContentRuleList?
    /// Frame do embed do leitor leve (para correr código diretamente nele, ex.: PiP)
    var playerFrame: WKFrameInfo?
    private var observers: [NSKeyValueObservation] = []
    private var prefsObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Janela e barra

    @Published var title = "Lumen"
    @Published var url: URL?
    /// Fechou o aviso da chave de segurança neste login (volta a aparecer no próximo)
    @Published var keyHintDismissed = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var progress = 0.0
    @Published var adsRemoved = 0
    @Published var query = ""
    @Published var focusSearch = false
    @Published var showProtection = false
    @Published var isFloating = false
    /// Ecrã dos atalhos (⌘/)
    @Published var showShortcuts = false
    /// Aviso curto por baixo da barra ("Link copiado")
    @Published var toast: String?
    var toastTask: Task<Void, Never>?

    // MARK: - Sub-modelos

    let home = HomeModel()
    let pages = PageModel()
    let player = PlayerState()
    let comments = CommentsModel()
    /// O que esta pessoa vê (para a pesquisa sugerir primeiro as músicas e vídeos dela)
    let library = PersonalLibrary()
    /// Gosto e subscrição do vídeo aberto
    let actions = VideoActionsModel()
    /// Lista de Shorts do ecrã vertical
    let shorts = ShortsModel()

    // MARK: - Navegação

    /// Início nativo visível (a página do YouTube fica descarregada para poupar memória)
    @Published var showingHome = true {
        didSet {
            home.heroVisible = showingHome
            if showingHome != oldValue { selection = nil }   // os marcados eram da página de onde se saiu
        }
    }
    /// Página nativa visível (Subscrições, Biblioteca, listas, pesquisa)
    @Published var nativePage: NativePage? {
        didSet { if nativePage != oldValue { selection = nil } }
    }
    /// Página nativa de onde se saiu (para o "Voltar" regressar a ela)
    var origin: NativePage?
    /// Histórico de Voltar / Avançar (Browser+BackForward)
    @Published var backPlaces: [Place] = []
    @Published var forwardPlaces: [Place] = []
    var navigatingHistory = false
    /// Posição vertical do ecrã nativo à vista, e a de cada sítio quando se saiu dele (para o Voltar a repor)
    var scrollY: CGFloat = 0
    /// Depois de voltar ao início do troço repetido, ignora os relatórios atrasados
    var shortsScroll = ShortsScroll()
    var loopHeldUntil = Date.distantPast
    /// Um link está por cima da janela, pronto a largar
    @Published var dropTargeted = false
    /// Só em teste: a última imagem tirada do vídeo
    var testFrame: Data?
    var scrollMemory: [String: CGFloat] = [:]
    var restoreScroll: (key: String, y: CGFloat)?
    @Published var testScrollY: CGFloat?
    /// Início ou página nativa no ecrã: a WebView está escondida e pode ser libertada
    var nativeVisible: Bool { showingHome || nativePage != nil }
    var isWatching: Bool { lightVideo != nil || url?.path() == "/watch" }
    /// Próxima navegação para /watch ou canal fica no site completo (pedido explícito)
    var allowFullWatchOnce = false
    /// "Continuar: título · 12:34" no Início, depois de a app ter fechado a meio de um vídeo
    @Published var continueOffer = LastSession.load()
    /// Cartão escolhido com as setas do teclado (nil = nenhum)
    @Published var keySelection: String?
    /// Linha e coluna do cartão escolhido: o mesmo vídeo pode estar em várias filas (Início do canal),
    /// e procurar só pelo id levava as setas para a primeira fila onde ele aparece
    @Published var keyPosition: KeyPosition?
    /// Largura da página no ecrã: com o tamanho dos cartões diz quantas colunas cabem, para ↑ ↓ saltarem uma linha
    var gridWidth: CGFloat = 1200
    var gridColumns: Int { CardSize.current.columns(in: gridWidth) }
    /// O mesmo para as grelhas de Shorts (cartões mais estreitos)
    var shortColumns: Int { CardSize.current.shortColumns(in: gridWidth) }
    var keyMonitor: Any?
    var gestureMonitor: Any?
    var shortsScrollMonitor: Any?
    var fullscreenObservers: [NSObjectProtocol] = []

    // MARK: - Vídeo aberto

    /// Vídeo aberto no leitor leve (só o vídeo, sem o site completo — ~3× menos RAM)
    @Published var lightVideo: Video? {
        didSet {
            if lightVideo == nil { miniPlayer = false; shortsMode = false }
            if lightVideo == nil, oldValue != nil { LastSession.clear() }   // só quando se sai mesmo de um vídeo
            if lightVideo?.id != oldValue?.id { WatchHistory.shared.finish() }   // último troço visto → YouTube
        }
    }
    /// Mini-leitor: o vídeo continua num canto enquanto se navega (mesma WebView, só mais pequena)
    @Published var miniPlayer = false
    /// Canto onde o mini-leitor está e o arrasto em curso
    @Published var miniCorner: Alignment = .bottomTrailing
    @Published var miniDrag: CGSize = .zero
    /// Largura do mini-leitor (arrasta-se a pega do canto de dentro); fica guardada
    @Published var miniWidth: CGFloat = {
        let v = TestMode.defaults.double(forKey: "miniWidth")
        return v >= MiniPlayerOverlay.minWidth ? v : 320
    }()
    /// Ecrã dos Shorts: leitor vertical ao centro, ↑ ↓ mudam de Short (Playback/Browser+Shorts.swift)
    @Published var shortsMode = false
    /// Leitor em ecrã inteiro (janela em full screen, só o vídeo)
    @Published var playerFullscreen = false { didSet {
        if !playerFullscreen, trayChoice != nil { trayChoice = nil }
        if !playerFullscreen, fillScreen { setFill(false) }
    } }
    /// Tela cheia sem faixas pretas; continua nos vídeos seguintes e acaba ao sair da tela cheia
    @Published var fillScreen = false
    var fillAsked = false   // foi agora pedido: se não houver nada para cortar, diz-se (nos vídeos seguintes não)
    /// Fila "A seguir" aberta em ecrã inteiro: o vídeo escolhido (nil = fechada)
    @Published var trayChoice: Int?
    /// Vídeo que já se viu estar em direto (o estado do leitor oscila; isto não)
    @Published var liveVideoId: String?
    /// Chat dos diretos visível na coluna da direita (guardado nas definições)
    @Published var fullscreenChat = TestMode.defaults.object(forKey: Pref.fullscreenChat) as? Bool
    /// Chat gravado do vídeo aberto (uma repetição de um direto), e se se quer vê-lo
    @Published var chatReplay: String?
    @Published var showReplayChat = TestMode.defaults.object(forKey: Pref.replayChat) as? Bool ?? true
    @Published var showLiveChat = UserDefaults.standard.object(forKey: Pref.showLiveChat) as? Bool ?? true
    /// Só áudio: esconde a imagem e pede a qualidade mais baixa (música e podcasts). Vale para a sessão.
    @Published var audioOnly = false
    /// Modo música: capa grande e lista em vez do vídeo (Playback/Browser+BigModes.swift). Vale para a sessão.
    @Published var musicMode = false
    /// Modo sofá: o Início em grande, comandado pelas setas (Playback/Browser+BigModes.swift)
    @Published var couchMode = false
    @Published var couchFocus = CouchFocus()
    var couchOwnsFullscreen = false
    var qualityBeforeAudio: String?
    /// A qualidade foi baixada porque a imagem está tapada
    var pictureSaving = false
    /// Este vídeo começou com a imagem tapada (e por isso na qualidade mais baixa)
    var startedHidden = false
    /// Partes do SponsorBlock já saltadas neste vídeo (cada uma só uma vez: voltar atrás deixa ver)
    var skippedSegments = Set<String>()
    // temporizador para dormir e velocidade por canal
    @Published var sleepTimerEnd: Date?
    @Published var sleepAtEndOfVideo = false
    var channelRateApplied = false
    /// Só para testes: simula o rato por cima da barra de tempo nesta posição (0…1)
    @Published var testScrubHover: Double?
    /// Desliza a página do vídeo até esta parte ("below-open": o que um dos cartões abriu)
    @Published var belowScrollTarget: String?

    // MARK: - A seguir (Mix, fila, sugestões)

    /// Mix / playlist a tocar: as músicas por ordem (vazia fora de um Mix)
    @Published var queue: [Video] = []
    @Published var queueTitle = ""
    var queueListId: String?
    /// A fila é um Mix do YouTube (RD…): não tem fim, cresce à medida que se ouve
    var queueIsMix = false
    /// Última música do Mix que tocou (para o Mix continuar depois de um vídeo da fila)
    var mixCursor: String?
    /// A fila desta pessoa ("Tocar a seguir" / "Adicionar à fila"): toca antes de tudo o resto
    /// Guarda-se a cada mudança (QueueStore) e volta quando a app abre
    @Published var userQueue: [Video] = QueueStore.load(Accounts.activeId) {
        didSet {
            guard userQueue != oldValue else { return }
            QueueStore.save(userQueue, account: Accounts.activeId)
            if userQueue.count > oldValue.count { queueBarHidden = false }
        }
    }
    /// Escondeu a barra "A tua fila" do Início (volta quando se junta outro vídeo)
    @Published var queueBarHidden = false
    /// O vídeo acabou antes de haver sugestões: mostrar o cartão quando chegarem
    var endedWaitingForNext = false
    /// Sugestões do vídeo anterior: usadas enquanto as do vídeo novo não chegam
    var previousSuggestions: [Video] = []
    /// Vídeos vistos antes deste (para o botão "Anterior")
    var playedStack: [Video] = []
    var goingBack = false

    // MARK: - Ver na TV (YouTube da TV)

    @Published var showCastPanel = false
    @Published var showTVRemote = false           // painel do botão da TV, na barra
    @Published var showVideoSettings = false      // painel ⚙︎ do leitor
    @Published var castTargets: [CastScreen] = []
    @Published var scanningTV = false
    @Published var castConnecting: String?        // id da TV a que se está a ligar
    @Published var castingTo: CastScreen? { didSet { countTVTime(castingTo != nil) } }
    var tvTimeTask: Task<Void, Never>?
    @Published var castState = TVState()          // o que a TV diz que está a fazer
    @Published var castVideo: Video?              // o vídeo que está na TV (mesmo com outra página aberta no Mac)
    @Published var castSilent = false             // ligado, mas a TV não dá sinal
    @Published var castOnline: [String: Bool] = [:]   // screenId → ligada?
    @Published var tvNetworkBlocked = false
    var castQueue: [Video] = []                   // a lista que a TV tem
    var castSession: LoungeSession?
    var castKey: UUID?                            // sessão atual: os avisos de uma anterior ignoram-se
    var castExpected: (id: String, until: Date)?  // vídeo mandado e ainda não confirmado
    var castEndedId: String?
    var castFollowing = false                     // o Mac acompanha a TV: abrir sem voltar a mandar
    var castVolumeHeldUntil = Date.distantPast
    var castVolumeTask: Task<Void, Never>?
    var castVolumeBeforeMute: Int?
    var castTokens: [String: String] = [:]        // screenId → loungeToken
    var lastTVScan: Date?

    // MARK: - Conta, sessão e biblioteca

    /// WebView escondida que abre o site uns segundos para ele renovar a sessão (Browser+Session)
    var sessionKeeperView: WKWebView?
    /// Contas do YouTube no Lumen e a que está em uso
    @Published var accounts: [YTAccount] = Accounts.list { didSet { refreshAccountImage() } }
    @Published var activeAccountId: String = Accounts.activeId { didSet { refreshAccountImage() } }
    /// Foto (redonda) da conta em uso, para o botão da conta na barra
    @Published var accountImage: NSImage?
    /// Largura da área da foto na barra (0 = natural); ver measureAccountSlot()
    @Published var accountSlot: CGFloat = 0
    var accountImageKey = ""
    /// Fotos pequenas de cada conta, para o menu da conta
    @Published var accountThumbs: [String: NSImage] = [:]
    var accountThumbKeys: [String: String] = [:]
    /// "Quem está a ver?" no ecrã
    @Published var showProfiles = false
    /// Histórico do YouTube pausado? (nil = ainda não se sabe)
    @Published var historyPaused: Bool?
    /// Vídeo para a janela "Guardar em…" (playlists)
    @Published var saveTarget: SaveTarget?
    /// Vários vídeos a ser escolhidos (nil = não se está a escolher)
    @Published var selection: VideoSelection?
    /// A enviar ao YouTube a mudança dos vídeos escolhidos
    @Published var selectionBusy = false
    /// Sobe quando a lista "Ver mais tarde" muda (para os botões se atualizarem)
    @Published var watchLaterVersion = 0
    @Published var removingWatched = false

    // MARK: - Estado do leitor leve (usado pelas extensões)

    var endedHandled = false
    var captionsApplied = false
    /// Retomar: posição a aplicar quando o vídeo tiver duração conhecida
    var pendingResume: Double?
    /// O leitor foi aberto já no ponto de retoma (start=): não é preciso saltar
    var startedAtResume = false
    var captionStyleSent = ""
    /// Número do leitor aberto: o anterior ainda manda o seu estado durante um instante
    var playerSerial = 0
    /// Sem ligação à Internet
    @Published var offline = false
    var connectivity: Connectivity?
    /// A imagem em imagem foi posta ao minimizar: sai de lá ao voltar à janela
    var autoPiP = false
    var audioOutput: AudioOutput?
    var pipVideo: String?
    var minimizeHook: MinimizeHook?
    var playWhenOnline = false   // estava a tocar quando a rede caiu
    var timeWhenLost = 0.0
    /// Retomar pela fração vista no YouTube (a duração só se sabe quando o vídeo carrega)
    var pendingResumeFraction: Double?
    var lastSavedTime = 0.0
    /// Aviso "A continuar de 12:34 · Recomeçar" (segundos), visível uns segundos
    @Published var resumedFrom: Double?
    /// O vídeo aberto não se pode ver (motivo do YouTube); mostra um aviso por cima do leitor
    @Published var unplayable: String?
    /// Ainda não começou: a hora marcada
    @Published var startsAt: Date?
    /// Sobe a cada atalho de teclado no leitor: os controlos aparecem por um instante
    @Published var controlsPing = 0
    /// Próximo vídeo mostrado no cartão final, e a contagem (nil = sem contagem: escolhe-se)
    @Published var upcoming: Video?
    @Published var countdown: Int?
    var countdownTask: Task<Void, Never>?

    var lightEnabled: Bool { UserDefaults.standard.bool(forKey: Pref.lightPlayer) }
    var subtitle: String {
        Self.adsText(adsRemoved)
    }
    /// No login da Google identificamo-nos como Firefox: a Google bloqueia
    /// navegadores "embutidos" que dizem ser Safari mas não o são.
    static let firefoxUA =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:145.0) Gecko/20100101 Firefox/145.0"
    static let safariUA =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    override init() {
        UserDefaults.standard.register(defaults: [Pref.hideShorts: true, Pref.lightPlayer: true, Pref.autoplay: true,
                                                  Pref.preferredQuality: "auto", Pref.captionsDefault: "youtube",
                                                  Pref.miniPlayer: true, Pref.sponsorBlock: true,
                                                  Pref.notifyNewVideos: true, Pref.showLiveChat: true,
                                                  Pref.checkUpdates: true, Pref.spotlight: true, Pref.askProfile: true])
        UserDefaults.standard.register(defaults: Dictionary(uniqueKeysWithValues:
            SponsorBlock.Category.allCases.map { ($0.prefKey, $0.onByDefault) }))

        let config = Self.makeConfiguration(store: Accounts.initialStore())
        self.config = config
        webView = WKWebView(frame: .zero, configuration: config)

        super.init()

        config.userContentController.add(WeakHandler(self), contentWorld: .defaultClient, name: "tubelimpo")
        prefsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.applyPrefs(); Appearance.apply(); self?.home.applyShelfLayout() } }
        home.library = library
        library.onChange = { [weak self] in if let l = self?.library { SpotlightIndex.scheduleUpdate(l) } }
        SpotlightIndex.scheduleUpdate(library)
        UpdateChecker.shared.checkIfDue()
        connectivity = Connectivity { [weak self] lost in self?.connectionChanged(offline: lost) }
        if !TestMode.isOn { CrashReporter.checkOnLaunch() }
        // várias contas: pergunta quem está a ver (em testes só com TL_TEST_PROFILES)
        if accounts.count >= 2, UserDefaults.standard.bool(forKey: Pref.askProfile), !TestMode.isOn || TestMode.flag("PROFILES") {
            showProfiles = true
        }
        SessionRequests.clearOldCache()
        installSessionKeeper()
        refreshAccountImage()
        if !TestMode.isOn { DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.refreshActiveAccountInfo() } }
        attach(webView)
        installPlayerKeys()
        installAwayObservers()
        if !TestMode.isOn || TestMode.flag("NOTIFY") { NewVideoNotifier.shared.start(self) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { Reminders.shared.refresh() }
        comments.$info
            .receive(on: RunLoop.main)
            .sink { [weak self] info in self?.enrich(with: info) }
            .store(in: &cancellables)
        comments.$info
            .map(\.chapters)
            .receive(on: RunLoop.main)
            .sink { [weak self] ch in self?.player.chapters = ch }
            .store(in: &cancellables)
        comments.$info
            .receive(on: RunLoop.main)
            .sink { [weak self] info in
                guard let self, info.videoId == self.lightVideo?.id else { return }
                if self.player.storyboard != info.storyboard { self.player.storyboard = info.storyboard }
            }
            .store(in: &cancellables)

        // Compila as regras de bloqueio de rede antes de carregar a primeira página
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "tubelimpo-rules", encodedContentRuleList: AdBlock.networkRules
        ) { [weak self] list, error in
            guard let self else { return }
            if let list, !TestMode.flag("NORULES") { self.ruleList = list; HoverPlayer.shared.rules = list; self.config.userContentController.add(list) }
            if let error { NSLog("Lumen: regras falharam: \(error)") }
            #if LUMEN_TESTS
            if let test = TestMode.value("URL") { self.startSelfTest(test); return }
            #endif
            self.showHome()
        }
    }

    /// A "receita" da WebView: definições, scripts de limpeza e a sessão (o cofre da conta escolhida).
    /// Usada no arranque e ao mudar de conta.
    static func makeConfiguration(store: WKWebsiteDataStore) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.preferences.isElementFullscreenEnabled = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        // Sem cache de "voltar atrás" (back/forward cache): ao ir para o Início nativo
        // a página do YouTube sai mesmo da memória em vez de ficar guardada.
        let pcSel = NSSelectorFromString("_setUsesPageCache:")
        if let m = class_getInstanceMethod(type(of: config.preferences), pcSel) {
            typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(method_getImplementation(m), to: Setter.self)(config.preferences, pcSel, false)
        }
        // Imagem em imagem: numa WKWebView vem desligado (o Safari liga-o com esta preferência)
        let pipSel = NSSelectorFromString("_setAllowsPictureInPictureMediaPlayback:")
        if let m = class_getInstanceMethod(type(of: config.preferences), pipSel) {
            typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(method_getImplementation(m), to: Setter.self)(config.preferences, pipSel, true)
        } else { NSLog("Lumen: preferência de imagem em imagem indisponível") }

        let ucc = config.userContentController
        // O script que mexe nos dados do leitor tem de correr no mundo da página;
        // o resto (CSS, saltar anúncios, ponte para a app) corre num mundo isolado,
        // para que as páginas não vejam nenhum rasto da app (o Google procura isso).
        // H.264 forçado só em "Baixo consumo" (limita a 1080p; noutros casos não traz ganho medível)
        if TestMode.flag("NOH264") || !ProcessInfo.processInfo.isLowPowerModeEnabled {
            ucc.addUserScript(WKUserScript(source: "window.__tlAllowVP9 = true;", injectionTime: .atDocumentStart,
                                           forMainFrameOnly: false, in: .page))
        }
        // (em teste, TL_TEST_NOPAGE=1 / TL_TEST_NOCLEAN=1 desligam cada script para isolar problemas)
        if !TestMode.flag("NOPAGE") {
            ucc.addUserScript(WKUserScript(source: AdBlock.pageScript, injectionTime: .atDocumentStart,
                                           forMainFrameOnly: false, in: .page))
        }
        if !TestMode.flag("NOCLEAN") {
            ucc.addUserScript(WKUserScript(source: AdBlock.cleanupScript, injectionTime: .atDocumentStart,
                                           forMainFrameOnly: false, in: .defaultClient))
        }
        #if LUMEN_TESTS
        if TestMode.isOn { Self.installTestScripts(ucc) }
        #endif

        return config
    }

    /// Troca a WebView e a sessão pelas da conta escolhida, e volta ao Início dessa conta.
    func switchAccount(to id: String) {
        guard id != Accounts.activeId || TestMode.isOn else { return }
        // pára o que estiver a tocar e esquece o que era da outra conta
        selection = nil; saveTarget = nil
        lightVideo = nil; miniPlayer = false; queue = []; endCast(); castOnline = [:]
        webView.load(URLRequest(url: URL(string: "about:blank")!))
        Accounts.setActive(id)
        userQueue = QueueStore.load(id)   // cada conta tem a sua fila e o seu tempo visto
        queueBarHidden = false
        WatchStats.shared.switchAccount(to: id)
        ResumeStore.accountChanged(); HomeRecommender.accountChanged()
        continueOffer = LastSession.load()
        let cfg = Self.makeConfiguration(store: Accounts.store(for: id))
        if let ruleList { cfg.userContentController.add(ruleList) }
        cfg.userContentController.add(WeakHandler(self), contentWorld: .defaultClient, name: "tubelimpo")
        config = cfg
        let fresh = WKWebView(frame: .zero, configuration: cfg)
        attach(fresh)
        webView = fresh
        webGeneration += 1
        bindCookieSink()
        castTokens = [:]
        actions.reset()
        pages.clearAll()
        SubscribedChannels.shared.clear()
        home.reset()
        library.accountChanged()
        NewVideoNotifier.shared.accountChanged()
        activeAccountId = id
        showHome(forceRefresh: true)
        if let a = accounts.first(where: { $0.id == id }) { showToast(L("Conta: %@", String(describing: a.name))) }
    }

    /// Configura uma WKWebView (nova ou inicial): identidade, gestos, delegados e observadores.
    func attach(_ webView: WKWebView) {
        webView.customUserAgent = TestMode.value("UA") ?? Self.safariUA
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.underPageBackgroundColor = .tlBackground
        webView.navigationDelegate = self
        webView.uiDelegate = self

        observers.forEach { $0.invalidate() }
        observers = [
            webView.observe(\.title) { [weak self] wv, _ in
                Task { @MainActor in
                    guard let self, !self.nativeVisible, self.lightVideo == nil else { return }
                    self.title = Self.cleanTitle(wv.title)
                }
            },
            webView.observe(\.url) { [weak self] wv, _ in
                Task { @MainActor in
                    self?.url = wv.url
                    if let u = wv.url, !TrustedSites.isGoogleLogin(u) { self?.keyHintDismissed = false }
                }
            },
            webView.observe(\.canGoBack) { [weak self] wv, _ in
                Task { @MainActor in self?.canGoBack = wv.canGoBack }
            },
            webView.observe(\.canGoForward) { [weak self] wv, _ in
                Task { @MainActor in self?.canGoForward = wv.canGoForward }
            },
            webView.observe(\.isLoading) { [weak self] wv, _ in
                Task { @MainActor in self?.isLoading = wv.isLoading }
            },
            webView.observe(\.estimatedProgress) { [weak self] wv, _ in
                Task { @MainActor in self?.progress = wv.estimatedProgress }
            },
        ]
    }

    /// O processo do WebKit não devolve a memória ao sair da página; no Início nativo
    /// PID do processo de conteúdo atual (para testes de memória)
    var webPID: Int32 {
        let sel = NSSelectorFromString("_webProcessIdentifier")
        guard let m = class_getInstanceMethod(type(of: webView), sel) else { return 0 }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Int32
        return unsafeBitCast(method_getImplementation(m), to: Getter.self)(webView, sel)
    }

    /// O processo do WebKit não devolve a memória ao sair da página: nos ecrãs nativos troca-se a
    /// WebView por uma nova (o processo antigo termina). Ao abrir um vídeo nasce um processo leve.
    func releaseWebMemory() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.nativeVisible, !self.miniPlayer else { return }
            let old = self.webView
            let oldPID = self.webPID
            old.stopLoading()
            old.navigationDelegate = nil
            old.uiDelegate = nil
            let fresh = WKWebView(frame: .zero, configuration: self.config)
            self.attach(fresh)
            self.webView = fresh
            self.webGeneration += 1
            self.url = nil
            self.canGoBack = false
            self.canGoForward = false
            TestMode.log("RELEASE nova webview; processo antigo pid=\(oldPID)")
        }
    }

    /// "Nenhum anúncio bloqueado" / "1 anúncio bloqueado" / "24 anúncios bloqueados"
    static func adsText(_ n: Int) -> String {
        switch n {
        case 0: L("Nenhum anúncio bloqueado")
        case 1: L("1 anúncio bloqueado")
        default: L("%@ anúncios bloqueados", n.formatted())
        }
    }

    /// Origem própria da página do leitor leve (nunca é pedida à rede).
    static let lightOrigin = "https://player.tubelimpo.local"

    static func cleanTitle(_ t: String?) -> String {
        guard var t, !t.isEmpty else { return "Lumen" }
        if t.hasSuffix(" - YouTube") { t.removeLast(10) }
        if let r = t.range(of: #"^\(\d+\) "#, options: .regularExpression) { t.removeSubrange(r) }
        return t == "YouTube" ? L("Início") : t
    }

    /// Passo do login da Google que pede chave de segurança ou passkey ("…/challenge/sk", "…/challenge/pk").
    /// O macOS só deixa usar chaves a apps assinadas por um programador registado: no Lumen falha sempre.
    nonisolated static func isSecurityKeyChallenge(_ url: URL?) -> Bool {
        guard let url, let h = url.host()?.lowercased(), h.hasPrefix("accounts.google.") else { return false }
        let p = url.path().lowercased()
        return ["/challenge/sk", "/challenge/pk", "/challenge/securitykey", "/challenge/passkey"].contains { p.contains($0) }
    }

    /// Identificador de vídeo do YouTube: 11 carateres (letras, números, - e _)
    nonisolated static func isVideoId(_ s: String) -> Bool {
        s.count == 11 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// Identificador de playlist (PL…, RD…, WL, LL…): só letras, números, - e _
    nonisolated static func isPlaylistId(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 64 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// Páginas que podem falar com a app (mensagens da ponte)
    nonisolated static func isTrustedOrigin(_ host: String) -> Bool {
        let h = host.lowercased()
        return h == "player.tubelimpo.local" || h == "youtube.com" || h.hasSuffix(".youtube.com")
            || h == "youtube-nocookie.com" || h.hasSuffix(".youtube-nocookie.com")
    }

    /// Abre no navegador só endereços web: uma página nunca consegue abrir ficheiros locais nem outras apps
    /// (file:, smb:, esquemas de outras apps…) através do Lumen.
    static func openExternally(_ url: URL) {
        guard TrustedSites.isWeb(url) else {
            NSLog("Lumen: link ignorado (esquema \(url.scheme ?? "-"))")
            return
        }
        NSWorkspace.shared.open(url)
    }
}

/// Linha e coluna do cartão escolhido com as setas
struct KeyPosition: Equatable { var row: Int; var col: Int }
