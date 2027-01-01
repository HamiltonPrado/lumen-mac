@preconcurrency import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

/// Os vídeos desta pessoa (histórico, gostos, Ver mais tarde, vistos no Lumen) na pesquisa do Spotlight.
/// Escolher um resultado abre o vídeo no Lumen. Fica só neste Mac; pode-se desligar nas Definições.
@MainActor
enum SpotlightIndex {
    static let domain = "lumen.videos"
    private static var pending: DispatchWorkItem?

    static var enabled: Bool { TestMode.defaults.bool(forKey: Pref.spotlight) }

    /// Atualiza o índice (com um pequeno atraso: muitas mudanças seguidas contam como uma)
    static func scheduleUpdate(_ library: PersonalLibrary) {
        guard enabled, !TestMode.isOn else { return }
        pending?.cancel()
        let work = DispatchWorkItem { update(library) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    private static func update(_ library: PersonalLibrary) {
        let items: [CSSearchableItem] = library.entries.values
            .sorted { $0.last > $1.last }
            .prefix(1000)
            .map { e in
                let a = CSSearchableItemAttributeSet(contentType: .movie)
                a.title = e.title
                a.displayName = e.title
                a.contentDescription = e.channel.isEmpty ? "YouTube · Lumen" : "\(e.channel) · YouTube"
                a.authorNames = e.channel.isEmpty ? nil : [e.channel]
                a.keywords = ["YouTube", "Lumen", e.channel].filter { !$0.isEmpty }
                a.contentURL = URL(string: "https://www.youtube.com/watch?v=\(e.id)")
                if e.last > 0 { a.lastUsedDate = Date(timeIntervalSince1970: e.last) }
                return CSSearchableItem(uniqueIdentifier: e.id, domainIdentifier: domain, attributeSet: a)
            }
        let index = CSSearchableIndex.default()
        index.deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in
            index.indexSearchableItems(items) { _ in }
        }
    }

    /// Desligado nas Definições: apaga tudo do Spotlight
    static func clear() {
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in }
    }
}
