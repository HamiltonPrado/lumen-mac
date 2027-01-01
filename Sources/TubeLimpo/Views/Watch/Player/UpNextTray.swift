import SwiftUI

/// "A seguir" sem sair do ecrã inteiro (tecla N): uma fila de vídeos que sobe por cima da barra de controlos.
/// ← → escolhem, Enter abre e Esc fecha (ver Browser+Keyboard).
struct UpNextTray: View {
    @EnvironmentObject var browser: Browser

    @Environment(\.playerScale) private var k

    var body: some View {
        let videos = browser.trayVideos
        let width = 208 * k
        let edge: CGFloat = browser.couchMode ? 32 * k : 24
        VStack(alignment: .leading, spacing: 4) {
            Text("A seguir")
                .font(.system(size: 17 * k, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, edge)
                .accessibilityAddTraits(.isHeader)
            ArrowScrollRow(count: videos.count, spacing: 16, horizontalPadding: edge, verticalPadding: 8, arrowBottomPadding: 56 * k,
                           selected: browser.trayChoice) { i in
                if videos.indices.contains(i) {
                    TrayCard(video: videos[i], width: width, chosen: browser.trayChoice == i) { browser.openFromTray(i) }
                }
            }
            .frame(height: width * 9 / 16 + 76 * k)   // altura fixa: sem ela a fila entra em ciclo de layout
        }
        .padding(.horizontal, browser.couchMode ? -edge : 0)   // a fila vai até à borda do ecrã
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("A seguir")
    }
}

private struct TrayCard: View {
    let video: Video
    let width: CGFloat
    let chosen: Bool
    let open: () -> Void
    @StateObject private var hover = HoverState()
    @Environment(\.playerScale) private var k

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .frame(width: width, height: width * 9 / 16)
                    .overlay { RemoteImage(urls: video.thumbnailURLs, maxPixel: Int(width * 2)) }
                    .overlay(alignment: .bottomTrailing) { if let b = video.badge { ThumbBadge(text: b, small: k == 1).padding(6) } }
                    .overlay(alignment: .bottom) { ThumbProgress(video: video, small: true) }
                    .clipShape(.rect(cornerRadius: 10 * k))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10 * k)
                            // no sofá o rato parado não pode parecer a escolha das setas
                            .strokeBorder(.white.opacity(chosen ? 1 : hover.on ? 0.6 : 0.15), lineWidth: chosen ? 3 * k : hover.on && k == 1 ? 3 : 1)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(video.title)
                        .font(.system(size: 13 * k, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(video.channel)
                        .font(.system(size: 12 * k))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
            }
            .frame(width: width, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .contextMenu { VideoMenuItems(video: video) }
        .help(video.title)
        .accessibilityLabel("\(video.title), \(video.channel)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
