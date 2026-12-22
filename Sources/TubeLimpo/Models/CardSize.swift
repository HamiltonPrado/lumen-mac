import CoreGraphics

/// Tamanho dos cartões de vídeo, à escolha (⌘+ e ⌘−). As medidas estão todas aqui: a grelha, as filas
/// e as setas do teclado têm de concordar em quantos cartões cabem por linha.
enum CardSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }

    static var current: CardSize { TestMode.defaults.string(forKey: Pref.cardSize).flatMap(CardSize.init) ?? .medium }

    var title: String {
        switch self {
        case .small: L("Pequenos")
        case .medium: L("Médios")
        case .large: L("Grandes")
        }
    }

    /// Largura mínima e máxima de uma coluna da grelha
    var minimum: CGFloat { switch self { case .small: 208; case .medium: 260; case .large: 350 } }
    var maximum: CGFloat { switch self { case .small: 320; case .medium: 400; case .large: 540 } }
    /// Cartões das filas horizontais
    var shelf: CGFloat { switch self { case .small: 236; case .medium: 300; case .large: 390 } }
    var continueWatching: CGFloat { switch self { case .small: 284; case .medium: 360; case .large: 468 } }
    /// Shorts (verticais)
    var short: CGFloat { switch self { case .small: 150; case .medium: 190; case .large: 250 } }

    static let spacing: CGFloat = 24, shortSpacing: CGFloat = 16, margins: CGFloat = 80

    func columns(in pageWidth: CGFloat) -> Int { max(1, Int((pageWidth - Self.margins + Self.spacing) / (minimum + Self.spacing))) }
    func shortColumns(in pageWidth: CGFloat) -> Int { max(1, Int((pageWidth - Self.margins + Self.shortSpacing) / (short + Self.shortSpacing))) }

    /// A largura que uma coluna acaba por ter
    func columnWidth(in pageWidth: CGFloat) -> CGFloat {
        let n = CGFloat(columns(in: pageWidth))
        return min(maximum, (pageWidth - Self.margins - (n - 1) * Self.spacing) / n)
    }

    /// O tamanho seguinte (+1) ou anterior (−1); nil se já está no limite
    func stepped(_ d: Int) -> CardSize? {
        let all = Self.allCases, i = all.firstIndex(of: self)! + d
        return all.indices.contains(i) ? all[i] : nil
    }
}
