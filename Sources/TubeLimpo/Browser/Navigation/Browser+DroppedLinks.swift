import Foundation

/// Links do YouTube largados na janela ou colados com ⌘V.
extension Browser {
    enum DroppedLink: Equatable {
        case video(id: String, list: String?, start: Double?)
        case short(id: String)
        case playlist(String)
        case channel(String)
    }

    /// O primeiro link do YouTube que houver num texto (nil se não houver nenhum)
    nonisolated static func youtubeLink(in text: String) -> DroppedLink? {
        let text = String(text.prefix(4000))
        guard let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for m in det.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let u = m.url, let l = youtubeLink(u) { return l }
        }
        return nil
    }

    nonisolated static func youtubeLink(_ u: URL) -> DroppedLink? {
        guard ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let h = u.host()?.lowercased(),
              h == "youtu.be" || h == "youtube.com" || h.hasSuffix(".youtube.com") else { return nil }
        let items = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let parts = Array(u.pathComponents.dropFirst())
        if case .watch(let id, let list)? = youtubeVideo(u) {
            if h != "youtu.be", parts.first == "shorts" { return .short(id: id) }
            let t = items.first { $0.name == "t" || $0.name == "start" }?.value
            return .video(id: id, list: list, start: t.flatMap(seconds))
        }
        guard h != "youtu.be" else { return nil }
        if parts.first == "playlist", let l = items.first(where: { $0.name == "list" })?.value, isPlaylistId(l) { return .playlist(l) }
        if NativePage.isChannelPath(u.path()), case .channel(let p, _)? = NativePage.forPath(u.path()) { return .channel(p) }
        return nil
    }

    /// "90", "90s", "1m30s", "1h2m3s" → segundos
    nonisolated static func seconds(_ s: String) -> Double? {
        if let n = Double(s) { return n >= 0 && n < PlayerState.maxTime ? n : nil }
        guard let m = s.lowercased().wholeMatch(of: #/(?:(\d{1,3})h)?(?:(\d{1,4})m)?(?:(\d{1,6})s)?/#), !s.isEmpty else { return nil }
        func n(_ x: Substring?) -> Double { x.flatMap { Double($0) } ?? 0 }
        let t = n(m.1) * 3600 + n(m.2) * 60 + n(m.3)
        return t < PlayerState.maxTime ? t : nil
    }

    /// Abre um link largado na janela ou colado com ⌘V
    @discardableResult
    func openDropped(_ text: String) -> Bool {
        guard let link = Self.youtubeLink(in: text) else {
            showToast(L("Isso não é um link do YouTube")); return false
        }
        TestMode.log("DROP \(link)")
        switch link {
        case .video(let id, let list, let start):
            openWatch(id: id, playlistId: list, startAt: start.flatMap { $0 > 0 ? $0 : nil })
        case .short(let id):
            openShorts([Video(id: id, playlistId: nil, title: "", channel: "", meta: "", badge: "Short",
                              thumbnail: URL(string: "https://i.ytimg.com/vi/\(id)/frame0.jpg"), avatar: nil, progress: nil)])
        case .playlist(let l): show(.list(title: L("Playlist"), path: "/playlist?list=" + l))
        case .channel(let p): openChannel(p)
        }
        return true
    }

    /// Largar na janela: aceita um link ou um texto que o contenha
    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        if let p = providers.first(where: { $0.canLoadObject(ofClass: URL.self) }) {
            _ = p.loadObject(ofClass: URL.self) { u, _ in
                guard let u else { return }
                Task { @MainActor in self.openDropped(u.absoluteString) }
            }
            return true
        }
        if let p = providers.first(where: { $0.canLoadObject(ofClass: String.self) }) {
            _ = p.loadObject(ofClass: String.self) { s, _ in
                guard let s else { return }
                Task { @MainActor in self.openDropped(s) }
            }
            return true
        }
        return false
    }
}
