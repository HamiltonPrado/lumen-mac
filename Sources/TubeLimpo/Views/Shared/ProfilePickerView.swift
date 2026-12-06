import SwiftUI

/// "Quem está a ver?": ao abrir a app com duas ou mais contas, escolhe-se o perfil (como numa app de TV).
/// Clicar, setas + Enter ou o número do perfil abre o Lumen nessa conta; Esc fica na conta em uso.
/// Cada conta tem a sua sessão.
struct ProfilePickerView: View {
    @EnvironmentObject var browser: Browser
    @StateObject private var focus = ProfileFocus()
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            background

            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    Text("Quem está a ver?")
                        .font(.system(size: 44, weight: .bold))
                        .tracking(-1)
                    Text("Cada perfil tem a sua conta do YouTube, com as suas recomendações e o seu histórico.")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .opacity(focus.appeared ? 1 : 0)
                .offset(y: focus.appeared || reduceMotion ? 0 : -12)
                .padding(.bottom, 52)

                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 40) {
                        ForEach(Array(browser.accounts.enumerated()), id: \.element.id) { i, a in
                            ProfileTile(account: a, number: i + 1, color: ProfileTile.color(at: i), selected: focus.index == i,
                                        inUse: a.id == browser.activeAccountId) { browser.chooseProfile(a) }
                                .onHover { if $0 { focus.index = i } }
                                .modifier(Entrance(index: i, appeared: focus.appeared, reduceMotion: reduceMotion))
                        }
                        AddProfileTile(selected: focus.index == browser.accounts.count) { addAccount() }
                            .onHover { if $0 { focus.index = browser.accounts.count } }
                            .modifier(Entrance(index: browser.accounts.count, appeared: focus.appeared, reduceMotion: reduceMotion))
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 16)   // espaço para o perfil escolhido crescer e para a sombra
                    .frame(minWidth: focus.width, alignment: .center)
                }
                .scrollIndicators(.never)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { focus.width = $0 }

                HStack(spacing: 12) {
                    Button { browser.showProfiles = false; openSettings() } label: {
                        Label("Gerir contas…", systemImage: "gearshape")
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                }
                .padding(.top, 44)
                .opacity(focus.appeared ? 1 : 0)

                Text("← → para escolher · Enter para abrir · Esc para continuar")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 18)
                    .opacity(focus.appeared ? 1 : 0)
            }
            .padding(.vertical, 40)
        }
        .overlay(alignment: .topTrailing) {
            // continuar na conta em uso (sem mudar nada)
            Button { close() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).frame(width: 30, height: 30)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .help(L("Continuar na conta em uso"))
            .accessibilityLabel(L("Continuar na conta em uso"))
            .padding(20)
        }
        .onAppear {
            focus.index = browser.accounts.firstIndex { $0.id == browser.activeAccountId } ?? 0
            withAnimation(reduceMotion ? .none : .smooth(duration: 0.45)) { focus.appeared = true }
            focus.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in handleKey(e) }
        }
        .onDisappear { if let m = focus.monitor { NSEvent.removeMonitor(m) } }
    }

    private var background: some View {
        ZStack {
            Color.appBackground
            // dois brilhos suaves nas cores do ícone
            RadialGradient(colors: [Color(red: 0.45, green: 0.32, blue: 1).opacity(0.24), .clear],
                           center: UnitPoint(x: 0.25, y: 0.05), startRadius: 0, endRadius: 560)
            RadialGradient(colors: [Color(red: 1, green: 0.33, blue: 0.63).opacity(0.13), .clear],
                           center: UnitPoint(x: 0.85, y: 0.95), startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
    }

    private func handleKey(_ e: NSEvent) -> NSEvent? {
        let n = browser.accounts.count + 1
        switch e.keyCode {
        case 123: focus.index = (focus.index - 1 + n) % n; return nil      // ←
        case 124: focus.index = (focus.index + 1) % n; return nil          // →
        case 36, 76, 49: activate(focus.index); return nil                 // Enter, espaço
        case 53: close(); return nil                                       // Esc
        default:
            // 1…9 escolhe o perfil com esse número
            if e.modifierFlags.intersection([.command, .option, .control]).isEmpty,
               let c = e.charactersIgnoringModifiers, let d = Int(c), d >= 1, d <= browser.accounts.count {
                activate(d - 1); return nil
            }
            return e
        }
    }

    private func activate(_ i: Int) {
        if i < browser.accounts.count { browser.chooseProfile(browser.accounts[i]) } else { addAccount() }
    }

    private func addAccount() {
        browser.addAccount()
        browser.showProfiles = false
    }

    private func close() {
        withAnimation(.smooth(duration: 0.3)) { browser.showProfiles = false }
    }
}

@MainActor
private final class ProfileFocus: ObservableObject {
    @Published var index = 0
    @Published var appeared = false
    @Published var width: CGFloat = 0
    var monitor: Any?
}

/// Os perfis entram um a seguir ao outro (sem movimento com "Reduzir movimento")
private struct Entrance: ViewModifier {
    let index: Int
    let appeared: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .scaleEffect(appeared || reduceMotion ? 1 : 0.9)
            .offset(y: appeared || reduceMotion ? 0 : 14)
            .animation(reduceMotion ? .none : .spring(duration: 0.5, bounce: 0.2).delay(0.06 * Double(index) + 0.08),
                       value: appeared)
    }
}

private let tileSize: CGFloat = 156
private let tileRadius: CGFloat = 32

/// Um perfil: foto grande (ou a inicial), nome, @ e se é a conta em uso
private struct ProfileTile: View {
    let account: YTAccount
    let number: Int
    let color: Color
    let selected: Bool
    let inUse: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 16) {
                ZStack {
                    LinearGradient(colors: [color, color.opacity(0.7)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(String(account.name.prefix(1)).uppercased())
                        .font(.system(size: 66, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    if let p = account.photo, let u = URL(string: p.replacingOccurrences(of: "=s88", with: "=s400")) {
                        RemoteImage(urls: [u], maxPixel: 400)
                    }
                }
                .frame(width: tileSize, height: tileSize)
                .clipShape(.rect(cornerRadius: tileRadius))
                .overlay {   // anel de seleção afastado da imagem, como no tvOS
                    RoundedRectangle(cornerRadius: tileRadius + 6)
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                        .padding(-7)
                        .opacity(selected ? 1 : 0)
                }
                .overlay(alignment: .bottomTrailing) {
                    if inUse {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.accentColor))
                            .overlay(Circle().stroke(Color.appBackground, lineWidth: 3))
                            .offset(x: 6, y: 6)
                            .accessibilityHidden(true)
                    }
                }
                .shadow(color: .black.opacity(selected ? 0.32 : 0.14), radius: selected ? 24 : 10, y: selected ? 12 : 6)
                .scaleEffect(selected ? 1.07 : 1)

                VStack(spacing: 3) {
                    Text(account.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(width: tileSize + 24)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .animation(.smooth(duration: 0.2), value: selected)
        .help(number <= 9 ? L("Tecla %lld", number) : "")
        .accessibilityLabel(account.name)
        .accessibilityValue(inUse ? L("Em uso") : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var subtitle: String {
        if inUse { return account.handle.isEmpty ? L("Em uso") : "\(account.handle) · \(L("Em uso"))" }
        return account.handle.isEmpty ? " " : account.handle
    }

    /// Cor de fundo pela posição na lista (quando não há foto): perfis lado a lado nunca têm a mesma cor
    static func color(at index: Int) -> Color {
        let palette: [Color] = [.indigo, .pink, .teal, .orange, .purple, .blue, .green]
        return palette[index % palette.count]
    }
}

private struct AddProfileTile: View {
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 16) {
                RoundedRectangle(cornerRadius: tileRadius)
                    .fill(Color.primary.opacity(selected ? 0.08 : 0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: tileRadius)
                            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                            .foregroundStyle(selected ? Color.accentColor : .secondary.opacity(0.6))
                    )
                    .overlay(Image(systemName: "plus").font(.system(size: 44, weight: .light))
                        .foregroundStyle(selected ? Color.accentColor : .secondary))
                    .frame(width: tileSize, height: tileSize)
                    .scaleEffect(selected ? 1.07 : 1)
                VStack(spacing: 3) {
                    Text("Juntar conta")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(selected ? .primary : .secondary)
                    Text("Outra conta Google").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .animation(.smooth(duration: 0.2), value: selected)
        .accessibilityLabel(L("Juntar outra conta…"))
    }
}
