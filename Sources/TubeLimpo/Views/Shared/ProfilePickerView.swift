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
                .gesture(WindowDragGesture())   // a barra está escondida: o fundo arrasta a janela
                .allowsWindowActivationEvents(true)

            VStack(spacing: 0) {
                Text("Quem está a ver?")
                    .font(.system(size: 44, weight: .bold))
                    .tracking(-1)
                    .multilineTextAlignment(.center)
                .opacity(focus.appeared ? 1 : 0)
                .offset(y: focus.appeared || reduceMotion ? 0 : -12)
                .padding(.bottom, photoSize * 0.22)

                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 24) {
                        ForEach(Array(browser.accounts.enumerated()), id: \.element.id) { i, a in
                            ProfileTile(account: a, number: i + 1, size: photoSize, color: ProfileTile.color(at: i), selected: focus.index == i,
                                        inUse: a.id == browser.activeAccountId) { browser.chooseProfile(a) }
                                .onHover { if $0 { select(i) } }
                                .modifier(Entrance(index: i, appeared: focus.appeared, reduceMotion: reduceMotion))
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 16)   // espaço para o perfil escolhido crescer
                    .frame(minWidth: focus.size.width, alignment: .center)
                }
                .scrollIndicators(.never)
                .scrollClipDisabled()   // senão a sombra do perfil escolhido ficava cortada a direito

                // o que se usa raramente fica em baixo, sem competir com os perfis
                HStack(spacing: 12) {
                    Button { addAccount() } label: { Label("Juntar conta", systemImage: "plus") }
                        .overlay {   // escolhido com as setas do teclado
                            Capsule().strokeBorder(Color.accentColor, lineWidth: 3).padding(-5)
                                .opacity(focus.index == browser.accounts.count ? 1 : 0)
                        }
                        .help(L("Outra conta Google"))
                    Button { browser.showProfiles = false; SettingsPage.accounts.showNext(); openSettings() } label: {
                        Label("Gerir contas…", systemImage: "gearshape")
                    }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .padding(.top, photoSize * 0.2)
                .opacity(focus.appeared ? 1 : 0)
            }
            .padding(.vertical, 40)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { focus.size = $0 }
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
            select(browser.accounts.firstIndex { $0.id == browser.activeAccountId } ?? 0)
            withAnimation(reduceMotion ? .none : .smooth(duration: 0.45)) { focus.appeared = true }
            focus.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in handleKey(e) }
        }
        .onDisappear { if let m = focus.monitor { NSEvent.removeMonitor(m) } }
    }

    /// As fotos enchem a janela, mas cabem todas lado a lado enquanto der (e com o título e os botões à vista)
    private var photoSize: CGFloat {
        let n = CGFloat(max(browser.accounts.count, 1))
        let wide = (focus.size.width - 80 - 24 * (n - 1)) / n - 24
        return min(232, max(120, min(wide, focus.size.height * 0.3)))
    }

    /// O fundo tem a luz da foto escolhida e muda com ela
    private var background: some View {
        ZStack {
            Color.appBackground
            if browser.accounts.indices.contains(focus.lit) {
                let a = browser.accounts[focus.lit]
                ProfileLight(account: a, color: ProfileTile.color(at: focus.lit))
                    .id(a.id)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? .none : .smooth(duration: 0.6), value: focus.lit)
        .clipped()
        .ignoresSafeArea()
    }

    /// Em "Juntar conta" fica a luz do último perfil
    private func select(_ i: Int) {
        focus.index = i
        if i < browser.accounts.count { focus.lit = i }
    }

    private func handleKey(_ e: NSEvent) -> NSEvent? {
        let n = browser.accounts.count + 1
        switch e.keyCode {
        case 123: select((focus.index - 1 + n) % n); return nil      // ←
        case 124: select((focus.index + 1) % n); return nil          // →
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
    /// Perfil que dá a luz ao fundo
    @Published var lit = 0
    @Published var size = CGSize(width: 1280, height: 800)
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

/// A foto muito desfocada (ou a cor do perfil), a desaparecer para baixo
private struct ProfileLight: View {
    let account: YTAccount
    let color: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { g in
            ZStack {
                if let p = account.photo, let u = URL(string: p) {
                    RemoteImage(urls: [ChannelAvatar.sized(u, pixels: 88), u], maxPixel: 88)
                        .frame(width: g.size.width, height: g.size.height)
                        .clipped()
                        .blur(radius: 90, opaque: true)
                        .saturation(scheme == .dark ? 1.5 : 2.2)
                        .brightness(scheme == .dark ? 0 : 0.28)   // uma foto escura não pode acinzentar o tema claro
                } else {
                    color
                }
            }
            .opacity(scheme == .dark ? 0.5 : 0.4)
            .mask(LinearGradient(colors: [.black, .black.opacity(0.25)], startPoint: .top, endPoint: .bottom))
        }
        .accessibilityHidden(true)
    }
}

/// Um perfil: foto grande (ou a inicial), nome, @ e se é a conta em uso
private struct ProfileTile: View {
    let account: YTAccount
    let number: Int
    let size: CGFloat
    let color: Color
    let selected: Bool
    let inUse: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 24) {   // o perfil escolhido cresce e tem um anel: o nome não lhe pode tocar
                ZStack {
                    LinearGradient(colors: [color, color.opacity(0.7)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(String(account.name.prefix(1)).uppercased())
                        .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    if let p = account.photo, let u = URL(string: p) {
                        RemoteImage(urls: [ChannelAvatar.sized(u, pixels: 400), u], maxPixel: 400)
                    }
                }
                .frame(width: size, height: size)
                .clipShape(.circle)
                .overlay {   // anel de seleção afastado da imagem, como no tvOS
                    Circle()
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
                            .offset(x: 14 - size * 0.146, y: 14 - size * 0.146)   // em cima da borda do círculo
                            .accessibilityHidden(true)
                    }
                }
                .shadow(color: .black.opacity(selected ? 0.32 : 0.14), radius: selected ? 24 : 10, y: selected ? 12 : 6)
                .scaleEffect(selected ? 1.05 : 1)

                VStack(spacing: 3) {
                    Text(account.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary.opacity(selected ? 1 : 0.72))
                        .lineLimit(1)
                    Text(account.handle.isEmpty ? " " : account.handle)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(width: size + 24)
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

    /// Cor de fundo pela posição na lista (quando não há foto): perfis lado a lado nunca têm a mesma cor
    static func color(at index: Int) -> Color {
        let palette: [Color] = [.indigo, .pink, .teal, .orange, .purple, .blue, .green]
        return palette[index % palette.count]
    }
}
