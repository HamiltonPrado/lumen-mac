import SwiftUI
import WebKit

/// Pré-visualização de um canal: com o rato parado na foto ou no nome, um cartão com a capa, os subscritores
/// e os três vídeos mais recentes. Um só pedido por canal, guardado 10 minutos em memória.
struct ChannelPeekData: Sendable {
    let info: ChannelInfo
    let videos: [Video]
}

@MainActor
final class ChannelPeekCache {
    static let shared = ChannelPeekCache()
    private var saved: [String: (date: Date, data: ChannelPeekData)] = [:]

    func data(path: String, name: String, store: WKWebsiteDataStore) async -> ChannelPeekData? {
        let key = path.lowercased()
        if let hit = saved[key], Date().timeIntervalSince(hit.date) < 600 { return hit.data }
        let (cookie, _) = await HomeFeed.cookieHeader(from: store)
        // o separador Vídeos traz também o cabeçalho do canal: chega um pedido
        guard !Task.isCancelled, let root = try? await HomeFeed.fetchRoot(path: path + "/videos", cookie: cookie) else { return nil }
        let data = await Task.detached(priority: .userInitiated) { () -> ChannelPeekData? in
            guard let info = HomeFeed.parseChannel(root) else { return nil }
            var videos = Array(HomeFeed.parse(root).prefix(3))
            for i in videos.indices {   // a página do canal não repete o canal em cada vídeo
                if videos[i].channel.isEmpty { videos[i].channel = info.title }
                if videos[i].channelPath == nil { videos[i].channelPath = path }
                if videos[i].avatar == nil { videos[i].avatar = info.avatar }
            }
            return ChannelPeekData(info: info, videos: videos)
        }.value
        guard let data else { return nil }
        if saved.count >= 40, let oldest = saved.min(by: { $0.value.date < $1.value.date })?.key { saved[oldest] = nil }
        saved[key] = (Date(), data)
        return data
    }
}

/// Abre depois de o rato ficar parado e fecha quando sai do nome e do próprio cartão
@MainActor
final class ChannelPeekState: ObservableObject {
    @Published var open = false
    @Published private(set) var data: ChannelPeekData?
    @Published private(set) var failed = false
    static var testOpened = false
    private var overLabel = false, overCard = false
    private var opening: Task<Void, Never>?, closing: Task<Void, Never>?

    func label(_ on: Bool, path: String, name: String, store: WKWebsiteDataStore) {
        overLabel = on
        guard on else { opening?.cancel(); opening = nil; closeSoon(); return }
        closing?.cancel()
        guard !open else { return }
        opening?.cancel()
        opening = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))   // só de passagem não abre nada
            guard !Task.isCancelled, self?.overLabel == true else { return }
            self?.data = nil; self?.failed = false
            self?.open = true
            let found = await ChannelPeekCache.shared.data(path: path, name: name, store: store)
            guard let self, self.open else { return }
            withAnimation(.easeOut(duration: 0.2)) { self.data = found; self.failed = found == nil }
        }
    }

    func card(_ on: Bool) {
        overCard = on
        if on { closing?.cancel() } else { closeSoon() }
    }

    /// Uma folga para o rato passar do nome para o cartão
    private func closeSoon() {
        closing?.cancel()
        closing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled, !self.overLabel, !self.overCard else { return }
            self.open = false
        }
    }

    func close() {
        opening?.cancel(); closing?.cancel(); opening = nil
        overLabel = false; overCard = false
        if open { open = false }
    }
}

struct ChannelPeekCard: View {
    let name: String
    let avatar: URL?
    let path: String
    let data: ChannelPeekData?
    let failed: Bool
    let openChannel: () -> Void
    let openVideo: (Video) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: openChannel) {
                VStack(alignment: .leading, spacing: 0) {
                    Rectangle().fill(.primary.opacity(0.08))
                        .frame(height: 72)
                        .overlay {
                            if let b = data?.info.banner {
                                RemoteImage(urls: [b], maxPixel: 720)
                            } else if let data {   // sem capa: as cores da foto, como na página do canal
                                ChannelAvatar(url: data.info.avatar, name: name, size: 88)
                                    .scaleEffect(5).blur(radius: 40).opacity(0.55)
                            }
                        }
                        .clipShape(.rect(cornerRadius: 10))
                        .padding([.horizontal, .top], 10)
                    HStack(spacing: 12) {
                        ChannelAvatar(url: data?.info.avatar ?? avatar, name: name, size: 48, channelPath: path)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(data?.info.title ?? name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                            ViewThatFits(in: .horizontal) {   // sem espaço para tudo, ficam só os subscritores
                                Text(subtitle).lineLimit(1)
                                Text(subtitle.components(separatedBy: " · ").first ?? "").lineLimit(1)
                            }
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Ver o canal %@", name))
            Divider().padding(.horizontal, 16)
            // sempre a mesma altura: o cartão não muda de tamanho quando os vídeos chegam
            VStack(alignment: .leading, spacing: 4) {
                if let data, !data.videos.isEmpty {
                    ForEach(data.videos) { v in PeekVideoRow(video: v) { openVideo(v) } }
                } else if failed || data != nil {
                    Text(failed ? L("Não foi possível carregar o canal.") : L("Este canal ainda não tem vídeos"))
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.08)).frame(width: 96, height: 54)
                            VStack(alignment: .leading, spacing: 6) {
                                RoundedRectangle(cornerRadius: 3).fill(.primary.opacity(0.08)).frame(width: 150, height: 12)
                                RoundedRectangle(cornerRadius: 3).fill(.primary.opacity(0.05)).frame(width: 90, height: 10)
                            }
                        }
                        .padding(6)
                    }
                    .shimmer()
                }
            }
            .frame(height: 206, alignment: .top)
            .padding(10)
        }
        .frame(width: 340)
    }

    /// Sem o @nome: o que interessa é quantos subscritores e vídeos tem
    private var subtitle: String {
        guard let s = data?.info.subtitle else { return " " }
        return s.components(separatedBy: " · ").filter { !$0.hasPrefix("@") }.joined(separator: " · ")
    }
}

private struct PeekVideoRow: View {
    let video: Video
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Color.clear.frame(width: 96, height: 54)
                    .overlay { RemoteImage(urls: video.thumbnailURLs, maxPixel: 240) }
                    .overlay(alignment: .bottomTrailing) { if let b = video.badge { ThumbBadge(text: b, small: true) } }
                    .overlay(alignment: .bottom) { ThumbProgress(video: video, small: true) }
                    .clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 3) {
                    Text(video.title).font(.system(size: 13, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                    if !video.meta.isEmpty {
                        Text(HomeFeed.rowStats(video.meta)).accessibilityLabel(video.meta)
                            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(.primary.opacity(hover.on ? 0.08 : 0), in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
    }
}
