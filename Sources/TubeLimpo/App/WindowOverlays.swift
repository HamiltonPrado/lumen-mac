import AppKit
import SwiftUI

// MARK: - Barra de carregamento

struct LoadingBar: View {
    let progress: Double
    let isLoading: Bool

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(Color.accentColor)
                .frame(width: geo.size.width * max(progress, 0.08))
        }
        .frame(height: 2)
        .opacity(isLoading ? 1 : 0)
        .animation(.smooth(duration: 0.3), value: progress)
        .animation(.easeOut(duration: 0.35), value: isLoading)
        .allowsHitTesting(false)
    }
}

/// "Continuar: título · 12:34" no fundo do Início, depois de a app fechar a meio de um vídeo.
struct ContinueBar: View {
    @EnvironmentObject var browser: Browser
    let saved: LastSession.Saved

    var body: some View {
        HStack(spacing: 12) {
            // miniatura com o progresso por baixo: vê-se logo quanto já se viu
            RemoteImage(urls: saved.video.thumbnailURLs, maxPixel: 200)
                .frame(width: 96, height: 54)
                .overlay(alignment: .bottom) {
                    if saved.duration > 0 {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(.white.opacity(0.3))
                                Rectangle().fill(Color.red).frame(width: g.size.width * min(1, saved.time / saved.duration))
                            }
                        }
                        .frame(height: 3)
                    }
                }
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(remaining).font(.system(size: 12)).foregroundStyle(.secondary)
                Text(saved.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            .frame(maxWidth: 360, alignment: .leading)
            Button {
                browser.resumeLastSession()
            } label: {
                Label("Continuar · \(PlayerState.clock(saved.time))", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            Button { browser.dismissContinueOffer() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Esquecer")
                .accessibilityLabel("Esquecer este vídeo")
        }
        .padding(8)
        .padding(.trailing, 8)
        // fundo opaco: por cima das miniaturas, o vidro deixava o texto ilegível
        .background(.thickMaterial, in: .capsule)
        .overlay(Capsule().stroke(.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
    }

    /// "Continuar a ver · faltam 12 min"
    private var remaining: String {
        guard saved.duration > 0 else { return L("Continuar a ver") }
        let m = Int(((saved.duration - saved.time) / 60).rounded(.up))
        return L("Continuar a ver") + " · " + (m <= 1 ? L("falta 1 min") : L("faltam %lld min", m))
    }
}

/// "Lumen 3.2 disponível": aparece por cima, no Início, quando há versão nova no GitHub.
struct UpdateBanner: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var checker: UpdateChecker

    var body: some View {
        if let r = checker.available, browser.showingHome {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.app.fill").font(.system(size: 20)).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lumen \(r.version) disponível").font(.system(size: 13, weight: .semibold))
                    Text("Tens a \(checker.current)").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                if let step = checker.installing {
                    ProgressView().controlSize(.small)
                    Text(step).font(.system(size: 12)).foregroundStyle(.secondary)
                } else {
                    Button("Novidades") { NSWorkspace.shared.open(r.url) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    Button(r.dmg == nil ? "Descarregar" : "Atualizar") { checker.install() }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                        .help("Descarrega a versão nova, troca a app e reabre-a")
                }
                Button { checker.skip() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Ignorar esta versão")
                    .accessibilityLabel("Ignorar esta versão")
            }
            .padding(10).padding(.horizontal, 6)
            .background(.thickMaterial, in: .capsule)
            .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
