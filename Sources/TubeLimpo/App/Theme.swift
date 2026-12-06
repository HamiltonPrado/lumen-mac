import AppKit
import SwiftUI

/// Tema da app: segue o sistema, ou fica sempre claro / escuro.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: L("Automático")
        case .light: L("Claro")
        case .dark: L("Escuro")
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    static var current: Appearance {
        if let t = TestMode.value("APPEARANCE"), let a = Appearance(rawValue: t) { return a }
        return Appearance(rawValue: UserDefaults.standard.string(forKey: Pref.appearance) ?? "") ?? .system
    }

    /// Aplica à app inteira (janelas, barra de vidro e páginas web, que seguem prefers-color-scheme).
    @MainActor static func apply() {
        NSApp?.appearance = current.nsAppearance
    }
}

extension NSColor {
    /// Fundo das páginas: preto no escuro (estilo app TV), quase branco no claro.
    static let tlBackground = NSColor(name: "tlBackground") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? .black
            : NSColor(red: 0.98, green: 0.98, blue: 0.985, alpha: 1)
    }
}

extension Color {
    static let appBackground = Color(nsColor: .tlBackground)
}
