import AppKit

/// Item de menu com uma ação em closure (o NSMenuItem só aceita target/selector).
/// Usado nos menus nativos que abrem de botões normais (⚙︎ do leitor, "…" do vídeo).
final class ClosureItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, symbol: String? = nil, checked: Bool = false, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) não usado") }

    @objc private func run() { handler() }
}
