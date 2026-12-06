import SwiftUI

/// "Quem está a ver?": ao abrir a app com duas ou mais contas, escolhe-se o perfil (como na Netflix).
/// Clicar (ou setas + Enter) abre o Lumen nessa conta; cada conta tem a sua sessão.
struct ProfilePickerView: View {
    @EnvironmentObject var browser: Browser
    @StateObject private var focus = ProfileFocus()
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            // brilho suave nas cores do ícone
            RadialGradient(colors: [Color(red: 0.45, green: 0.32, blue: 1).opacity(0.22), .clear],
                           center: .top, startRadius: 0, endRadius: 520)
                .ignoresSafeArea()

            VStack(spacing: 44) {
                Text("Quem está a ver?")
                    .font(.system(size: 40, weight: .bold))
                    .tracking(-0.8)

                HStack(alignment: .top, spacing: 36) {
                    ForEach(Array(browser.accounts.enumerated()), id: \.element.id) { i, a in
                        ProfileTile(account: a, selected: focus.index == i) { browser.chooseProfile(a) }
                            .onHover { if $0 { focus.index = i } }
                    }
                    AddProfileTile(selected: focus.index == browser.accounts.count) { browser.addAccount(); browser.showProfiles = false }
                        .onHover { if $0 { focus.index = browser.accounts.count } }
                }

                Button("Gerir contas…") {
                    browser.showProfiles = false
                    openSettings()
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
            }
            .padding(40)
        }
        .onAppear {
            focus.index = browser.accounts.firstIndex { $0.id == browser.activeAccountId } ?? 0
            focus.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                let n = browser.accounts.count + 1
                switch e.keyCode {
                case 123: focus.index = (focus.index - 1 + n) % n; return nil      // ←
                case 124: focus.index = (focus.index + 1) % n; return nil          // →
                case 36, 76:                                                       // Enter
                    if focus.index < browser.accounts.count { browser.chooseProfile(browser.accounts[focus.index]) }
                    else { browser.addAccount(); browser.showProfiles = false }
                    return nil
                default: return e
                }
            }
        }
        .onDisappear { if let m = focus.monitor { NSEvent.removeMonitor(m) } }
    }
}

@MainActor
private final class ProfileFocus: ObservableObject {
    @Published var index = 0
    var monitor: Any?
}

/// Um perfil: foto grande (ou a inicial), nome e @
private struct ProfileTile: View {
    let account: YTAccount
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 28).fill(Self.color(for: account.id))
                    if let p = account.photo, let u = URL(string: p.replacingOccurrences(of: "=s88", with: "=s400")) {
                        RemoteImage(urls: [u], maxPixel: 400)
                    } else {
                        Text(String(account.name.prefix(1)).uppercased())
                            .font(.system(size: 64, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 150, height: 150)
                .clipShape(.rect(cornerRadius: 28))
                .overlay(RoundedRectangle(cornerRadius: 28).stroke(Color.primary, lineWidth: selected ? 4 : 0))
                .shadow(color: .black.opacity(selected ? 0.35 : 0.15), radius: selected ? 22 : 10, y: 8)
                .scaleEffect(selected ? 1.06 : 1)
                VStack(spacing: 2) {
                    Text(account.name)
                        .font(.system(size: 17, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .lineLimit(1)
                    if !account.handle.isEmpty {
                        Text(account.handle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(width: 170)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .animation(.smooth(duration: 0.18), value: selected)
        .accessibilityLabel(account.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Cor de fundo estável por conta (quando não há foto)
    static func color(for id: String) -> Color {
        let palette: [Color] = [.indigo, .pink, .teal, .orange, .purple, .blue, .green]
        let h = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        return palette[h % palette.count]
    }
}

private struct AddProfileTile: View {
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 28)
                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .frame(width: 150, height: 150)
                    .overlay(Image(systemName: "plus").font(.system(size: 44, weight: .light)).foregroundStyle(.secondary))
                    .scaleEffect(selected ? 1.06 : 1)
                Text("Juntar conta").font(.system(size: 17)).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .animation(.smooth(duration: 0.18), value: selected)
        .accessibilityLabel(L("Juntar outra conta…"))
    }
}
