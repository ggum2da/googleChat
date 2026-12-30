// 조직도 패널 UI (Shadow DOM으로 Chat 스타일과 격리). 사용자 데이터는 textContent로만 렌더링.
(function () {
  const OC = (window.OC = window.OC || {});

  const CSS = `
:host{all:initial;--bg:#fff;--fg:#1f1f1f;--mut:#666;--line:#e3e3e3;--h:#f1f3f4;--qb:#c7c7c7;--qbg:#fff;--link:#0b57d0;--err:#b3261e;--dmh:#e8f0fe;--sec:#e8eaed;--dis:#c7c7c7;--cs:light}
:host([data-theme="dark"]){--bg:#2d2f33;--fg:#e3e3e3;--mut:#a8abaf;--line:#444746;--h:rgba(255,255,255,.1);--qb:#5f6368;--qbg:#1f1f1f;--link:#a8c7fa;--err:#f2b8b5;--dmh:#2a3a56;--sec:#444746;--dis:#444746;--cs:dark}
*{box-sizing:border-box;font-family:"Google Sans",Roboto,"Noto Sans KR",Arial,sans-serif}
.pill{position:fixed;width:auto;white-space:nowrap;z-index:2147483646;display:none;padding:8px 14px;border:0;border-radius:18px;
  background:#0b57d0;color:#fff;font-size:13px;cursor:pointer;box-shadow:0 2px 8px rgba(0,0,0,.3)}
.pill:hover{background:#0a4cb8}
.panel{position:fixed;z-index:2147483647;display:none;flex-direction:column;width:340px;background:var(--bg);color:var(--fg);color-scheme:var(--cs);
  border-radius:12px;box-shadow:0 4px 24px rgba(0,0,0,.28);overflow:hidden;font-size:13px}
.panel{animation:oc-in .16s ease-out}
@keyframes oc-in{from{opacity:0;transform:translateX(-6px)}to{opacity:1;transform:none}}
@media (prefers-reduced-motion:reduce){.panel{animation:none}}
.hd{display:flex;align-items:center;gap:6px;padding:10px 12px;border-bottom:1px solid var(--line)}
.hd b{flex:1;font-size:14px}
.ib{border:0;background:transparent;cursor:pointer;font-size:15px;padding:4px 6px;border-radius:6px}
.ib{color:var(--fg)}
.ib:hover{background:var(--h)}
.q{margin:8px 12px;padding:8px 10px;border:1px solid var(--qb);border-radius:8px;font-size:13px;outline:none;background:var(--qbg);color:var(--fg)}
.q:focus{border-color:var(--link)}
.st{padding:0 12px 6px;color:var(--mut);font-size:12px;min-height:16px}
.st.err{color:var(--err)}
.st a{margin-left:6px;color:var(--link);cursor:pointer;text-decoration:underline}
.tree{flex:1;overflow:auto;padding:0 4px 8px}
.grp>.gh{display:flex;align-items:center;gap:4px;padding:5px 8px;cursor:pointer;border-radius:6px;font-weight:600}
.grp>.gh:hover{background:var(--h)}
.grp .arrow{width:14px;color:var(--mut);font-size:10px}
.grp .cnt{color:var(--mut);font-weight:400;font-size:12px}
.kids{margin-left:14px}
.p{display:flex;align-items:center;gap:6px;padding:4px 8px;border-radius:6px}
.p:hover{background:var(--h)}
.p .nm{flex:1;min-width:0}
.p .n1{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.p .n2{color:var(--mut);font-size:11px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.dm{border:1px solid var(--qb);background:var(--bg);color:var(--fg);border-radius:12px;padding:2px 8px;font-size:11px;cursor:pointer}
.dm:hover{background:var(--dmh);border-color:var(--link);color:var(--link)}
.panel.nodm .dm{display:none}
.p.lk .nm{opacity:.55;cursor:default}
.p.lk input{cursor:not-allowed}
.ft{display:flex;align-items:center;gap:8px;padding:10px 12px;border-top:1px solid var(--line)}
.ft .sp{flex:1;color:var(--mut)}
.btn{border:0;border-radius:16px;padding:7px 14px;font-size:13px;cursor:pointer;background:#0b57d0;color:#fff}
.btn:disabled{background:var(--dis);color:var(--mut);cursor:default}
.btn.sec{background:var(--sec);color:var(--fg)}
.empty{padding:20px;text-align:center;color:var(--mut)}
.pg{display:none;margin:0 12px 8px;padding:10px 12px;border-radius:12px;background:var(--dmh);border:1px solid var(--link)}
.pg.on{display:block}
.pg .pt{display:flex;align-items:center;gap:8px}
.pg .pm{flex:1;min-width:0;font-weight:700;font-size:13px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.pg .bar{height:6px;margin-top:8px;border-radius:3px;background:var(--line);overflow:hidden}
.pg .fill{height:100%;width:0;background:var(--link);transition:width .2s}
.pg .btn{padding:5px 12px;font-size:12px;background:#b3261e;color:#fff}
.cf{position:absolute;inset:0;z-index:5;display:none;align-items:center;justify-content:center;background:rgba(0,0,0,.38);padding:20px}
.cf.on{display:flex}
.cf .card{width:100%;background:var(--bg);color:var(--fg);border-radius:16px;padding:20px 20px 16px;box-shadow:0 6px 28px rgba(0,0,0,.4)}
.cf .ct{font-size:15px;font-weight:700;line-height:1.4}
.cf .cd{margin-top:8px;color:var(--mut);font-size:13px;line-height:1.5}
.cf .cb{display:flex;justify-content:flex-end;gap:8px;margin-top:18px}
`;

  function el(tag, cls, text) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  }

  function buildTree(people) {
    const root = { name: '', kids: new Map(), people: [] };
    for (const p of people) {
      let node = root;
      for (const seg of p.path) {
        if (!node.kids.has(seg)) node.kids.set(seg, { name: seg, kids: new Map(), people: [] });
        node = node.kids.get(seg);
      }
      node.people.push(p);
    }
    return root;
  }

  const allPeople = (n) => [...n.people, ...[...n.kids.values()].flatMap(allPeople)];

  OC.buildTree = buildTree;
  OC.allPeople = allPeople;

  OC.createPanel = function ({ onAdd, onToggle, onDM, onRefresh, onEscape }) {
    const host = el('div');
    host.style.cssText = 'all:initial';
    const root = host.attachShadow({ mode: 'open' });
    root.appendChild(el('style', null, CSS));

    const pill = el('button', 'pill', '🏢 조직도');
    const panel = el('div', 'panel');
    root.append(pill, panel);

    const hd = el('div', 'hd');
    const title = el('b', null, '조직도');
    const bRefresh = el('button', 'ib', '⟳'); bRefresh.title = '새로고침';
    const bClose = el('button', 'ib', '✕'); bClose.title = '닫기';
    hd.append(title, bRefresh, bClose);
    const q = el('input', 'q'); q.placeholder = '이름 · 이메일 · 부서 검색';
    const st = el('div', 'st');
    const treeEl = el('div', 'tree');
    const ft = el('div', 'ft');
    const sel = el('span', 'sp', '0명 선택');
    const bCopy = el('button', 'btn sec', '메일 복사');
    const bAdd = el('button', 'btn', '채팅에 추가');
    ft.append(sel, bCopy, bAdd);
    const cf = el('div', 'cf');
    const cfCard = el('div', 'card');
    const cfTitle = el('div', 'ct');
    const cfDesc = el('div', 'cd');
    const cfBtns = el('div', 'cb');
    const cfNo = el('button', 'btn sec', '취소');
    const cfYes = el('button', 'btn', '추가');
    cfBtns.append(cfNo, cfYes);
    cfCard.append(cfTitle, cfDesc, cfBtns);
    cf.appendChild(cfCard);
    const pg = el('div', 'pg');
    const pgMsg = el('span', 'pm');
    const pgStop = el('button', 'btn', '중단 · Esc');
    const pgBar = el('div', 'bar');
    const pgFill = el('div', 'fill');
    pgBar.appendChild(pgFill);
    const pgTop = el('div', 'pt');
    pgTop.append(pgMsg, pgStop);
    pg.append(pgTop, pgBar);
    panel.append(hd, q, st, pg, treeEl, ft, cf);

    let people = [];
    let tree = buildTree([]);
    const selected = new Set();
    const collapsed = new Set(); // path key
    let firstRender = true;
    let anchor = null;
    let open = false;
    let pillOn = false; // 메뉴 행 주입이 실패했을 때만 보조 버튼 사용
    let self = ''; // 본인 이메일(소문자): DM 버튼 숨김
    const locked = new Set(); // 이미 스페이스 멤버인 사람(소문자 이메일): 체크된 채로 비활성
    let hold = false; // 자리가 확보되기 전에는 숨김(Gmail iframe 확대 대기)
    let live = true; // 새 채팅: 체크=즉시 추가/해제, 칩과 양방향 동기화 (대화상자 모드에서는 false)

    function setStatus(msg, isErr, action) {
      st.textContent = msg || '';
      st.classList.toggle('err', !!isErr);
      if (action) {
        const a = el('a', null, action.label);
        a.addEventListener('click', action.fn);
        st.appendChild(a);
      }
    }

    const BULK_LIMIT = 10;
    // 패널 위에 눈에 띄는 확인 카드를 띄움(Esc/취소/바깥 클릭은 취소)
    function askBulk(name, n, yes) {
      cfTitle.textContent = `'${name}' ${n}명을 한 번에 추가할까요?`;
      cfDesc.textContent = '부서 전체가 선택됩니다. 잘못 누른 것이면 취소하세요.';
      cf.classList.add('on');
      const done = (go) => {
        cf.classList.remove('on');
        cfYes.onclick = cfNo.onclick = cf.onclick = null;
        if (go) yes();
      };
      cfYes.onclick = () => done(true);
      cfNo.onclick = () => done(false);
      cf.onclick = (e) => { if (e.target === cf) done(false); };
    }

    function updateSel() {
      sel.textContent = `${selected.size}명 선택`;
      bAdd.disabled = bCopy.disabled = selected.size === 0;
    }

    const matches = (p, term) => OC.search.matches(p, term);
    let curTerm = ''; // 이름 강조에 사용하는 현재 검색어

    function personRow(p) {
      const row = el('div', 'p');
      const noEmail = !p.email;
      const isMe = !!self && !noEmail && p.email.toLowerCase() === self;
      const isLocked = noEmail || isMe || locked.has(p.email.toLowerCase());
      const cb = el('input'); cb.type = 'checkbox'; cb.checked = isLocked || selected.has(p.email);
      if (isLocked) {
        cb.disabled = true; row.classList.add('lk');
        row.title = noEmail ? '이메일 정보가 없어 채팅할 수 없습니다' : isMe ? '본인은 선택할 수 없습니다' : '이미 이 스페이스의 멤버입니다';
      }
      if (noEmail || (isMe && !locked.has(self))) cb.checked = false; // 본인/이메일 없음: 체크 안 된 채로 비활성(이미 멤버인 경우만 체크 표시) // 이메일 없는 사람은 체크 상태가 아님(잠금과 구분)
      cb.addEventListener('change', () => {
        cb.checked ? selected.add(p.email) : selected.delete(p.email);
        updateSel();
        if (live && onToggle) onToggle([p], cb.checked);
      });
      const nm = el('div', 'nm');
      const n1 = el('div', 'n1');
      OC.search.fill(n1.appendChild(el('span')), p.name, curTerm);
      if (p.title) n1.appendChild(document.createTextNode(' ' + p.title));
      const n2 = el('div', 'n2');
      OC.search.fill(n2, p.email, curTerm);
      nm.append(n1, n2);
      nm.style.cursor = 'pointer';
      nm.addEventListener('click', () => { if (!isLocked) cb.click(); });
      const dm = el('button', 'dm', 'DM');
      dm.title = '바로 1:1 채팅';
      dm.addEventListener('click', () => onDM(p));
      if (noEmail || (self && p.email.toLowerCase() === self)) { dm.style.visibility = 'hidden'; nm.title = noEmail ? '이메일 없음' : '본인'; }
      row.append(cb, nm, dm);
      return row;
    }

    function groupNode(node, key, term, depth) {
      const list = term ? allPeople(node).filter((p) => matches(p, term)) : allPeople(node);
      if (!list.length) return null;
      const g = el('div', 'grp');
      const isOpen = term ? true : firstRender ? depth === 0 : !collapsed.has(key);
      if (!term && firstRender && depth > 0) collapsed.add(key);
      const gh = el('div', 'gh');
      const arrow = el('span', 'arrow', isOpen ? '▼' : '▶');
      const gcb = el('input'); gcb.type = 'checkbox';
      const free = list.filter((p) => p.email && p.email.toLowerCase() !== self && !locked.has(p.email.toLowerCase()));
      gcb.checked = free.every((p) => selected.has(p.email));
      if (!free.length) gcb.disabled = true;
      gcb.addEventListener('click', (e) => e.stopPropagation());
      const apply = (on) => {
        free.forEach((p) => (on ? selected.add(p.email) : selected.delete(p.email)));
        render();
        if (live && onToggle && free.length) onToggle(free, on);
      };
      gcb.addEventListener('change', () => {
        const on = gcb.checked;
        // 부서를 잘못 눌러 많은 인원이 한꺼번에 추가되는 것을 막기 위해, 일정 인원을 넘으면 확인을 받음
        if (on && free.length > BULK_LIMIT) {
          gcb.checked = false;
          askBulk(node.name, free.length, () => apply(true));
          return;
        }
        apply(on);
      });
      gh.append(arrow, gcb, el('span', null, node.name), el('span', 'cnt', `(${list.length})`));
      gh.addEventListener('click', () => {
        collapsed.has(key) || (!term && firstRender && depth > 0) ? collapsed.delete(key) : collapsed.add(key);
        render();
      });
      g.appendChild(gh);
      if (isOpen) {
        const kids = el('div', 'kids');
        for (const p of node.people) if (!term || matches(p, term)) kids.appendChild(personRow(p));
        for (const [name, child] of node.kids) {
          const c = groupNode(child, key + '/' + name, term, depth + 1);
          if (c) kids.appendChild(c);
        }
        g.appendChild(kids);
      }
      return g;
    }

    function render() {
      const term = q.value.trim().toLowerCase();
      curTerm = term;
      treeEl.replaceChildren();
      let any = false;
      for (const [name, child] of tree.kids) {
        const g = groupNode(child, name, term, 0);
        if (g) { treeEl.appendChild(g); any = true; }
      }
      for (const p of tree.people) {
        if (!term || matches(p, term)) { treeEl.appendChild(personRow(p)); any = true; }
      }
      if (!any) treeEl.appendChild(el('div', 'empty', people.length ? '검색 결과가 없습니다.' : '조직도 데이터가 없습니다.'));
      firstRender = false;
      updateSel();
    }

    function place(elm, pos) {
      // left/right를 항상 함께 지정해 이전 값이 남아 늘어나는 문제 방지
      elm.style.left = pos.left != null ? pos.left + 'px' : 'auto';
      elm.style.right = pos.right != null ? pos.right + 'px' : 'auto';
      elm.style.top = pos.top + 'px';
    }

    function position() {
      if (!anchor) {
        place(panel, { right: 16, top: 72 });
        place(pill, { right: 16, top: 72 });
        panel.style.height = Math.min(640, window.innerHeight - 88) + 'px';
        return;
      }
      const left = Math.max(8, Math.min(anchor.right + 8, window.innerWidth - 348));
      const top = Math.max(8, anchor.top);
      place(panel, { left, top });
      place(pill, { left, top });
      panel.style.height = Math.min(640, window.innerHeight - top - 16) + 'px';
    }

    function show() {
      panel.style.display = open && !hold ? 'flex' : 'none';
      pill.style.display = !open && anchor && pillOn ? 'block' : 'none';
      position();
    }

    q.addEventListener('input', render);
    bClose.addEventListener('click', () => { open = false; show(); });
    bRefresh.addEventListener('click', () => onRefresh());
    pill.addEventListener('click', () => { open = true; show(); q.focus(); onRefresh(false); });
    bAdd.addEventListener('click', () => onAdd([...selected].map((e) => people.find((p) => p.email === e)).filter(Boolean)));
    bCopy.addEventListener('click', async () => {
      try { await navigator.clipboard.writeText([...selected].join(', ')); setStatus('메일 주소를 복사했습니다.'); }
      catch (e) { setStatus('복사 실패: ' + e.message, true); }
    });

    // Chat의 새 채팅 팝업은 바깥 클릭/포커스 이동 시 닫힙니다. 패널에서 발생한 이벤트를
    // window 캡처 단계에서 차단해 Chat이 "바깥 조작"으로 인식하지 못하게 합니다.
    // (실제 Chat에서 검증: 마우스·포커스 이벤트를 막으면 팝업이 유지됨)
    const fromPanel = (e) => e.composedPath().includes(host);
    const toPanel = (e) => {
      const r = e.relatedTarget;
      return !!r && (r === host || (r.getRootNode && r.getRootNode() === root));
    };
    for (const t of ['pointerdown', 'pointerup', 'mouseup', 'touchstart', 'touchend', 'keydown', 'keyup', 'keypress']) {
      window.addEventListener(t, (e) => { if (fromPanel(e)) e.stopPropagation(); }, true);
    }
    // 휠: 모달(스페이스 '사용자 추가')은 바깥 스크롤을 막으므로, 패널 위의 휠은 Chat에 보내지 않고 직접 스크롤
    window.addEventListener('wheel', (e) => {
      if (!fromPanel(e)) return;
      e.stopPropagation();
      if (!e.composedPath().includes(treeEl)) return;
      const k = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? treeEl.clientHeight : 1;
      treeEl.scrollTop += e.deltaY * k;
      treeEl.scrollLeft += e.deltaX * k;
      e.preventDefault();
    }, { capture: true, passive: false });
    // Esc: 패널에 포커스가 있을 때 패널만 닫고, 포커스는 새 채팅 입력창으로 돌려줌
    window.addEventListener('keydown', (e) => {
      if (e.key !== 'Escape' || !open || !fromPanel(e)) return;
      e.stopPropagation();
      e.preventDefault();
      if (cf.classList.contains('on')) { cfNo.click(); return; } // 확인 카드가 떠 있으면 그것만 취소
      open = false;
      show();
      if (onEscape) onEscape();
    }, true);
    window.addEventListener('mousedown', (e) => {
      if (!fromPanel(e)) return;
      e.stopPropagation();
      // 검색창 등 텍스트 입력은 포커스를 받아야 하므로 기본동작 유지. 나머지는 포커스 이동 방지.
      const t = e.composedPath()[0];
      const isText = t instanceof HTMLInputElement && t.type !== 'checkbox';
      if (!isText) e.preventDefault();
    }, true);
    for (const t of ['focusout', 'blur', 'focusin', 'focus']) {
      window.addEventListener(t, (e) => {
        if (fromPanel(e) || toPanel(e)) { e.stopImmediatePropagation(); e.stopPropagation(); }
      }, true);
    }

    return {
      host,
      get isOpen() { return open; },
      // anchorRect: 새 채팅 팝업 영역(없으면 null → 화면 우측 도킹)
      setAnchor(rect) { anchor = rect; show(); },
      // 'popup'(새 채팅) | 'dialog'(스페이스 사용자 추가 등): 대화상자에서는 DM 버튼을 숨김
      setMode(m) {
        panel.classList.toggle('nodm', m === 'dialog');
        bAdd.style.display = 'none'; // 체크 = 즉시 추가/해제라서 추가 버튼은 쓰지 않음
      },
      setHold(b) {
        if (hold === b) return;
        hold = b;
        show();
        // 숨김 상태에서 열린 패널(Gmail iframe 확대 대기)은 보이게 된 순간에 검색창으로 포커스를 줌
        if (!b && open) { q.focus(); requestAnimationFrame(() => { if (open && !hold) q.focus(); }); }
      },
      setTheme(t) { if (host.getAttribute('data-theme') !== t) host.setAttribute('data-theme', t); },
      setPillEnabled(b) { if (pillOn !== b) { pillOn = b; show(); } },
      open() { open = true; show(); q.focus(); },
      close() { open = false; show(); },
      toggle() { open = !open; show(); if (open) q.focus(); },
      setPeople(list) {
        people = list; tree = buildTree(list); firstRender = true; collapsed.clear();
        for (const e of [...selected]) if (!list.some((p) => p.email === e)) selected.delete(e);
        render();
      },
      clearSelection() { selected.clear(); render(); },
      // 이미 멤버인 사람(소문자 이메일 집합): 체크 + 비활성
      setSelf(email) {
        if (self === email) return;
        self = email;
        for (const p of people) if (p.email && p.email.toLowerCase() === self) selected.delete(p.email);
        const top = treeEl.scrollTop;
        render();
        treeEl.scrollTop = top;
      },
      setLocked(emails) {
        const same = emails.size === locked.size && [...emails].every((e) => locked.has(e));
        if (same) return;
        locked.clear();
        emails.forEach((e) => locked.add(e));
        for (const p of people) if (locked.has(p.email.toLowerCase())) selected.delete(p.email);
        const top = treeEl.scrollTop;
        render();
        treeEl.scrollTop = top;
      },
      // Chat 입력창의 칩 상태(이메일 집합)를 체크 상태에 반영
      setSelected(emails) {
        const next = new Set(people.filter((p) => emails.has(p.email.toLowerCase())).map((p) => p.email));
        if (next.size === selected.size && [...next].every((e) => selected.has(e))) return;
        selected.clear();
        next.forEach((e) => selected.add(e));
        const top = treeEl.scrollTop;
        render();
        treeEl.scrollTop = top;
      },
      // 여러 명 추가 진행 배너. info=null이면 숨김
      setProgress(info) {
        pg.classList.toggle('on', !!info);
        if (!info) { pgStop.onclick = null; return; }
        pgMsg.textContent = `${info.done}/${info.total}명 추가 중 · ${info.name}`;
        pgFill.style.width = Math.round((info.done / info.total) * 100) + '%';
        pgStop.onclick = info.cancel;
      },
      setStatus,
      setBusy(b) { bAdd.disabled = b || selected.size === 0; },
    };
  };
})();
