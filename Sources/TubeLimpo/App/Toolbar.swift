import AppKit
import SwiftUI

// MARK: - Barra de ferramentas (Liquid Glass)

struct Toolbar: ToolbarContent {
    @EnvironmentObject var browser: Browser
    @AppStorage(Pref.appearance) private var appearance = Appearance.system.rawValue
    @AppStorage(Pref.sidebar, store: TestMode.defaults) private var sidebar = false

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button(sidebar ? "Esconder barra lateral" : "Mostrar barra lateral", systemImage: "sidebar.left") { sidebar.toggle() }
                .help(sidebar ? "Esconder barra lateral (⌘0)" : "Mostrar barra lateral (⌘0)")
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

        // A conta: a foto de perfil abre o menu da conta, da biblioteca e do resto
        ToolbarItem(placement: .primaryAction) {
          HStack(spacing: 0) {
            Spacer(minLength: 0)
            Menu {
                // contas: foto, nome e @ (por baixo); a que está em uso tem o visto
                Section {
                    ForEach(browser.accounts) { a in
                        Toggle(isOn: Binding(get: { a.id == browser.activeAccountId },
                                             set: { if $0 { browser.switchAccount(to: a.id) } })) {
                            Label {
                                Text(a.name)
                                if !a.handle.isEmpty { Text(a.handle) }
                            } icon: {
                                if let img = browser.accountThumbs[a.id] {
                                    Image(nsImage: img).renderingMode(.original)
                                } else {
                                    Image(systemName: "person.crop.circle")
                                }
                            }
                        }
                    }
                    if browser.accounts.count >= 2 {
                        menuButton("Mudar de perfil…", "person.2") { withAnimation { browser.showProfiles = true } }
                    }
                    menuButton("Juntar outra conta…", "person.badge.plus") { browser.addAccount() }
                }
                Section("Biblioteca") {
                    ForEach(Destination.allCases.filter { $0.group == .library && $0 != .you }) { d in
                        menuButton(d.title, d.symbol) { browser.go(d) }
                    }
                }
                if let tv = browser.castingTo {
                    menuButton(L("Desligar de %@", tv.name), "tv.slash") { browser.leaveTV() }
                } else if let tv = browser.lastTV {
                    menuButton(L("Comandar %@", tv.name), "appletvremote.gen4") { browser.castTo(tv, remoteOnly: true) }
                }
                // só aparece quando há um vídeo aberto (antes ficavam duas linhas cinzentas)
                if browser.canCopyLink || browser.isWatching {
                    Section("Vídeo") {
                        menuButton("Copiar link", "link") { browser.copyLink() }
                            .disabled(!browser.canCopyLink)
                        menuButton("Imagem em imagem", "pip.enter") { browser.pictureInPicture() }
                            .disabled(!browser.isWatching)
                    }
                }
                Section {
                    // a proteção deixou de ter botão na barra: o estado fica aqui e o painel abre a partir da foto
                    menuButton(browser.adsRemoved > 0 ? Browser.adsText(browser.adsRemoved) : L("Proteção"), "checkmark.shield") {
                        browser.showProtection = true
                    }
                    Picker(selection: $appearance) {
                        ForEach(Appearance.allCases) { a in
                            Label(a.title, systemImage: a.symbol).tag(a.rawValue)
                        }
                    } label: {
                        Label("Tema", systemImage: (Appearance(rawValue: appearance) ?? .system).symbol)
                    }
                    .pickerStyle(.menu)
                    Toggle(isOn: Binding(get: { browser.isFloating }, set: { _ in browser.toggleFloating() })) {
                        Label("Sempre no topo", systemImage: "pin")
                    }
                }
                Section {
                    menuButton("Recarregar", "arrow.clockwise") { browser.reload() }
                    SettingsLink { Label("Definições…", systemImage: "gearshape") }
                }
            } label: {
                // só a imagem (sem Label): o Label reservava espaço para o nome escondido e afastava a pesquisa
                Group {
                    if let img = browser.accountImage {
                        Image(nsImage: img).renderingMode(.original)
                    } else {
                        Image(systemName: "person.crop.circle")
                    }
                }
                .accessibilityLabel(browser.activeAccount?.name ?? L("Conta"))
            }
            .menuIndicator(.hidden)
            .help(browser.activeAccount.map { L("Conta: %@", $0.name) } ?? L("Conta"))
            .popover(isPresented: $browser.showProtection, arrowEdge: .bottom) {
                ProtectionPopover()
                    .environmentObject(browser)
            }
          }
          // o SwiftUI põe sempre um espaço flexível antes da pesquisa, e a foto ficava a meio caminho;
          // a área da foto ocupa a folga (medida na janela) e a foto encosta à direita, junto da pesquisa
          .frame(width: browser.accountSlot > 0 ? browser.accountSlot : nil, alignment: .trailing)
        }
        // sem a bolha de vidro: a foto é o próprio botão e enche o círculo todo
        .sharedBackgroundVisibility(.hidden)
    }
}

extension Toolbar {


    /// Item de menu com ícone (Button(_:systemImage:) não mostra o ícone nos menus da barra)
    func menuButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(L(title), systemImage: symbol) }
    }
}

// MARK: - Proteção (estado + controlo)

struct ProtectionPopover: View {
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
                        Text(browser.adsRemoved == 1 ? L("anúncio bloqueado nesta sessão") : L("anúncios bloqueados nesta sessão"))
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
