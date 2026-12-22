#if LUMEN_TESTS
import AppKit
import SwiftUI
import WebKit

/// Cenários de teste — Leitor: fila, SponsorBlock, só áudio, barra de tempo, retomar, PiP e teclado.
extension Browser {
    func playbackTestSteps(_ i: Int, _ env: [String: String]) {
        if env["TL_TEST_SHORTS"] == "1" {
            // ecrã dos Shorts: abre, passa ao seguinte (↓), outra vez, e volta (↑)
            if i == 1 { openShorts() }
            if TestMode.flag("SHORTREPLIES"), i == 4, let r = comments.comments.first(where: { $0.replyCount > 0 }) { comments.toggleReplies(r) }
            if TestMode.flag("SHORTLOOP") {   // no fim: repete ou passa ao seguinte, conforme a escolha
                if i == 4 { if player.paused { togglePlay() } }
                if i == 4, let f = playerFrame {
                    webView.evaluateJavaScript("(() => { const v = document.querySelector('video'), p = document.getElementById('movie_player'); return JSON.stringify({loop: v && v.loop, getLoop: p && p.getLoopVideo ? p.getLoopVideo() : null, metodos: Object.keys(p || {}).filter(k => /loop/i.test(k)), src: location.search}) })()", in: f, in: .page) { r in
                        print("SHORTLOOP leitor: \(r)"); fflush(stdout)
                    }
                }
                if i == 5 { TestMode.defaults.set(true, forKey: Pref.shortsLoop); seek(to: player.duration - 2) }
                if i == 8 { TestMode.defaults.set(false, forKey: Pref.shortsLoop); seek(to: player.duration - 2) }
                if i >= 4 { print("SHORTLOOP \(i): repete=\(TestMode.defaults.bool(forKey: Pref.shortsLoop)) loop=\(player.loop) fim=\(player.ended) tratado=\(endedHandled) pos=\(shorts.index) t=\(Int(player.time))/\(Int(player.duration)) a tocar=\(!player.paused)"); fflush(stdout) }
                return
            }
            if env["TL_TEST_SHORTSEQ"] == "1", i == 5 {
                // salta para perto do fim da lista: tem de ir buscar mais à sequência do YouTube
                let store = webView.configuration.websiteDataStore
                Task {
                    let before = shorts.items.count
                    for _ in 0..<before { _ = await shorts.move(by: 1, store: store) }
                    try? await Task.sleep(for: .seconds(3))
                    print("SHORTSEQ antes=\(before) depois=\(shorts.items.count) pos=\(shorts.index) seguinte=\(shorts.hasNext)"); fflush(stdout)
                }
            }
            if i == 7 || i == 10 { nextShort() }
            if i == 12 { previousShort() }
            if i == 14 {   // um gesto do trackpad com inércia: só pode mudar um
                let t = ProcessInfo.processInfo.systemUptime, before = shorts.index
                scrollShorts(-5, .began, at: t)
                for k in 1...10 { scrollShorts(-20, .changed, at: t + Double(k) * 0.02) }
                scrollShorts(0, .ended, at: t + 0.3)
                for k in 1...10 { scrollShorts(-30, .momentum, at: t + 0.3 + Double(k) * 0.02) }
                Task { try? await Task.sleep(for: .seconds(1)); print("SHORTS gesto: \(before) → \(shorts.index)"); fflush(stdout) }
            }
            if [4, 6, 9, 11, 13].contains(i) {
                print("SHORTS i=\(i) modo=\(shortsMode) lista=\(shorts.items.count) pos=\(shorts.index) '\(lightVideo?.title.prefix(30) ?? "-")' canal='\(lightVideo?.channel ?? "-")' t=\(Int(player.time))/\(Int(player.duration)) a tocar=\(!player.paused)")
            }
            fflush(stdout)
        }
        if env["TL_TEST_QUEUE"] == "1" {
            // fila: abre um vídeo, junta dois (um "a seguir", outro no fim) e avança
            let pool = home.hero + home.shelves.flatMap(\.videos).filter { $0.playlistId == nil }
            let cur = { "'\(self.lightVideo?.title.prefix(24) ?? "-")' fila=\(self.userQueue.map { String($0.title.prefix(14)) }) seguinte='\(self.nextVideo?.title.prefix(20) ?? "-")'" }
            if i == 2, pool.count > 3 { open(pool[0]); print("QUEUE a abrir \(pool[0].title.prefix(24))") }
            if i == 4, pool.count > 3 {
                addToQueue(pool[1]); playNextInQueue(pool[2]); addToQueue(pool[1])
                print("QUEUE juntei [\(pool[2].title.prefix(14))] a seguir e [\(pool[1].title.prefix(14))] no fim → \(cur()) aviso=\(toast ?? "-")")
            }
            if i == 4, pool.count > 4 {
                // arrastar na lista: o primeiro da fila passa para o fim
                addToQueue(pool[4])
                let before = userQueue.map(\.id)
                moveInQueue(from: IndexSet(integer: 0), to: userQueue.count)
                let ok = userQueue.map(\.id) == Array(before.dropFirst()) + [before[0]]
                print("QUEUE reordenar (1.º para o fim): \(ok ? "ok" : "FALHOU") → \(cur())")
            }
            if i == 5 { playNext(); print("QUEUE Seguinte →") }
            if i == 7 { print("QUEUE agora \(cur())"); playNext() }
            if i == 9 { print("QUEUE agora \(cur())") }
            fflush(stdout)
        }
        if env["TL_TEST_SB"] == "1" {
            // SponsorBlock: põe o vídeo 4 s antes da primeira parte e vê se salta sozinho
            let segs = player.segments.map { "\($0.category.rawValue) \(Int($0.start))–\(Int($0.end))" }
            if i == 4, let s = player.segments.first { seek(to: max(0, s.start - 4)); print("SB a pôr em \(Int(s.start - 4)) s (partes: \(segs))") }
            if (5...9).contains(i) { print("SB i=\(i) t=\(Int(player.time)) aviso=\(toast ?? "-") saltadas=\(skippedSegments.count)") }
            if i == 9, let s = player.segments.first { seek(to: s.start + 1); print("SB voltei para dentro da parte (já saltada: não deve saltar outra vez)") }
            if i == 10 { controlsPing += 1 }
            if i == 11 { print("SB i=11 t=\(Int(player.time)) (deve estar dentro da parte)") }
            fflush(stdout)
        }
        if env["TL_TEST_AUDIO"] == "1" {
            if i == 4 { toggleAudioOnly(); print("AUDIO ligado: qualidade=\(player.quality) (lista: \(player.qualities))") }
            if i == 7 { print("AUDIO depois: qualidade=\(player.quality) só áudio=\(audioOnly) a tocar=\(!player.paused) t=\(Int(player.time))") }
            if i == 9 { toggleAudioOnly(); print("AUDIO desligado") }
            if i == 12 { print("AUDIO no fim: qualidade=\(player.quality)") }
            fflush(stdout)
        }
        if let pos = env["TL_TEST_HOVER"].flatMap(Double.init), i == 7 || i == 8 { testScrubHover = pos; controlsPing += 1 }
        if let id = env["TL_TEST_CARDSB"], i == 6 {
            // pré-visualização dos cartões: miniaturas de um vídeo qualquer, pedidas à parte
            Task { @MainActor in
                let sb = await StoryboardCache.shared.storyboard(id, store: webView.configuration.websiteDataStore)
                guard let sb else { print("CARDSB sem miniaturas"); fflush(stdout); return }
                var sizes: [String] = []
                for k in 0..<HoverFramesModel.steps {
                    let t = Double(sb.count * sb.intervalMs) / 1000 * (0.03 + 0.94 * Double(k) / Double(HoverFramesModel.steps - 1))
                    let img = await HoverFramesModel.crop(sb, at: t)
                    sizes.append(img.map { "\(Int($0.size.width))x\(Int($0.size.height))" } ?? "x")
                }
                print("CARDSB \(sb.width)x\(sb.height) total=\(sb.count) cada=\(sb.intervalMs)ms fotogramas=\(sizes.joined(separator: " "))"); fflush(stdout)
            }
        }
        if env["TL_TEST_STORYBOARD"] == "1", i == 6 {
            guard let sb = player.storyboard else { print("SB-PREVIEW sem miniaturas (direto=\(player.live))"); fflush(stdout); return }
            for t in [5.0, player.duration / 2, max(0, player.duration - 3)] {
                guard let f = sb.frame(at: t) else { continue }
                Task { @MainActor in
                    let img = await ImageLoader.shared.image(f.url, maxPixel: 2000)
                    let px = img?.representations.first.map { "\($0.pixelsWide)x\($0.pixelsHigh)" } ?? "falhou"
                    print("SB-PREVIEW t=\(Int(t)) folha=\(f.url.lastPathComponent) col=\(f.col) lin=\(f.row) imagem=\(px) (esperado \(sb.width * sb.cols)x\(sb.height * sb.rows))")
                    fflush(stdout)
                }
            }
            print("SB-PREVIEW nível=\(sb.level) \(sb.width)x\(sb.height) \(sb.cols)x\(sb.rows) a cada \(sb.intervalMs) ms, \(sb.count) fotogramas")
            fflush(stdout)
        }
        if env["TL_TEST_RESUME2"] == "1" {
            // A: um vídeo de "Continuar a ver" (progresso do YouTube) · B: um vídeo de 4–10 min, salta para 1:40
            if i == 3 {
                if let v = home.shelves.first(where: { $0.kind == .continueWatching })?.videos.first(where: { ($0.progress ?? 0) > 0.05 && ($0.progress ?? 1) < 0.9 }) {
                    print("RESUME2 A abrir '\(v.title.prefix(30))' (\(v.channel)) progresso YouTube=\(Int((v.progress ?? 0) * 100))% [\(v.badge ?? "")]")
                    open(v)
                } else { print("RESUME2 A: nada em Continuar a ver") }
            }
            if i == 7 { print("RESUME2 A agora t=\(Int(player.time)) de \(Int(player.duration)) aviso=\(resumedFrom.map { String(Int($0)) } ?? "-")") }
            if i == 8 {
                func secs(_ b: String?) -> Int { (b ?? "").split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 } }
                let pool = home.hero + home.shelves.filter { $0.kind == .forYou || $0.kind == .subscriptions }.flatMap(\.videos)
                if let v = pool.first(where: { $0.playlistId == nil && (300...590).contains(secs($0.badge)) && !ResumeStore.isMusicChannel($0.channel) }) {
                    print("RESUME2 B abrir id=\(v.id) '\(v.title.prefix(30))' [\(v.badge ?? "")]"); open(v)
                }
            }
            if i == 11 { seek(to: 100); print("RESUME2 B saltei para 1:40") }
            fflush(stdout)
        }
        if env["TL_TEST_FOCUS"] == "1", [3, 6, 9].contains(i) {
            // quem tem o teclado? (se for uma caixa de texto, os atalhos do leitor não funcionam)
            let w = webView.window
            let fr = w?.firstResponder
            var desc = fr.map { String(describing: type(of: $0)) } ?? "nil"
            if let tv = fr as? NSTextView { desc += " (a editar: '\(tv.string.prefix(20))', delegado=\(tv.delegate.map { String(describing: type(of: $0)) } ?? "-"))" }
            print("FOCUS i=\(i) janela-chave=\(w?.isKeyWindow ?? false) primeiro=\(desc)"); fflush(stdout)
        }
        if env["TL_TEST_FOCUSFLOW"] == "1" {
            // pesquisar (o campo fica com o teclado) e abrir um vídeo da pesquisa, como uma pessoa faria
            if i == 2 { focusSearch = true; query = "rick astley" }
            if i == 3 { print("FLOW a escrever na pesquisa: primeiro=\(String(describing: webView.window?.firstResponder.map { type(of: $0) }))"); search(query) }
            if i == 6, let v = pages.videos.first { open(v) }
            if [7, 9].contains(i) {
                let fr = webView.window?.firstResponder
                print("FLOW i=\(i) no vídeo: primeiro=\(fr.map { String(describing: type(of: $0)) } ?? "nil") → atalhos \(fr is NSTextView ? "BLOQUEADOS" : "ativos")")
            }
            fflush(stdout)
        }
        if env["TL_TEST_PIP"] == "1", i == 5 {
            print("PIP pedido frame=\(playerFrame?.request.url?.host() ?? "nil")"); fflush(stdout)
            pictureInPicture()
            if let f = playerFrame {
                webView.callAsyncJavaScript("""
                  const v = document.querySelector('video');
                  const r = { suporta: v.webkitSupportsPresentationMode('picture-in-picture'), pipEnabled: document.pictureInPictureEnabled, disable: v.disablePictureInPicture };
                  try { await v.requestPictureInPicture(); r.req = 'ok'; } catch (e) { r.req = String(e); }
                  r.modo = v.webkitPresentationMode; return JSON.stringify(r);
                """, arguments: [:], in: f, in: .page) { res in print("PIP resultado \(res)"); fflush(stdout) }
            }
        }
        if env["TL_TEST_PIP"] == "1", i == 7 {
            if let f = playerFrame { webView.evaluateJavaScript("document.querySelector('video').webkitPresentationMode", in: f, in: .page) { r in print("PIP modo depois \(r)"); fflush(stdout) } }
        }
    }
}
#endif
