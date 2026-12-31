import SwiftUI

/// O que não aparece: nas páginas completas do YouTube e canais inteiros.
struct HideSettings: View {
    @AppStorage(Pref.hideShorts) private var hideShorts = true
    @AppStorage(Pref.hideComments) private var hideComments = false
    @AppStorage(Pref.hideRelated) private var hideRelated = false

    var body: some View {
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
    @AppStorage(Pref.sponsorBlock) private var on = true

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
