import SwiftUI

/// A letra no modo música: o verso atual em destaque; clicar num verso salta para lá.
struct LyricsView: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    let video: Video
    @StateObject private var model = LyricsModel()
    @StateObject private var follow = LyricsFollow()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch model.phase {
            case .loading: ProgressView().controlSize(.small)
            case .none: Text("Sem letra para esta música").foregroundStyle(.secondary)
            case .failed: Text("Não foi possível carregar a letra.").foregroundStyle(.secondary)
            case .ready(let l): list(l)
            }
        }
        .font(.system(size: 15))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(video.id)|\(video.title)|\(player.duration > 0)") { await model.load(video, duration: player.duration) }
    }

    private func list(_ l: Lyrics) -> some View {
        // um pouco adiantado: o tempo do leitor chega 4 vezes por segundo
        let now = l.current(at: player.time + 0.25)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(l.lines.indices, id: \.self) { i in
                        let line = l.lines[i]
                        if let t = line.time {
                            Button { follow.pausedUntil = .distantPast; browser.seek(to: t) } label: { verse(line.text, dim: i != now) }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(i == now ? .isSelected : [])
                        } else {
                            verse(line.text, dim: false)
                        }
                    }
                }
                .padding(.vertical, 120)   // o primeiro e o último verso também chegam ao meio
                .padding(.horizontal, 8)
            }
            .scrollIndicators(.never)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.15),
                                         .init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            // a pessoa está a ler mais à frente: não a puxa de volta logo
            .onScrollPhaseChange { _, phase in
                if phase == .interacting || phase == .decelerating { follow.pausedUntil = Date().addingTimeInterval(4) }
            }
            .onAppear { if let now { proxy.scrollTo(now, anchor: .center) } }
            .onChange(of: now) {
                guard let now, Date() >= follow.pausedUntil else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { proxy.scrollTo(now, anchor: .center) }
            }
        }
        .id(video.id)
    }

    private func verse(_ text: String, dim: Bool) -> some View {
        Text(text)
            .font(.system(size: 22, weight: .bold))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(dim ? 0.4 : 1)
            .animation(.smooth(duration: 0.25), value: dim)
            .contentShape(Rectangle())
    }
}

@MainActor
private final class LyricsFollow: ObservableObject { var pausedUntil = Date.distantPast }
