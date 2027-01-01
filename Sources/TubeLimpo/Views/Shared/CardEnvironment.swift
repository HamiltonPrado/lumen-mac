import SwiftUI

/// Liga nas páginas onde se procuram vídeos novos (Subscrições, canais): os já vistos ficam apagados
struct DimWatchedKey: EnvironmentKey { static let defaultValue = false }

/// Tamanho dos controlos do leitor: 1 na janela, maior no modo sofá
struct PlayerScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

extension EnvironmentValues {
    var playerScale: CGFloat {
        get { self[PlayerScaleKey.self] }
        set { self[PlayerScaleKey.self] = newValue }
    }
}

/// false nas filas que não têm o cartão escolhido (o mesmo vídeo pode estar em várias filas do canal)
struct KeyRowActiveKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    var keyRowActive: Bool {
        get { self[KeyRowActiveKey.self] }
        set { self[KeyRowActiveKey.self] = newValue }
    }
}

/// Página do Histórico: os cartões mostram o ✕
struct RemovesFromHistoryKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var removesFromHistory: Bool {
        get { self[RemovesFromHistoryKey.self] }
        set { self[RemovesFromHistoryKey.self] = newValue }
    }
}

/// O canal da página aberta (nil fora das páginas de canal)
struct PageChannelKey: EnvironmentKey { static let defaultValue: String? = nil }

extension EnvironmentValues {
    var pageChannel: String? {
        get { self[PageChannelKey.self] }
        set { self[PageChannelKey.self] = newValue }
    }
}

extension EnvironmentValues {
    var dimWatched: Bool {
        get { self[DimWatchedKey.self] }
        set { self[DimWatchedKey.self] = newValue }
    }
}
