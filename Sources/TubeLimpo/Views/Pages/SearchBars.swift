import SwiftUI
/// "Canais" no topo dos resultados de pesquisa.
struct ChannelResultsRow: View {
    let channels: [ChannelResult]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Canais")
                .font(.system(size: 17, weight: .semibold))
                .padding(.horizontal, 40)
            ArrowScrollRow(count: channels.count, spacing: 12, verticalPadding: 4, compact: true) { i in
                ChannelResultCard(channel: channels[i])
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
                Group {
                    if let a = channel.avatar { RemoteImage(urls: [a], maxPixel: 128) }
                    else { Circle().fill(.primary.opacity(0.1)) }
                }
                .frame(width: 56, height: 56)
                .clipShape(Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(channel.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text([channel.handle, channel.subscribers].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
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

/// Filtros da pesquisa: tipo, data e duração (menus compactos, como no YouTube).
struct SearchFilterBar: View {
    @EnvironmentObject var browser: Browser
    let filter: SearchFilter

    var body: some View {
        HStack(spacing: 8) {
            menu(filter.kind.title, active: filter.kind != .all, symbol: "square.stack") {
                ForEach(SearchFilter.Kind.allCases, id: \.self) { k in
                    option(k.title, on: filter.kind == k) { var f = filter; f.kind = k; return f }
                }
            }
            if filter.kind != .channels {
                menu(filter.upload.title, active: filter.upload != .any, symbol: "calendar") {
                    ForEach(SearchFilter.Upload.allCases, id: \.self) { u in
                        option(u.title, on: filter.upload == u) { var f = filter; f.upload = u; return f }
                    }
                }
                menu(filter.length.title, active: filter.length != .any, symbol: "timer") {
                    ForEach([SearchFilter.Length.any, .short, .medium, .long], id: \.self) { l in
                        option(l.title, on: filter.length == l) { var f = filter; f.length = l; return f }
                    }
                }
            }
            if !filter.isDefault {
                Button("Limpar filtros") { browser.setSearchFilter(SearchFilter()) }
                    .buttonStyle(.borderless)
                    .font(.system(size: 13))
            }
        }
    }

    private func menu<C: View>(_ title: String, active: Bool, symbol: String, @ViewBuilder content: () -> C) -> some View {
        Menu { content() } label: { Label(title, systemImage: symbol) }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .tint(active ? .accentColor : nil)
            .fixedSize()
    }

    private func option(_ title: String, on: Bool, _ make: @escaping () -> SearchFilter) -> some View {
        Button { browser.setSearchFilter(make()) } label: {
            if on { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}
