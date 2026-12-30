import AppKit
import ImageIO
import SwiftUI

/// Carrega imagens reduzidas ao tamanho em que são mostradas (ImageIO), com cache limitada.
/// Evita descodificar miniaturas de 1280×720 para mostrar a 300 pt — poupa centenas de MB.
@MainActor
final class ImageLoader {
    static let shared = ImageLoader()
    private let cache = NSCache<NSString, NSImage>()
    private var inflight: [NSString: Task<NSImage?, Never>] = [:]

    private init() {
        cache.totalCostLimit = 48 * 1024 * 1024 // ~48 MB de bitmaps descodificados
        URLCache.shared.memoryCapacity = 8 * 1024 * 1024
        URLCache.shared.diskCapacity = 200 * 1024 * 1024
    }

    func cached(_ url: URL, maxPixel: Int) -> NSImage? {
        cache.object(forKey: "\(url.absoluteString)#\(maxPixel)" as NSString)
    }

    /// A imagem que um cartão está a mostrar (a primeira que existir)
    func firstCached(_ urls: [URL], maxPixel: Int) -> NSImage? {
        let px = Self.pixels(maxPixel)
        return urls.lazy.compactMap { self.cached($0, maxPixel: px) }.first
    }

    /// Baixo consumo: imagens com 60% da resolução (menos rede e menos memória; quase não se nota)
    static func pixels(_ requested: Int) -> Int {
        ProcessInfo.processInfo.isLowPowerModeEnabled ? max(64, requested * 3 / 5) : requested
    }

    func image(_ url: URL, maxPixel: Int) async -> NSImage? {
        let key = "\(url.absoluteString)#\(maxPixel)" as NSString
        if let img = cache.object(forKey: key) { return img }
        if let t = inflight[key] { return await t.value }
        let task = Task<NSImage?, Never> {
            // até 3 tentativas: o servidor de fotos do YouTube às vezes recusa (429) ou corta quando
            // uma página pede dezenas de imagens de uma vez; as repetições não usam a cache
            for attempt in 0..<3 {
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(attempt * 700)) }
                var req = URLRequest(url: url)
                if attempt > 0 { req.cachePolicy = .reloadIgnoringLocalCacheData }
                guard let (data, resp) = try? await URLSession.shared.data(for: req) else { continue }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
                if code == 404 || code == 410 { return nil }   // não existe: não vale a pena repetir
                guard code < 400 else { continue }
                if let img = await Task.detached(priority: .utility, operation: { Self.downsample(data, maxPixel: maxPixel) }).value { return img }
            }
            TestMode.log("IMAGEM falhou \(url.host() ?? "")")
            return nil
        }
        inflight[key] = task
        let img = await task.value
        inflight[key] = nil
        if let img {
            let px = Int(img.size.width * img.size.height * 4)
            cache.setObject(img, forKey: key, cost: px)
        }
        return img
    }

    nonisolated static func downsample(_ data: Data, maxPixel: Int) -> NSImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}

/// Estado de uma imagem remota (sem @State: o SDK atual não traz o plugin da macro).
@MainActor
final class RemoteImageModel: ObservableObject {
    @Published var image: NSImage?
    @Published var failed = false
    private var current: URL?

    func clear() {
        current = nil; image = nil; failed = false
    }

    func load(_ urls: [URL], maxPixel requested: Int) {
        let maxPixel = ImageLoader.pixels(requested)
        guard let first = urls.first else { clear(); return }
        // a mesma imagem: nada a fazer, a não ser que tenha falhado (volta a tentar quando a vista reaparece)
        guard current != first || failed else { return }
        current = first
        if let img = ImageLoader.shared.cached(first, maxPixel: maxPixel) { image = img; failed = false; return }
        image = nil; failed = false
        Task {
            for u in urls {
                if let img = await ImageLoader.shared.image(u, maxPixel: maxPixel) {
                    if current == first { withAnimation(.easeOut(duration: 0.2)) { image = img } }
                    return
                }
            }
            if current == first { failed = true }   // só se ainda for a imagem pedida
        }
    }
}

struct RemoteImage: View {
    let urls: [URL]
    let maxPixel: Int
    @StateObject private var model = RemoteImageModel()

    var body: some View {
        ZStack {
            Rectangle().fill(.primary.opacity(0.06))
            if let img = model.image {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else if model.failed {
                // nenhuma das imagens existe (ex.: vídeo apagado): um ícone discreto em vez de um quadrado vazio
                GeometryReader { g in
                    Image(systemName: "play.rectangle")
                        .font(.system(size: max(12, min(g.size.width, g.size.height) * 0.28), weight: .light))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .accessibilityHidden(true)
            }
        }
        .onAppear { model.load(urls, maxPixel: maxPixel) }
        .onChange(of: urls) { model.load(urls, maxPixel: maxPixel) }
    }
}
