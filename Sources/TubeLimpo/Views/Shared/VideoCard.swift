import AppKit
import SwiftUI
import WebKit

struct VideoCard: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    /// nil = ocupa a largura da coluna da grelha
    let width: CGFloat?
    @AppStorage(Pref.cardSize, store: TestMode.defaults) private var cardSize = CardSize.medium
    /// Pixels da miniatura: a grelha grande precisa de mais
    private var pixels: Int { Int((width ?? max(360, cardSize == .large ? cardSize.maximum : 0)) * 2) }
    @StateObject private var hover = HoverState()
    @Environment(\.dimWatched) private var dimWatched
    @Environment(\.keyRowActive) private var keyRowActive
    @Environment(\.pageChannel) private var pageChannel
    @Environment(\.removesFromHistory) private var removesFromHistory
    /// Na página do próprio canal a foto e o nome já estão no topo: não se repetem em cada cartão
    private var ownChannel: Bool { pageChannel.map { video.isFrom($0) } ?? false }
    /// Já visto, numa página de novidades: mais apagado (volta ao normal com o rato por cima)
    private var faded: Bool { dimWatched && video.playlistId == nil && video.watched && !hover.on && !keySelected }

    /// A escolher vários vídeos, e este está marcado
    private var picking: Bool { browser.selection != nil && browser.canSelectVideos }
    private var picked: Bool { picking && browser.selection?.contains(video.id) == true }

    var body: some View {
        Button { browser.cardClicked(video) { browser.open(video) } } label: {
            VStack(alignment: .leading, spacing: 12) {
                thumbnail
                HStack(alignment: .top, spacing: 8) {
                    // nas playlists sem foto não se mostra a inicial (era sempre a da própria pessoa)
                    if !ownChannel, video.avatar != nil || (!video.channel.isEmpty && !isPlaylist) {
                        ChannelAvatar(url: video.avatar, name: video.channel, size: AvatarSize.card, channelPath: video.channelPath)
                            .modifier(OpensChannel(video: video))
                    }
                    // título com um pouco mais de entrelinha; canal e dados juntos por baixo (sem a linha vazia
                    // que ficava debaixo dos títulos curtos)
                    // todos os cartões com a mesma altura (as filas não encolhem a miniatura), mas a sobra
                    // dos títulos curtos fica no fundo e não entre o título e o canal
                    ZStack(alignment: .topLeading) {
                    VideoCardTextReserve(channel: pageChannel == nil).hidden()
                    VStack(alignment: .leading, spacing: 5) {
                        Text(video.title)
                            .font(.system(size: 15, weight: .semibold))
                            .lineSpacing(1.5)
                            .lineLimit(2)
                            .foregroundStyle(.primary)
                        VStack(alignment: .leading, spacing: 2) {
                        if !video.channel.isEmpty, !ownChannel {
                            Text(video.channel)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .modifier(OpensChannel(video: video))
                        }
                        if !video.meta.isEmpty {
                            Text(cardSize == .small ? HomeFeed.rowStats(video.meta) : HomeFeed.cardStats(video.meta))
                                .accessibilityLabel(video.meta)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        }
                    }
                    }
                    .opacity(faded ? 0.55 : 1)
                    Spacer(minLength: 0)
                    VideoMoreButton(video: video, visible: hover.on)
                        .padding(.top, -4)
                        .opacity(picking ? 0 : 1).allowsHitTesting(!picking)
                }
            }
            .frame(width: width, alignment: .leading)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .contentShape(Rectangle())
            .opacity(picking && !VideoSelection.accepts(video) ? 0.35 : 1)   // Mixes e playlists não se escolhem
        }
        .buttonStyle(CardPressStyle())
        .accessibilityAddTraits(picked ? .isSelected : [])
        .onHover { h in withAnimation(.smooth(duration: 0.3)) { hover.on = h } }
        .contextMenu { VideoMenuItems(video: video) }
        .help(video.title)
    }

    private var thumbnail: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(width: width)
            .overlay {
                RemoteImage(urls: video.thumbnailURLs, maxPixel: pixels)
            }
            .overlay {
                HoverFrames(videoId: video.id, active: hover.on, maxPixel: pixels, video: true, live: video.badge == "EM DIRETO")
            }
            .overlay(alignment: .bottomTrailing) {
                if let badge = video.badge { ThumbBadge(text: badge, icon: isPlaylist ? "rectangle.stack.fill" : nil) }
            }
            .overlay(alignment: .bottom) { ThumbProgress(video: video) }
            .opacity(faded ? 0.5 : 1)
            .overlay(alignment: .topLeading) {   // a etiqueta fica nítida por cima da imagem apagada
                if faded { ThumbBadge(text: L("Visto"), icon: "checkmark") }
            }
            .overlay(alignment: .topTrailing) {
                if picking {
                    if VideoSelection.accepts(video) { SelectionMark(on: picked) }
                } else if removesFromHistory, hover.on || TestMode.flag("SHOWREMOVE") { RemoveFromHistoryButton(video: video).transition(.opacity) }
            }
            .animation(.smooth(duration: 0.15), value: faded)
            .clipShape(.rect(cornerRadius: 12))
            .modifier(FlightSource(id: video.id, active: hover.on || keySelected, radius: 12, pixels: pixels))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: keySelected || picked ? 3 : 0))
            .background(alignment: .top) { if isPlaylist { stack } }
            .shadow(color: .black.opacity(hover.on || keySelected ? 0.55 : 0), radius: 20, y: 12)
            .scaleEffect(hover.on || keySelected ? 1.04 : 1, anchor: .center)
            .animation(.smooth(duration: 0.15), value: keySelected)
    }

    /// Playlists (e Mixes): capa em pilha, como um álbum
    private var isPlaylist: Bool { video.playlistId != nil }

    /// Duas capas por trás, mais estreitas e mais escuras, a espreitar por cima
    private var stack: some View {
        ZStack(alignment: .top) {
            layer(inset: 24, lift: 12, dim: 0.55)
            layer(inset: 12, lift: 6, dim: 0.35)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func layer(inset: CGFloat, lift: CGFloat, dim: Double) -> some View {
        Color.clear
            .overlay { RemoteImage(urls: video.thumbnailURLs, maxPixel: 240).blur(radius: 6) }
            .overlay(Color.black.opacity(dim))
            .clipShape(.rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .padding(.horizontal, inset)
            .offset(y: -lift)
    }

    /// Escolhido com as setas do teclado
    private var keySelected: Bool { keyRowActive && browser.keySelection == video.id }
}

// MARK: - Cartão de vídeo

final class HoverState: ObservableObject { @Published var on = false }

struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

/// Clicar no avatar ou no nome do canal abre a página do canal (em vez do vídeo).
/// Gesto com prioridade: o cartão inteiro é um botão que abre o vídeo.
struct OpensChannel: ViewModifier {
    @EnvironmentObject var browser: Browser
    let video: Video
    @StateObject private var hover = HoverState()
    @StateObject private var peek = ChannelPeekState()

    func body(content: Content) -> some View {
        if let path = video.channelPath {
            content
                .underline(hover.on, color: .secondary)
                .onHover {
                    hover.on = $0
                    peek.label($0, path: path, name: video.channel, store: browser.webView.configuration.websiteDataStore)
                }
                .pointerStyle(.link)
                .highPriorityGesture(TapGesture().onEnded { peek.close()
                    browser.cardClicked(video) { browser.openChannel(path, name: video.channel) }
                })
                .popover(isPresented: $peek.open, arrowEdge: .bottom) {
                    ChannelPeekCard(name: video.channel, avatar: video.avatar, path: path, data: peek.data, failed: peek.failed) {
                        peek.close(); browser.openChannel(path, name: video.channel)
                    } openVideo: { v in peek.close(); browser.open(v) }
                        .onHover { peek.card($0) }
                }
                .onDisappear { peek.close() }
                .task {
                    guard TestMode.flag("PEEK"), !ChannelPeekState.testOpened else { return }
                    ChannelPeekState.testOpened = true
                    peek.label(true, path: path, name: video.channel, store: browser.webView.configuration.websiteDataStore)
                }
                .accessibilityAction(named: "Ver o canal") { browser.openChannel(path, name: video.channel) }
        } else {
            content
        }
    }
}

// MARK: - Etiqueta da miniatura

/// O que já viste do vídeo: barra vermelha colada ao fundo da miniatura, igual em todas as listas
/// (o progresso que o YouTube manda ou, se não mandar, o guardado nesta app)
struct ThumbProgress: View {
    let video: Video
    var small = false

    var body: some View {
        if let p = video.progress ?? ResumeStore.fraction(video.id), p > 0.01 {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.35))
                    Rectangle().fill(Color.red).frame(width: g.size.width * min(p, 1))
                }
            }
            .frame(height: small ? 3 : 4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// A mesma etiqueta em todas as miniaturas: duração em vidro escuro, "EM DIRETO" a vermelho com ponto.
struct ThumbBadge: View {
    let text: String
    var small = false
    /// Ícone antes do texto (playlists: a pilha)
    var icon: String? = nil

    private var live: Bool { text == "EM DIRETO" }

    var body: some View {
        HStack(spacing: 4) {
            if live {
                LiveDot(size: small ? 5 : 6)
            } else if let icon {
                Image(systemName: icon).font(.system(size: small ? 9 : 10, weight: .semibold))
            }
            Text(live ? L("EM DIRETO") : text)
                .monospacedDigit()
        }
        .font(.system(size: small ? 11 : 12, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, small ? 5 : 7)
        .padding(.vertical, small ? 2 : 3)
        .background {
            if live {
                RoundedRectangle(cornerRadius: small ? 4 : 6).fill(Color.red)
            } else {
                RoundedRectangle(cornerRadius: small ? 4 : 6).fill(.black.opacity(0.55))
                    .background(.ultraThinMaterial, in: .rect(cornerRadius: small ? 4 : 6))
                    .environment(\.colorScheme, .dark)
            }
        }
        .padding(small ? 4 : 8)
    }
}

/// Ponto branco que pulsa devagar (diretos). Parado com "Reduzir movimento".
struct LiveDot: View {
    var size: CGFloat = 6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dot = Circle().fill(.white).frame(width: size, height: size)
        if reduceMotion {
            dot
        } else {
            dot.phaseAnimator([1.0, 0.35]) { v, phase in v.opacity(phase) } animation: { _ in .easeInOut(duration: 0.9) }
        }
    }
}

// MARK: - Pré-visualização ao passar o rato

/// Com o rato parado em cima de um cartão, o vídeo começa a dar sem som (HoverPlayer). Nas listas, com isso
/// desligado, ou se o vídeo não puder tocar fora do YouTube, percorre o vídeo: 12 momentos do início ao fim, tirados das
/// miniaturas da barra de tempo (storyboard), com uma linha a mostrar onde se vai. Sem sessão (ou sem
/// miniaturas) passa pelas três imagens do meio que o YouTube gera (hq1–hq3).
@MainActor
final class HoverFramesModel: ObservableObject {
    @Published var frame: NSImage?
    @Published var progress: Double?   // 0…1 quando vem do storyboard
    /// A página do HoverPlayer está neste cartão / e o vídeo já anda (até lá fica a miniatura à vista)
    @Published private(set) var videoMounted = false
    @Published private(set) var videoShown = false
    private var task: Task<Void, Never>?, deadline: Task<Void, Never>?
    static let steps = 12

    func start(_ id: String, maxPixel: Int, store: WKWebsiteDataStore?, video: Bool = false, live: Bool = false) {
        stop()
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))   // só se o rato ficar mesmo ali
            if Task.isCancelled { return }
            if video, let self {
                HoverPlayer.shared.play(id, for: self)
                self.videoMounted = true
                self.deadline = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(15))
                    if !Task.isCancelled, self?.videoShown == false { self?.dropVideo() }   // não toca fora do YouTube
                    try? await Task.sleep(for: .seconds(75))   // rato esquecido em cima do cartão: não gasta rede sem fim
                    if !Task.isCancelled { self?.dropVideo() }
                }
                try? await Task.sleep(for: .seconds(2))
                if Task.isCancelled || self.videoShown { return }   // demora: as imagens vão passando até o vídeo estar pronto
            }
            if live { return }   // os diretos não têm imagens do meio
            if let store, let sb = await StoryboardCache.shared.storyboard(id, store: store), !Task.isCancelled {
                await self?.playStoryboard(sb)
            } else if !Task.isCancelled {
                await self?.playStills(id, maxPixel: maxPixel)
            }
        }
    }

    private func playStoryboard(_ sb: Storyboard) async {
        let duration = Double(sb.count * sb.intervalMs) / 1000
        var i = 0
        while !Task.isCancelled {
            let f = Double(i % Self.steps) / Double(Self.steps - 1)
            let t = duration * (0.03 + 0.94 * f)
            if let img = await Self.crop(sb, at: t), !Task.isCancelled, !videoShown {
                withAnimation(.easeInOut(duration: 0.18)) { frame = img; progress = f }
            } else if i == 0 || videoShown { return }
            i += 1
            try? await Task.sleep(for: .milliseconds(650))
        }
    }

    private func playStills(_ id: String, maxPixel: Int) async {
        let urls = (1...3).compactMap { URL(string: "https://i.ytimg.com/vi/\(id)/hq\($0).jpg") }
        var i = 0
        while !Task.isCancelled {
            let img = await ImageLoader.shared.image(urls[i % urls.count], maxPixel: maxPixel)
            if Task.isCancelled || videoShown { return }
            if let img { withAnimation(.easeInOut(duration: 0.35)) { frame = img } }
            else if i == 0 { return }                    // sem imagens (diretos, estreias): fica a miniatura
            i += 1
            try? await Task.sleep(for: .milliseconds(1100))
        }
    }

    /// Recorta um fotograma da folha de miniaturas
    static func crop(_ sb: Storyboard, at t: Double) async -> NSImage? {
        guard let f = sb.frame(at: t), let sheet = await ImageLoader.shared.image(f.url, maxPixel: 2000),
              let cg = sheet.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        // a folha pode vir reduzida: a escala real é largura da imagem / (colunas × largura do fotograma)
        let k = CGFloat(cg.width) / CGFloat(sb.cols * sb.width)
        let rect = CGRect(x: CGFloat(f.col * sb.width) * k, y: CGFloat(f.row * sb.height) * k,
                          width: CGFloat(sb.width) * k, height: CGFloat(sb.height) * k).integral
        guard rect.maxX <= CGFloat(cg.width) + 1, rect.maxY <= CGFloat(cg.height) + 1, let part = cg.cropping(to: rect) else { return nil }
        return NSImage(cgImage: part, size: NSSize(width: part.width, height: part.height))
    }

    func videoPlaying(at t: Double, of duration: Double) {
        guard videoMounted else { return }
        if !videoShown { withAnimation(.easeInOut(duration: 0.25)) { videoShown = true } }
        progress = duration > 0 ? min(t / duration, 1) : nil
    }

    private func dropVideo() {
        deadline?.cancel(); deadline = nil
        guard videoMounted else { return }
        HoverPlayer.shared.stop(self)
        videoMounted = false
        if videoShown { frame = nil }   // volta a miniatura, não a última imagem de antes do vídeo
        withAnimation(.easeOut(duration: 0.2)) { videoShown = false; progress = nil }
    }

    func stop() {
        task?.cancel(); task = nil
        dropVideo()
        if frame != nil || progress != nil { withAnimation(.easeOut(duration: 0.2)) { frame = nil; progress = nil } }
    }
}

struct HoverFrames: View {
    @EnvironmentObject var browser: Browser
    let videoId: String
    let active: Bool
    let maxPixel: Int
    /// O vídeo a dar (cartões); sem isto, só imagens (listas, onde a miniatura é pequena)
    var video = false
    var live = false
    @AppStorage(Pref.hoverVideo, store: TestMode.defaults) private var hoverVideo = true
    @StateObject private var model = HoverFramesModel()

    var body: some View {
        ZStack(alignment: .bottom) {
            if let img = model.frame {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fill)   // corta as barras pretas das imagens 4:3
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .transition(.opacity)
            }
            if model.videoMounted {
                // quase invisível até começar: escondida de todo, a página web não arrancava o vídeo
                HoverPlayerSurface().opacity(model.videoShown ? 1 : 0.01)
            }
            if let p = model.progress {
                // onde se vai no vídeo (fina, vermelha, como no YouTube)
                GeometryReader { g in
                    Rectangle().fill(Color.red).frame(width: g.size.width * p, height: 3)
                }
                .frame(height: 3)
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: active) { _, on in
            on ? start() : model.stop()
        }
        .onChange(of: videoId) { model.stop() }
        .onChange(of: browser.nativeVisible) { if !browser.nativeVisible { model.stop() } }   // abriu-se um vídeo
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in model.stop() }
        .onDisappear { model.stop() }
        .task {
            guard video, TestMode.flag("HOVERVIDEO"), !Self.tested else { return }
            Self.tested = true
            try? await Task.sleep(for: .seconds(3))
            start()
            for i in 1...12 {
                try? await Task.sleep(for: .seconds(1))
                TestMode.log("HOVERVIDEO \(i)s montado=\(model.videoMounted) a dar=\(model.videoShown) imagens=\(model.frame != nil) progresso=\(model.progress ?? -1)")
            }
            #if LUMEN_TESTS
            if let path = TestMode.value("HOVERSHOT"), let web = HoverPlayer.shared.webView {   // a página e a janela, sem precisar do ecrã
                if let img = try? await web.takeSnapshot(configuration: nil) { try? img.tiffRepresentation?.write(to: URL(fileURLWithPath: path + "-video.tiff")) }
                if let v = web.window?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-janela.png"))
                }
            }
            #endif
            guard TestMode.flag("HOVERSTOP") else { return }
            model.stop()
            try? await Task.sleep(for: .seconds(1))
            TestMode.log("HOVERVIDEO parado: montado=\(model.videoMounted) a dar=\(model.videoShown) página=\(HoverPlayer.shared.webView != nil)")
        }
    }

    private static var tested = false

    private func start() {
        if !video, live { return }
        let light = ProcessInfo.processInfo.isLowPowerModeEnabled || browser.offline
        model.start(videoId, maxPixel: maxPixel, store: browser.webView.configuration.websiteDataStore,
                    video: video && hoverVideo && !light, live: live)
    }
}

/// A altura do texto de um cartão com título de duas linhas, canal e dados (só para medir)
private struct VideoCardTextReserve: View {
    let channel: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: "A\nA").font(.system(size: 15, weight: .semibold)).lineSpacing(1.5)
            VStack(alignment: .leading, spacing: 2) {
                if channel { Text(verbatim: "A").font(.system(size: 13)) }
                Text(verbatim: "A").font(.system(size: 13))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Vídeos que já viste (barra vermelha do YouTube ou tempo guardado neste Mac a 90% ou mais)
extension Video {
    @MainActor var watched: Bool { (progress ?? ResumeStore.fraction(id) ?? 0) >= 0.9 }
    /// Deste canal (sem nome também conta: nas páginas de canal o YouTube nem sempre o manda)
    func isFrom(_ name: String) -> Bool { channel.isEmpty || channel.localizedCaseInsensitiveCompare(name) == .orderedSame }
}

/// Liga nas páginas onde se procuram vídeos novos (Subscrições, canais): os já vistos ficam apagados
private struct DimWatchedKey: EnvironmentKey { static let defaultValue = false }
/// false nas filas que não têm o cartão escolhido (o mesmo vídeo pode estar em várias filas do canal)
private struct KeyRowActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var keyRowActive: Bool {
        get { self[KeyRowActiveKey.self] }
        set { self[KeyRowActiveKey.self] = newValue }
    }
}
/// Página do Histórico: os cartões mostram o ✕
private struct RemovesFromHistoryKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var removesFromHistory: Bool {
        get { self[RemovesFromHistoryKey.self] }
        set { self[RemovesFromHistoryKey.self] = newValue }
    }
}

/// ✕ no canto da miniatura. Gesto com prioridade: o cartão inteiro é um botão que abre o vídeo.
/// (Para o teclado e o VoiceOver a mesma opção está no menu do cartão.)
struct RemoveFromHistoryButton: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    @StateObject private var hover = HoverState()

    var body: some View {
        Image(systemName: "xmark")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(.black.opacity(hover.on ? 0.85 : 0.6), in: Circle())
            .contentShape(Circle())
            .onHover { hover.on = $0 }
            .highPriorityGesture(TapGesture().onEnded { browser.removeFromHistory(video) })
            .help("Remover do histórico")
            .accessibilityHidden(true)
            .padding(8)
    }
}

/// O canal da página aberta (nil fora das páginas de canal)
private struct PageChannelKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    var pageChannel: String? {
        get { self[PageChannelKey.self] }
        set { self[PageChannelKey.self] = newValue }
    }
}
extension EnvironmentValues {
    var dimWatched: Bool {
        get { self[DimWatchedKey.self] }
        set { self[DimWatchedKey.self] = newValue }
    }
}
