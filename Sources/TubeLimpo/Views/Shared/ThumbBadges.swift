import SwiftUI

// MARK: - Etiqueta da miniatura

/// O que já viste do vídeo: barra vermelha colada ao fundo da miniatura, igual em todas as listas
/// (o progresso que o YouTube manda ou, se não mandar, o guardado nesta app)
struct ThumbProgress: View {
    let video: Video
    var small = false

    var body: some View {
        if let p = video.progress ?? ResumeStore.fraction(video.id), p > 0.01 {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.35))
                    Rectangle().fill(Color.red).frame(width: g.size.width * min(p, 1))
                }
            }
            .frame(height: small ? 3 : 4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// A mesma etiqueta em todas as miniaturas: duração em vidro escuro, "EM DIRETO" a vermelho com ponto.
struct ThumbBadge: View {
    let text: String
    var small = false
    /// Ícone antes do texto (playlists: a pilha)
    var icon: String? = nil

    private var live: Bool { text == "EM DIRETO" }

    var body: some View {
        HStack(spacing: 4) {
            if live {
                LiveDot(size: small ? 5 : 6)
            } else if let icon {
                Image(systemName: icon).font(.system(size: small ? 9 : 10, weight: .semibold))
            }
            Text(live ? L("EM DIRETO") : text)
                .monospacedDigit()
        }
        .font(.system(size: small ? 11 : 12, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, small ? 5 : 7)
        .padding(.vertical, small ? 2 : 3)
        .background {
            if live {
                RoundedRectangle(cornerRadius: small ? 4 : 6).fill(Color.red)
            } else {
                RoundedRectangle(cornerRadius: small ? 4 : 6).fill(.black.opacity(0.55))
                    .background(.ultraThinMaterial, in: .rect(cornerRadius: small ? 4 : 6))
                    .environment(\.colorScheme, .dark)
            }
        }
        .padding(small ? 4 : 8)
    }
}

/// Ponto branco que pulsa devagar (diretos). Parado com "Reduzir movimento".
struct LiveDot: View {
    var size: CGFloat = 6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dot = Circle().fill(.white).frame(width: size, height: size)
        if reduceMotion {
            dot
        } else {
            dot.phaseAnimator([1.0, 0.35]) { v, phase in v.opacity(phase) } animation: { _ in .easeInOut(duration: 0.9) }
        }
    }
}
