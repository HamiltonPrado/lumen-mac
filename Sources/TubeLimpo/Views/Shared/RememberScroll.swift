import SwiftUI

/// Posição da área de deslocamento (sem @State: as macros não compilam com as Command Line Tools)
final class ScrollSpot: ObservableObject {
    @Published var position = ScrollPosition(edge: .top)
}

/// Lembra a posição vertical da página e repõe-na quando se volta a ela com o Voltar / Avançar.
/// `ready`: o conteúdo já chegou (antes disso não há para onde deslizar).
struct RememberScroll: ViewModifier {
    @EnvironmentObject var browser: Browser
    let key: String
    let ready: Bool
    @StateObject private var spot = ScrollSpot()

    func body(content: Content) -> some View {
        content
            .scrollPosition($spot.position)
            // conta com a margem da barra de cima: scrollTo(y:) mede a partir do início do conteúdo
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in browser.scrollY = y }
            .onAppear { browser.scrollY = 0; restore() }
            .onChange(of: ready) { restore() }
            // outro filtro na mesma pesquisa: começa no topo (ou onde estava, se foi o Voltar)
            .onChange(of: key) {
                if browser.restoreScroll?.key == key { restore() } else { spot.position.scrollTo(edge: .top) }
            }
            .onChange(of: browser.testScrollY) {
                guard let y = browser.testScrollY else { return }
                browser.testScrollY = nil
                spot.position.scrollTo(y: y)
            }
    }

    private func restore() {
        guard ready, let r = browser.restoreScroll, r.key == key else { return }
        browser.restoreScroll = nil
        guard r.y > 1 else { return }
        // uma volta depois, para as filas já terem tamanho
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { spot.position.scrollTo(y: r.y) }
    }
}

extension View {
    func remembersScroll(key: String, ready: Bool) -> some View {
        modifier(RememberScroll(key: key, ready: ready))
    }
}
