#if LUMEN_TESTS
import AppKit

/// Definições: a barra lateral em imagem (o vidro não sai na captura da janela) e o arrasto das filas do Início.
@MainActor
func settingsExtras(_ w: NSWindow, _ content: NSView) {
    func find(_ v: NSView) -> NSTableView? {
        if let t = v as? NSTableView { return t }
        for s in v.subviews { if let t = find(s) { return t } }
        return nil
    }
    if let out = TestMode.value("SETTINGS_SHOT"), let t = find(content), let rep = t.bitmapImageRepForCachingDisplay(in: t.bounds) {
        t.cacheDisplay(in: t.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out + ".side.png"))
        TestMode.log("SETTINGS barra linhas=\(t.numberOfRows) \(Int(t.bounds.width))x\(Int(t.bounds.height))")
    }
    // «Mais definições…» do vídeo: abre em Reprodução e, com a janela já aberta noutra página, volta para lá
    if TestMode.flag("SETTINGS_NEXT") {
        Task {
            TestMode.log("PAGINA ao abrir=\(w.title)")
            for p in [SettingsPage.mac, .playback] {
                p.showNext()
                try? await Task.sleep(for: .milliseconds(500))
                TestMode.log("PAGINA pedida=\(p.rawValue) janela=\(w.title)")
            }
            TestMode.log("PAGINA fim")
        }
    }
    // TL_TEST_SETTINGS_DRAG="x,y,dy" (a partir do canto de cima): só chega a esta janela, não mexe no rato
    guard let d = TestMode.value("SETTINGS_DRAG")?.split(separator: ",").compactMap({ Double($0) }), d.count == 3 else { return }
    func layout() -> String { HomeModel.shelfLayout().map { ($0.visible ? "" : "-") + $0.kind.rawValue }.joined(separator: ",") }
    TestMode.log("ARRASTO antes \(layout())")
    func send(_ type: NSEvent.EventType, _ y: Double) {
        let p = NSPoint(x: d[0], y: w.frame.height - y)
        if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e) }
    }
    Task {
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(300))
        TestMode.log("ARRASTO janela ativa=\(w.isKeyWindow) app=\(NSApp.isActive) vista=\(content.hitTest(NSPoint(x: d[0], y: w.frame.height - d[1])).map { String(describing: type(of: $0)) } ?? "-")")
        send(.leftMouseDown, d[1])
        if d[2] != 0 { for k in 1...10 {
            try? await Task.sleep(for: .milliseconds(40))
            send(.leftMouseDragged, d[1] + d[2] * Double(k) / 10)
        } }
        send(.leftMouseUp, d[1] + d[2])
        try? await Task.sleep(for: .milliseconds(400))
        TestMode.log("ARRASTO depois \(layout())")
    }
}
#endif
