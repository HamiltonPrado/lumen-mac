import AppKit
import SwiftUI

/// Abrir um vídeo: a imagem do cartão cresce até ao sítio do leitor (e volta ao cartão, ao fechar).
/// O leitor verdadeiro fica escondido durante a viagem; ao chegar tem a mesma imagem, e não se nota a troca.
@MainActor
final class CardFlight: ObservableObject {
    static let shared = CardFlight()

    struct Card { let rect: CGRect; let radius: CGFloat; let pixels: Int }
    struct Flight {
        let id: String, image: NSImage, card: Card
        var place: Place?, window: CGSize = .zero
    }

    /// Cartões debaixo do rato ou escolhidos com o teclado (só esses: medir todos ao deslizar pesava)
    var cards: [String: Card] = [:]
    @Published private(set) var flight: Flight?
    @Published private(set) var progress: CGFloat = 0   // 0 = cartão, 1 = leitor
    @Published private(set) var playerRect: CGRect?
    /// A última abertura, para o caminho de volta (e a imagem que o leitor mostra até ter a grande)
    private(set) var last: Flight?
    private var token = 0

    func playerMoved(_ r: CGRect) { if r != .zero, r != playerRect { playerRect = r } }

    private var duration: Double { TestMode.value("FLIGHT").flatMap(Double.init) ?? 0.42 }

    /// - Returns: true se a imagem vai voar
    func open(_ v: Video, from place: Place?, window: CGSize?) -> Bool {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, place?.isVideo == false, let window, let card = cards[v.id],
              let image = ImageLoader.shared.firstCached(v.thumbnailURLs, maxPixel: card.pixels) else { last = nil; return false }
        let f = Flight(id: v.id, image: image, card: card, place: place, window: window)
        last = f
        cards = [:]
        start(f, from: 0, to: 1)
        return true
    }

    func close(_ v: Video, to place: Place, window: CGSize?) {
        guard let f = last, f.id == v.id, f.place == place, f.window == window, playerRect != nil,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        last = nil
        start(f, from: 1, to: 0)
    }

    private func start(_ f: Flight, from a: CGFloat, to b: CGFloat) {
        token += 1
        let mine = token
        flight = f; progress = a
        TestMode.log("VOO \(a) → \(b) cartão=\(f.card.rect.integral)")
        DispatchQueue.main.async { [self] in   // no ciclo seguinte: a imagem tem de existir primeiro no ponto de partida
            withAnimation(.smooth(duration: duration), completionCriteria: .logicallyComplete) { progress = b } completion: { [self] in
                if token == mine { flight = nil; TestMode.log("VOO acabou leitor=\(String(describing: playerRect?.integral))") }
            }
        }
    }
}

/// A imagem em viagem, por cima de tudo
struct CardFlightLayer: View {
    @ObservedObject private var model = CardFlight.shared
    let origin: CGPoint

    var body: some View {
        if let f = model.flight {
            Color.clear
                .overlay { Image(nsImage: f.image).resizable().aspectRatio(contentMode: .fill) }
                .modifier(FlightFrame(progress: model.progress, from: f.card.rect, to: model.playerRect ?? f.card.rect, radius: f.card.radius, origin: origin))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct FlightFrame: ViewModifier, Animatable {
    var progress: CGFloat
    let from: CGRect, to: CGRect, radius: CGFloat, origin: CGPoint
    nonisolated var animatableData: CGFloat { get { progress } set { progress = newValue } }

    func body(content: Content) -> some View {
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
        return content
            .overlay(.black.opacity(0.25 * progress))   // chega com o mesmo tom da imagem do leitor
            .frame(width: max(1, mix(from.width, to.width)), height: max(1, mix(from.height, to.height)))
            .clipShape(.rect(cornerRadius: max(0, mix(radius, 16))))
            .shadow(color: .black.opacity(0.6 * progress), radius: 30, y: 16)
            .position(x: mix(from.midX, to.midX) - origin.x, y: mix(from.midY, to.midY) - origin.y)
    }
}

/// O leitor não se vê enquanto a imagem não chega (quase invisível: escondida de todo, a página web parava)
struct HiddenInFlight: ViewModifier {
    @ObservedObject private var model = CardFlight.shared
    func body(content: Content) -> some View { content.opacity(model.flight == nil ? 1 : 0.001) }
}

/// Miniatura de onde a imagem pode partir
struct FlightSource: ViewModifier {
    let id: String
    let active: Bool
    let radius: CGFloat
    let pixels: Int

    func body(content: Content) -> some View {
        content.background {
            if active {
                GeometryReader { g in
                    let r = g.frame(in: .global)
                    Color.clear
                        .onAppear { CardFlight.shared.cards[id] = .init(rect: r, radius: radius, pixels: pixels) }
                        .onChange(of: r) { CardFlight.shared.cards[id] = .init(rect: r, radius: radius, pixels: pixels) }
                        .onDisappear { CardFlight.shared.cards[id] = nil }
                }
            }
        }
    }
}
