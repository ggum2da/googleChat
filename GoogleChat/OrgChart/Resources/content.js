// Chat 페이지에서 새 채팅 팝업을 감지하고 조직도 패널을 연결합니다.
(function () {
  const OC = window.OC;
  if (!OC || window.__ocLoaded) return;
  window.__ocLoaded = true;
  const D = OC.chatDom;

  let loaded = false; // 데이터 로드 시도 여부
  let loading = false;
  let blocked = false; // 도메인/설정 문제로 비활성
  // 옵션에서 켜고 끄는 기능(기본 켜짐). 설정을 읽기 전에는 아무것도 그리지 않음(켜졌다 꺼지는 깜빡임 방지)
  let sidebarOn = true;
  let panelOn = true;
  let settingsReady = false;
  try {
    chrome.storage.sync.get({ enableSidebar: true, enablePanel: true }).then((v) => {
      sidebarOn = v.enableSidebar !== false;
      panelOn = v.enablePanel !== false;
      settingsReady = true;
      sync();
    }, () => { settingsReady = true; });
    chrome.storage.onChanged.addListener((ch, area) => {
      if (area !== 'sync') return;
      if (ch.enableSidebar) sidebarOn = ch.enableSidebar.newValue !== false;
      if (ch.enablePanel) panelOn = ch.enablePanel.newValue !== false;
      sync();
    });
  } catch (e) { settingsReady = true; }
  let lastAttempt = 0; // 자동 재시도 제한용

  const panel = OC.createPanel({
    onAdd: (list) => addMany(list),
    onToggle: (list, on) => toggleLive(list, on),
    onDM: (p) => directDM(p),
    onRefresh: (force = true) => loadOrg(force),
    onEscape: () => { const i = D.findRecipientInput(); if (i) i.focus(); },
  });
  document.documentElement.appendChild(panel.host);

  const sidebar = OC.createSidebar({
    onDM: (p) => directDM(p),
    onRefresh: () => loadOrg(true),
    onOpenChat: (c) => { if (!D.openChatById(c.id)) say('사이드바에서 해당 대화를 찾지 못했습니다.', true); },
  });

  // 패널과 사이드바에 같은 상태 메시지를 보여줌
  function say(msg, isErr, action, sticky) {
    panel.setStatus(msg, isErr, action);
    sidebar.setStatus(msg, isErr, action, sticky);
  }

  function send(msg) {
    return new Promise((resolve) => {
      try {
        chrome.runtime.sendMessage(msg, (res) => {
          resolve(res || { ok: false, error: chrome.runtime.lastError?.message || '응답 없음' });
        });
      } catch (e) { resolve({ ok: false, error: '확장이 업데이트되었습니다. 페이지를 새로고침하세요.' }); }
    });
  }

  async function loadOrg(force) {
    if (loading) return;
    if (loaded && force === false) return;
    loading = true;
    lastAttempt = Date.now();
    say('조직도를 불러오는 중…', false, null, true);
    const res = await send({ type: 'getOrg', force: force !== false });
    loading = false;
    if (!res.ok) {
      blocked = res.code === 'DOMAIN' || res.code === 'NO_PROFILE';
      panel.setPeople([]);
      sidebar.setPeople([]);
      say(res.error, true,
        res.code === 'AUTH' || res.code === 'FETCH'
          ? { label: '다시 시도', fn: () => loadOrg(true) } : null, true);
      return;
    }
    blocked = false;
    loaded = true;
    panel.setPeople(res.people);
    sidebar.setPeople(res.people);
    // 시각은 짧게: 오늘이면 "18:24", 아니면 "12/17 18:24"(해가 다르면 연도 포함). 이메일 없는 사원 안내는 표시하지 않음
    const d = new Date(res.updatedAt), now = new Date();
    const hm = `${d.getHours()}:${String(d.getMinutes()).padStart(2, '0')}`;
    const t = d.toDateString() === now.toDateString() ? hm
      : `${d.getFullYear() === now.getFullYear() ? '' : d.getFullYear() + '/'}${d.getMonth() + 1}/${d.getDate()} ${hm}`;
    const warns = (res.warnings || []).filter((w) => !/이메일이 없/.test(w));
    if (res.sample) { say(`샘플 데이터 · ${res.people.length}명 (회사 계정으로 로그인하면 실제 조직도가 표시됩니다)`, false, null, true); return; }
    say(`${new Set(res.people.map(OC.pkey)).size}명 · ${t}${res.cached ? ' (캐시)' : ''}${warns.length ? ' ⚠ ' + warns[0] : ''}`, warns.length > 0, null, true);
  }

  // ---- 새 채팅: 체크 = 즉시 칩 추가, 체크 해제 = 칩 삭제 (순서대로 하나씩 처리) ----
  const pending = new Map(); // email(소문자) -> 원하는 상태(true=추가, false=삭제). 처리 중 동기화가 되돌리지 않게 함
  let opQueue = Promise.resolve();
  let adding = false; // 여러 명 추가 진행 중
  let cancelAdd = false; // 사용자가 중단을 요청함
  function toggleLive(list, on) {
    for (const p of list) pending.set(p.email.toLowerCase(), on);
    opQueue = opQueue.then(async () => {
      const failed = [];
      const bulk = on && list.length > 1;
      if (bulk) { adding = true; cancelAdd = false; }
      let done = 0;
      let stopped = false;
      for (const p of list) {
        const e = p.email.toLowerCase();
        try {
          if (bulk && cancelAdd) { stopped = true; continue; } // 중단: 남은 사람은 건너뜀(finally에서 대기 상태 정리)
          let ok = true;
          if (pending.get(e) !== on) continue; // 그 사이 반대로 바뀜
          if (bulk) {
            panel.setProgress({ done, total: list.length, name: p.name, cancel: () => { cancelAdd = true; } });
          }
          if (on) {
            const input = await D.ensureDialog();
            ok = !!input && await D.addPerson(D.findRecipientInput() || input, p.email);
          } else {
            const input = D.findRecipientInput();
            ok = input ? await D.removeRecipient(input, p.email) : true;
          }
          if (!ok) failed.push(p); else done++;
        } finally {
          if (pending.get(e) === on) pending.delete(e);
        }
      }
      if (bulk) { adding = false; panel.setProgress(null); }
      if (stopped) {
        panel.setStatus(`${done}명 추가 후 중단했습니다. (남은 사람은 추가하지 않았습니다)`);
      } else if (failed.length) {
        panel.setStatus(`${on ? '추가' : '삭제'} 실패: ${failed.map((p) => p.name).join(', ')}`, true);
      } else panel.setStatus('');
    }).catch(() => { adding = false; panel.setProgress(null); });
  }

  // 새 채팅 입력창의 칩 → 패널 체크 상태
  function syncChecks(input, ctx) {
    panel.setLocked(ctx === 'dialog' && input && !D.isForward(input) ? D.readMembers() : new Set());
    const base = input ? D.readRecipients(input) : new Set();
    for (const [e, on] of pending) on ? base.add(e) : base.delete(e);
    panel.setSelected(base);
  }

  async function addMany(list) {
    if (!list.length) return;
    const dialogMode = D.context(D.findRecipientInput()) === 'dialog';
    panel.setBusy(true);
    try {
      panel.setStatus('새 채팅 창을 확인하는 중…');
      const input = await D.ensureDialog();
      if (!input) { panel.setStatus('새 채팅 창을 열 수 없습니다. "새 채팅"을 눌러 주세요.', true); return; }
      // 메시지 전달 창은 Chat이 외부 도메인 사용자를 받지 않음("외부 사용자는 포함할 수 없음") → 시도하지 않고 안내
      if (D.isForward(input)) {
        const dom = (selfEmail.split('@')[1] || '').toLowerCase();
        const ext = dom ? list.filter((p) => (p.email.split('@')[1] || '').toLowerCase() !== dom) : [];
        if (ext.length) {
          list = list.filter((p) => !ext.includes(p));
          panel.setStatus(`외부 도메인 사용자는 메시지 전달에 포함할 수 없어 제외했습니다: ${ext.map((p) => p.name).join(', ')}`, true);
          if (!list.length) return;
          await D.sleep(1800);
        }
      }
      const failed = [];
      for (let i = 0; i < list.length; i++) {
        panel.setStatus(`추가 중… ${i + 1}/${list.length} ${list[i].name}`);
        const cur = D.findRecipientInput() || input;
        if (!(await D.addPerson(cur, list[i].email))) failed.push(list[i]);
      }
      if (failed.length) {
        const names = failed.map((p) => p.name).join(', ');
        panel.setStatus(D.isForward(D.findRecipientInput())
          ? `${list.length - failed.length}명 추가, 실패: ${names} — 메시지 전달 창에서는 Chat이 검색하지 못하는 사용자(외부 도메인 등)는 추가할 수 없습니다.`
          : `${list.length - failed.length}명 추가, 실패: ${names} (메일 복사 후 직접 붙여넣기)`, true);
      } else {
        panel.setStatus(`${list.length}명을 추가했습니다. "${dialogMode ? '추가' : '채팅 시작'}" 버튼을 눌러 주세요.`);
        panel.clearSelection();
      }
    } finally { panel.setBusy(false); }
  }

  // ---- 본인 계정: 본인 항목을 눌러도 아무 일도 하지 않음 ----
  // Chat 우측 상단 계정 버튼의 aria-label("Google 계정: 이름 (email)")에서 읽고, 못 읽으면 Chrome 프로필 계정으로 대체
  let selfEmail = '';
  let selfAsked = false;
  const startedAt = Date.now();
  function readSelfFromPage() {
    for (const e of document.querySelectorAll('[aria-label*="Google 계정"], [aria-label*="Google Account"]')) {
      const m = (e.getAttribute('aria-label') || '').match(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/);
      if (m) return m[0].toLowerCase();
    }
    return '';
  }
  function setSelf(email) {
    if (!email || email === selfEmail) return;
    selfEmail = email;
    panel.setSelf(email);
    sidebar.setSelf(email);
  }
  function syncSelf() {
    if (selfEmail) return;
    setSelf(readSelfFromPage());
    if (!selfEmail && !selfAsked && Date.now() - startedAt > 5000) {
      selfAsked = true;
      send({ type: 'getAccount' }).then((r) => { if (r && r.ok && r.email) setSelf(String(r.email).toLowerCase()); });
    }
  }
  const isSelf = (p) => {
    if (!selfEmail) setSelf(readSelfFromPage());
    return !!selfEmail && p.email.toLowerCase() === selfEmail;
  };

  async function directDM(p) {
    if (!p.email) return; // 이메일이 없으면 채팅할 수 없음
    if (isSelf(p)) return; // 본인과는 DM을 시작하지 않음
    // 스페이스 '사용자 추가' 같은 모달이 열려 있으면 DM을 시작하지 않음(사람이 스페이스에 추가될 수 있음)
    if (D.context(D.findRecipientInput()) === 'dialog') {
      say('열려 있는 대화상자를 먼저 닫아 주세요.', true);
      return;
    }
    // 사이드바에 이미 있는 DM이면 새 채팅 창 없이 그 대화를 바로 연다
    if (D.openExistingDM(p.email)) { say(''); panel.close(); return; }
    say(`${p.name}님과 채팅 여는 중…`);
    const input = await D.ensureDialog();
    if (!input) { say('새 채팅 창을 열 수 없습니다.', true); return; }
    if (!(await D.addPerson(D.findRecipientInput() || input, p.email))) {
      say(`${p.name} 추가 실패. 메일 주소로 직접 검색해 주세요: ${p.email}`, true);
      return;
    }
    if (await D.startChat(D.findRecipientInput() || input)) {
      say('');
      panel.close();
    } else {
      say('"채팅 시작" 버튼을 직접 눌러 주세요.', true);
    }
  }

  // 여러 명을 추가하는 중에 Esc를 누르면 추가만 중단(새 채팅 팝업이 닫히지 않게 Esc는 여기서 소비)
  window.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape' || !adding || cancelAdd) return;
    e.stopPropagation();
    e.preventDefault();
    cancelAdd = true;
  }, true);

  // 새 채팅 팝업 감지 → 패널 앵커 갱신
  let lastKey = '';
  let popupSince = 0;
  let rowSeen = false;
  let dockedByToggle = false;

  // 새 채팅 팝업은 "입력창이 포커스를 잃을 때" 닫힌다. 조직도 패널/행/추천 사용자에 포커스가 있으면
  // 바깥을 눌러도 입력창의 포커스 해제가 일어나지 않아 안 닫히므로, 바깥 조작 시 직접 포커스를 줬다 뺀다.
  // (새 채팅 팝업에서만. 스페이스 '사용자 추가' 같은 모달 대화상자에서는 하지 않음)
  function closeIfOutside(e) {
    if (!alive()) return;
    const input = D.findRecipientInput();
    if (!input || D.context(input) === 'dialog' || document.activeElement === input) return;
    if (e.composedPath().includes(panel.host)) return;
    const path = e.composedPath();
    if (D.inPopup(input, path)) return;
    const r = D.findDialogRect(input);
    if (r && e.clientX >= r.left && e.clientX <= r.right && e.clientY >= r.top && e.clientY <= r.bottom) return;
    input.focus();
    input.blur();
  }
  window.addEventListener('mousedown', closeIfOutside, true);
  // Gmail 안에서는 팝업이 별도 iframe이라 바깥(Gmail 본문 등)을 누르면 이 iframe 창이 포커스를 잃음
  if (window.top !== window) {
    window.addEventListener('blur', () => {
      if (!alive()) return;
      const input = D.findRecipientInput();
      if (!input || D.context(input) === 'dialog' || document.activeElement === input) return;
      input.focus();
      input.blur();
      input.dispatchEvent(new FocusEvent('focusout', { bubbles: true, composed: true }));
    });
  }

  function onRowClick() {
    dockedByToggle = false;
    if (panel.isOpen) { panel.close(); return; }
    panel.open();
    loadOrg(false);
    sync(); // 다음 0.5초 주기를 기다리지 않고 바로 자리 확보(iframe 확대)를 요청
  }

  // 구글 프로필 사진: 화면에 이미 로드된 아바타에서 이메일별 URL을 모아 저장(다음 방문에도 사용)
  const avatars = new Map();
  let avatarSaveTimer = null;
  chrome.storage.local.get('avatarCache').then(({ avatarCache }) => {
    for (const [e, u] of Object.entries(avatarCache || {})) avatars.set(e, u);
    sidebar.setAvatars(new Map(avatars));
  }).catch(() => {});
  let avTick = 0;
  function syncAvatars() {
    if (++avTick % 6 !== 1) return; // 약 3초마다
    let changed = false;
    for (const [e, u] of D.readAvatars()) {
      if (avatars.get(e) !== u) { avatars.set(e, u); changed = true; }
    }
    if (!changed) return;
    while (avatars.size > 5000) avatars.delete(avatars.keys().next().value);
    sidebar.setAvatars(new Map(avatars));
    clearTimeout(avatarSaveTimer);
    avatarSaveTimer = setTimeout(() => {
      // 확장이 새로고침되면 chrome.* 호출이 동기적으로 예외를 던짐(Extension context invalidated)
      try { chrome.storage.local.set({ avatarCache: Object.fromEntries(avatars) }).catch(() => {}); } catch (e) { teardown(); }
    }, 2000);
  }

  // Chat 사이드바의 읽지 않은 DM을 조직도 사람 목록에 반영 (바뀔 때만 갱신)
  let unreadSig = '';
  const knownChats = new Map(); // id -> {id,name,icon,icons,kind}
  function syncUnread() {
    const m = new Map();
    for (const [email, v] of D.readDMs()) if (v.unread) m.set(email, v.unread);
    const all = D.readAllChats();
    const chats = all.filter((c) => c.unread > 0);
    // 검색용: 한 번이라도 화면에 보인 스페이스/그룹 채팅을 기억(접힌 목록은 DOM에 없으므로). 1:1 채팅은 사람 검색과 겹쳐서 제외
    let knownChanged = false;
    for (const c of all) {
      if (c.kind === 'dm' && c.people <= 1) continue;
      const old = knownChats.get(c.id);
      if (!old || old.name !== c.name) knownChanged = true;
      knownChats.set(c.id, { id: c.id, name: c.name, icon: c.icon, icons: c.icons, kind: c.kind });
    }
    if (knownChanged) sidebar.setKnownChats([...knownChats.values()]);
    const sig = [...m].map(([e, n]) => e + ':' + n).sort().join('|') + '#' + chats.map((c) => c.id + ':' + c.unread).join('|');
    if (sig === unreadSig) return;
    unreadSig = sig;
    sidebar.setUnread(m);
    sidebar.setUnreadChats(chats);
  }

  function autoLoad() {
    if (!loaded && !loading && !blocked && Date.now() - lastAttempt > 30000) loadOrg(false);
  }

  // Chat은 칩을 추가할 때 입력창을 잠깐 다시 그려서 한 틱 동안 입력창이 사라져 보일 수 있음.
  // 일정 시간 계속 없을 때만 '팝업이 닫혔다'고 판단.
  let goneSince = 0;
  let lastPopBox = null; // 새 채팅 팝업을 감싼 요소
  let lastSeen = false; // 직전까지 입력창이 보였는지
  let lastDialog = null; // 직전에 입력창이 들어 있던 모달 대화상자(사라졌는지 즉시 판단하기 위함)
  const GONE_MS = 1500;

  // 확장이 새로고침/업데이트되면 열려 있던 탭의 이 스크립트는 고아가 됨 → 화면 요소를 걷어내고 멈춤
  let obs = null;
  let poll = null;
  function alive() { try { return !!chrome.runtime?.id; } catch (e) { return false; } }
  function teardown() {
    clearInterval(poll); clearTimeout(timer);
    if (obs) obs.disconnect();
    try { panel.host.remove(); } catch (e) {}
    try { sidebar.unmount(); } catch (e) {}
    unpinCard(); lastWidthReq = -1; requestFrameWidth(0);
  }

  // Gmail 안의 Chat iframe: 상위 Gmail 페이지가 알려 주는 다크 테마 여부(OC.pageDark)
  window.addEventListener('message', (e) => {
    if (e.origin !== 'https://mail.google.com') return;
    const d = e.data;
    if (d && (d.ocTheme === 'dark' || d.ocTheme === 'light')) OC.pageDark = d.ocTheme === 'dark';
  });

  // Gmail 안의 iframe(새 채팅 팝업)에서는 오른쪽에 패널 둘 자리가 없으므로 상위 프레임에 iframe 폭 확대를 요청
  const inFrame = window.top !== window;
  let lastWidthReq = -1;
  let baseW = 0; // iframe을 넓히기 전의 폭
  let widenSince = 0;
  let fastTimer = 0;
  const pins = new Map(); // 폭을 고정한 요소 -> 원래 인라인 값
  function pinCard(input, w) {
    for (let e = input; e && e !== document.body && e !== document.documentElement; e = e.parentElement) {
      if (pins.has(e)) continue;
      const b = e.getBoundingClientRect();
      if (b.width < 200) continue;
      const px = Math.min(b.width, w || b.width);
      pins.set(e, { w: e.style.getPropertyValue('width'), mw: e.style.getPropertyValue('max-width') });
      e.style.setProperty('width', px + 'px', 'important');
      e.style.setProperty('max-width', px + 'px', 'important');
    }
  }
  function unpinCard() {
    for (const [e, o] of pins) {
      o.w ? e.style.setProperty('width', o.w) : e.style.removeProperty('width');
      o.mw ? e.style.setProperty('max-width', o.mw) : e.style.removeProperty('max-width');
    }
    pins.clear();
  }
  function requestFrameWidth(w) {
    if (!inFrame || w === lastWidthReq) return;
    lastWidthReq = w;
    // 안쪽 문서의 color-scheme도 함께 알려 줌(부모와 다르면 브라우저가 iframe을 불투명한 바탕으로 그림)
    const scheme = getComputedStyle(document.documentElement).colorScheme || 'normal';
    const dark = /\bdark\b/.test(scheme) && !/\blight\b/.test(scheme);
    try { window.parent.postMessage({ ocFrame: 'width', width: w, dark }, 'https://mail.google.com'); } catch (e) {}
  }

  function sync() {
    if (!alive()) { teardown(); return; }
    if (!settingsReady) return;
    const found = D.findRecipientInput();
    if (found) goneSince = 0;
    else if (!goneSince) goneSince = Date.now();
    // 입력창이 재렌더링으로 잠깐 사라지는 것과 달리, 대화상자 자체가 DOM에서 없어졌거나 숨겨졌으면 대기 없이 바로 닫힘으로 처리
    const dialogClosed = !found && ((!!lastDialog && (!lastDialog.isConnected || lastDialog.getBoundingClientRect().width === 0)) ||
      // 새 채팅 팝업(role=dialog가 아님): 팝업을 감싼 요소 자체가 사라졌으면 대기 없이 닫힘으로 처리(칩 추가 중이 아닐 때)
      (!lastDialog && pending.size === 0 && !!lastPopBox && (!lastPopBox.isConnected || lastPopBox.getBoundingClientRect().width === 0)));
    const gone = !found && (dialogClosed || (Date.now() - goneSince >= GONE_MS && pending.size === 0));
    const input = found;
    const transient = !found && !gone && lastSeen; // 입력창이 잠깐 안 보이는 중: 패널/선택 상태를 건드리지 않음
    if (found) { lastSeen = true; lastDialog = found.closest('[role="dialog"]'); lastPopBox = lastDialog ? null : D.findDialogBox(found); }
    if (gone) { lastSeen = false; lastDialog = null; lastPopBox = null; }
    // 왼쪽 사이드바 '조직도' 섹션 (사이드바가 없는 프레임에서는 아무 일도 하지 않음)
    syncSelf();
    if (blocked || !sidebarOn) sidebar.unmount();
    else if (sidebar.mount()) { autoLoad(); syncUnread(); syncAvatars(); }
    if (transient) return;
    // 새 채팅/멤버 추가 조직도를 끈 경우: 주입한 행·버튼과 패널을 모두 걷어냄
    if (!panelOn) { D.removeInjected(); panel.setPillEnabled(false); releasePanel(true); return; }
    // 팝업 메뉴에 '조직도' 행 주입 (검색어 입력 중 메뉴가 사라지면 행도 사라짐)
    const ctx = D.context(input);
    panel.setMode(ctx);
    if (input) panel.setTheme(D.isDarkNear(input) ? 'dark' : 'light');
    syncChecks(input, ctx);
    const injected = !blocked && (ctx === 'dialog' ? D.syncDialogButton(input, onRowClick) : D.syncMenuRow(onRowClick));
    if (input && !popupSince) popupSince = Date.now();
    if (!input) { popupSince = 0; rowSeen = false; }
    if (injected) rowSeen = true;
    // 행 주입이 계속 안 되면(Chat UI 변경) 보조 버튼으로 대체
    panel.setPillEnabled(!!input && !rowSeen && Date.now() - popupSince > 2000);
    if (input && !blocked) {
      let r = D.findDialogRect(input);
      if (inFrame) {
        // iframe을 넓히면 팝업을 감싼 요소도 같이 넓어져 오른쪽 끝이 커지는 되먹임이 생김
        // → 넓히기 전의 폭(baseW)을 넘지 않게 제한해서 팝업 카드 오른쪽 끝으로 취급
        if (lastWidthReq <= 0) baseW = window.innerWidth;
        r = { left: r.left, top: r.top, right: Math.min(r.right, baseW || r.right), bottom: r.bottom };
      }
      const key = [r.left, r.top, r.right, r.bottom].map(Math.round).join(',');
      if (key !== lastKey) { lastKey = key; panel.setAnchor(r); }
      // 패널 둘 자리가 모자랄 때만 넓힘(넓은 iframe을 줄이지 않도록)
      const need = Math.ceil(r.right + 8 + 348 + 8);
      const wantWide = inFrame && panel.isOpen && need > (baseW || window.innerWidth);
      if (wantWide) {
        // 팝업 카드가 iframe 폭만큼 늘어나지 않게 폭을 고정한 뒤 넓힘. 넓어지기 전에는 패널을 숨겨 겹쳐 뜨는 장면을 없앰
        pinCard(input, baseW);
        if (!widenSince) widenSince = Date.now();
        const holding = window.innerWidth < need - 4 && Date.now() - widenSince < 1500;
        panel.setHold(holding);
        if (holding && !fastTimer) fastTimer = setTimeout(() => { fastTimer = 0; sync(); }, 30); // 넓어지는 즉시 보이도록 빠르게 재확인
      } else {
        widenSince = 0;
        unpinCard();
        panel.setHold(false);
      }
      requestFrameWidth(wantWide ? need : 0);
      autoLoad();
    } else {
      releasePanel(false);
    }
  }

  // 패널 정리: 팝업이 닫혔거나 기능을 껐을 때
  function releasePanel(force) {
    if (force && panel.isOpen) panel.close();
    if (lastKey === 'none') return;
    unpinCard(); panel.setHold(false); widenSince = 0;
    requestFrameWidth(0);
    lastKey = 'none';
    panel.setAnchor(null);
    if (!dockedByToggle) panel.close(); // 팝업과 함께 열린 패널은 팝업이 닫히면 같이 닫기
  }
  let timer = null;
  // iframe 폭이 바뀌면(Gmail) 패널 위치를 다시 계산
  window.addEventListener('resize', () => { lastKey = ''; sync(); });
  obs = new MutationObserver(() => { clearTimeout(timer); timer = setTimeout(sync, 200); });
  obs.observe(document.body, { childList: true, subtree: true });
  poll = setInterval(sync, 500); // 팝업 위치 이동 추적
  sync();

  chrome.runtime.onMessage.addListener((msg) => {
    if (msg.type === 'toggle' && panelOn) {
      panel.toggle();
      dockedByToggle = panel.isOpen && lastKey === 'none';
      if (panel.isOpen) loadOrg(false);
    }
  });
})();
