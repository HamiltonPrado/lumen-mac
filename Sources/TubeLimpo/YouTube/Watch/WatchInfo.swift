import Foundation

/// Um comentário (ou resposta) do YouTube.
struct Comment: Identifiable, Hashable, Sendable {
    let id: String
    let author: String
    let avatar: URL?
    let text: String
    let time: String
    let likes: String
    let replyCount: Int
    let replyToken: String?
    let verified: Bool
    let creator: Bool
}

/// Detalhes do vídeo lidos da mesma página que os comentários (sem pedidos extra).
struct WatchInfo: Sendable {
    struct Run: Sendable { let start: Int; let length: Int; let url: URL }
    struct Chapter: Sendable, Hashable { let title: String; let start: Double }
    var views = ""          // "865 000 visualizações"
    var date = ""           // "28/11/2026"
    var relative = ""       // "há 20 h"
    var description = ""
    var runs: [Run] = []    // links dentro da descrição (sites, tempos, canais)
    var chapters: [Chapter] = []
    var videoId = ""
    var title = ""                 // título real (num Mix, o cartão traz o título do Mix)
    var ownerName = ""             // dono do vídeo, com link para o canal
    var ownerPath: String?
    var ownerAvatar: URL?
    var ownerSubs = ""
    /// Colaborações: cada artista com o seu canal (o YouTube mostra-os numa janela "Canais")
    var collaborators: [Collaborator] = []
    var related: [Video] = []      // vídeos que o YouTube relaciona com este
    var playlistTitle = ""         // Mix / playlist (quando aberto com list=)
    var playlist: [Video] = []
    /// Miniaturas para a barra de tempo
    var storyboard: Storyboard?
    /// O YouTube não deixa ver este vídeo (só para apoiantes, privado, bloqueado no país…): o motivo
    var unplayableReason: String?
    /// Estreia ou direto marcado: a hora a que começa (só enquanto não começou)
    var startsAt: Date?
    /// Direto que já acabou e tem o chat gravado: o código para o abrir
    var chatReplay: String?

    /// "865 000 visualizações · há 20 h"
    var stats: String { [views, relative.isEmpty ? date : relative].filter { !$0.isEmpty }.joined(separator: " · ") }

    /// A primeira linha com texto (a descrição fechada só mostra isto)
    var descriptionStart: String {
        description.split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }.map { String($0.prefix(200)) } ?? ""
    }

    /// Descrição com links: sites abrem no navegador; tempos saltam no vídeo; canais abrem a página nativa.
    var attributedDescription: AttributedString {
        let ns = NSMutableAttributedString(string: description)
        let len = (description as NSString).length
        for r in runs where r.start >= 0 && r.start + r.length <= len {
            ns.addAttribute(.link, value: r.url, range: NSRange(location: r.start, length: r.length))
        }
        return (try? AttributedString(ns, including: \.foundation)) ?? AttributedString(description)
    }
}

/// Um artista de uma colaboração, com o seu canal e foto
struct Collaborator: Equatable {
    var name: String
    var path: String
    var avatar: URL?
    var subtitle = ""
}
