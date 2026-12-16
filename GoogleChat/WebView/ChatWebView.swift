import SwiftUI
import WebKit

/// `WebViewController`가 관리하는 `WKWebView`를 SwiftUI 뷰 계층에 연결하는 래퍼
struct ChatWebView: NSViewRepresentable {
    @ObservedObject var controller: WebViewController

    func makeNSView(context: Context) -> WKWebView {
        controller.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        // State is managed by WebViewController
    }
}
