/**
 * WebKit(WKWebView) contenteditable 목록 입력 보정 스크립트
 * - `- ` 입력 또는 서식 버튼 클릭으로 <ul>/<ol>이 생성될 때 빈 <li></li>에 <br>을 넣어 텍스트가 리스트 밖으로 튕기는 현상 방지
 * - ⌘A 전체 삭제 후 남는 <li><div><br></div></li> 래퍼를 <br>로 정리해 불릿과 커서 줄 정렬 유지
 */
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

    // 공백 입력 또는 서식 버튼 클릭 직후 목록 생성 감지를 위한 트리거 시각 기록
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

    // Zero-Width Space(\u200B 등)만 있는 경우에도 빈 <li>로 간주
    function isEmptyListItem(li) {
        const text = (li.textContent || '').replace(/[\u200B-\u200D\uFEFF\u00A0]/g, '').trim();
        return text === '';
    }

    // WebKit에서 <li><div><br></div></li> 정리 및 빈 <li></li>에 <br> 삽입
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

    // 입력창 내 잘못 감싸진 빈 <li><div><br></div></li> 일괄 정리 및 커서 복원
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

    // 새로 생성된 빈 <li> 내부(텍스트 끝 또는 <br> 앞)로 커서 위치 이동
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
