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

    private var fraction: Double { saved.duration > 0 ? min(1, max(0, saved.time / saved.duration)) : 0 }

    var body: some View {
        HStack(spacing: 14) {
            // miniatura com o progresso por cima (igual aos cartões: barra branca dentro da imagem)
            let w: CGFloat = 104, h: CGFloat = 58, barW = w - 16
            RemoteImage(urls: saved.video.thumbnailURLs, maxPixel: 220)
                .frame(width: w, height: h)
                .overlay(alignment: .bottom) {
                    if saved.duration > 0 {
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.35))
                            Capsule().fill(.white).frame(width: max(4, barW * fraction))
                        }
                        .frame(width: barW, height: 4)
                        .shadow(color: .black.opacity(0.4), radius: 2)
                        .padding(.bottom, 6)
                    }
                }
                .clipShape(.rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                Text(saved.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .monospacedDigit()
            }
            .frame(maxWidth: 320, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)   // sem espaço vazio até ao botão

            Button {
                browser.resumeLastSession()
            } label: {
                Label("Continuar", systemImage: "play.fill")
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)

            Button { browser.dismissContinueOffer() } label: {
                BarCloseIcon()
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Esquecer")
            .accessibilityLabel("Esquecer este vídeo")
        }
        .floatingBar()
    }

    /// "Paraste em 11:28 · faltam 4 min" — um só tempo de cada tipo, sem repetir no botão
    private var detail: String {
        let at = L("Paraste em %@", PlayerState.clock(saved.time))
        guard saved.duration > 0 else { return at }
        let m = max(1, Int(((saved.duration - saved.time) / 60).rounded()))
        var s = at + " · " + (m <= 1 ? L("falta 1 min") : L("faltam %lld min", m))
        // o Mix / a playlist e a fila continuam depois deste vídeo
        let rest = saved.listRemaining + browser.userQueue.count
        if rest > 0 { s += " · " + (saved.list?.isMix == true ? L("o Mix continua") : L("mais %lld na fila", rest)) }
        return s
    }
}

/// No passo do login que pede chave de segurança ou passkey: explica que no Lumen não dá e o que fazer.
struct SecurityKeyHint: View {
    @EnvironmentObject var browser: Browser

    var body: some View {
        if Browser.isSecurityKeyChallenge(browser.url), !browser.keyHintDismissed, !browser.nativeVisible {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "key.slash").font(.system(size: 20)).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Chaves de segurança e passkeys não funcionam no Lumen").font(.system(size: 13, weight: .semibold))
                    Text("Carrega em «Tentar de outra forma» e escolhe o aviso no telemóvel, um código ou SMS. Só tens de o fazer uma vez: a sessão fica guardada.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 420, alignment: .leading)
                Button { browser.keyHintDismissed = true } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Fechar")
                    .accessibilityLabel("Fechar")
            }
            .padding(12).padding(.horizontal, 4)
            .background(.thickMaterial, in: .rect(cornerRadius: 16))
            .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .combine)
        }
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

/// ✕ das barras de baixo ("Continuar a ver" e fila)
struct BarCloseIcon: View {
    var body: some View {
        Image(systemName: "xmark")
            .font(.system(size: 11, weight: .bold))
            .frame(width: 24, height: 24)
            .background(.primary.opacity(0.08), in: Circle())
    }
}

extension View {
    /// Barra flutuante em baixo. Fundo opaco: por cima das miniaturas, o vidro deixava o texto ilegível.
    func floatingBar() -> some View {
        padding(8)
            .padding(.trailing, 6)
            .background(.thickMaterial, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
            .accessibilityElement(children: .contain)
    }
}
