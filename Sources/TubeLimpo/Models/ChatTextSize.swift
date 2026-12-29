import Foundation

/// Tamanho das letras do chat (na janela e em ecrã inteiro). Aumenta a página toda do chat,
/// para o YouTube voltar a calcular as linhas: só com letras maiores, as mensagens sobrepunham-se.
enum ChatTextSize: String, CaseIterable {
    case small, normal, large

    var title: String {
        switch self {
        case .small: "Pequeno"
        case .normal: "Normal"
        case .large: "Grande"
        }
    }
    var zoom: Double {
        switch self {
        case .small: 0.86
        case .normal: 1
        case .large: 1.28
        }
    }
    static var current: ChatTextSize { ChatTextSize(rawValue: TestMode.defaults.string(forKey: Pref.chatTextSize) ?? "") ?? .normal }
}
