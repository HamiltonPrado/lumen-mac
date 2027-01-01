import SwiftUI

struct NotificationSettings: View {
    @AppStorage(Pref.notifyNewVideos, store: TestMode.defaults) private var notify = true
    @EnvironmentObject private var background: BackgroundLaunch

    var body: some View {
        Section {
            Toggle(isOn: $notify) {
                Text("Avisar de vídeos novos dos canais com o sininho")
                Text("Só dos canais com o sininho do YouTube em «Todas».")
            }
            .onChange(of: notify) { NewVideoNotifier.shared.preferenceChanged() }
            .help("Só dos canais em que o sininho do YouTube está em «Todas». Enquanto o Lumen estiver aberto, vê-os a cada 30 minutos e mostra um aviso do macOS por cada vídeo novo ou direto. Clicar no aviso abre o vídeo.")
            Toggle(isOn: Binding(get: { background.enabled }, set: { background.setEnabled($0) })) {
                Text("Abrir ao iniciar sessão, em segundo plano")
                Text("Sem janela nem ícone na Dock. ⌘Q fecha-o de vez.")
            }
            .disabled(!notify && !background.enabled)
            .help("Em segundo plano, o Lumen arranca com o Mac sem janela nem ícone na Dock e continua a ver os canais com o sininho. Fechar a janela volta a escondê-lo; ⌘Q fecha-o de vez.")
            if background.needsApproval {
                Text("Falta autorizar em Definições do Sistema › Geral › Início de sessão e extensões.")
                    .font(.system(size: 12)).foregroundStyle(.orange)
            }
        }
    }
}

/// O que liga o Lumen ao macOS, as atualizações e repor as definições.
struct MacSettings: View {
    @AppStorage(Pref.menuBarPlayer, store: TestMode.defaults) private var menuBarPlayer = false
    @AppStorage(Pref.checkUpdates, store: TestMode.defaults) private var checkUpdates = true
    @AppStorage(Pref.spotlight, store: TestMode.defaults) private var spotlight = true
    @ObservedObject private var updates = UpdateChecker.shared
    @StateObject private var ask = ResetConfirm()

    var body: some View {
        Section {
            Toggle("Os meus vídeos na pesquisa do Spotlight", isOn: $spotlight)
                .onChange(of: spotlight) { if !spotlight { SpotlightIndex.clear() } }
                .help("Histórico, gostos, Ver mais tarde e o que viste no Lumen aparecem no Spotlight (⌘ espaço); escolher um abre o vídeo. Fica só neste Mac.")
            Toggle("Controlo do Lumen na barra de menus", isOn: $menuBarPlayer)
                .help("O macOS já mostra «A tocar» na barra de menus para qualquer vídeo. O controlo do Lumen junta a capa, a barra de tempo, ⟲10 / ⟳10 e «Só áudio».")
        }
        Section {
            Toggle("Avisar quando houver uma versão nova", isOn: $checkUpdates)
                .help("Uma vez por dia, o Lumen vê no GitHub se há uma versão nova e avisa no Início. Não envia nada sobre ti.")
            HStack {
                Text("Versão \(updates.current)").foregroundStyle(.secondary)
                Spacer()
                if updates.checking { ProgressView().controlSize(.small) }
                Button("Procurar atualizações") { updates.check(manual: true) }
            }
        }
        Section {
            Button("Repor definições…") { ask.reset = true }
                .confirmationDialog("Repor as definições de origem?", isPresented: $ask.reset) {
                    Button("Repor", role: .destructive) { SettingsReset.run() }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("As contas, o histórico e os canais e palavras escondidos ficam como estão.")
                }
        }
    }
}

@MainActor
private final class ResetConfirm: ObservableObject {
    @Published var reset = false
}

/// Volta às opções de origem: só as que se escolhem nesta janela.
@MainActor
enum SettingsReset {
    static let keys = [Pref.appearance, Pref.accent, Pref.cardSize, Pref.videoTint, Pref.heroStyle, Pref.homeShelves,
                       Pref.preferredQuality, Pref.autoplay, Pref.miniPlayer, Pref.hoverVideo, Pref.originalAudio, Pref.pauseOnLock, Pref.pauseOnUnplug, Pref.pipOnMinimize,
                       Pref.lightPlayer,
                       Pref.captionsDefault, Pref.captionSize, Pref.captionBackground, Pref.sponsorBlock,
                       Pref.hideShorts, Pref.hideComments, Pref.hideRelated, Pref.notifyNewVideos,
                       Pref.spotlight, Pref.menuBarPlayer, Pref.checkUpdates, Pref.askProfile]
        + SponsorBlock.Category.allCases.map(\.prefKey)

    static func run() {
        // em teste, TestMode.defaults é um ficheiro à parte: as definições verdadeiras não se perdem
        for k in keys { TestMode.defaults.removeObject(forKey: k) }
        NewVideoNotifier.shared.preferenceChanged()     // a página das notificações não está aberta para o fazer
    }
}
