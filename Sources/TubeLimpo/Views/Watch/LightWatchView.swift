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
        VStack(alignment: .leading, spacing: 16) {
            Text(video.title.isEmpty ? "A carregar o título do vídeo" : video.title)
                .font(.system(size: 24, weight: .bold))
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
                HStack(spacing: 8) {
                    AccountButtons.Like(model: browser.actions, videoId: video.id)
                    if browser.home.loggedIn {
                        let saved = browser.isInWatchLater(video.id)
                        Button { browser.toggleWatchLater(video) } label: {
                            Image(systemName: saved ? "clock.fill" : "clock")
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .tint(saved ? .accentColor : nil)
                        .help(saved ? "Remover de Ver mais tarde" : "Guardar em Ver mais tarde")
                        .accessibilityLabel(saved ? "Guardado em Ver mais tarde" : "Guardar em Ver mais tarde")
                    }
                    Button { browser.copyLink() } label: { Image(systemName: "link") }
                        .help("Copiar link (⇧⌘C)")
                        .accessibilityLabel("Copiar link")
                    // botão normal que abre um menu nativo: mesma altura dos vizinhos (um Menu desenha-se mais baixo)
                    Button {
                        let menu = NSMenu()
                        menu.addItem(ClosureItem("Copiar link no momento atual", symbol: "clock") { browser.copyLinkAtTime() })
                        if browser.home.loggedIn {
                            menu.addItem(ClosureItem("Guardar em playlist…", symbol: "folder.badge.plus") { browser.saveToPlaylist(video) })
                        }
                        menu.addItem(ClosureItem("Abrir no navegador", symbol: "safari") { NSWorkspace.shared.open(video.watchURL) })
                        menu.addItem(.separator())
                        menu.addItem(ClosureItem("Página completa do YouTube", symbol: "arrow.up.right.square") { browser.openFullPage() })
                        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
                    } label: {
                        Image(systemName: "ellipsis").frame(height: 20)   // o símbolo "…" é baixo: o botão encolhia
                    }
                    .help("Mais opções")
                    .accessibilityLabel("Mais opções")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            DescriptionCard(model: browser.comments)

            if showUpNextRow && !upNext.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("A seguir").font(.system(size: 17, weight: .semibold))
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 16) {
                            ForEach(upNext) { VideoCard(video: $0, width: 220) }
                        }
                        .padding(.vertical, 8)
                    }
                    .scrollIndicators(.never) // nunca, mesmo com "Mostrar barras de deslocamento: Sempre"
                }
                .padding(.top, 8)
            }
        }
        .padding(.top, 16)
    }
}

/// Avatar + nome do canal; leva à página nativa do canal.
private struct ChannelChip: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    @StateObject private var hover = HoverState()

    /// Colaborações deste vídeo (vêm da página do vídeo)
    private var collaborators: [(name: String, path: String)] {
        browser.comments.info.videoId == video.id ? browser.comments.info.collaborators : []
    }

    var body: some View {
        if collaborators.count > 1 {
            // vários artistas: menu com cada um, para abrir o perfil que se quer
            Menu {
                Section("Canais") {
                    ForEach(collaborators, id: \.path) { c in
                        Button(c.name, systemImage: "person.crop.circle") { browser.openChannel(c.path, name: c.name) }
                    }
                }
            } label: {
                chipLabel(name: collaborators.map(\.name).joined(separator: ", "), chevron: "chevron.down")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Ver os canais dos artistas")
        } else {
            single
        }
    }

    private func chipLabel(name: String, chevron: String) -> some View {
        HStack(spacing: 8) {
            Group {
                if let a = video.avatar { RemoteImage(urls: [a], maxPixel: 80) }
                else {
                    Circle().fill(.primary.opacity(0.12))
                        .overlay(Image(systemName: "person.2.fill").font(.system(size: 12)))
                }
            }
            .frame(width: 32, height: 32)
            .clipShape(Circle())
            Text(name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
            Image(systemName: chevron).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        }
    }

    private var single: some View {
        Button {
            if let p = video.channelPath { browser.openChannel(p, name: video.channel) }
        } label: {
            HStack(spacing: 8) {
                Group {
                    if let a = video.avatar {
                        RemoteImage(urls: [a], maxPixel: 80)
                    } else {
                        Circle().fill(.primary.opacity(0.12))
                            .overlay(Text(video.channel.prefix(1)).font(.system(size: 13, weight: .semibold)))
                    }
                }
                .frame(width: 32, height: 32)
                .clipShape(Circle())
                Text(video.channel.isEmpty ? "Canal" : video.channel)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .redacted(reason: video.channel.isEmpty ? .placeholder : [])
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
    var title = "A seguir"
    var subtitle = ""
    /// Num Mix: a música a tocar (destacada, e a lista desliza até ela)
    var currentID: String? = nil
    /// A fila desta pessoa: aparece primeiro, à parte
    var queued: [Video] = []
    @EnvironmentObject var browser: Browser

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if !queued.isEmpty {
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
                            .padding(.top, 4)
                            ForEach(queued) { v in UpNextRow(video: v, queued: true).id("q-" + v.id) }
                            Divider().padding(.horizontal, 8).padding(.vertical, 8)
                        }
                        ForEach(Array(videos.enumerated()), id: \.element.id) { i, v in
                            UpNextRow(video: v, number: currentID == nil ? nil : i + 1, isCurrent: v.id == currentID)
                                .id(v.id)
                        }
                    }
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.never)
                .onAppear { if let c = currentID { proxy.scrollTo(c, anchor: .top) } }
                .onChange(of: currentID) { if let c = currentID { withAnimation(.smooth(duration: 0.35)) { proxy.scrollTo(c, anchor: .top) } } }
            }
        }
        .frame(width: LightLayout.sideWidth)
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
                    .overlay { RemoteImage(urls: [video.thumbnail ?? Video.fallbackThumb(video.id)], maxPixel: 288) }
                    .overlay(alignment: .bottomTrailing) {
                        if let b = video.badge {
                            Text(b)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4).padding(.vertical, 2)
                                .background(b == "EM DIRETO" ? Color.red : Color.black.opacity(0.75), in: .rect(cornerRadius: 4))
                                .padding(4)
                        }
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
                Text([info.views, info.relative.isEmpty ? info.date : info.relative].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 13, weight: .semibold))

                if !info.chapters.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(info.chapters, id: \.self) { c in
                                Button { browser.seek(to: c.start); browser.playerCommand("play") } label: {
                                    HStack(spacing: 6) {
                                        Text(PlayerState.clock(c.start))
                                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(Color.accentColor)
                                        Text(c.title).font(.system(size: 12)).lineLimit(1)
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(.primary.opacity(0.07), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .help("Saltar para “\(c.title)”")
                            }
                        }
                    }
                    .scrollIndicators(.never) // nunca, mesmo com "Mostrar barras de deslocamento: Sempre"
                }

                if !info.description.isEmpty {
                    Text(info.attributedDescription)
                        .font(.system(size: 13))
                        .lineLimit(state.expanded ? nil : 3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .tint(Color.accentColor)
                    Button(state.expanded ? "Mostrar menos" : "Mostrar mais") {
                        withAnimation(.smooth(duration: 0.2)) { state.expanded.toggle() }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.05), in: .rect(cornerRadius: 12))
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

private final class DescState: ObservableObject { @Published var expanded = false }
