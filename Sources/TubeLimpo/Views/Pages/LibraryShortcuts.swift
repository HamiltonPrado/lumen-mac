import SwiftUI

/// Topo da Biblioteca: as listas de sempre, em botões como os das Subscrições e da pesquisa
struct LibraryShortcuts: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: PageModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach([Destination.history, .watchLater, .liked, .playlists, .stats]) { d in
                    LibraryShortcut(destination: d, count: model.libraryCounts[d]) { browser.go(d) }
                }
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 40)
            .fixedSize()
        }
        .frame(height: 38)   // altura fixa: ver SearchFilterBar
    }
}

private struct LibraryShortcut: View {
    let destination: Destination
    let count: String?   // "606 vídeos"
    let action: () -> Void
    @StateObject private var hover = HoverState()
    /// Só o número: o nome ao lado já diz de quê
    private var number: String { count.map { $0.filter { $0.isNumber || $0 == "." || $0 == "," } } ?? "" }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: destination.symbol).font(.system(size: 13, weight: .semibold))
                Text(destination.title).font(.system(size: 13, weight: .semibold))
                if !number.isEmpty { Text(number).font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(.primary.opacity(hover.on ? 0.14 : 0.08), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(CardPressStyle())
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .accessibilityLabel([destination.title, count ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}
