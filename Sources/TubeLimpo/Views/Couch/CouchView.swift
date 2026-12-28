import SwiftUI

/// Modo sofá: as filas do Início em grande, para usar ao longe com as setas, Enter e Esc.
/// Sempre escuro, como o ecrã inteiro de um vídeo: numa sala às escuras o tema claro encandeava.
struct CouchView: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var home: HomeModel

    var body: some View {
        GeometryReader { geo in
            let rows = browser.couchRows
            let k = min(1.7, max(0.7, geo.size.width / 1440))   // tudo cresce com o ecrã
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
            .overlay(alignment: .topTrailing) {
                Button { browser.leaveCouch() } label: {
                    Label("Sair", systemImage: "xmark").font(.system(size: 13 * k, weight: .semibold)).padding(4 * k)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .help("Sair do modo sofá (Esc)")
                .padding(32 * k)
            }
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .background(Color.black.ignoresSafeArea())
    }

    private func header(_ v: Video, _ k: CGFloat, _ size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 8 * k) {
            Spacer(minLength: 0)
            Text(v.title)
                .font(.system(size: 40 * k, weight: .bold))
                .lineLimit(2)
            Text([v.channel, v.meta].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.system(size: 20 * k))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
        .frame(width: size.width * 0.6, height: size.height * 0.36, alignment: .bottomLeading)
        .padding(.leading, 56 * k)
        .padding(.bottom, 16 * k)
        .accessibilityHidden(true)   // o cartão escolhido já diz o mesmo
    }

    private func list(_ rows: [CouchRow], _ k: CGFloat, _ size: CGSize) -> some View {
        let r = browser.couchFocus.row(in: rows)
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 8 * k) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                        CouchRowView(row: row, index: i, active: i == r, column: browser.couchFocus.column(of: row), k: k) { c in
                            browser.couchFocus.select(row: i, column: c, in: rows)
                            browser.couchOpen(row.videos[c])
                        }
                        .id(row.id)
                    }
                }
                .padding(.bottom, size.height * 0.5)   // a última fila também sobe até ao cimo
            }
            .scrollIndicators(.never)
            .onAppear { proxy.scrollTo(rows[r].id, anchor: .top) }   // ao voltar de um vídeo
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
    let k: CGFloat
    let open: (Int) -> Void

    var body: some View {
        let w = 280 * k, h = w * 9 / 16
        VStack(alignment: .leading, spacing: 0) {
            Text(row.title)
                .font(.system(size: 22 * k, weight: .semibold))
                .foregroundStyle(.white.opacity(active ? 1 : 0.6))
                .padding(.leading, 56 * k)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 28 * k) {
                        ForEach(Array(row.videos.enumerated()), id: \.element.id) { c, v in
                            card(v, on: active && c == column, w: w, h: h) { open(c) }
                                .id(v.id)
                        }
                    }
                    .padding(.horizontal, 56 * k)
                }
                .scrollIndicators(.never)
                .frame(height: h + 92 * k)   // altura fixa: sem ela a fila entra em ciclo de layout
                .onAppear { show(proxy) }
                .onChange(of: column) { withAnimation(.smooth(duration: 0.3)) { show(proxy) } }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.title)
    }

    private func show(_ proxy: ScrollViewProxy) {
        guard row.videos.indices.contains(column) else { return }
        proxy.scrollTo(row.videos[column].id, anchor: .center)
    }

    private func card(_ v: Video, on: Bool, w: CGFloat, h: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14 * k) {
                RemoteImage(urls: v.thumbnailURLs, maxPixel: Int(w * 2))
                    .frame(width: w, height: h)
                    .overlay(alignment: .bottomTrailing) { if let b = v.badge { ThumbBadge(text: b) } }
                    .overlay(alignment: .bottom) { ThumbProgress(video: v) }
                    .clipShape(.rect(cornerRadius: 14 * k))
                    .overlay { RoundedRectangle(cornerRadius: 14 * k).strokeBorder(.white, lineWidth: on ? 4 * k : 0) }
                    .shadow(color: .black.opacity(on ? 0.6 : 0), radius: 20 * k, y: 10 * k)
                    .scaleEffect(on ? 1.06 : 1)
                Text(v.title)
                    .font(.system(size: 16 * k, weight: .medium))
                    .foregroundStyle(.white.opacity(on ? 1 : 0.65))
                    .lineLimit(1)
                    .frame(width: w, alignment: .leading)
            }
            .padding(.top, 20 * k)   // espaço para o cartão escolhido crescer
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.smooth(duration: 0.2), value: on)
        .accessibilityLabel(v.title + ", " + v.channel)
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
