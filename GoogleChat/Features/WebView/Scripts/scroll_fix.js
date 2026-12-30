/**
 * Google Chat 스크롤 보정 스크립트
 * - 채팅방 진입/메시지 송수신 시 스크롤이 위로 튀는 현상(스크롤 앵커링) 방지
 * - 별표표시함/멘션/검색에서 특정 메시지로 점프할 때는 하단 고정(가드) 예외 처리
 * - 채팅방에서 목록으로 복귀 시 이전 채팅 목록 스크롤 위치 복원
 */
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

    // 현재 활성화된 채팅 목록(j19Rqc) 스크롤 컨테이너 탐색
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

    // 채팅 메시지 스크롤 영역(iyUusd)을 맨 아래로 고정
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

    // 별표표시함·멘션·검색 목록에서 메시지로 점프할 때는 하단 고정을 잠시 생략함
    function markSkipBottomGuard() {
        skipBottomGuardUntil = Date.now() + 2500;
        guardUntil = 0;
    }

    // 일정 시간 동안 DOM 변경이 이어져도 채팅 스크롤을 맨 아래로 유지하는 가드 시작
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
