import Foundation
import WebKit

/// `WKWebView`에 기능별 `WKUserScript`와 `WKScriptMessageHandler`를 일관되게 등록하기 위한 공통 인터페이스
@MainActor
protocol WebViewFeatureBridge: AnyObject {
    var userScripts: [WKUserScript] { get }
    var scriptMessageHandlers: [(name: String, handler: WKScriptMessageHandler)] { get }
    func attach(to webView: WKWebView)
}

/// 번들 내 `.js` 리소스를 읽어 `WKUserScript`를 생성하고 JSON 설정 문자열을 직렬화하는 공용 헬퍼
enum WebScriptLoader {
    /// 번들에서 `.js` 파일 본문을 읽어 반환함
    static func loadJS(_ resourceName: String) -> String {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: "js"),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            assertionFailure("Missing bundled JS resource: \(resourceName).js")
            return ""
        }
        return content
    }

    /// 번들 `.js` 파일로 `WKUserScript`를 생성함
    static func makeUserScript(
        resourceName: String,
        injectionTime: WKUserScriptInjectionTime,
        forMainFrameOnly: Bool = false
    ) -> WKUserScript {
        WKUserScript(
            source: loadJS(resourceName),
            injectionTime: injectionTime,
            forMainFrameOnly: forMainFrameOnly
        )
    }

    /// Swift 딕셔너리/배열을 JS 인자로 안전하게 넘기기 위해 JSON 문자열로 직렬화함
    static func jsonString(_ object: Any) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return json
    }
}
