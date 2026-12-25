#if LUMEN_TESTS
import Foundation

/// TL_TEST_STATS=page   estatísticas com dados inventados (TL_TEST_EMPTY=1: vazias)
/// TL_TEST_STATS=limit  com um vídeo: conta o tempo, chega ao limite, pára e dá mais tempo
/// TL_TEST_STATS=queue  enche a fila; correr outra vez com =restored para ver se voltou (e tocá-la)
extension Browser {
    func statsSteps(_ i: Int, _ what: String) {
        let stats = WatchStats.shared
        func video(_ id: String, _ t: String) -> Video {
            Video(id: id, playlistId: nil, title: t, channel: "Canal", meta: "", badge: "1:00", thumbnail: Video.fallbackThumb(id),
                  avatar: nil, progress: nil)
        }
        switch what {
        case "page" where i == 1:
            stats.fill(TestMode.flag("EMPTY") ? WatchLog() : Self.sampleLog()); go(.stats)
        case "limit":
            if i == 0 { stats.fill(WatchLog()) }
            print("STATS \(i): hoje=\(Int(stats.shown.seconds(on: Date()))) limite=\(stats.shown.limit) aviso=\(stats.limitReached) pausa=\(player.paused) t=\(Int(player.time))")
            if i == 4 { stats.flush() }
            if i == 5 {   // faz de conta que já se viram 59 min e 57 s
                var l = stats.shown; l.limit = 60
                l.add(3597 - l.seconds(on: Date()), channel: nil, path: nil, at: Date()); stats.fill(l)
            }
            if i == 9 { togglePlay() }   // continuar sem escolher nada: mais 15 minutos
            if i == 13 { stats.flush(); print("STATS a mais=\(Int(stats.shown.extra))"); stats.fill(WatchLog()) }
        case "queue" where i == 3:
            userQueue = []
            userQueue = [video("jNQXAC9IVRw", "Me at the zoo"), video("aqz-KE-bpKQ", "Big Buck Bunny")]
            print("FILA guardada=\(QueueStore.load(Accounts.activeId).count)")
        case "restored":
            print("FILA \(i): \(userQueue.map(\.id)) a tocar=\(lightVideo?.id ?? "-")")
            if i == 5 { playQueue() }
            if i == 7 { clearQueue(); print("FILA depois de limpar=\(QueueStore.load(Accounts.activeId).count)") }
        default: break
        }
        fflush(stdout)
    }

    private static func sampleLog() -> WatchLog {
        var l = WatchLog(), cal = Calendar.current
        cal.locale = .current
        let names = [("Marques Brownlee", "/@mkbhd"), ("Linus Tech Tips", "/@LinusTechTips"), ("NASA", "/@NASA"),
                     (TestMode.flag("DEMO") ? "Everyday Astronaut" : "Um canal com um nome mesmo muito comprido para ver onde corta", nil), ("Veritasium", "/@veritasium"), ("Kurzgesagt", "/@kurzgesagt")]
        l.limit = 120
        for back in 0..<70 where back % 6 != 4 {
            let day = cal.date(byAdding: .day, value: -back, to: Date())!
            for (k, c) in names.enumerated() {
                let at = cal.date(bySettingHour: [8, 13, 18, 20, 21, 23][k], minute: 5, second: 0, of: day)!
                l.add(Double((back * 7 + k * 13) % 29 + 3) * 60, channel: c.0, path: c.1, at: at)
            }
        }
        return l
    }
}
#endif
