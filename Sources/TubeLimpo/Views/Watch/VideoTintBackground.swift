import AppKit
import SwiftUI

@MainActor
private final class TintModel: ObservableObject {
    @Published var tint: VideoTint?
    private var id: String?

    func load(_ video: Video?) {
        guard video?.id != id else { return }
        id = video?.id
        guard let video else { tint = nil; return }
        Task {
            // a mqdefault é pequena e não tem faixas pretas; as outras são só para o caso de ela faltar
            for url in [URL(string: "https://i.ytimg.com/vi/\(video.id)/mqdefault.jpg")].compactMap({ $0 }) + video.thumbnailURLs {
                guard let img = await ImageLoader.shared.image(url, maxPixel: 64) else { continue }
                guard id == video.id else { return }   // entretanto mudou de vídeo
                let new = img.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(VideoTint.init)
                TestMode.log("TINT \(new.map { "cor=\(Int($0.hue * 360)) saturação=\(Int($0.saturation * 100))" } ?? "sem cor")")
                withAnimation(.smooth(duration: 0.8)) { tint = new }
                return
            }
            if id == video.id { withAnimation(.smooth(duration: 0.8)) { tint = nil } }
        }
    }
}

/// Tom suave da miniatura por trás da página do vídeo; desvanece até ao fundo normal, onde está o texto.
struct VideoTintBackground: View {
    /// nil: sem cor (outra página, ecrã inteiro, Shorts)
    let video: Video?
    @AppStorage(Pref.videoTint, store: TestMode.defaults) private var on = true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @StateObject private var model = TintModel()
    private var shown: Video? { on && contrast == .standard ? video : nil }

    var body: some View {
        ZStack {
            if let t = model.tint, shown != nil {
                let color = scheme == .dark
                    ? Color(hue: t.hue, saturation: min(0.7, t.saturation), brightness: 0.29)
                    : Color(hue: t.hue, saturation: min(0.17, t.saturation * 0.3), brightness: 0.97)
                LinearGradient(stops: [
                    .init(color: color, location: 0),
                    .init(color: color.opacity(0.72), location: 0.3),
                    .init(color: color.opacity(0.28), location: 0.65),
                    .init(color: color.opacity(0), location: 1),
                ], startPoint: .top, endPoint: .bottom)
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.3), value: shown == nil)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { model.load(shown) }
        .onChange(of: shown?.id) { model.load(shown) }
    }
}
