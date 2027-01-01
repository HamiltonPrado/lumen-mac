import SwiftUI

/// Coluna "A seguir" (janelas largas): lista vertical compacta, como na app TV.
struct UpNextColumn: View {
    let videos: [Video]
    var title = L("A seguir")
    var subtitle = ""
    /// Num Mix: a música a tocar (destacada, e a lista desliza até ela)
    var currentID: String? = nil
    /// A fila desta pessoa: aparece primeiro, à parte
    var queued: [Video] = []
    @EnvironmentObject var browser: Browser
    @AppStorage(Pref.autoplay, store: TestMode.defaults) private var autoplay = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                        .lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                // reprodução automática à mão (num Mix toca sempre o seguinte, por isso não aparece)
                if currentID != nil {
                    Button { browser.shuffleQueueRest() } label: {
                        Image(systemName: "shuffle").font(.system(size: 13, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .help("Baralhar as músicas que faltam")
                    .accessibilityLabel("Baralhar as músicas que faltam")
                } else {
                    Toggle(isOn: $autoplay) {
                        Text("Automático").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help(autoplay ? "Reprodução automática ligada: o seguinte toca sozinho" : "Reprodução automática desligada")
                }
            }
            .padding(.horizontal, 8)
            // lista nativa: a fila reordena-se arrastando e cada vídeo sai deslizando dois dedos para a esquerda
            ScrollViewReader { proxy in
                List {
                    if !queued.isEmpty {
                        Section {
                            ForEach(queued) { v in
                                UpNextRow(video: v, queued: true)
                                    .id("q-" + v.id)
                                    .upNextListRow()
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) { browser.removeFromQueue(v) } label: {
                                            Label("Tirar da fila", systemImage: "minus.circle")
                                        }
                                    }
                            }
                            .onMove { from, to in browser.moveInQueue(from: from, to: to) }
                        } header: {
                            HStack {
                                Text("A tua fila · \(queued.count)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Limpar") { browser.clearQueue() }
                                    .buttonStyle(.borderless)
                                    .font(.system(size: 12))
                                    .help("Esvaziar a fila")
                            }
                            .padding(.horizontal, 8)
                            .help("Arrasta para mudar a ordem · desliza para a esquerda para tirar")
                        }
                    }
                    Section {
                        ForEach(Array(videos.enumerated()), id: \.element.id) { i, v in
                            UpNextRow(video: v, number: currentID == nil ? nil : i + 1, isCurrent: v.id == currentID)
                                .id(v.id)
                                .upNextListRow()
                        }
                    } header: {
                        if !queued.isEmpty {
                            // (o Divider numa lista fica na vertical: uma linha feita à mão)
                            Rectangle().fill(.primary.opacity(0.12)).frame(height: 1).padding(.horizontal, 8)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .contentMargins(.bottom, 24, for: .scrollContent)
                // a música que toca fica sempre à vista (com a anterior por cima): ao abrir, ao mudar de música
                // e quando a lista muda (o Mix cresce ou é baralhado — a lista recarregava e perdia o sítio).
                // No ciclo seguinte: logo a seguir à mudança as linhas novas ainda não existem.
                .onAppear { follow(proxy, animated: false) }
                .onChange(of: currentID) { follow(proxy, animated: true) }
                .onChange(of: videos.map(\.id)) { follow(proxy, animated: false) }
            }
        }
        .frame(width: LightLayout.sideWidth)
    }

    private func follow(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let c = currentID else { return }
        let target = videos.firstIndex { $0.id == c }.flatMap { $0 > 0 ? videos[$0 - 1].id : nil } ?? c
        DispatchQueue.main.async {
            if animated { withAnimation(.smooth(duration: 0.35)) { proxy.scrollTo(target, anchor: .top) } }
            else { proxy.scrollTo(target, anchor: .top) }
        }
        TestMode.log("MIXCOL segue \((videos.firstIndex { $0.id == c } ?? -1) + 1) de \(videos.count)")
    }
}

private extension View {
    /// Linha da lista "A seguir": sem separadores, sem fundo de seleção e sem margens extra
    func upNextListRow() -> some View {
        self.listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

struct UpNextRow: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    var number: Int? = nil
    var isCurrent = false
    var queued = false
    @StateObject private var hover = HoverState()

    var body: some View {
        Button { if !isCurrent { browser.open(video) } } label: {
            HStack(alignment: .top, spacing: 10) {
                if let number {
                    Group {
                        if isCurrent {
                            Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: !browser.player.paused)
                        } else {
                            Text("\(number)").monospacedDigit()
                        }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                    .frame(width: 20)
                    .padding(.top, 28)
                }
                Color.clear
                    .frame(width: 136, height: 76.5)
                    .overlay { RemoteImage(urls: video.thumbnailURLs, maxPixel: 288) }
                    .overlay(alignment: .bottomTrailing) {
                        if let b = video.badge { ThumbBadge(text: b, small: true) }
                    }
                    .overlay(alignment: .bottom) { ThumbProgress(video: video, small: true) }
                    .clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(video.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineSpacing(1)
                        .lineLimit(3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(video.channel)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .modifier(OpensChannel(video: video))
                        if !video.meta.isEmpty {
                            Text(HomeFeed.rowStats(video.meta)).accessibilityLabel(video.meta)
                                .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.trailing, hover.on && !isCurrent ? 18 : 0)   // o ⋮ aparece aqui em baixo: o título usa a largura toda
                }
                Spacer(minLength: 0)
            }
            .overlay(alignment: .bottomTrailing) {
                if !isCurrent { VideoMoreButton(video: video, queued: queued, visible: hover.on, restOpacity: 0).offset(x: 8, y: 4) }
            }
            .padding(8)
            .background(isCurrent ? Color.accentColor.opacity(0.14) : .primary.opacity(hover.on ? 0.06 : 0),
                        in: .rect(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .accessibilityValue(isCurrent ? L("A tocar") : (queued ? L("Na tua fila") : ""))
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .contextMenu { VideoMenuItems(video: video, queued: queued) }
        .help(video.title)
    }
}
