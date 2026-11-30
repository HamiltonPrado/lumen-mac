import AppKit

// Ícone do Lumen: "squircle" estilo macOS 26, fundo escuro iluminado e uma lente de vidro com play.
// Uso: swift tools/icon.swift saida.png

let out = CommandLine.arguments[1]
let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.displayP3)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [r / 255, g / 255, b / 255, a])!
}

/// Superelipse (cantos contínuos, como os ícones da Apple)
func squircle(_ rect: CGRect, n: CGFloat = 5) -> CGPath {
    let p = CGMutablePath()
    let a = rect.width / 2, b = rect.height / 2, cx = rect.midX, cy = rect.midY
    let steps = 720
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = cx + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
        let y = cy + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
    }
    p.closeSubpath()
    return p
}

func linear(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
}

// Área do ícone na grelha da Apple: 824×824 centrado em 1024
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = squircle(body)

// 1) sombra do ícone
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: rgba(0, 0, 0, 0.45))
ctx.addPath(shape); ctx.setFillColor(rgba(10, 10, 18)); ctx.fillPath()
ctx.restoreGState()

// 2) fundo escuro profundo
ctx.saveGState()
ctx.addPath(shape); ctx.clip()
ctx.drawLinearGradient(linear([rgba(32, 30, 52), rgba(8, 8, 16)], [0, 1]),
                       start: CGPoint(x: S / 2, y: body.maxY), end: CGPoint(x: S / 2, y: body.minY), options: [])
// luz violeta (por trás da lente) e luz rosa (canto inferior direito) — o "lúmen"
ctx.drawRadialGradient(linear([rgba(124, 92, 255, 0.75), rgba(124, 92, 255, 0)], [0, 1]),
                       startCenter: CGPoint(x: 470, y: 560), startRadius: 0,
                       endCenter: CGPoint(x: 470, y: 560), endRadius: 430, options: [])
ctx.drawRadialGradient(linear([rgba(255, 84, 150, 0.55), rgba(255, 84, 150, 0)], [0, 1]),
                       startCenter: CGPoint(x: 700, y: 330), startRadius: 0,
                       endCenter: CGPoint(x: 700, y: 330), endRadius: 380, options: [])
ctx.drawRadialGradient(linear([rgba(64, 170, 255, 0.35), rgba(64, 170, 255, 0)], [0, 1]),
                       startCenter: CGPoint(x: 300, y: 780), startRadius: 0,
                       endCenter: CGPoint(x: 300, y: 780), endRadius: 340, options: [])
// brilho superior (o vidro da própria placa)
ctx.drawLinearGradient(linear([rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0)], [0, 1]),
                       start: CGPoint(x: S / 2, y: body.maxY), end: CGPoint(x: S / 2, y: body.midY + 40), options: [])
ctx.restoreGState()

// contorno interior subtil
ctx.saveGState()
ctx.addPath(squircle(body.insetBy(dx: 1.5, dy: 1.5)))
ctx.setStrokeColor(rgba(255, 255, 255, 0.14)); ctx.setLineWidth(3); ctx.strokePath()
ctx.restoreGState()

// 3) lente de vidro (círculo)
let lensC = CGPoint(x: 512, y: 512)
let lensR: CGFloat = 250
let lens = CGPath(ellipseIn: CGRect(x: lensC.x - lensR, y: lensC.y - lensR, width: lensR * 2, height: lensR * 2), transform: nil)

ctx.saveGState() // sombra da lente
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: rgba(0, 0, 0, 0.5))
ctx.addPath(lens); ctx.setFillColor(rgba(255, 255, 255, 0.06)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState() // corpo do vidro: mais claro em cima, quase transparente em baixo
ctx.addPath(lens); ctx.clip()
ctx.drawLinearGradient(linear([rgba(255, 255, 255, 0.30), rgba(255, 255, 255, 0.08), rgba(255, 255, 255, 0.14)], [0, 0.6, 1]),
                       start: CGPoint(x: lensC.x, y: lensC.y + lensR), end: CGPoint(x: lensC.x, y: lensC.y - lensR), options: [])
// reflexo especular (meia-lua no topo)
let spec = CGPath(ellipseIn: CGRect(x: lensC.x - lensR * 0.78, y: lensC.y + lensR * 0.22, width: lensR * 1.56, height: lensR * 0.9), transform: nil)
ctx.addPath(spec); ctx.clip()
ctx.drawLinearGradient(linear([rgba(255, 255, 255, 0.32), rgba(255, 255, 255, 0)], [0, 1]),
                       start: CGPoint(x: lensC.x, y: lensC.y + lensR), end: CGPoint(x: lensC.x, y: lensC.y + lensR * 0.2), options: [])
ctx.restoreGState()

ctx.saveGState() // aro: luz em cima, sombra em baixo
ctx.addPath(lens); ctx.setLineWidth(6)
ctx.replacePathWithStrokedPath(); ctx.clip()
ctx.drawLinearGradient(linear([rgba(255, 255, 255, 0.85), rgba(255, 255, 255, 0.15), rgba(255, 255, 255, 0.45)], [0, 0.55, 1]),
                       start: CGPoint(x: lensC.x, y: lensC.y + lensR), end: CGPoint(x: lensC.x, y: lensC.y - lensR), options: [])
ctx.restoreGState()

// 4) play: triângulo de cantos arredondados, branco com leve degradê
func roundedTriangle(_ pts: [CGPoint], radius r: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let n = pts.count
    for i in 0..<n {
        let prev = pts[(i + n - 1) % n], cur = pts[i], next = pts[(i + 1) % n]
        let v1 = CGPoint(x: prev.x - cur.x, y: prev.y - cur.y), v2 = CGPoint(x: next.x - cur.x, y: next.y - cur.y)
        let l1 = hypot(v1.x, v1.y), l2 = hypot(v2.x, v2.y)
        let a = CGPoint(x: cur.x + v1.x / l1 * r, y: cur.y + v1.y / l1 * r)
        let b = CGPoint(x: cur.x + v2.x / l2 * r, y: cur.y + v2.y / l2 * r)
        i == 0 ? p.move(to: a) : p.addLine(to: a)
        p.addQuadCurve(to: b, control: cur)
    }
    p.closeSubpath()
    return p
}
let tri = roundedTriangle([CGPoint(x: 438, y: 640), CGPoint(x: 438, y: 384), CGPoint(x: 660, y: 512)], radius: 34)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: rgba(40, 20, 90, 0.55))
ctx.addPath(tri); ctx.setFillColor(rgba(255, 255, 255)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(tri); ctx.clip()
ctx.drawLinearGradient(linear([rgba(255, 255, 255), rgba(226, 220, 255)], [0, 1]),
                       start: CGPoint(x: 512, y: 640), end: CGPoint(x: 512, y: 384), options: [])
ctx.restoreGState()

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
