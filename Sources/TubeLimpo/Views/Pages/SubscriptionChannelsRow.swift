import SwiftUI
import WebKit

/// Subscrições: fila com as fotos dos canais. Carregar numa mostra só os vídeos desse canal;
/// o número azul diz quantos vídeos de hoje ainda não viste (sai ao abrir o canal).
struct SubscriptionChannelsRow: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: PageModel
    @ObservedObject var editor: GroupEditorState
    @ObservedObject private var subs = SubscribedChannels.shared
    @ObservedObject private var groups = SubGroups.shared

    /// Primeiro os que têm vídeos por ver, do que publicou há menos tempo para o mais antigo (a ordem não muda
    /// ao abrir um canal, para o escolhido não saltar para outro sítio da fila)
    private var ordered: [SubChannel] {
        let mine = model.group.map { g in subs.channels.filter { g.channels.contains($0.id) } } ?? subs.channels
        return model.recency.sorted(mine, new: subs.newAtLoad)
    }

    var body: some View {
        let list = ordered
        // sempre um contentor (um Group vazio não chega a aparecer e o pedido dos canais nunca arrancava)
        VStack(alignment: .leading, spacing: 0) {
            if list.isEmpty && !subs.loaded && model.group == nil {
                // a carregar: o mesmo espaço da fila, para os vídeos não saltarem quando ela chega
                HStack(spacing: 8) {
                    ForEach(0..<10, id: \.self) { _ in
                        VStack(spacing: 6) {
                            Circle().fill(.primary.opacity(0.08)).frame(width: AvatarSize.tile, height: AvatarSize.tile).padding(4)
                            RoundedRectangle(cornerRadius: 3).fill(.primary.opacity(0.06)).frame(width: 52, height: 10)
                        }
                        .frame(width: 76)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 4)
                .shimmer()
            } else if !list.isEmpty {
                ArrowScrollRow(count: list.count + 1, spacing: 8, verticalPadding: 4, compact: true) { i in
                    if i == 0 {
                        tile(selected: model.channelFilter == nil, title: L("Todos"), new: 0, label: "Todos os canais") {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 20, weight: .medium))
                                .frame(width: AvatarSize.tile, height: AvatarSize.tile)
                                .background(.primary.opacity(0.08), in: Circle())
                        } action: { model.pickChannel(nil, store: store) }
                    } else {
                        let c = list[i - 1]
                        tile(selected: model.channelFilter?.id == c.id, title: c.name, new: c.hasNew ? model.recency.newToday(c) : 0, label: c.name) {
                            ChannelAvatar(url: c.avatar, name: c.name, size: AvatarSize.tile)
                        } action: {
                            model.pickChannel(model.channelFilter?.id == c.id ? nil : c, store: store)
                            subs.markSeen(path: c.path)
                        }
                        .contextMenu {
                            Button("Abrir o canal", systemImage: "person.crop.square") { browser.openChannel(c.path, name: c.name) }
                            Divider()
                            ForEach(groups.groups) { g in
                                Toggle(g.name, isOn: Binding(get: { g.channels.contains(c.id) }, set: { _ in
                                    groups.toggle(c, in: g)
                                    // o grupo aberto mudou: volta a filtrar
                                    if model.group?.id == g.id, let now = groups.groups.first(where: { $0.id == g.id }) { model.pickGroup(now, store: store) }
                                }))
                            }
                            Button("Novo grupo com este canal…", systemImage: "plus") { editor.editing = SubGroup(name: "", channels: [c.id]) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.smooth(duration: 0.2), value: model.channelFilter)
        .animation(.smooth(duration: 0.25), value: subs.loaded)
        .task { subs.refresh(store: browser.webView.configuration.websiteDataStore) }
    }

    private var store: WKWebsiteDataStore { browser.webView.configuration.websiteDataStore }

    private func tile<Img: View>(selected: Bool, title: String, new: Int, label: String,
                                 @ViewBuilder image: () -> Img, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.smooth(duration: 0.2)) { action() } }) {
            VStack(spacing: 6) {
                image()
                    .overlay(Circle().strokeBorder(.primary, lineWidth: selected ? 3 : 0).padding(-4))   // o canal escolhido
                    .overlay(alignment: .topTrailing) {
                        if new > 0 {
                            Text(verbatim: new > 9 ? "9+" : "\(new)")
                                .font(.system(size: 11, weight: .bold)).monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(Color.accentColor, in: Capsule())
                                .padding(2)
                                .background(Color.appBackground, in: Capsule())   // recorte à volta, para se separar da foto
                                .offset(x: 5, y: -4)
                        }
                    }
                    .padding(4)
                Text(title)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected || new > 0 ? .primary : .secondary)
                    .lineLimit(1)
                    .frame(width: 76)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .help(label)
        .accessibilityLabel(new > 0 ? L("%@, vídeos novos hoje: %@", label, "\(new)") : label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
