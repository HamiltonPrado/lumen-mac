import SwiftUI

/// Grelha de Shorts (separador do canal e filtro da pesquisa)
struct ShortsGrid: View {
    @EnvironmentObject var browser: Browser
    let videos: [Video]
    let onAppear: (Video) -> Void

    @AppStorage(Pref.cardSize, store: TestMode.defaults) private var cardSize = CardSize.medium
    static func items(_ s: CardSize) -> [GridItem] { [GridItem(.adaptive(minimum: s.short, maximum: s.short), spacing: CardSize.shortSpacing, alignment: .top)] }

    var body: some View {
        LazyVGrid(columns: Self.items(cardSize), alignment: .leading, spacing: 24) {
            ForEach(Array(videos.enumerated()), id: \.element.id) { i, v in
                // largura fixa: com largura flexível a grelha de Shorts (9:16) entrava em ciclo de layout
                ShortTile(video: v, width: cardSize.short) { browser.openShorts(videos, at: i) }
                    .id(v.id)
                    .onAppear { onAppear(v) }
            }
        }
        .padding(.horizontal, 40)
    }
}

/// Um Short: miniatura vertical, título e visualizações
struct ShortTile: View {
    @EnvironmentObject var browser: Browser
    @Environment(\.keyRowActive) private var keyRowActive
    let video: Video
    var width: CGFloat? = nil
    let action: () -> Void
    @StateObject private var hover = HoverState()
    /// Escolhido com as setas do teclado
    private var keySelected: Bool { keyRowActive && browser.keySelection == video.id }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .aspectRatio(9 / 16, contentMode: .fit)
                    .frame(width: width)
                    .overlay { RemoteImage(urls: video.thumbnailURLs, maxPixel: Int((width ?? 220) * 2)) }
                    .overlay(alignment: .bottom) { ThumbProgress(video: video) }
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: keySelected ? 3 : 0))
                    .shadow(color: .black.opacity(hover.on || keySelected ? 0.45 : 0), radius: 16, y: 10)
                    .scaleEffect(hover.on || keySelected ? 1.03 : 1)
                    .animation(.smooth(duration: 0.15), value: keySelected)
                Text(video.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(2, reservesSpace: true)
                    .foregroundStyle(.primary)
                if !video.meta.isEmpty {
                    Text(video.meta).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(width: width, alignment: .leading)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .onHover { h in withAnimation(.smooth(duration: 0.25)) { hover.on = h } }
        .contextMenu { VideoMenuItems(video: video) }
        .help(video.title)
    }
}
