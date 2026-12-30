import Foundation
import SwiftUI
import WebKit

/// Chrome 확장 프로그램(`Chat 조직도`)의 `chrome.*` API를 대체하고,
/// `WKWebView` 쿠키를 이용해 Google Sheets 조직도 CSV를 CORS 없이 내려받는 브리지
@MainActor
final class OrgChartBridge: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = OrgChartBridge()
    static let handlerName = "orgChartBridge"

    private static let sheetId = "1hDCKUH7yM4xWWuVNjPMN1WG8-uN0Cpa1RnuuJ0tcTOU"
    private static let companyGid = "0"
    private static let deptGid = "1767351025"
    private static let empGid = "572349351"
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
        let shim = buildShimScript()
        let csvScript = loadBundledJS("csv")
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
        ].map { loadBundledJS($0) }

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

    private func loadBundledJS(_ name: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return ""
        }
        return content
    }

    private func buildShimScript() -> String {
        let sidebarVal = isSidebarEnabled ? "true" : "false"
        let panelVal = isPanelEnabled ? "true" : "false"

        return """
        if (window.__ocShimInstalled) return;
        window.__ocShimInstalled = true;

        var __ocPending = new Map();
        var __ocSeq = 1;
        var __ocStorageListeners = [];
        var __ocMessageListeners = [];
        var __ocUserSettings = { enableSidebar: \(sidebarVal), enablePanel: \(panelVal) };
        var __ocEffectiveSettings = { enableSidebar: false, enablePanel: false };
        var __ocCacheKey = 'chosunbiz_org_v1';
        var __ocCacheTTL = 60 * 60 * 1000;
        var __ocAllowedDomains = ['chosun.com', 'chosunbiz.com'];

        window.__ocResolveBridge = function(reqId, payload) {
            var fn = __ocPending.get(reqId);
            if (!fn) return;
            __ocPending.delete(reqId);
            fn(payload);
        };

        function isAllowedDomain(email) {
            if (!email || typeof email !== 'string') return false;
            var lower = email.toLowerCase().trim();
            return __ocAllowedDomains.some(function(domain) {
                return lower.endsWith('@' + domain);
            });
        }

        var __ocLastReportedEmail = null;

        function reportAccountStatus(email) {
            var normalized = (email || '').toLowerCase().trim();
            if (normalized === __ocLastReportedEmail) return;
            __ocLastReportedEmail = normalized;
            try {
                window.webkit.messageHandlers.\(Self.handlerName).postMessage({
                    type: 'accountStatus',
                    email: normalized
                });
            } catch (_) {}
        }

        function emitEffectiveSettings() {
            var currentEmail = detectCurrentEmail();
            reportAccountStatus(currentEmail);
            var allowed = isAllowedDomain(currentEmail);
            var targetSidebar = allowed && __ocUserSettings.enableSidebar;
            var targetPanel = allowed && __ocUserSettings.enablePanel;
            var changes = {};
            if (targetSidebar !== __ocEffectiveSettings.enableSidebar) {
                changes.enableSidebar = { oldValue: __ocEffectiveSettings.enableSidebar, newValue: targetSidebar };
                __ocEffectiveSettings.enableSidebar = targetSidebar;
            }
            if (targetPanel !== __ocEffectiveSettings.enablePanel) {
                changes.enablePanel = { oldValue: __ocEffectiveSettings.enablePanel, newValue: targetPanel };
                __ocEffectiveSettings.enablePanel = targetPanel;
            }
            if (Object.keys(changes).length > 0) {
                __ocStorageListeners.forEach(function(cb) {
                    try { cb(changes, 'sync'); } catch (_) {}
                });
            }
        }

        window.__ocApplySettings = function(next) {
            if (typeof next.enableSidebar === 'boolean') {
                __ocUserSettings.enableSidebar = next.enableSidebar;
            }
            if (typeof next.enablePanel === 'boolean') {
                __ocUserSettings.enablePanel = next.enablePanel;
            }
            emitEffectiveSettings();
        };

        function readLocal(key, fallback) {
            try {
                var raw = localStorage.getItem('__oc_local_' + key);
                return raw ? JSON.parse(raw) : fallback;
            } catch (_) {
                return fallback;
            }
        }

        function writeLocal(key, value) {
            try {
                localStorage.setItem('__oc_local_' + key, JSON.stringify(value));
            } catch (_) {}
        }

        function extractEmailFromText(text) {
            if (!text || typeof text !== 'string') return '';
            var match = text.match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}/);
            return match ? match[0].toLowerCase() : '';
        }

        function detectEmailInDoc(doc) {
            if (!doc) return '';
            try {
                var prioritySelectors = [
                    'a[aria-label*="Google 계정:"]',
                    'a[aria-label*="Google Account:"]',
                    '[data-email]',
                    'a[aria-label*="@"]',
                    'button[aria-label*="@"]',
                    '[aria-label*="@"]'
                ];
                for (var s = 0; s < prioritySelectors.length; s++) {
                    var els = doc.querySelectorAll(prioritySelectors[s]);
                    for (var i = 0; i < els.length; i++) {
                        var raw = els[i].getAttribute('data-email') || els[i].getAttribute('aria-label') || '';
                        var found = extractEmailFromText(raw);
                        if (found) return found;
                    }
                }
            } catch (_) {}
            return '';
        }

        function detectCurrentEmail() {
            var localEmail = detectEmailInDoc(document);
            if (localEmail) return localEmail;
            try {
                if (window.top && window.top !== window && window.top.document) {
                    var topEmail = detectEmailInDoc(window.top.document);
                    if (topEmail) return topEmail;
                }
            } catch (_) {}
            try {
                var wiz = window.WIZ_global_data || (window.top && window.top.WIZ_global_data);
                if (wiz && typeof wiz === 'object') {
                    var keys = Object.keys(wiz);
                    for (var k = 0; k < keys.length; k++) {
                        var val = wiz[keys[k]];
                        if (typeof val === 'string' && val.indexOf('@') !== -1) {
                            var found = extractEmailFromText(val);
                            if (found) return found;
                        }
                    }
                }
            } catch (_) {}
            return '';
        }

        var __ocWatchCount = 0;
        var __ocWatchTimer = setInterval(function() {
            __ocWatchCount++;
            emitEffectiveSettings();
            if (detectCurrentEmail() || __ocWatchCount >= 30) {
                clearInterval(__ocWatchTimer);
            }
        }, 500);

        function handleGetOrg(force, cb) {
            var email = detectCurrentEmail();
            if (!isAllowedDomain(email)) {
                cb({ ok: false, code: 'DOMAIN', error: 'chosun.com / chosunbiz.com 계정에서만 조직도를 사용할 수 있습니다.' });
                return;
            }
            if (!force) {
                var cached = readLocal('orgCache', null);
                if (cached && cached.key === __ocCacheKey && (Date.now() - cached.at) < __ocCacheTTL) {
                    cb({ ok: true, people: cached.people, warnings: cached.warnings || [], updatedAt: cached.at, cached: true });
                    return;
                }
            }
            var reqId = __ocSeq++;
            __ocPending.set(reqId, function(res) {
                if (!res || !res.ok) {
                    cb(res || { ok: false, code: 'FETCH', error: '조직도 데이터를 불러오지 못했습니다.' });
                    return;
                }
                try {
                    var csv = window.OC_CSV;
                    var parsed = csv.tablesToPeople(
                        csv.parseCsv(res.deptCsv || ''),
                        csv.parseCsv(res.empCsv || ''),
                        res.companyCsv ? csv.parseCsv(res.companyCsv) : null
                    );
                    var at = Date.now();
                    writeLocal('orgCache', { key: __ocCacheKey, at: at, people: parsed.people, warnings: parsed.warnings });
                    cb({ ok: true, people: parsed.people, warnings: parsed.warnings, updatedAt: at, cached: false });
                } catch (e) {
                    cb({ ok: false, code: 'PARSE', error: '조직도 파싱 오류: ' + (e && e.message ? e.message : String(e)) });
                }
            });
            try {
                window.webkit.messageHandlers.\(Self.handlerName).postMessage({
                    type: 'fetchOrgCsv',
                    reqId: reqId,
                    email: detectCurrentEmail()
                });
            } catch (e) {
                __ocPending.delete(reqId);
                cb({ ok: false, code: 'BRIDGE', error: '네이티브 브리지 연결 오류' });
            }
        }

        window.chrome = {
            runtime: {
                id: 'googlechat-native-orgchart',
                lastError: null,
                sendMessage: function(msg, cb) {
                    if (!msg) { if (cb) cb({ ok: false, error: 'empty' }); return; }
                    if (msg.type === 'getOrg') {
                        handleGetOrg(!!msg.force, cb || function() {});
                        return;
                    }
                    if (msg.type === 'getAccount') {
                        var currentEmail = detectCurrentEmail();
                        cb && cb({ ok: true, email: currentEmail, sample: false, domain: 'chosunbiz.com' });
                        return;
                    }
                    if (cb) cb({ ok: false, error: 'unknown message' });
                },
                onMessage: {
                    addListener: function(fn) { __ocMessageListeners.push(fn); }
                }
            },
            storage: {
                sync: {
                    get: function(defaults) {
                        var allowed = isAllowedDomain(detectCurrentEmail());
                        __ocEffectiveSettings.enableSidebar = allowed && __ocUserSettings.enableSidebar;
                        __ocEffectiveSettings.enablePanel = allowed && __ocUserSettings.enablePanel;
                        var out = Object.assign({}, defaults || {});
                        if ('enableSidebar' in out) out.enableSidebar = __ocEffectiveSettings.enableSidebar;
                        if ('enablePanel' in out) out.enablePanel = __ocEffectiveSettings.enablePanel;
                        return Promise.resolve(out);
                    },
                    set: function() { return Promise.resolve(); },
                    remove: function() { return Promise.resolve(); }
                },
                local: {
                    get: function(keys) {
                        var out = {};
                        var list = Array.isArray(keys) ? keys : [keys];
                        list.forEach(function(k) { out[k] = readLocal(k, undefined); });
                        return Promise.resolve(out);
                    },
                    set: function(obj) {
                        if (obj && typeof obj === 'object') {
                            Object.keys(obj).forEach(function(k) { writeLocal(k, obj[k]); });
                        }
                        return Promise.resolve();
                    }
                },
                onChanged: {
                    addListener: function(fn) { __ocStorageListeners.push(fn); }
                }
            }
        };
        """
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
        async let companyCsv = fetchSheetCsv(gid: Self.companyGid, email: email, cookies: cookies)
        async let deptCsv = fetchSheetCsv(gid: Self.deptGid, email: email, cookies: cookies)
        async let empCsv = fetchSheetCsv(gid: Self.empGid, email: email, cookies: cookies)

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
        guard let entryURL = URL(string: "https://docs.google.com/spreadsheets/d/\(Self.sheetId)/htmlview") else {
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
        let auQuery = email.isEmpty ? "" : "&authuser=\(email.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? email)"
        let urls = [
            "https://docs.google.com/spreadsheets/d/\(Self.sheetId)/export?format=csv&gid=\(gid)\(auQuery)",
            "https://docs.google.com/spreadsheets/d/\(Self.sheetId)/gviz/tq?tqx=out:csv&gid=\(gid)\(auQuery)"
        ]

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

        for urlString in urls {
            guard let url = URL(string: urlString) else { continue }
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
