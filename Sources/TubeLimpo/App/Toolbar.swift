import AppKit
import SwiftUI

// MARK: - Barra de ferramentas (Liquid Glass)

struct Toolbar: ToolbarContent {
    @EnvironmentObject var browser: Browser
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
                Divider()
                Button("Modo sofá", systemImage: "sofa.fill") { browser.enterCouch() }
            } label: {
                Label("Explorar", systemImage: "safari")
            }
            .menuIndicator(.hidden)
            .help("Explorar: Música, Jogos, Notícias, Desporto")
        }

        ToolbarItem(placement: .principal) { TVButton() }

        // A conta: a foto de perfil abre um menu curto (contas, televisão, proteção e definições)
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
                    // com vários perfis, "Juntar conta" está no próprio ecrã dos perfis
                    if browser.accounts.count >= 2 {
                        menuButton("Mudar de perfil…", "person.2") { withAnimation { browser.showProfiles = true } }
                    } else {
                        menuButton("Juntar outra conta…", "person.badge.plus") { browser.addAccount() }
                    }
                }
                // menu curto: a biblioteca, o vídeo, o tema e o recarregar já estão nos separadores,
                // no leitor, nas Definições e na barra de menus
                Section {
                    if browser.castingTo != nil {
                        menuButton("Desligar da televisão", "tv.slash") { browser.leaveTV() }
                    } else if browser.lightVideo != nil, let tv = browser.lastTV {   // com um vídeo aberto, o botão da TV envia-o; isto só liga o comando
                        menuButton("Comandar a televisão", "appletvremote.gen4") { browser.castTo(tv, remoteOnly: true) }
                    }
                    // a proteção deixou de ter botão na barra: o estado fica aqui e o painel abre a partir da foto
                    menuButton(browser.adsRemoved > 0 ? Browser.adsText(browser.adsRemoved) : L("Proteção"), "checkmark.shield") {
                        browser.showProtection = true
                    }
                    // só quando está ligado, para se perceber e poder desligar
                    if browser.isFloating {
                        Toggle(isOn: Binding(get: { browser.isFloating }, set: { _ in browser.toggleFloating() })) {
                            Label("Sempre no topo", systemImage: "pin")
                        }
                    }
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
    @AppStorage(Pref.hideShorts, store: TestMode.defaults) private var hideShorts = true
    @AppStorage(Pref.hideComments, store: TestMode.defaults) private var hideComments = false
    @AppStorage(Pref.hideRelated, store: TestMode.defaults) private var hideRelated = false
    @AppStorage(Pref.lightPlayer, store: TestMode.defaults) private var lightPlayer = true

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
