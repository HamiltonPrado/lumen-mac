import SwiftUI

/// O que não aparece: nas páginas completas do YouTube e canais inteiros.
struct HideSettings: View {
    @AppStorage(Pref.hideShorts, store: TestMode.defaults) private var hideShorts = true
    @AppStorage(Pref.hideComments, store: TestMode.defaults) private var hideComments = false
    @AppStorage(Pref.hideRelated, store: TestMode.defaults) private var hideRelated = false

    var body: some View {
        HiddenWordsSettings()      // em cima: o cursor vai para a caixa ao abrir, e mais abaixo a página descia sozinha
        Section("Esconder nas páginas completas do YouTube") {
            LabeledContent("Anúncios") { Text("Sempre bloqueados") }
            Toggle("Shorts", isOn: $hideShorts)
            Toggle("Comentários", isOn: $hideComments)
            Toggle("Sugestões ao lado do vídeo", isOn: $hideRelated)
        }
        BlockedChannelsSettings()
    }
}

/// Partes a saltar (SponsorBlock): interruptor geral e uma opção por tipo de parte.
struct SkipSettings: View {
    @AppStorage(Pref.sponsorBlock, store: TestMode.defaults) private var on = true

    var body: some View {
        Section {
            Toggle("Saltar partes marcadas pela comunidade", isOn: $on)
            if on {
                ForEach(SponsorBlock.Category.allCases, id: \.self) { c in
                    CategoryToggle(category: c)
                }
            }
        } footer: {
            Text("Usa o SponsorBlock, que não fica a saber que vídeo estás a ver.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .help("Usa o SponsorBlock, uma base de dados pública feita pela comunidade. Só é enviado o início de um código do vídeo, por isso o serviço não sabe o que estás a ver. As partes aparecem marcadas na barra de tempo; cada uma só é saltada uma vez, por isso podes voltar atrás para a ver.")
        }
    }
}

private struct CategoryToggle: View {
    let category: SponsorBlock.Category
    @AppStorage private var on: Bool

    init(category: SponsorBlock.Category) {
        self.category = category
        _on = AppStorage(wrappedValue: category.onByDefault, category.prefKey)
    }

    var body: some View {
        Toggle(isOn: $on) {
            HStack(spacing: 8) {
                Circle().fill(category.color).frame(width: 8, height: 8)
                Text(category.title)
            }
        }
    }
}

@MainActor
private final class NewWord: ObservableObject { @Published var text = "" }

/// Palavras do título: o vídeo não aparece no Início, na pesquisa nem em "A seguir".
private struct HiddenWordsSettings: View {
    @EnvironmentObject private var browser: Browser
    @ObservedObject private var list = ChannelBlocklist.shared
    @StateObject private var new = NewWord()

    var body: some View {
        Section("Palavras escondidas") {
            HStack {
                TextField("Palavras escondidas", text: $new.text, prompt: Text("reação, spoiler…"))
                    .labelsHidden()
                    .onSubmit(add)
                Button("Esconder", action: add)
                    .disabled(new.text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .help("Os vídeos com estas palavras no título não aparecem no Início, na pesquisa nem em «A seguir».")
            ForEach(list.words, id: \.self) { w in
                HStack {
                    Label(w, systemImage: "textformat")
                    Spacer()
                    Button("Mostrar de novo") { browser.showWord(w) }
                        .accessibilityLabel(L("Mostrar de novo") + ", " + w)
                }
            }
        }
    }

    private func add() {
        _ = browser.hideWords(new.text)
        new.text = ""
    }
}

/// Canais escondidos das recomendações, com "Mostrar de novo".
private struct BlockedChannelsSettings: View {
    @ObservedObject private var list = ChannelBlocklist.shared

    var body: some View {
        Section("Canais escondidos") {
            if list.entries.isEmpty {
                Text("Nenhum. Para esconder um canal, clica com o botão direito num vídeo e escolhe «Não mostrar este canal».")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ForEach(list.entries) { e in
                HStack {
                    Label(e.name.isEmpty ? (e.path ?? "Canal") : e.name, systemImage: "hand.raised")
                    Spacer()
                    Button("Mostrar de novo") { list.unblock(e) }
                }
            }
        }
    }
}
