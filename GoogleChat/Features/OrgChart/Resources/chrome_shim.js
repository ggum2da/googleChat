/**
 * Chrome 확장 API(chrome.runtime / chrome.storage) 호환 Shim
 * - 로그인 계정 도메인(chosun.com / chosunbiz.com) 감지 및 허용 여부 관리
 * - Swift 네이티브 브리지(OrgChartBridge)를 통한 조직도 CSV 조회 및 1시간 localStorage 캐시
 * - 네이티브 설정(사이드바/패널 ON·OFF) 변경 시 확장 UI에 즉시 반영
 */
if (!window.__ocShimInstalled) {
    window.__ocShimInstalled = true;

    var __ocCfg = window.__ocShimConfig || {};
    var __ocHandlerName = __ocCfg.handlerName || 'orgChartBridge';
    var __ocPending = new Map();
    var __ocSeq = 1;
    var __ocStorageListeners = [];
    var __ocMessageListeners = [];
    var __ocUserSettings = {
        enableSidebar: __ocCfg.enableSidebar !== false,
        enablePanel: __ocCfg.enablePanel !== false
    };
    var __ocEffectiveSettings = { enableSidebar: false, enablePanel: false };
    var __ocCacheKey = 'chosunbiz_org_v1';
    var __ocCacheTTL = 60 * 60 * 1000;
    var __ocAllowedDomains = Array.isArray(__ocCfg.allowedDomains) ? __ocCfg.allowedDomains : ['chosun.com', 'chosunbiz.com'];

    // Swift 비동기 응답(fetchOrgCsv 결과)을 대기 중인 Promise 콜백에 전달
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
            window.webkit.messageHandlers[__ocHandlerName].postMessage({
                type: 'accountStatus',
                email: normalized
            });
        } catch (_) {}
    }

    // 허용 도메인 여부와 사용자 설정을 결합해 확장 UI(사이드바/패널) 노출 상태 동기화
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
        var match = text.match(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/);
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

    // Google 계정 버튼/속성 또는 WIZ_global_data에서 현재 로그인된 이메일 추출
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

    // 캐시(1시간 TTL) 확인 후 만료/강제 새로고침 시 Swift 브리지를 통해 CSV 요청 및 파싱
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
            window.webkit.messageHandlers[__ocHandlerName].postMessage({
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
}
