import AppKit
import WebKit
import SwiftUI

struct WebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView {
        webView.unregisterDraggedTypes()   // um link largado em cima do vídeo é aberto pela app, não pela página
        return webView
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
