import SwiftUI

/// Um botão de comando da TV: simples na barra e no painel, em vidro por cima do vídeo.
struct CastButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 14
    var side: CGFloat = 34
    var glass = false
    let action: () -> Void

    var body: some View {
        let b = Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: side, height: side).contentShape(Circle())
        }
        .help(label).accessibilityLabel(label)
        if glass { b.buttonStyle(.glass).buttonBorderShape(.circle) } else { b.buttonStyle(CardPressStyle()) }
    }
}

extension CastButton {
    /// Reproduzir ou pausa, conforme o que a TV está a fazer
    static func play(_ browser: Browser, size: CGFloat, side: CGFloat = 34, glass: Bool = false) -> CastButton {
        let paused = browser.tv.state.paused
        return CastButton(symbol: paused ? "play.fill" : "pause.fill", label: paused ? L("Reproduzir") : L("Pausa"),
                          size: size, side: side, glass: glass) { browser.castTogglePlay() }
    }
}

@MainActor
final class CastDrag: ObservableObject { @Published var value: Double? }

/// Barra de tempo da TV: clicar ou arrastar salta. O tempo avança sozinho entre os avisos da TV.
struct CastProgress: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var link: TVLink
    /// Fina e sem os tempos (na barra de baixo)
    var slim = false
    @StateObject private var drag = CastDrag()

    var body: some View {
        let total = link.state.duration
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let now = drag.value ?? browser.castTime
            HStack(spacing: 10) {
                if !slim { time(now) }
                GeometryReader { geo in
                    let w = max(1, geo.size.width)
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.18))
                        Capsule().fill(.primary).frame(width: total > 0 ? w * min(1, now / total) : 0)
                        // partes a saltar, nas mesmas cores do leitor do Mac
                        ForEach(total > 0 ? link.segments.filter { $0.category.enabled && $0.start < total } : []) { s in
                            Rectangle().fill(s.category.color.opacity(0.85))
                                .frame(width: max(2, w * (min(s.end, total) - s.start) / total))
                                .offset(x: w * s.start / total)
                        }
                    }
                    .frame(height: slim ? 3 : 5)
                    .clipShape(Capsule())
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { g in if total > 0 { drag.value = total * min(1, max(0, g.location.x / w)) } }
                        .onEnded { _ in if let v = drag.value { browser.castSeek(to: v) }; drag.value = nil })
                }
                .frame(height: slim ? 9 : 20)
                if !slim { time(total) }
            }
        }
        .opacity(total > 0 ? 1 : 0.4)
        .accessibilityElement()
        .accessibilityLabel("Tempo na TV")
        .accessibilityValue(L("%@ de %@", PlayerState.spoken(browser.castTime), PlayerState.spoken(total)))
        .accessibilityAdjustableAction { d in browser.castSeek(by: d == .increment ? 10 : -10) }
    }

    private func time(_ t: Double) -> some View {
        Text(PlayerState.clock(t)).font(.system(size: 12, weight: .medium).monospacedDigit()).opacity(0.85).fixedSize()
    }
}

/// Volume da TV (só quando ela já o disse)
struct CastVolume: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var link: TVLink

    var body: some View {
        if let v = link.state.volume {
            HStack(spacing: 6) {
                Button { browser.castToggleMute() } label: {
                    Image(systemName: v == 0 ? "speaker.slash.fill" : v < 50 ? "speaker.wave.1.fill" : "speaker.wave.3.fill")
                        .font(.system(size: 13, weight: .semibold)).frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(v == 0 ? L("Ativar som") : L("Silenciar"))
                .accessibilityLabel(v == 0 ? L("Ativar som") : L("Silenciar"))
                Slider(value: Binding(get: { Double(v) }, set: { browser.castSetVolume(Int($0.rounded())) }), in: 0...100)
                    .controlSize(.mini)
                    .help(L("Volume da TV: %lld %%", v))
                    .accessibilityLabel("Volume da TV")
            }
        }
    }
}
