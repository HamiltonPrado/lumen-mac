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

/// Aviso no topo da janela enquanto não há rede
struct OfflineBanner: View {
    let watching: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash").foregroundStyle(.orange)
            Text(watching ? "Sem Internet · o vídeo continua quando ela voltar" : "Sem ligação à Internet")
        }
        .font(.system(size: 13, weight: .semibold))
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

/// "Chegaste ao limite de hoje": o vídeo pára, mas continuar está a um clique
struct LimitNotice: View {
    @ObservedObject private var stats = WatchStats.shared
    @EnvironmentObject var browser: Browser

    var body: some View {
        ZStack {
            if stats.limitReached {
                HStack(spacing: 12) {
                    Image(systemName: "hourglass").font(.system(size: 20)).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Chegaste ao limite de hoje").font(.system(size: 13, weight: .semibold))
                        Text(L("Viste %@", WatchStats.text(stats.shown.seconds(on: Date()))))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Button("Mais 15 min") { resume(15 * 60) }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    Button("Ignorar hoje") { resume(nil) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    Button { stats.dismissLimit() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                        .help("Fechar")
                        .accessibilityLabel("Fechar")
                }
                .fixedSize()
                .padding(10).padding(.horizontal, 6)
                .background(.thickMaterial, in: .capsule)
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityElement(children: .contain)
            }
        }
        .animation(.smooth(duration: 0.25), value: stats.limitReached)
    }

    private func resume(_ more: Double?) {
        stats.moreTime(more)
        if browser.isCastingYouTube ? browser.tv.state.paused : browser.lightVideo != nil && browser.player.paused { browser.togglePlay() }
    }
}
