import AppKit

// Fundo da janela do instalador (.dmg): claro (o Finder escreve os nomes dos ícones a preto),
// título, seta da app para Aplicações e o lembrete do primeiro arranque.
// Uso: swift tools/dmg-background.swift saida.png escala   (escala 1 = 660×420, 2 = Retina)
// Os ícones ficam centrados em (165, 180) e (495, 180) — as mesmas posições do build-app.sh.

let out = CommandLine.arguments[1]
let k = CGFloat(Double(CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "1") ?? 1)
let W: CGFloat = 660, H: CGFloat = 420
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(W * k), height: Int(H * k), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.scaleBy(x: k, y: k)

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [r / 255, g / 255, b / 255, a])!
}
/// y medido de cima (como no Finder)
func top(_ y: CGFloat) -> CGFloat { H - y }

// 1) fundo: branco para lavanda, com dois brilhos suaves nas cores do ícone
let bg = CGGradient(colorsSpace: cs, colors: [rgba(250, 249, 255), rgba(236, 232, 252)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: H), end: CGPoint(x: W, y: 0), options: [])
func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: CGColor) {
    let g = CGGradient(colorsSpace: cs, colors: [c, c.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(g, startCenter: CGPoint(x: x, y: top(y)), startRadius: 0,
                           endCenter: CGPoint(x: x, y: top(y)), endRadius: r, options: [])
}
glow(150, 330, 260, rgba(122, 92, 255, 0.16))
glow(560, 80, 240, rgba(255, 84, 160, 0.12))

// 2) texto
func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, y: CGFloat, tracking: CGFloat = 0) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .kern: tracking,
    ]
    let a = NSAttributedString(string: s, attributes: attrs)
    let w = a.size().width
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    a.draw(at: NSPoint(x: (W - w) / 2, y: top(y) - size * 0.8))
    NSGraphicsContext.restoreGraphicsState()
}
let ink = NSColor(srgbRed: 0.13, green: 0.11, blue: 0.22, alpha: 1)
text("Lumen", size: 30, weight: .bold, color: ink, y: 26, tracking: -0.6)
text("YouTube nativo e sem anúncios para o teu Mac", size: 13, weight: .regular, color: ink.withAlphaComponent(0.6), y: 64)

// 3) seta da app (x≈165) para Aplicações (x≈495), à altura dos ícones
let accent = rgba(108, 76, 245)
let y0 = top(180)
let x1: CGFloat = 250, x2: CGFloat = 410
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.setLineWidth(5)
ctx.setStrokeColor(accent.copy(alpha: 0.85)!)
ctx.setLineDash(phase: 0, lengths: [2, 12])        // tracejado de pontos
ctx.move(to: CGPoint(x: x1, y: y0))
ctx.addLine(to: CGPoint(x: x2 - 16, y: y0))
ctx.strokePath()
ctx.setLineDash(phase: 0, lengths: [])
ctx.setLineWidth(6)
ctx.move(to: CGPoint(x: x2 - 26, y: y0 + 18))      // ponta
ctx.addLine(to: CGPoint(x: x2, y: y0))
ctx.addLine(to: CGPoint(x: x2 - 26, y: y0 - 18))
ctx.strokePath()

// 4) instrução e lembrete
// (subido: no Finder com barra de separadores e de caminho a janela mostra menos ~70 pt em baixo)
text("Arrasta o Lumen para Aplicações", size: 15, weight: .semibold, color: ink, y: 284)
text("Na primeira vez: Definições do Sistema → Privacidade e Segurança → Abrir na mesma",
     size: 11, weight: .regular, color: ink.withAlphaComponent(0.55), y: 312)

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
rep.size = NSSize(width: W, height: H)   // pontos (a versão ×2 fica com o dobro dos píxeis)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
