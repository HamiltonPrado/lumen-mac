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
            .onChange(of: rows.map { $0.videos.map(\.id) }) { browser.couchFocus.follow(browser.couchRows) }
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
        VStack(alignment: .leading, spacing: 14 * k) {
            Spacer(minLength: 0)
            Text(v.title)
                .font(.system(size: 38 * k, weight: .bold))
                .lineLimit(2)
                .shadow(color: .black.opacity(0.5), radius: 12 * k)
            HStack(spacing: 12 * k) {
                if let a = v.avatar {
                    RemoteImage(urls: [a], maxPixel: 96)
                        .frame(width: 32 * k, height: 32 * k)
                        .clipShape(.circle)
                }
                Text(v.channel).fontWeight(.semibold)
                Text(v.meta).foregroundStyle(.white.opacity(0.7))
                if let f = v.progress ?? ResumeStore.fraction(v.id), f > 0.01, f < 0.98 {   // a mesma conta da barra do cartão
                    Capsule().fill(.white.opacity(0.25))
                        .frame(width: 120 * k, height: 5 * k)
                        .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 120 * k * min(1, max(0, f))) }
                    if !left(v).isEmpty { Text(left(v)).foregroundStyle(.white.opacity(0.7)) }
                }
            }
            .font(.system(size: 19 * k))
            .lineLimit(1)
            .frame(height: 32 * k)
        }
        .frame(width: size.width * 0.56, height: size.height * 0.24, alignment: .bottomLeading)
        .padding(.leading, CouchLayout.margin * k)
        .padding(.bottom, 20 * k)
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
            .mask {   // as filas desvanecem-se em cima e em baixo, em vez de serem cortadas a direito
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10 * k)
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(0.15)], startPoint: .top, endPoint: .bottom).frame(height: 56 * k)
                }
                .ignoresSafeArea()
            }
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
                    .padding(.top, 12 * k)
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

    private var height: CGFloat { width * 9 / 16 + 82 * k }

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let h = width * 9 / 16, round = 14 * k, gap = 4 * k
        Button(action: open) {
            VStack(alignment: .leading, spacing: 14 * k) {
                RemoteImage(urls: video.thumbnailURLs, maxPixel: Int(width * 2))
                    .frame(width: width, height: h)
                    .overlay { Color.black.opacity(on || hover.on ? 0 : 0.22) }   // os outros recuam: ao longe vê-se logo qual é o escolhido
                    .overlay(alignment: .bottomTrailing) {
                        if let b = video.badge { ThumbBadge(text: b).scaleEffect(max(1, k), anchor: .bottomTrailing) }
                    }
                    .overlay(alignment: .bottom) { ThumbProgress(video: video) }
                    .clipShape(.rect(cornerRadius: round))
                    .overlay {   // o contorno fica por fora, com folga, para não tapar a imagem
                        RoundedRectangle(cornerRadius: round + gap)
                            .strokeBorder(.white, lineWidth: 3 * k)
                            .padding(-gap - 3 * k)
                            .opacity(on ? 1 : 0)
                    }
                    .shadow(color: .black.opacity(on ? 0.7 : 0), radius: 24 * k, y: 12 * k)
                    .scaleEffect(on && !reduceMotion ? 1.05 : 1)
                Text(video.title)
                    .font(.system(size: 16 * k, weight: on ? .semibold : .medium))
                    .foregroundStyle(.white.opacity(on ? 1 : 0.7))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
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

/// As cores do vídeo, desfocadas, no ecrã todo
private struct CouchGlow: View {
    let video: Video
    let size: CGSize
    @StateObject private var soft = SoftImage()

    var body: some View {
        ZStack {
            if let img = soft.image {
                Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .opacity(0.38)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .task { await soft.load(video, sigma: 8) }
    }
}

/// O vídeo escolhido pinta o ecrã todo (desfocado) e aparece nítido à direita.
/// Espera que as setas parem: a saltar depressa de cartão em cartão, o fundo a piscar cansava.
private struct CouchBackdrop: View {
    let video: Video?
    @StateObject private var settled = Settled()

    @MainActor private final class Settled: ObservableObject { @Published var video: Video? }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width * 0.72
            ZStack(alignment: .topTrailing) {
                Color.black
                if let v = settled.video {
                    ZStack(alignment: .topTrailing) {
                        CouchGlow(video: v, size: g.size)
                        RemoteImage(urls: [v.heroImage] + v.thumbnailURLs, maxPixel: 1600)
                            .frame(width: w, height: w * 9 / 16)
                            .clipped()
                            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.14), location: 0.3),
                                                                 .init(color: .black.opacity(0.4), location: 0.5), .init(color: .black, location: 0.78)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .mask(LinearGradient(stops: [.init(color: .black.opacity(0.1), location: 0), .init(color: .black, location: 0.2),
                                                         .init(color: .black, location: 0.35), .init(color: .clear, location: 0.9)],
                                                 startPoint: .top, endPoint: .bottom))
                            .opacity(0.7)
                    }
                    .id(v.id)
                    .transition(.opacity)
                }
                // em baixo mais escuro, para os títulos se lerem sobre qualquer cor
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            }
        }
        .animation(.smooth(duration: 0.5), value: settled.video?.id)
        .task(id: video?.id) {
            if settled.video != nil { try? await Task.sleep(for: .milliseconds(220)) }
            if !Task.isCancelled { settled.video = video }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
