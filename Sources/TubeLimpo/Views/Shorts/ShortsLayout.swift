import SwiftUI

/// Tamanhos do ecrã dos Shorts: leitor 9:16 à altura da janela, setas ao lado e o painel com o que sobrar
enum ShortsLayout {
    static let railWidth: CGFloat = 48
    static let gap: CGFloat = 20
    private static let minPanel: CGFloat = 260
    private static let margins: CGFloat = 64 + 24   // dos lados e entre o leitor e as setas

    static func playerSize(in size: CGSize) -> CGSize {
        let h = max(360, size.height - 32)
        let maxW = max(240, size.width - margins - railWidth - gap - minPanel)
        let w = min(h * 9 / 16, maxW)
        return CGSize(width: w, height: w * 16 / 9)
    }

    static func panelWidth(in size: CGSize) -> CGFloat {
        let left = size.width - margins - railWidth - gap - playerSize(in: size).width
        return min(420, max(minPanel, left))
    }
}

/// Deslizar em cima do Short: um gesto do trackpad (ou uma volta da roda) muda um Short, nunca vários.
struct ShortsScroll {
    private var sum: CGFloat = 0
    private var fired = false
    private var last = -Double.infinity

    enum Phase { case began, changed, ended, momentum, wheel }

    /// +1 = seguinte, −1 = anterior, 0 = nada
    mutating func step(_ dy: CGFloat, _ phase: Phase, at now: Double) -> Int {
        switch phase {
        case .momentum: return 0                       // a inércia não conta
        case .began: sum = 0; fired = false
        case .ended: sum = 0; fired = false; return 0
        case .changed: break
        case .wheel:                                   // rato: sem fases, só um intervalo entre mudanças
            guard dy != 0, now - last > 0.45 else { return 0 }
            last = now
            return dy < 0 ? 1 : -1
        }
        sum += dy
        guard !fired, abs(sum) > 40, now - last > 0.25 else { return 0 }
        fired = true; last = now
        return sum < 0 ? 1 : -1
    }
}
