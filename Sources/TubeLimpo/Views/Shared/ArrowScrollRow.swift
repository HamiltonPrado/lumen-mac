import SwiftUI

/// Fila horizontal com setas ‹ › nas pontas. Com um rato normal a roda só desliza na vertical,
/// por isso sem setas o que fica à direita não se consegue ver (a não ser mudando o tamanho da janela).
/// As setas só aparecem quando há mais para esse lado.
final class VisibleItems: ObservableObject {
    @Published var ids: [Int] = []
}

struct ArrowScrollRow<Content: View>: View {
    let count: Int
    var spacing: CGFloat = 24
    var horizontalPadding: CGFloat = 40
    var verticalPadding: CGFloat = 12
    /// Setas mais pequenas (filas baixas, como as categorias)
    var compact = false
    /// Distância das setas ao fundo (para ficarem ao meio das miniaturas e não do texto)
    var arrowBottomPadding: CGFloat = 0
    /// Item escolhido com o teclado (a fila desliza até ele)
    var selected: Int? = nil
    @ViewBuilder let item: (Int) -> Content
    @StateObject private var visible = VisibleItems()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    ForEach(0..<count, id: \.self) { i in item(i).id(i) }
                }
                .scrollTargetLayout()
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
            }
            .scrollIndicators(.never) // nunca, mesmo com "Mostrar barras de deslocamento: Sempre"
            .scrollTargetBehavior(.viewAligned)
            .onScrollTargetVisibilityChange(idType: Int.self) { visible.ids = $0 }
            .overlay(alignment: .leading) { arrow(proxy, forward: false) }
            .overlay(alignment: .trailing) { arrow(proxy, forward: true) }
            .onChange(of: selected) {
                guard let s = selected, !visible.ids.contains(s) || s == visible.ids.max() || s == visible.ids.min() else { return }
                withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo(s, anchor: .center) }
            }
        }
    }

    @ViewBuilder
    private func arrow(_ proxy: ScrollViewProxy, forward: Bool) -> some View {
        let first = visible.ids.min() ?? 0
        let last = visible.ids.max() ?? 0
        let canMove = !visible.ids.isEmpty && (forward ? last < count - 1 : first > 0)
        if canMove {
            Button {
                let page = max(1, last - first)
                let target = forward ? min(count - 1, first + page) : max(0, first - page)
                withAnimation(.smooth(duration: 0.45)) { proxy.scrollTo(target, anchor: .leading) }
            } label: {
                Image(systemName: forward ? "chevron.right" : "chevron.left")
            }
            .buttonStyle(RowArrowStyle(size: compact ? 26 : 34))
            .padding(.horizontal, compact ? 4 : 8)
            .padding(.bottom, arrowBottomPadding)
            .help(forward ? "Mais" : "Anteriores")
            .accessibilityLabel(forward ? L("Mostrar mais") : L("Mostrar anteriores"))
            .transition(.opacity)
        }
    }
}

/// Seta redonda com fundo sólido: vê-se no tema claro e no escuro, por cima de qualquer imagem.
struct RowArrowStyle: ButtonStyle {
    var size: CGFloat = 34
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(.primary)
            .frame(width: size, height: size)
            .background(.regularMaterial, in: Circle())
            .overlay(Circle().stroke(.primary.opacity(0.1)))
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}
