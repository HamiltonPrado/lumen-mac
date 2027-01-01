#if LUMEN_TESTS
import AppKit
import WebKit

/// TL_TEST_LEAVING=1 (com watch:ID de um vídeo curto): o que ficava a correr depois de se sair do vídeo.
extension Browser {
    func runLeavingTest() {
        Task { @MainActor in
            func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
            func say(_ ok: Bool, _ what: String) { TestMode.log("SAIR \(ok ? "✓" : "✗") \(what)") }
            let v = Video(id: lightVideo?.id ?? "", playlistId: nil, title: "teste", channel: "canal", meta: "", badge: nil, thumbnail: nil, avatar: nil, progress: nil)
            let next = Video(id: "dQw4w9WgXcQ", playlistId: nil, title: "seguinte", channel: "canal", meta: "", badge: nil, thumbnail: nil, avatar: nil, progress: nil)
            /// Abre o vídeo, leva-o ao fim e espera pelo cartão "A seguir em 5 s"
            @MainActor func toCountdown() async -> Bool {
                if lightVideo?.id != v.id { open(v) }
                for _ in 0..<60 where player.duration == 0 || !player.started { await wait(0.5) }
                userQueue = [next]
                seek(to: player.duration - 1.5)
                if player.paused { playerCommand("play") }
                for _ in 0..<60 where countdown == nil { await wait(0.25) }
                return countdown != nil
            }

            // 1. sair para o Início durante a contagem
            var counting = await toCountdown()
            showHome(); await wait(7)
            say(counting && lightVideo == nil && showingHome, "Início durante a contagem: contava=\(counting) abriu outro=\(lightVideo != nil)")

            // 2. bloquear o Mac durante a contagem
            counting = await toCountdown()
            pauseWhenLocked(); await wait(7)
            say(counting && lightVideo?.id == v.id, "bloqueio durante a contagem: contava=\(counting) passou ao seguinte=\(lightVideo?.id != v.id)")

            // 3. o temporizador acaba durante a contagem
            showHome(); await wait(1)
            counting = await toCountdown()
            sleepTimerEnd = Date(); await wait(7)
            say(counting && lightVideo?.id == v.id, "temporizador durante a contagem: contava=\(counting) passou ao seguinte=\(lightVideo?.id != v.id)")

            // 4. o temporizador acabou há muito, sem nada aberto
            userQueue = []; showHome(); await wait(1)
            sleepTimerEnd = Date().addingTimeInterval(-600)
            open(v)
            for _ in 0..<30 where !player.started { await wait(0.5) }
            await wait(1)
            TestMode.log("SAIR · começou sozinho=\(player.started)")
            // tapada, a janela não deixa o vídeo começar sozinho: assim sabe-se se foi isso
            let page = try? await webView.evaluateJavaScript("document.visibilityState") as? String
            TestMode.log("SAIR · janela à vista=\(webView.window?.occlusionState.contains(.visible) == true) página=\(page ?? "-")")
            if !player.started { playerCommand("play"); await wait(3) }
            say(player.time > 0 && !player.paused, "temporizador antigo, ao carregar em reproduzir: t=\(player.time) em pausa=\(player.paused)")
            sleepTimerEnd = nil

            // 5. o mesmo Mix aberto duas vezes
            var mix = next; mix = Video(id: next.id, playlistId: "RD" + next.id, title: "Mix", channel: "", meta: "", badge: nil, thumbnail: nil, avatar: nil, progress: nil)
            open(mix)
            for _ in 0..<40 where queue.isEmpty { await wait(0.5) }
            let first = queue.count, preview = player.storyboard != nil
            if player.ended == false { closeMini() }
            showHome(); await wait(2)
            open(mix); await wait(5)
            say(first > 0 && queue.count > 0 && (player.storyboard != nil) == preview,
                "Mix reaberto: músicas \(first) → \(queue.count) · miniaturas \(preview) → \(player.storyboard != nil)")
            closeMini(); showHome(); await wait(1)

            // 6. sair dos Shorts enquanto se espera pelo seguinte
            openShorts([v]); await wait(1)
            nextShort(); exitShorts(); await wait(6)
            say(!shortsMode && lightVideo == nil, "sair dos Shorts à espera do seguinte: voltaram=\(shortsMode)")
            TestMode.log("SAIR fim")
        }
    }
}
#endif
