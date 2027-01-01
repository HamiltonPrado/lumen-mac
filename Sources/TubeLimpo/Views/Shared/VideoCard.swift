import SwiftUI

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
