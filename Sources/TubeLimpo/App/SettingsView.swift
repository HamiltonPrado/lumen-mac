import SwiftUI

/// Definições (⌘,): as preferências por omissão, num só sítio, como nas apps da Apple.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Geral", systemImage: "gearshape") }
            PlaybackSettings().tabItem { Label("Reprodução", systemImage: "play.rectangle") }
            FilterSettings().tabItem { Label("Filtros", systemImage: "line.3.horizontal.decrease.circle") }
        }
        .frame(width: 520, height: 560)
        .scenePadding()
    }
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
                SettingsHeader(title: "Aspeto", symbol: "paintbrush.fill", color: .indigo)
                Picker("Tema", selection: $appearance) {
                    ForEach(Appearance.allCases) { a in Label(a.title, systemImage: a.symbol).tag(a.rawValue) }
                }
                .pickerStyle(.inline)
            } footer: {
                Text("Automático segue o tema do macOS. Nas páginas completas do YouTube, a opção “Aspeto” da tua conta tem de estar em “Usar tema do dispositivo”.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            AccountsSettings()
            HomeShelvesSettings()
            Section {
                SettingsHeader(title: "Spotlight", symbol: "magnifyingglass", color: .gray)
                Toggle("Os meus vídeos na pesquisa do Spotlight", isOn: $spotlight)
                    .onChange(of: spotlight) { if !spotlight { SpotlightIndex.clear() } }
            } footer: {
                Text("Histórico, gostos, Ver mais tarde e o que viste no Lumen aparecem no Spotlight (⌘ espaço); escolher um abre o vídeo. Fica só neste Mac.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Section {
                SettingsHeader(title: "Atualizações", symbol: "arrow.down.circle.fill", color: .blue)
                Toggle("Avisar quando houver uma versão nova", isOn: $checkUpdates)
                HStack {
                    Text("Versão \(updates.current)").foregroundStyle(.secondary)
                    Spacer()
                    if updates.checking { ProgressView().controlSize(.small) }
                    Button("Procurar atualizações") { updates.check(manual: true) }
                }
            } footer: {
                Text("Uma vez por dia, o Lumen vê no GitHub se há uma versão nova e avisa no Início. Não envia nada sobre ti.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Section {
                SettingsHeader(title: "Barra de menus", symbol: "menubar.rectangle", color: .purple)
                Toggle("Controlo do Lumen na barra de menus", isOn: $menuBarPlayer)
            } footer: {
                Text("O macOS já mostra «A tocar» na barra de menus para qualquer vídeo. O controlo do Lumen junta a capa, a barra de tempo, ⟲10 / ⟳10 e «Só áudio».")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Section {
                SettingsHeader(title: "Notificações", symbol: "bell.badge.fill", color: .red)
                Toggle("Avisar de vídeos novos das subscrições", isOn: $notify)
                    .onChange(of: notify) { NewVideoNotifier.shared.preferenceChanged() }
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
                SettingsHeader(title: "Leitor", symbol: "play.rectangle.fill", color: .green)
                Toggle("Leitor leve", isOn: $lightPlayer)
                Text("Usa cerca de 3× menos memória: os vídeos abrem só com o leitor, sem o site completo.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Section {
                SettingsHeader(title: "Reprodução", symbol: "play.circle.fill", color: .orange)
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
                SettingsHeader(title: "Anúncios", symbol: "checkmark.shield.fill", color: .green)
                Label("Os anúncios são sempre bloqueados, em todo o lado.", systemImage: "checkmark.shield.fill")
                    .foregroundStyle(.green)
            }
            Section {
                SettingsHeader(title: "Páginas completas", symbol: "safari.fill", color: .blue,
                               subtitle: "Nas páginas completas do YouTube, esconder")
                Toggle("Shorts", isOn: $hideShorts)
                Toggle("Comentários", isOn: $hideComments)
                Toggle("Sugestões ao lado do vídeo", isOn: $hideRelated)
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
            SettingsHeader(title: "Saltar partes dos vídeos", symbol: "forward.fill", color: .teal)
            Toggle("Saltar partes marcadas pela comunidade", isOn: $on)
            if on {
                ForEach(SponsorBlock.Category.allCases, id: \.self) { c in
                    CategoryToggle(category: c)
                }
            }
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
            SettingsHeader(title: "Canais escondidos", symbol: "hand.raised.fill", color: .red)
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
            SettingsHeader(title: "Filas do Início", symbol: "house.fill", color: .blue)
            ForEach(Array(state.layout.enumerated()), id: \.element.kind) { i, item in
                HStack {
                    Toggle(HomeModel.shelfChoices.first { $0.kind == item.kind }?.title ?? "", isOn: Binding(
                        get: { state.layout[i].visible },
                        set: { state.layout[i].visible = $0; state.save() }))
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
        } footer: {
            Text("O destaque e as categorias ficam sempre no topo.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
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

    var body: some View {
        Section {
            SettingsHeader(title: "Contas do YouTube", symbol: "person.crop.circle.fill", color: .cyan)
            ForEach(browser.accounts) { a in
                HStack(spacing: 10) {
                    ChannelAvatar(url: a.photo.flatMap(URL.init(string:)), name: a.name, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(a.name)
                        if !a.handle.isEmpty { Text(a.handle).font(.system(size: 11)).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if a.id == browser.activeAccountId {
                        Text("Em uso").font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        Button("Usar") { browser.switchAccount(to: a.id) }
                    }
                    if a.id != Accounts.defaultId {
                        Button("Remover", role: .destructive) { browser.removeAccount(a) }
                    }
                }
            }
            Button("Juntar outra conta…") { browser.addAccount() }
            if browser.accounts.count >= 2 {
                Toggle("Perguntar «Quem está a ver?» ao abrir", isOn: Binding(
                    get: { UserDefaults.standard.bool(forKey: Pref.askProfile) },
                    set: { UserDefaults.standard.set($0, forKey: Pref.askProfile) }))
            }
        } footer: {
            Text("Cada conta tem a sua sessão: mudar de conta não termina nenhuma. Também podes mudar no menu ⋯ da barra.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}

/// Cabeçalho de secção como nas Definições do Sistema: ícone branco num quadrado colorido e o título.
struct SettingsHeader: View {
    let title: String
    let symbol: String
    let color: Color
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(color.gradient, in: .rect(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 1) {
                Text(L(title)).font(.system(size: 13, weight: .semibold))
                if let subtitle { Text(L(subtitle)).font(.system(size: 11)).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
