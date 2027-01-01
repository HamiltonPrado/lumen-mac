import SwiftUI

/// Páginas das Definições, pela ordem da barra lateral.
enum SettingsPage: String, CaseIterable, Identifiable {
    case accounts, appearance, home, playback, captions, skip, hide, notifications, mac
    var id: String { rawValue }

    /// Aceita também os nomes dos separadores antigos, guardados por versões anteriores
    init(stored: String) {
        switch stored {
        case "filters": self = .skip
        default: self = SettingsPage(rawValue: stored) ?? .appearance
        }
    }

    static let storeKey = "settingsTab"
    /// A janela das Definições passa para esta página (também se já estiver aberta)
    func showNext() { TestMode.defaults.set(rawValue, forKey: Self.storeKey) }

    /// Grupos separados por um espaço; a conta fica à parte, no topo
    static let groups: [[SettingsPage]] = [[.appearance, .home, .playback, .captions], [.skip, .hide], [.notifications, .mac]]

    var title: String {
        switch self {
        case .accounts: L("Contas")
        case .appearance: L("Aspeto")
        case .home: L("Início")
        case .playback: L("Reprodução")
        case .captions: L("Legendas")
        case .skip: L("Saltar partes")
        case .hide: L("Esconder")
        case .notifications: L("Notificações")
        case .mac: L("Este Mac")
        }
    }

    var symbol: String {
        switch self {
        case .accounts: "person.2"
        case .appearance: "paintbrush"
        case .home: "house"
        case .playback: "play.rectangle"
        case .captions: "captions.bubble"
        case .skip: "forward"
        case .hide: "eye.slash"
        case .notifications: "bell"
        case .mac: "macbook"
        }
    }

    /// As opções de cada página, para a pesquisa (as mesmas palavras que lá estão)
    var options: [String] {
        switch self {
        case .accounts: ["Juntar outra conta…", "Perguntar «Quem está a ver?» ao abrir", "Apagar histórico deste Mac…"]
        case .appearance: ["Tema", "Cor da app", "Tamanho dos cartões", "Cor do vídeo no fundo"]
        case .home: ["Destaque", "Filas do Início"]
        case .playback: ["Qualidade preferida", "Reprodução automática", "Continuar num mini-leitor ao sair do vídeo",
                         "Áudio original em vez da dobragem", "Imagem em imagem ao minimizar a janela", "Pausar ao bloquear o Mac", "Pausar ao desligar os auscultadores",
                         "Pré-visualizar vídeos ao parar o rato", "Leitor leve"]
        case .captions: ["Legendas", "Tamanho das legendas", "Fundo das legendas"]
        case .skip: ["Saltar partes marcadas pela comunidade"] + SponsorBlock.Category.allCases.map(\.title)
        case .hide: ["Shorts", "Comentários", "Sugestões ao lado do vídeo", "Palavras escondidas", "Canais escondidos"]
        case .notifications: ["Avisar de vídeos novos dos canais com o sininho", "Abrir ao iniciar sessão, em segundo plano"]
        case .mac: ["Os meus vídeos na pesquisa do Spotlight", "Controlo do Lumen na barra de menus",
                    "Avisar quando houver uma versão nova", "Procurar atualizações", "Repor definições…"]
        }
    }

    struct Match: Identifiable, Equatable {
        let page: SettingsPage
        let title: String
        var id: String { page.rawValue + title }
    }

    /// Opções com o texto procurado, sem ligar a acentos nem maiúsculas. O nome de uma página traz tudo o que ela tem
    static func search(_ text: String) -> [Match] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return allCases.flatMap { p in
            let whole = p.title.localizedStandardContains(q)
            return p.options.map { L($0) }.filter { whole || $0.localizedStandardContains(q) }.map { Match(page: p, title: $0) }
        }
    }
}

@MainActor
private final class SettingsSearch: ObservableObject {
    @Published var text = ""
}

/// Definições (⌘,): barra lateral com pesquisa e uma página curta por assunto, como nas Definições do Sistema.
struct SettingsView: View {
    /// Abre na última página usada
    @AppStorage(SettingsPage.storeKey, store: TestMode.defaults) private var stored = SettingsPage.appearance.rawValue
    @StateObject private var search = SettingsSearch()
    @EnvironmentObject private var browser: Browser

    private var page: SettingsPage { SettingsPage(stored: stored) }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            sidebar
                .toolbar(removing: .sidebarToggle)
                .searchable(text: $search.text, placement: .sidebar, prompt: Text("Pesquisar"))
                .onSubmit(of: .search) { if let m = SettingsPage.search(search.text).first { open(m.page) } }
                .navigationSplitViewColumnWidth(210)        // o último: por baixo dos outros não conta
        } detail: {
            Form { content }
                .formStyle(.grouped)
                .id(page)          // cada página começa no topo
                .navigationTitle(page.title)
        }
        .frame(width: 760)
        .frame(minHeight: 460, idealHeight: 540, maxHeight: 900)
    }

    @ViewBuilder private var sidebar: some View {
        if search.text.trimmingCharacters(in: .whitespaces).isEmpty {
            List(selection: Binding(get: { page }, set: { if let p = $0 { stored = p.rawValue } })) {
                accountRow.tag(SettingsPage.accounts)
                ForEach(SettingsPage.groups, id: \.self) { group in
                    Section {
                        ForEach(group) { p in Label(p.title, systemImage: p.symbol).tag(p) }
                    }
                }
            }
        } else {
            let found = SettingsPage.search(search.text)
            List {
                ForEach(found) { m in
                    Button { open(m.page) } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(m.title).lineLimit(2)
                                Text(m.page.title).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: m.page.symbol) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .overlay {
                if found.isEmpty { Text("Sem resultados").foregroundStyle(.secondary) }
            }
        }
    }

    /// A conta em uso, no topo, como nas Definições do Sistema
    private var accountRow: some View {
        let a = browser.activeAccount
        return HStack(spacing: 10) {
            ChannelAvatar(url: a?.photo.flatMap(URL.init(string:)), name: a?.name ?? "", size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(a?.name ?? L("Contas")).fontWeight(.medium).lineLimit(1)
                Text(browser.accounts.count > 1 ? L("%lld contas", browser.accounts.count) : L("Contas"))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .accounts: AccountsSettings()
        case .appearance: AppearanceSettings()
        case .home: HomeShelvesSettings()
        case .playback: PlaybackSettings()
        case .captions: CaptionSettings()
        case .skip: SkipSettings()
        case .hide: HideSettings()
        case .notifications: NotificationSettings()
        case .mac: MacSettings()
        }
    }

    private func open(_ p: SettingsPage) { stored = p.rawValue }
}
