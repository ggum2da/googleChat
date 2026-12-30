/**
 * 웹 푸시 알림 및 Dock 배지 연동 스크립트
 * - window.Notification / ServiceWorker.showNotification을 가로채 macOS 네이티브 알림으로 전달
 * - 현재 보고 있는 채팅방의 알림 여부(isViewingSameRoom) 판별
 * - 알림 배너 클릭 시 onclick 실행 또는 ID/URL/제목 매칭으로 해당 채팅방 자동 이동
 * - Badging API(setAppBadge) 및 문서 <title> 미확인 수 감지로 Dock 배지 동기화
 */
/**
 * 웹 푸시 알림 및 Dock 배지 연동 스크립트
 * - window.Notification / ServiceWorker.showNotification을 가로채 macOS 네이티브 알림으로 전달
 * - 현재 보고 있는 채팅방의 알림 여부(isViewingSameRoom) 판별
 * - 알림 배너 클릭 시 onclick 실행 또는 ID/URL/제목 매칭으로 해당 채팅방 자동 이동
 * - Badging API(setAppBadge) 및 문서 <title> 미확인 수 감지로 Dock 배지 동기화
 */
(function() {
    if (window.__googleChatBridgeInstalled) return;
    window.__googleChatBridgeInstalled = true;

    const cfg = window.__gcNotifConfig || {};
    const NOTIF_HANDLER = cfg.notificationHandler || 'googleChatNotification';
    const BADGE_HANDLER = cfg.badgeHandler || 'googleChatBadge';

    window.__gcNotifMap = window.__gcNotifMap || {};
    let __gcNotifSeq = 0;
    function nextNotifId() {
        __gcNotifSeq += 1;
        return 'gc-' + Date.now() + '-' + __gcNotifSeq + '-' + Math.random().toString(36).slice(2, 7);
    }

    // 알림의 고유 ID/제목이 현재 열려 있는 채팅방과 일치하는지 판별 (현재 방 알림 억제용)
    // 알림의 고유 ID/제목이 현재 열려 있는 채팅방과 일치하는지 판별 (현재 방 알림 억제용)
    function isCurrentActiveChatRoom(title, tag, dataStr) {
        let targetDoc = document;
        let targetHref = window.location.href || '';
        try {
            if (window.top && window.top.document) {
                targetDoc = window.top.document;
                targetHref = window.top.location.href || targetHref;
            }
        } catch (e) {}

        const cleanTitle = String(title || '').trim();
        const idSource = [String(tag || '').trim(), String(dataStr || '').trim()].filter(Boolean).join(' ');

        // 1. URL 또는 현재 선택된 사이드바 항목의 고유 ID와 일치하는지 확인
        const selectedNav = Array.from(targetDoc.querySelectorAll(
            '[role="navigation"] [aria-selected="true"], [role="navigation"] [aria-current="page"], div[jsname="j19Rqc"] [aria-selected="true"]'
        ));
        if (idSource) {
            const idTokens = idSource
                .split(/[\/:|\s,"'{}\[\]]+/)
                .filter(p => p.length >= 6 && !/^(https?|chat\.google\.com|google\.com)$/i.test(p));
            if (idTokens.some(part => targetHref.includes(part))) {
                return true;
            }
            for (const el of selectedNav) {
                const groupId = el.getAttribute('data-group-id') || '';
                const jsdata = el.getAttribute('jsdata') || '';
                const href = el.getAttribute('href') || (el.querySelector('a') ? (el.querySelector('a').getAttribute('href') || '') : '');
                const combined = groupId + ' ' + jsdata + ' ' + href;
                if (idTokens.some(part => combined.includes(part))) {
                    return true;
                }
            }
        }

        // 2. 알림 제목(발신자/방 이름)이 현재 열려 있는 방 헤더, 선택된 목록, 또는 문서 제목과 일치하는지 확인
        if (cleanTitle && cleanTitle.toLowerCase() !== 'google chat') {
            const variants = Array.from(new Set(
                [cleanTitle].concat(cleanTitle.split(/\s*[-:|,()]\s*/))
                    .map(v => v.trim().toLowerCase())
                    .filter(v => v.length >= 2 && v !== 'google chat')
            ));

            for (const el of selectedNav) {
                const label = (el.getAttribute('aria-label') || '').toLowerCase();
                const text = (el.innerText || '').toLowerCase();
                if (variants.some(v => label.includes(v) || text.includes(v))) {
                    return true;
                }
            }

            const headers = Array.from(targetDoc.querySelectorAll('[role="main"] h1, [role="main"] [role="heading"]'));
            for (const h of headers) {
                const text = (h.innerText || '').trim().toLowerCase();
                if (text && variants.some(v => text === v || text.includes(v))) {
                    return true;
                }
            }

            const pageTitle = (targetDoc.title || '')
                .replace(/^\(\d+\+?\)\s*/, '')
                .replace(/\s*-\s*Google Chat$/i, '')
                .trim()
                .toLowerCase();
            if (pageTitle && pageTitle !== 'google chat' && variants.some(v => pageTitle === v || pageTitle.includes(v))) {
                return true;
            }
        }
        return false;
    }

    // Swift(NotificationBridge)로 네이티브 알림 생성 요청 전달
    // Swift(NotificationBridge)로 네이티브 알림 생성 요청 전달
    function postNativeNotification(title, options, notifId) {
        const opts = options || {};
        let dataStr = '';
        try {
            if (opts.data !== undefined && opts.data !== null) {
                dataStr = typeof opts.data === 'string' ? opts.data : JSON.stringify(opts.data);
                if (dataStr.length > 2048) dataStr = dataStr.slice(0, 2048);
            }
        } catch (e) {}
        let isViewingSameRoom = false;
        try {
            isViewingSameRoom = isCurrentActiveChatRoom(title, opts.tag, dataStr);
        } catch (e) {}
        try {
            window.webkit.messageHandlers[NOTIF_HANDLER].postMessage({
                notifId: String(notifId || ''),
                title: String(title || 'Google Chat'),
                body: String(opts.body || ''),
                tag: String(opts.tag || ''),
                data: dataStr,
                isViewingSameRoom: isViewingSameRoom
            });
        } catch (e) {}
    }

    // 웹 Notification API를 대체하는 네이티브 브리지용 클래스
    // 웹 Notification API를 대체하는 네이티브 브리지용 클래스
    class NativeNotification {
        static permission = 'granted';
        static maxActions = 2;
        static requestPermission(callback) {
            if (typeof callback === 'function') {
                try { callback('granted'); } catch (e) {}
            }
            return Promise.resolve('granted');
        }
        constructor(title, options = {}) {
            this.title = title || 'Google Chat';
            this.body = options.body || '';
            this.tag = options.tag || '';
            this.icon = options.icon || '';
            this.data = options.data || null;
            this.onclick = null;
            this.onclose = null;
            this.onerror = null;
            this.onshow = null;
            this._listeners = { click: [], show: [], close: [], error: [] };
            this._notifId = nextNotifId();

            const keys = Object.keys(window.__gcNotifMap);
            if (keys.length > 200) {
                delete window.__gcNotifMap[keys[0]];
            }
            window.__gcNotifMap[this._notifId] = this;

            postNativeNotification(this.title, options, this._notifId);
            setTimeout(() => {
                this._emit('show');
            }, 0);
        }
        _emit(type) {
            const event = new Event(type);
            const handler = this['on' + type];
            let invoked = false;
            if (typeof handler === 'function') {
                invoked = true;
                try { handler.call(this, event); } catch (e) {}
            }
            const list = this._listeners[type] || [];
            for (const fn of list.slice()) {
                invoked = true;
                try {
                    if (typeof fn === 'function') fn.call(this, event);
                    else if (fn && typeof fn.handleEvent === 'function') fn.handleEvent(event);
                } catch (e) {}
            }
            return invoked;
        }
        close() {
            this._emit('close');
        }
        addEventListener(type, listener) {
            if (!listener) return;
            if (!this._listeners[type]) this._listeners[type] = [];
            if (!this._listeners[type].includes(listener)) {
                this._listeners[type].push(listener);
            }
        }
        removeEventListener(type, listener) {
            if (!this._listeners[type]) return;
            this._listeners[type] = this._listeners[type].filter(fn => fn !== listener);
        }
        dispatchEvent(event) {
            if (!event || !event.type) return true;
            this._emit(event.type);
            return true;
        }
    }

    try {
        Object.defineProperty(window, 'Notification', {
            value: NativeNotification,
            writable: false,
            configurable: true
        });
    } catch (e) {
        window.Notification = NativeNotification;
    }

    if (navigator.permissions && typeof navigator.permissions.query === 'function') {
        const origQuery = navigator.permissions.query.bind(navigator.permissions);
        navigator.permissions.query = function(desc) {
            if (desc && desc.name === 'notifications') {
                return Promise.resolve({
                    name: 'notifications',
                    state: 'granted',
                    status: 'granted',
                    onchange: null,
                    addEventListener: function() {},
                    removeEventListener: function() {}
                });
            }
            return origQuery(desc);
        };
    }

    if (typeof ServiceWorkerRegistration !== 'undefined' && ServiceWorkerRegistration.prototype) {
        ServiceWorkerRegistration.prototype.showNotification = function(title, options) {
            postNativeNotification(title, options, nextNotifId());
            return Promise.resolve();
        };
    }

    // 알림 클릭 시 tag/data의 방 ID → URL → 제목 순으로 채팅방 이동 시도
    // 알림 클릭 시 tag/data의 방 ID → URL → 제목 순으로 채팅방 이동 시도
    function tryNavigateToChatRoom(title, tag, dataStr) {
        const cleanTitle = (title || '').trim();
        const cleanTag = (tag || '').trim();
        const cleanData = (dataStr || '').trim();
        const idSource = [cleanTag, cleanData].filter(Boolean).join(' ');

        const candidates = Array.from(document.querySelectorAll(
            '[role="navigation"] [role="listitem"], [role="navigation"] [role="treeitem"], div[jsname="j19Rqc"] [role="listitem"], [data-group-id]'
        ));

        // 1. tag / options.data 내 고유 ID(스페이스·DM ID)로 우선 탐색 (방 이름 변경에도 유지)
        if (idSource && candidates.length > 0) {
            const idTokens = idSource
                .split(/[\/:|\s,"'{}\[\]]+/)
                .filter(p => p.length >= 6 && !/^(https?|chat\.google\.com|google\.com)$/i.test(p));
            for (const el of candidates) {
                const groupId = el.getAttribute('data-group-id') || '';
                const jsdata = el.getAttribute('jsdata') || '';
                const dataId = el.getAttribute('data-id') || el.getAttribute('id') || '';
                const href = el.getAttribute('href') || (el.querySelector('a') ? (el.querySelector('a').getAttribute('href') || '') : '');
                const combined = groupId + ' ' + jsdata + ' ' + dataId + ' ' + href;
                if (idTokens.some(part => combined.includes(part))) {
                    el.click();
                    return 'id_match';
                }
            }
        }

        // 2. 가상 스크롤 등으로 DOM에 없지만 options.data에 Google Chat 방 URL이 직접 포함된 경우 이동
        const urlMatch = idSource.match(/https:\/\/chat\.google\.com\/(?:u\/\d+\/)?(?:room|dm|chat|app)\/[^\s"'}]+/i);
        if (urlMatch && urlMatch[0]) {
            window.location.href = urlMatch[0];
            return 'url_match';
        }

        if (candidates.length === 0) return 'failed';

        // 3. 알림 title 매칭 (전체 일치 → 구분자 분리 토큰 일치 순)
        if (cleanTitle && cleanTitle !== 'Google Chat') {
            const lowerTitle = cleanTitle.toLowerCase();
            for (const el of candidates) {
                const label = (el.getAttribute('aria-label') || '').toLowerCase();
                const text = (el.innerText || '').toLowerCase();
                if (label.includes(lowerTitle) || text.split('\n').some(line => line.trim().toLowerCase() === lowerTitle)) {
                    el.click();
                    return 'title_match';
                }
            }
            const variants = Array.from(new Set(
                [cleanTitle].concat(cleanTitle.split(/\s*[-:|,()]\s*/))
                    .map(v => v.trim().toLowerCase())
                    .filter(v => v.length >= 2 && v !== 'google chat')
            )).sort((a, b) => b.length - a.length);

            for (const variant of variants) {
                for (const el of candidates) {
                    const label = (el.getAttribute('aria-label') || '').toLowerCase();
                    const text = (el.innerText || '').toLowerCase();
                    if (label.includes(variant) || text.includes(variant)) {
                        el.click();
                        return 'title_match';
                    }
                }
            }
        }
        return 'failed';
    }

    function handleNotifClickInCurrentFrame(notifId, title, tag, dataStr) {
        let handled = false;
        if (notifId && window.__gcNotifMap && window.__gcNotifMap[notifId]) {
            const instance = window.__gcNotifMap[notifId];
            try {
                handled = instance._emit('click');
            } catch (e) {}
        }
        if (handled) return 'onclick';
        return tryNavigateToChatRoom(title, tag, dataStr);
    }

    window.addEventListener('message', function(event) {
        const data = event && event.data;
        if (data && data.__gcNotifClick === true) {
            handleNotifClickInCurrentFrame(data.notifId || '', data.title || '', data.tag || '', data.data || '');
        }
    });

    // Swift에서 호출하는 알림 클릭 진입점 (현재 프레임 처리 후 하위 iframe에도 브로드캐스트)
    // Swift에서 호출하는 알림 클릭 진입점 (현재 프레임 처리 후 하위 iframe에도 브로드캐스트)
    window.__triggerGoogleChatNotificationClick = function(notifId, title, tag, dataStr) {
        const result = handleNotifClickInCurrentFrame(notifId, title, tag, dataStr);
        let frameCount = 0;
        try {
            const frames = document.querySelectorAll('iframe');
            frameCount = frames.length;
            for (const frame of frames) {
                if (frame.contentWindow) {
                    frame.contentWindow.postMessage({
                        __gcNotifClick: true,
                        notifId: notifId || '',
                        title: title || '',
                        tag: tag || '',
                        data: dataStr || ''
                    }, '*');
                }
            }
        } catch (e) {}
        if (result === 'failed' && frameCount > 0) {
            return 'iframe_dispatched';
        }
        return result;
    };

    if (typeof Navigator !== 'undefined' && Navigator.prototype) {
        Navigator.prototype.setAppBadge = function(contents) {
            const count = typeof contents === 'number' && isFinite(contents) ? Math.max(0, Math.floor(contents)) : 1;
            try {
                window.webkit.messageHandlers[BADGE_HANDLER].postMessage({ badgeCount: count });
            } catch (e) {}
            return Promise.resolve();
        };
        Navigator.prototype.clearAppBadge = function() {
            try {
                window.webkit.messageHandlers[BADGE_HANDLER].postMessage({ badgeCount: 0 });
            } catch (e) {}
            return Promise.resolve();
        };
    }

    // 최상위 프레임의 <title> 변경을 감지해 읽지 않은 메시지 수 배지를 네이티브로 전달
    // 최상위 프레임의 <title> 변경을 감지해 읽지 않은 메시지 수 배지를 네이티브로 전달
    if (window === window.top) {
        let lastTitle = '';
        function reportTitle() {
            const current = document.title || '';
            if (current !== lastTitle) {
                lastTitle = current;
                try {
                    window.webkit.messageHandlers[BADGE_HANDLER].postMessage({
                        title: current
                    });
                } catch (e) {}
            }
        }

        const observer = new MutationObserver(reportTitle);
        function attachTitleObserver() {
            const titleEl = document.querySelector('title');
            if (titleEl) {
                observer.observe(titleEl, { childList: true, subtree: true, characterData: true });
                reportTitle();
            } else {
                setTimeout(attachTitleObserver, 500);
            }
        }

        if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', attachTitleObserver);
        } else {
            attachTitleObserver();
        }
        setInterval(reportTitle, 2000);
    }
})();
