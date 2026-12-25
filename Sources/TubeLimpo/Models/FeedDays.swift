import Foundation

/// Há quanto tempo saiu um vídeo, lido do texto do YouTube ("há 16 h", "Transmitido há 2 dias", "3 weeks ago", "il y a 5 j")
enum VideoAge {
    /// Em horas; nil se o texto não tem data
    static func hours(_ meta: String) -> Double? {
        let m = meta.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "pt_PT"))
        guard let hit = m.firstMatch(of: #/(?:\b(?:ha|hace|il y a)\s+(\d+)\s*([a-z]+))|(?:\b(\d+)\s*([a-z]+)\s+ago\b)/#),
              let n = (hit.1 ?? hit.3).flatMap({ Double($0) }), let unit = hit.2 ?? hit.4 else { return nil }
        switch unit {
        case "s", "sec", "secs", "seg": return 0
        case "min", "mins", "mn": return n / 60
        case "h", "hr", "hrs": return n
        case "d", "j": return n * 24
        case "w", "wk", "wks", "sem": return n * 24 * 7
        case "m", "mo", "mos": return n * 24 * 30       // "il y a 10 m." e "hace 2 m" são meses
        case "y", "yr", "yrs", "a", "an", "ans": return n * 24 * 365
        default: break
        }
        // por extenso, no singular e no plural
        for (prefix, h) in [("segundo", 0), ("second", 0), ("minut", 1.0 / 60), ("hora", 1), ("hour", 1), ("heure", 1), ("dia", 24), ("day", 24),
                            ("jour", 24), ("semana", 168), ("week", 168), ("semaine", 168), ("mes", 720), ("month", 720), ("mois", 720),
                            ("ano", 8760), ("year", 8760), ("annee", 8760)] as [(String, Double)] where unit.hasPrefix(prefix) { return n * h }
        return nil
    }
}

/// Um dia (ou período) das Subscrições
struct FeedDay: Identifiable, Equatable {
    enum Kind: Int, CaseIterable { case today, yesterday, week, month, older, upcoming }
    let kind: Kind
    var videos: [Video]
    var id: Int { kind.rawValue }

    var title: String {
        switch kind {
        case .today: L("Hoje")
        case .yesterday: L("Ontem")
        case .week: L("Esta semana")
        case .month: L("Este mês")
        case .older: L("Mais antigos")
        case .upcoming: L("Brevemente")
        }
    }

    /// As horas contam pelo calendário: às 9 da manhã, "há 16 h" foi ontem
    static func kind(hours h: Double, now: Date, calendar: Calendar = .current) -> Kind {
        if h == .infinity { return .upcoming }
        if h < 24 { return calendar.isDate(now.addingTimeInterval(-h * 3600), inSameDayAs: now) ? .today : .yesterday }
        return h < 48 ? .yesterday : h < 24 * 7 ? .week : h < 24 * 30 ? .month : .older
    }
}

/// O feed das Subscrições por ordem de data. O YouTube manda primeiro os "relevantes" fora de ordem e, pelo meio,
/// um bloco de diretos com vários dias; o resto vem do mais novo para o mais antigo.
struct SubscriptionFeed {
    private let dated: [(video: Video, hours: Double)]

    /// - Parameter complete: não há mais páginas. Enquanto houver, os vídeos mais antigos do que o ponto a que o feed
    ///   já chegou esperam: se aparecessem já, as páginas seguintes entravam por cima deles e a lista saltava.
    init(_ videos: [Video], complete: Bool) {
        var last = 0.0
        var all: [(video: Video, hours: Double)] = []
        for v in videos {
            // estreias marcadas ("Brevemente", sem visualizações nem data): só no fim de tudo
            if v.meta.isEmpty, let b = v.badge, b != "EM DIRETO", !v.isShort, !b.contains(where: \.isNumber) { all.append((v, .infinity)); continue }
            // sem data no texto: fica ao pé do anterior
            let h = v.badge == "EM DIRETO" ? 0 : VideoAge.hours(v.meta)
            if let h, v.badge != "EM DIRETO" { last = h }
            all.append((v, h ?? last))
        }
        // onde o feed vai: a mais nova das últimas datas (uma antiga solta no fim não conta)
        if !complete, let reached = videos.lazy.reversed().compactMap({ $0.badge == "EM DIRETO" ? nil : VideoAge.hours($0.meta) }).prefix(5).min() {
            all.removeAll { $0.hours > reached }
        }
        dated = all.enumerated().sorted { ($0.element.hours, $0.offset) < ($1.element.hours, $1.offset) }.map(\.element)
    }

    var videos: [Video] { dated.map(\.video) }

    func days(now: Date, calendar: Calendar = .current, keep: (Video) -> Bool = { _ in true }) -> [FeedDay] {
        var out: [FeedDay] = []
        for (v, h) in dated where keep(v) {
            let k = FeedDay.kind(hours: h, now: now, calendar: calendar)
            if out.last?.kind == k { out[out.count - 1].videos.append(v) } else { out.append(FeedDay(kind: k, videos: [v])) }
        }
        return out
    }
}

/// Ordem da fila dos canais: primeiro os que publicaram há menos tempo
struct ChannelRecency: Equatable {
    private var rank: [String: Int] = [:]
    /// Quantos vídeos de hoje, ainda por ver, tem cada canal
    private var today: [String: Int] = [:]

    init() {}
    init(_ days: [FeedDay], unseen: (Video) -> Bool = { _ in true }) {
        var n = 0
        for d in days where d.kind != .upcoming {
            for v in d.videos {
                let k = v.channelPath?.lowercased() ?? v.channel
                if rank[k] == nil { rank[k] = n; n += 1 }
                if d.kind == .today, unseen(v) { today[k, default: 0] += 1 }
            }
        }
    }

    private func keys(_ c: SubChannel) -> [String] { [c.path.lowercased(), "/channel/" + c.id.lowercased(), c.name] }
    func newToday(_ c: SubChannel) -> Int { Set(keys(c)).reduce(0) { $0 + (today[$1] ?? 0) } }

    /// Com vídeos por ver primeiro, do mais recente para o mais antigo; os que não estão no feed ficam pela ordem do site
    func sorted(_ list: [SubChannel], new: Set<String>) -> [SubChannel] {
        list.enumerated().map { i, c in (c, new.contains(c.id) ? 0 : 1, keys(c).compactMap { rank[$0] }.min() ?? .max, i) }
            .sorted { ($0.1, $0.2, $0.3) < ($1.1, $1.2, $1.3) }.map(\.0)
    }
}
