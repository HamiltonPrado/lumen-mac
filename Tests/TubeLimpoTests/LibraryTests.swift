import Foundation
import Testing
@testable import TubeLimpo

@Suite("Playlists e Histórico")
struct ListTests {
    private func obj(_ s: String) throws -> Any { try JSONSerialization.jsonObject(with: Data(s.utf8)) }

    @Test("Página seguinte: a da lista, nunca a das recomendações")
    func continuation() throws {
        let more = #"{"continuationItemViewModel":{"continuationCommand":{"token":"LISTA"}}}"#
        let other = #"{"continuationItemViewModel":{"continuationCommand":{"token":"OUTRA"}}}"#
        #expect(HomeFeed.playlistContinuation(in: try obj(#"{"c":[{"itemSectionRenderer":{"contents":[{"lockupViewModel":{}},\#(more)]}},\#(other)]}"#)) == "LISTA")
        // última página: só sobra a das recomendações
        #expect(HomeFeed.playlistContinuation(in: try obj(#"{"c":[{"itemSectionRenderer":{"contents":[{"lockupViewModel":{}}]}},\#(other)]}"#)) == nil)
        let old = #"{"contents":[{"playlistVideoRenderer":{}},{"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"ANTIGA"}}}}]}"#
        #expect(HomeFeed.playlistContinuation(in: try obj(old)) == "ANTIGA")
    }

    @Test("Cabeçalho da playlist nos dois formatos")
    func header() throws {
        let new = try #require(HomeFeed.playlistInfo(in: try obj(#"""
        {"header":{"pageHeaderRenderer":{"content":{"pageHeaderViewModel":{"title":{"dynamicTextViewModel":{"text":{"content":"Curso"}}},
        "metadata":{"contentMetadataViewModel":{"metadataRows":[{"metadataParts":[{"avatarStack":{"avatarStackViewModel":{"text":{"content":"de Ana","commandRuns":[{"onTap":{"browseEndpoint":{"browseId":"UC1","canonicalBaseUrl":"/@ana"}}}]}}}}]},
        {"metadataParts":[{"text":{"content":"Playlist"}},{"text":{"content":"15 vídeos"}}]}]}},
        "heroImage":{"contentPreviewImageViewModel":{"image":{"sources":[{"url":"https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg","width":336}]},"overlays":[{"icon":{"sources":[{"clientResource":{"imageName":"PLAY"}}]}}]}}}}}}}
        """#)))
        #expect(new.title == "Curso" && new.owner == "de Ana" && new.ownerPath == "/@ana" && new.facts == ["15 vídeos"])
        #expect(new.covers.first?.absoluteString == "https://i.ytimg.com/vi/abcdefghijk/hq720.jpg")
        let old = try #require(HomeFeed.playlistInfo(in: try obj(#"{"header":{"playlistHeaderRenderer":{"title":{"simpleText":"Ver mais tarde"},"numVideosText":{"runs":[{"text":"606"},{"text":" vídeos"}]},"privacy":"PRIVATE"}}}"#)))
        #expect(old.title == "Ver mais tarde" && old.facts.last == "606 vídeos" && old.facts.count == 2)
    }

    @Test("Histórico por dias")
    func history() throws {
        func v(_ id: String) -> Video { Video(id: id, playlistId: nil, title: id, channel: "", meta: "", badge: nil, thumbnail: nil, avatar: nil, progress: nil) }
        func section(_ t: String, _ ids: [String]) -> String {
            let items = ids.map { #"{"lockupViewModel":{"contentId":"\#($0)","m":{"feedbackEndpoint":{"contentId":"\#($0)","feedbackToken":"T\#($0)","uiActions":{"hideEnclosingContainer":true}}}}}"# }
            return #"{"itemSectionRenderer":{"header":{"itemSectionHeaderRenderer":{"title":{"runs":[{"text":"\#(t)"}]}}},"contents":[\#(items.joined(separator: ","))]}}"#
        }
        var list = ["a", "b", "c"].map(v)
        HomeFeed.addHistoryDetails(&list, from: try obj("[" + section("Hoje", ["a", "b"]) + "," + section("quinta-feira", ["b", "c"]) + "]"))
        #expect(list.map(\.day) == ["Hoje", "Hoje", "Quinta-feira"])
        #expect(list.map(\.removeToken) == ["Ta", "Tb", "Tc"])
        list.append(v("d"))   // página seguinte, sem título: continua o mesmo dia
        #expect(VideoSection.byDay(list)?.map(\.videos.count) == [2, 2])
        #expect(VideoSection.byDay([v("x")]) == nil)
    }

    @Test("Ordenar e filtrar uma playlist")
    func filter() {
        func v(_ id: String, _ badge: String?, _ meta: String) -> Video { Video(id: id, playlistId: nil, title: id, channel: "", meta: meta, badge: badge, thumbnail: nil, avatar: nil, progress: nil) }
        let list = [v("a", "12:00", "1 M · há 2 dias"), v("b", "4:30", "há 3 anos"), v("c", "1:02:03", "há 5 h"), v("d", "EM DIRETO", ""), v("e", "10:00", "há 2 dias")]
        func ids(_ f: PlaylistFilter) -> String { f.apply(list) { $0.id == "b" }.map(\.id).joined() }
        #expect(list.map(\.seconds) == [720, 270, 3723, nil, 600])
        #expect(ids(PlaylistFilter()) == "abcde")
        #expect(ids(PlaylistFilter(order: .reversed)) == "edcba")
        #expect(ids(PlaylistFilter(order: .shortest)) == "beacd")   // sem duração: no fim, nos dois sentidos
        #expect(ids(PlaylistFilter(order: .longest)) == "caebd")
        #expect(ids(PlaylistFilter(order: .newest)) == "caebd")     // iguais: ordem da playlist
        #expect(ids(PlaylistFilter(order: .oldest)) == "baecd")
        #expect(ids(PlaylistFilter(length: .short)) == "be")
        #expect(ids(PlaylistFilter(length: .short, unwatched: true)) == "e")
        #expect(ids(PlaylistFilter(length: .long)) == "c")
    }

    @Test("Links de playlists abrem na app; os Mixes não")
    func links() {
        #expect(NativePage.forPath("/playlist?list=PLabc")?.playlistId == "PLabc")
        #expect(NativePage.forPath("/playlist?si=1&list=WL")?.title == L("Ver mais tarde"))
        #expect(NativePage.forPath("/playlist?list=RDabc") == nil)
        #expect(NativePage.forPath("/playlist?list=PL%2F..%2Fx") == nil)
    }
}

@Suite("Escolher vários vídeos e verificação do YouTube")
struct SelectionTests {
    private func video(_ n: Int, playlist: String? = nil, badge: String? = "1:00") -> Video {
        Video(id: "video-0000\(n)", playlistId: playlist, title: "V\(n)", channel: "", meta: "", badge: badge, thumbnail: nil, avatar: nil, progress: nil)
    }

    @Test("Marca pela ordem dos cliques e desmarca")
    func toggle() {
        var s = VideoSelection()
        s.toggle(video(3)); s.toggle(video(1)); s.toggle(video(2)); s.toggle(video(1))
        #expect(s.videos.map(\.title) == ["V3", "V2"])
        s.toggle(video(5, playlist: "PL1")); s.toggle(video(6, badge: "Short"))
        #expect(s.videos.count == 2)
    }

    @Test("⇧-clique marca até ali, nos dois sentidos, sem repetir nem apanhar playlists")
    func range() {
        let list = [video(0), video(1), video(2, playlist: "PL1"), video(3), video(4)]
        var s = VideoSelection()
        s.toggle(list[3]); s.extend(to: list[0], in: list)
        #expect(s.videos.map(\.title) == ["V3", "V0", "V1"])
        s.extend(to: list[4], in: list)
        #expect(s.videos.map(\.title) == ["V3", "V0", "V1", "V4"])
        var alone = VideoSelection()
        alone.extend(to: list[1], in: list)   // sem um primeiro clique marca só esse
        #expect(alone.videos.map(\.title) == ["V1"])
    }

    @Test("Modo sofá: as setas não saem das filas e cada fila lembra-se da coluna")
    func couchFocus() {
        let rows = [CouchRow(id: "a", title: "A", videos: [video(1), video(2), video(3)]), CouchRow(id: "b", title: "B", videos: [video(4)])]
        var f = CouchFocus()
        #expect(f.video(in: []) == nil)
        f.move(dx: -1, dy: -1, in: rows)
        #expect(f.video(in: rows)?.title == "V1")
        for _ in 0..<5 { f.move(dx: 1, dy: 0, in: rows) }
        #expect(f.video(in: rows)?.title == "V3")
        f.move(dx: 0, dy: 3, in: rows); f.move(dx: 1, dy: 0, in: rows)
        #expect(f.video(in: rows)?.title == "V4")
        f.move(dx: 0, dy: -1, in: rows)
        #expect(f.video(in: rows)?.title == "V3")
        // as filas encolheram entretanto (canal bloqueado)
        #expect(f.video(in: [CouchRow(id: "a", title: "A", videos: [video(1)])])?.title == "V1")
    }

    @Test("Modo sofá: a grelha mistura as listas, não repete e mantém a coluna")
    func couchGrid() {
        let all = CouchGrid.mix([video(1), video(2), video(3)], with: [[video(4), video(1)], [video(5)]], then: [video(6), video(2)], without: ["video-00003"])
        #expect(all.map(\.title) == ["V1", "V2", "V4", "V5", "V6"])
        let rows = CouchGrid.rows(all, columns: 2, title: "T")
        #expect(rows.map { $0.videos.map(\.title) } == [["V1", "V2"], ["V4", "V5"], ["V6"]])
        #expect(rows.map(\.title) == ["T", "", ""])
        var f = CouchFocus()
        f.move(dx: 1, dy: 0, in: rows); f.move(dx: 0, dy: 1, in: rows)
        #expect(f.video(in: rows)?.title == "V5")
        f.move(dx: 0, dy: 1, in: rows)
        #expect(f.video(in: rows)?.title == "V6")   // a última fila é mais curta
        f.move(dx: 0, dy: -1, in: rows)
        #expect(f.video(in: rows)?.title == "V5")
    }

    @Test("Modo sofá: as páginas seguintes juntam-se no fim; sem rede tenta-se mais tarde")
    @MainActor func couchPages() async throws {
        let home = HomeModel()
        var asked: [String] = []
        home.nextPage = { t, _ in
            asked.append(t)
            return t == "a" ? ([self.video(1), self.video(2)], "b") : t == "b" ? ([self.video(2), self.video(3)], "c") : ([], nil)
        }
        home.startMore([video(1), video(9)], token: "a", watched: ["video-00003"])
        home.loadMore(store: .nonPersistent())
        home.loadMore(store: .nonPersistent())   // já está a carregar: não pede outra vez
        for _ in 0..<100 where home.moreLoading { try await Task.sleep(for: .milliseconds(10)) }
        #expect(asked == ["a", "b", "c"])
        #expect(home.more.map(\.title) == ["V1", "V9", "V2"])
        home.loadMore(store: .nonPersistent())   // falhou agora mesmo: espera
        #expect(!home.moreLoading)
    }

    @Test("Modo sofá: se a lista mudar, o escolhido é o mesmo vídeo e não a mesma posição")
    func couchFollows() {
        let v = (1...6).map { video($0) }
        let three = CouchGrid.rows(v, columns: 3, title: "")
        var f = CouchFocus()
        f.move(dx: 1, dy: 1, in: three)
        #expect(f.video(in: three)?.title == "V5")
        let two = CouchGrid.rows(v, columns: 2, title: "")   // janela mais estreita
        f.follow(two)
        #expect(f.video(in: two)?.title == "V5")
        let other = CouchGrid.rows([video(7), video(8), video(5)], columns: 2, title: "")   // o Início recarregou
        f.follow(other)
        #expect(f.video(in: other)?.title == "V5")
        let gone = CouchGrid.rows([video(7), video(8), video(9)], columns: 2, title: "")
        f.follow(gone)
        #expect(f.video(in: gone)?.title == "V7")
    }

    @Test("Modo sofá: uma página pedida antes de o Início recarregar não entra na lista nova")
    @MainActor func couchStalePage() async throws {
        let home = HomeModel()
        var pending: CheckedContinuation<Void, Never>?
        home.nextPage = { t, _ in
            if t == "velho" { await withCheckedContinuation { pending = $0 }; return ([self.video(1)], "velho2") }
            return ([self.video(2)], nil)
        }
        home.startMore([], token: "velho", watched: [])
        home.loadMore(store: .nonPersistent())
        for _ in 0..<100 where pending == nil { try await Task.sleep(for: .milliseconds(10)) }
        home.startMore([video(9)], token: "novo", watched: [])
        #expect(!home.moreLoading)
        pending?.resume()
        try await Task.sleep(for: .milliseconds(50))
        #expect(home.more.map(\.title) == ["V9"])
        home.loadMore(store: .nonPersistent())
        for _ in 0..<100 where home.moreLoading { try await Task.sleep(for: .milliseconds(10)) }
        #expect(home.more.map(\.title) == ["V9", "V2"])
    }

    @Test("Modo sofá: quanto falta de um vídeo deixado a meio")
    @MainActor func minutesLeft() {
        let id = "teste-sofa-falta"
        defer { ResumeStore.forget(id) }
        #expect(ResumeStore.minutesLeft(id) == nil)
        ResumeStore.save(id: id, time: 600, duration: 1500)
        #expect(ResumeStore.minutesLeft(id) == 15)
        ResumeStore.save(id: id, time: 1495, duration: 1500)   // acabou: não falta nada
        #expect(ResumeStore.minutesLeft(id) == nil)
    }

    @Test("⇧-clique: o mesmo vídeo em duas filas não arrasta as filas pelo meio")
    func rangeAcrossShelves() {
        let list = [video(1), video(2), video(3), video(4), video(1), video(5), video(6)]
        var s = VideoSelection()
        s.toggle(list[4]); s.extend(to: list[6], in: list)
        #expect(s.videos.map(\.title) == ["V1", "V5", "V6"])
        s.remove(["video-00005"])
        #expect(s.videos.map(\.title) == ["V1", "V6"])
    }

    @Test("Playlists de vários vídeos: junta as respostas de cada um")
    func merge() {
        func o(_ id: String, _ has: Set<String>) -> AccountAPI.PlaylistOption { .init(id: id, title: id, privacy: "PRIVATE", has: has) }
        let all = AccountAPI.merge(AccountAPI.merge([], [o("WL", ["a"]), o("P", [])]), [o("WL", ["b"]), o("P", ["b"])])
        #expect(all == [o("WL", ["a", "b"]), o("P", ["b"])])
    }

    @Test("Verificação: junta várias respostas curtas antes de dar erro")
    func gather() async {
        struct Down: Error {}
        var calls = 0
        let ok = await HealthReport.gather(atLeast: 5, pause: .zero) { (_: String) async throws -> [Video] in
            calls += 1
            if calls == 1 { throw Down() }
            return [self.video(0), self.video(calls), self.video(calls + 4)]
        }
        #expect(calls == 3 && ok?.count == 5)
        calls = 0
        let few = await HealthReport.gather(atLeast: 5, words: ["a", "b", "c", "d"], pause: .zero) { (_: String) async throws -> [Video] in calls += 1; return [self.video(1)] }
        #expect(calls == 4 && few?.count == 1)   // sempre os mesmos: continua a dar erro
        #expect(await HealthReport.gather(atLeast: 1, words: ["a", "b"], pause: .zero) { (_: String) async throws -> [Video] in throw Down() } == nil)
    }
}

@Suite("Tempo visto e fila guardada")
struct StatsTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Lisbon")!; return c }
    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }

    @Test("Soma por dia, hora e canal")
    func add() {
        var l = WatchLog()
        l.add(60, channel: "A", path: "/@a", at: at(2026, 3, 10, 9), calendar: cal)
        l.add(30, channel: "B", path: nil, at: at(2026, 3, 10, 21), calendar: cal)
        l.add(45, channel: nil, path: nil, at: at(2026, 3, 9, 21), calendar: cal)
        l.add(-5, channel: "A", path: nil, at: at(2026, 3, 10, 9), calendar: cal)
        let s = l.summary(days: 7, now: at(2026, 3, 10, 23), calendar: cal)
        #expect(s.total == 135 && s.bars.count == 7 && s.bars.last?.seconds == 90 && s.bars[5].seconds == 45)
        #expect(s.channels.map(\.name) == ["A", "B"] && s.channels[0].path == "/@a")
        #expect(s.hours[9] == 60 && s.hours[21] == 75)
        #expect(s.average == 67.5 && s.previous == nil)   // só dois dias contados
    }

    @Test("A mudança da hora não salta nem repete dias")
    func dst() {
        for now in [at(2026, 3, 31, 0), at(2026, 10, 27, 23)] {
            let bars = WatchLog().summary(days: 30, now: now, calendar: cal).bars
            #expect(Set(bars.map { WatchLog.key($0.date, cal) }).count == 30)
        }
    }

    @Test("Compara com o período anterior só quando está completo")
    func previous() {
        var l = WatchLog()
        for d in 1...14 { l.add(Double(d) * 60, channel: "A", path: nil, at: at(2026, 5, d, 12), calendar: cal) }
        #expect(l.summary(days: 7, now: at(2026, 5, 14, 20), calendar: cal).previous == 1680.0)
        #expect(l.summary(days: 7, now: at(2026, 5, 13, 20), calendar: cal).previous == nil)
    }

    @Test("Limite do dia, mais tempo e o dia seguinte")
    func limit() {
        var l = WatchLog()
        let now = at(2026, 5, 1, 20), tomorrow = at(2026, 5, 2, 8)
        #expect(l.remaining(at: now, cal) == nil)
        l.limit = 60
        l.add(3700, channel: nil, path: nil, at: now, calendar: cal)
        #expect(l.remaining(at: now, cal) == -100)
        l.extend(900, at: now, cal)
        #expect(l.remaining(at: now, cal) == 900)
        #expect(l.remaining(at: tomorrow, cal) == 3600)   // o tempo a mais era só para hoje
    }

    @Test("Guarda só o último ano")
    func prune() {
        var l = WatchLog()
        for d in 0..<400 { l.add(1, channel: "c\(d)", path: "/@c\(d)", at: cal.date(byAdding: .day, value: d, to: at(2025, 1, 1, 12))!, calendar: cal) }
        #expect(l.days.count == WatchLog.keptDays && l.paths.count == WatchLog.keptDays && l.paths["c0"] == nil)
    }

    @Test("A fila volta igual, pela ordem; vazia fica vazia")
    func queue() throws {
        let q = ["jNQXAC9IVRw", "aqz-KE-bpKQ"].map {
            Video(id: $0, playlistId: nil, title: "T \($0)", channel: "C", meta: "", badge: "1:00", thumbnail: nil, avatar: nil, progress: nil, channelPath: "/@c")
        }
        let back = QueueStore.decode(try #require(QueueStore.encode(q)))
        #expect(back.map(\.id) == q.map(\.id) && back[0].title == q[0].title && back[0].channelPath == "/@c" && back[0].badge == "1:00")
        #expect(QueueStore.decode(try #require(QueueStore.encode([]))).isEmpty && QueueStore.decode(Data("x".utf8)).isEmpty)
    }
}
