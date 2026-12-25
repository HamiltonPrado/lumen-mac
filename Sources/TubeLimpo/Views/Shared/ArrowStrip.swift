import SwiftUI

/// Até onde a fila já deslizou (só o que muda o ecrã é publicado: a posição muda a cada passo da roda)
@MainActor
private final class StripState: ObservableObject {
    struct Geometry: Equatable { var offset: CGFloat = 0, width: CGFloat = 0, content: CGFloat = 0 }
    @Published var position = ScrollPosition()
    @Published var before = false
    @Published var after = false
    var geometry = Geometry()
}

/// Fila de botões (filtros, separadores, atalhos) que não cabe numa janela estreita: esbate-se na ponta
/// e mostra uma seta para o lado onde há mais. Para filas de cartões há a `ArrowScrollRow`.
/// A altura é fixa: uma fila horizontal sem altura, dentro da página que também desliza, entra em ciclo de layout.
struct ArrowStrip<Content: View>: View {
    var height: CGFloat = 36
    var spacing: CGFloat = 8
    var horizontalPadding: CGFloat = 40
    @ViewBuilder let content: () -> Content
    @StateObject private var state = StripState()

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: spacing) { content() }
                .padding(.vertical, 2)
                .padding(.horizontal, horizontalPadding)   // dentro da fila: os botões deslizam até à borda
                .fixedSize()
        }
        .scrollIndicators(.never)
        .scrollPosition($state.position)
        .onScrollGeometryChange(for: StripState.Geometry.self) { g in
            .init(offset: g.contentOffset.x + g.contentInsets.leading, width: g.containerSize.width, content: g.contentSize.width)
        } action: { _, g in
            state.geometry = g
            let before = g.offset > 4, after = g.offset + g.width < g.content - horizontalPadding / 2
            if before != state.before || after != state.after {
                withAnimation(.smooth(duration: 0.2)) { state.before = before; state.after = after }
            }
        }
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .init(x: 0.45, y: 0), endPoint: .trailing).frame(width: state.before ? 72 : 0)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .init(x: 0.55, y: 0)).frame(width: state.after ? 72 : 0)
            }
        }
        .overlay(alignment: .leading) { if state.before { arrow(forward: false) } }
        .overlay(alignment: .trailing) { if state.after { arrow(forward: true) } }
        .frame(height: height)
        .task {
            guard TestMode.flag("STRIP") else { return }   // carrega na seta, para a captura
            try? await Task.sleep(for: .seconds(7))
            TestMode.log("STRIP antes: \(state.before) depois: \(state.after) \(state.geometry)")
            move(true)
            try? await Task.sleep(for: .seconds(1.5))
            TestMode.log("STRIP carregou: \(state.before) depois: \(state.after) \(state.geometry)")
        }
    }

    private func move(_ forward: Bool) {
        let g = state.geometry, step = g.width * 0.7
        let x = min(max(0, g.offset + (forward ? step : -step)), max(0, g.content - g.width))
        withAnimation(.smooth(duration: 0.45)) { state.position.scrollTo(x: x) }
    }

    private func arrow(forward: Bool) -> some View {
        Button { move(forward) } label: { Image(systemName: forward ? "chevron.right" : "chevron.left") }
            .buttonStyle(RowArrowStyle(size: 26))
            .padding(.horizontal, 8)
            .help(forward ? "Mais" : "Anteriores")
            .accessibilityLabel(forward ? L("Mostrar mais") : L("Mostrar anteriores"))
            .transition(.opacity)
    }
}
