import SwiftUI

/// Topo de uma playlist: capa grande, quem a fez, quantos vídeos tem e os botões para tocar
struct PlaylistHeader: View {
    @EnvironmentObject var browser: Browser
    let page: NativePage
    @ObservedObject var model: PageModel
    let compact: Bool   // janela estreita

    private var info: PlaylistInfo? { model.playlist }
    /// "Ver mais tarde" e "Vídeos de que gostei" ficam com o nome que têm no resto da app
    private var own: Bool { page.playlistId == "WL" || page.playlistId == "LL" }
    private var title: String { own ? page.title : info?.title ?? page.title }
    private var covers: [URL] {
        if let c = info?.covers, !c.isEmpty { return c }
        return model.videos.first?.thumbnailURLs ?? []
    }

    var body: some View {
        HStack(alignment: compact ? .top : .center, spacing: compact ? 20 : 32) {
            Color.clear
                .frame(width: compact ? 200 : 336, height: compact ? 112.5 : 189)
                .overlay { RemoteImage(urls: covers, maxPixel: 720).id(covers.first) }
                .clipShape(.rect(cornerRadius: compact ? 12 : 16))
                .overlay(RoundedRectangle(cornerRadius: compact ? 12 : 16).strokeBorder(.primary.opacity(0.08)))
                .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.system(size: compact ? 24 : 32, weight: .bold))
                    .tracking(compact ? -0.4 : -0.7)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 6) {
                    if !own, let info, !info.owner.isEmpty { owner(info) }
                    if let facts = info?.facts, !facts.isEmpty {
                        Text(facts.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let about = info?.about, !about.isEmpty {
                        Text(about).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(2)
                            .frame(maxWidth: 560, alignment: .leading)
                            .help(about)
                    }
                }
                buttons.padding(.top, 6)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 40)
        .padding(.bottom, 8)
    }

    @ViewBuilder private func owner(_ info: PlaylistInfo) -> some View {
        let label = HStack(spacing: 8) {
            if let a = info.ownerAvatar { ChannelAvatar(url: a, name: info.owner, size: AvatarSize.row) }
            Text(info.owner).font(.system(size: 14, weight: .medium)).lineLimit(1)
        }
        if let path = info.ownerPath {
            Button { browser.openChannel(path) } label: { label.contentShape(Rectangle()) }
                .buttonStyle(CardPressStyle())
                .pointerStyle(.link)
                .help("Ver o canal")
        } else { label }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Group {
                Button { browser.playList(model.listVideos, title: title, listId: page.playlistId, shuffle: false) } label: {
                    Label("Reproduzir tudo", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                Button { browser.playList(model.listVideos, title: title, listId: page.playlistId, shuffle: true) } label: {
                    Label("Baralhar", systemImage: "shuffle")
                }
                .buttonStyle(.bordered)
            }
            .buttonBorderShape(.capsule)
            .disabled(model.listVideos.isEmpty)
            Button { browser.openWebPath("/playlist?list=" + (page.playlistId ?? "")) } label: { Image(systemName: "arrow.up.right.square") }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .help("Abrir a playlist no site do YouTube")
                .accessibilityLabel("Abrir a playlist no site do YouTube")
        }
        .controlSize(.large)
        .lineLimit(1)
        .fixedSize()
    }
}

/// Uma linha da playlist: número, miniatura, título e canal
struct PlaylistRow: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    let number: Int
    let play: () -> Void
    @StateObject private var hover = HoverState()
    private var selected: Bool { browser.keySelection == video.id }
    private var picking: Bool { browser.selection != nil && browser.canSelectVideos }
    private var picked: Bool { picking && browser.selection?.contains(video.id) == true }

    var body: some View {
        Button { browser.cardClicked(video, open: play) } label: {
            HStack(spacing: 16) {
                ZStack {
                    if picking {   // o número dá lugar à marca
                        Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(picked ? Color.accentColor : .secondary)
                    } else {
                        Text("\(number)").monospacedDigit().opacity(hover.on ? 0 : 1)
                        Image(systemName: "play.fill").opacity(hover.on ? 1 : 0)
                    }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(hover.on ? .primary : .secondary)
                .frame(width: 32)
                .accessibilityHidden(true)
                Color.clear
                    .frame(width: 160, height: 90)
                    .overlay { RemoteImage(urls: video.thumbnailURLs, maxPixel: 320) }
                    .overlay(alignment: .bottomTrailing) { if let b = video.badge { ThumbBadge(text: b, small: true) } }
                    .overlay(alignment: .bottom) { ThumbProgress(video: video, small: true) }
                    .clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 5) {
                    Text(video.title)
                        .font(.system(size: 15, weight: .semibold))
                        .lineSpacing(1.5)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    VStack(alignment: .leading, spacing: 2) {
                        if !video.channel.isEmpty {
                            Text(video.channel).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1).modifier(OpensChannel(video: video))
                        }
                        if !video.meta.isEmpty {
                            Text(HomeFeed.cardStats(video.meta)).accessibilityLabel(video.meta)
                                .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 8)
                VideoMoreButton(video: video, visible: hover.on)
                    .opacity(picking ? 0 : 1).allowsHitTesting(!picking)
            }
            .padding(.vertical, 8)
            .padding(.trailing, 12)
            .background(picked ? Color.accentColor.opacity(0.16) : .primary.opacity(hover.on ? 0.06 : 0), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: selected ? 3 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .accessibilityAddTraits(picked ? .isSelected : [])
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .contextMenu { VideoMenuItems(video: video) }
        .help(video.title)
    }
}

/// Linhas cinzentas enquanto a playlist carrega
struct PlaylistPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(0..<6, id: \.self) { _ in
                HStack(spacing: 16) {
                    Color.clear.frame(width: 32, height: 1)
                    RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(0.06)).frame(width: 160, height: 90)
                    VStack(alignment: .leading, spacing: 10) {
                        RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: 260, height: 15)
                        RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.04)).frame(width: 140, height: 13)
                    }
                }
            }
        }
        .shimmer()
        .padding(.horizontal, 28)
    }
}

/// Ordenar, filtrar por duração, esconder os vistos e (em "Ver mais tarde") tirá-los da lista
struct PlaylistFilterBar: View {
    @EnvironmentObject var browser: Browser
    let page: NativePage
    @ObservedObject var model: PageModel
    private var filter: PlaylistFilter { model.listFilter }
    private func set(_ change: (inout PlaylistFilter) -> Void) {
        var f = filter; change(&f)
        model.setListFilter(f, store: browser.webView.configuration.websiteDataStore)
    }

    var body: some View {
        ArrowStrip {
                SelectButton()
                menu(filter.order == .list ? L("Ordenar") : filter.order.title, symbol: "arrow.up.arrow.down", on: filter.order != .list) {
                    ForEach(PlaylistFilter.Order.allCases, id: \.self) { o in item(o.title, on: filter.order == o) { set { $0.order = o } } }
                }
                menu(filter.length == .any ? L("Duração") : filter.length.title, symbol: "timer", on: filter.length != .any) {
                    ForEach(PlaylistFilter.Length.allCases, id: \.self) { l in item(l.title, on: filter.length == l) { set { $0.length = l } } }
                }
                FilterChip(title: L("Esconder vistos"), on: filter.unwatched) { set { $0.unwatched.toggle() } }
                    .help("Esconde os vídeos que já viste até ao fim")
                if !filter.isDefault {
                    Button(L("Limpar filtros")) { set { $0 = PlaylistFilter() } }
                        .buttonStyle(.borderless).font(.system(size: 13)).padding(.leading, 4)
                    if !model.loadingAll, model.listVideos.count != model.videos.count {
                        Text(L("%@ de %@", "\(model.listVideos.count)", "\(model.videos.count)"))
                            .font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                if page.playlistId == "WL" {
                    Divider().frame(height: 18).padding(.horizontal, 4)
                    Button { browser.askRemoveWatched() } label: { Label("Tirar os vistos…", systemImage: "eye.slash") }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                        .disabled(model.loadingAll || browser.removingWatched)
                        .help("Tira de «Ver mais tarde» os vídeos que já viste até ao fim. Pede confirmação.")
                }
                if browser.removingWatched || model.loadingAll {
                    ProgressView().controlSize(.small).padding(.leading, 4)
                    Text(browser.removingWatched ? L("A tirar os vistos…") : L("A ler a playlist toda… %@", "\(model.videos.count)"))
                        .font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
                }
        }
    }

    private func menu<C: View>(_ title: String, symbol: String, on: Bool, @ViewBuilder _ items: () -> C) -> some View {
        Menu(content: items) { Label(title, systemImage: symbol) }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(on ? .accentColor : nil)
            .fixedSize()
    }

    private func item(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { if on { Label(title, systemImage: "checkmark") } else { Text(title) } }
    }
}
