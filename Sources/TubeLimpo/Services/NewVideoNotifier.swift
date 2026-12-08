import AppKit
import UserNotifications
import WebKit

/// Avisos do macOS quando um canal subscrito publica (ou fica em direto).
/// Vê as Subscrições a cada 30 min enquanto o Lumen está aberto; só avisa de vídeos recentes
/// (minutos/horas) que ainda não tinha visto. Clicar no aviso abre o vídeo.
@MainActor
final class NewVideoNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NewVideoNotifier()

    private weak var browser: Browser?
    private var timer: Timer?
    private let seenKey = "notifiedVideos"
    private let defaults = TestMode.defaults
    private var checking = false

    var enabled: Bool { UserDefaults.standard.bool(forKey: Pref.notifyNewVideos) }

    func start(_ b: Browser) {
        browser = b
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        guard enabled else { return }
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        // primeira verificação um pouco depois de abrir (não atrasa o arranque)
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.check() }
    }

    /// Chamado quando a definição muda
    func preferenceChanged() {
        if enabled, let b = browser { start(b) } else { timer?.invalidate(); timer = nil }
    }

    /// Em teste: diz o que avisaria (ignorando o que já viu), sem mostrar avisos
    func dryRun(store: WKWebsiteDataStore) {
        Task {
            let (cookie, loggedIn) = await HomeFeed.cookieHeader(from: store)
            let feed = (try? await HomeFeed.fetch(path: "/feed/subscriptions", cookie: cookie)) ?? []
            let recent = feed.filter { $0.playlistId == nil && Self.isRecent($0) }
            TestMode.log("NOTIFY sessão=\(loggedIn) feed=\(feed.count) recentes=\(recent.count): " +
                         recent.prefix(4).map { "\($0.channel.prefix(16)) «\($0.title.prefix(24))» [\($0.meta)]" }.joined(separator: " | ") +
                         " · mais antigo do feed: [\(feed.last?.meta ?? "-")]")
        }
    }

    func check() {
        guard enabled, !checking, let store = browser?.webView.configuration.websiteDataStore else { return }
        checking = true
        Task {
            defer { checking = false }
            let (cookie, loggedIn) = await HomeFeed.cookieHeader(from: store)
            guard loggedIn, let feed = try? await HomeFeed.fetch(path: "/feed/subscriptions", cookie: cookie) else { return }
            var seen = Set(defaults.stringArray(forKey: seenKey) ?? [])
            let firstRun = seen.isEmpty
            let fresh = feed.filter { v in
                !seen.contains(v.id) && v.playlistId == nil && !ChannelBlocklist.shared.isBlocked(v) && Self.isRecent(v)
            }
            seen.formUnion(feed.map(\.id))
            defaults.set(Array(seen.suffix(600)), forKey: seenKey)
            TestMode.log("NOTIFY feed=\(feed.count) novos=\(fresh.count) primeira=\(firstRun)")
            guard !firstRun, !fresh.isEmpty else { return }   // na primeira vez só aprende o que já existe
            for v in fresh.prefix(4) { await post(v) }
            if fresh.count > 4 { await postSummary(fresh.count - 4) }
        }
    }

    /// Publicado há minutos/horas, ou em direto agora ("há 2 horas", "há 15 minutos")
    static func isRecent(_ v: Video) -> Bool {
        if v.badge == "EM DIRETO" { return true }
        let m = PersonalLibrary.normalize(v.meta)
        return ["segundo", "minuto", "hora", "second", "minute", "hour"].contains { m.contains($0) }
    }

    private func post(_ v: Video) async {
        let c = UNMutableNotificationContent()
        c.title = v.channel.isEmpty ? "Vídeo novo" : v.channel
        c.subtitle = v.badge == "EM DIRETO" ? L("Em direto agora") : ""
        c.body = v.title
        c.sound = .default
        c.threadIdentifier = "lumen.subs"
        c.userInfo = ["id": v.id, "title": v.title, "channel": v.channel, "path": v.channelPath ?? "",
                      "thumb": v.thumbnail?.absoluteString ?? ""]
        if let att = await thumbnailAttachment(v) { c.attachments = [att] }
        let req = UNNotificationRequest(identifier: "lumen.video." + v.id, content: c, trigger: nil)
        try? await UNUserNotificationCenter.current().add(req)
    }

    private func postSummary(_ more: Int) async {
        let c = UNMutableNotificationContent()
        c.title = "Subscrições"
        c.body = more == 1 ? "E mais 1 vídeo novo" : "E mais \(more) vídeos novos"
        c.threadIdentifier = "lumen.subs"
        c.userInfo = ["open": "subscriptions"]
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    /// A miniatura vai num ficheiro temporário (é assim que os avisos aceitam imagens)
    private func thumbnailAttachment(_ v: Video) async -> UNNotificationAttachment? {
        guard let u = v.thumbnail ?? Optional(Video.fallbackThumb(v.id)),
              let (data, _) = try? await URLSession.shared.data(from: u) else { return nil }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("lumen-\(v.id).jpg")
        guard (try? data.write(to: file)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: v.id, url: file)
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let id = info["id"] as? String, title = info["title"] as? String ?? "", channel = info["channel"] as? String ?? ""
        let path = info["path"] as? String, thumb = info["thumb"] as? String, open = info["open"] as? String
        await MainActor.run {
            NSApp.activate()
            NSApp.windows.first { $0.isVisible && $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
            guard let b = self.browser else { return }
            if open == "subscriptions" { b.go(.subscriptions); return }
            guard let id else { return }
            b.open(Video(id: id, playlistId: nil, title: title, channel: channel, meta: "", badge: nil,
                         thumbnail: thumb.flatMap(URL.init(string:)), avatar: nil, progress: nil,
                         channelPath: (path?.isEmpty ?? true) ? nil : path))
        }
    }
}
