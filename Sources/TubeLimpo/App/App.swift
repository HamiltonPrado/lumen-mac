import SwiftUI
import WebKit

@main
struct TubeLimpoApp: App {
    @NSApplicationDelegateAdaptor(BackgroundLaunch.self) private var background
    @StateObject private var browser = Browser()
    @AppStorage(Pref.appearance, store: TestMode.defaults) private var appearance = Appearance.system.rawValue
    @AppStorage(Pref.menuBarPlayer, store: TestMode.defaults) private var menuBarPlayer = false
    @AppStorage(Pref.sidebar, store: TestMode.defaults) private var sidebar = false

    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        // aqui e não numa janela: serve também quando a app arrancou sem nenhuma
        background.openMain = { [openWindow] in openWindow(id: "main") }
        if background.dockMenu == nil { background.dockMenu = { [browser] in browser.dockMenu() } }
        if background.openText == nil { background.openText = { [browser] in browser.openDropped($0) } }
        return scenes
    }

    @SceneBuilder private var scenes: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .environmentObject(browser)
                // links lumen:// vão para a janela que já existe (sem isto o SwiftUI abre outra)
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .frame(minWidth: 760, minHeight: 480)
                .appAccent()
                .onAppear { Appearance.apply() }
        }
        .defaultSize(width: 1380, height: 880)
        // o tamanho e a posição guarda-os a app (WindowMemory). O macOS lembrava-se também de a janela estar
        // fechada, e o Lumen podia abrir sem janela nenhuma
        .restorationBehavior(.disabled)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .toolbar) {
                Picker("Tema", selection: $appearance) {
                    ForEach(Appearance.allCases) { a in Text(a.title).tag(a.rawValue) }
                }
                .pickerStyle(.inline)
                Divider()
                Button("Cartões maiores") { browser.stepCardSize(1) }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Cartões mais pequenos") { browser.stepCardSize(-1) }
                    .keyboardShortcut("-", modifiers: .command)
                Divider()
            }
            CommandGroup(after: .sidebar) {
                Button(sidebar ? "Esconder barra lateral" : "Mostrar barra lateral") { sidebar.toggle() }
                    .keyboardShortcut("0", modifiers: .command)
                Button("Pesquisar") { browser.focusSearch.toggle() }
                    .keyboardShortcut("f", modifiers: .command)
            }
            CommandMenu("Navegar") {
                Button("Voltar") { browser.goBack() }
                    .keyboardShortcut("[", modifiers: .command)
                Button("Avançar") { browser.goForward() }
                    .keyboardShortcut("]", modifiers: .command)
                Button("Recarregar") { browser.reload() }
                    .keyboardShortcut("r", modifiers: .command)
                Divider()
                ForEach(Destination.allCases) { d in
                    Button(d.title) { browser.go(d) }
                        .keyboardShortcut(d.shortcut)
                }
                Divider()
                Button("Copiar link do vídeo") { browser.copyLink() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .disabled(!browser.canCopyLink)
            }
            CommandGroup(replacing: .help) {
                Button("Atalhos de teclado") { browser.showShortcuts = true }
                    .keyboardShortcut("/", modifiers: .command)
            }
            CommandMenu("Vídeo") {
                Button("Imagem em imagem") { browser.pictureInPicture() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(!browser.isWatching)
                Button("Modo música") { browser.setMusicMode(!browser.musicMode) }
                    .disabled(!browser.musicAvailable)
                Button("Modo sofá") { browser.couchMode ? browser.leaveCouch() : browser.enterCouch() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Sempre no topo") { browser.toggleFloating() }
                    .keyboardShortcut("t", modifiers: .command)
            }
        }

        // controlo na barra de menus, só com um vídeo aberto
        MenuBarExtra(isInserted: Binding(get: { menuBarPlayer && (browser.lightVideo != nil || browser.isCastingYouTube) }, set: { _ in })) {
            MenuBarPlayer(player: browser.player, link: browser.tv).environmentObject(browser).appAccent()
        } label: {
            MenuBarIcon(player: browser.player, onTV: browser.isCastingYouTube)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(browser)
                .environmentObject(background)
                .appAccent()
                .onAppear { Appearance.apply() }
        }
    }
}

enum Destination: String, CaseIterable, Identifiable {
    case home, subscriptions, history, watchLater, liked, playlists, stats, you
    case shorts, music, gaming, news, sports

    var id: String { rawValue }

    enum Group: String, CaseIterable {
        case watch = "Ver", library = "Biblioteca", explore = "Explorar"
    }

    var group: Group {
        switch self {
        case .home, .subscriptions: .watch
        case .history, .watchLater, .liked, .playlists, .stats, .you: .library
        case .shorts, .music, .gaming, .news, .sports: .explore
        }
    }

    var title: String {
        switch self {
        case .home: L("Início")
        case .subscriptions: L("Subscrições")
        case .you: L("Biblioteca")
        case .history: L("Histórico")
        case .watchLater: L("Ver mais tarde")
        case .liked: L("Vídeos de que gostei")
        case .playlists: L("Playlists")
        case .stats: L("Estatísticas")
        case .shorts: L("Shorts")
        case .music: L("Música")
        case .gaming: L("Jogos")
        case .news: L("Notícias")
        case .sports: L("Desporto")
        }
    }

    var symbol: String {
        switch self {
        case .home: "play.house"
        case .subscriptions: "rectangle.stack"
        case .you: "person.crop.circle"
        case .history: "clock.arrow.trianglehead.counterclockwise.rotate.90"
        case .watchLater: "clock"
        case .liked: "heart"
        case .playlists: "music.note.list"
        case .stats: "chart.bar"
        case .shorts: "play.rectangle.on.rectangle"
        case .music: "music.note"
        case .gaming: "gamecontroller"
        case .news: "newspaper"
        case .sports: "figure.run"
        }
    }

    var tint: Color {
        switch self {
        case .home: .red
        case .subscriptions: .orange
        case .history: .indigo
        case .watchLater: .blue
        case .liked: .pink
        case .playlists: .purple
        case .stats: .teal
        case .you: .gray
        case .shorts: .red
        case .music: .pink
        case .gaming: .green
        case .news: .cyan
        case .sports: .yellow
        }
    }

    var path: String {
        switch self {
        case .home: "/"
        case .subscriptions: "/feed/subscriptions"
        case .you: "/feed/you"
        case .history: "/feed/history"
        case .watchLater: "/playlist?list=WL"
        case .liked: "/playlist?list=LL"
        case .playlists: "/feed/playlists"
        case .stats: "/lumen/stats"   // só existe na app
        case .shorts: "/shorts"
        case .music: "/channel/UC-9-kyTW8ZkZNDHQJ6FgpwQ"
        case .gaming: "/gaming"
        case .news: "/channel/UCYfdidRxbB8Qhf0Nx7ioOYw"
        case .sports: "/channel/UCEgdi0XIXXZ-qJOFPf4JSKw"
        }
    }

    var shortcut: KeyboardShortcut? {
        let keys: [Destination: KeyEquivalent] = [
            .home: "1", .subscriptions: "2", .history: "3", .watchLater: "4",
            .liked: "5", .playlists: "6", .you: "7",
        ]
        return keys[self].map { KeyboardShortcut($0, modifiers: .command) }
    }

    /// Separadores do topo
    static let tabs: [Destination] = [.home, .subscriptions, .you]

    /// Separador que fica realçado para esta página
    var tab: Destination? {
        switch group {
        case .watch: self
        case .library: .you
        case .explore: nil
        }
    }

    var url: URL { URL(string: "https://www.youtube.com" + path)! }

    static func matching(_ url: URL?) -> Destination? {
        guard let url, url.host()?.hasSuffix("youtube.com") == true else { return nil }
        var p = url.path()
        if let q = url.query() { p += "?" + q }
        return allCases.first { $0.path == p || (p.hasPrefix($0.path + "/") && $0.path.hasPrefix("/channel")) }
    }
}
