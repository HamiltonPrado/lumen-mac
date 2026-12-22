import AppKit
import SwiftUI

// MARK: - Categorias

/// Fila de categorias do YouTube (Todos, Música, Jogos…) por baixo do destaque.
struct ChipBar: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var home: HomeModel

    var body: some View {
        ArrowScrollRow(count: home.chips.count, spacing: 8, verticalPadding: 4, compact: true) { i in
            let selected = i == home.chipIndex
            Button {
                home.selectChip(i, store: browser.webView.configuration.websiteDataStore)
            } label: {
                Text(home.chips[i].title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.appBackground : Color.primary)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(selected ? Color.primary : Color.primary.opacity(0.08), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(CardPressStyle())
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

/// Vídeos da categoria escolhida, em grelha.
struct ChipGrid: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var home: HomeModel
    @AppStorage(Pref.cardSize, store: TestMode.defaults) private var cardSize = CardSize.medium
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: cardSize.minimum, maximum: cardSize.maximum), spacing: CardSize.spacing, alignment: .top)] }

    var body: some View {
        Group {
            if home.chipLoading {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                    ForEach(0..<8, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 12) {
                            RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.06)).aspectRatio(16 / 9, contentMode: .fit)
                            RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: 200, height: 15)
                        }
                    }
                }
                .shimmer()
            } else if home.chipVideos.isEmpty {
                StateView(symbol: "square.grid.2x2", title: "Sem vídeos nesta categoria",
                          message: "Experimenta outra categoria.")
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
                    ForEach(home.chipVideos) { VideoCard(video: $0, width: nil) }
                }
            }
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { browser.gridWidth = $0 }
    }
}
