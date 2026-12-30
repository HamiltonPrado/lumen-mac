import SwiftUI

/// Subscrições e Histórico: cartões em grelha ou uma lista mais apertada (a escolha vale para as duas)
struct LayoutPicker: View {
    @AppStorage(Pref.listLayout, store: TestMode.defaults) private var list = false

    var body: some View {
        Picker("Vista", selection: $list.animation(.smooth(duration: 0.25))) {
            Label("Grelha", systemImage: "square.grid.2x2").tag(false)
            Label("Lista", systemImage: "list.bullet").tag(true)
        }
        .pickerStyle(.segmented)
        .labelStyle(.iconOnly)
        .labelsHidden()
        .fixedSize()
        .help("Ver em grelha ou em lista")
    }
}

/// Um vídeo numa linha: miniatura pequena à esquerda, título e canal à direita
struct VideoListRow: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    @StateObject private var hover = HoverState()
    @Environment(\.dimWatched) private var dimWatched
    @Environment(\.removesFromHistory) private var removesFromHistory
    private var selected: Bool { browser.keySelection == video.id }
    /// Como nos cartões: os já vistos ficam apagados nas páginas de novidades
    private var faded: Bool { dimWatched && video.playlistId == nil && video.watched && !hover.on && !selected }

    private var picking: Bool { browser.selection != nil && browser.canSelectVideos }
    private var picked: Bool { picking && browser.selection?.contains(video.id) == true }

    var body: some View {
        Button { browser.cardClicked(video) { browser.open(video) } } label: {
            HStack(spacing: 16) {
                Color.clear
                    .frame(width: 144, height: 81)
                    .overlay { RemoteImage(urls: video.thumbnailURLs, maxPixel: 320) }
                    .overlay { if video.badge != "EM DIRETO" { HoverFrames(videoId: video.id, active: hover.on, maxPixel: 320) } }
                    .overlay(alignment: .bottomTrailing) { if let b = video.badge { ThumbBadge(text: b, small: true) } }
                    .overlay(alignment: .bottom) { ThumbProgress(video: video, small: true) }
                    .opacity(faded ? 0.5 : 1)
                    .overlay(alignment: .topLeading) { if faded { ThumbBadge(text: L("Visto"), small: true, icon: "checkmark") } }
                    .overlay(alignment: .topTrailing) { if picking, VideoSelection.accepts(video) { SelectionMark(on: picked, padding: 5) } }
                    .clipShape(.rect(cornerRadius: 8))
                    .modifier(FlightSource(id: video.id, active: hover.on || selected, radius: 8, pixels: 320))
                VStack(alignment: .leading, spacing: 6) {
                    Text(video.title)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        if !video.channel.isEmpty {
                            HStack(spacing: 6) {
                                ChannelAvatar(url: video.avatar, name: video.channel, size: 20, channelPath: video.channelPath)
                                Text(video.channel).lineLimit(1)
                            }
                            .modifier(OpensChannel(video: video))
                        }
                        if !video.meta.isEmpty {
                            if !video.channel.isEmpty { Text(verbatim: "·") }
                            Text(HomeFeed.rowStats(video.meta)).accessibilityLabel(video.meta)
                                .lineLimit(1).layoutPriority(1)
                        }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                }
                .opacity(faded ? 0.55 : 1)
                Spacer(minLength: 8)
                if removesFromHistory, !picking, hover.on || TestMode.flag("SHOWREMOVE") { RemoveFromHistoryButton(video: video) }
                VideoMoreButton(video: video, visible: hover.on)
                    .opacity(picking ? 0 : 1).allowsHitTesting(!picking)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(picked ? Color.accentColor.opacity(0.16) : .primary.opacity(hover.on ? 0.06 : 0), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: selected ? 3 : 0))
            .contentShape(Rectangle())
            .opacity(picking && !VideoSelection.accepts(video) ? 0.35 : 1)
        }
        .buttonStyle(CardPressStyle())
        .accessibilityAddTraits(picked ? .isSelected : [])
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .contextMenu { VideoMenuItems(video: video) }
        .help(video.title)
    }
}

/// Linhas cinzentas enquanto a lista carrega
struct ListPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(0..<8, id: \.self) { _ in
                HStack(spacing: 16) {
                    RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(0.06)).frame(width: 144, height: 81)
                    VStack(alignment: .leading, spacing: 10) {
                        RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: 280, height: 15)
                        RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.04)).frame(width: 160, height: 13)
                    }
                }
            }
        }
        .shimmer()
        .padding(.horizontal, 40)
    }
}
