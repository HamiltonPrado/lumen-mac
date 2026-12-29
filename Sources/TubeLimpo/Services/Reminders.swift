import AppKit
import UserNotifications

/// "Lembrar-me": aviso do macOS à hora de uma estreia ou de um direto marcado.
/// O aviso fica entregue ao sistema, por isso aparece mesmo com o Lumen fechado; clicar nele abre o vídeo
/// (NewVideoNotifier trata do clique). A lista guarda-se para se poder cancelar e acertar a hora se o canal a mudar.
@MainActor
final class Reminders: ObservableObject {
    static let shared = Reminders()

    struct Item: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var channel: String
        var channelPath: String?
        var thumbnail: URL?
        var date: Date
    }

    @Published private(set) var items: [Item] = []
    private let key = "reminders"
    private let defaults = TestMode.defaults

    private init() {
        items = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? []
    }

    func has(_ id: String) -> Bool { items.contains { $0.id == id } }

    func toggle(_ v: Video, start: Date? = nil, browser: Browser) {
        if has(v.id) {
            remove(v.id)
            browser.showToast(L("Lembrete cancelado"))
            return
        }
        Task {
            // a hora do cartão vem noutro fuso: a certa é a da página do vídeo
            var date = start
            if date == nil {
                guard let page = try? await CommentsAPI.watchPage(videoId: v.id) else { browser.showToast(L("Sem ligação ao YouTube")); return }
                date = page.info.startsAt
            }
            guard let date, date > Date() else { browser.showToast(L("O YouTube não diz a hora deste vídeo")); return }
            guard await allowed() else { browser.showToast(L("Ativa os avisos do Lumen nas Definições do Sistema")); return }
            let item = Item(id: v.id, title: v.title, channel: v.channel, channelPath: v.channelPath, thumbnail: v.thumbnail, date: date)
            guard !has(v.id), await schedule(item) else { return }
            items.append(item); save()
            browser.showToast(L("Lembrete para %@", Self.text(date)))
        }
    }

    /// Ao abrir a app: esquece os que já passaram e acerta os que o canal mudou de hora
    func refresh() {
        let now = Date()
        let kept = items.filter { $0.date > now }
        if kept != items { items = kept; save() }
        Task {
            for i in kept {
                guard let page = try? await CommentsAPI.watchPage(videoId: i.id), let d = page.info.startsAt, d > Date(),
                      abs(d.timeIntervalSince(i.date)) >= 60, let n = items.firstIndex(where: { $0.id == i.id }) else { continue }
                var moved = i; moved.date = d
                guard await schedule(moved), has(i.id) else { continue }   // o mesmo identificador substitui o aviso antigo
                if n < items.count, items[n].id == i.id { items[n] = moved; save() }
            }
        }
    }

    private func remove(_ id: String) {
        items.removeAll { $0.id == id }; save()
        if !TestMode.isOn { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.request(id)]) }
    }

    private func save() { defaults.set(try? JSONEncoder().encode(items), forKey: key) }

    private static func request(_ id: String) -> String { "lumen.reminder." + id }

    private func allowed() async -> Bool {
        if TestMode.isOn { return true }   // os testes não pedem autorização nem deixam avisos no sistema
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    private func schedule(_ i: Item) async -> Bool {
        let trigger = Self.trigger(i.date)
        TestMode.log("LEMBRETE \(i.id) às \(i.date) · o sistema avisa às \(trigger.nextTriggerDate().map { "\($0)" } ?? "-")")
        if TestMode.isOn { return true }
        let c = UNMutableNotificationContent()
        c.title = i.channel.isEmpty ? "Lumen" : i.channel
        c.subtitle = L("Está a começar")
        c.body = i.title
        c.sound = .default
        c.threadIdentifier = "lumen.reminders"
        c.userInfo = ["id": i.id, "title": i.title, "channel": i.channel, "path": i.channelPath ?? "", "thumb": i.thumbnail?.absoluteString ?? ""]
        return (try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: Self.request(i.id), content: c, trigger: trigger))) != nil
    }

    /// Um instante exato: com o fuso escrito, mudar o relógio do Mac de fuso não desloca o aviso
    nonisolated static func trigger(_ date: Date) -> UNCalendarNotificationTrigger {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        c.calendar = cal; c.timeZone = cal.timeZone
        return UNCalendarNotificationTrigger(dateMatching: c, repeats: false)
    }

    /// "hoje, 21:00", "amanhã, 21:00", "7 de janeiro, 01:00", na língua da app e na hora do Mac
    static func text(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "pt-PT")
        f.timeStyle = .short; f.dateStyle = .none
        let time = f.string(from: date), cal = Calendar.current
        if cal.isDateInToday(date) { return L("hoje, %@", time) }
        if cal.isDateInTomorrow(date) { return L("amanhã, %@", time) }
        f.setLocalizedDateFormatFromTemplate(cal.isDate(date, equalTo: Date(), toGranularity: .year) ? "EEEEdMMMM" : "dMMMMyyyy")
        return f.string(from: date) + ", " + time
    }
}
