import SwiftUI

/// Topo da Biblioteca: as quatro listas de sempre, com quantos vídeos têm
struct LibraryShortcuts: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: PageModel
    let compact: Bool   // janela estreita: duas por linha

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: compact ? 2 : 4), spacing: 12) {
            ForEach([Destination.history, .watchLater, .liked, .playlists]) { d in
                LibraryShortcut(destination: d, detail: model.libraryCounts[d] ?? "") { browser.go(d) }
            }
        }
        .padding(.horizontal, 40)
    }
}

private struct LibraryShortcut: View {
    let destination: Destination
    let detail: String
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: destination.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(destination.tint.gradient, in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(destination.title).font(.system(size: 14, weight: .semibold))
                    if !detail.isEmpty { Text(detail).font(.system(size: 12)).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(height: 60)
            .background(.primary.opacity(hover.on ? 0.09 : 0.05), in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(CardPressStyle())
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
