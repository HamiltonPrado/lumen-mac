import AppKit
import SwiftUI

/// Linha de vídeo nas sugestões: miniatura, título e canal.
struct SuggestVideoRow: View {
    let video: Video
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Color.clear
                    .frame(width: 48, height: 27)
                    .overlay { RemoteImage(urls: [video.thumbnail ?? Video.fallbackThumb(video.id)], maxPixel: 96) }
                    .clipShape(.rect(cornerRadius: 4))
                VStack(alignment: .leading, spacing: 0) {
                    Text(video.title).lineLimit(1)
                    if !video.channel.isEmpty {
                        Text(video.channel).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
}
