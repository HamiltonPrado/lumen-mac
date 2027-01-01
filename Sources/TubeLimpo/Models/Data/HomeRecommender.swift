import Foundation

/// Escolhe e ordena os vídeos do Início a partir das recomendações do YouTube, para não aparecerem
/// sempre os mesmos: tira o que já foi visto, desce o que já apareceu várias vezes sem ser aberto,
/// limita vídeos do mesmo canal e varia um pouco a ordem a cada carregamento.
@MainActor
enum HomeRecommender {
    // MARK: Memória do que apareceu no topo do Início

    private static var account = Accounts.activeId
    private static var key: String { Accounts.key("homeImpressions", account) }   // [videoId: [vezes, última vez]]
    private static var defaults: UserDefaults { TestMode.defaults }
    private static var impressions = readImpressions()
    private static func readImpressions() -> [String: [Double]] { defaults.dictionary(forKey: key) as? [String: [Double]] ?? [:] }
    private static func readDates(_ k: String) -> [String: Double] { defaults.dictionary(forKey: k) as? [String: Double] ?? [:] }

    static func accountChanged() {
        account = Accounts.activeId
        impressions = readImpressions(); heroShown = readDates(heroKey); dismissed = readDates(dismissedKey)
    }

    /// Regista os vídeos mostrados em destaque (topo do Início)
    static func recordShown(_ videos: [Video]) {
        let now = Date().timeIntervalSince1970
        for v in videos {
            var e = impressions[v.id] ?? [0, 0]
            // a mesma sessão de Início não conta duas vezes (recarregar logo a seguir)
            if now - e[1] > 15 * 60 { e[0] += 1 }
            e[1] = now
            impressions[v.id] = e
        }
        // esquece o que é antigo (mais de 10 dias) e não deixa crescer
        impressions = impressions.filter { now - ($0.value.last ?? 0) < 10 * 86_400 }
        if impressions.count > 3000 {
            impressions = Dictionary(uniqueKeysWithValues: impressions.sorted { ($0.value.last ?? 0) > ($1.value.last ?? 0) }.prefix(2000).map { ($0.key, $0.value) })
        }
        defaults.set(impressions, forKey: key)
    }

    /// Vídeos que estiveram no destaque e quando (o destaque é o que mais se nota: roda mais depressa)
    private static var heroKey: String { Accounts.key("homeHeroShown", account) }
    private static var heroShown = readDates(heroKey)

    static func recordHero(_ videos: [Video]) {
        let now = Date().timeIntervalSince1970
        for v in videos where heroShown[v.id] == nil || now - heroShown[v.id]! > 15 * 60 { heroShown[v.id] = now }
        heroShown = heroShown.filter { now - $0.value < 3 * 86_400 }
        defaults.set(heroShown, forKey: heroKey)
    }

    private static func inHeroRecently(_ id: String) -> Bool {
        guard let t = heroShown[id] else { return false }
        let age = Date().timeIntervalSince1970 - t
        return age > 15 * 60 && age < 12 * 3600   // na mesma sessão (recarregar) pode ficar
    }

    /// Quantas vezes apareceu nos últimos dias (pesa menos com o tempo)
    private static func shownWeight(_ id: String) -> Double {
        guard let e = impressions[id], e.count >= 2 else { return 0 }
        let days = (Date().timeIntervalSince1970 - e[1]) / 86_400
        return e[0] * max(0, 1 - days / 5)
    }

    /// Clicado: deixa de contar como "apareceu e não foi aberto"
    static func opened(_ id: String) {
        guard impressions[id] != nil else { return }
        impressions[id] = nil
        defaults.set(impressions, forKey: key)
    }

    // MARK: "Não tenho interesse"

    private static var dismissedKey: String { Accounts.key("homeDismissed", account) }
    private static var dismissed = readDates(dismissedKey)

    static func dismiss(_ id: String) {
        let now = Date().timeIntervalSince1970
        dismissed[id] = now
        dismissed = dismissed.filter { now - $0.value < 60 * 86_400 }
        defaults.set(dismissed, forKey: dismissedKey)
    }

    static func isDismissed(_ id: String) -> Bool { dismissed[id] != nil }

    // MARK: Escolha

    /// - Parameters:
    ///   - candidates: recomendações do YouTube, pela ordem dele
    ///   - watched: ids já vistos (histórico do YouTube e o que se viu no Lumen)
    /// - Returns: o destaque (5, canais diferentes) e "Para ti"
    static func pick(_ candidates: [Video], watched: Set<String>, library: PersonalLibrary) -> (hero: [Video], forYou: [Video]) {
        var seenIds = Set<String>()
        let unique = candidates.filter { !isDismissed($0.id) && seenIds.insert($0.id).inserted }
        var rng = SystemRandomNumberGenerator()

        let scored: [(Video, Double)] = unique.enumerated().compactMap { i, v in
            let music = ResumeStore.isMusicChannel(v.channel) || v.playlistId != nil
            let alreadyWatched = watched.contains(v.id) || (ResumeStore.fraction(v.id) ?? 0) > 0.85
            if alreadyWatched && !music { return nil }   // vídeos já vistos não voltam ao topo
            var s = -Double(i) * 0.5                     // a ordem do YouTube continua a contar
            s -= shownWeight(v.id) * 6                   // apareceu várias vezes e não foi aberto: desce
            if alreadyWatched { s -= 12 }                // músicas: podem voltar, mas mais abaixo
            if (library.entries[v.id]?.plays ?? 0) > 2 { s -= 6 }
            s += Double.random(in: -3...3, using: &rng)  // um pouco diferente a cada carregamento
            return (v, s)
        }
        let ordered = scored.sorted { $0.1 > $1.1 }.map(\.0)

        // destaque: vídeos (não Mix), canais todos diferentes
        // (primeiro os que não estiveram no destaque nas últimas 12 h; se faltarem, completa com os outros)
        var hero: [Video] = []
        var heroChannels = Set<String>()
        for pass in 0..<2 {
            for v in ordered where v.playlistId == nil && hero.count < 5 && !hero.contains(where: { $0.id == v.id }) {
                if pass == 0, inHeroRecently(v.id) { continue }
                let ch = v.channelPath ?? v.channel
                if heroChannels.insert(ch).inserted { hero.append(v) }
            }
        }

        // "Para ti": no máximo 2 por canal, sem repetir o destaque
        var perChannel: [String: Int] = [:]
        let heroIds = Set(hero.map(\.id))
        let forYou = ordered.filter { v in
            guard !heroIds.contains(v.id) else { return false }
            let ch = v.channelPath ?? v.channel
            perChannel[ch, default: 0] += 1
            return ch.isEmpty || perChannel[ch]! <= 2
        }
        return (hero, Array(forYou.prefix(30)))
    }
}
