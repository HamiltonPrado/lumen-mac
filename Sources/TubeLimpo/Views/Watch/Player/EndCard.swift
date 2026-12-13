import AppKit
import SwiftUI

// MARK: - Cartão final "A seguir"

/// No fim do vídeo: o próximo, com contagem de 5 s (ou à escolha, sem reprodução automática).
struct EndCard: View {
    @EnvironmentObject var browser: Browser
    let next: Video
    let countdown: Int?

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                if let c = countdown {
                    ZStack {
                        Circle().stroke(.white.opacity(0.25), lineWidth: 3)
                        Circle()
                            .trim(from: 0, to: CGFloat(5 - c) / 5)
                            .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 1), value: c)
                        Text("\(c)").font(.system(size: 15, weight: .bold).monospacedDigit())
                    }
                    .frame(width: 36, height: 36)
                }
                Text(countdown == nil ? "A seguir" : "A seguir em \(countdown ?? 0) s")
                    .font(.system(size: 15, weight: .semibold))
                    .contentTransition(.numericText(countsDown: true))
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 12) {
                Color.clear
                    .frame(width: 160, height: 90)
                    .overlay { RemoteImage(urls: next.thumbnailURLs, maxPixel: 320) }
                    .overlay(alignment: .bottomTrailing) {
                        if let b = next.badge { ThumbBadge(text: b, small: true) }
                    }
                    .overlay(alignment: .bottom) { ThumbProgress(video: next, small: true) }
                    .clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(next.title)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(3)
                    if !next.channel.isEmpty {
                        Text(next.channel).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Button("Cancelar") { browser.cancelUpcoming() }
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)
                Button { browser.playUpcoming() } label: {
                    Label("Ver agora", systemImage: "play.fill")
                }
                .buttonStyle(PlayButtonStyle())   // branco sólido, como o "Ver" do Início
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(width: 400)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("A seguir: \(next.title)")
    }
}
