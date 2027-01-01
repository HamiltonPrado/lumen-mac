import Foundation
import Testing
@testable import TubeLimpo

@Suite("Diretos e vídeos marcados")
struct LiveAndUpcomingTests {
    @Test("Recuar num direto: a janela, o atraso e quando conta como agora")
    @MainActor func liveState() {
        let p = PlayerState()
        p.apply(["live": true, "dvr": "43186,3.2,1"])
        #expect(p.canRewindLive && p.atLive)
        p.apply(["dvr": "43186,28,0"])
        #expect(p.atLive)   // atraso normal da emissão
        p.holdLive(behind: 18)   // recuou 10 s de propósito
        #expect(!p.atLive)
        p.liveHeldUntil = .distantPast
        p.apply(["dvr": "43186,620.5,0"])
        #expect(!p.atLive && p.liveBehind == 620.5)
        p.holdLive(behind: 0)   // carregou em "Ir para o direto": o atraso antigo que ainda chega não conta
        p.apply(["dvr": "43186,620.5,0"])
        #expect(p.atLive)
        p.reset()
        #expect(!p.canRewindLive && p.liveBehind == 0)
        p.apply(["live": true, "dvr": "0,2.0,1"])   // o canal não deixa recuar
        #expect(!p.canRewindLive)
        p.apply(["dvr": "nan,1,0"]); p.apply(["dvr": ""])
        #expect(p.liveWindow == 0)
    }

    @Test("A hora de um vídeo marcado vem da página; num que já começou, não há")
    func startsAt() {
        let page = #"..."isUpcoming":true,..."liveBroadcastDetails":{"isLiveNow":false,"startTimestamp":"2027-01-07T01:00:00+00:00"}..."#
        #expect(CommentsAPI.startsAt(page) == Date(timeIntervalSince1970: 1_799_283_600))
        #expect(CommentsAPI.startsAt(page.replacingOccurrences(of: #""isUpcoming":true,"#, with: "")) == nil)
    }

    @Test("O aviso fica marcado para o instante certo, seja qual for o fuso do Mac")
    func trigger() {
        let date = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + 86_400 * 9).rounded())
        #expect(Reminders.trigger(date).nextTriggerDate() == date)
    }

    @Test("«Agendado para…» não é o nome do canal, nas quatro línguas")
    func schedule() {
        for s in ["Agendado para 06/01/27, 17:00", "Scheduled for 1/6/27, 5:00 PM", "Programado para el 6/1/27, 17:00", "Planifié pour le 06/01/2027 17:00"] {
            #expect(HomeFeed.isSchedule(s), "\(s)")
        }
        for s in ["Estreia Filmes", "Programados", "Première", "CNET", "Agendados Podcast"] { #expect(!HomeFeed.isSchedule(s), "\(s)") }
        for b in ["Brevemente", "Upcoming", "Próximamente", "À venir"] {
            #expect(Video(id: "x", playlistId: nil, title: "", channel: "", meta: "", badge: b, thumbnail: nil, avatar: nil, progress: nil).isUpcoming)
        }
    }

    @Test("Só as repetições com o chat gravado trazem o código do chat")
    func chatReplay() {
        func page(_ replay: String) -> String {
            #"<script>var ytInitialData = {"contents":{"twoColumnWatchNextResults":{"conversationBar":{"liveChatRenderer":{"continuations":[{"reloadContinuationData":{"continuation":"op2w0w"}}]"# + replay + #"}}}}};</script>"#
        }
        #expect(CommentsAPI.parseWatchPage(page(#","isReplay":true"#), videoId: "x").info.chatReplay == "op2w0w")
        #expect(CommentsAPI.parseWatchPage(page(""), videoId: "x").info.chatReplay == nil)
    }
}

@Suite("Letra das músicas")
struct LyricsTests {
    @Test("Versos com tempos: repetidos, pausas seguidas e lixo")
    func lrc() throws {
        let l = try #require(Lyrics(lrc: "[ar:X]\n[00:10.50] Um\n[00:20.00]\n[00:21]\n[01:05.123][00:30.00]Refrão\nsem tempo"))
        #expect(l.lines.map(\.text) == ["Um", "♪", "Refrão", "Refrão"])
        #expect(l.lines.map(\.time) == [10.5, 20, 30, 65.123])
        #expect(l.current(at: 5) == nil && l.current(at: 10.5) == 0 && l.current(at: 64) == 2 && l.current(at: 900) == 3)
        #expect(Lyrics(lrc: "[00:01.00]") == nil && Lyrics(lrc: "") == nil && Lyrics(plain: " \n") == nil)
        #expect(Lyrics(plain: "a\n\nb")?.synced == false)
    }

    @Test("Artista e canção a partir do título do vídeo")
    func names() {
        func n(_ t: String, _ c: String = "Canal") -> [String]? { SongName(title: t, channel: c).map { [$0.artist, $0.track] } }
        #expect(n("Rick Astley - Never Gonna Give You Up (Official Video) (4K Remaster)") == ["Rick Astley", "Never Gonna Give You Up"])
        #expect(n("Self Control", "Laura Branigan - Topic") == ["Laura Branigan", "Self Control"])
        #expect(n("Hello", "RickAstleyVEVO") == ["Rick Astley", "Hello"])
        #expect(n("A – B ft. C [Lyrics] | Letra") == ["A", "B"])
        #expect(n("X - Song (Acoustic)") == ["X", "Song (Acoustic)"])
        #expect(n("Jay-Z - Numb") == ["Jay-Z", "Numb"])
        #expect(n("(Official Video)") == nil)
    }

    @Test("Só usa tempos de uma gravação com a mesma duração, e nunca outra canção")
    func pick() {
        let song = SongName(artist: "Beyoncé", track: "Halo")
        func r(_ a: String, _ t: String, _ d: Double) -> LyricsAPI.Result { .init(trackName: t, artistName: a, duration: d, plainLyrics: "texto", syncedLyrics: "[00:01.00]verso") }
        #expect(LyricsAPI.pick([r("Beyonce", "Halo", 230), r("Beyonce", "Halo (Live)", 262)], song: song, duration: 261)?.synced == true)
        #expect(LyricsAPI.pick([r("Beyonce", "Halo", 230)], song: song, duration: 261)?.synced == false)
        #expect(LyricsAPI.pick([r("Outra", "Halo", 261), r("Beyonce", "Sorry", 261)], song: song, duration: 261) == nil)
    }
}

@Suite("Segurar para acelerar")
@MainActor
struct BoostTests {
    @Test("Vai a 2× e volta à velocidade de antes; nos diretos, em pausa ou já a 2× não faz nada")
    func boost() {
        let p = PlayerState()
        p.apply(["paused": false, "d": 100.0, "rate": 1.25])
        #expect(p.canBoost)
        p.startBoost()
        p.apply(["rate": 1.25])   // a página ainda não aplicou
        #expect(p.rate == 2 && p.boosting && !p.canBoost)
        #expect(p.stopBoost() == 1.25 && p.rate == 1.25 && p.stopBoost() == nil)
        p.apply(["paused": true]); #expect(!p.canBoost)
        p.apply(["paused": false, "rate": 2.0]); #expect(!p.canBoost)
        p.apply(["rate": 1.0, "live": true]); #expect(!p.canBoost)
    }
}

@Suite("Descrição numa linha")
struct DescriptionStartTests {
    @Test("Mostra a primeira linha com texto")
    func start() {
        var w = WatchInfo()
        #expect(w.descriptionStart == "")
        w.description = " \n\n  Olá a todos \nsegunda"
        #expect(w.descriptionStart == "Olá a todos")
    }
}

@Test("Tamanho das letras do chat: um valor desconhecido conta como normal")
func chatTextSize() {
    #expect(ChatTextSize.allCases.map(\.zoom) == ChatTextSize.allCases.map(\.zoom).sorted())
    #expect(ChatTextSize(rawValue: "enorme") == nil && ChatTextSize.normal.zoom == 1)
}

@Suite("Lista dos Shorts")
struct ShortsListTests {
    @Test("Uma lista nova invalida os pedidos da anterior")
    @MainActor func newListDropsOldRequests() {
        let m = ShortsModel()
        m.prepare()
        #expect(m.loading)
        let old = m.listRun
        let v = Video(id: "aaaaaaaaaaa", playlistId: nil, title: "a", channel: "", meta: "", badge: nil, thumbnail: nil, avatar: nil, progress: nil)
        m.start(with: [v], at: 5)
        #expect(m.listRun != old)
        #expect(!m.loading)          // senão ficava o ecrã de carregamento por cima do Short
        #expect(m.current?.id == v.id)
    }
}
