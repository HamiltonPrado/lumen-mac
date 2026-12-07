import SwiftUI

/// Brilho que passa pelos esqueletos enquanto o conteúdo carrega.
/// A onda é medida no ecrã (não em cada bloco), por isso passa por todos os blocos ao mesmo tempo,
/// como uma só luz. Com "Reduzir movimento" fica parado.
struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.overlay {
                TimelineView(.animation) { tl in
                    GeometryReader { g in
                        let period = 1.8
                        let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                        let band: CGFloat = 420
                        let globalX = -band + (2600 + band) * t          // posição da luz no ecrã
                        let x = globalX - g.frame(in: .global).minX       // …na vista
                        LinearGradient(colors: [.clear, .white.opacity(scheme == .dark ? 0.07 : 0.45), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: band, height: g.size.height)
                            .offset(x: x)
                    }
                }
                .mask { content }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    func shimmer() -> some View { modifier(Shimmer()) }
}
