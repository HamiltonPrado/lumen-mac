import CoreGraphics

/// A cor que mais se nota numa miniatura, para pintar de leve o fundo da página do vídeo.
struct VideoTint: Equatable {
    var hue: Double         // 0…1
    var saturation: Double  // 0…1

    /// nil quando a imagem é quase toda cinzenta: aí o fundo fica como sempre
    init?(_ image: CGImage) {
        let w = 32, h = 18
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        // 12 famílias de cor; ganha a que tem mais cor viva (a média de tudo dava sempre castanho)
        var sums = [(r: Double, g: Double, b: Double, weight: Double)](repeating: (0, 0, 0, 0), count: 12)
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Double(px[i]) / 255, g = Double(px[i + 1]) / 255, b = Double(px[i + 2]) / 255
            let c = Self.hsv(r, g, b), weight = c.s * c.v
            guard c.s > 0.15, c.v > 0.12 else { continue }
            let k = Int(c.h * 12 + 0.5) % 12
            sums[k].r += r * weight; sums[k].g += g * weight; sums[k].b += b * weight; sums[k].weight += weight
        }
        guard let best = sums.max(by: { $0.weight < $1.weight }), best.weight > Double(w * h) * 0.025 else { return nil }
        let c = Self.hsv(best.r / best.weight, best.g / best.weight, best.b / best.weight)
        hue = c.h; saturation = c.s
    }

    static func hsv(_ r: Double, _ g: Double, _ b: Double) -> (h: Double, s: Double, v: Double) {
        let hi = max(r, g, b), d = hi - min(r, g, b)
        guard d > 0 else { return (0, 0, hi) }
        let h = hi == r ? (g - b) / d : hi == g ? 2 + (b - r) / d : 4 + (r - g) / d
        return ((h / 6 + 1).truncatingRemainder(dividingBy: 1), d / hi, hi)
    }
}
