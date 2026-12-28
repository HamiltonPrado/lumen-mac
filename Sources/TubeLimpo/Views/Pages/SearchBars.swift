import SwiftUI
/// "Canais" no topo dos resultados de pesquisa.
struct ChannelResultsRow: View {
    let channels: [ChannelResult]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Canais")
                .font(.system(size: 17, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 40)
            // são três: basta uma faixa (a ArrowScrollRow dava o último, meio cortado, por visível e não punha seta)
            ArrowStrip(height: AvatarSize.tile + 32, spacing: 12) {
                ForEach(channels) { ChannelResultCard(channel: $0) }
            }
        }
        .padding(.bottom, 8)
    }
}

struct ChannelResultCard: View {
    @EnvironmentObject var browser: Browser
    let channel: ChannelResult
    @StateObject private var hover = HoverState()

    var body: some View {
        Button { browser.openChannel(channel.path, name: channel.name) } label: {
            HStack(spacing: 12) {
                ChannelAvatar(url: channel.avatar, name: channel.name, size: AvatarSize.tile)
                VStack(alignment: .leading, spacing: 4) {
                    Text(channel.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    // sem espaço para os dois sai o @nome: os subscritores é que ficavam cortados
                    ViewThatFits(in: .horizontal) {
                        Text([channel.handle, channel.subscribers].filter { !$0.isEmpty }.joined(separator: " · "))
                        Text(channel.subscribers.isEmpty ? channel.handle : channel.subscribers)
                    }
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .padding(.trailing, 4)
            .frame(minWidth: 260, maxWidth: 340, alignment: .leading)
            .background(.primary.opacity(hover.on ? 0.09 : 0.05), in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(CardPressStyle())
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .help("Abrir o canal \(channel.name)")
    }
}

/// Filtros da pesquisa sempre à vista, como no YouTube: o tipo e a data em botões; a duração num menu.
struct SearchFilterBar: View {
    @EnvironmentObject var browser: Browser
    let filter: SearchFilter

    var body: some View {
        ArrowStrip {
                ForEach(SearchFilter.Kind.allCases, id: \.self) { k in
                    chip(k.title, on: filter.kind == k) { var f = filter; f.kind = k; if k == .channels { f.upload = .any }; if !k.hasLength { f.length = .any }; return f }
                }
                if filter.kind != .channels {
                    Divider().frame(height: 18).padding(.horizontal, 4)
                    ForEach([SearchFilter.Upload.today, .week, .month, .year], id: \.self) { u in
                        // carregar no que já está escolhido tira-o
                        chip(u.title, on: filter.upload == u) { var f = filter; f.upload = filter.upload == u ? .any : u; return f }
                    }
                    if filter.kind.hasLength {
                        Divider().frame(height: 18).padding(.horizontal, 4)
                        Menu {
                            ForEach([SearchFilter.Length.any, .short, .medium, .long], id: \.self) { l in
                                Button { browser.setSearchFilter({ var f = filter; f.length = l; return f }()) } label: {
                                    if filter.length == l { Label(l.title, systemImage: "checkmark") } else { Text(l.title) }
                                }
                            }
                        } label: {
                            Label(filter.length == .any ? L("Duração") : filter.length.title, systemImage: "timer")
                        }
                        .menuStyle(.button)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(filter.length != .any ? .accentColor : nil)
                        .fixedSize()
                    }
                }
                if !filter.isDefault {
                    Button(L("Limpar filtros")) { browser.setSearchFilter(SearchFilter()) }
                        .buttonStyle(.borderless)
                        .font(.system(size: 13))
                        .padding(.leading, 4)
                }
        }
    }

    private func chip(_ title: String, on: Bool, _ make: @escaping () -> SearchFilter) -> some View {
        FilterChip(title: title, on: on) { browser.setSearchFilter(make()) }
    }
}
