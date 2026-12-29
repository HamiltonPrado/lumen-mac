import AppKit
import SwiftUI

/// Cor dos botões, seleções e barras. Vazia = a cor de realce do macOS; senão "RRGGBB".
enum AccentChoice {
    /// Amostras das Definições (qualquer outra escolhe-se no seletor de cor)
    static let presets: [(name: String, hex: String)] = [
        ("Azul", "0A84FF"), ("Roxo", "9F5FE0"), ("Rosa", "E8478B"), ("Vermelho", "E5484D"),
        ("Laranja", "D9730D"), ("Verde", "2E9E5B"), ("Grafite", "7C7C84"),
    ]

    static func color(_ hex: String) -> Color? {
        rgb(hex).map { let c = readable($0); return Color(.sRGB, red: c.0, green: c.1, blue: c.2) }
    }

    typealias RGB = (Double, Double, Double)

    static func rgb(_ hex: String) -> RGB? {
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let n = UInt32(hex, radix: 16) else { return nil }
        return (Double(n >> 16 & 255) / 255, Double(n >> 8 & 255) / 255, Double(n & 255) / 255)
    }

    static func hex(_ color: Color) -> String? {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let p = [c.redComponent, c.greenComponent, c.blueComponent].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", p[0], p[1], p[2])
    }

    static func luminance(_ c: RGB) -> Double {
        func f(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(c.0) + 0.7152 * f(c.1) + 0.0722 * f(c.2)
    }

    /// Há texto branco em cima desta cor e ela aparece sobre fundo preto e quase branco: um amarelo claro ou
    /// um azul muito escuro deixavam de se ler. Escurece ou clareia até haver contraste de 3:1 nos dois lados.
    static func readable(_ c: RGB) -> RGB {
        let low = 0.105, high = 0.29
        let l = luminance(c)
        guard l < low || l > high else { return c }
        let to: Double = l > high ? 0 : 1, goal = l > high ? high : low
        func mix(_ k: Double) -> RGB { (c.0 + (to - c.0) * k, c.1 + (to - c.1) * k, c.2 + (to - c.2) * k) }
        var a = 0.0, b = 1.0
        for _ in 0..<20 {
            let m = (a + b) / 2
            if (luminance(mix(m)) > goal) == (l > high) { a = m } else { b = m }
        }
        return mix(b)
    }
}

/// Aplica a cor escolhida a tudo o que está dentro (Color.accentColor e os controlos do sistema)
private struct AppAccent: ViewModifier {
    @AppStorage(Pref.accent, store: TestMode.defaults) private var hex = ""

    func body(content: Content) -> some View {
        let c = AccentChoice.color(TestMode.value("ACCENT") ?? hex)
        content.accentColor(c).tint(c)
    }
}

extension View {
    func appAccent() -> some View { modifier(AppAccent()) }
}
