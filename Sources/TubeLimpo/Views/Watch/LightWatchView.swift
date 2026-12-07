import SwiftUI

// Ecrã de vídeo (leitor leve). Escala: espaçamento 8/12/16/24/32 · tipo 12/13/15/17/24 · raio 8/16.

/// Medidas do ecrã de vídeo: leitor o maior possível; em janelas largas "A seguir" fica numa coluna.
struct LightLayout {
    static let sideWidth: CGFloat = 340
    let playerWidth: CGFloat
    let playerHeight: CGFloat
    let wide: Bool          // coluna lateral "A seguir"
    let showUpNextRow: Bool // em janelas estreitas: fila horizontal por baixo

    init(size: CGSize, fullscreen: Bool) {
        if fullscreen {
            wide = false; showUpNextRow = false
            playerWidth = size.width; playerHeight = size.height
            return
        }
        let infoH: CGFloat = 16 + 150
        wide = size.width >= 1100
        if wide {
            let maxW = size.width - 32 * 2 - 24 - Self.sideWidth
            playerWidth = max(480, min(maxW, (size.height - infoH) * 16 / 9))
            showUpNextRow = false
        } else {
            let maxW = max(320, size.width - 64)
            let withRow = min(maxW, (size.height - infoH - 24 - 230) * 16 / 9)
            showUpNextRow = withRow >= 560
            playerWidth = showUpNextRow ? withRow : max(320, min(maxW, (size.height - infoH) * 16 / 9))
        }
        playerHeight = playerWidth * 9 / 16
    }
}

/// Informação por baixo do leitor: título, canal (clicável) e ações.
struct LightInfo: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    let upNext: [Video]
    let showUpNextRow: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(video.title.isEmpty ? "A carregar o título do vídeo" : video.title)
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.5)
                .lineLimit(2)
                .redacted(reason: video.title.isEmpty ? .placeholder : [])
                .textSelection(.enabled)

            HStack(spacing: 12) {
                ChannelChip(video: video)
                AccountButtons.Subscribe(model: browser.actions, videoId: video.id)
                if !video.meta.isEmpty, browser.comments.info.views.isEmpty {
                    Text(video.meta)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 16)
                ActionCapsule(actions: browser.actions, video: video)
            }

            DescriptionCard(model: browser.comments)

            if showUpNextRow && !upNext.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("A seguir").font(.system(size: 17, weight: .semibold))
                    ArrowScrollRow(count: upNext.count, spacing: 16, horizontalPadding: 0, verticalPadding: 8, arrowBottomPadding: 60) { i in
                        VideoCard(video: upNext[i], width: 220)
                    }
                }
                .padding(.top, 8)
            }
        }
        .padding(.top, 16)
    }
}

@MainActor
private final class ChipMenuState: ObservableObject { @Published var open = false }

/// Avatar + nome do canal; leva à página nativa do canal.
private struct ChannelChip: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    @StateObject private var hover = HoverState()
    @StateObject private var chip = ChipMenuState()

    /// Colaborações deste vídeo (vêm da página do vídeo)
    private var collaborators: [Collaborator] {
        browser.comments.info.videoId == video.id ? browser.comments.info.collaborators : []
    }

    var body: some View {
        if collaborators.count > 1 {
            // vários artistas: lista com cada um, para abrir o perfil que se quer.
            // (Um Menu do macOS achata o conteúdo do botão: a foto ficava quadrada e o nome só com a inicial.)
            Button { chip.open.toggle() } label: {
                collabLabel
                    .padding(.vertical, 4)
                    .padding(.leading, 4)
                    .padding(.trailing, 12)
                    .background(.primary.opacity(hover.on || chip.open ? 0.08 : 0), in: Capsule())
            }
            .buttonStyle(.plain)
            .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
            .help("Ver os canais dos artistas")
            .popover(isPresented: $chip.open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Canais").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.bottom, 4)
                    ForEach(collaborators, id: \.path) { c in
                        Button {
                            chip.open = false
                            browser.openChannel(c.path, name: c.name)
                        } label: {
                            HStack(spacing: 10) {
                                ChannelAvatar(url: c.avatar, name: c.name, size: 36)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(c.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                    if !c.subtitle.isEmpty {
                                        Text(c.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 12)
                                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .frame(minWidth: 260)
            }
        } else {
            single
        }
    }

    /// Fotos dos artistas sobrepostas (até 3) + nomes
    private var collabLabel: some View {
        HStack(spacing: 8) {
            HStack(spacing: -14) {
                ForEach(Array(collaborators.prefix(3).enumerated()), id: \.element.path) { i, c in
                    ChannelAvatar(url: c.avatar ?? (i == 0 ? video.avatar : nil), name: c.name, size: 40)
                        .overlay(Circle().stroke(Color.appBackground, lineWidth: 2.5))
                        .zIndex(Double(3 - i))
                }
            }
            Text(collaborators.map(\.name).joined(separator: ", "))
                .font(.system(size: 15, weight: .semibold)).lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        }
    }

    private var single: some View {
        Button {
            if let p = video.channelPath { browser.openChannel(p, name: video.channel) }
        } label: {
            HStack(spacing: 8) {
                ChannelAvatar(url: video.avatar, name: video.channel, size: 40)
                    .redacted(reason: video.channel.isEmpty ? .placeholder : [])
                VStack(alignment: .leading, spacing: 1) {
                    Text(video.channel.isEmpty ? "Canal" : video.channel)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                        .redacted(reason: video.channel.isEmpty ? .placeholder : [])
                    // subscritores por baixo do nome, como no YouTube
                    let subs = browser.comments.info.videoId == video.id ? browser.comments.info.ownerSubs : ""
                    if !subs.isEmpty {
                        Text(subs).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if video.channelPath != nil {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .padding(.leading, 4)
            .padding(.trailing, 12)
            .background(.primary.opacity(hover.on && video.channelPath != nil ? 0.08 : 0), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(video.channelPath == nil)
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .help("Ver o canal")
    }
}

/// Coluna "A seguir" (janelas largas): lista vertical compacta, como na app TV.
struct UpNextColumn: View {
    let videos: [Video]
    var title = L("A seguir")
    var subtitle = ""
    /// Num Mix: a música a tocar (destacada, e a lista desliza até ela)
    var currentID: String? = nil
    /// A fila desta pessoa: aparece primeiro, à parte
    var queued: [Video] = []
    @EnvironmentObject var browser: Browser
    @AppStorage(Pref.autoplay) private var autoplay = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                // reprodução automática à mão (num Mix toca sempre o seguinte, por isso não aparece)
                if currentID == nil {
                    Toggle(isOn: $autoplay) {
                        Text("Automático").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help(autoplay ? "Reprodução automática ligada: o seguinte toca sozinho" : "Reprodução automática desligada")
                }
            }
            .padding(.horizontal, 8)
            // lista nativa: a fila reordena-se arrastando e cada vídeo sai deslizando dois dedos para a esquerda
            ScrollViewReader { proxy in
                List {
                    if !queued.isEmpty {
                        Section {
                            ForEach(queued) { v in
                                UpNextRow(video: v, queued: true)
                                    .id("q-" + v.id)
                                    .upNextListRow()
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) { browser.removeFromQueue(v) } label: {
                                            Label("Tirar da fila", systemImage: "minus.circle")
                                        }
                                    }
                            }
                            .onMove { from, to in browser.moveInQueue(from: from, to: to) }
                        } header: {
                            HStack {
                                Text("A tua fila · \(queued.count)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Limpar") { browser.clearQueue() }
                                    .buttonStyle(.borderless)
                                    .font(.system(size: 12))
                                    .help("Esvaziar a fila")
                            }
                            .padding(.horizontal, 8)
                            .help("Arrasta para mudar a ordem · desliza para a esquerda para tirar")
                        }
                    }
                    Section {
                        ForEach(Array(videos.enumerated()), id: \.element.id) { i, v in
                            UpNextRow(video: v, number: currentID == nil ? nil : i + 1, isCurrent: v.id == currentID)
                                .id(v.id)
                                .upNextListRow()
                        }
                    } header: {
                        if !queued.isEmpty {
                            // (o Divider numa lista fica na vertical: uma linha feita à mão)
                            Rectangle().fill(.primary.opacity(0.12)).frame(height: 1).padding(.horizontal, 8)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .contentMargins(.bottom, 24, for: .scrollContent)
                .onAppear { if let c = currentID { proxy.scrollTo(c, anchor: .top) } }
                .onChange(of: currentID) { if let c = currentID { withAnimation(.smooth(duration: 0.35)) { proxy.scrollTo(c, anchor: .top) } } }
            }
        }
        .frame(width: LightLayout.sideWidth)
    }
}

private extension View {
    /// Linha da lista "A seguir": sem separadores, sem fundo de seleção e sem margens extra
    func upNextListRow() -> some View {
        self.listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

private struct UpNextRow: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    var number: Int? = nil
    var isCurrent = false
    var queued = false
    @StateObject private var hover = HoverState()

    var body: some View {
        Button { if !isCurrent { browser.open(video) } } label: {
            HStack(alignment: .top, spacing: 12) {
                if let number {
                    Group {
                        if isCurrent {
                            Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: !browser.player.paused)
                        } else {
                            Text("\(number)").monospacedDigit()
                        }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                    .frame(width: 20)
                    .padding(.top, 30)
                }
                Color.clear
                    .frame(width: 144, height: 81)
                    .overlay { RemoteImage(urls: video.thumbnailURLs, maxPixel: 288) }
                    .overlay(alignment: .bottomTrailing) {
                        if let b = video.badge { ThumbBadge(text: b, small: true) }
                    }
                    .clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(video.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                    Text(video.channel)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .modifier(OpensChannel(video: video))
                    if !video.meta.isEmpty {
                        Text(video.meta).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if !isCurrent { VideoMoreButton(video: video, queued: queued, visible: hover.on) }
            }
            .padding(8)
            .background(isCurrent ? Color.accentColor.opacity(0.14) : .primary.opacity(hover.on ? 0.06 : 0),
                        in: .rect(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .accessibilityValue(isCurrent ? "A tocar" : (queued ? "Na tua fila" : ""))
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .contextMenu { VideoMenuItems(video: video, queued: queued) }
        .help(video.title)
    }
}

// MARK: - Descrição e capítulos

/// Cartão de descrição: visualizações e data, texto com links (tempos saltam no vídeo,
/// canais abrem a página nativa, sites abrem no navegador) e capítulos.
struct DescriptionCard: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: CommentsModel
    @StateObject private var state = DescState()

    var body: some View {
        let info = model.info
        if !info.description.isEmpty || !info.chapters.isEmpty || !info.views.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text([info.views, info.relative.isEmpty ? info.date : info.relative].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 13, weight: .semibold))
                    if !info.chapters.isEmpty {
                        Label("\(info.chapters.count) capítulos", systemImage: "list.bullet")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }

                if !info.chapters.isEmpty {
                    ChapterStrip(chapters: info.chapters, player: browser.player)
                        .padding(.horizontal, -16)   // as setas encostam às margens do cartão
                }

                if !info.description.isEmpty {
                    Text(info.attributedDescription)
                        .font(.system(size: 13))
                        .lineLimit(state.expanded ? nil : 3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .tint(Color.accentColor)
                    Button {
                        withAnimation(.smooth(duration: 0.25)) { state.expanded.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(state.expanded ? "Mostrar menos" : "Mostrar mais")
                            Image(systemName: "chevron.down")
                                .rotationEffect(.degrees(state.expanded ? 180 : 0))
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(state.hover && !state.expanded ? 0.075 : 0.05), in: .rect(cornerRadius: 16))
            // fechado: clicar em qualquer sítio do cartão abre-o (como no YouTube)
            .contentShape(.rect(cornerRadius: 16))
            .onTapGesture { if !state.expanded, !info.description.isEmpty { withAnimation(.smooth(duration: 0.25)) { state.expanded = true } } }
            .onHover { h in withAnimation(.smooth(duration: 0.15)) { state.hover = h } }
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "lumen" else { return .systemAction }  // sites: navegador
                switch url.host() {
                case "seek": if let t = Double(url.lastPathComponent) { browser.seek(to: t); browser.playerCommand("play") }
                case "watch": browser.openWatch(id: url.lastPathComponent, playlistId: nil)
                case "channel": browser.openChannel(url.path())
                default: break
                }
                return .handled
            })
            .onChange(of: model.info.description) { state.expanded = false }
        }
    }
}

private final class DescState: ObservableObject {
    @Published var expanded = false
    @Published var hover = false
}

/// Capítulos com a imagem de cada um (das miniaturas da barra de tempo): clicar salta para lá.
/// O capítulo a tocar fica realçado.
private struct ChapterStrip: View {
    @EnvironmentObject var browser: Browser
    let chapters: [WatchInfo.Chapter]
    @ObservedObject var player: PlayerState

    var body: some View {
        let current = player.chapter(at: player.time)
        ArrowScrollRow(count: chapters.count, spacing: 12, horizontalPadding: 16, verticalPadding: 4, compact: true, arrowBottomPadding: 30) { i in
            let c = chapters[i]
            let isCurrent = current == c
            Button { browser.seek(to: c.start); browser.playerCommand("play") } label: {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack(alignment: .bottomLeading) {
                        if let sb = player.storyboard {
                            StoryboardFrame(storyboard: sb, time: min(c.start + 2, max(0, player.duration - 1)))
                                .frame(width: CGFloat(sb.width), height: CGFloat(sb.height))
                                .scaleEffect(144 / CGFloat(sb.width), anchor: .topLeading)
                                .frame(width: 144, height: 81, alignment: .topLeading)
                        } else {
                            Color.primary.opacity(0.08).frame(width: 144, height: 81)
                        }
                        Text(PlayerState.clock(c.start))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(.black.opacity(0.7), in: .rect(cornerRadius: 4))
                            .padding(5)
                    }
                    .frame(width: 144, height: 81)
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: isCurrent ? 2 : 0))
                    Text(c.title)
                        .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                        .lineLimit(2, reservesSpace: true)
                        .frame(width: 144, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(CardPressStyle())
            .help("Saltar para “\(c.title)”")
            .accessibilityLabel("\(c.title), \(PlayerState.spoken(c.start))")
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
        }
    }
}


/// Gosto, Ver mais tarde, link e "mais" numa só cápsula (em vez de quatro botões soltos)
private struct ActionCapsule: View {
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
