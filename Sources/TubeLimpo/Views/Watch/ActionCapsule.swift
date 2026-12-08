import SwiftUI

/// Gosto, Ver mais tarde, link e "mais" numa só cápsula (em vez de quatro botões soltos)
struct ActionCapsule: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var actions: VideoActionsModel
    let video: Video

    var body: some View {
        HStack(spacing: 0) {
            AccountButtons.Like(model: browser.actions, videoId: video.id)
                .buttonStyle(CapsuleSegmentStyle())
            if actions.state?.videoId == video.id { divider }
            if browser.home.loggedIn {
                let saved = browser.isInWatchLater(video.id)
                Button { browser.toggleWatchLater(video) } label: {
                    Image(systemName: saved ? "clock.fill" : "clock")
                        .foregroundStyle(saved ? Color.accentColor : .primary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(CapsuleSegmentStyle())
                .help(saved ? "Remover de Ver mais tarde" : "Guardar em Ver mais tarde")
                .accessibilityLabel(saved ? "Guardado em Ver mais tarde" : "Guardar em Ver mais tarde")
                divider
            }
            Button { ShareMenu.popUp(video: video, browser: browser) } label: { Image(systemName: "square.and.arrow.up") }
                .buttonStyle(CapsuleSegmentStyle())
                .help("Partilhar ou copiar o link")
                .accessibilityLabel("Partilhar")
            divider
            Button {
                let menu = NSMenu()
                if browser.home.loggedIn {
                    menu.addItem(ClosureItem(L("Guardar em playlist…"), symbol: "folder.badge.plus") { browser.saveToPlaylist(video) })
                }
                menu.addItem(ClosureItem(L("Abrir no navegador"), symbol: "safari") { NSWorkspace.shared.open(video.watchURL) })
                menu.addItem(.separator())
                menu.addItem(ClosureItem(L("Página completa do YouTube"), symbol: "arrow.up.right.square") { browser.openFullPage() })
                menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            } label: {
                Image(systemName: "ellipsis")
            }
            .buttonStyle(CapsuleSegmentStyle())
            .help("Mais opções")
            .accessibilityLabel("Mais opções")
        }
        .font(.system(size: 14, weight: .medium))
        .background(.primary.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.06), lineWidth: 0.5))
        .fixedSize()
    }

    private var divider: some View {
        Rectangle().fill(.primary.opacity(0.12)).frame(width: 1, height: 18)
    }
}

/// Um segmento da cápsula de ações: realça ao passar o rato e ao carregar
struct CapsuleSegmentStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SegmentBody(configuration: configuration)
    }

    private struct SegmentBody: View {
        let configuration: ButtonStyle.Configuration
        @StateObject private var hover = HoverState()
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .frame(minWidth: 20, minHeight: 20)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.primary.opacity(configuration.isPressed ? 0.12 : (hover.on ? 0.07 : 0)), in: Capsule())
                .contentShape(Capsule())
                .opacity(enabled ? 1 : 0.45)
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
