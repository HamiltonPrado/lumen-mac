import AppKit
import SwiftUI

// MARK: - Barra de ferramentas (Liquid Glass)

struct Toolbar: ToolbarContent {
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

        // Ferramentas: proteção (verde, com o número de anúncios bloqueados) e tema, num grupo
        ToolbarItem(placement: .primaryAction) {
            Button {
                browser.showProtection.toggle()
            } label: {
                // com anúncios bloqueados mostra o número ao lado do escudo
                Label {
                    Text(browser.adsRemoved > 0 ? browser.adsRemoved.formatted() : L("Proteção"))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(browser.adsRemoved)))
                } icon: {
                    Image(systemName: "checkmark.shield.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .green)
                        .symbolEffect(.bounce, value: browser.adsRemoved)
                }
                .labelStyle(AdsLabelStyle(showCount: browser.adsRemoved > 0))
                .animation(.snappy, value: browser.adsRemoved)
            }
            .help(Browser.adsText(browser.adsRemoved))
            .popover(isPresented: $browser.showProtection, arrowEdge: .bottom) {
                ProtectionPopover()
                    .environmentObject(browser)
            }
        }

        ToolbarItem(placement: .primaryAction) {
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
        }

        ToolbarSpacer(.fixed, placement: .primaryAction)

        // A conta: a foto de perfil abre o menu da conta, da biblioteca e do resto
        ToolbarItem(placement: .primaryAction) {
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
                if let img = browser.accountImage {
                    Label {
                        Text(browser.activeAccount?.name ?? L("Conta"))
                    } icon: {
                        Image(nsImage: img).renderingMode(.original)
                    }
                } else {
                    Label("Conta", systemImage: "person.crop.circle")
                }
            }
            .menuIndicator(.hidden)
            .help(browser.activeAccount.map { L("Conta: %@", $0.name) } ?? L("Conta"))
        }
    }
}

/// Escudo sozinho, ou escudo + número quando já há anúncios bloqueados
private struct AdsLabelStyle: LabelStyle {
    let showCount: Bool
    func makeBody(configuration: Configuration) -> some View {
        if showCount {
            HStack(spacing: 5) {
                configuration.icon
                configuration.title.font(.system(size: 12, weight: .semibold))
            }
        } else {
            configuration.icon
        }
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
