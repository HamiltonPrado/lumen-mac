import Foundation


/// Um vídeo (ou mix) tal como aparece no Início nativo.
struct Video: Identifiable, Hashable, Sendable {
    let id: String          // videoId
    let playlistId: String?
    let title: String
    var channel: String
    let meta: String        // "1,2 M visualizações · há 3 dias"
    let badge: String?      // "15:49", "Mix", "EM DIRETO"
    let thumbnail: URL?
    var avatar: URL?
    let progress: Double?   // 0...1 já visto
    var channelPath: String? = nil  // "/@canal" ou "/channel/UC…"
    /// "Sem interesse" e "Não recomendar canal" do YouTube (só nas recomendações; dizem-lhe para não sugerir)
    var notInterestedToken: String? = nil
    var dontRecommendChannelToken: String? = nil
    /// Posição na playlist (só em páginas de playlist; serve para mover/tirar vídeos)
    var setVideoId: String? = nil
    /// Só no Histórico: o dia em que o viste ("Hoje", "Quinta-feira") e o código para o remover
    var day: String? = nil
    var removeToken: String? = nil

    /// Estreia ou direto marcado, ainda por começar (a etiqueta vem na língua pedida ao YouTube)
    var isUpcoming: Bool {
        badge.map { ["brevemente", "em breve", "upcoming", "próximamente", "à venir"].contains($0.lowercased()) } ?? false
    }

    var watchURL: URL {
        var s = "https://www.youtube.com/watch?v=\(id)"
        if let playlistId { s += "&list=\(playlistId)" }
        return URL(string: s)!
    }

    static func fallbackThumb(_ id: String) -> URL { URL(string: "https://i.ytimg.com/vi/\(id)/hq720.jpg")! }

    /// Miniatura e alternativas, por ordem: a que veio do YouTube pode ter expirado (endereços assinados),
    /// o hq720 não existe em vídeos antigos e os diretos têm imagens próprias. A vista tenta uma a uma.
    var thumbnailURLs: [URL] {
        var names = ["hq720.jpg", "hqdefault.jpg", "mqdefault.jpg"]
        if badge == "EM DIRETO" { names.insert("hqdefault_live.jpg", at: 0) }
        var list = [thumbnail].compactMap { $0 } + names.compactMap { URL(string: "https://i.ytimg.com/vi/\(id)/\($0)") }
        var seen = Set<String>()
        list.removeAll { !seen.insert($0.absoluteString).inserted }
        return list
    }

    /// Imagem grande para o destaque (maxres nem sempre existe; a vista recua para hq).
    var heroImage: URL { URL(string: "https://i.ytimg.com/vi/\(id)/maxresdefault.jpg")! }
    var heroFallback: URL { URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")! }
}

/// Cabeçalho de um canal (página nativa).
struct ChannelInfo: Sendable {
    var title: String
    var avatar: URL?
    var banner: URL?
    var subtitle: String   // "@canal · 1,2 M subscritores · 300 vídeos"
    var about: String
    /// Subscrição (só com sessão iniciada; nil = não se sabe, sem botão)
    var channelId: String? = nil
    var subscribed: Bool? = nil
    var subscribeParams: String? = nil
    var unsubscribeParams: String? = nil
}

struct Shelf: Identifiable, Sendable {
    enum Kind: String, Sendable { case forYou, continueWatching, subscriptions, watchLater, history, liked, playlists }
    let kind: Kind
    var title: String
    var videos: [Video]
    var id: Kind { kind }

    var seeAllPath: String {
        switch kind {
        case .forYou: "/"
        case .continueWatching: "/feed/history"
        case .subscriptions: "/feed/subscriptions"
        case .watchLater: "/playlist?list=WL"
        case .history: "/feed/history"
        case .liked: "/playlist?list=LL"
        case .playlists: "/feed/playlists"
        }
    }
}
