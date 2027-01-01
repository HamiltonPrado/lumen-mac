import SwiftUI

/// A miniatura por cima do leitor até o vídeo começar (em vez de um retângulo preto)
struct VideoPoster: View {
    @ObservedObject var player: PlayerState
    let video: Video?

    var body: some View {
        ZStack {
            if !player.started, let video {
                Color.clear   // preenche sem mudar o tamanho do leitor
                    .overlay {   // a do cartão, enquanto a grande não chega
                        if let f = CardFlight.shared.last, f.id == video.id { Image(nsImage: f.image).resizable().aspectRatio(contentMode: .fill) }
                    }
                    .overlay {
                        RemoteImage(urls: video.thumbnailURLs, maxPixel: 1280)
                            .overlay(.black.opacity(0.25))   // a rodinha tem de se ver numa miniatura clara
                    }
                    .background(.black)
                    .clipped()
                    .id(video.id)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))   // entra logo: a aparecer aos poucos via-se preto
            }
        }
        .animation(.smooth(duration: 0.3), value: player.started)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Capa do modo só áudio: a miniatura desfocada a ocupar tudo e, ao centro, a capa e o título.
struct AudioOnlyCover: View {
    let video: Video
    let playing: Bool

    var body: some View {
        let thumb = video.thumbnailURLs
        GeometryReader { geo in
            ZStack {
                Color.black
                RemoteImage(urls: thumb, maxPixel: 320)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .blur(radius: 40)
                    .opacity(0.55)
                VStack(spacing: 16) {
                    RemoteImage(urls: thumb, maxPixel: 640)
                        .frame(width: min(geo.size.width * 0.42, 420), height: min(geo.size.width * 0.42, 420) * 9 / 16)
                        .clipShape(.rect(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.5), radius: 24, y: 10)
                    HStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: playing)
                        Text("Só áudio")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Estreia ou direto marcado: quando começa e o lembrete
struct UpcomingCard: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject private var reminders = Reminders.shared
    let video: Video
    let start: Date

    var body: some View {
        let on = reminders.has(video.id)
        ZStack {
            Color.black.opacity(0.75)
            VStack(spacing: 8) {
                Text(start > Date() ? L("Começa") : L("Está quase a começar"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Text(Reminders.text(start))
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                if start > Date() || on {
                    Button(on ? L("Cancelar o lembrete") : L("Lembrar-me"), systemImage: on ? "bell.slash" : "bell") {
                        reminders.toggle(video, start: start, browser: browser)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .padding(.top, 8)
                }
            }
            .padding(24)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
    }
}

/// O YouTube não deixa ver este vídeo aqui: o motivo e o que se pode fazer
struct UnplayableCard: View {
    @EnvironmentObject var browser: Browser
    let reason: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.92)   // tapa a mensagem esbatida do próprio YouTube
            VStack(spacing: 12) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text("Este vídeo não pode ser visto aqui")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Text(reason)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(maxWidth: 420)
                HStack(spacing: 10) {
                    Button("Abrir no YouTube", systemImage: "arrow.up.right.square") { browser.openFullPage() }
                    if browser.nextVideo != nil {
                        Button("Seguinte", systemImage: "forward.end.fill") { browser.playNext() }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .padding(.top, 6)
            }
            .padding(24)
        }
        .accessibilityElement(children: .contain)
    }
}
