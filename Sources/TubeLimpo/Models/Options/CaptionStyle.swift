import Foundation

/// Tamanho e fundo das legendas, escolhidos nas Definições ou no ⚙︎ do vídeo.
enum CaptionStyle {
    /// Os valores são os do leitor do YouTube (−1 … 3)
    enum Size: Int, CaseIterable {
        case small = -1, normal = 0, large = 2, huge = 4
        var title: String {
            switch self {
            case .small: "Pequeno"
            case .normal: "Normal"
            case .large: "Grande"
            case .huge: "Muito grande"
            }
        }
    }
    enum Background: String, CaseIterable {
        case youtube, none, solid
        var title: String {
            switch self {
            case .youtube: "Como no YouTube"
            case .none: "Sem fundo"
            case .solid: "Preto"
            }
        }
    }

    static var size: Size { Size(rawValue: TestMode.defaults.integer(forKey: Pref.captionSize)) ?? .normal }
    static var background: Background {
        TestMode.defaults.string(forKey: Pref.captionBackground).flatMap(Background.init) ?? .youtube
    }
    /// Como vai para o leitor: "tamanho,fundo"
    static var code: String { "\(size.rawValue),\(background.rawValue)" }
}
