import CoreGraphics
import Foundation
import Testing
@testable import TubeLimpo

@Suite("Cor do vídeo e destaque")
struct TintTests {
    /// Imagem de uma cor, com um retângulo de outra
    private func image(_ base: CGColor, _ patch: CGColor, _ part: CGFloat) -> CGImage {
        let c = CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(base); c.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        c.setFillColor(patch); c.fill(CGRect(x: 0, y: 0, width: 64 * part, height: 36))
        return c.makeImage()!
    }

    @Test("A cor viva ganha ao cinzento; sem cor, nada")
    func tint() throws {
        let gray = CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1), blue = CGColor(red: 0.1, green: 0.2, blue: 0.9, alpha: 1)
        let t = try #require(VideoTint(image(gray, blue, 0.3)))
        #expect(abs(t.hue - 0.65) < 0.04 && t.saturation > 0.8)
        #expect(VideoTint(image(gray, blue, 0)) == nil)
        #expect(VideoTint(image(CGColor(red: 0, green: 0, blue: 0, alpha: 1), gray, 0.5)) == nil)
        let red = try #require(VideoTint(image(CGColor(red: 0.9, green: 0.05, blue: 0.1, alpha: 1), gray, 0.2)))
        #expect(red.hue > 0.95 || red.hue < 0.03)   // o vermelho está nas duas pontas da escala
    }

    @Test("Altura do destaque")
    func hero() {
        for card in [true, false] {
            for window: CGFloat in [500, 700, 900, 1400] {
                #expect(HeroStyle.compact.height(window: window, card: card) < HeroStyle.large.height(window: window, card: card))
            }
        }
        #expect(HeroStyle.off.height(window: 900, card: true) == 0)
    }
}

@Suite("Cor da app")
struct AccentTests {
    @Test("Lê RRGGBB e recusa o resto")
    func parse() {
        #expect(AccentChoice.rgb("FF0000").map { $0.0 == 1 && $0.1 == 0 && $0.2 == 0 } == true)
        #expect(AccentChoice.rgb("") == nil && AccentChoice.rgb("azul00") == nil && AccentChoice.rgb("+12345") == nil && AccentChoice.rgb("FFF") == nil)
    }

    @Test("Qualquer cor fica legível com branco por cima e sobre preto; as amostras não mudam")
    func contrast() throws {
        for hex in ["FFFFFF", "000000", "FFFF00", "00FF00", "000080", "123456"] + AccentChoice.presets.map(\.hex) {
            let l = AccentChoice.luminance(AccentChoice.readable(try #require(AccentChoice.rgb(hex))))
            #expect(1.05 / (l + 0.05) >= 3 && (l + 0.05) / 0.05 >= 3, "\(hex)")
        }
        for p in AccentChoice.presets {
            let c = try #require(AccentChoice.rgb(p.hex))
            #expect(AccentChoice.readable(c) == c, "\(p.name)")
        }
    }
}

@Suite("Definições") @MainActor
struct SettingsTests {
    @Test("As preferências passam todas por TestMode.defaults")
    func onePlaceForPreferences() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/TubeLimpo")
        // WindowBehavior lê uma definição do próprio macOS
        let allowed = ["TestMode.swift", "WindowBehavior.swift"]
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && !allowed.contains($0.lastPathComponent) }
        #expect(files.count > 100)
        for f in files {
            for line in try String(contentsOf: f, encoding: .utf8).split(separator: "\n") {
                #expect(!line.contains("UserDefaults.standard") && !(line.contains("@AppStorage(") && !line.contains("store:")), "\(f.lastPathComponent): \(line)")
            }
        }
    }

    @Test("Os separadores antigos abrem a página nova certa")
    func migration() {
        #expect(SettingsPage(stored: "general") == .appearance)
        #expect(SettingsPage(stored: "filters") == .skip)
        #expect(SettingsPage(stored: "playback") == .playback)
        #expect(SettingsPage(stored: "accounts") == .accounts)
        #expect(SettingsPage(stored: "???") == .appearance)
    }

    @Test("Pesquisa sem acentos nem maiúsculas, com todas as páginas na barra")
    func search() {
        #expect(SettingsPage.search("LEGENDAS").contains { $0.page == .captions })
        #expect(SettingsPage.search("reproducao").count >= 5)
        #expect(SettingsPage.search("spotlight").map(\.page) == [.mac])
        #expect(SettingsPage.search("  ").isEmpty && SettingsPage.search("xyzxyz").isEmpty)
        #expect(Set(SettingsPage.groups.joined()).union([.accounts]) == Set(SettingsPage.allCases))
        let ids = SettingsPage.allCases.flatMap { p in p.options.map { p.rawValue + $0 } }
        #expect(Set(ids).count == ids.count)
    }

    @Test("Repor não toca em contas, histórico nem canais escondidos")
    func reset() {
        for k in SettingsReset.keys {
            #expect(!k.hasPrefix("yt") && !k.lowercased().contains("block") || k == Pref.sponsorBlock, "\(k)")
        }
        #expect(!SettingsReset.keys.contains(Pref.subGroups) && !SettingsReset.keys.contains("settingsTab"))
    }
}
