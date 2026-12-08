#if LUMEN_TESTS
import AppKit
import SwiftUI

/// Cenários de teste — Janela: duplo clique na barra de cima, arrastar, ecrã inteiro.
extension Browser {
    /// Duplo clique sintético num ponto da janela (coordenadas a partir do canto superior esquerdo).
    func testDoubleClick(at p: CGPoint) {
        guard let w = webView.window else { return }
        let loc = NSPoint(x: p.x, y: w.frame.height - p.y)
        if let root = w.contentView?.superview {
            var v = root.hitTest(root.convert(loc, from: nil)); var chain: [String] = []
            while let x = v, chain.count < 8 { chain.append(String(describing: type(of: x))); v = x.superview }
            print("WINDOW hit em \(Int(p.x)),\(Int(p.y)): " + chain.joined(separator: " ← "))
        }
        for n in 1...2 {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: type, location: loc, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1) {
                    w.sendEvent(e)
                }
            }
        }
    }

    /// Zonas da barra de cima, de 10 em 10 pt: a vista que recebe o clique em cada uma.
    func testScanBar(y: CGFloat) -> CGFloat? {
        guard let w = webView.window, let root = w.contentView?.superview else { return nil }
        var last = "", firstEmpty: CGFloat?
        var x: CGFloat = 0
        while x < w.frame.width {
            let loc = NSPoint(x: x, y: w.frame.height - y)
            var v = root.hitTest(root.convert(loc, from: nil)); var chain: [String] = []
            while let z = v, chain.count < 3 { chain.append(String(describing: type(of: z)).prefix(40).description); v = z.superview }
            let key = chain.joined(separator: "<")
            if key != last { print("WINDOW barra x=\(Int(x)): \(key)"); last = key }
            if firstEmpty == nil, x > 150, !key.contains("Toolbar"), !key.contains("Widget"), !key.contains("Search"), !key.contains("Segmented") { firstEmpty = x }
            x += 10
        }
        fflush(stdout)
        return firstEmpty
    }

    func windowTestSteps(_ i: Int, _ env: [String: String]) {
        guard env["TL_TEST_WINDOW"] == "1", let w = webView.window else { return }
        func state(_ tag: String) {
            print("WINDOW \(tag): frame=\(Int(w.frame.minX)),\(Int(w.frame.minY)) \(Int(w.frame.width))x\(Int(w.frame.height)) zoomed=\(w.isZoomed) vídeo=\(lightVideo != nil) mini=\(miniPlayer) miniW=\(Int(miniWidth))")
            fflush(stdout)
        }
        switch i {
        case 1: state("arranque")
        case 3:
            if let m = NSApp.windowsMenu {
                m.delegate?.menuNeedsUpdate?(m); m.update()
                NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: m)
                print("WINDOW menu Janela: " + m.items.map { $0.isSeparatorItem ? "|" : $0.title }.joined(separator: " · "))
                for it in m.items where it.hasSubmenu { print("WINDOW   \(it.title): " + (it.submenu?.items.map { $0.isSeparatorItem ? "|" : $0.title }.joined(separator: " · ") ?? "")) }
            }
            testBarPoint = testScanBar(y: 24)
        case 4: state("antes"); if let x = testBarPoint { print("WINDOW duplo clique em x=\(Int(x + 20))"); testDoubleClick(at: CGPoint(x: x + 20, y: 24)) }
        case 5: state("depois do duplo clique na barra (Início)"); if let x = testBarPoint { print("WINDOW duplo clique em x=\(Int(x + 20))"); testDoubleClick(at: CGPoint(x: x + 20, y: 24)) }
        case 6: state("depois do 2.º duplo clique (Início)")
            if let v = home.hero.first { open(v) }
        case 9: state("vídeo aberto"); testBarPoint = testScanBar(y: 24)
            if let x = testBarPoint { print("WINDOW duplo clique em x=\(Int(x + 20))"); testDoubleClick(at: CGPoint(x: x + 20, y: 24)) }
        case 10: state("depois do duplo clique na barra (vídeo)"); if let x = testBarPoint { print("WINDOW duplo clique em x=\(Int(x + 20))"); testDoubleClick(at: CGPoint(x: x + 20, y: 24)) }
        case 11: state("depois do 2.º duplo clique (vídeo)")
            if let s = env["TL_TEST_MINIW"].flatMap(Double.init) { miniWidth = s }
            withAnimation { miniPlayer = true }; showHome()
        case 13: state("mini-leitor")
        default: break
        }
    }
}

@MainActor private var _testBarPoint: CGFloat?
extension Browser {
    var testBarPoint: CGFloat? { get { _testBarPoint } set { _testBarPoint = newValue } }
}
#endif
