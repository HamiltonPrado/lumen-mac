import Foundation
import Testing
@testable import TubeLimpo

@Suite("Ver na TV")
struct CastTests {
    @Test("Avisos da TV partidos em qualquer sítio, com parênteses e aspas nos textos")
    func stream() {
        let text = "61\n[[0,[\"c\",\"SID1\",\"\",8]],[1,[\"S\",\"g\"]]]\n99\n[[2,[\"nowPlaying\",{\"videoId\":\"abc\",\"title\":\"é ] \\\"[ {\"}]]\n]"
            + "\n12\n[[3,[\"noop\"]]]\n"
        let all = LoungeStream.parse(text.replacingOccurrences(of: "\n]\n12", with: "]\n12"))
        #expect(all.map(\.name) == ["c", "S", "nowPlaying", "noop"])
        #expect(all.map(\.id) == [0, 1, 2, 3])
        #expect(all[0].args.first as? String == "SID1")
        #expect(all[2].info["videoId"] as? String == "abc")
        #expect(LoungeStream.parse("5\n[[1,").isEmpty)
    }

    @Test("Estado da TV: tempo, pausa, fim, anúncio e volume")
    func state() {
        let t0 = Date(timeIntervalSince1970: 1000)
        func m(_ n: String, _ d: [String: Any]) -> LoungeMessage { LoungeMessage(id: 1, name: n, args: [d]) }
        var s = TVState()
        s.apply(m("nowPlaying", ["videoId": "a", "currentTime": "10.5", "duration": "100", "state": "1"]), now: t0)
        #expect(s.status == .playing && s.videoId == "a")
        #expect(s.time(at: t0 + 5) == 15.5)
        #expect(s.time(at: t0 + 500) == 100)             // nunca passa do fim
        s.apply(m("onStateChange", ["currentTime": "20", "duration": "100", "state": "2"]), now: t0)
        #expect(s.paused && s.time(at: t0 + 50) == 20)
        s.apply(m("onStateChange", ["currentTime": "30", "duration": "100", "state": "3"]), now: t0)
        #expect(s.status == .buffering)
        s.apply(m("onStateChange", ["currentTime": "30", "duration": "100", "state": "1081"]), now: t0)
        s.apply(m("adPlaying", ["isSkipEnabled": "true"]), now: t0)
        #expect(s.status == .ad && s.canSkipAd && s.time(at: t0 + 9) == 30)
        s.apply(m("onStateChange", ["currentTime": "99.5", "duration": "100", "state": "0"]), now: t0)
        #expect(s.status == .stopped && !s.canSkipAd)
        s.apply(m("onVolumeChanged", ["volume": "35", "muted": "false"])); #expect(s.volume == 35)
        s.apply(m("onHasPreviousNextChanged", ["hasPrevious": "false", "hasNext": "true"])); #expect(s.hasNext && !s.hasPrevious)
        s.apply(m("onVolumeChanged", ["volume": "35", "muted": "true"])); #expect(s.volume == 0)
        s.apply(m("nowPlaying", [:]), now: t0); #expect(s.videoId == nil && s.status == .stopped)
        s.apply(m("onStateChange", ["currentTime": "nan", "duration": "inf", "state": "1"]), now: t0)
        #expect(s.position == 0 && s.duration == 0)
        s.apply(m("loungeScreenDisconnected", [:])); #expect(s.closed)
    }

    @Test("Legendas e velocidade da TV")
    func options() {
        func m(_ n: String, _ d: [String: Any]) -> LoungeMessage { LoungeMessage(id: 1, name: n, args: [d]) }
        let t0 = Date(timeIntervalSince1970: 1000)
        var s = TVState()
        s.apply(m("nowPlaying", ["videoId": "a", "currentTime": "10", "duration": "100", "state": "1"]), now: t0)
        s.apply(m("onSubtitlesTrackChanged", ["videoId": "outro", "languageCode": "pt"])); #expect(s.caption == nil)
        s.apply(m("onSubtitlesTrackChanged", ["videoId": "a", "languageCode": "pt", "kind": "asr"]))
        #expect(s.caption?.code == "pt" && s.caption?.kind == "asr")
        s.apply(m("onSubtitlesTrackChanged", ["videoId": "a"])); #expect(s.caption == nil)
        s.apply(m("onPlaybackSpeedChanged", ["playbackSpeed": "2"])); #expect(s.rate == 2 && s.time(at: t0 + 5) == 20)
        s.apply(m("onPlaybackSpeedChanged", ["playbackSpeed": "900"])); #expect(s.rate == 2)
    }

    @Test("Legendas e áudio lidos da página do vídeo; nomes e códigos estranhos ficam de fora")
    func tracks() throws {
        let html = #"<script>var ytInitialPlayerResponse = {"x":"} \" {","captions":{"r":{"captionTracks":[{"name":{"simpleText":"Português"},"vssId":".pt","languageCode":"pt","trackName":""},{"name":{"simpleText":"Inglês"},"vssId":"a.en","languageCode":"en","kind":"asr"},{"languageCode":"x y<"}]}},"streamingData":{"adaptiveFormats":[{"audioTrack":{"id":"pt.3","displayName":"Português"}},{"audioTrack":{"id":"en.4","displayName":"Inglês original"}},{"audioTrack":{"id":"en.4"}},{"audioTrack":{"id":"&a=b"}}]}};var meta = {};</script>"#
        let t = try #require(VideoTracks.parse(html))
        #expect(t.captions.map(\.code) == ["pt", "en"] && t.captions.map(\.kind) == ["", "asr"])
        #expect(t.audio.map(\.id) == ["en.4", "pt.3"])
        #expect(VideoTracks.parse("<html></html>") == nil)
        #expect(VideoTracks.parse("ytInitialPlayerResponse = {\"a\":") == nil)
    }

    @Test("Os pedidos à TV levam o Origin (sem ele a LG responde 403)")
    func origin() throws {
        let r = DIALDiscovery.appRequest(try #require(URL(string: "http://192.0.2.1:36866/apps/YouTube")), timeout: 3)
        #expect(r.value(forHTTPHeaderField: "Origin") == "https://www.youtube.com")
    }

    @Test("Comandos seguidos: só vai o que ainda interessa")
    func replaced() {
        #expect(LoungeSession.replaced(by: "pause").contains("play"))
        #expect(LoungeSession.replaced(by: "seekTo") == ["seekTo"])
        #expect(LoungeSession.replaced(by: "setPlaylist").contains("seekTo"))
        #expect(!LoungeSession.replaced(by: "setPlaylist").contains("setVolume"))
        #expect(LoungeSession.replaced(by: "skipAd").isEmpty)
    }

    @Test("A mesma TV não aparece duas vezes")
    func merge() {
        let saved = [CastScreen(name: "Sala", screenId: "s1", appURL: "http://tv/YouTube"), CastScreen(name: "Quarto", screenId: "s2", appURL: nil)]
        // fechada (sem screenId) e por estrear
        let l = CastScreen.merge(found: [CastScreen(name: "Nova", screenId: nil, appURL: "http://nova/YouTube"),
                                         CastScreen(name: "BRAVIA 4K", screenId: nil, appURL: "http://tv/YouTube")], saved: saved)
        #expect(l.map(\.name) == ["Sala", "Quarto", "Nova"])
        #expect(l[0].screenId == "s1" && l[0].appURL != nil)
        // o screenId mudou (app reinstalada): continua a ser a mesma, com o novo
        let m = CastScreen.merge(found: [CastScreen(name: "BRAVIA", screenId: "novo", appURL: "http://tv/YouTube")], saved: saved)
        #expect(m.map(\.name) == ["Sala", "Quarto"] && m[0].screenId == "novo")
    }

    @Test("TV que mudou de porta: a mesma, com o endereço novo")
    func mergePort() {
        let saved = [CastScreen(name: "Sala", screenId: "s1", appURL: "http://10.0.0.5:1111/apps/YouTube")]
        let l = CastScreen.merge(found: [CastScreen(name: "webOS", screenId: nil, appURL: "http://10.0.0.5:2222/apps/YouTube")], saved: saved)
        #expect(l.count == 1 && l[0].name == "Sala" && l[0].screenId == "s1" && l[0].appURL?.contains(":2222/") == true)
        // outra app do YouTube aberta no mesmo endereço, com o seu próprio id: não se confunde
        #expect(CastScreen.merge(found: [CastScreen(name: "Outra", screenId: "s9", appURL: "http://10.0.0.5:2222/apps/YouTube")], saved: saved).count == 2)
    }

    @Test("Android TV: anúncio na rede, sem colunas; junta-se à mesma TV já conhecida")
    func googleCast() {
        let tv = GoogleCast.screen(service: "BRAVIA-abc", txt: ["fn": "Sala", "md": "BRAVIA 4K", "ca": "264709"])
        #expect(tv?.name == "Sala" && tv?.castService == "BRAVIA-abc")
        #expect(GoogleCast.screen(service: "x", txt: ["fn": "Coluna", "ca": "199172"]) == nil)
        #expect(GoogleCast.screen(service: "x", txt: ["fn": "", "md": "Chromecast"])?.name == "Chromecast")
        // responde às duas procuras: uma só
        let dial = CastScreen(name: "Sala", screenId: nil, appURL: "http://tv/YouTube")
        let both = CastScreen.merge(found: [dial, tv!], saved: [])
        #expect(both.count == 1 && both[0].appURL != nil && both[0].castService != nil)
        // já usada, com outro nome dado pela pessoa
        let saved = CastScreen(name: "A minha TV", screenId: "s1", appURL: nil, castService: "BRAVIA-abc")
        let l = CastScreen.merge(found: [tv!], saved: [saved])
        #expect(l.count == 1 && l[0].name == "A minha TV" && l[0].screenId == "s1")
        // as TVs guardadas por versões anteriores continuam a abrir
        let old = try? JSONDecoder().decode(CastScreen.self, from: Data(#"{"name":"Sala","screenId":"s1"}"#.utf8))
        #expect(old?.screenId == "s1" && old?.castService == nil)
    }

    @Test("Mensagens do Google Cast: ida e volta, e lixo recusado")
    func castMessages() {
        let m = CastMessage(destination: "web-1", namespace: "urn:x", payload: String(repeating: "ã", count: 300))
        let d = m.framed
        #expect(d.prefix(4).reduce(0) { $0 << 8 | Int($1) } == d.count - 4)
        #expect(CastMessage(body: d.dropFirst(4)) == m)
        for n in 0..<(d.count - 4) { _ = CastMessage(body: d.dropFirst(4).prefix(n)) }   // cortada em qualquer sítio: não rebenta
        #expect(CastMessage(body: Data([0x12, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01])) == nil)
        #expect(CastMessage(body: Data()) == nil)
    }

    @Test("Números absurdos da TV não fecham a app")
    func hugeNumbers() {
        var s = TVState()
        s.apply(LoungeMessage(id: 1, name: "onStateChange", args: [["state": "1e30", "currentTime": "1e300", "duration": "nan"]]))
        #expect(s.position < 1e9 && s.duration == 0)
    }
}
