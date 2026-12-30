import Foundation

/// A letra de uma música: com tempos (acompanha a canção) ou só o texto.
struct Lyrics: Equatable {
    struct Line: Equatable { let time: Double?; let text: String }
    let lines: [Line]
    var synced: Bool { lines.first?.time != nil }

    /// O verso que se está a cantar
    func current(at t: Double) -> Int? { synced ? lines.lastIndex { ($0.time ?? .infinity) <= t } : nil }

    /// Formato LRC: "[01:02.34]verso" (um verso repetido pode trazer vários tempos)
    init?(lrc: String) {
        var out: [Line] = []
        for raw in lrc.split(whereSeparator: \.isNewline).prefix(600) {
            var rest = raw.drop { $0 == " " }
            var times: [Double] = []
            while let m = rest.prefixMatch(of: #/\[(\d{1,3}):(\d{1,2}(?:\.\d{1,3})?)\]\s*/#) {
                times.append((Double(m.1) ?? 0) * 60 + (Double(m.2) ?? 0))
                rest = rest[m.range.upperBound...]
            }
            let text = Self.clean(rest)
            times.forEach { out.append(Line(time: $0, text: text.isEmpty ? "♪" : text)) }
        }
        out.sort { ($0.time ?? 0) < ($1.time ?? 0) }
        // pausas seguidas contam como uma
        lines = out.enumerated().filter { $0.offset == 0 || $0.element.text != "♪" || out[$0.offset - 1].text != "♪" }.map(\.element)
        if !lines.contains(where: { $0.text != "♪" }) { return nil }
    }

    init?(plain: String) {
        lines = plain.split(whereSeparator: \.isNewline).prefix(600).map { Self.clean($0) }.filter { !$0.isEmpty }.map { Line(time: nil, text: $0) }
        if lines.isEmpty { return nil }
    }

    private static func clean(_ s: Substring) -> String { String(s.prefix(300)).trimmingCharacters(in: .whitespaces) }
}

/// Artista e canção, tirados do título do vídeo
struct SongName: Equatable {
    let artist: String, track: String

    init(artist: String, track: String) { self.artist = artist; self.track = track }

    init?(title: String, channel: String) {
        // "(Official Video)", "[4K Remaster]"… não fazem parte do nome; "(Reprise)" ou "(Acoustic)" sim
        var t = title.replacing(#/[\(\[【][^\)\]】]*[\)\]】]/#) { m in
            m.output.contains(#/(?i)official|oficial|officiel|video|vídeo|clip|audio|áudio|lyric|letra|legendado|remaster|visuali[sz]er|\bhd\b|\bhq\b|\b4k\b|\bmv\b|\bm\/v\b|feat|\bft\b/#) ? "" : String(m.output)
        }
        t = String(t.replacing(#/(?i)\s+(feat\.?|ft\.?)\s.*$/#, with: ""))
        t = String(t.split(separator: "|").first ?? "").trimmingCharacters(in: .whitespaces)
        if let m = t.firstMatch(of: #/\s+[-–—]\s+/#) {
            artist = String(t[..<m.range.lowerBound]).trimmingCharacters(in: .whitespaces)
            track = String(t[m.range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " \"“”'"))
        } else {
            // sem artista no título: é o canal ("Rick Astley - Topic", "RickAstleyVEVO")
            artist = String(channel.replacing(#/(?i)\s+-\s+(topic|tema|tópico|thème)$/#, with: "").replacing(#/VEVO$/#, with: "")
                .replacing(#/([a-z])([A-Z])/#) { "\($0.1) \($0.2)" })
            track = t
        }
        if artist.isEmpty || track.isEmpty { return nil }
    }

    /// "Track - Artista": alguns canais escrevem ao contrário
    var swapped: SongName { SongName(artist: track, track: artist) }

    static func plain(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    /// A resposta é mesmo desta canção? (a pesquisa também devolve parecidas)
    func matches(artist a: String, track t: String) -> Bool {
        let mine = Self.plain(track), theirs = Self.plain(t), me = Self.plain(artist), them = Self.plain(a)
        guard !mine.isEmpty, !theirs.isEmpty, !me.isEmpty, !them.isEmpty else { return false }
        return (theirs.hasPrefix(mine) || mine.hasPrefix(theirs)) && (them.contains(me) || me.contains(them))
    }
}

/// Letras do LRCLIB (gratuito, sem conta). Só com a autorização da pessoa: recebe o nome da canção e do artista.
enum LyricsAPI {
    struct Result: Decodable {
        let trackName: String?, artistName: String?, duration: Double?, plainLyrics: String?, syncedLyrics: String?
    }

    static func url(_ song: SongName) -> URL? {
        var c = URLComponents(string: "https://lrclib.net/api/search")
        c?.queryItems = [URLQueryItem(name: "track_name", value: song.track), URLQueryItem(name: "artist_name", value: song.artist)]
        return c?.url
    }

    /// A melhor resposta. Os tempos só servem se a gravação durar o mesmo: num vídeo com introdução, os versos vinham trocados.
    static func pick(_ all: [Result], song: SongName, duration: Double) -> Lyrics? {
        let mine = all.filter { song.matches(artist: $0.artistName ?? "", track: $0.trackName ?? "") }
            .sorted { abs(($0.duration ?? 0) - duration) < abs(($1.duration ?? 0) - duration) }
        for r in mine where abs((r.duration ?? 0) - duration) <= 3 {
            if let s = r.syncedLyrics, let l = Lyrics(lrc: s) { return l }
        }
        for r in mine { if let p = r.plainLyrics, let l = Lyrics(plain: p) { return l } }
        return nil
    }

    /// nil = não há letra; erro = sem rede ou o serviço não respondeu
    static func fetch(_ song: SongName, duration: Double) async throws -> Lyrics? {
        for s in [song, song.swapped] {
            guard let u = url(s) else { continue }
            let (data, resp) = try await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 12))
            guard (resp as? HTTPURLResponse)?.statusCode == 200, data.count < 4_000_000 else { throw URLError(.badServerResponse) }
            if let l = pick(try JSONDecoder().decode([Result].self, from: data), song: s, duration: duration) { return l }
        }
        return nil
    }
}

@MainActor
final class LyricsModel: ObservableObject {
    enum Phase: Equatable { case loading, none, failed, ready(Lyrics) }
    @Published private(set) var phase = Phase.loading
    private static var cache: [String: Phase] = [:]

    func load(_ video: Video, duration: Double) async {
        let key = video.id + video.title
        if let hit = Self.cache[key] { phase = hit; return }
        phase = .loading
        guard duration > 0 else { return }   // a duração escolhe a gravação certa: espera-se por ela
        guard let song = SongName(title: video.title, channel: video.channel) else { phase = .none; return }
        do {
            let l = try await LyricsAPI.fetch(song, duration: duration)
            if Task.isCancelled { return }
            phase = l.map(Phase.ready) ?? .none
            if Self.cache.count > 50 { Self.cache.removeAll() }
            Self.cache[key] = phase
        } catch {
            if !Task.isCancelled { phase = .failed }
        }
        TestMode.log("LETRA \({ if case .ready(let l) = phase { return "versos=\(l.lines.count) com tempos=\(l.synced)" }; return "\(phase)" }())")
    }
}
