import SwiftUI

/// Ações por baixo do vídeo: Gosto (com o número), Guardar em Ver mais tarde, Partilhar e "mais".
/// Cada uma é uma cápsula com nome (como no site); o que está ativo fica preenchido.
/// Em janelas estreitas os nomes saem e ficam só os ícones.
struct ActionCapsule: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var actions: VideoActionsModel
    let video: Video

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(labels: true)
            row(labels: false)
        }
    }

    private func row(labels: Bool) -> some View {
        HStack(spacing: 8) {
            like(labels: labels)
            if browser.home.loggedIn { watchLater(labels: labels) }
            Button { ShareMenu.popUp(video: video, browser: browser) } label: {
                ActionLabel(symbol: "square.and.arrow.up", title: labels ? L("Partilhar") : nil)
            }
            .buttonStyle(ActionPillStyle())
            .help("Partilhar ou copiar o link")
            .accessibilityLabel("Partilhar")
            Button { more() } label: { ActionLabel(symbol: "ellipsis", title: nil) }
                .buttonStyle(ActionPillStyle(round: true))
                .help("Mais opções")
                .accessibilityLabel("Mais opções")
        }
        .fixedSize()
    }

    @ViewBuilder private func like(labels: Bool) -> some View {
        if let s = actions.state, s.videoId == video.id {
            Button { browser.toggleLike() } label: {
                HStack(spacing: 6) {
                    Image(systemName: s.liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                        .symbolEffect(.bounce, value: s.liked)
                        .contentTransition(.symbolEffect(.replace))
                    if !s.likeCount.isEmpty {
                        Text(s.likeCount).monospacedDigit().contentTransition(.numericText())
                    } else if labels {
                        Text("Gosto")
                    }
                }
            }
            .buttonStyle(ActionPillStyle(active: s.liked))
            .disabled(actions.busy)
            .help(s.liked ? "Retirar o gosto" : "Gosto")
            .accessibilityLabel(s.liked ? "Gosto, ativo" : "Gosto")
            .accessibilityValue(s.likeCount)
            .transition(.opacity)
        }
    }

    private func watchLater(labels: Bool) -> some View {
        let saved = browser.isInWatchLater(video.id)
        return Button { browser.toggleWatchLater(video) } label: {
            ActionLabel(symbol: saved ? "clock.fill" : "clock",
                        title: labels ? (saved ? L("Guardado") : L("Guardar")) : nil)
        }
        .buttonStyle(ActionPillStyle(active: saved))
        .help(saved ? "Remover de Ver mais tarde" : "Guardar em Ver mais tarde")
        .accessibilityLabel(saved ? L("Guardado em Ver mais tarde") : L("Guardar em Ver mais tarde"))
    }

    private func more() {
        let menu = NSMenu()
        if browser.home.loggedIn {
            menu.addItem(ClosureItem(L("Guardar em playlist…"), symbol: "folder.badge.plus") { browser.saveToPlaylist(video) })
        }
        menu.addItem(ClosureItem(L("Abrir no navegador"), symbol: "safari") { NSWorkspace.shared.open(video.watchURL) })
        menu.addItem(.separator())
        menu.addItem(ClosureItem(L("Página completa do YouTube"), symbol: "arrow.up.right.square") { browser.openFullPage() })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

/// Ícone + nome (o nome é opcional)
private struct ActionLabel: View {
    let symbol: String
    let title: String?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).contentTransition(.symbolEffect(.replace))
            if let title { Text(title) }
        }
    }
}

/// Cápsula de uma ação: fundo suave, realça ao passar o rato e ao carregar;
/// ativa (gosto dado, guardado) fica preenchida com a cor da app
struct ActionPillStyle: ButtonStyle {
    var active = false
    var round = false

    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, active: active, round: round)
    }

    private struct PillBody: View {
        let configuration: ButtonStyle.Configuration
        let active: Bool
        let round: Bool
        @StateObject private var hover = HoverState()
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            let base: Double = configuration.isPressed ? 0.18 : (hover.on ? 0.13 : 0.08)
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? Color.white : Color.primary)
                .frame(minWidth: round ? 20 : nil, minHeight: 20)
                .padding(.horizontal, round ? 8 : 14)
                .padding(.vertical, 8)
                .background {
                    if active {
                        Capsule().fill(Color.accentColor.opacity(configuration.isPressed ? 0.8 : (hover.on ? 0.92 : 1)))
                    } else {
                        Capsule().fill(.primary.opacity(base))
                    }
                }
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .opacity(enabled ? 1 : 0.45)
                .animation(.smooth(duration: 0.15), value: active)
                .animation(.smooth(duration: 0.12), value: configuration.isPressed)
                .onHover { h in withAnimation(.smooth(duration: 0.12)) { hover.on = h } }
        }
    }
}

/// Menu de partilha: os serviços do macOS (Mensagens, AirDrop, Mail…) para o link,
/// e o mesmo a partir do momento atual (o link leva &t=), mais copiar o link.
@MainActor
enum ShareMenu {
    /// Os pickers têm de viver enquanto o menu está aberto
    private static var pickers: [NSSharingServicePicker] = []

    static func popUp(video: Video, browser: Browser) {
        let url = video.watchURL
        let t = Int(browser.player.time)
        let atTime = !browser.player.live && t >= 5 && browser.lightVideo?.id == video.id
        let timed = URL(string: url.absoluteString + "&t=\(t)s") ?? url
        let clock = PlayerState.clock(Double(t))

        let menu = NSMenu()
        pickers = [NSSharingServicePicker(items: [url])]
        let share = pickers[0].standardShareMenuItem
        share.title = L("Partilhar")
        menu.addItem(share)
        if atTime {
            let p = NSSharingServicePicker(items: [timed])
            pickers.append(p)
            let item = p.standardShareMenuItem
            item.title = L("Partilhar a partir de %@", clock)
            item.image = NSImage(systemSymbolName: "clock", accessibilityDescription: nil)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ClosureItem(L("Copiar link"), symbol: "link") { browser.copyLink() })
        if atTime {
            menu.addItem(ClosureItem(L("Copiar link a partir de %@", clock), symbol: "clock") { browser.copyLinkAtTime() })
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}
