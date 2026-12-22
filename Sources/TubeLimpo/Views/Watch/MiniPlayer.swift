import SwiftUI

/// Mini-leitor: controlos que aparecem ao passar o rato; clique expande; arrastar muda de canto.
struct MiniPlayerOverlay: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    /// Largura máxima nesta janela
    var maxWidth: CGFloat = 720
    @StateObject private var hover = HoverState()
    @StateObject private var resize = MiniResizeState()
    static let minWidth: CGFloat = 240

    /// Controlos à vista (rato por cima; nos testes, TL_TEST_MINIHOVER=1 para os fotografar)
    private var shown: Bool { hover.on || TestMode.flag("MINIHOVER") }

    var body: some View {
        ZStack {
            VideoPoster(player: player, video: browser.lightVideo)
            Color.black.opacity(shown ? 0.35 : 0.001)
                .contentShape(Rectangle())
                .onTapGesture { browser.expandMini() }

            if shown {
                VStack {
                    HStack {
                        MiniButton(symbol: "xmark", label: "Fechar") { browser.closeMini() }
                        Spacer()
                        MiniButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Expandir") { browser.expandMini() }
                    }
                    Spacer()
                }
                .padding(8)
                .transition(.opacity)

                HStack(spacing: 12) {
                    // anterior: recomeça, ou volta ao vídeo / à música de antes
                    MiniButton(symbol: "backward.end.fill", label: browser.hasPrevious ? "Anterior" : "Recomeçar") { browser.playPrevious() }
                    MiniButton(symbol: player.paused ? "play.fill" : "pause.fill", size: 22,
                               label: player.paused ? "Reproduzir" : "Pausa") { browser.togglePlay() }
                    if let next = browser.nextVideo {
                        MiniButton(symbol: "forward.end.fill", label: L("Seguinte: %@", next.title)) { browser.playNext() }
                    }
                }
                .transition(.opacity)
            }

            // ao passar o rato: o título em baixo, sobre um degradê
            if shown, let v = browser.lightVideo {
                VStack {
                    Spacer()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(v.title)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        // o que toca a seguir (num Mix ou na fila toca sozinho; sem espaço num mini-leitor pequeno)
                        if browser.miniWidth >= 300, browser.continuesAutomatically, let next = browser.nextVideo {
                            Text(browser.inMix ? L("A seguir no Mix: %@", next.title) : L("A seguir: %@", next.title))
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.top, 18)
                    .padding(.bottom, 9)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            // progresso sempre visível, fino, em baixo
            if player.duration > 0, !player.live {
                VStack {
                    Spacer()
                    GeometryReader { g in
                        Capsule().fill(.white).frame(width: g.size.width * min(1, player.time / player.duration))
                    }
                    .frame(height: 3)
                    .background(.white.opacity(0.25))
                }
                .allowsHitTesting(false)
            }
        }
        // bordas viradas para o meio da janela: arrastar muda o tamanho (como as bordas de uma janela)
        .overlay(alignment: trailing ? .leading : .trailing) { resizeZone(.vertical).frame(width: 6) }
        .overlay(alignment: bottom ? .top : .bottom) { resizeZone(.horizontal).frame(height: 6) }
        .overlay(alignment: innerCorner) { resizeZone(.corner).frame(width: 16, height: 16) }
        .foregroundStyle(.white)
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(hover.on ? 0.25 : 0.1), lineWidth: 1))
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { browser.miniDrag = $0.translation }
                .onEnded { g in
                    // canto mais próximo do ponto para onde o gesto ia (projeção do movimento)
                    let p = g.predictedEndLocation
                    let start = g.startLocation
                    let dx = p.x - start.x, dy = p.y - start.y
                    let cur = browser.miniCorner
                    let right = abs(dx) > 120 ? dx > 0 : (cur == .bottomTrailing || cur == .topTrailing)
                    let bottom = abs(dy) > 80 ? dy > 0 : (cur == .bottomTrailing || cur == .bottomLeading)
                    withAnimation(.spring(duration: 0.4, bounce: 0.15)) {
                        browser.miniCorner = bottom ? (right ? .bottomTrailing : .bottomLeading)
                                                    : (right ? .topTrailing : .topLeading)
                        browser.miniDrag = .zero
                    }
                }
        )
        .help("Clica para voltar ao vídeo · arrasta para mudar de canto · arrasta a borda para mudar o tamanho")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Mini-leitor: %@", browser.lightVideo?.title ?? ""))
    }

    private var trailing: Bool { browser.miniCorner == .bottomTrailing || browser.miniCorner == .topTrailing }
    private var bottom: Bool { browser.miniCorner == .bottomTrailing || browser.miniCorner == .bottomLeading }
    /// O canto virado para o meio da janela: é por aí que o mini-leitor cresce
    private var innerCorner: Alignment {
        bottom ? (trailing ? .topLeading : .topTrailing) : (trailing ? .bottomLeading : .bottomTrailing)
    }

    enum ResizeEdge { case vertical, horizontal, corner }

    /// Zona invisível na borda: arrastar para o meio da janela aumenta, para o canto diminui
    private func resizeZone(_ edge: ResizeEdge) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .pointerStyle(.frameResize(position: position(edge)))
            .highPriorityGesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { g in
                        if resize.start == nil { resize.start = browser.miniWidth }
                        let dx = (trailing ? -1 : 1) * g.translation.width
                        let dy = (bottom ? -1 : 1) * g.translation.height * 16 / 9
                        let delta: CGFloat = switch edge {
                        case .vertical: dx
                        case .horizontal: dy
                        case .corner: abs(dx) > abs(dy) ? dx : dy
                        }
                        let w = min(maxWidth, max(Self.minWidth, (resize.start ?? 320) + delta))
                        var t = Transaction(); t.disablesAnimations = true
                        withTransaction(t) { browser.miniWidth = w }
                    }
                    .onEnded { _ in
                        resize.start = nil
                        browser.miniWidth = min(maxWidth, browser.miniWidth)
                        TestMode.defaults.set(Double(browser.miniWidth), forKey: "miniWidth")
                    }
            )
            .accessibilityHidden(true)
    }

    private func position(_ edge: ResizeEdge) -> FrameResizePosition {
        switch edge {
        case .vertical: trailing ? .leading : .trailing
        case .horizontal: bottom ? .top : .bottom
        case .corner: frameResizePosition
        }
    }

    private var frameResizePosition: FrameResizePosition {
        bottom ? (trailing ? .topLeading : .topTrailing) : (trailing ? .bottomLeading : .bottomTrailing)
    }
}

/// Largura no início do arrasto da pega (nil quando não se está a redimensionar)
@MainActor
final class MiniResizeState: ObservableObject {
    @Published var start: CGFloat?
}

private struct MiniButton: View {
    let symbol: String
    var size: CGFloat = 13
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: size > 16 ? 48 : 28, height: size > 16 ? 48 : 28)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .environment(\.colorScheme, .dark)
        .help(L(label))   // os nomes chegam em português: traduzidos aqui
        .accessibilityLabel(L(label))
    }
}
