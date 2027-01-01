import SwiftUI

/// Tamanhos do modo sofá: tudo cresce com o ecrã, para se ler ao longe.
enum CouchLayout {
    /// Escala das filas
    static func scale(_ width: CGFloat) -> CGFloat { min(1.7, max(0.7, width / 1440)) }
    static let margin: CGFloat = 56, gap: CGFloat = 24
    /// Quantos vídeos cabem lado a lado sem ficarem pequenos demais
    static func columns(_ width: CGFloat) -> Int {
        let k = scale(width)
        return min(7, max(3, Int((width - 2 * margin * k + gap * k) / ((230 + gap) * k))))
    }
    static func card(_ width: CGFloat) -> CGFloat {
        let k = scale(width), n = CGFloat(columns(width))
        return (width - 2 * margin * k - (n - 1) * gap * k) / n
    }
    /// Escala dos controlos do leitor (são desenhados para ver ao perto, por isso crescem mais)
    static func player(_ width: CGFloat) -> CGFloat { max(1.25, scale(width) * 1.5) }
}

/// O vídeo que está a dar, por cima dos controlos: no sofá não há página do vídeo para o dizer.
struct CouchNowPlaying: View {
    let video: Video
    @Environment(\.playerScale) private var k

    var body: some View {
        VStack(alignment: .leading, spacing: 4 * k) {
            Text(video.title)
                .font(.system(size: 24 * k, weight: .bold))
                .lineLimit(2)
            Text(video.channel)
                .font(.system(size: 14 * k, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: 720 * k, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}
