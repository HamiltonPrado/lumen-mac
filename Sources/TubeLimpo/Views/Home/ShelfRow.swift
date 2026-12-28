import AppKit
import SwiftUI

// MARK: - Filas

struct ShelfRow: View {
    @EnvironmentObject var browser: Browser
    let shelf: Shelf

    @AppStorage(Pref.cardSize, store: TestMode.defaults) private var cardSize = CardSize.medium
    private var cardWidth: CGFloat { shelf.kind == .continueWatching ? cardSize.continueWatching : cardSize.shelf }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(shelf.title)
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.4)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Ver tudo") { browser.openPath(shelf.seeAllPath) }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 40)

            ArrowScrollRow(count: shelf.videos.count, arrowBottomPadding: 64,
                           selected: shelf.videos.firstIndex { $0.id == browser.keySelection }) { i in
                VideoCard(video: shelf.videos[i], width: cardWidth)
            }
        }
    }
}

struct ShelfPlaceholder: View {
    @AppStorage(Pref.cardSize, store: TestMode.defaults) private var cardSize = CardSize.medium
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.08)).frame(width: 200, height: 22)
            HStack(spacing: 24) {
                ForEach(0..<5, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 12) {
                        RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.06)).frame(width: cardSize.shelf, height: cardSize.shelf * 9 / 16)
                        RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: cardSize.shelf * 0.8, height: 15)
                        RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.04)).frame(width: 140, height: 13)
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .shimmer()
        .padding(.horizontal, 40)
    }
}
