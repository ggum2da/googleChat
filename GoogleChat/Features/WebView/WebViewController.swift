import AppKit
import Combine
import Foundation
import WebKit

/// Google 로그인 세션 확인 결과 상태
enum AuthState: Equatable {
    case checking
    case needsLogin
    case authenticated
}

/// `WKWebView`의 생명주기, 탐색 정책, 로그인 세션, 다크모드, 팝업·파일 업/다운로드를 통합 관리하는 컨트롤러
@MainActor
final class WebViewController: NSObject, ObservableObject {
    /// Google Chat 기본 진입 URL
    static let homeURL = URLManager.Web.home
    /// 미로그인 시 먼저 표시할 Google 로그인 URL (로그인 후 Google Chat으로 자동 리다이렉트)
    static let loginURL = URLManager.Web.login
    /// 툴바 캘린더 버튼에서 사용하는 Google 캘린더 URL
    static let calendarURL = URLManager.Web.calendar
    /// 툴바 회의실 예약 버튼에서 사용하는 예약 페이지 URL
    static let meetingRoomURL = URLManager.Web.meetingRoom

    /// Google 로그인 세션 유무를 판별하기 위한 주요 인증 쿠키 목록
    private static let sessionCookieNames: Set<String> = [
        "SID", "HSID", "SSID", "SAPISID", "__Secure-1PSID", "__Secure-3PSID"
    ]

    /// Google 로그인 호환성을 위한 macOS Safari User-Agent
    private static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private static var internalHosts: Set<String> { URLManager.Web.internalHosts }
    private static var authHosts: Set<String> { URLManager.Web.authHosts }

    /// 현재 페이지 로딩 여부
    @Published var isLoading: Bool = false
    /// 페이지 로딩 진행률 (0.0 ~ 1.0)
    @Published var estimatedProgress: Double = 0.0
    /// 뒤로 가기 가능 여부
    @Published var canGoBack: Bool = false
    /// 앞으로 가기 가능 여부
    @Published var canGoForward: Bool = false
    /// 창 제목에 고정 표시되는 앱 타이틀
    let pageTitle: String = "Google Chat for Chosunbiz"
    /// 웹뷰 확대/축소 배율
    @Published var pageZoom: CGFloat = 1.0
    /// 현재 Google 로그인 세션 상태
    @Published private(set) var authState: AuthState = .checking

    /// 앱의 메인 `WKWebView` 인스턴스
    let webView: WKWebView
    /// 메시지 전송·수신 및 채팅방 진입 시 채팅 스크롤 컨테이너(`div[jsname="iyUusd"]`)의 스크롤 앵커링을 방지하고 맨 아래로 유지하는 스크립트
    private static var scrollFixUserScript: WKUserScript {
        WebScriptLoader.makeUserScript(resourceName: "scroll_fix", injectionTime: .atDocumentEnd)
    }

    /// `- ` 입력 또는 서식 버튼 클릭으로 글머리/번호 목록(`<ul>`/`<ol>`)이 생성될 때 WebKit에서 커서가 리스트 앞쪽으로 튀는 현상을 보정하는 스크립트
    private static var listCursorFixUserScript: WKUserScript {
        WebScriptLoader.makeUserScript(resourceName: "list_cursor_fix", injectionTime: .atDocumentEnd)
    }

    /// Google OAuth 등 프로그래밍 방식 팝업을 담는 보조 창 목록
    private var popupWindows: [NSWindow] = []
    private var observations: [NSKeyValueObservation] = []
    private var hasLoadedInitialURL = false
    private var currentAppearance: AppAppearance = .system
    private var currentChatFontScale: Double = 1.0

    private let featureBridges: [any WebViewFeatureBridge] = [
        NotificationBridge.shared,
        OrgChartBridge.shared
    ]

    override init() {
        let contentController = WKUserContentController()
        contentController.addUserScript(Self.scrollFixUserScript)
        contentController.addUserScript(Self.listCursorFixUserScript)
        for bridge in featureBridges {
            for script in bridge.userScripts {
                contentController.addUserScript(script)
            }
            for item in bridge.scriptMessageHandlers {
                contentController.add(item.handler, name: item.name)
            }
        }

        let preferences = WKPreferences()
        preferences.javaScriptCanOpenWindowsAutomatically = true

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.userContentController = contentController
        configuration.preferences = preferences
        configuration.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = Self.safariUserAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isInspectable = true
        self.webView = webView

        super.init()

        for bridge in featureBridges {
            bridge.attach(to: webView)
        }
        webView.navigationDelegate = self
        webView.uiDelegate = self
        setupObservers()
    }

    private func setupObservers() {
        observations = [
            webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
                Task { @MainActor in
                    self?.isLoading = webView.isLoading
                }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
                Task { @MainActor in
                    self?.estimatedProgress = webView.estimatedProgress
                }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] webView, _ in
                Task { @MainActor in
                    self?.canGoBack = webView.canGoBack
                }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] webView, _ in
                Task { @MainActor in
                    self?.canGoForward = webView.canGoForward
                }
            }
        ]
    }

    /// 앱 시작 시 1회 실행되며, 유효한 Google 로그인 세션 여부를 검사해 홈 또는 로그인 화면을 로드함
    func loadInitialIfNeeded() {
        guard !hasLoadedInitialURL else { return }
        hasLoadedInitialURL = true
        authState = .checking

        Task {
            let hasSession = await hasValidGoogleSession()
            if hasSession {
                updateAuthState(.authenticated)
                loadHome(trackAnalytics: false)
            } else {
                updateAuthState(.needsLogin)
                loadLogin()
            }
        }
    }

    /// 로그인 상태 전환 시 중복을 제외하고 Analytics 이벤트를 기록함
    private func updateAuthState(_ newState: AuthState) {
        guard authState != newState else { return }
        authState = newState
        switch newState {
        case .authenticated:
            AnalyticsService.logAuthState("authenticated")
        case .needsLogin:
            AnalyticsService.logAuthState("needs_login")
        case .checking:
            break
        }
    }

    /// Google Chat 홈(`chat.google.com`)으로 이동함
    func loadHome(trackAnalytics: Bool = true) {
        if trackAnalytics {
            AnalyticsService.logNavigation("home")
        }
        webView.load(URLRequest(url: Self.homeURL))
    }

    /// Google 로그인 페이지(`accounts.google.com`)로 이동함
    func loadLogin() {
        webView.load(URLRequest(url: Self.loginURL))
    }

    /// 모든 웹뷰 쿠키/저장소를 초기화하고 로그인 화면으로 돌아감
    func signOut() {
        let store = WKWebsiteDataStore.default()
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor in
                NSApp.dockTile.badgeLabel = nil
                self?.updateAuthState(.needsLogin)
                self?.loadLogin()
            }
        }
    }

    /// `WKHTTPCookieStore`에 만료되지 않은 `.google.com` 로그인 세션 쿠키가 있는지 비동기로 확인함
    private func hasValidGoogleSession() async -> Bool {
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
        let now = Date()
        return cookies.contains { cookie in
            let domain = cookie.domain.lowercased()
            let isGoogleDomain = domain == "google.com" || domain.hasSuffix(".google.com")
            let isNotExpired = cookie.expiresDate == nil || cookie.expiresDate! > now
            return isGoogleDomain
                && Self.sessionCookieNames.contains(cookie.name)
                && !cookie.value.isEmpty
                && isNotExpired
        }
    }

    func loadCalendar() {
        AnalyticsService.logNavigation("calendar")
        webView.load(URLRequest(url: Self.calendarURL))
    }

    /// 회의실 예약 페이지(`devhub.chosun.com`)로 이동함
    func loadMeetingRoom() {
        AnalyticsService.logNavigation("meeting_room")
        webView.load(URLRequest(url: Self.meetingRoomURL))
    }

    func reload() {
        webView.reload()
    }

    func goBack() {
        if webView.canGoBack {
            webView.goBack()
        }
    }

    func goForward() {
        if webView.canGoForward {
            webView.goForward()
        }
    }

    func zoomIn() {
        pageZoom = min(pageZoom + 0.1, 2.0)
        webView.pageZoom = pageZoom
    }

    func zoomOut() {
        pageZoom = max(pageZoom - 0.1, 0.5)
        webView.pageZoom = pageZoom
    }

    func resetZoom() {
        pageZoom = 1.0
        webView.pageZoom = 1.0
    }

    func openCurrentInBrowser() {
        AnalyticsService.logNavigation("open_in_browser")
        let url = webView.url ?? Self.homeURL
        NSWorkspace.shared.open(url)
    }

    /// 앱의 화면 모드(시스템/라이트/다크)를 웹뷰의 `appearance`, 배경색, `colorScheme`에 동기화함
    func applyAppearance(_ appearance: AppAppearance) {
        currentAppearance = appearance
        webView.appearance = appearance.nsAppearance

        let isDark: Bool
        switch appearance {
        case .dark:
            isDark = true
        case .light:
            isDark = false
        case .system:
            isDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }

        webView.underPageBackgroundColor = isDark
            ? NSColor(red: 0.12, green: 0.12, blue: 0.13, alpha: 1.0)
            : .white

        let colorSchemeValue = isDark ? "dark" : "light"
        let script = "document.documentElement.style.colorScheme = '\(colorSchemeValue)';"
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    /// 채팅 메시지 영역(`div[jsname="iyUusd"]`)의 글자 크기 배율을 CSS로 적용함
    func applyChatFontScale(_ scale: Double) {
        let clampedScale = min(max(scale, 0.8), 1.5)
        currentChatFontScale = clampedScale

        let script = """
        (function() {
            var styleId = 'gc-chat-font-scale';
            var style = document.getElementById(styleId);
            var scale = \(clampedScale);
            if (Math.abs(scale - 1.0) < 0.001) {
                if (style) style.remove();
                return;
            }
            if (!style) {
                style = document.createElement('style');
                style.id = styleId;
                (document.head || document.documentElement).appendChild(style);
            }
            style.textContent = 'div[jsname="iyUusd"] { zoom: ' + scale + ' !important; }';
        })();
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    private func isAuthURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return Self.authHosts.contains(host)
    }

    private func isInternalURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        if scheme == "about" || scheme == "data" || scheme == "blob" {
            return true
        }
        guard scheme == "https" || scheme == "http",
              let host = url.host?.lowercased() else {
            return false
        }

        if Self.internalHosts.contains(host) {
            return true
        }
        if host == "mail.google.com" && url.path.hasPrefix("/chat") {
            return true
        }
        return false
    }

    private func isGoogleEcosystemHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "google.com"
            || host.hasSuffix(".google.com")
            || host.hasSuffix(".gstatic.com")
            || host.hasSuffix(".googleusercontent.com")
    }

    /// Google 안전 리다이렉트(`google.com/url?q=...`)에서 실제 목적지 URL을 추출함
    private func unwrapGoogleRedirectURL(_ url: URL) -> URL {
        guard let host = url.host?.lowercased(),
              (host == "www.google.com" || host == "google.com"),
              url.path == "/url",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let rawTarget = items.first(where: { $0.name == "q" || $0.name == "url" })?.value,
              let targetURL = URL(string: rawTarget),
              let scheme = targetURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return url
        }
        return targetURL
    }

    /// Google Chat/Drive 첨부파일 및 이미지 다운로드 요청 URL인지 판별함
    private func isAttachmentDownloadURL(_ url: URL) -> Bool {
        let lowerPath = url.path.lowercased()
        if lowerPath.contains("get_attachment_url") || lowerPath.hasSuffix("/download") {
            return true
        }
        if let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
            for item in items {
                let name = item.name.lowercased()
                let value = (item.value ?? "").lowercased()
                if (name == "download" && (value.isEmpty || value == "1" || value == "true"))
                    || (name == "export" && value == "download")
                    || (name == "disposition" && value == "attachment")
                    || name == "attid" {
                    return true
                }
            }
        }
        return false
    }

    /// HTTP 응답 헤더의 `Content-Disposition`이 `attachment`인지 확인함
    private func hasAttachmentContentDisposition(_ response: URLResponse) -> Bool {
        guard let http = response as? HTTPURLResponse else { return false }
        for (key, value) in http.allHeaderFields {
            if String(describing: key).lowercased() == "content-disposition",
               String(describing: value).lowercased().contains("attachment") {
                return true
            }
        }
        return false
    }

    /// 외부 브라우저로 넘긴 보조 팝업 창이 빈 화면으로 남지 않도록 닫음
    private func closePopupIfNeeded(for targetWebView: WKWebView) {
        guard targetWebView !== self.webView,
              let index = popupWindows.firstIndex(where: { $0.contentView === targetWebView }) else {
            return
        }
        let window = popupWindows.remove(at: index)
        window.close()
    }
}

// MARK: - WKNavigationDelegate

extension WebViewController: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }

        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let resolvedURL = unwrapGoogleRedirectURL(url)

        // Allow non-main-frame requests (iframes, embeds, etc.)
        if let targetFrame = navigationAction.targetFrame, !targetFrame.isMainFrame {
            decisionHandler(.allow)
            return
        }

        let isInAuthFlow = authState != .authenticated
            || (webView.url.map { isAuthURL($0) } ?? false)
            || isAuthURL(resolvedURL)

        // Open external links in the default macOS browser (skip non-link redirects during login/SSO flow)
        if !isInternalURL(resolvedURL) {
            if navigationAction.navigationType == .linkActivated {
                NSWorkspace.shared.open(resolvedURL)
                closePopupIfNeeded(for: webView)
                decisionHandler(.cancel)
                return
            }
            if !isInAuthFlow && (!isGoogleEcosystemHost(resolvedURL) || resolvedURL != url) {
                NSWorkspace.shared.open(resolvedURL)
                closePopupIfNeeded(for: webView)
                decisionHandler(.cancel)
                return
            }
        }

        decisionHandler(.allow)
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if !navigationResponse.canShowMIMEType || hasAttachmentContentDisposition(navigationResponse.response) {
            closePopupIfNeeded(for: webView)
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        closePopupIfNeeded(for: webView)
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        closePopupIfNeeded(for: webView)
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyAppearance(currentAppearance)
        applyChatFontScale(currentChatFontScale)
        guard webView === self.webView else { return }
        if let url = webView.url, let host = url.host?.lowercased() {
            if host == "chat.google.com" || host == "calendar.google.com" {
                updateAuthState(.authenticated)
            } else if isAuthURL(url) {
                updateAuthState(.needsLogin)
            }
        }
    }
}

// MARK: - WKUIDelegate

extension WebViewController: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.shouldPerformDownload {
            webView.startDownload(using: navigationAction.request) { [weak self] download in
                download.delegate = self
            }
            return nil
        }

        if let url = navigationAction.request.url {
            let resolvedURL = unwrapGoogleRedirectURL(url)
            if isAttachmentDownloadURL(resolvedURL) {
                webView.startDownload(using: URLRequest(url: resolvedURL)) { [weak self] download in
                    download.delegate = self
                }
                return nil
            }
            if navigationAction.navigationType == .linkActivated && !isAuthURL(resolvedURL) {
                NSWorkspace.shared.open(resolvedURL)
                return nil
            }
            if !isInternalURL(resolvedURL) && (!isGoogleEcosystemHost(resolvedURL) || resolvedURL != url) {
                NSWorkspace.shared.open(resolvedURL)
                return nil
            }
        }

        // Allow programmatic popups (e.g. Google Auth / Workspace Companion) with shared configuration
        let popupWebView = WKWebView(frame: NSRect(x: 0, y: 0, width: 520, height: 640), configuration: configuration)
        popupWebView.customUserAgent = Self.safariUserAgent
        popupWebView.navigationDelegate = self
        popupWebView.uiDelegate = self

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 640),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Google"
        window.contentView = popupWebView
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        popupWindows.append(window)

        return popupWebView
    }

    func webViewDidClose(_ webView: WKWebView) {
        if let index = popupWindows.firstIndex(where: { $0.contentView === webView }) {
            let window = popupWindows.remove(at: index)
            window.close()
        }
    }

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping ([URL]?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true

        panel.begin { response in
            if response == .OK {
                completionHandler(panel.urls)
            } else {
                completionHandler(nil)
            }
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = "Google Chat"
        alert.informativeText = message
        alert.addButton(withTitle: "확인")
        alert.runModal()
        completionHandler()
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = "Google Chat"
        alert.informativeText = message
        alert.addButton(withTitle: "확인")
        alert.addButton(withTitle: "취소")
        let response = alert.runModal()
        completionHandler(response == .alertFirstButtonReturn)
    }
}

// MARK: - WKDownloadDelegate

extension WebViewController: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void
    ) {
        let resolvedName = Self.resolvedDownloadFilename(from: response, suggestedFilename: suggestedFilename)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = resolvedName
        panel.canCreateDirectories = true
        panel.begin { result in
            if result == .OK {
                completionHandler(panel.url)
            } else {
                completionHandler(nil)
            }
        }
    }

    /// `Content-Disposition` 헤더와 `suggestedFilename`에서 한글/UTF-8 파일명이 깨지지 않도록 복원함
    private static func resolvedDownloadFilename(from response: URLResponse, suggestedFilename: String) -> String {
        if let http = response as? HTTPURLResponse {
            for (key, value) in http.allHeaderFields {
                guard String(describing: key).lowercased() == "content-disposition" else { continue }
                let header = String(describing: value)

                // 1. RFC 5987: filename*=UTF-8''...
                if let starMatch = header.range(of: #"filename\*\s*=\s*(?:utf-8''|UTF-8'')([^;\r\n]+)"#, options: .regularExpression) {
                    let matched = String(header[starMatch])
                    if let sep = matched.range(of: "''") {
                        let rawEncoded = String(matched[sep.upperBound...])
                            .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                        let decoded = decodeFilenameCandidate(rawEncoded)
                        if !decoded.isEmpty {
                            return sanitizeFilename(decoded)
                        }
                    }
                }

                // 2. 일반 filename="..." 또는 filename=...
                if let nameMatch = header.range(of: #"filename\s*=\s*"([^"]+)"|filename\s*=\s*([^;\r\n]+)"#, options: .regularExpression) {
                    let matched = String(header[nameMatch])
                    if let eq = matched.firstIndex(of: "=") {
                        let raw = String(matched[matched.index(after: eq)...])
                            .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                        let decoded = decodeFilenameCandidate(raw)
                        if !decoded.isEmpty {
                            return sanitizeFilename(decoded)
                        }
                    }
                }
            }
        }

        let fallback = decodeFilenameCandidate(suggestedFilename)
        return sanitizeFilename(fallback.isEmpty ? "download" : fallback)
    }

    /// 퍼센트 인코딩, RFC 2047 Base64, ISO-8859-1로 잘못 디코딩된 UTF-8 바이트를 복원함
    private static func decodeFilenameCandidate(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        // RFC 2047 Base64: =?UTF-8?B?...?=
        if let rfcMatch = value.range(of: #"^=\?[uU][tT][fF]-8\?[bB]\?([^?]+)\?=$"#, options: .regularExpression) {
            let full = String(value[rfcMatch])
            let parts = full.split(separator: "?")
            if parts.count >= 4,
               let data = Data(base64Encoded: String(parts[3])),
               let decoded = String(data: data, encoding: .utf8) {
                value = decoded
            }
        }

        if let unescaped = value.removingPercentEncoding {
            value = unescaped
        }

        // ISO-8859-1로 해석된 UTF-8 모지바케(예: êµ¬ì±...) 복원
        if value.unicodeScalars.allSatisfy({ $0.value <= 0xFF }),
           let latin1Data = value.data(using: .isoLatin1),
           let utf8String = String(data: latin1Data, encoding: .utf8),
           utf8String != value {
            value = utf8String
        }

        return value.precomposedStringWithCanonicalMapping
    }

    private static func sanitizeFilename(_ name: String) -> String {
        name.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
    }
}
