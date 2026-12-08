import SwiftUI

/// Definições (⌘,): as preferências por omissão, num só sítio, como nas apps da Apple.
struct SettingsView: View {
    /// Abre no último separador usado
    @AppStorage("settingsTab") private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings().tabItem { Label("Geral", systemImage: "gearshape") }.tag("general")
            AccountsTab().tabItem { Label("Contas", systemImage: "person.2") }.tag("accounts")
            HomeTab().tabItem { Label("Início", systemImage: "house") }.tag("home")
            PlaybackSettings().tabItem { Label("Reprodução", systemImage: "play.rectangle") }.tag("playback")
            FilterSettings().tabItem { Label("Filtros", systemImage: "line.3.horizontal.decrease.circle") }.tag("filters")
        }
        .frame(width: 580, height: 540)
    }
}

private struct AccountsTab: View {
    var body: some View { Form { AccountsSettings() }.formStyle(.grouped) }
}

private struct HomeTab: View {
    var body: some View { Form { HomeShelvesSettings() }.formStyle(.grouped) }
}

private struct GeneralSettings: View {
    @AppStorage(Pref.appearance) private var appearance = Appearance.system.rawValue
    @AppStorage(Pref.notifyNewVideos) private var notify = true
    @AppStorage(Pref.menuBarPlayer) private var menuBarPlayer = false
    @AppStorage(Pref.checkUpdates) private var checkUpdates = true
    @AppStorage(Pref.spotlight) private var spotlight = true
    @ObservedObject private var updates = UpdateChecker.shared

    var body: some View {
        Form {
            Section {
                ThemePicker(selection: $appearance)
            } header: {
                SettingsHeader(title: "Aspeto", symbol: "paintbrush.fill", color: .indigo)
            } footer: {
                Text("Automático segue o tema do macOS. Nas páginas completas do YouTube, a opção “Aspeto” da tua conta tem de estar em “Usar tema do dispositivo”.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Os meus vídeos na pesquisa do Spotlight", isOn: $spotlight)
                    .onChange(of: spotlight) { if !spotlight { SpotlightIndex.clear() } }
            } header: {
                SettingsHeader(title: "Spotlight", symbol: "magnifyingglass", color: .gray)
            } footer: {
                Text("Histórico, gostos, Ver mais tarde e o que viste no Lumen aparecem no Spotlight (⌘ espaço); escolher um abre o vídeo. Fica só neste Mac.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Avisar quando houver uma versão nova", isOn: $checkUpdates)
                HStack {
                    Text("Versão \(updates.current)").foregroundStyle(.secondary)
                    Spacer()
                    if updates.checking { ProgressView().controlSize(.small) }
                    Button("Procurar atualizações") { updates.check(manual: true) }
                }
            } header: {
                SettingsHeader(title: "Atualizações", symbol: "arrow.down.circle.fill", color: .blue)
            } footer: {
                Text("Uma vez por dia, o Lumen vê no GitHub se há uma versão nova e avisa no Início. Não envia nada sobre ti.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Controlo do Lumen na barra de menus", isOn: $menuBarPlayer)
            } header: {
                SettingsHeader(title: "Barra de menus", symbol: "menubar.rectangle", color: .purple)
            } footer: {
                Text("O macOS já mostra «A tocar» na barra de menus para qualquer vídeo. O controlo do Lumen junta a capa, a barra de tempo, ⟲10 / ⟳10 e «Só áudio».")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Avisar de vídeos novos das subscrições", isOn: $notify)
                    .onChange(of: notify) { NewVideoNotifier.shared.preferenceChanged() }
            } header: {
                SettingsHeader(title: "Notificações", symbol: "bell.badge.fill", color: .red)
            } footer: {
                Text("Enquanto o Lumen estiver aberto, vê as tuas subscrições a cada 30 minutos e mostra um aviso do macOS por cada vídeo novo ou direto. Clicar no aviso abre o vídeo.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct PlaybackSettings: View {
    @AppStorage(Pref.lightPlayer) private var lightPlayer = true
    @AppStorage(Pref.autoplay) private var autoplay = true
    @AppStorage(Pref.preferredQuality) private var quality = "auto"
    @AppStorage(Pref.captionsDefault) private var captions = "youtube"
    @AppStorage(Pref.miniPlayer) private var miniPlayer = true

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $lightPlayer) {
                    Text("Leitor leve")
                    Text("Usa cerca de 3× menos memória: os vídeos abrem só com o leitor, sem o site completo.")
                }
            } header: {
                SettingsHeader(title: "Leitor", symbol: "play.rectangle.fill", color: .green)
            }
            Section {
                Toggle("Reprodução automática", isOn: $autoplay)
                Toggle("Continuar num mini-leitor ao sair do vídeo", isOn: $miniPlayer)
                Picker("Qualidade preferida", selection: $quality) {
                    Text("Automática").tag("auto")
                    Text("2160p (4K)").tag("hd2160")
                    Text("1440p").tag("hd1440")
                    Text("1080p").tag("hd1080")
                    Text("720p").tag("hd720")
                    Text("480p").tag("large")
                }
                Picker("Legendas", selection: $captions) {
                    Text("Como no YouTube").tag("youtube")
                    Text("Desligadas por omissão").tag("off")
                }
            } header: {
                SettingsHeader(title: "Reprodução", symbol: "play.circle.fill", color: .orange)
            } footer: {
                Text("A qualidade escolhida é o máximo: se o vídeo não a tiver, usa a melhor abaixo. Em Baixo consumo os vídeos ficam no máximo em 720p (H.264), as imagens carregam mais leves e o destaque do Início não roda sozinho, para gastar menos bateria.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct FilterSettings: View {
    @AppStorage(Pref.hideShorts) private var hideShorts = true
    @AppStorage(Pref.hideComments) private var hideComments = false
    @AppStorage(Pref.hideRelated) private var hideRelated = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 22)).foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Anúncios bloqueados").fontWeight(.semibold)
                        Text("Sempre, em todo o lado: no Início, nos vídeos e nas páginas completas.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
            Section {
                Toggle("Shorts", isOn: $hideShorts)
                Toggle("Comentários", isOn: $hideComments)
                Toggle("Sugestões ao lado do vídeo", isOn: $hideRelated)
            } header: {
                SettingsHeader(title: "Páginas completas", symbol: "safari.fill", color: .blue,
                               subtitle: "Nas páginas completas do YouTube, esconder")
            }
            SponsorBlockSettings()
            BlockedChannelsSettings()
        }
        .formStyle(.grouped)
    }
}

/// Partes a saltar (SponsorBlock): interruptor geral e uma opção por tipo de parte.
private struct SponsorBlockSettings: View {
    @AppStorage(Pref.sponsorBlock) private var on = true

    var body: some View {
        Section {
            Toggle("Saltar partes marcadas pela comunidade", isOn: $on)
            if on {
                ForEach(SponsorBlock.Category.allCases, id: \.self) { c in
                    CategoryToggle(category: c)
                }
            }
        } header: {
            SettingsHeader(title: "Saltar partes dos vídeos", symbol: "forward.fill", color: .teal)
        } footer: {
            Text("Usa o SponsorBlock, uma base de dados pública feita pela comunidade. Só é enviado o início de um código do vídeo, por isso o serviço não sabe o que estás a ver. As partes aparecem marcadas na barra de tempo; cada uma só é saltada uma vez, por isso podes voltar atrás para a ver.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}

private struct CategoryToggle: View {
    let category: SponsorBlock.Category
    @AppStorage private var on: Bool

    init(category: SponsorBlock.Category) {
        self.category = category
        _on = AppStorage(wrappedValue: category.onByDefault, category.prefKey)
    }

    var body: some View {
        Toggle(isOn: $on) {
            HStack(spacing: 8) {
                Circle().fill(category.color).frame(width: 8, height: 8)
                Text(category.title)
            }
        }
    }
}

/// Canais escondidos das recomendações, com "Mostrar de novo".
private struct BlockedChannelsSettings: View {
    @ObservedObject private var list = ChannelBlocklist.shared

    var body: some View {
        Section {
            if list.entries.isEmpty {
                Text("Nenhum. Para esconder um canal, clica com o botão direito num vídeo e escolhe «Não mostrar este canal».")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ForEach(list.entries) { e in
                HStack {
                    Label(e.name.isEmpty ? (e.path ?? "Canal") : e.name, systemImage: "hand.raised")
                    Spacer()
                    Button("Mostrar de novo") { list.unblock(e) }
                }
            }
        } header: {
            SettingsHeader(title: "Canais escondidos", symbol: "hand.raised.fill", color: .red)
        } footer: {
            Text("Não aparecem no Início, nas categorias, na pesquisa nem em «A seguir». As tuas subscrições e listas não mudam.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}

/// Filas do Início: mostrar ou esconder cada uma e mudar a ordem.
@MainActor
private final class ShelvesState: ObservableObject {
    @Published var layout = HomeModel.shelfLayout()
    func save() { HomeModel.saveShelfLayout(layout) }
}

private struct HomeShelvesSettings: View {
    @StateObject private var state = ShelvesState()

    var body: some View {
        Section {
            ForEach(Array(state.layout.enumerated()), id: \.element.kind) { i, item in
                HStack {
                    Toggle(isOn: Binding(
                        get: { state.layout[i].visible },
                        set: { state.layout[i].visible = $0; state.save() })) {
                        Label {
                            Text(HomeModel.shelfChoices.first { $0.kind == item.kind }?.title ?? "")
                        } icon: {
                            Image(systemName: symbol(item.kind)).foregroundStyle(Color.accentColor).frame(width: 22)
                        }
                    }
                    Spacer()
                    Button { move(i, -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(i == 0)
                        .accessibilityLabel("Subir")
                    Button { move(i, 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(i == state.layout.count - 1)
                        .accessibilityLabel("Descer")
                }
                .buttonStyle(.borderless)
            }
        } header: {
            SettingsHeader(title: "Filas do Início", symbol: "house.fill", color: .blue)
        } footer: {
            Text("O destaque e as categorias ficam sempre no topo.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private func symbol(_ k: Shelf.Kind) -> String {
        switch k {
        case .continueWatching: "play.circle"
        case .forYou: "sparkles"
        case .subscriptions: "person.2"
        case .watchLater: "clock"
        default: "rectangle.stack"
        }
    }

    private func move(_ i: Int, _ d: Int) {
        let j = i + d
        guard state.layout.indices.contains(j) else { return }
        withAnimation(.snappy) { state.layout.swapAt(i, j) }
        state.save()
    }
}

/// Contas do YouTube neste Mac: qual está em uso, juntar outra e remover.
private struct AccountsSettings: View {
    @EnvironmentObject var browser: Browser
    @StateObject private var confirm = RemoveConfirm()

    var body: some View {
        Section {
            ForEach(browser.accounts) { a in
                let active = a.id == browser.activeAccountId
                HStack(spacing: 12) {
                    ChannelAvatar(url: a.photo.flatMap(URL.init(string:)), name: a.name, size: 38)
                        .overlay(alignment: .bottomTrailing) {
                            if active {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.white, Color.accentColor)
                                    .background(Circle().fill(Color(nsColor: .windowBackgroundColor)).padding(-1.5))
                                    .offset(x: 3, y: 3)
                            }
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.name).fontWeight(.medium)
                        Text(a.handle.isEmpty ? L("Sem canal") : a.handle)
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if active {
                        Text("Em uso")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                    } else {
                        Button("Usar") { browser.switchAccount(to: a.id) }
                            .buttonBorderShape(.capsule)
                    }
                    if a.id != Accounts.defaultId {
                        Menu {
                            Button("Remover deste Mac…", systemImage: "trash", role: .destructive) { confirm.account = a }
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.system(size: 15))
                        }
                        .menuStyle(.button)
                        .buttonStyle(.borderless)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Mais opções para \(a.name)")
                    }
                }
                .padding(.vertical, 3)
            }
            Button { browser.addAccount() } label: {
                Label("Juntar outra conta…", systemImage: "plus.circle.fill")
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.borderless)
        } header: {
            SettingsHeader(title: "Contas do YouTube", symbol: "person.crop.circle.fill", color: .cyan)
        } footer: {
            Text("Cada conta tem a sua sessão: mudar de conta não termina nenhuma. Também podes mudar no menu ⋯ da barra.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .confirmationDialog(L("Remover %@ deste Mac?", confirm.account?.name ?? ""),
                            isPresented: Binding(get: { confirm.account != nil }, set: { if !$0 { confirm.account = nil } })) {
            Button("Remover", role: .destructive) { if let a = confirm.account { browser.removeAccount(a) } }
        } message: {
            Text("A sessão desta conta termina no Lumen. A conta do YouTube não é apagada.")
        }
        if browser.accounts.count >= 2 {
            Section {
                Toggle(isOn: Binding(
                    get: { UserDefaults.standard.bool(forKey: Pref.askProfile) },
                    set: { UserDefaults.standard.set($0, forKey: Pref.askProfile) })) {
                    Text("Perguntar «Quem está a ver?» ao abrir")
                    Text("Mostra os perfis cada vez que abres o Lumen.")
                }
            }
        }
    }
}

@MainActor
private final class RemoveConfirm: ObservableObject {
    @Published var account: YTAccount?
}

/// Tema em cartões com uma janela em miniatura, como em Definições do Sistema › Aspeto.
private struct ThemePicker: View {
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 18) {
            ForEach(Appearance.allCases) { a in
                let on = selection == a.rawValue
                Button { selection = a.rawValue } label: {
                    VStack(spacing: 8) {
                        ThemeThumb(kind: a)
                            .frame(width: 112, height: 72)
                            .clipShape(.rect(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.12)))
                            .padding(3)
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.accentColor, lineWidth: 3).opacity(on ? 1 : 0))
                        Text(a.title)
                            .font(.system(size: 12, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(a.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .animation(.smooth(duration: 0.2), value: selection)
    }
}

/// Janela em miniatura: barra, uma fila de cartões e o destaque, em claro ou escuro (automático: metade de cada).
private struct ThemeThumb: View {
    let kind: Appearance

    var body: some View {
        switch kind {
        case .light: mock(dark: false)
        case .dark: mock(dark: true)
        case .system:
            ZStack {
                mock(dark: false)
                mock(dark: true).mask(
                    GeometryReader { g in
                        Path { p in
                            p.move(to: CGPoint(x: g.size.width * 0.62, y: 0))
                            p.addLine(to: CGPoint(x: g.size.width, y: 0))
                            p.addLine(to: CGPoint(x: g.size.width, y: g.size.height))
                            p.addLine(to: CGPoint(x: g.size.width * 0.38, y: g.size.height))
                        }
                    })
            }
        }
    }

    private func mock(dark: Bool) -> some View {
        let bg = dark ? Color(white: 0.11) : Color(white: 0.97)
        let card = dark ? Color(white: 0.24) : Color(white: 0.85)
        let bar = dark ? Color(white: 0.17) : Color.white
        return VStack(spacing: 5) {
            HStack(spacing: 3) {
                ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.85)).frame(width: 5, height: 5) }
                Spacer()
                Capsule().fill(card).frame(width: 28, height: 6)
            }
            .padding(.horizontal, 7).frame(height: 13).background(bar)
            RoundedRectangle(cornerRadius: 4)
                .fill(LinearGradient(colors: [Color(red: 0.45, green: 0.32, blue: 1), Color(red: 1, green: 0.33, blue: 0.63)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing).opacity(dark ? 0.8 : 0.7))
                .frame(height: 24)
                .padding(.horizontal, 7)
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: 2).fill(card).frame(height: 14) }
            }
            .padding(.horizontal, 7)
            Spacer(minLength: 0)
        }
        .background(bg)
    }
}

/// Cabeçalho de secção (por cima do cartão): ícone num quadrado colorido e o título, como nas Definições do Sistema.
struct SettingsHeader: View {
    let title: String
    let symbol: String
    let color: Color
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(color.gradient, in: .rect(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(L(title)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                if let subtitle { Text(L(subtitle)).font(.system(size: 11)).foregroundStyle(.secondary) }
            }
        }
        .textCase(nil)
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
