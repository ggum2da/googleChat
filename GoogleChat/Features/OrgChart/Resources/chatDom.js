// Google Chat DOM 조작은 전부 이 파일에 격리합니다. Chat UI가 바뀌면 여기만 고치세요.
// 난독화된 클래스명 대신 aria-label / role / 텍스트로 찾습니다.
(function () {
  const OC = (window.OC = window.OC || {});

  const RE_RECIPIENT = /1명 이상|사용자.*추가|사용자 또는 그룹|add (1|one) or more|add people|people.*add|people or groups/i;
  // '메시지 전달' 대화상자의 대상 검색칸(aria-label "Chat에서 검색"). 대화상자 안일 때만 인식(메인 검색창과 구분)
  const RE_FORWARD = /^(Chat에서 검색|search in chat)$/i;
  const RE_NEW_CHAT = /^(새 채팅|new chat|start a chat)$/i;
  const RE_START = /^(채팅 시작|start chat|시작|done|완료)$/i;

  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  async function waitFor(fn, timeout = 3000, step = 100) {
    const end = Date.now() + timeout;
    for (;;) {
      const v = fn();
      if (v) return v;
      if (Date.now() > end) return null;
      await sleep(step);
    }
  }

  function visible(el) {
    if (!el || !el.isConnected) return false;
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  }

  const label = (el) =>
    [el.getAttribute('aria-label'), el.getAttribute('placeholder'), el.getAttribute('data-placeholder'),
      el.getAttribute('title')].filter(Boolean).join(' ');

  // "새 채팅" 팝업의 수신자 입력창
  function findRecipientInput() {
    const cands = document.querySelectorAll(
      'input, textarea, [contenteditable="true"], [contenteditable=""], [role="combobox"], [role="textbox"]');
    for (const el of cands) {
      if (!visible(el)) continue;
      if (RE_RECIPIENT.test(label(el)) || RE_RECIPIENT.test(el.textContent.length < 60 ? el.textContent : '')) {
        return el;
      }
      if (RE_FORWARD.test((el.getAttribute('aria-label') || '').trim()) && el.closest('[role="dialog"]')) return el;
    }
    return null;
  }

  // 팝업 전체 영역(패널 위치 기준)
  function findDialogBox(input) {
    const box = input.closest('[role="dialog"], [role="menu"], [role="presentation"][style*="position"]');
    let el = box;
    if (!el) {
      el = input;
      for (let i = 0; i < 6 && el.parentElement; i++) {
        const r = el.getBoundingClientRect();
        if (r.width >= 250 && r.height >= 200) break;
        el = el.parentElement;
      }
    }
    return el;
  }
  function findDialogRect(input) { return findDialogBox(input).getBoundingClientRect(); }

  // 클릭 대상이 새 채팅 팝업 안인지: 입력창과 '조직도' 행(또는 보조 버튼)을 함께 품은 가장 가까운 조상 안이면 팝업 안.
  // (사각형 비교는 팝업 영역 계산이 어긋나면 행을 바깥으로 오판하므로 요소 포함 관계로 판정)
  function inPopup(input, path) {
    let el = input;
    for (let i = 0; i < 14 && el.parentElement; i++) {
      el = el.parentElement;
      if (el.querySelector(`[${ROW_ATTR}],[${BTN_ATTR}]`) || el.querySelector('[role="option"]')) {
        if (path.includes(el)) return true;
        if (el.getBoundingClientRect().height > 250) break;
      }
    }
    const box = input.closest('[role="dialog"], [role="menu"]');
    return !!box && path.includes(box);
  }

  // 주입한 '조직도' 행/버튼 제거(기능을 끌 때)
  function removeInjected() {
    for (const e of document.querySelectorAll(`[${ROW_ATTR}],[${BTN_ATTR}]`)) e.remove();
  }

  function findNewChatButton() {
    const els = document.querySelectorAll('button, [role="button"]');
    for (const el of els) {
      if (!visible(el)) continue;
      const t = (el.getAttribute('aria-label') || el.textContent || '').trim();
      if (RE_NEW_CHAT.test(t)) return el;
    }
    return null;
  }

  function findStartButton(input) {
    const root = input.closest('[role="dialog"]') || document;
    const els = root.querySelectorAll('button, [role="button"]');
    for (const el of els) {
      if (!visible(el)) continue;
      const t = (el.getAttribute('aria-label') || el.textContent || '').trim();
      if (RE_START.test(t)) return el;
    }
    return null;
  }

  function isDisabled(el) {
    return el.disabled || el.getAttribute('aria-disabled') === 'true';
  }

  function setValue(input, value) {
    input.focus();
    if (input.isContentEditable) {
      document.execCommand('selectAll', false);
      document.execCommand('insertText', false, value);
    } else {
      const proto = input instanceof HTMLTextAreaElement ? HTMLTextAreaElement : HTMLInputElement;
      Object.getOwnPropertyDescriptor(proto.prototype, 'value').set.call(input, value);
      input.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: value }));
    }
  }

  function currentText(input) {
    return (input.isContentEditable ? input.textContent : input.value || '').trim();
  }

  const KEYCODES = { Enter: 13, Tab: 9 };
  function pressKey(el, key) {
    const init = { key, code: key, bubbles: true, cancelable: true,
      keyCode: KEYCODES[key] || 0, which: KEYCODES[key] || 0 };
    el.dispatchEvent(new KeyboardEvent('keydown', init));
    el.dispatchEvent(new KeyboardEvent('keyup', init));
  }

  function fireClick(el) {
    for (const t of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click']) {
      el.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true, view: window }));
    }
  }

  // 자동완성 목록에서 이메일이 보이는 항목
  // root: 입력창이 있는 대화상자/팝업. 대화상자 안에서만 찾음 — 화면 오른쪽 멤버 패널의 멤버 행도
  // role=option 이라서, 전체에서 찾으면 그 행을 눌러 대화상자가 닫힘.
  function findSuggestion(email, root) {
    const opts = (root || document).querySelectorAll('[role="option"], [role="listbox"] [role="presentation"], li');
    for (const el of opts) {
      if (!(root && root.matches && root.matches('[role="dialog"]')) && el.hasAttribute('data-hovercard-id')) continue; // 이미 추가된 칩은 제외(새 채팅 팝업)
      if (visible(el) && el.textContent.toLowerCase().includes(email)) return el;
    }
    return null;
  }

  // 한 명 추가: 이메일 입력 → 자동완성 선택(없으면 Enter)
  // ---- 입력창의 칩(선택된 수신자) ----
  // 새 채팅 팝업: [role=listbox] 안의 [role=option][data-hovercard-id=이메일] (자동완성 후보에는 없음)
  // 스페이스/DM '사용자 추가' 대화상자: [role=dialog] 안의 [data-email=이메일] 칩
  function chipList(input) {
    const out = [];
    if (!input) return out;
    const dlg = input.closest('[role="dialog"]');
    if (dlg) {
      for (const c of dlg.querySelectorAll('[data-email*="@"]')) {
        out.push({ email: c.getAttribute('data-email').toLowerCase(), el: c });
      }
      // '메시지 전달' 대화상자: 칩 = [data-hovercard-id=이메일] 이면서 안에 삭제 안내(aria-label)가 있는 요소(목록의 같은 이메일 행과 구분)
      for (const c of dlg.querySelectorAll('[data-hovercard-id*="@"]')) {
        if (!c.querySelector('[aria-label*="칩을 삭제"]')) continue;
        const em = c.getAttribute('data-hovercard-id').toLowerCase();
        if (!out.some((o) => o.email === em)) out.push({ email: em, el: c });
      }
      return out;
    }
    const lb = input.closest('[role="listbox"]');
    if (lb) {
      for (const c of lb.querySelectorAll('[role="option"][data-hovercard-id*="@"]')) {
        out.push({ email: c.getAttribute('data-hovercard-id').toLowerCase(), el: c });
      }
    }
    return out;
  }

  // 스페이스 멤버 패널(화면 오른쪽 [role=listbox] 안의 멤버 행) → 이미 멤버인 이메일.
  // '사용자 추가' 대화상자 뒤에 멤버 패널이 열려 있을 때만 읽힘(없으면 빈 집합).
  function readMembers() {
    const set = new Set();
    for (const lb of document.querySelectorAll('[role="listbox"]')) {
      const r = lb.getBoundingClientRect();
      if (r.width <= 0 || r.left < window.innerWidth * 0.6 || lb.closest('[role="dialog"]')) continue;
      for (const o of lb.querySelectorAll('[role="option"] [data-hovercard-id*="@"]')) {
        set.add(o.getAttribute('data-hovercard-id').toLowerCase());
      }
    }
    return set;
  }

  function readRecipients(input) {
    return new Set(chipList(input).map((c) => c.email));
  }

  // 칩의 ✕ 아이콘(svg)에 좌표가 있는 포인터 이벤트를 보내면 삭제됨
  async function removeRecipient(input, email) {
    const key = email.toLowerCase();
    const chip = chipList(input).find((c) => c.email === key);
    if (!chip) return true;
    const x = [...chip.el.querySelectorAll('svg')].find((s) => s.getBoundingClientRect().width > 0);
    if (!x) return false;
    const b = x.getBoundingClientRect();
    const o = { bubbles: true, cancelable: true, view: window, clientX: b.left + b.width / 2,
      clientY: b.top + b.height / 2, button: 0, pointerId: 1, pointerType: 'mouse', isPrimary: true };
    for (const t of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click']) {
      x.dispatchEvent(t.startsWith('pointer') ? new PointerEvent(t, o) : new MouseEvent(t, o));
    }
    return !!(await waitFor(() => !readRecipients(input).has(key), 1500));
  }

  async function addPerson(input, email) {
    // 이미 칩으로 있으면 그대로 둠(다시 고르면 Chat이 칩을 지워 버림)
    if (readRecipients(input).has(email.toLowerCase())) return true;
    const dlg = input.closest('[role="dialog"]');
    // 새 채팅 팝업: 이메일을 입력하고 바로 Tab을 눌러 칩으로 확정(자동완성을 기다려 클릭하는 것보다 빠름).
    // 칩에 그 이메일이 실제로 생겼을 때만 성공으로 보고, 아니면 아래의 자동완성 클릭 방식으로 넘어감
    if (!dlg) {
      const key0 = email.toLowerCase();
      const hasChip = () => readRecipients(findRecipientInput() || input).has(key0);
      // 입력창에 포커스가 없으면(조직도 패널을 눌러 포커스가 옮겨진 상태) 먼저 포커스를 주고 Chat이 정리될 시간을 줌.
      // 포커스 직후에 입력하면 값이 지워지는 일이 있어 첫 사람이 느렸음
      if (document.activeElement !== input) { input.focus(); await sleep(250); }
      const end = Date.now() + 3500;
      let lastPress = 0;
      let typed = false;
      while (Date.now() < end) {
        const cur = findRecipientInput() || input;
        input = cur;
        if (hasChip()) { await sleep(100); return true; }
        // 값이 없거나(지워짐/입력창 교체) 처음이면 입력, 값이 있으면 0.5초마다 Tab 재시도
        if (!typed || currentText(cur) === '') {
          setValue(cur, email);
          typed = true;
          await sleep(120);
          pressKey(cur, 'Tab');
          lastPress = Date.now();
        } else if (Date.now() - lastPress > 500) {
          pressKey(cur, 'Tab');
          lastPress = Date.now();
        }
        await sleep(60);
      }
      const left = findRecipientInput();
      if (left && currentText(left) !== '') setValue(left, '');
    }
    // 창이 막 열린 직후에는 Chat이 입력을 놓쳐 자동완성이 안 뜰 수 있음 → 비웠다가 다시 입력하며 최대 3번 시도
    let sug = null;
    for (let t = 0; t < 3 && !sug; t++) {
      if (t > 0) { setValue(input, ''); await sleep(250); input = (!input.isConnected && findRecipientInput()) || input; }
      setValue(input, email);
      // 직전 칩을 만든 뒤 Chat이 입력창을 새로 그리면 입력한 값이 사라진 입력창에 남음 → 새 입력창에 바로 다시 입력
      sug = await waitFor(() => {
        if (!input.isConnected) {
          const cur = findRecipientInput();
          if (!cur) return null;
          input = cur;
          setValue(input, email);
          return null;
        }
        if (!dlg && currentText(input) === '' && !readRecipients(input).has(email.toLowerCase())) {
          setValue(input, email); // 값이 지워졌으면 다시 입력
          return null;
        }
        return findSuggestion(email, dlg);
      }, t === 0 ? 2500 : 3500, 80);
    }
    if (sug) {
      fireClick(sug);
    } else if (dlg) {
      // 대화상자에서는 Enter가 확정(추가)으로 이어질 수 있어 누르지 않음
      setValue(input, '');
      return false;
    } else {
      pressKey(input, 'Tab');
      await sleep(400);
      if (currentText(input) !== '') pressKey(input, 'Enter');
    }
    // 칩으로 변환되면 성공(입력창이 비워지거나 칩 목록에 이메일이 생김)
    const key = email.toLowerCase();
    const ok = () => !input.isConnected || currentText(input) === '' ||
      readRecipients(findRecipientInput() || input).has(key);
    let done = await waitFor(ok, 1500);
    if (!done && !dlg) {
      // 클릭이 먹지 않는 경우(예: 처음 대화하는 외부 사용자) 사람이 하듯 Tab으로 확정
      pressKey(input, 'Tab');
      done = await waitFor(ok, 1500);
    }
    if (!done) { setValue(input, ''); return false; }
    await sleep(150);
    return true;
  }

  // 새 채팅 팝업 열기(이미 열려 있으면 그대로)
  async function ensureDialog() {
    let input = findRecipientInput();
    if (input) return input;
    const btn = findNewChatButton();
    if (!btn) return null;
    fireClick(btn);
    return waitFor(findRecipientInput, 4000);
  }

  async function startChat(input) {
    const btn = await waitFor(() => {
      const b = findStartButton(input);
      return b && !isDisabled(b) ? b : null;
    }, 3000);
    if (!btn) return false;
    fireClick(btn);
    return true;
  }

  // ---- 새 채팅 팝업 메뉴("메시지 요청" 아래)에 '조직도' 행 주입 ----
  // Chat은 Trusted Types를 쓰므로 innerHTML 없이 DOM API로 생성합니다.
  const ROW_ATTR = 'data-oc-row';
  const BTN_ATTR = 'data-oc-dlgbtn'; // 스페이스 '사용자 추가' 대화상자 안의 버튼
  const RE_MSGREQ = /^(메시지 요청|message requests?)$/i;
  const ROW_CSS = `
[${ROW_ATTR}]{display:flex;align-items:center;height:52px;padding-left:12px;box-sizing:border-box;cursor:pointer;
  font:400 14px "Google Sans",Roboto,Arial,sans-serif;color:#1f1f1f;user-select:none}
[${ROW_ATTR}]:hover{background:rgba(127,127,127,.18)}
[${ROW_ATTR}] .oc-ic{width:32px;height:32px;display:flex;align-items:center;justify-content:center;margin-right:16px;color:inherit;opacity:.8}
[${BTN_ATTR}]{display:inline-flex;align-items:center;height:40px;padding:0 12px;margin-right:8px;border-radius:20px;cursor:pointer;
  font:500 14px "Google Sans","Google Sans Flex",Roboto,Arial,sans-serif;color:#0b57d0;user-select:none}
[${BTN_ATTR}]:hover{background:rgba(11,87,208,.08)}
[${BTN_ATTR}][data-dark]{color:#a8c7fa}
[${BTN_ATTR}][data-dark]:hover{background:rgba(168,199,250,.12)}`;
  // Material "corporate_fare"
  const ICON_PATH = 'M12 7V3H2v18h20V7H12zM6 19H4v-2h2v2zm0-4H4v-2h2v2zm0-4H4V9h2v2zm0-4H4V5h2v2zm4 12H8v-2h2v2zm0-4H8v-2h2v2zm0-4H8V9h2v2zm0-4H8V5h2v2zm10 12h-8v-2h2v-2h-2v-2h2v-2h-2V9h8v10zm-2-8h-2v2h2v-2zm0 4h-2v2h2v-2z';
  let rowClick = null;
  let rowHandlers = false;

  function buildRow() {
    const NS = 'http://www.w3.org/2000/svg';
    const row = document.createElement('div');
    row.setAttribute(ROW_ATTR, '');
    const ic = document.createElement('span');
    ic.className = 'oc-ic';
    const svg = document.createElementNS(NS, 'svg');
    svg.setAttribute('viewBox', '0 0 24 24');
    svg.setAttribute('width', '24');
    svg.setAttribute('height', '24');
    svg.setAttribute('fill', 'currentColor');
    const path = document.createElementNS(NS, 'path');
    path.setAttribute('d', ICON_PATH);
    svg.appendChild(path);
    ic.appendChild(svg);
    const tx = document.createElement('span');
    tx.textContent = '조직도';
    row.append(ic, tx);
    return row;
  }

  function installRowHandlers() {
    if (rowHandlers) return;
    rowHandlers = true;
    const inRow = (e) => e.target && e.target.closest && e.target.closest(`[${ROW_ATTR}],[${BTN_ATTR}]`);
    // 팝업은 포커스를 잃으면 닫히므로 mousedown 기본동작(포커스 이동)을 막고,
    // Chat 자신의 행 선택 로직이 이 행을 처리하지 않도록 이벤트를 차단합니다.
    for (const t of ['pointerdown', 'pointerup', 'mouseup']) {
      window.addEventListener(t, (e) => { if (inRow(e)) e.stopPropagation(); }, true);
    }
    window.addEventListener('mousedown', (e) => {
      if (inRow(e)) { e.stopPropagation(); e.preventDefault(); }
    }, true);
    window.addEventListener('click', (e) => {
      if (!inRow(e)) return;
      e.stopPropagation();
      e.preventDefault();
      if (rowClick) rowClick();
    }, true);
  }

  // 메뉴가 보이면 행을 넣고 true, 메뉴가 없으면(검색어 입력 중/팝업 닫힘) 행을 지우고 false
  function syncMenuRow(onClick) {
    rowClick = onClick;
    installRowHandlers();
    const existing = document.querySelector(`[${ROW_ATTR}]`);
    const anchor = [...document.querySelectorAll('[role="option"]')]
      .find((e) => visible(e) && RE_MSGREQ.test(e.textContent.trim()));
    if (!anchor) { if (existing) existing.remove(); return false; }
    // 글자/아이콘 색은 옆 행('메시지 요청')의 실제 색을 따름(다크 테마에서 글자가 묻히지 않도록)
    const tone = (row) => {
      const leaf = [...anchor.querySelectorAll('*')].reverse().find((e) => e.children.length === 0 && e.textContent.trim()) || anchor;
      const c = getComputedStyle(leaf).color;
      if (row.style.color !== c) row.style.color = c;
    };
    if (existing && existing.previousElementSibling === anchor) { tone(existing); return true; }
    if (existing) existing.remove();
    ensureStyle();
    const row = buildRow();
    anchor.after(row);
    tone(row);
    return true;
  }

  function ensureStyle() {
    if (document.getElementById('oc-row-style')) return;
    const st = document.createElement('style');
    st.id = 'oc-row-style';
    st.textContent = ROW_CSS;
    (document.head || document.documentElement).appendChild(st);
  }

  // '메시지 전달' 대화상자의 입력창인지(수신자를 고르는 창이지만 스페이스 멤버 패널과는 무관)
  function isForward(input) {
    return !!input && RE_FORWARD.test((input.getAttribute('aria-label') || '').trim()) && !!input.closest('[role="dialog"]');
  }

  // 입력창이 새 채팅 팝업('popup')인지, 스페이스 사용자 추가 같은 모달('dialog')인지
  function context(input) {
    if (!input) return null;
    return input.closest('[role="dialog"]') ? 'dialog' : 'popup';
  }

  // 모달의 하단 버튼 영역("취소" 왼쪽)에 '조직도' 버튼 주입. 주입돼 있으면 true
  const RE_CANCEL = /^(취소|cancel)$/i;
  function syncDialogButton(input, onClick) {
    rowClick = onClick;
    installRowHandlers();
    const dlg = input && input.closest('[role="dialog"]');
    if (!dlg) return false;
    const have = dlg.querySelector(`[${BTN_ATTR}]`);
    if (have) {
      alignToCancel(dlg, have);
      const dk = isDarkNear(have);
      if (have.hasAttribute('data-dark') !== dk) have.toggleAttribute('data-dark', dk);
      return true;
    }
    const cancel = [...dlg.querySelectorAll('button')]
      .find((b) => RE_CANCEL.test((b.getAttribute('aria-label') || b.textContent || '').trim()));
    const foot = cancel && cancel.parentElement && cancel.parentElement.parentElement;
    if (!foot) return false;
    ensureStyle();
    const btn = document.createElement('div');
    btn.setAttribute(BTN_ATTR, '');
    btn.setAttribute('role', 'button');
    btn.textContent = '조직도';
    foot.prepend(btn);
    if (isDarkNear(btn)) btn.setAttribute('data-dark', '');
    alignToCancel(dlg, btn);
    return true;
  }

  // '취소' 버튼과 세로 중심을 맞춤(대화상자마다 버튼 래퍼의 여백이 달라 어긋나는 것을 보정)
  function alignToCancel(dlg, btn) {
    const cancel = [...dlg.querySelectorAll('button')]
      .find((b) => RE_CANCEL.test((b.getAttribute('aria-label') || b.textContent || '').trim()));
    if (!cancel || !visible(cancel) || !visible(btn)) return;
    const cr = cancel.getBoundingClientRect();
    const br = btn.getBoundingClientRect();
    const cur = parseFloat(btn.dataset.dy || '0');
    const dy = Math.round((cr.top + cr.height / 2) - (br.top + br.height / 2) + cur);
    if (dy !== cur) {
      btn.dataset.dy = String(dy);
      btn.style.transform = dy ? `translateY(${dy}px)` : '';
    }
  }

  // ---- 사이드바 '채팅 메시지'의 1:1 DM 행 읽기 ----
  // 행: [role=listitem][data-group-id^="dm/"], 상대 이메일: 아바타의 data-hovercard-id,
  // 읽지 않음: 이름 글씨가 굵음(700) + 오른쪽에 개수 배지. (메인 목록 행은 높이로 제외)
  function readDMs() {
    const map = new Map(); // email -> { unread, el }
    for (const it of document.querySelectorAll('[role="listitem"][data-group-id^="dm/"]')) {
      const r = it.getBoundingClientRect();
      if (r.width === 0 || r.left > 300 || r.height > 40) continue;
      const hov = it.querySelector('[data-hovercard-id]');
      const email = ((hov && hov.getAttribute('data-hovercard-id')) || '').toLowerCase();
      if (!email) continue;
      const nm = it.querySelector('[jsname="oU6v8b"]') ||
        [...it.querySelectorAll('span')].find((s) => visible(s) && s.getBoundingClientRect().left > 60);
      const bold = !!nm && parseInt(getComputedStyle(nm).fontWeight, 10) >= 600;
      let unread = 0;
      if (bold) {
        unread = 1;
        for (const e of it.querySelectorAll('*')) { // 오른쪽 개수 배지 "3" 등
          if (e.children.length || !visible(e) || e.getBoundingClientRect().left < r.left + 300) continue;
          const m = e.textContent.trim().match(/^(\d+)/);
          if (m) { unread = parseInt(m[1], 10); break; }
        }
      }
      map.set(email, { unread, el: it });
    }
    return map;
  }

  // 사이드바에 이미 있는 DM이면 그 행을 눌러 바로 연다(새 채팅 창 없이). 성공하면 true
  function openExistingDM(email) {
    const hit = readDMs().get(email.toLowerCase());
    if (!hit) return false;
    fireClick(hit.el.querySelector('[role="link"]') || hit.el);
    return true;
  }

  // ---- 화면에 이미 로드된 구글 프로필 사진 수집 ----
  // 아바타 요소 [data-hovercard-id=이메일] 안의 <img src="https://lh3.googleusercontent.com/a/…=s20-…">.
  // 크기 파라미터(=s20-…)를 뗀 기본 URL을 돌려주고, 사용처에서 원하는 크기를 붙여 씁니다.
  // 사진이 없는 계정의 기본 아바타(…/a/default-user)는 제외.
  const RE_PHOTO = /^https:\/\/lh\d+\.googleusercontent\.com\//;
  function readAvatars() {
    const map = new Map(); // email -> 기본 URL
    for (const h of document.querySelectorAll('[data-hovercard-id*="@"]')) {
      const email = (h.getAttribute('data-hovercard-id') || '').toLowerCase();
      if (!email.includes('@') || map.has(email)) continue;
      const img = h.querySelector('img');
      if (!img || !img.complete || !img.naturalWidth) continue;
      const src = img.currentSrc || img.src || '';
      if (!RE_PHOTO.test(src) || /\/default-user/.test(src)) continue;
      map.set(email, src.replace(/=[^=/]*$/, ''));
    }
    return map;
  }

  // ---- 읽지 않은 스페이스/채팅(그룹 DM 포함) 목록 ----
  // 사이드바 행: [role=listitem][data-group-id="dm/…|space/…"] (높이 <40, 왼쪽 <300).
  // 이름: 행에서 처음 나오는 15px 텍스트, 읽지 않음: 이름이 굵음(≥600), 개수: 오른쪽 배지 숫자.
  function sidebarChatRows() {
    return [...document.querySelectorAll('[role="listitem"][data-group-id]')].filter((it) => {
      const r = it.getBoundingClientRect();
      return r.width > 0 && r.left < 300 && r.height < 40;
    });
  }

  // 행 하나의 정보. unreadOnly면 굵지 않은(읽은) 행은 null
  function chatInfo(it, unreadOnly) {
    const R = it.getBoundingClientRect();
    const leaf = [...it.querySelectorAll('*')].find((e) =>
      e.children.length === 0 && visible(e) && e.textContent.trim() &&
      e.getBoundingClientRect().left - R.left > 30 && getComputedStyle(e).fontSize === '15px');
    if (!leaf) return null;
    const bold = parseInt(getComputedStyle(leaf).fontWeight, 10) >= 600;
    if (unreadOnly && !bold) return null;
    let unread = 0;
    if (bold) {
      unread = 1;
      for (const e of it.querySelectorAll('*')) {
        if (e.children.length || !visible(e) || e.getBoundingClientRect().left < R.left + 300) continue;
        const m = e.textContent.trim().match(/^(\d+)/);
        if (m) { unread = parseInt(m[1], 10); break; }
      }
    }
    const imgs = [...it.querySelectorAll('img')].filter((i) => visible(i) && /^https:/.test(i.currentSrc || i.src || ''));
    const img = imgs[0];
    const id = it.getAttribute('data-group-id');
    // 여러 명이 있는 채팅은 사람마다 이름 요소가 따로 있음(같은 클래스) → 모두 모아 ", "로 연결
    const names = [...it.querySelectorAll('*')].filter((e) =>
      e.children.length === 0 && e.className === leaf.className && visible(e) && e.textContent.trim() &&
      getComputedStyle(e).fontSize === '15px').map((e) => e.textContent.trim());
    return {
      id, name: (names.length ? names : [leaf.textContent.trim()]).join(', '), unread,
      icon: img ? (img.currentSrc || img.src) : null,
      icons: imgs.length > 1 ? imgs.slice(0, 4).map((i) => i.currentSrc || i.src) : null,
      kind: id.startsWith('space/') ? 'space' : 'dm',
      people: names.length, // 채팅 참가자 수(이름 요소 개수). 1이면 1:1
    };
  }

  function readUnreadChats() {
    return sidebarChatRows().map((it) => chatInfo(it, true)).filter(Boolean);
  }

  // 검색용: 사이드바에 지금 보이는 모든 스페이스/그룹 채팅
  function readAllChats() {
    return sidebarChatRows().map((it) => chatInfo(it, false)).filter(Boolean);
  }

  // 사이드바에 있는 채팅/스페이스 행을 눌러 연다. 성공하면 true
  function openChatById(id) {
    const row = sidebarChatRows().find((it) => it.getAttribute('data-group-id') === id);
    if (!row) {
      // 사이드바에 접혀 있는 스페이스: 주소로 이동(Gmail 안 iframe에서는 불가)
      const m = id.match(/^space\/(.+)$/);
      const u = location.pathname.match(/^\/u\/(\d+)\//);
      if (!m || window.top !== window || location.hostname !== 'chat.google.com') return false;
      location.assign(`/u/${u ? u[1] : 0}/app/chat/${m[1]}`);
      return true;
    }
    fireClick(row.querySelector('[role="link"]') || row);
    return true;
  }

  // el 주변(조상 중 처음 불투명한 배경)이 어두운 테마인지
  function isDarkNear(el) {
    for (let e = el; e; e = e.parentElement) {
      const m = getComputedStyle(e).backgroundColor.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?/);
      if (!m || (m[4] !== undefined && +m[4] < 0.5)) continue;
      return (0.299 * +m[1] + 0.587 * +m[2] + 0.114 * +m[3]) / 255 < 0.45;
    }
    return false;
  }

  OC.chatDom = { findDialogBox, isForward, isDarkNear, readMembers, readRecipients, removeRecipient, readUnreadChats, readAllChats, openChatById, readAvatars, context, syncDialogButton, readDMs, openExistingDM, syncMenuRow, findRecipientInput, findDialogRect, inPopup, removeInjected, ensureDialog, addPerson, startChat, sleep };
})();
