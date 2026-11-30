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

    func load(_ videoId: String, store: WKWebsiteDataStore) {
        phase = .loading
        Task {
            if let o = await AccountAPI.playlists(for: videoId, store: store) {
                options = o; phase = .loaded
            } else { phase = .failed }
        }
    }

    func toggle(_ p: AccountAPI.PlaylistOption, videoId: String, store: WKWebsiteDataStore, done: @escaping (String) -> Void) {
        guard !busy.contains(p.id), let i = options.firstIndex(where: { $0.id == p.id }) else { return }
        let on = !p.contains
        options[i].contains = on
        busy.insert(p.id)
        Task {
            let ok = await AccountAPI.setInPlaylist(on, playlistId: p.id, videoId: videoId, store: store)
            busy.remove(p.id)
            if ok { done(on ? "Guardado em \(p.title)" : "Removido de \(p.title)") }
            else if let j = options.firstIndex(where: { $0.id == p.id }) {
                options[j].contains = !on
                error = "Não foi possível mudar «\(p.title)»."
            }
        }
    }

    func create(videoId: String, store: WKWebsiteDataStore, done: @escaping (String) -> Void) {
        let t = newTitle.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !creating else { return }
        creating = true
        Task {
            if let id = await AccountAPI.createPlaylist(title: t, privacy: newPrivacy, videoId: videoId, store: store) {
                options.insert(.init(id: id, title: t, privacy: newPrivacy, contains: true), at: min(1, options.count))
                newTitle = ""
                done("Criada «\(t)» com este vídeo")
            } else {
                error = "Não foi possível criar a playlist."
            }
            creating = false
        }
    }
}

struct SaveToPlaylistView: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    @StateObject private var model = SaveToPlaylistModel()
    @Environment(\.dismiss) private var dismiss

    private var store: WKWebsiteDataStore { browser.webView.configuration.websiteDataStore }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                RemoteImage(urls: [video.thumbnail ?? Video.fallbackThumb(video.id)], maxPixel: 160)
                    .frame(width: 80, height: 45)
                    .clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Guardar em…").font(.system(size: 17, weight: .semibold))
                    Text(video.title).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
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
        .onAppear { model.load(video.id, store: store) }
    }

    private func row(_ p: AccountAPI.PlaylistOption) -> some View {
        Button { model.toggle(p, videoId: video.id, store: store) { browser.showToast($0); browser.playlistsChanged(p.id) } } label: {
            HStack(spacing: 12) {
                Image(systemName: p.contains ? "checkmark.square.fill" : "square")
                    .font(.system(size: 16))
                    .foregroundStyle(p.contains ? Color.accentColor : .secondary)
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
        .accessibilityValue(p.contains ? "Tem este vídeo" : "Não tem este vídeo")
    }

    private func create() {
        model.create(videoId: video.id, store: store) { browser.showToast($0); browser.playlistsChanged(nil) }
    }
}
