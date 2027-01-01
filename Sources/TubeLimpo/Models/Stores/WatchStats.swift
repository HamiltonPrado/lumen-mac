import Foundation

/// Tempo visto por dia, por hora e por canal. Fica só neste Mac e cada conta tem o seu.
/// Conta o tempo do relógio com o vídeo a andar: a 2×, uma hora de vídeo são 30 minutos vistos.
struct WatchLog: Codable, Equatable {
    struct Day: Codable, Equatable {
        var seconds = 0.0
        /// Segundos em cada hora do dia ("0"…"23")
        var hours: [String: Double] = [:]
        var channels: [String: Double] = [:]
    }
    var days: [String: Day] = [:]      // "2026-12-24"
    /// Nome do canal → endereço, para o abrir
    var paths: [String: String] = [:]
    /// Limite por dia em minutos (0 = sem limite) e o tempo a mais que se deu hoje
    var limit = 0
    var extraDay = ""
    var extra = 0.0

    static let keptDays = 366

    static func key(_ d: Date, _ cal: Calendar = .current) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    mutating func add(_ seconds: Double, channel: String?, path: String?, at now: Date, calendar: Calendar = .current) {
        guard seconds > 0 else { return }
        let k = Self.key(now, calendar), isNew = days[k] == nil
        var day = days[k] ?? Day()
        day.seconds += seconds
        day.hours[String(calendar.component(.hour, from: now)), default: 0] += seconds
        if let channel, !channel.isEmpty {
            day.channels[channel, default: 0] += seconds
            if let path { paths[channel] = path }
        }
        days[k] = day
        if isNew { prune() }
    }

    /// Só o último ano (as chaves ordenam-se como as datas)
    private mutating func prune() {
        guard days.count > Self.keptDays else { return }
        for k in days.keys.sorted().prefix(days.count - Self.keptDays) { days[k] = nil }
        let used = Set(days.values.flatMap(\.channels.keys))
        paths = paths.filter { used.contains($0.key) }
    }

    func seconds(on d: Date, _ cal: Calendar = .current) -> Double { days[Self.key(d, cal)]?.seconds ?? 0 }

    /// Falta tempo até ao limite? (nil = sem limite)
    func remaining(at now: Date, _ cal: Calendar = .current) -> Double? {
        guard limit > 0 else { return nil }
        let more = extraDay == Self.key(now, cal) ? extra : 0
        return Double(limit) * 60 + more - seconds(on: now, cal)
    }

    /// Dá mais tempo a contar de agora, só para hoje
    mutating func extend(_ seconds: Double, at now: Date, _ cal: Calendar = .current) {
        extraDay = Self.key(now, cal)
        extra = max(0, self.seconds(on: now, cal) - Double(limit) * 60) + seconds
    }

    /// Resumo dos últimos `count` dias, o de hoje no fim
    struct Summary: Equatable {
        struct Bar: Equatable, Identifiable { var date: Date, seconds: Double; var id: Date { date } }
        struct Channel: Equatable, Identifiable { var name: String, path: String?, seconds: Double; var id: String { name } }
        var bars: [Bar] = []
        var hours = [Double](repeating: 0, count: 24)
        var channels: [Channel] = []
        var total = 0.0
        /// Os mesmos dias, imediatamente antes (nil: ainda não se contava nessa altura)
        var previous: Double?
        /// Média por dia, só desde que se começou a contar
        var average = 0.0
    }

    func summary(days count: Int, now: Date, calendar cal: Calendar = .current) -> Summary {
        var s = Summary(), byChannel: [String: Double] = [:]
        // meio-dia: a mudança da hora não salta nem repete um dia
        let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now
        func date(_ back: Int) -> Date { cal.date(byAdding: .day, value: -back, to: noon) ?? noon }
        let first = days.keys.min()
        for back in stride(from: count - 1, through: 0, by: -1) {
            let d = date(back), day = days[Self.key(d, cal)]
            s.bars.append(.init(date: d, seconds: day?.seconds ?? 0))
            s.total += day?.seconds ?? 0
            for (h, v) in day?.hours ?? [:] { if let i = Int(h), s.hours.indices.contains(i) { s.hours[i] += v } }
            for (c, v) in day?.channels ?? [:] { byChannel[c, default: 0] += v }
        }
        s.channels = byChannel.map { .init(name: $0.key, path: paths[$0.key], seconds: $0.value) }
            .sorted { ($0.seconds, $1.name) > ($1.seconds, $0.name) }
        if let first {
            let counted = (0..<count).filter { Self.key(date($0), cal) >= first }.count
            s.average = counted > 0 ? s.total / Double(counted) : 0
            // só se compara com um período inteiro
            if first <= Self.key(date(2 * count - 1), cal) {
                s.previous = (count..<2 * count).reduce(0) { $0 + seconds(on: date($1), cal) }
            }
        }
        return s
    }
}

@MainActor
final class WatchStats: ObservableObject {
    static let shared = WatchStats()

    /// O que está no ecrã: atualiza-se uma vez por minuto visto, não a cada aviso do leitor (4 por segundo)
    @Published private(set) var shown: WatchLog
    /// O limite de hoje foi atingido: mostra o aviso
    @Published private(set) var limitReached = false
    @Published var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            TestMode.defaults.set(enabled, forKey: Pref.watchStats)
            lastTick = nil
            if !enabled { limitHit = false; limitReached = false }
            flush()
        }
    }

    private var log: WatchLog
    private var account: String
    private var lastTick: Date?
    private var unsaved = 0.0
    private var limitAt = Date.distantPast
    /// Já se avisou (mesmo que o aviso tenha sido fechado): voltar a reproduzir dá mais 15 minutos
    private var limitHit = false

    /// Um intervalo maior do que isto não foi tempo a ver: o Mac dormiu ou o leitor parou
    nonisolated static let maxGap = 10.0

    private init() {
        account = Accounts.activeId
        let l = Self.read(Accounts.activeId)
        log = l; shown = l
        enabled = TestMode.defaults.object(forKey: Pref.watchStats) as? Bool ?? true
    }

    private static func key(_ account: String) -> String { "watchLog." + account }
    private static func read(_ account: String) -> WatchLog {
        TestMode.defaults.data(forKey: key(account)).flatMap { try? JSONDecoder().decode(WatchLog.self, from: $0) } ?? WatchLog()
    }

    /// Chamado a cada aviso do leitor (ou da TV). Devolve true quando se acabou de chegar ao limite: é altura de parar o vídeo
    func tick(_ video: Video, playing: Bool, now: Date = Date()) -> Bool {
        guard enabled else { return false }
        guard playing else {
            if lastTick != nil { lastTick = nil; flush() }
            return false
        }
        // voltou a carregar em reproduzir depois do aviso: é um lembrete, não um bloqueio
        if limitHit, log.remaining(at: now) ?? 1 > 0 { limitHit = false; limitReached = false }   // já é outro dia
        if limitHit {
            if now.timeIntervalSince(limitAt) > 2 { moreTime(15 * 60, now: now) }
            return false
        }
        defer { lastTick = now }
        if let last = lastTick {
            let d = now.timeIntervalSince(last)
            if d > 0, d <= Self.maxGap {
                // num Mix acabado de abrir ainda não se sabe o canal da música
                log.add(d, channel: video.playlistId == nil ? video.channel : nil, path: video.channelPath, at: now)
                unsaved += d
                if unsaved >= 60 { flush() }
            }
        }
        if let left = log.remaining(at: now), left <= 0 {
            limitHit = true; limitReached = true; limitAt = now; lastTick = nil
            flush()
            return true
        }
        return false
    }

    /// Mais tempo para hoje (nil = sem limite até amanhã)
    func moreTime(_ seconds: Double?, now: Date = Date()) {
        log.extend(seconds ?? 86400, at: now)
        limitHit = false; limitReached = false
        flush()
    }

    func dismissLimit() { limitReached = false }

    func setLimit(_ minutes: Int) {
        log.limit = minutes; log.extraDay = ""; log.extra = 0
        limitHit = false; limitReached = false
        flush()
    }

    /// Apaga o que se contou; o limite fica
    func erase() {
        var fresh = WatchLog(); fresh.limit = log.limit
        log = fresh; lastTick = nil
        limitHit = false; limitReached = false
        flush()
    }

    func flush() {
        unsaved = 0
        TestMode.log("TEMPO guardado: \(Int(log.seconds(on: Date()))) s hoje")
        if shown != log { shown = log }
        if let d = try? JSONEncoder().encode(log) { TestMode.defaults.set(d, forKey: Self.key(account)) }
    }

    func switchAccount(to id: String) {
        guard id != account else { return }
        flush()
        account = id; lastTick = nil; limitHit = false; limitReached = false
        log = Self.read(id); shown = log
    }

    static func remove(_ account: String) { TestMode.defaults.removeObject(forKey: key(account)) }

    #if LUMEN_TESTS
    /// Só em teste: dados inventados, para ver a página
    func fill(_ l: WatchLog) { log = l; flush() }
    #endif

    /// "1 h 12 min", "45 min", "menos de 1 min"
    nonisolated static func text(_ s: Double) -> String {
        let m = Int(s / 60)
        if m < 1 { return s > 0 ? L("menos de 1 min") : "0 min" }
        return m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }
}
