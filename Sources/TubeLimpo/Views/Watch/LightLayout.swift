import SwiftUI

// Ecrã de vídeo (leitor leve). Escala: espaçamento 8/12/16/24/32 · tipo 12/13/15/17/24 · raio 8/16.

/// Medidas do ecrã de vídeo: leitor o maior possível; em janelas largas "A seguir" fica numa coluna.
struct LightLayout {
    static let sideWidth: CGFloat = 340
    let playerWidth: CGFloat
    let playerHeight: CGFloat
    let wide: Bool          // coluna lateral "A seguir"
    let showUpNextRow: Bool // em janelas estreitas: fila horizontal por baixo

    init(size: CGSize, fullscreen: Bool, theater: Bool = false) {
        if fullscreen {
            wide = false; showUpNextRow = false
            playerWidth = size.width; playerHeight = size.height
            return
        }
        if theater {
            // modo cinema: a largura toda (sem coluna). Por baixo fica o mesmo espaço do modo normal: título,
            // canal e ações à vista, o resto desliza (com mais altura o vídeo tapava quase tudo).
            // Ganha-se tamanho quando a janela é alta; numa janela baixa o vídeo fica do tamanho normal.
            wide = false; showUpNextRow = false
            playerWidth = max(480, min(size.width - 64, (size.height - 16 - 150) * 16 / 9))
            playerHeight = playerWidth * 9 / 16
            return
        }
        let infoH: CGFloat = 16 + 150
        wide = size.width >= 1100
        if wide {
            let maxW = size.width - 32 * 2 - 24 - Self.sideWidth
            playerWidth = max(480, min(maxW, (size.height - infoH) * 16 / 9))
            showUpNextRow = false
        } else {
            let maxW = max(320, size.width - 64)
            let withRow = min(maxW, (size.height - infoH - 24 - 230) * 16 / 9)
            showUpNextRow = withRow >= 560
            playerWidth = showUpNextRow ? withRow : max(320, min(maxW, (size.height - infoH) * 16 / 9))
        }
        playerHeight = playerWidth * 9 / 16
    }
}
