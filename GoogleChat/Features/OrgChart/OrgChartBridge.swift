import Foundation
import SwiftUI
import WebKit

/// Chrome 확장 프로그램(`Chat 조직도`)의 `chrome.*` API를 대체하고,
/// `WKWebView` 쿠키를 이용해 Google Sheets 조직도 CSV를 CORS 없이 내려받는 브리지
@MainActor
final class OrgChartBridge: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate, WebViewFeatureBridge {
    static let shared = OrgChartBridge()
    static let handlerName = "orgChartBridge"

    private static let allowedDomains = ["chosun.com", "chosunbiz.com"]

    /// 왼쪽 사이드바 조직도 트리 표시 여부
    @AppStorage("orgChartSidebarEnabled") var isSidebarEnabled: Bool = true {
        didSet {
            objectWillChange.send()
            notifySettingsChanged()
        }
    }

    /// 새 채팅 팝업 옆 조직도 선택 패널 표시 여부
    @AppStorage("orgChartPanelEnabled") var isPanelEnabled: Bool = true {
        didSet {
            objectWillChange.send()
            notifySettingsChanged()
        }
    }

    /// 현재 로그인된 계정이 조직도 허용 도메인(`chosun.com` / `chosunbiz.com`)인지 여부
    @Published private(set) var isAllowedUserDomain: Bool = false

    weak var webView: WKWebView?
    private var activeFrameInfos: [WKFrameInfo] = []
    private var sheetWebView: WKWebView?
    private var sheetNavigationContinuation: CheckedContinuation<Bool, Never>?
    private var sheetTimeoutTask: Task<Void, Never>?

    private override init() {
        super.init()
    }

    /// `WKUserContentController`에 주입할 조직도 통합 스크립트 (`chrome.*` shim + 확장 JS 번들)
    var userScript: WKUserScript {
        let configJSON = WebScriptLoader.jsonString([
            "handlerName": Self.handlerName,
            "enableSidebar": isSidebarEnabled,
            "enablePanel": isPanelEnabled,
            "allowedDomains": Self.allowedDomains
        ]) ?? "{}"
        let shim = "window.__ocShimConfig = \(configJSON);\n" + WebScriptLoader.loadJS("chrome_shim")
        let csvScript = WebScriptLoader.loadJS("csv")
            .replacingOccurrences(of: "export function ", with: "function ")
        let wrappedCsv = """
        (function() {
        \(csvScript)
        window.OC_CSV = { parseCsv, rowsToPeople, tablesToPeople, parseSheetUrl };
        })();
        """

        let orderedScripts = [
            "search",
            "cardView",
            "chatDom",
            "panel",
            "sidebar",
            "content"
        ].map { WebScriptLoader.loadJS($0) }

        let combined = ([
            "(function() {",
            "var host = window.location.hostname || '';",
            "var path = window.location.pathname || '';",
            "var isChat = (host === 'chat.google.com') || (host === 'mail.google.com' && path.indexOf('/chat') === 0);",
            "if (!isChat) return;",
            shim,
            wrappedCsv
        ] + orderedScripts + ["})();"]).joined(separator: "\n\n")

        return WKUserScript(source: combined, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
    }

    var userScripts: [WKUserScript] { [userScript] }

    var scriptMessageHandlers: [(name: String, handler: WKScriptMessageHandler)] {
        [(Self.handlerName, self)]
    }

    func attach(to webView: WKWebView) {
        self.webView = webView
    }

    /// 설정 변경 시 열려 있는 웹뷰(메인 프레임 및 하위 프레임)에 즉시 반영함
    func notifySettingsChanged() {
        guard let webView else { return }
        let sidebarVal = isSidebarEnabled ? "true" : "false"
        let panelVal = isPanelEnabled ? "true" : "false"
        let js = "if (window.__ocApplySettings) { window.__ocApplySettings({ enableSidebar: \(sidebarVal), enablePanel: \(panelVal) }); }"
        webView.evaluateJavaScript(js, completionHandler: nil)
        for frame in activeFrameInfos {
            webView.evaluateJavaScript(js, in: frame, in: .page, completionHandler: nil)
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.handlerName,
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else {
            return
        }

        if type == "accountStatus" {
            let email = (body["email"] as? String) ?? ""
            isAllowedUserDomain = isAllowedEmail(email)
            return
        }

        if type == "fetchOrgCsv", let reqId = body["reqId"] as? Int {
            let email = (body["email"] as? String) ?? ""
            let targetWebView = message.webView ?? self.webView
            let frameInfo = message.frameInfo
            if !activeFrameInfos.contains(where: { $0 === frameInfo }) {
                activeFrameInfos.append(frameInfo)
            }
            Task {
                await handleFetchOrgCsv(reqId: reqId, email: email, webView: targetWebView, frameInfo: frameInfo)
            }
        }
    }

    private func isAllowedEmail(_ email: String) -> Bool {
        let lower = email.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return Self.allowedDomains.contains { lower.hasSuffix("@\($0)") }
    }

    private func handleFetchOrgCsv(reqId: Int, email: String, webView: WKWebView?, frameInfo: WKFrameInfo) async {
        guard isAllowedEmail(email) else {
            sendBridgeResponse(reqId: reqId, payload: [
                "ok": false,
                "code": "DOMAIN",
                "error": "chosun.com / chosunbiz.com 계정에서만 조직도를 사용할 수 있습니다."
            ], webView: webView, frameInfo: frameInfo)
            return
        }

        do {
            try await ensureDocsSessionReady(forceReload: false)
            let payload: [String: Any]
            do {
                payload = try await fetchAllCsvPayload(email: email)
            } catch let error as OrgFetchError where error.code == "AUTH" {
                // 장시간 실행으로 docs.google.com 쿠키만 만료된 경우 SSO 세션을 강제 재발급받아 1회 재시도함
                try await ensureDocsSessionReady(forceReload: true)
                payload = try await fetchAllCsvPayload(email: email)
            }
            sendBridgeResponse(reqId: reqId, payload: payload, webView: webView, frameInfo: frameInfo)
        } catch let error as OrgFetchError {
            sendBridgeResponse(reqId: reqId, payload: [
                "ok": false,
                "code": error.code,
                "error": error.message
            ], webView: webView, frameInfo: frameInfo)
        } catch {
            sendBridgeResponse(reqId: reqId, payload: [
                "ok": false,
                "code": "FETCH",
                "error": "조직도 시트 조회 오류: \(error.localizedDescription)"
            ], webView: webView, frameInfo: frameInfo)
        }
    }

    private func sendBridgeResponse(reqId: Int, payload: [String: Any], webView: WKWebView?, frameInfo: WKFrameInfo) {
        guard let webView,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        let js = "window.__ocResolveBridge && window.__ocResolveBridge(\(reqId), \(json));"
        webView.evaluateJavaScript(js, in: frameInfo, in: .page, completionHandler: nil)
    }

    private func fetchAllWebViewCookies() async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
    }

    private struct OrgFetchError: Error {
        let code: String
        let message: String
    }

    private func getOrCreateSheetWebView() -> WKWebView {
        if let sheetWebView { return sheetWebView }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.customUserAgent = self.webView?.customUserAgent
            ?? "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        wv.navigationDelegate = self
        self.sheetWebView = wv
        return wv
    }

    private func fetchAllCsvPayload(email: String) async throws -> [String: Any] {
        let cookies = await fetchAllWebViewCookies()
        async let companyCsv = fetchSheetCsv(gid: URLManager.OrgChart.companyGid, email: email, cookies: cookies)
        async let deptCsv = fetchSheetCsv(gid: URLManager.OrgChart.deptGid, email: email, cookies: cookies)
        async let empCsv = fetchSheetCsv(gid: URLManager.OrgChart.empGid, email: email, cookies: cookies)

        return [
            "ok": true,
            "companyCsv": try await companyCsv,
            "deptCsv": try await deptCsv,
            "empCsv": try await empCsv
        ]
    }

    private func ensureDocsSessionReady(forceReload: Bool) async throws {
        let wv = getOrCreateSheetWebView()
        if !forceReload, wv.url?.host?.lowercased() == "docs.google.com" {
            return
        }
        guard let entryURL = URLManager.OrgChart.htmlViewURL else {
            throw OrgFetchError(code: "FETCH", message: "잘못된 조직도 시트 주소입니다.")
        }

        let reachedDocs: Bool = await withCheckedContinuation { continuation in
            self.sheetNavigationContinuation = continuation
            self.sheetTimeoutTask?.cancel()
            self.sheetTimeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                await MainActor.run {
                    self?.completeSheetNavigation(success: false)
                }
            }
            wv.load(URLRequest(url: entryURL))
        }

        if !reachedDocs {
            throw OrgFetchError(code: "AUTH", message: "조직도 시트 접근 권한이 없거나 Google 로그인이 필요합니다.")
        }
    }

    private func completeSheetNavigation(success: Bool) {
        sheetTimeoutTask?.cancel()
        sheetTimeoutTask = nil
        if let continuation = sheetNavigationContinuation {
            sheetNavigationContinuation = nil
            continuation.resume(returning: success)
        }
    }

    private func fetchSheetCsv(gid: String, email: String, cookies: [HTTPCookie]) async throws -> String {
        let urls = URLManager.OrgChart.csvCandidateURLs(gid: gid, email: email)

        var lastError = OrgFetchError(code: "FETCH", message: "조직도 시트를 가져오지 못했습니다.")
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        if let storage = config.httpCookieStorage {
            for cookie in cookies {
                storage.setCookie(cookie)
            }
        }
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        for url in urls {
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.setValue(
                self.webView?.customUserAgent
                    ?? "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
                forHTTPHeaderField: "User-Agent"
            )

            do {
                let (data, response) = try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if !(200...299).contains(status) {
                    lastError = OrgFetchError(code: "FETCH", message: "시트 요청 실패 (HTTP \(status)). 공유 권한을 확인하세요.")
                    continue
                }

                let text = decodeCsvData(data)
                let trimmedLower = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32).lowercased()
                if trimmedLower.hasPrefix("<!doctype") || trimmedLower.hasPrefix("<html") {
                    lastError = OrgFetchError(code: "AUTH", message: "조직도 시트 접근 권한이 없거나 Google 로그인이 필요합니다.")
                    continue
                }
                return text
            } catch {
                lastError = OrgFetchError(code: "FETCH", message: "네트워크 오류: \(error.localizedDescription)")
            }
        }

        throw lastError
    }

    private func decodeCsvData(_ data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        let eucKrEncoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.EUC_KR.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: eucKrEncoding)) ?? ""
    }

    // MARK: - WKNavigationDelegate (sheetWebView)

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === sheetWebView else { return }
        if webView.url?.host?.lowercased() == "docs.google.com" {
            completeSheetNavigation(success: true)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === sheetWebView else { return }
        completeSheetNavigation(success: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === sheetWebView else { return }
        completeSheetNavigation(success: false)
    }
}
