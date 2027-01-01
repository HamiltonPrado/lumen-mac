import SwiftUI

/// Cartões cinzentos enquanto a página carrega
struct GridPlaceholder: View {
    let columns: [GridItem]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
            ForEach(0..<8, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.06)).aspectRatio(16 / 9, contentMode: .fit)
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: 200, height: 15)
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.04)).frame(width: 120, height: 13)
                }
            }
        }
        .shimmer()
        .padding(.horizontal, 40)
    }
}

/// O mesmo, com a forma dos Shorts
struct ShortsPlaceholder: View {
    @AppStorage(Pref.cardSize, store: TestMode.defaults) private var cardSize = CardSize.medium
    var body: some View {
        LazyVGrid(columns: ShortsGrid.items(cardSize), alignment: .leading, spacing: 24) {
            ForEach(0..<10, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.06)).frame(width: cardSize.short, height: cardSize.short * 16 / 9)
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: cardSize.short * 0.8, height: 14)
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.04)).frame(width: 90, height: 12)
                }
            }
        }
        .shimmer()
        .padding(.horizontal, 40)
    }
}
