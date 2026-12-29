import AppKit
import SwiftUI

/// Opções de um vídeo: uma só lista, usada no clique direito e no botão ⋮ dos cartões.
/// Grupos: ver/fila · guardar · partilhar/abrir · esconder.
@MainActor
enum VideoMenu {
    struct Entry {
        let title: String
        let symbol: String
        var destructive = false
        let action: () -> Void
    }

    static func sections(_ v: Video, _ b: Browser, queued: Bool = false) -> [[Entry]] {
        let isCurrent = v.id == b.lightVideo?.id
        let single = v.playlistId == nil   // Mixes e playlists abrem-se; não entram na fila nem em listas
        var play: [Entry] = []
        if !isCurrent { play.append(Entry(title: queued ? L("Tocar agora") : L("Ver"), symbol: "play") { v.isShort ? b.openShorts([v]) : b.open(v) }) }
        if queued {
            play.append(Entry(title: L("Remover da fila"), symbol: "minus.circle") { b.removeFromQueue(v) })
        } else if single, !isCurrent {
            play.append(Entry(title: L("Tocar a seguir"), symbol: "text.line.first.and.arrowtriangle.forward") { b.playNextInQueue(v) })
            play.append(Entry(title: L("Adicionar à fila"), symbol: "text.badge.plus") { b.addToQueue(v) })
        }
        // direto do cartão para a TV; já a ver lá, "Ver" manda-o para a TV
        if !b.isCastingYouTube, single, let tv = b.lastTV {
            play.append(Entry(title: L("Ver em %@", tv.name), symbol: "tv") { b.castTo(tv, video: v) })
        }

        var save: [Entry] = []
        if v.isUpcoming || Reminders.shared.has(v.id) {
            let on = Reminders.shared.has(v.id)
            save.append(Entry(title: on ? L("Cancelar o lembrete") : L("Lembrar-me"), symbol: on ? "bell.slash" : "bell") { Reminders.shared.toggle(v, browser: b) })
        }
        if single, b.home.loggedIn {
            let later = b.isInWatchLater(v.id)
            save.append(Entry(title: later ? L("Remover de Ver mais tarde") : L("Guardar em Ver mais tarde"),
                              symbol: later ? "clock.badge.xmark" : "clock") { b.toggleWatchLater(v) })
            save.append(Entry(title: L("Guardar em playlist…"), symbol: "folder.badge.plus") { b.saveToPlaylist(v) })
        }

        var pick: [Entry] = []
        if b.canSelectVideos, !queued, VideoSelection.accepts(v) {
            let on = b.selection?.contains(v.id) == true
            pick.append(Entry(title: on ? L("Tirar da seleção") : L("Selecionar"), symbol: on ? "circle" : "checkmark.circle") { b.startSelecting(v) })
        }

        var share: [Entry] = [Entry(title: L("Copiar link"), symbol: "link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(v.watchURL.absoluteString, forType: .string)
            b.showToast(L("Link copiado"))
        }]
        if let cp = v.channelPath {
            share.append(Entry(title: L("Ir para o canal"), symbol: "person.crop.square") { b.openChannel(cp, name: v.channel) })
        }
        share.append(Entry(title: L("Abrir no navegador"), symbol: "safari") { NSWorkspace.shared.open(v.watchURL) })

        var hide: [Entry] = []
        if let page = b.nativePage, page.playlistId != nil, single, b.pages.videos.contains(where: { $0.id == v.id }) {
            var edit: [Entry] = []
            if v.setVideoId != nil, b.pages.listFilter.isDefault {   // com outra ordem à vista, "para cima" não queria dizer nada
                edit.append(Entry(title: L("Mover para cima"), symbol: "arrow.up") { b.moveInCurrentPlaylist(v, by: -1) })
                edit.append(Entry(title: L("Mover para baixo"), symbol: "arrow.down") { b.moveInCurrentPlaylist(v, by: 1) })
            }
            edit.append(Entry(title: L("Tirar desta playlist"), symbol: "minus.circle", destructive: true) { b.removeFromCurrentPlaylist(v) })
            hide = edit
        }
        if b.onHistoryPage, single {
            hide.append(Entry(title: L("Remover do histórico"), symbol: "clock.arrow.trianglehead.counterclockwise.rotate.90", destructive: true) { b.removeFromHistory(v) })
        }
        if v.notInterestedToken != nil || b.showingHome, single, !isCurrent, !queued {
            hide.append(Entry(title: L("Não tenho interesse"), symbol: "eye.slash") { b.notInterested(v) })
        }
        if !v.channel.isEmpty, !isCurrent {
            hide.append(Entry(title: L("Não mostrar este canal"), symbol: "hand.raised", destructive: true) { b.blockChannel(of: v) })
        }
        return [play, save, pick, share, hide].filter { !$0.isEmpty }
    }

    /// Menu nativo (para o botão ⋮), aberto onde está o rato
    static func popUp(_ v: Video, _ b: Browser, queued: Bool = false) {
        let menu = NSMenu()
        for (i, section) in sections(v, b, queued: queued).enumerated() {
            if i > 0 { menu.addItem(.separator()) }
            for e in section { menu.addItem(ClosureItem(e.title, symbol: e.symbol, handler: e.action)) }
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

/// Conteúdo do menu de clique direito
struct VideoMenuItems: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    var queued = false

    var body: some View {
        let sections = VideoMenu.sections(video, browser, queued: queued)
        ForEach(sections.indices, id: \.self) { i in
            if i > 0 { Divider() }
            ForEach(sections[i].indices, id: \.self) { j in
                let e = sections[i][j]
                Button(e.title, systemImage: e.symbol, role: e.destructive ? .destructive : nil, action: e.action)
            }
        }
    }
}

/// Botão ⋮ ao lado do título (sempre visível; mais forte ao passar o rato).
/// Usa um gesto com prioridade para não abrir também o vídeo (o cartão inteiro é um botão).
struct VideoMoreButton: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    var queued = false
    let visible: Bool
    /// Em repouso: discreto nos cartões, escondido nas listas apertadas ("A seguir")
    var restOpacity = 0.6
    @StateObject private var hover = HoverState()

    var body: some View {
        Image(systemName: "ellipsis")
            .rotationEffect(.degrees(90))
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(visible || hover.on ? .primary : .secondary)
            .frame(width: 28, height: 28)
            .background(.primary.opacity(hover.on ? 0.1 : 0), in: Circle())
            .contentShape(Circle())
            .opacity(visible || hover.on ? 1 : restOpacity)
            .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
            .highPriorityGesture(TapGesture().onEnded { VideoMenu.popUp(video, browser, queued: queued) })
            .help("Mais opções")
            .accessibilityElement()
            .accessibilityLabel("Mais opções para \(video.title)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { VideoMenu.popUp(video, browser, queued: queued) }
    }
}
