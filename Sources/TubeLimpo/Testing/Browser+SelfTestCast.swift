#if LUMEN_TESTS
import MediaPlayer
import AppKit
import SwiftUI
import WebKit

/// Cenários de teste — Ver na TV: AirPlay, YouTube na TV (descoberta, painel, TVs guardadas).
extension Browser {
    func castTestSteps(_ i: Int, _ env: [String: String]) {
        if env["TL_TEST_CAST"] == "1", [4, 8, 12].contains(i) {
            print("CAST i=\(i) airplay disponível=\(player.airplayAvailable) na TV=\(player.airplayActive)"); fflush(stdout)
        }
        if env["TL_TEST_CASTUI"] == "1" {
            // painel e capa "na TV" só no ecrã: não se liga a nenhuma TV
            if i == 4 {
                Task { @MainActor in
                    let bad = await LoungeAPI.pair(code: "000000000000")
                    let tok = await LoungeAPI.loungeToken(screenId: "naoexiste123")
                    print("CASTUI código falso → \(bad == nil ? "recusado (bem)" : "aceite?!") · token falso → \(tok == nil ? "nenhum (bem)" : "?!")"); fflush(stdout)
                }
                controlsPing += 1; testScrubHover = 0.3; showCastPanel = true
            }
            if i == 7, let w = NSApp.windows.first(where: { String(describing: type(of: $0)).contains("Popover") && $0.isVisible }),
               let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: env["TL_TEST_CAST_SHOT"] ?? "/tmp/cast.png"))
                print("CASTUI painel \(Int(v.bounds.width))x\(Int(v.bounds.height)) alvos=\(tv.targets.count) a procurar=\(tv.scanning)"); fflush(stdout)
            }
            if i == 8 { showCastPanel = false; testScrubHover = nil; castingTo = CastScreen(name: "TV da sala", screenId: "teste", appURL: nil) }
        }
        if env["TL_TEST_CASTSIM"] == "1", TestMode.value("LOUNGE") != nil { castSimSteps(i) }
        if env["TL_TEST_COMANDOS"] == "1", TestMode.value("LOUNGE") != nil, i == 2 { remoteCommandsTest() }
        if env["TL_TEST_TVWATCH"] == "1", TestMode.value("LOUNGE") != nil, i == 2 { tvWatchTest() }
        if let mode = env["TL_TEST_COMANDO"], TestMode.value("LOUNGE") != nil { remoteSteps(i, mode) }
        if env["TL_TEST_GCAST"] == "1", i == 1 {
            // Google Cast: só ouve a rede; de aparelhos verdadeiros mostra só quantos são
            Task { @MainActor in
                let l = await GoogleCast.scan(seconds: 3)
                print("GCAST \(l.count) com ecrã · simulado: \(l.first { $0.castService == "lumen-teste" }.map(\.name) ?? "não apareceu") · coluna: \(l.contains { $0.castService == "lumen-coluna" } ? "apareceu?!" : "de fora (bem)")"); fflush(stdout)
            }
        }
        if env["TL_TEST_DIAL"] == "1", i == 2 {
            // só procura e lê o estado (não abre nada na TV, não se liga a ela)
            Task { @MainActor in
                let t = Date()
                let found = await DIALDiscovery.scan()
                print("DIAL erro=\(DIALDiscovery.lastError)")
                for l in await DIALDiscovery.debugDescribeAll() { print("DIAL> \(l)") }
                let all = await Task.detached { DIALDiscovery.debugSearchAll() }.value
                print("DIAL procura geral: \(all.count) respostas")
                for r in Set(all) { print("DIAL   \(r.prefix(200))") }
                print("DIAL \(found.count) aparelho(s) em \(Int(Date().timeIntervalSince(t) * 1000)) ms: " +
                      found.map { "\($0.name) [youtube=\($0.appURL != nil) screenId=\($0.screenId != nil)]" }.joined(separator: " | "))
                for s in found { if let id = s.screenId {
                    let tok = await LoungeAPI.loungeToken(screenId: id)
                    print("DIAL token para \(s.name): \(tok != nil)")
                } }
                fflush(stdout)
            }
        }
        if env["TL_TEST_SAVEDTV"] == "1", i == 2 {
            // TVs guardadas: o YouTube ainda dá acesso sem código? (não se liga à TV)
            Task { @MainActor in
                for s in self.savedTVs {
                    let tok = await s.screenId.asyncMap { await LoungeAPI.loungeToken(screenId: $0) } ?? nil
                    let on = await tok.asyncMap { await LoungeAPI.isOnline(token: $0) } ?? nil
                    print("SAVEDTV acesso sem código \(tok != nil ? "ok" : "FALHOU") · ligada: \(on.map(String.init) ?? "não se sabe")")
                }
                if self.savedTVs.isEmpty { print("SAVEDTV nenhuma") }
                fflush(stdout)
            }
        }
    }

    /// Patrocínios, temporizador, capítulos e teclas multimédia com a TV simulada a tocar uma lista de dois vídeos
    private func tvWatchTest() {
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func say(_ ok: Bool, _ s: String) { print("TVWATCH \(ok ? "✓" : "✗") \(s) · \(tv.state.status) \(tv.video?.id ?? "-") t=\(Int(castTime))"); fflush(stdout) }
        Task { @MainActor in
            castTo(CastScreen(name: "TV da sala", screenId: "sim", appURL: nil), remoteOnly: true); await wait(5)
            let first = tv.video?.id
            say(tv.segmentsFor == first && !tv.segments.isEmpty, "partes pedidas ao SponsorBlock: \(tv.segments.count)")
            tv.segments = [.init(id: "teste", category: .sponsor, start: 30, end: 40)]
            castSeek(to: 28); await wait(4); say(castTime >= 40 && castTime < 46, "patrocínio saltado")
            castSeek(to: 32); await wait(2); say(castTime < 38, "voltar atrás: não salta outra vez")
            tv.segments = [.init(id: "intro", category: .intro, start: 33, end: 50)]
            await wait(2); say(castTime < 42, "categoria desligada: não salta")
            await loadTVTracks(); say(true, "capítulos: \(tv.tracks?.chapters.count ?? -1)")
            setSleepTimer(minutes: nil); await wait(0.7); say(tv.activity?.timer == true && tv.sleepLabel != nil, "temporizador: o Mac não adormece")
            castSeek(to: 55); await wait(7); say(tv.state.paused && tv.video?.id == first && !sleepAtEndOfVideo, "fim do vídeo: parou sem passar ao seguinte da lista")
            await wait(0.7); say(tv.activity?.timer == false, "temporizador desligado: já pode adormecer")
            castSeek(to: 5); tvMediaKey(.toggle); await wait(2); say(!tv.state.paused, "tecla ⏯: reproduzir")
            sleepTimerEnd = Date().addingTimeInterval(1); await wait(3); say(tv.state.paused, "à hora marcada: pausa")
            tvMediaKey(.pause); await wait(1); say(tv.state.paused, "pausa em pausa: nada")
            tvMediaKey(.play); await wait(2); say(!tv.state.paused, "tecla de reproduzir")
            if TestMode.flag("MEDIAKEYS") {
                let c = MPNowPlayingInfoCenter.default()
                say(c.playbackState == .playing && c.nowPlayingInfo?[MPMediaItemPropertyTitle] != nil, "anunciado ao macOS")
            }
            tvMediaKey(.next); await wait(3); say(tv.video?.id != first, "tecla ⏭")
            leaveTV(); await wait(1); say(tv.watchTask == nil && tv.activity == nil && MPNowPlayingInfoCenter.default().nowPlayingInfo == nil, "ao largar a TV fica tudo limpo")
            print("TVWATCH fim"); fflush(stdout)
        }
    }

    /// Ligar a um vídeo que já está na TV, sem nada aberto no Mac, e carregar em tudo (botões e teclas).
    /// Precisa de fake-tv.py a tocar, com /tv?cmd=quiet e late.
    private func remoteCommandsTest() {
        func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func say(_ ok: Bool, _ s: String) {
            print("COMANDOS \(ok ? "✓" : "✗") \(s) · \(tv.state.status) \(tv.video?.id ?? "-") t=\(Int(castTime)) vol=\(tv.state.volume ?? -1)"); fflush(stdout)
        }
        func key(_ code: UInt16, _ c: String, shift: Bool = false) {
            guard let w = webView.window, let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [], timestamp: 0,
                windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code) else { return }
            NSApp.sendEvent(e)
        }
        Task { @MainActor in
            castTo(CastScreen(name: "TV da sala", screenId: "sim", appURL: nil), remoteOnly: true)
            await wait(4)
            let first = tv.video?.id
            say(first != nil, "a TV não disse o que tocava: perguntou-se")
            key(49, " "); await wait(0.3); say(tv.state.paused, "espaço: pausa")
            await wait(2.5); say(tv.state.paused, "continua em pausa, apesar do aviso atrasado")
            key(40, "k"); await wait(2.5); say(!tv.state.paused, "K: reproduzir")
            castSeek(to: 20); await wait(1); key(37, "l"); await wait(1); say(castTime >= 30 && castTime < 36, "L: avança 10 s")
            key(38, "j"); await wait(1); say(castTime >= 20 && castTime < 28, "J: recua 10 s")
            let vol = tv.state.volume; key(46, "m"); await wait(0.5); say(tv.state.volume == 0, "M: sem som")
            key(46, "m"); await wait(0.5); say(tv.state.volume == vol, "M: volta o som")
            key(45, "N", shift: true); await wait(6); let second = tv.video?.id
            say(second != nil && second != first, "⇧N sem lista na TV: um relacionado")
            castSeek(to: 0); await wait(0.5); key(35, "P", shift: true); await wait(2); say(tv.video?.id == first, "⇧P: volta ao anterior")
            castSeek(to: 30); await wait(1); castPrevious(); await wait(1); say(tv.video?.id == first && castTime < 4, "Anterior depois dos 5 s: recomeça")
            // com a página aberta no Mac e o leitor do Mac noutro tempo
            showCastVideo(); await wait(4); player.time = 90; playNext(); await wait(4); let third = tv.video?.id
            say(third != first, "página aberta, Seguinte"); player.time = 90; castSeek(to: 0); await wait(0.5)
            castPrevious(); await wait(3); say(tv.video?.id == first, "página aberta, Anterior (leitor do Mac aos 90 s)")
            await loadTVTracks(); let t = tv.tracks
            say(t?.captions.isEmpty == false, "legendas do vídeo: \(t?.captions.count ?? 0) · áudio: \(t?.audio.count ?? 0)")
            if let c = t?.captions.first {
                castCaption(c); await wait(1); say(tv.state.caption?.code == c.code, "legendas ligadas (\(c.code))")
                key(8, "c"); await wait(1); say(tv.state.caption == nil, "C: desligadas")
            }
            castRate(1.5); await wait(1); let t0 = castTime; await wait(2); say(tv.state.rate == 1.5 && castTime - t0 > 2.5, "velocidade 1,5×")
            stepRate(-1); await wait(1); say(tv.state.rate == 1.25, "<: 1,25×"); castRate(1)
            castAudio("en.3"); for k in [TVKey.up, .right, .ok, .back] { castKey(k) }; await wait(2)
            if let u = URL(string: LoungeAPI.base.replacingOccurrences(of: "/api/lounge", with: "/tv?cmd=state")), let (d, _) = try? await URLSession.shared.data(from: u) {
                let log = String(data: d, encoding: .utf8) ?? ""
                say(["dpadCommand:UP", "dpadCommand:RIGHT", "dpadCommand:ENTER", "dpadCommand:BACK", "setAudioTrack:en.3"].allSatisfy(log.contains), "setas e áudio chegaram à TV")
            }
            leaveTV(); await wait(1); print("COMANDOS fim ligado=\(castingTo != nil)"); fflush(stdout)
        }
    }

    /// Botão da TV sem vídeo aberto (fake-tv.py já a tocar uma lista). Não procura na rede: só se vê a TV simulada.
    private func remoteSteps(_ i: Int, _ mode: String) {
        func say(_ s: String) {
            print("COMANDO \(i) \(s): \(tv.state.status) vídeo=\(tv.video?.id ?? "-") título=\(tv.video?.title.isEmpty == false) t=\(Int(castTime)) vol=\(tv.state.volume ?? -1) seguinte=\(castHasNext) mac=\(lightVideo?.id ?? "-") painel=\(showTVRemote) ligado=\(castingTo != nil)")
            fflush(stdout)
        }
        switch i {
        case 2:
            tv.targets = [CastScreen(name: "TV da sala", screenId: "sim", appURL: nil)]; tv.online["sim"] = true
            tv.lastScan = Date(); showTVRemote = true
        case 5 where mode == "setas": tv.pad = true; castRate(1.5)
        case 4 where mode != "lista": castTo(tv.targets[0], remoteOnly: lightVideo == nil)
        case 7 where mode != "lista": say("ligado")
        case 6 where mode != "1", 9 where mode != "1":
            say("aspeto")
            if let v = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("Popover") })?.contentView,
               let shot = TestMode.value("CAST_SHOT"), let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)   // desenhado para imagem: não precisa da janela à frente
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: shot))
            }
            print("COMANDO fim\(i)"); fflush(stdout)
        case 8 where mode == "mede":
            // quantas vezes o Browser avisa as vistas (e o processador gasto) a arrastar o volume da TV
            showTVRemote = false
            Task { @MainActor in
                let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "medir")
                defer { ProcessInfo.processInfo.endActivity(awake) }
                try? await Task.sleep(for: .seconds(1))
                func cpu() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
                var n = 0, k = 0
                let c = objectWillChange.sink { n += 1 }
                let c0 = cpu(), t0 = Date()
                while Date().timeIntervalSince(t0) < 5 { castSetVolume(20 + k % 60); k += 1; try? await Task.sleep(for: .milliseconds(25)) }
                c.cancel()
                print("COMANDO mede passos=\(k) avisos=\(n) cpu=\(Int((cpu() - c0) * 1000)) ms em \(Int(Date().timeIntervalSince(t0) * 1000)) ms"); fflush(stdout)
            }
        case 8 where mode == "1": castNext()
        case 8: showTVRemote = true   // fecha-se ao perder o foco, como qualquer painel
        case 10 where mode == "1": say("seguinte"); castTogglePlay()
        case 11 where mode == "1": say("pausa"); castTogglePlay(); castSeek(to: 2); castSetVolume(25)
        case 12 where mode == "1": castSeek(to: 0); castPrevious()
        case 14 where mode == "1": say("anterior"); leaveTV()
        case 15 where mode == "1": say("desligado")
        default: break
        }
    }

    /// Com a TV simulada (Tests/fake-tv.py): tudo o que se faz a ver na TV, dos dois lados. Só vídeos públicos.
    private func castSimSteps(_ i: Int) {
        func video(_ id: String, _ t: String) -> Video { Video(id: id, playlistId: nil, title: t, channel: "", meta: "", badge: "1:00", thumbnail: nil, avatar: nil, progress: nil) }
        func remote(_ q: String) {
            guard LoungeAPI.base.contains("127.0.0.1"), let u = URL(string: LoungeAPI.base.replacingOccurrences(of: "/api/lounge", with: "/tv?cmd=") + q) else { return }
            Task {
                guard let (d, _) = try? await URLSession.shared.data(from: u) else { return }
                if q == "state" { print("CASTSIM   TV: \(String(data: d, encoding: .utf8) ?? "")"); fflush(stdout) }
            }
        }
        func say(_ s: String) {
            print("CASTSIM \(i) \(s): \(tv.state.status) vídeo=\(tv.video?.id ?? "-") t=\(Int(castTime))/\(Int(tv.state.duration)) vol=\(tv.state.volume ?? -1) saltar=\(tv.state.canSkipAd) mac=\(lightVideo?.id ?? "-") fila=\(userQueue.count) ligado=\(castingTo != nil)")
        }
        switch i {
        case 3: castTo(TestMode.flag("GCAST") ? CastScreen(name: "Android de teste", screenId: nil, appURL: nil, castService: "lumen-teste")
                       : CastScreen(name: "TV da sala", screenId: TestMode.value("CASTSCREEN") ?? "sim", appURL: nil), video: video("kJQP7kiw5Fk", "Despacito"))
        case 5: say("a tocar, no Início"); remote("pause")
        case 6: say("pausa no comando da TV"); remote("play")
        case 7: say("play no comando"); addToQueue(video("dQw4w9WgXcQ", "Never Gonna Give You Up")); castSeek(to: 57)
        case 9: say("acabou → a fila"); remote("expire")
        case 10: castTogglePlay()
        case 11: say("sessão expirou, pausa do Mac"); castTogglePlay(); remote("video&id=9bZkp7q19f0")
        case 13: say("outro vídeo escolhido na TV (título: \(tv.video?.title.isEmpty == false))"); castSetVolume(10); castSetVolume(25); castSetVolume(30)
        case 14: say("volume 30"); remote("ad")
        case 15: say("anúncio"); castSkipAd()
        case 16: say("anúncio saltado"); showCastVideo()
        case 18: say("página do vídeo aberta sem recomeçar"); open(video("kJQP7kiw5Fk", "Despacito"))
        case 20: say("outro vídeo aberto no Mac → TV"); seek(by: 10)
        case 21: say("avançar 10"); for _ in 0..<5 { castSeek(by: -5) }; castTogglePlay(); castTogglePlay()
        case 22: say("5 recuos e pausa/play seguidos"); showHome()
        case 23: say("de volta ao Início (mini=\(miniPlayer))"); remote("state"); remote("close")
        case 25: say("YouTube fechado na TV")
        default: break
        }
        fflush(stdout)
    }
}
#endif
