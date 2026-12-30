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
    static let homeURL = URL(string: "https://chat.google.com/")!
    /// 미로그인 시 먼저 표시할 Google 로그인 URL (로그인 후 Google Chat으로 자동 리다이렉트)
    static let loginURL = URL(string: "https://accounts.google.com/ServiceLogin?continue=https://chat.google.com/")!
    /// 툴바 캘린더 버튼에서 사용하는 Google 캘린더 URL
    static let calendarURL = URL(string: "https://calendar.google.com/")!
    /// 툴바 회의실 예약 버튼에서 사용하는 예약 페이지 URL
    static let meetingRoomURL = URL(string: "https://devhub.chosun.com/")!

    /// Google 로그인 세션 유무를 판별하기 위한 주요 인증 쿠키 목록
    private static let sessionCookieNames: Set<String> = [
        "SID", "HSID", "SSID", "SAPISID", "__Secure-1PSID", "__Secure-3PSID"
    ]

    /// Google 로그인 호환성을 위한 macOS Safari User-Agent
    private static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    /// 외부 브라우저로 보내지 않고 앱 내부에서 열어야 하는 Google 서비스 호스트 목록
    private static let internalHosts: Set<String> = [
        "chat.google.com",
        "accounts.google.com",
        "accounts.youtube.com",
        "myaccount.google.com",
        "consent.google.com",
        "ogs.google.com",
        "gsuite.google.com",
        "workspace.google.com",
        "calendar.google.com",
        "tasks.google.com",
        "keep.google.com",
        "contacts.google.com",
        "clients6.google.com",
        "apis.google.com",
        "devhub.chosun.com"
    ]

    private static let authHosts: Set<String> = [
        "accounts.google.com",
        "accounts.youtube.com",
        "consent.google.com"
    ]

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
        let source = """
        (function() {
            if (window.__googleChatScrollFixInstalled) return;
            window.__googleChatScrollFixInstalled = true;

            let guardUntil = 0;
            let skipBottomGuardUntil = 0;
            let savedListScrollTop = null;
            let listGuardUntil = 0;
            let wasInChatRoom = false;
            let lastUserScrollAt = 0;
            let isPointerDragging = false;
            const atBottomMap = new WeakMap();

            function getListContainer() {
                const list = document.querySelectorAll('div[jsname="j19Rqc"]');
                for (const el of list) {
                    if (el.clientHeight > 0) return el;
                }
                return null;
            }

            function restoreListScroll() {
                if (savedListScrollTop === null) return;
                const el = getListContainer();
                if (!el) return;
                const target = Math.min(savedListScrollTop, Math.max(0, el.scrollHeight - el.clientHeight));
                if (Math.abs(el.scrollTop - target) > 4) {
                    el.scrollTop = target;
                }
            }

            function triggerListRestore() {
                if (savedListScrollTop === null) return;
                listGuardUntil = Date.now() + 1200;
                [0, 30, 80, 180, 350, 600, 900].forEach((delay) => {
                    setTimeout(() => {
                        if (Date.now() <= listGuardUntil) {
                            restoreListScroll();
                        }
                    }, delay);
                });
            }

            function getTargetContainers() {
                return Array.from(document.querySelectorAll('div[jsname="iyUusd"]'))
                    .filter(el => el.scrollHeight > el.clientHeight + 20);
            }

            function isNearBottom(el) {
                const style = window.getComputedStyle(el);
                if (style.flexDirection === 'column-reverse') {
                    return Math.abs(el.scrollTop) <= 80;
                }
                const maxTop = el.scrollHeight - el.clientHeight;
                return maxTop <= 0 || (maxTop - el.scrollTop) <= 80;
            }

            function snapToBottom(el) {
                const style = window.getComputedStyle(el);
                if (style.flexDirection === 'column-reverse') {
                    if (el.scrollTop !== 0) el.scrollTop = 0;
                } else {
                    const maxTop = el.scrollHeight - el.clientHeight;
                    if (maxTop > 0 && el.scrollTop < maxTop - 8) {
                        el.scrollTop = el.scrollHeight;
                    }
                }
            }

            function snapAllToBottom() {
                for (const el of getTargetContainers()) {
                    snapToBottom(el);
                }
            }

            function isShortcutJumpText(text) {
                const lower = String(text || '').toLowerCase();
                return lower.includes('별표') || lower.includes('starred')
                    || lower.includes('멘션') || lower.includes('mentions')
                    || lower.includes('검색') || lower.includes('search');
            }

            function isShortcutJumpURL(url) {
                const lower = String(url || '').toLowerCase();
                return lower.includes('/starred')
                    || lower.includes('/mentions')
                    || lower.includes('/search')
                    || lower.includes('chat/starred')
                    || lower.includes('chat/mentions')
                    || lower.includes('chat/search');
            }

            function isCurrentlyInShortcutList() {
                if (isShortcutJumpURL(window.location.href)) return true;
                const selectedNav = document.querySelectorAll(
                    '[role="navigation"] [aria-selected="true"], [role="navigation"] [aria-current="page"]'
                );
                for (const el of selectedNav) {
                    const label = (el.getAttribute('aria-label') || '') + ' ' + (el.innerText || '');
                    if (isShortcutJumpText(label)) return true;
                }
                const headings = document.querySelectorAll('[role="main"] h1, [role="main"] [role="heading"]');
                for (const h of headings) {
                    if (isShortcutJumpText(h.innerText || '')) return true;
                }
                return false;
            }

            function markSkipBottomGuard() {
                skipBottomGuardUntil = Date.now() + 2500;
                guardUntil = 0;
            }

            function triggerBottomGuard() {
                if (Date.now() <= skipBottomGuardUntil) return;
                guardUntil = Date.now() + 1800;
                for (const el of getTargetContainers()) {
                    atBottomMap.set(el, true);
                }
                [0, 20, 60, 120, 220, 380, 600, 900, 1300, 1700].forEach((delay) => {
                    setTimeout(() => {
                        if (Date.now() <= guardUntil) {
                            snapAllToBottom();
                        }
                    }, delay);
                });
            }

            // 사용자가 직접 휠로 스크롤할 때는 가드를 즉시 해제하고 사용자 스크롤 시각 기록
            document.addEventListener('wheel', function() {
                guardUntil = 0;
                listGuardUntil = 0;
                lastUserScrollAt = Date.now();
            }, { capture: true, passive: true });

            // 채팅 목록(div[jsname="j19Rqc"])에서 방을 클릭할 때 현재 스크롤 위치 저장 및 별표/멘션/검색 점프 감지
            document.addEventListener('pointerdown', function(e) {
                isPointerDragging = true;
                lastUserScrollAt = Date.now();
                const inMain = e.target && e.target.closest ? e.target.closest('[role="main"]') : null;
                if (inMain && isCurrentlyInShortcutList()) {
                    markSkipBottomGuard();
                }
                const listEl = e.target && e.target.closest ? e.target.closest('div[jsname="j19Rqc"]') : null;
                if (listEl && listEl.clientHeight > 0) {
                    savedListScrollTop = listEl.scrollTop;
                }
            }, true);

            document.addEventListener('pointerup', function() {
                isPointerDragging = false;
            }, true);

            document.addEventListener('scroll', function(e) {
                const el = e.target;
                if (!el || el === document || el === window) return;
                if (el.getAttribute && el.getAttribute('jsname') === 'iyUusd') {
                    if (Date.now() <= guardUntil) {
                        snapToBottom(el);
                        atBottomMap.set(el, true);
                    } else if (isNearBottom(el)) {
                        atBottomMap.set(el, true);
                    } else if (isPointerDragging || (Date.now() - lastUserScrollAt) <= 500) {
                        atBottomMap.set(el, false);
                    }
                } else if (Date.now() <= listGuardUntil && el.getAttribute && el.getAttribute('jsname') === 'j19Rqc') {
                    restoreListScroll();
                }
            }, true);

            document.addEventListener('keydown', function(e) {
                if (e.key === 'PageUp' || e.key === 'Home' || e.key === 'ArrowUp') {
                    lastUserScrollAt = Date.now();
                }
                if (e.key === 'Enter' && !e.shiftKey) {
                    const target = e.target;
                    if (target && (target.isContentEditable || (target.getAttribute && target.getAttribute('role') === 'textbox'))) {
                        skipBottomGuardUntil = 0;
                        triggerBottomGuard();
                    }
                }
            }, true);

            document.addEventListener('input', function(e) {
                const target = e.target;
                if (!target || (!target.isContentEditable && target.getAttribute?.('role') !== 'textbox')) return;
                const text = (target.innerText || target.textContent || '').trim();
                if (text.length === 0) {
                    skipBottomGuardUntil = 0;
                    triggerBottomGuard();
                }
            }, true);

            document.addEventListener('click', function(e) {
                const nav = e.target && e.target.closest ? e.target.closest('[role="navigation"]') : null;
                if (nav) {
                    const clickedItem = e.target.closest('[role="listitem"], [role="treeitem"], a, button, [role="button"]');
                    const itemText = clickedItem
                        ? ((clickedItem.getAttribute('aria-label') || '') + ' ' + (clickedItem.innerText || ''))
                        : '';
                    if (isShortcutJumpText(itemText)) {
                        markSkipBottomGuard();
                    } else {
                        skipBottomGuardUntil = 0;
                        triggerBottomGuard();
                    }
                    return;
                }
                const inMain = e.target && e.target.closest ? e.target.closest('[role="main"]') : null;
                if (inMain && isCurrentlyInShortcutList()) {
                    markSkipBottomGuard();
                    return;
                }
                const btn = e.target && e.target.closest
                    ? e.target.closest('button, [role="button"]')
                    : null;
                if (!btn) return;
                const label = (btn.getAttribute('aria-label') || btn.getAttribute('data-tooltip') || '').toLowerCase();
                if (label.includes('보내기') || label.includes('send')) {
                    skipBottomGuardUntil = 0;
                    triggerBottomGuard();
                }
            }, true);

            // SPA 라우팅 전환(채팅방 이동) 감지
            const origPushState = history.pushState;
            const origReplaceState = history.replaceState;
            function handleRouteChange() {
                if (isCurrentlyInShortcutList()) {
                    markSkipBottomGuard();
                } else {
                    triggerBottomGuard();
                }
            }
            history.pushState = function() {
                const wasShortcut = isCurrentlyInShortcutList();
                const res = origPushState.apply(this, arguments);
                if (wasShortcut) {
                    markSkipBottomGuard();
                } else {
                    handleRouteChange();
                }
                return res;
            };
            history.replaceState = function() {
                const wasShortcut = isCurrentlyInShortcutList();
                const res = origReplaceState.apply(this, arguments);
                if (wasShortcut) {
                    markSkipBottomGuard();
                } else {
                    handleRouteChange();
                }
                return res;
            };
            window.addEventListener('popstate', handleRouteChange);
            window.addEventListener('hashchange', handleRouteChange);

            // 새 채팅방(iyUusd) 진입, 타인 메시지 수신으로 인한 DOM 변경, 채팅 목록(j19Rqc) 복귀 감지
            const seenContainers = new WeakSet();
            function checkNewContainers(mutations) {
                const rooms = Array.from(document.querySelectorAll('div[jsname="iyUusd"]'))
                    .filter(el => el.clientHeight > 0);
                if (rooms.length > 0) {
                    wasInChatRoom = true;
                    for (const el of rooms) {
                        if (!seenContainers.has(el)) {
                            seenContainers.add(el);
                            if (Date.now() <= skipBottomGuardUntil) {
                                atBottomMap.set(el, false);
                            } else {
                                atBottomMap.set(el, true);
                                triggerBottomGuard();
                            }
                            return;
                        }
                    }
                    // 타인이 새 메시지를 올려 채팅방 DOM이 변경된 경우, 직전에 맨 아래에 있었다면 스크롤 앵커링 방지
                    if (Date.now() > skipBottomGuardUntil && Array.isArray(mutations) && mutations.length > 0) {
                        for (const el of rooms) {
                            if (atBottomMap.get(el) === false) continue;
                            const hasRoomMutation = mutations.some((m) =>
                                m.target && (m.target === el || el.contains(m.target))
                            );
                            if (hasRoomMutation) {
                                triggerBottomGuard();
                                break;
                            }
                        }
                    }
                    return;
                }

                const listEl = getListContainer();
                if (listEl && wasInChatRoom) {
                    wasInChatRoom = false;
                    triggerListRestore();
                }
            }
            const roomObserver = new MutationObserver(checkNewContainers);
            if (document.body) {
                roomObserver.observe(document.body, { childList: true, subtree: true });
            } else {
                document.addEventListener('DOMContentLoaded', () => {
                    if (document.body) {
                        roomObserver.observe(document.body, { childList: true, subtree: true });
                    }
                });
            }
            checkNewContainers();
        })();
        """
        return WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
    }

    /// `- ` 입력 또는 서식 버튼 클릭으로 글머리/번호 목록(`<ul>`/`<ol>`)이 생성될 때 WebKit에서 커서가 리스트 앞쪽으로 튀는 현상을 보정하는 스크립트
    private static var listCursorFixUserScript: WKUserScript {
        let source = """
        (function() {
            if (window.__googleChatListCursorFixInstalled) return;
            window.__googleChatListCursorFixInstalled = true;

            let lastTriggerAt = 0;
            let activeTextbox = null;

            function findTextbox(node) {
                if (!node) return null;
                const el = node.nodeType === Node.ELEMENT_NODE ? node : node.parentElement;
                return el && el.closest ? el.closest('[role="textbox"][contenteditable="true"], [contenteditable="true"]') : null;
            }

            function findVisibleTextbox() {
                const active = findTextbox(document.activeElement);
                if (active) return active;
                const boxes = document.querySelectorAll('[role="textbox"][contenteditable="true"]');
                for (const box of boxes) {
                    if (box.clientHeight > 0 && box.clientWidth > 0) return box;
                }
                return null;
            }

            function markTrigger(target) {
                const tb = findTextbox(target) || activeTextbox || findVisibleTextbox();
                if (tb) {
                    lastTriggerAt = Date.now();
                    activeTextbox = tb;
                }
            }

            document.addEventListener('focusin', function(e) {
                const tb = findTextbox(e.target);
                if (tb) {
                    activeTextbox = tb;
                }
            }, true);

            document.addEventListener('keydown', function(e) {
                if (e.key === ' ' || e.code === 'Space' || e.keyCode === 32) {
                    markTrigger(e.target);
                }
            }, true);

            document.addEventListener('beforeinput', function(e) {
                if (e.data === ' ') {
                    markTrigger(e.target);
                }
            }, true);

            document.addEventListener('input', function(e) {
                if (e.data === ' ') {
                    markTrigger(e.target);
                }
            }, true);

            document.addEventListener('pointerdown', function(e) {
                const btn = e.target && e.target.closest ? e.target.closest('button, [role="button"]') : null;
                if (btn) {
                    markTrigger(activeTextbox);
                }
            }, true);

            document.addEventListener('click', function(e) {
                const btn = e.target && e.target.closest ? e.target.closest('button, [role="button"]') : null;
                if (btn) {
                    markTrigger(activeTextbox);
                }
            }, true);

            function isEmptyListItem(li) {
                const text = (li.textContent || '').replace(/[\\u200B-\\u200D\\uFEFF\\u00A0]/g, '').trim();
                return text === '';
            }

            function ensureListItemEditable(li) {
                // WebKit이 ⌘A 전체 삭제 후 남기는 <li><div><br></div></li>는 불릿과 줄 정렬을 깨뜨리므로 <br>로 정리함
                if (li.children.length === 1 &&
                    li.firstElementChild &&
                    li.firstElementChild.tagName === 'DIV' &&
                    isEmptyListItem(li)) {
                    li.replaceChildren(document.createElement('br'));
                    return true;
                }
                // WebKit은 자식이 전혀 없는 빈 <li></li>에 입력 시 <ul> 앞쪽으로 텍스트를 삽입하므로 <br>을 보강함
                if (li.childNodes.length === 0) {
                    li.appendChild(document.createElement('br'));
                    return true;
                }
                return false;
            }

            function normalizeEmptyDivListItems(tb) {
                if (!tb || !tb.querySelectorAll) return;
                const lis = tb.querySelectorAll('ul li, ol li');
                for (const li of lis) {
                    if (li.children.length === 1 &&
                        li.firstElementChild &&
                        li.firstElementChild.tagName === 'DIV' &&
                        isEmptyListItem(li)) {
                        const sel = window.getSelection();
                        const hadCaret = sel && sel.anchorNode && (li === sel.anchorNode || li.contains(sel.anchorNode));
                        if (ensureListItemEditable(li) && hadCaret) {
                            placeCaretInListItem(li);
                        }
                    }
                }
            }

            document.addEventListener('input', function(e) {
                const tb = findTextbox(e.target);
                if (tb) {
                    activeTextbox = tb;
                    normalizeEmptyDivListItems(tb);
                    requestAnimationFrame(() => normalizeEmptyDivListItems(tb));
                }
            }, true);

            function placeCaretInListItem(li) {
                ensureListItemEditable(li);
                const sel = window.getSelection();
                if (!sel) return;
                const range = document.createRange();
                const walker = document.createTreeWalker(li, NodeFilter.SHOW_TEXT, null);
                const firstText = walker.nextNode();
                if (firstText) {
                    range.setStart(firstText, firstText.nodeValue ? firstText.nodeValue.length : 0);
                } else {
                    const br = li.querySelector('br');
                    if (br && br.parentNode) {
                        const idx = Array.prototype.indexOf.call(br.parentNode.childNodes, br);
                        range.setStart(br.parentNode, Math.max(0, idx));
                    } else {
                        range.setStart(li, 0);
                    }
                }
                range.collapse(true);
                sel.removeAllRanges();
                sel.addRange(range);
                document.dispatchEvent(new Event('selectionchange'));
            }

            function findEmptyCreatedListItem(node) {
                if (node.nodeType !== Node.ELEMENT_NODE) return null;
                if (node.tagName === 'LI') {
                    return isEmptyListItem(node) ? node : null;
                }
                const selector = (node.tagName === 'UL' || node.tagName === 'OL') ? 'li' : 'ul li, ol li';
                if (node.querySelectorAll) {
                    const listItems = node.querySelectorAll(selector);
                    for (const li of listItems) {
                        if (isEmptyListItem(li)) {
                            return li;
                        }
                    }
                }
                return null;
            }

            const observer = new MutationObserver(function(mutations) {
                if (!activeTextbox || !document.contains(activeTextbox)) {
                    activeTextbox = findVisibleTextbox();
                }
                if (!activeTextbox) return;

                let hasTextboxMutation = false;
                for (const m of mutations) {
                    if (m.type === 'childList' && activeTextbox.contains(m.target)) {
                        hasTextboxMutation = true;
                        break;
                    }
                }
                if (!hasTextboxMutation) return;

                normalizeEmptyDivListItems(activeTextbox);

                if ((Date.now() - lastTriggerAt) > 1000) return;

                let createdEmptyLi = null;
                for (const m of mutations) {
                    if (m.type !== 'childList' || !m.addedNodes || m.addedNodes.length === 0) continue;
                    if (!activeTextbox.contains(m.target)) continue;

                    for (const node of m.addedNodes) {
                        const found = findEmptyCreatedListItem(node);
                        if (found) {
                            createdEmptyLi = found;
                        }
                    }
                }

                if (!createdEmptyLi) return;

                const checkAndFix = () => {
                    if (!activeTextbox || !activeTextbox.contains(createdEmptyLi)) return;
                    const insertedBr = ensureListItemEditable(createdEmptyLi);
                    const sel = window.getSelection();
                    if (!sel) return;

                    const anchor = sel.anchorNode;
                    const insideLi = anchor && (createdEmptyLi === anchor || createdEmptyLi.contains(anchor));
                    if (!insideLi || insertedBr) {
                        if (!anchor || activeTextbox.contains(anchor)) {
                            placeCaretInListItem(createdEmptyLi);
                        }
                    }
                };

                checkAndFix();
                requestAnimationFrame(checkAndFix);
                setTimeout(checkAndFix, 30);
                setTimeout(checkAndFix, 80);
                setTimeout(checkAndFix, 150);
            });

            if (document.documentElement) {
                observer.observe(document.documentElement, { childList: true, subtree: true });
            }
        })();
        """
        return WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
    }

    /// Google OAuth 등 프로그래밍 방식 팝업을 담는 보조 창 목록
    private var popupWindows: [NSWindow] = []
    private var observations: [NSKeyValueObservation] = []
    private var hasLoadedInitialURL = false
    private var currentAppearance: AppAppearance = .system
    private var currentChatFontScale: Double = 1.0

    override init() {
        let contentController = WKUserContentController()
        contentController.addUserScript(NotificationBridge.shared.userScript)
        contentController.addUserScript(Self.scrollFixUserScript)
        contentController.addUserScript(Self.listCursorFixUserScript)
        contentController.addUserScript(OrgChartBridge.shared.userScript)
        contentController.add(NotificationBridge.shared, name: NotificationBridge.notificationHandlerName)
        contentController.add(NotificationBridge.shared, name: NotificationBridge.badgeHandlerName)
        contentController.add(OrgChartBridge.shared, name: OrgChartBridge.handlerName)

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

        NotificationBridge.shared.webView = webView
        OrgChartBridge.shared.webView = webView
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
