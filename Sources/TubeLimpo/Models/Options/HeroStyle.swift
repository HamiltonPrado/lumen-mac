import CoreGraphics

/// Destaque do Início: baixo (por defeito), grande ou desligado.
enum HeroStyle: String, CaseIterable, Identifiable {
    case large, compact, off
    var id: String { rawValue }

    static var current: HeroStyle { TestMode.defaults.string(forKey: Pref.heroStyle).flatMap(HeroStyle.init) ?? .compact }

    var title: String {
        switch self {
        case .large: L("Grande")
        case .compact: L("Baixo")
        case .off: L("Desligado")
        }
    }

    /// `card`: no claro o destaque é um cartão com margens; no escuro vai até às bordas, por baixo da barra
    func height(window: CGFloat, card: Bool) -> CGFloat {
        switch self {
        case .large: min(card ? 480 : 560, max(card ? 240 : 280, window * (card ? 0.52 : 0.6)))
        // menos do que isto era uma faixa: a miniatura ocupava só um terço da largura
        case .compact: min(card ? 400 : 460, max(card ? 230 : 270, window * (card ? 0.44 : 0.5)))
        case .off: 0
        }
    }
}
