import CoreAudio
import CoreGraphics
import Foundation
import Testing
@testable import TubeLimpo

@Suite("Novidades, links lumen:// e login")
struct FeaturesTests {
    static let notes = """
    ## Novidades · What's new

    - **Espanhol e francês** · a app passa a estar em espanhol. · **Spanish and French**: the app is now in Spanish.
    - **Correções** · o `brew` funciona. · **Fixes**: `brew` works.

    ## Instalar · Install

    - **Não é novidade** · isto não entra.
    """

    @Test("Notas da versão em português e inglês")
    func whatsNew() {
        let pt = WhatsNew.parse(Self.notes, portuguese: true)
        #expect(pt.count == 2)
        #expect(pt.first == .init(title: "Espanhol e francês", text: "A app passa a estar em espanhol."))
        let en = WhatsNew.parse(Self.notes, portuguese: false)
        #expect(en.map(\.title) == ["Spanish and French", "Fixes"])
        #expect(en.last?.text == "`brew` works.")
        #expect(WhatsNew.parse("sem secção", portuguese: true).isEmpty)
    }

    @Test("Esconder por palavras: inteiras, sem acentos nem maiúsculas")
    func hiddenWords() {
        func has(_ t: String, _ w: String) -> Bool { ChannelBlocklist.title(t, has: w) }
        #expect(has("A minha REAÇÃO ao trailer!", "reacao"))
        #expect(has("Sem spoilers: vale a pena?", "spoiler"))
        #expect(has("Último episódio (final explicado)", "final explicado"))
        #expect(has("日本語の反応動画", "反応"))
        #expect(!has("Artesanato em casa", "arte"))
        #expect(!has("Explicado o final", "final explicado"))
        #expect(!has("Qualquer título", "!!"))
    }

    @Test("Faixas de áudio: original primeiro, uma só não conta")
    @MainActor func audioTracks() {
        let p = PlayerState()
        p.applyAudio(#"{"tracks":[{"id":"pt.3","name":"Português"},{"id":"en-US.4","name":"Inglês original"},{"id":"pt.3","name":"x"},{"name":"sem id"}],"current":"pt.3"}"#)
        #expect(p.audioTracks.map(\.id) == ["en-US.4", "pt.3"])
        #expect(p.audioTracks.first?.isOriginal == true)
        #expect(p.audioTrack == "pt.3")
        p.applyAudio(#"{"tracks":[{"id":"en.4","name":"Inglês"}],"current":"en.4"}"#)
        #expect(p.audioTracks.isEmpty)
        p.applyAudio("lixo")
        #expect(p.audioTracks.isEmpty)
    }

    @Test("Auscultadores: só pára quando se desligam, não ao mudar a saída de propósito")
    @MainActor func headphones() {
        typealias D = AudioOutput.Device
        let bt = D(id: 1, transport: kAudioDeviceTransportTypeBluetooth, source: 0)
        let speakers = D(id: 2, transport: kAudioDeviceTransportTypeBuiltIn, source: 0x6973_706B)
        let jack = D(id: 3, transport: kAudioDeviceTransportTypeBuiltIn, source: D.jack)
        let monitor = D(id: 4, transport: kAudioDeviceTransportTypeHDMI, source: 0)
        #expect(AudioOutput.unplugged(from: bt, to: speakers, oldAlive: false))
        #expect(!AudioOutput.unplugged(from: bt, to: speakers, oldAlive: true))     // escolheu as colunas
        #expect(AudioOutput.unplugged(from: jack, to: speakers, oldAlive: false))
        #expect(AudioOutput.unplugged(from: jack, to: D(id: 3, transport: jack.transport, source: speakers.source), oldAlive: true))   // Intel
        #expect(!AudioOutput.unplugged(from: speakers, to: bt, oldAlive: true))     // ligou-os
        #expect(!AudioOutput.unplugged(from: monitor, to: speakers, oldAlive: false))
        #expect(AudioOutput.unplugged(from: bt, to: nil, oldAlive: false))
    }

    @Test("Links lumen://")
    func links() {
        func a(_ s: String) -> Browser.LinkAction? { Browser.linkAction(URL(string: s)!) }
        #expect(a("lumen://search?q=lofi%20girl") == .search("lofi girl"))
        #expect(a("lumen://search?q=") == nil)
        #expect(a("lumen://open/subscriptions") == .go(.subscriptions))
        #expect(a("lumen://abrir/ver-mais-tarde") == .go(.watchLater))
        #expect(a("lumen://open?to=historico") == .go(.history))
        #expect(a("lumen://open/qualquer-coisa") == nil)
        #expect(a("lumen://continue") == .resume)
        #expect(a("lumen://watch?v=dQw4w9WgXcQ") == .watch(id: "dQw4w9WgXcQ", list: nil))
        #expect(a("lumen://watch?url=https%3A%2F%2Fyoutu.be%2FdQw4w9WgXcQ") == .watch(id: "dQw4w9WgXcQ", list: nil))
        #expect(a("lumen://watch?url=https%3A%2F%2Fwww.youtube.com%2Fshorts%2FdQw4w9WgXcQ") == .watch(id: "dQw4w9WgXcQ", list: nil))
        // nada que não seja navegação, nem identificadores estranhos, nem outros sites
        #expect(a("lumen://watch?v=abc%22%3E%3Cscript%3E") == nil)
        #expect(a("lumen://watch?url=https%3A%2F%2Fevil.com%2Fwatch%3Fv%3DdQw4w9WgXcQ") == nil)
        #expect(a("lumen://subscribe?channel=x") == nil)
        #expect(a("https://lumen/search?q=x") == nil)
    }

    @Test("Links do YouTube largados ou colados")
    func droppedLinks() {
        func l(_ s: String) -> Browser.DroppedLink? { Browser.youtubeLink(in: s) }
        let id = "dQw4w9WgXcQ"
        #expect(l("https://www.youtube.com/watch?v=\(id)") == .video(id: id, list: nil, start: nil))
        #expect(l("vê isto https://youtu.be/\(id)?si=abc&t=1m30s, é bom") == .video(id: id, list: nil, start: 90))
        #expect(l("youtu.be/\(id)?t=42") == .video(id: id, list: nil, start: 42))
        #expect(l("https://www.youtube.com/shorts/\(id)") == .short(id: id))
        #expect(l("https://www.youtube.com/live/\(id)?t=5") == .video(id: id, list: nil, start: 5))
        #expect(l("https://www.youtube.com/@MKBHD/videos").map { if case .channel = $0 { true } else { false } } == true)
        #expect(l("https://www.youtube.com/playlist?list=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf") == .playlist("PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf"))
        // o primeiro link que sirva, mesmo depois de outro site
        #expect(l("https://exemplo.com https://youtu.be/\(id)") == .video(id: id, list: nil, start: nil))
        for bad in ["", "olá", id, "https://evil.com/watch?v=\(id)", "https://notyoutube.com/watch?v=\(id)", "https://youtu.be/", "https://www.youtube.com/",
                    "file:///watch?v=\(id)", "javascript:alert(1)"] { #expect(l(bad) == nil, "\(bad)") }
    }

    @Test("Deslizar nos Shorts: um gesto, um Short")
    func shortsScroll() {
        var s = ShortsScroll()
        var steps = [s.step(-5, .began, at: 1)]
        for k in 1...20 { steps.append(s.step(-20, .changed, at: 1 + Double(k) * 0.02)) }
        steps.append(s.step(0, .ended, at: 1.5))
        for k in 1...20 { steps.append(s.step(-40, .momentum, at: 1.5 + Double(k) * 0.02)) }
        #expect(steps.filter { $0 == 1 }.count == 1 && steps.reduce(0, +) == 1)
        // gesto para o outro lado, e um toque pequeno que não chega a mudar
        _ = s.step(10, .began, at: 3)
        #expect(s.step(50, .changed, at: 3.1) == -1)
        _ = s.step(0, .ended, at: 3.2); _ = s.step(-5, .began, at: 4)
        #expect(s.step(-10, .changed, at: 4.1) == 0)
        // roda do rato: várias voltas seguidas contam como uma
        var w = ShortsScroll()
        #expect((0..<5).map { w.step(-1, .wheel, at: 10 + Double($0) * 0.05) } == [1, 0, 0, 0, 0])
        #expect(w.step(1, .wheel, at: 11) == -1)
    }

    @Test("Shorts: o ecrã cabe na janela")
    func shortsLayout() {
        for (w, h) in [(760.0, 480.0), (900, 600), (1249, 870), (1470, 870), (2560, 1300)] {
            let size = CGSize(width: w, height: h), p = ShortsLayout.playerSize(in: size), panel = ShortsLayout.panelWidth(in: size)
            #expect(p.width + panel + ShortsLayout.railWidth + ShortsLayout.gap + 88 <= w, "\(w)×\(h)")
            #expect(p.height <= max(360, h - 32) + 1)
        }
    }

    @Test("Página de vídeo incompleta não é \"comentários desativados\"")
    func incompleteWatchPage() {
        let empty = CommentsAPI.parseWatchPage("<html></html>", videoId: "dQw4w9WgXcQ")
        #expect(CommentsAPI.isIncomplete(empty.panel, empty.info))
        var known = WatchInfo(); known.ownerName = "Canal"
        #expect(!CommentsAPI.isIncomplete(nil, known))   // página inteira sem painel: aí sim, desativados
        var blocked = WatchInfo(); blocked.unplayableReason = "Vídeo privado"
        #expect(!CommentsAPI.isIncomplete(nil, blocked))
    }

    @Test("Tempo num link")
    func linkSeconds() {
        #expect(Browser.seconds("90") == 90)
        #expect(Browser.seconds("90s") == 90)
        #expect(Browser.seconds("1h2m3s") == 3723)
        #expect(Browser.seconds("2m") == 120)
        for bad in ["", "abc", "-5", "nan", "inf", "1x"] { #expect(Browser.seconds(bad) == nil, "\(bad)") }
    }

    @Test("Nome do ficheiro da imagem")
    func frameName() {
        #expect(Browser.frameFileName(title: "AC/DC: ao vivo", time: 83.9) == "AC DC  ao vivo 1.23.png")
        #expect(Browser.frameFileName(title: "../..", time: 3723) == "Lumen 1.02.03.png")
        #expect(Browser.frameFileName(title: String(repeating: "a", count: 300), time: 0).count < 100)
    }

    @Test("Canais de um grupo")
    func groupMatcher() {
        let c = SubChannel(id: "UCabc", name: "Canal A", path: "/@CanalA", avatar: nil, hasNew: false)
        func v(_ ch: String, _ path: String?) -> Video {
            Video(id: "dQw4w9WgXcQ", playlistId: nil, title: "t", channel: ch, meta: "", badge: nil, thumbnail: nil, avatar: nil, progress: nil, channelPath: path)
        }
        let m = ChannelMatcher([c])
        #expect(m.matches(v("Canal A", "/@canala")))
        #expect(m.matches(v("Outro nome", "/channel/UCabc")))
        #expect(m.matches(v("Canal A", nil)))
        #expect(!m.matches(v("Canal A", "/@imitador")))   // o mesmo nome noutro endereço não é o mesmo canal
        #expect(!ChannelMatcher([]).matches(v("Canal A", "/@canala")))
    }

    @Test("Passo do login que pede chave de segurança")
    func securityKeyPage() {
        #expect(Browser.isSecurityKeyChallenge(URL(string: "https://accounts.google.com/v3/signin/challenge/sk?TL=x")))
        #expect(Browser.isSecurityKeyChallenge(URL(string: "https://accounts.google.com/signin/v2/challenge/pk")))
        #expect(!Browser.isSecurityKeyChallenge(URL(string: "https://accounts.google.com/v3/signin/challenge/pwd")))
        #expect(!Browser.isSecurityKeyChallenge(URL(string: "https://evil.com/challenge/sk")))
        #expect(!Browser.isSecurityKeyChallenge(nil))
    }
}

@Suite("Revisão do código")
struct ReviewTests {
    @Test("Avisos: esquece os vídeos mais antigos, nunca os acabados de ver")
    func notified() {
        let known = (1...600).map { "v\($0)" }
        let r = NewVideoNotifier.remember(["n1", "n2", "v600"], in: known)
        #expect(r.count == 600 && r.suffix(3) == ["v600", "n2", "n1"])
        #expect(!r.contains("v1") && !r.contains("v2") && r.contains("v3"))
        #expect(NewVideoNotifier.remember(["a", "a"], in: []) == ["a"])
    }

    /// Corre o script verdadeiro numa pasta temporária, com um "open" que só escreve o que lhe pedem
    private func swap(blocked: Bool) throws -> (version: String, opened: Bool) {
        let fm = FileManager.default, d = fm.temporaryDirectory.appendingPathComponent("lumen-troca-\(UUID().uuidString)")
        let apps = d.appendingPathComponent("apps"), old = apps.appendingPathComponent("App.app"), new = d.appendingPathComponent("novo/App.app")
        for (u, v) in [(old, "1"), (new, "2")] {
            try fm.createDirectory(at: u, withIntermediateDirectories: true)
            try v.write(to: u.appendingPathComponent("v"), atomically: true, encoding: .utf8)
        }
        if blocked { try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: apps.path) }
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: apps.path); try? fm.removeItem(at: d) }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", "open() { echo ABRIR }\n" + UpdateChecker.swapScript, "lumen-update", "999999", old.path, new.path]
        p.standardOutput = out; p.standardError = Pipe()
        try p.run(); p.waitUntilExit()
        let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (try String(contentsOf: old.appendingPathComponent("v"), encoding: .utf8), text.contains("ABRIR"))
    }

    @Test("Atualizar: troca a app; se não puder, a antiga abre-se na mesma")
    func update() throws {
        #expect(try swap(blocked: false) == ("2", true))
        #expect(try swap(blocked: true) == ("1", true))
    }

    @Test("Cookies de uma resposta")
    func cookies() throws {
        let u = try #require(URL(string: "https://www.youtube.com/x"))
        let r = HTTPURLResponse(url: u, statusCode: 200, httpVersion: nil, headerFields: ["Set-Cookie": "A=1; Domain=.youtube.com; Path=/; Secure"])
        #expect(HomeFeed.cookies(in: r).map(\.name) == ["A"])
        #expect(HomeFeed.cookies(in: nil).isEmpty)
    }

    @Test("Duração escrita no cartão")
    func badgeSeconds() {
        #expect(PlayerState.seconds(clock: "12:34") == 754)
        #expect(PlayerState.seconds(clock: "1:02:03") == 3723)
        for bad in ["EM DIRETO", "Short", "", "12", "1:2:3:4", ":30", "-1:20x"] { #expect(PlayerState.seconds(clock: bad) == nil, "\(bad)") }
    }

    @Test("A miniatura só sai quando o vídeo anda")
    @MainActor func poster() {
        let p = PlayerState()
        p.apply(["t": 0.0, "d": 600.0, "paused": true]); #expect(!p.started)
        p.apply(["t": 300.0, "paused": false, "waiting": true]); #expect(!p.started)
        p.apply(["t": 300.0, "waiting": false]); #expect(!p.started)
        p.apply(["t": 300.3]); #expect(p.started)
        // um salto para o ponto de retoma não é o vídeo a andar
        let q = PlayerState()
        q.apply(["t": 0.0, "paused": false, "waiting": false]); q.apply(["t": 300.0]); #expect(!q.started)
    }
}
