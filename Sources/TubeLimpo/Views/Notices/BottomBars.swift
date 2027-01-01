import SwiftUI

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

/// "A tua fila" no fundo do Início: vídeos à espera e nada a tocar.
struct QueueBar: View {
    @EnvironmentObject var browser: Browser

    var body: some View {
        if let next = browser.userQueue.first {
            let n = browser.userQueue.count
            HStack(spacing: 14) {
                RemoteImage(urls: next.thumbnailURLs, maxPixel: 220)
                    .frame(width: 104, height: 58)
                    .clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text(n == 1 ? L("A tua fila · 1 vídeo") : L("A tua fila · %lld vídeos", n))
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(next.title)
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: 320, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)

                Button { browser.playQueue() } label: {
                    Label("Tocar", systemImage: "play.fill").padding(.horizontal, 4)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)

                Button("Limpar") { browser.clearQueue() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 12))
                    .help("Esvaziar a fila")

                Button { withAnimation(.smooth(duration: 0.25)) { browser.queueBarHidden = true } } label: {
                    BarCloseIcon()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Esconder (a fila fica guardada)")
                .accessibilityLabel("Esconder a fila")
            }
            .floatingBar()
        }
    }
}
