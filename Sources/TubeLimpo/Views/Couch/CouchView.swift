import SwiftUI

/// Modo sofá: os vídeos do Início numa grelha grande, para usar ao longe com as setas, Enter e Esc.
/// Sempre escuro, como o ecrã inteiro de um vídeo: numa sala às escuras o tema claro encandeava.
struct CouchView: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var home: HomeModel

    var body: some View {
        GeometryReader { geo in
            let rows = browser.couchRows
            let k = CouchLayout.scale(geo.size.width)
            let current = browser.couchFocus.video(in: rows)
            ZStack(alignment: .topLeading) {
                CouchBackdrop(video: current)
                if rows.isEmpty {
                    empty(k)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        if let v = current { header(v, k, geo.size) }
                        list(rows, k, geo.size)
                    }
                }
            }
            .onChange(of: geo.size.width, initial: true) { browser.couchColumns = CouchLayout.columns(geo.size.width) }
            .overlay { corner(k) }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .background(Color.black.ignoresSafeArea())
    }

    /// Hora e sair, no canto: alinhados com a margem da grelha e sem contar com a barra da janela, que aqui está escondida
    private func corner(_ k: CGFloat) -> some View {
        HStack(spacing: 16 * k) {
            TimelineView(.everyMinute) { t in   // em ecrã inteiro não há relógio na barra do Mac
                Text(t.date, format: .dateTime.hour().minute())
                    .font(.system(size: 20 * k, weight: .semibold).monospacedDigit())
                    .shadow(color: .black.opacity(0.6), radius: 6)
            }
            Button { browser.leaveCouch() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14 * k, weight: .semibold))
                    .frame(width: 24 * k, height: 24 * k)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .help("Sair do modo sofá (Esc)")
            .accessibilityLabel("Sair do modo sofá (Esc)")
        }
        .padding(.top, 24 * k)
        .padding(.trailing, CouchLayout.margin * k)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .ignoresSafeArea(edges: .top)
    }

    private func header(_ v: Video, _ k: CGFloat, _ size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 8 * k) {
            Spacer(minLength: 0)
            Text(v.title)
                .font(.system(size: 34 * k, weight: .bold))
                .lineLimit(2)
            Text([v.channel, v.meta, left(v)].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.system(size: 20 * k))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
        .frame(width: size.width * 0.6, height: size.height * 0.26, alignment: .bottomLeading)
        .padding(.leading, 56 * k)
        .padding(.bottom, 28 * k)
        .accessibilityHidden(true)   // o cartão escolhido já diz o mesmo
    }

    /// Quanto falta de um vídeo deixado a meio
    private func left(_ v: Video) -> String {
        guard let m = ResumeStore.minutesLeft(v.id) else { return "" }
        return m == 1 ? L("falta 1 min") : L("faltam %lld min", m)
    }

    private func list(_ rows: [CouchRow], _ k: CGFloat, _ size: CGSize) -> some View {
        let r = browser.couchFocus.row(in: rows)
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 8 * k) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                        CouchRowView(row: row, index: i, active: i == r, column: browser.couchFocus.column(of: row),
                                     width: CouchLayout.card(size.width), k: k) { c in
                            browser.couchFocus.select(row: i, column: c, in: rows)
                            browser.couchOpen(row.videos[c])
                        }
                        .id(row.id)
                        .onAppear { browser.couchLoadMore(from: i, of: rows.count) }   // a deslizar com o rato
                    }
                    if home.moreLoading {
                        ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(.top, 16 * k)
                    }
                }
                .padding(.bottom, size.height * 0.5)   // a última fila também sobe até ao cimo
            }
            .scrollIndicators(.never)
            .task {   // ao voltar de um vídeo: a lista ainda não mediu as filas de baixo, e à primeira podia ficar no topo
                for _ in 0..<4 {
                    let now = browser.couchRows, i = browser.couchFocus.row(in: now)
                    guard i > 0, now.indices.contains(i) else { return }
                    proxy.scrollTo(now[i].id, anchor: .top)
                    try? await Task.sleep(for: .milliseconds(60))
                }
            }
            .onChange(of: r) { withAnimation(.smooth(duration: 0.35)) { proxy.scrollTo(rows[r].id, anchor: .top) } }
        }
    }

    @ViewBuilder private func empty(_ k: CGFloat) -> some View {
        VStack(spacing: 16 * k) {
            if case .failed(let why) = home.phase {
                Image(systemName: "wifi.exclamationmark").font(.system(size: 44 * k))
                Text(why).font(.system(size: 22 * k))
                Button("Tentar novamente") { browser.showHome(forceRefresh: true) }.controlSize(.extraLarge).buttonStyle(.glass)
            } else if home.phase == .loaded {
                Text("Ainda não há vídeos para mostrar").font(.system(size: 22 * k))
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct CouchRowView: View {
    let row: CouchRow
    let index: Int
    let active: Bool
    let column: Int
    let width: CGFloat
    let k: CGFloat
    let open: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !row.title.isEmpty {
                Text(row.title)
                    .font(.system(size: 22 * k, weight: .semibold))
                    .foregroundStyle(.white.opacity(active ? 1 : 0.6))
                    .padding(.leading, CouchLayout.margin * k)
            }
            if row.grid {   // cabe toda no ecrã: não desliza para o lado
                HStack(alignment: .top, spacing: CouchLayout.gap * k) { cards }
                    .padding(.horizontal, CouchLayout.margin * k)
                    .frame(height: height, alignment: .top)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: CouchLayout.gap * k) { cards }
                            .padding(.horizontal, CouchLayout.margin * k)
                    }
                    .scrollIndicators(.never)
                    .frame(height: height)   // altura fixa: sem ela a fila entra em ciclo de layout
                    .onAppear { show(proxy) }
                    .onChange(of: column) { withAnimation(.smooth(duration: 0.3)) { show(proxy) } }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.title)
    }

    private var height: CGFloat { width * 9 / 16 + 66 * k }

    private var cards: some View {
        ForEach(Array(row.videos.enumerated()), id: \.element.id) { c, v in
            CouchCard(video: v, on: active && c == column, width: width, k: k) { open(c) }
                .id(v.id)
        }
    }

    private func show(_ proxy: ScrollViewProxy) {
        guard row.videos.indices.contains(column) else { return }
        proxy.scrollTo(row.videos[column].id, anchor: .center)
    }
}

private struct CouchCard: View {
    let video: Video
    let on: Bool
    let width: CGFloat
    let k: CGFloat
    let open: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        let h = width * 9 / 16
        Button(action: open) {
            VStack(alignment: .leading, spacing: 14 * k) {
                RemoteImage(urls: video.thumbnailURLs, maxPixel: Int(width * 2))
                    .frame(width: width, height: h)
                    .overlay(alignment: .bottomTrailing) { if let b = video.badge { ThumbBadge(text: b) } }
                    .overlay(alignment: .bottom) { ThumbProgress(video: video) }
                    .clipShape(.rect(cornerRadius: 14 * k))
                    .overlay { RoundedRectangle(cornerRadius: 14 * k).strokeBorder(.white.opacity(on ? 1 : 0.5), lineWidth: on ? 4 * k : hover.on ? 2 * k : 0) }
                    .shadow(color: .black.opacity(on ? 0.6 : 0), radius: 20 * k, y: 10 * k)
                    .scaleEffect(on ? 1.06 : 1)
                Text(video.title)
                    .font(.system(size: 16 * k, weight: .medium))
                    .foregroundStyle(.white.opacity(on ? 1 : 0.65))
                    .lineLimit(1)
                    .frame(width: width, alignment: .leading)
            }
            .padding(.top, 20 * k)   // espaço para o cartão escolhido crescer
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
        .animation(.smooth(duration: 0.2), value: on)
        .animation(.smooth(duration: 0.15), value: hover.on)
        .accessibilityLabel(video.title + ", " + video.channel)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A miniatura do vídeo escolhido em grande, a desaparecer para a esquerda e para baixo
private struct CouchBackdrop: View {
    let video: Video?

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topTrailing) {
                Color.black
                if let video {
                    RemoteImage(urls: video.thumbnailURLs, maxPixel: 1280)
                        .frame(width: g.size.width * 0.7, height: g.size.width * 0.7 * 9 / 16)
                        .clipped()
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.6)],
                                             startPoint: .leading, endPoint: .trailing))
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.35), .init(color: .clear, location: 0.95)],
                                             startPoint: .top, endPoint: .bottom))
                        .opacity(0.6)
                        .id(video.id)
                        .transition(.opacity)
                }
            }
        }
        .animation(.smooth(duration: 0.4), value: video?.id)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
