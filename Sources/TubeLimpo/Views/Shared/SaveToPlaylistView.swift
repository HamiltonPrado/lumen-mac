import SwiftUI
import WebKit

/// Janela "Guardar em…": as playlists desta pessoa com uma caixa cada, e "Nova playlist".
@MainActor
final class SaveToPlaylistModel: ObservableObject {
    enum Phase: Equatable { case loading, loaded, failed }
    @Published var phase = Phase.loading
    @Published var options: [AccountAPI.PlaylistOption] = []
    @Published var busy: Set<String> = []
    @Published var creating = false
    @Published var newTitle = ""
    @Published var newPrivacy = "PRIVATE"
    @Published var error: String?

    func load(_ videoIds: [String], store: WKWebsiteDataStore) {
        phase = .loading
        Task {
            if let o = await AccountAPI.playlists(for: videoIds, store: store) {
                options = o; phase = .loaded
            } else { phase = .failed }
        }
    }

    /// Se já lá estão todos, tira-os; senão junta só os que faltam
    func toggle(_ p: AccountAPI.PlaylistOption, videoIds: [String], store: WKWebsiteDataStore, done: @escaping (String, _ on: Bool) -> Void) {
        guard !busy.contains(p.id), let i = options.firstIndex(where: { $0.id == p.id }) else { return }
        let on = !p.has.isSuperset(of: videoIds)
        let list = on ? videoIds.filter { !p.has.contains($0) } : videoIds
        options[i].has = on ? Set(videoIds) : []
        busy.insert(p.id)
        Task {
            var ok = true
            if TestMode.isOn { TestMode.log("PLAYLIST \(on ? "+" : "-")\(list.count) (em teste não se envia)") }
            else if on { ok = await AccountAPI.addToPlaylist(p.id, videoIds: list, store: store) }
            else { ok = await AccountAPI.removeFromPlaylist(p.id, videoIds: list, store: store) }
            busy.remove(p.id)
            if ok { done(on ? L("Guardado em %@", p.title) : L("Removido de %@", p.title), on) }
            else if let j = options.firstIndex(where: { $0.id == p.id }) {
                options[j].has = p.has
                error = L("Não foi possível mudar «%@».", p.title)
            }
        }
    }

    func create(videoIds: [String], store: WKWebsiteDataStore, done: @escaping (String) -> Void) {
        let t = newTitle.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !creating else { return }
        creating = true
        Task {
            let id = TestMode.isOn ? nil : await AccountAPI.createPlaylist(title: t, privacy: newPrivacy, videoIds: videoIds, store: store)
            if let id {
                options.insert(.init(id: id, title: t, privacy: newPrivacy, has: Set(videoIds)), at: min(1, options.count))
                newTitle = ""
                done(videoIds.count == 1 ? L("Criada «%@» com este vídeo", t) : L("Criada «%@» com %@ vídeos", t, "\(videoIds.count)"))
            } else {
                error = L("Não foi possível criar a playlist.")
            }
            creating = false
        }
    }
}

struct SaveToPlaylistView: View {
    @EnvironmentObject var browser: Browser
    let videos: [Video]
    @StateObject private var model = SaveToPlaylistModel()
    @Environment(\.dismiss) private var dismiss

    private var ids: [String] { videos.map(\.id) }
    private var store: WKWebsiteDataStore { browser.webView.configuration.websiteDataStore }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                RemoteImage(urls: videos.first?.thumbnailURLs ?? [], maxPixel: 160)
                    .frame(width: 80, height: 45)
                    .clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Guardar em…").font(.system(size: 17, weight: .semibold))
                    Text(videos.count == 1 ? videos[0].title : L("%@ vídeos", "\(videos.count)")).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(20)

            Divider()

            Group {
                switch model.phase {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                case .failed:
                    ContentUnavailableView("Não foi possível ler as tuas playlists", systemImage: "wifi.exclamationmark",
                                           description: Text("Confirma que tens sessão iniciada no YouTube."))
                        .frame(minHeight: 160)
                case .loaded:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(model.options) { p in row(p) }
                        }
                        .padding(.vertical, 8)
                    }
                    .frame(maxHeight: 300)
                }
            }

            Divider()

            // Nova playlist
            HStack(spacing: 8) {
                TextField("Nova playlist", text: $model.newTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { create() }
                Picker("Privacidade", selection: $model.newPrivacy) {
                    Text("Privada").tag("PRIVATE")
                    Text("Não listada").tag("UNLISTED")
                    Text("Pública").tag("PUBLIC")
                }
                .labelsHidden()
                .fixedSize()
                Button("Criar") { create() }
                    .disabled(model.newTitle.trimmingCharacters(in: .whitespaces).isEmpty || model.creating)
            }
            .padding(16)

            if let e = model.error {
                Text(e).font(.system(size: 12)).foregroundStyle(.red).padding(.horizontal, 16).padding(.bottom, 8)
            }

            HStack {
                Spacer()
                Button("Concluído") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], 16)
        }
        .frame(width: 420)
        .onAppear { model.load(ids, store: store) }
    }

    private func row(_ p: AccountAPI.PlaylistOption) -> some View {
        let all = p.has.isSuperset(of: ids), some = !all && !p.has.isEmpty
        return Button { let run = browser.library.accountRun; model.toggle(p, videoIds: ids, store: store) { text, on in
            browser.showToast(text)
            if p.id == "WL", !TestMode.isOn { videos.forEach { browser.library.setWatchLater($0, on, run: run) } }
            browser.playlistsChanged(p.id)
            browser.endSelecting()
        } } label: {
            HStack(spacing: 12) {
                Image(systemName: all ? "checkmark.square.fill" : some ? "minus.square.fill" : "square")
                    .font(.system(size: 16))
                    .foregroundStyle(all || some ? Color.accentColor : .secondary)
                Text(p.title).lineLimit(1)
                Spacer()
                if model.busy.contains(p.id) { ProgressView().controlSize(.small) }
                Image(systemName: p.privacy == "PUBLIC" ? "globe" : (p.privacy == "UNLISTED" ? "link" : "lock"))
                    .foregroundStyle(.secondary)
                    .help(p.privacy == "PUBLIC" ? "Pública" : (p.privacy == "UNLISTED" ? "Não listada" : "Privada"))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.title)
        .help(some ? L("Já tem alguns destes vídeos") : "")
        .accessibilityValue(videos.count == 1 ? (all ? L("Tem este vídeo") : L("Não tem este vídeo"))
                            : all ? L("Já tem estes vídeos") : some ? L("Já tem alguns destes vídeos") : L("Não tem estes vídeos"))
    }

    private func create() {
        model.create(videoIds: ids, store: store) { browser.showToast($0); browser.playlistsChanged(nil); browser.endSelecting() }
    }
}
