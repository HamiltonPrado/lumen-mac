import SwiftUI

@MainActor
private final class StatsState: ObservableObject {
    @Published var days = TestMode.value("DAYS").flatMap(Int.init) ?? 7
    @Published var confirmErase = false
}

/// Estatísticas: tempo visto por dia, canais, horas do dia e o limite diário. Tudo contado neste Mac.
struct StatsView: View {
    let wide: Bool
    @ObservedObject private var stats = WatchStats.shared
    @StateObject private var state = StatsState()
    @EnvironmentObject var browser: Browser

    static let limits = [0, 30, 60, 90, 120, 180, 240]

    var body: some View {
        let now = Date(), s = stats.shown.summary(days: state.days, now: now)
        VStack(alignment: .leading, spacing: 24) {
            Picker("Período", selection: $state.days) {
                Text("7 dias").tag(7)
                Text("30 dias").tag(30)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            if s.total < 60 {
                StatsCard(title: L("Tempo visto")) {
                    Text(stats.enabled ? L("Ainda não há nada para mostrar. O tempo conta-se enquanto vês vídeos no Lumen.")
                                       : L("A contagem está desligada."))
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                totals(s, now: now)
                StatsCard(title: L("Por dia")) {
                    BarChart(bars: s.bars.map { b in
                        .init(value: b.seconds, label: dayLabel(b.date), detail: Self.fullDay(b.date))
                    }, highlight: s.bars.count - 1, height: 160)
                }
                let cards = Group {
                    StatsCard(title: L("Canais mais vistos")) { channels(s) }
                    StatsCard(title: L("Horas do dia")) {
                        BarChart(bars: s.hours.enumerated().map { h, v in
                            .init(value: v, label: h % 6 == 0 ? "\(h) h" : "", detail: "\(h) h – \(h + 1) h")
                        }, highlight: nil, height: 160)
                    }
                }
                if wide { HStack(alignment: .top, spacing: 16) { cards }.fixedSize(horizontal: false, vertical: true) } else { cards }
            }
            options
        }
        .padding(.horizontal, 40)
        .confirmationDialog("Apagar as estatísticas?", isPresented: $state.confirmErase) {
            Button("Apagar", role: .destructive) { stats.erase() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("O tempo contado nesta conta desaparece deste Mac. O histórico do YouTube não muda.")
        }
    }

    // MARK: Números

    @ViewBuilder private func totals(_ s: WatchLog.Summary, now: Date) -> some View {
        let today = stats.shown.seconds(on: now), limit = stats.shown.limit
        let tiles = Group {
            StatTile(title: L("Hoje"), value: WatchStats.text(today),
                     note: limit > 0 ? L("de %@", WatchStats.text(Double(limit * 60))) : "",
                     fraction: limit > 0 ? today / Double(limit * 60) : nil)
            StatTile(title: state.days == 7 ? L("Últimos 7 dias") : L("Últimos 30 dias"), value: WatchStats.text(s.total),
                     note: s.previous.map { L("antes: %@", WatchStats.text($0)) } ?? "")
            StatTile(title: L("Média por dia"), value: WatchStats.text(s.average), note: "")
        }
        HStack(alignment: .top, spacing: 16) { tiles }
            .fixedSize(horizontal: false, vertical: true)
    }

    private func channels(_ s: WatchLog.Summary) -> some View {
        let top = Array(s.channels.prefix(5)), most = top.first?.seconds ?? 1
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(top) { c in ChannelTimeRow(channel: c, fraction: c.seconds / most) }
            if top.isEmpty { Text("Sem canais neste período").font(.system(size: 13)).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .topLeading)
    }

    // MARK: Opções

    private var options: some View {
        StatsCard(title: L("Limite e privacidade")) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Limite por dia").font(.system(size: 13, weight: .medium))
                        Text("Ao chegar ao limite, o vídeo pára e aparece um aviso. Podes sempre continuar.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 16)
                    Picker("Limite por dia", selection: Binding(get: { stats.shown.limit }, set: { stats.setLimit($0) })) {
                        ForEach(Self.limits, id: \.self) { m in
                            Text(m == 0 ? L("Sem limite") : WatchStats.text(Double(m * 60))).tag(m)
                        }
                    }
                    .labelsHidden().fixedSize().disabled(!stats.enabled)
                }
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Contar o tempo que vejo").font(.system(size: 13, weight: .medium))
                        Text("Fica só neste Mac, por conta, durante um ano. Não é enviado a ninguém.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 16)
                    Toggle("Contar o tempo que vejo", isOn: $stats.enabled).toggleStyle(.switch).labelsHidden()
                }
                if !stats.shown.days.isEmpty {
                    Divider()
                    Button("Apagar estatísticas…", role: .destructive) { state.confirmErase = true }
                }
            }
        }
    }

    // MARK: Datas

    private static var locale: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "pt-PT") }

    private func dayLabel(_ d: Date) -> String {
        if state.days == 7 { return d.formatted(Date.FormatStyle(locale: Self.locale).weekday(.abbreviated)) }
        // 30 dias: um rótulo por semana, a contar de hoje
        let back = Calendar.current.dateComponents([.day], from: d, to: Date()).day ?? 0
        return back % 7 == 0 ? d.formatted(Date.FormatStyle(locale: Self.locale).day().month(.abbreviated)) : ""
    }

    private static func fullDay(_ d: Date) -> String {
        d.formatted(Date.FormatStyle(locale: locale).weekday(.wide).day().month(.wide))
    }
}

private struct StatsCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 16))
    }
}

private struct StatTile: View {
    let title: String, value: String, note: String
    var fraction: Double? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.system(size: 26, weight: .bold)).tracking(-0.5).lineLimit(1).minimumScaleFactor(0.6)
            if let fraction {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.1))
                        Capsule().fill(fraction >= 1 ? Color.orange : Color.accentColor).frame(width: g.size.width * min(1, fraction))
                    }
                }
                .frame(height: 4)
                .accessibilityHidden(true)
            }
            if !note.isEmpty { Text(note).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1) }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

private struct ChannelTimeRow: View {
    @EnvironmentObject var browser: Browser
    let channel: WatchLog.Summary.Channel
    let fraction: Double
    @StateObject private var hover = HoverState()

    var body: some View {
        Button { if let p = channel.path { browser.openChannel(p, name: channel.name) } } label: {
            HStack(spacing: 10) {
                ChannelAvatar(url: nil, name: channel.name, size: AvatarSize.row, channelPath: channel.path)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(channel.name).font(.system(size: 13)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(WatchStats.text(channel.seconds)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    GeometryReader { g in
                        Capsule().fill(Color.accentColor).frame(width: max(4, g.size.width * fraction))
                    }
                    .frame(height: 4)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.primary.opacity(hover.on && channel.path != nil ? 0.06 : 0), in: .rect(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -8)
        .onHover { hover.on = $0 }
        .accessibilityLabel("\(channel.name), \(WatchStats.text(channel.seconds))")
    }
}

@MainActor
private final class ChartHover: ObservableObject { @Published var index: Int? }

/// Barras de uma só cor: o valor de cada uma aparece ao passar o rato, e o máximo fica escrito no eixo
private struct BarChart: View {
    struct Bar { var value: Double, label: String, detail: String }
    let bars: [Bar]
    /// A barra de hoje, mais forte do que as outras
    let highlight: Int?
    let height: CGFloat
    @StateObject private var hover = ChartHover()

    private static let axis: CGFloat = 44, labels: CGFloat = 20

    var body: some View {
        let top = Self.ceiling(bars.map(\.value).max() ?? 0)
        GeometryReader { g in
            let plot = CGSize(width: max(1, g.size.width - Self.axis), height: g.size.height - Self.labels)
            let step = plot.width / CGFloat(max(1, bars.count)), w = min(28, max(2, step - 4))
            ZStack(alignment: .topLeading) {
                ForEach([0.0, 0.5, 1.0], id: \.self) { f in
                    Rectangle().fill(.primary.opacity(f == 0 ? 0.18 : 0.07))
                        .frame(width: plot.width, height: 1)
                        .offset(y: plot.height * (1 - f))
                    if f > 0 {
                        Text(Self.short(top * f)).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: Self.axis - 6, alignment: .trailing)
                            .offset(x: plot.width, y: plot.height * (1 - f) - 6)
                    }
                }
                ForEach(bars.indices, id: \.self) { i in
                    let b = bars[i], h = b.value > 0 ? max(2, plot.height * b.value / top) : 0
                    let on = hover.index == i
                    UnevenRoundedRectangle(topLeadingRadius: min(4, w / 2, h), topTrailingRadius: min(4, w / 2, h))
                        .fill(Color.accentColor.opacity(on || highlight == nil || highlight == i ? 1 : 0.55))
                        .frame(width: w, height: h)
                        .offset(x: step * CGFloat(i) + (step - w) / 2, y: plot.height - h)
                    if !b.label.isEmpty {
                        Text(b.label).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize()
                            .position(x: min(max(step * (CGFloat(i) + 0.5), 14), plot.width - 14), y: plot.height + Self.labels / 2 + 3)
                    }
                }
                if let i = hover.index, bars.indices.contains(i) {
                    let x = step * (CGFloat(i) + 0.5)
                    VStack(spacing: 1) {
                        Text(WatchStats.text(bars[i].value)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        Text(bars[i].detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .fixedSize()
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.thickMaterial, in: .rect(cornerRadius: 8))
                    .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
                    .position(x: min(max(x, 85), max(85, g.size.width - 85)), y: 16)
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { p in
                // a coluna toda responde, não só a barra
                if case .active(let at) = p, at.x >= 0, at.x < plot.width { hover.index = min(bars.count - 1, Int(at.x / step)) }
                else { hover.index = nil }
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bars.filter { $0.value > 0 }.map { "\($0.detail): \(WatchStats.text($0.value))" }.joined(separator: "; "))
    }

    /// O topo do eixo num número redondo que se divide bem ao meio
    static func ceiling(_ v: Double) -> Double {
        let m = v / 60
        let steps: [Double] = [10, 20, 30, 60, 120, 240, 360, 480, 720, 960, 1440]
        return (steps.first { $0 >= m } ?? (m / 1200).rounded(.up) * 1200) * 60
    }

    private static func short(_ s: Double) -> String {
        let m = Int(s / 60)
        return m >= 60 && m % 60 == 0 ? "\(m / 60) h" : "\(m) min"
    }
}
