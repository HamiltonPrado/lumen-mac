#if LUMEN_TESTS
import Foundation
import WebKit

/// Saúde dos dados do YouTube (TL_TEST_HEALTH=1, ou ./health.sh): o YouTube muda os formatos sem avisar.
/// Lê o Início, uma pesquisa, um canal, as Subscrições e um vídeo — só leitura, nunca escreve na conta —
/// e confirma que títulos, canais, números, durações e imagens têm o aspeto certo.
/// Do Início e das Subscrições (pessoais) só mostra contagens; das páginas públicas mostra o exemplo que falhou.
extension Browser {
    func healthSteps(_ i: Int) {
        guard i == 1 else { return }
        let store = webView.configuration.websiteDataStore
        Task {
            var r = HealthReport()
            let (cookie, loggedIn) = await HomeFeed.cookieHeader(from: store)

            if let home = try? await HomeFeed.fetchHome(cookie: cookie) {
                r.videos("Início", home.videos, personal: true, needsChannel: true)
                if loggedIn, let t = home.next {   // o modo sofá continua o Início
                    let p = await HomeFeed.homePage(token: t, store: store)
                    r.check("Início: mais páginas", p.videos.count >= 8 && p.next != nil, "\(p.videos.count) vídeos · mais páginas \(p.next != nil)")
                }
            } else { r.fail("Início", "não carregou") }

            if let s = await HealthReport.gather(atLeast: 10, fetch: { try await HomeFeed.fetch(path: SearchFilter().resultsPath($0), cookie: cookie) }) {
                r.videos("Pesquisa", s, personal: false, needsChannel: true)
            } else { r.fail("Pesquisa", "não carregou") }

            if let s = try? await HomeFeed.fetchList(path: SearchFilter(kind: .shorts).resultsPath("iphone"), cookie: cookie) {
                let named = s.shorts.filter { !$0.title.isEmpty && $0.meta.contains(where: \.isNumber) && $0.thumbnail != nil }.count
                r.check("Pesquisa de Shorts", s.shorts.count >= 10 && named * 10 >= s.shorts.count * 9 && s.next != nil,
                        "\(s.shorts.count) Shorts · completos \(named) · mais páginas \(s.next != nil)")
            } else { r.fail("Pesquisa de Shorts", "não carregou") }

            let found = await SearchAPI.channels("mkbhd", limit: 3)
            if let c = found.first {
                r.check("Pesquisa de canais", !c.name.isEmpty && c.avatar != nil && HealthReport.readableStat(c.subscribers),
                        "\(found.count) canais · '\(c.subscribers)'")
            } else { r.fail("Pesquisa de canais", "sem resultados") }

            if let ch = await HealthReport.again({ try await HomeFeed.fetchChannel(path: "/@MKBHD", cookie: cookie) }, until: { $0.info != nil }), let info = ch.info {
                r.check("Canal: cabeçalho", !info.title.isEmpty && info.avatar != nil && HealthReport.readableStat(info.subtitle),
                        "'\(info.subtitle)'")
                r.check("Canal: separadores", ch.tabs.count >= 3, "\(ch.tabs.count) separadores")
                r.videos("Canal: vídeos", ch.videos, personal: false, needsChannel: false)
            } else { r.fail("Canal", "não carregou") }

            if loggedIn {
                if let s = try? await HomeFeed.fetch(path: "/feed/subscriptions", cookie: cookie) {
                    r.videos("Subscrições", s, personal: true, needsChannel: true)
                } else { r.fail("Subscrições", "não carregou") }
            } else { print("HEALTH – Subscrições: sem sessão, não verificado") }

            // o YouTube às vezes responde vazio: uma segunda tentativa antes de dar erro
            var watch = try? await CommentsAPI.watchPage(videoId: "dQw4w9WgXcQ")
            if watch?.info.title.isEmpty ?? true {
                try? await Task.sleep(for: .seconds(2))
                watch = try? await CommentsAPI.watchPage(videoId: "dQw4w9WgXcQ")
            }
            if let w = watch?.info {
                r.check("Vídeo: dados", !w.title.isEmpty && !w.ownerName.isEmpty && w.ownerAvatar != nil
                        && w.views.contains(where: \.isLetter) && !w.description.isEmpty,
                        "'\(w.views)' · '\(w.ownerSubs)'")
                r.videos("Vídeo: relacionados", w.related, personal: false, needsChannel: true)
            } else { r.fail("Vídeo", "não carregou") }

            print("HEALTH RESULTADO \(r.failures == 0 ? "ok" : "falhou \(r.failures)") · \(r.checks) verificações")
            fflush(stdout)
        }
    }
}

struct HealthReport {
    var checks = 0, failures = 0

    mutating func check(_ name: String, _ ok: Bool, _ detail: String) {
        checks += 1
        if !ok { failures += 1 }
        print("HEALTH \(ok ? "✓" : "✗") \(name): \(detail)")
    }

    /// A primeira página de uma pesquisa às vezes traz só 2 ou 3 vídeos, sem nada ter mudado no formato:
    /// repete com outra palavra (a mesma traz os mesmos) até juntar os suficientes. nil se nenhuma tentativa respondeu.
    static func gather(atLeast n: Int, words: [String] = ["synthwave", "iphone", "guitarra", "receitas", "astronomia"],
                       pause: Duration = .seconds(1), fetch: (_ word: String) async throws -> [Video]) async -> [Video]? {
        var all: [Video]?
        for (i, word) in words.enumerated() {
            if i > 0 { try? await Task.sleep(for: pause) }
            guard let page = try? await fetch(word) else { continue }
            // só tira os que já vieram noutra tentativa: repetidos dentro da mesma página continuam a notar-se
            let seen = Set((all ?? []).map(\.id))
            all = (all ?? []) + page.filter { !seen.contains($0.id) }
            if all!.count >= n { break }
        }
        return all
    }

    /// O YouTube às vezes responde vazio: mais duas tentativas antes de dar erro. Devolve a última resposta.
    static func again<T>(_ fetch: () async throws -> T, until ok: (T) -> Bool, pause: Duration = .seconds(2)) async -> T? {
        var last: T?
        for i in 0..<3 {
            if i > 0 { try? await Task.sleep(for: pause) }
            if let r = try? await fetch() { last = r; if ok(r) { break } }
        }
        return last
    }

    mutating func fail(_ name: String, _ why: String) { check(name, false, why) }

    /// Números com palavras ("21,5 milhões de subscritores"), não colados ("21,5 M1,8 mil")
    static func readableStat(_ s: String) -> Bool {
        s.contains(where: \.isNumber) && s.contains(where: \.isLetter) && glued(s) == nil
    }

    /// "M1,8": uma letra logo seguida de um algarismo, sinal de texto colado
    static func glued(_ s: String) -> String? {
        // os @nomes dos canais podem ter números ("@canal123"): ficam de fora
        let t = s.split(separator: " ").filter { !$0.hasPrefix("@") }.joined(separator: " ")
        return t.range(of: #"\p{L}\d"#, options: .regularExpression).map { String(t[$0]) }
    }

    mutating func videos(_ name: String, _ v: [Video], personal: Bool, needsChannel: Bool) {
        guard v.count >= 5 else { fail(name, "só \(v.count) vídeos"); return }
        let n = Double(v.count)
        func share(_ f: (Video) -> Bool) -> Double { Double(v.filter(f).count) / n }
        let titles = share { !$0.title.isEmpty }
        let channels = share { !$0.channel.isEmpty }
        // os Mixes não têm visualizações nem data: num Início com muitos dava ✗ sem nada ter mudado
        let plain = v.filter { $0.playlistId == nil }
        let metas = plain.isEmpty ? 1 : Double(plain.filter { !$0.meta.isEmpty }.count) / Double(plain.count)
        let thumbs = share { $0.thumbnail != nil }
        let durations = share { ($0.badge ?? "").range(of: #"^\d{1,2}(:\d{2}){1,2}$"#, options: .regularExpression) != nil }
        let gluedMeta = v.first { HealthReport.glued($0.meta) != nil }
        var problems: [String] = []
        if titles < 0.95 { problems.append("títulos \(Int(titles * 100))%") }
        if needsChannel, channels < 0.8 { problems.append("canais \(Int(channels * 100))%") }
        if metas < 0.7 { problems.append("visualizações/data \(Int(metas * 100))%") }
        if thumbs < 0.95 { problems.append("miniaturas \(Int(thumbs * 100))%") }
        if durations < 0.4 { problems.append("durações \(Int(durations * 100))%") }
        if let g = gluedMeta { problems.append(personal ? "números colados" : "números colados: '\(g.meta)'") }
        let summary = "\(v.count) vídeos · canais \(Int(channels * 100))% · durações \(Int(durations * 100))% · com data \(Int(metas * 100))% de \(plain.count)"
        check(name, problems.isEmpty, problems.isEmpty ? summary : problems.joined(separator: ", "))
    }
}
#endif
