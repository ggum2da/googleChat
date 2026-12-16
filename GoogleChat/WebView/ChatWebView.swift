import SwiftUI
import WebKit

struct ChatWebView: NSViewRepresentable {
    @ObservedObject var controller: WebViewController

    func makeNSView(context: Context) -> WKWebView {
        controller.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        // State is managed by WebViewController
    }
}
