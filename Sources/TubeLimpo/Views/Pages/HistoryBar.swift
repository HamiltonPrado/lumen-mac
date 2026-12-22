import SwiftUI
/// Página Histórico: pesquisa, estado do histórico do YouTube e botão para pausar/retomar.
@MainActor
final class HistorySearchState: ObservableObject { @Published var text = "" }

struct HistoryBar: View {
    @EnvironmentObject var browser: Browser
    @StateObject private var search = HistorySearchState()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Pesquisar no histórico", text: $search.text)
                .textFieldStyle(.plain)
                .onSubmit { browser.pages.searchHistory(search.text, store: browser.webView.configuration.websiteDataStore) }
            if !search.text.isEmpty || !browser.pages.historyQuery.isEmpty {
                Button { search.text = ""; browser.pages.searchHistory("", store: browser.webView.configuration.websiteDataStore) } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Limpar a pesquisa")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.fieldFill, in: .rect(cornerRadius: 10))
        .frame(maxWidth: 420)
            if let paused = browser.historyPaused {
                Button(paused ? L("Retomar histórico") : L("Pausar histórico"),
                       systemImage: paused ? "play.fill" : "pause.fill") { browser.toggleHistoryPaused() }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .fixedSize()
            }
            }
            if browser.historyPaused == true {
                Label(L("O histórico está pausado: o YouTube não guarda o que vês"), systemImage: "pause.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.orange)
            }
        }
        .onAppear { browser.refreshHistoryState(); search.text = browser.pages.historyQuery }
    }
}
