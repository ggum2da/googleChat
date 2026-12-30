// Chat 왼쪽 사이드바에 접이식 '조직도' 섹션을 넣고, 사람을 누르면 바로 DM을 시작합니다.
// Shadow DOM으로 Chat 스타일과 격리하고, 사용자 데이터는 textContent로만 렌더링합니다.
(function () {
  const OC = (window.OC = window.OC || {});

  const CSS = `
:host{all:initial;--fg:#1f1f1f;--mut:#5f6368;--h1:rgba(31,31,31,.06);--h2:rgba(31,31,31,.08);--h3:rgba(31,31,31,.1);
  --card:#e9eef6;--line:#d3d6da;--qb:#c7c7c7;
  --sech:var(--gm3-sys-color-surface-container-high,#e9eef6);--hdh:color-mix(in srgb,var(--gm3-sys-color-secondary,#00639b) 8%,transparent);--qbg:#fff;--grip:#c4c7c5;--grip2:#8e918f;--link:#0b57d0;--err:#b3261e}
:host([data-theme="dark"]){--fg:#e3e3e3;--mut:#a8abaf;--h1:rgba(255,255,255,.08);--h2:rgba(255,255,255,.1);--h3:rgba(255,255,255,.14);
  --sech:var(--gm3-sys-color-surface-container-high,#2d2f33);--hdh:color-mix(in srgb,var(--gm3-sys-color-secondary,#a8c7fa) 8%,transparent);
  --card:#2d2f33;--line:#444746;--qb:#5f6368;--qbg:#1f1f1f;--grip:#5f6368;--grip2:#9aa0a6;--link:#a8c7fa;--err:#f2b8b5}
*{box-sizing:border-box;font-family:"Google Sans",Roboto,"Noto Sans KR",Arial,sans-serif}
.sec{padding:4px;border-radius:16px;transition:background-color .15s}
.sec:hover{background:var(--sech)}
.sec.drag{padding:2px 4px;background:var(--sech);border-radius:16px;cursor:grabbing}
.sec.drag .body{display:none}
.sec.drag .hd{cursor:grabbing}
.hd{display:flex;align-items:center;height:28px;padding:0 6px 0 0;cursor:pointer;border-radius:9999px;
  font-size:var(--hfs,12px);font-weight:500;line-height:24px;color:var(--fg);user-select:none;-webkit-user-select:none}
.hd:hover{background:var(--hdh)}
.hr{width:18px;height:16px;flex:none;display:flex;align-items:center;justify-content:center}
.hr svg{width:16px;height:18px;flex:none;fill:var(--fg);transform:rotate(-90deg)}
.hr.open svg{transform:none}
.ar{width:14px;font-size:9px;color:var(--mut);margin-right:2px}
.hd .t{flex:1}
.hd .rf{border:0;background:transparent;cursor:pointer;font-size:14px;color:var(--mut);border-radius:50%;width:22px;height:22px;padding:0}
.hd .rf:hover{background:var(--h3)}
.body{display:none;margin:2px 0 4px 13px;padding-left:8px;border-left:1px solid var(--line)}
.body.on{display:block}
.qw{position:relative;margin:2px 0 4px}
.q{display:block;width:100%;margin:0;padding:6px 34px 6px 12px;border:1px solid var(--qb);border-radius:16px;font-size:14px;outline:none;background:var(--qbg);color:var(--fg)}
.qx{position:absolute;right:6px;top:50%;transform:translateY(-50%);width:22px;height:22px;padding:0;border:0;border-radius:50%;
  background:transparent;color:var(--mut);font-size:12px;line-height:1;cursor:pointer;display:none;align-items:center;justify-content:center}
.qx.on{display:flex}
.qx:hover{background:var(--h3)}
.q:focus{border-color:var(--link)}
.st{padding:2px 6px 4px;font-size:11px;color:var(--mut)}
.st.err{color:var(--err)}
.st a{margin-left:6px;color:var(--link);cursor:pointer;text-decoration:underline}
.tree{max-height:min(54vh,420px);overflow:auto}
.tree.all{max-height:none;overflow:visible}
.mr{display:none;align-items:center;gap:16px;height:28px;margin-top:2px;padding:0 6px 0 14px;cursor:pointer;border-radius:9999px;font-size:15px;color:var(--fg);user-select:none;-webkit-user-select:none}
.mr.on{display:flex}
.mr:hover{background:var(--h2)}
.mr svg{width:18px;height:18px;flex:none;fill:var(--fg)}
.rz{display:block;visibility:hidden;position:relative;height:14px;margin-top:2px;cursor:ns-resize;touch-action:none}
.rz.off{display:none}
.rz::after{content:"";position:absolute;left:50%;top:5px;width:72px;height:4px;margin-left:-36px;border-radius:2px;background:var(--grip)}
.rz:hover::after,.rz.drag::after{background:var(--grip2)}
.sec:hover .rz,.rz.drag{visibility:visible}
.g{display:flex;align-items:center;height:28px;padding-right:6px;cursor:pointer;border-radius:9999px;font-size:15px;font-weight:500;color:var(--fg)}
.g:hover{background:var(--h1)}
.g .n{flex:1;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.g .c{color:var(--mut);font-size:12px;font-weight:400;margin-left:8px;flex:none}
.p{display:flex;align-items:center;gap:16px;height:28px;padding-right:6px;cursor:pointer;border-radius:9999px;font-size:15px;color:var(--fg)}
.p:hover{background:var(--h2)}
.p.me{cursor:default}
.p.me:hover{background:transparent}
.p.nm .n{opacity:.6}
.av{width:20px;height:20px;border-radius:50%;flex:none;display:flex;align-items:center;justify-content:center;
  color:#fff;font-size:10px;font-weight:500;overflow:hidden}
.av img{width:100%;height:100%;display:block;border-radius:50%;object-fit:cover}
.p .n{flex:1;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.p .s{color:var(--mut);font-size:12px;margin-left:6px}
.empty{padding:8px 6px;color:var(--mut);font-size:12px}
.hc{font-size:12px;font-weight:700;color:var(--fg);margin-right:6px}
.hc:empty{display:none}
.ub{min-width:18px;height:18px;padding:0 5px;border-radius:9px;background:#0b57d0;color:#fff;font-size:11px;font-weight:600;line-height:18px;text-align:center;margin-left:8px;flex:none}
.p.u .n{font-weight:700}
.dot{width:8px;height:8px;border-radius:50%;background:#0b57d0;flex:none;margin-left:6px}
.pop{position:fixed;display:flex;flex-direction:column;overflow:hidden;padding:8px;background:var(--card);color:var(--fg);
  border-radius:16px;box-shadow:0 1px 3px rgba(0,0,0,.3),0 4px 8px 3px rgba(0,0,0,.15)}
.phd{display:flex;align-items:center;height:36px;padding:0 6px 0 10px;cursor:pointer;border-radius:9999px;
  font-size:13px;font-weight:500;user-select:none;-webkit-user-select:none}
.phd:hover{background:var(--hdh)}
.phd .mn{width:18px;font-size:14px;color:var(--fg)}
.phd .t{flex:1}
.phd .rf{border:0;background:transparent;cursor:pointer;font-size:15px;color:var(--mut);border-radius:50%;width:26px;height:26px;padding:0}
.phd .rf:hover{background:var(--h3)}
.pop .qw{margin:4px 4px 2px}
.pop .st{padding:2px 12px 4px}
.pop .tree{max-height:none;flex:1;padding:0 2px 4px}
.pop .p,.pop .g{padding-right:10px}
.uh{padding:6px 8px 2px;font-size:12px;font-weight:500;color:var(--mut)}
.uc{display:none;margin-bottom:6px;border-bottom:1px solid var(--line);padding-bottom:6px}
.uc.on{display:block}
.uh.sep{margin-top:8px;padding-top:8px;border-top:1px solid var(--line)}
.uh.us{color:var(--link,#0b57d0);font-weight:600}
.u{display:flex;align-items:center;gap:16px;height:28px;padding:0 6px 0 8px;cursor:pointer;border-radius:9999px;font-size:15px;color:var(--fg)}
.u:hover{background:var(--h2)}
.u .n{flex:1;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-weight:700}
.u .ub{margin-left:6px}
.ui{width:20px;height:20px;flex:none;border-radius:50%;overflow:hidden;display:flex;align-items:center;justify-content:center;background:#c7c7c7;color:#fff;font-size:10px;font-weight:500}
.ui.sp{border-radius:4px;background:transparent}
.ui img{width:100%;height:100%;display:block;object-fit:cover}
.ui.grp{display:grid;grid-template-columns:1fr 1fr;grid-auto-rows:1fr;gap:1px;background:transparent}
.ui.grp img{min-width:0;min-height:0}
`;

  const COLORS = ['#5e35b1', '#1e6f3d', '#c2185b', '#0b57d0', '#b26a00', '#00796b', '#6d4c41', '#455a64'];
  const KEY = 'oc.sidebar.open';
  const KEY_H = 'oc.sidebar.h'; // 사용자가 조절한 목록 높이(px)
  const EASE = 'cubic-bezier(0.4, 0, 0.2, 1)';

  function el(tag, cls, text) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  }

  // 검색창 + 한 번에 지우는 ✕ 버튼(입력값이 있을 때만 보임)
  function searchBox(placeholder) {
    const wrap = el('div', 'qw');
    const input = el('input', 'q');
    input.placeholder = placeholder;
    const x = el('button', 'qx', '✕');
    x.type = 'button';
    x.title = '지우기';
    x.setAttribute('aria-label', '검색어 지우기');
    const sync = () => x.classList.toggle('on', !!input.value);
    input.addEventListener('input', sync);
    x.addEventListener('mousedown', (e) => e.preventDefault()); // 입력창 포커스 유지
    x.addEventListener('click', () => {
      input.value = '';
      sync();
      input.dispatchEvent(new Event('input')); // 목록을 다시 그리는 기존 핸들러 호출
      input.focus();
    });
    wrap.append(input, x);
    return { wrap, input };
  }

  const hashColor = (s) => {
    let h = 0;
    for (const c of s) h = (h * 31 + c.charCodeAt(0)) >>> 0;
    return COLORS[h % COLORS.length];
  };

  // 사이드바 섹션 헤더("스페이스" 등)를 찾아 그 섹션 래퍼(컨테이너의 직계 자식)를 반환
  const ANCHORS = [/^(스페이스|spaces)$/i, /^(채팅 메시지|direct messages)$/i, /^(앱|apps)$/i];

  function isSidebarContainer(e) {
    const r = e.getBoundingClientRect();
    return r.left <= 2 && r.width <= 560 && r.height > 400 && e.children.length >= 4;
  }

  function findAnchor() {
    const btns = document.querySelectorAll('[role="button"]');
    for (const re of ANCHORS) {
      for (const b of btns) {
        const r = b.getBoundingClientRect();
        if (r.width === 0 || r.left > 300 || !re.test(b.textContent.trim())) continue;
        let x = b;
        while (x.parentElement && !isSidebarContainer(x.parentElement)) x = x.parentElement;
        if (x.parentElement) return x; // 컨테이너의 직계 자식
      }
    }
    return null;
  }

  // 섹션 래퍼의 이름(헤더 버튼 텍스트). 읽지 않은 개수 같은 뒤쪽 숫자는 제외
  function sectionName(w) {
    for (const b of w.querySelectorAll('[role="button"]')) {
      const r = b.getBoundingClientRect();
      if (r.width === 0 || r.left > 300) continue;
      const t = b.textContent.trim().replace(/\d+$/, '').trim();
      if (t) return t;
    }
    return '';
  }
  // Gmail 다크 테마 등: 섹션 안 글자가 밝으면 다크로 판단(눈에 보이는 글자 요소 여러 개의 평균 밝기),
  // 글자색으로 판단이 안 서면 배경/color-scheme으로 보조 판단
  // Chat 섹션 헤더의 이름 글자 노드('스페이스' 등)를 찾아 {node, el}로 반환(요소 구조와 무관하게 글자 자체를 찾음)
  function headerText(anchor) {
    const tw = document.createTreeWalker(anchor, NodeFilter.SHOW_TEXT);
    for (let n = tw.nextNode(); n; n = tw.nextNode()) {
      const t = n.nodeValue.trim();
      if (!t || !ANCHORS.some((re) => re.test(t)) || !n.parentElement) continue;
      const r = document.createRange();
      r.selectNodeContents(n);
      const b = r.getBoundingClientRect();
      if (b.width === 0 || b.left > 300) continue;
      return { node: n, el: n.parentElement, left: b.left };
    }
    return null;
  }

  function isDarkAround(anchor) {
    const lum = (css) => {
      const m = css.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?/);
      return m && (m[4] === undefined || +m[4] > 0.3) ? (0.299 * +m[1] + 0.587 * +m[2] + 0.114 * +m[3]) / 255 : null;
    };
    const vals = [];
    for (const e of anchor.querySelectorAll('*')) {
      if (e.children.length || !e.textContent.trim() || e.getBoundingClientRect().width === 0) continue;
      const l = lum(getComputedStyle(e).color);
      if (l !== null) vals.push(l);
      if (vals.length >= 6) break;
    }
    if (vals.length) {
      const avg = vals.reduce((x, y) => x + y, 0) / vals.length;
      if (avg > 0.6) return true;
      if (avg < 0.4) return false;
    }
    for (const e of [document.body, document.documentElement]) {
      const l = lum(getComputedStyle(e).backgroundColor);
      if (l !== null) return l < 0.45;
    }
    return /dark/.test(getComputedStyle(document.documentElement).colorScheme || '') || matchMedia('(prefers-color-scheme: dark)').matches;
  }
  const KEY_POS = 'oc.sidebar.pos'; // 사용자가 옮긴 위치: {name:'스페이스', side:'before'|'after'}
  const loadPos = () => { try { return JSON.parse(localStorage.getItem(KEY_POS) || 'null'); } catch (e) { return null; } };

  OC.createSidebar = function ({ onDM, onRefresh, onOpenChat }) {
    // ---- 사이드바 인라인 섹션 ----
    const host = el('div');
    host.setAttribute('data-oc-sidebar', '');
    host.style.cssText = 'display:block;margin:0 0 0 16px';
    const root = host.attachShadow({ mode: 'open' });
    root.appendChild(el('style', null, CSS));

    const hd = el('div', 'hd');
    const ar = el('span', 'hr');
    // Chat 섹션 헤더와 동일한 화살표 SVG (접힘: -90도 회전)
    const NS = 'http://www.w3.org/2000/svg';
    const arSvg = document.createElementNS(NS, 'svg');
    arSvg.setAttribute('viewBox', '0 96 960 960');
    const arPath = document.createElementNS(NS, 'path');
    arPath.setAttribute('d', 'M480 696 280 497h400z');
    arSvg.appendChild(arPath);
    ar.appendChild(arSvg);
    const rf = el('button', 'rf', '⟳'); rf.title = '조직도 새로고침';
    const hc = el('span', 'hc'); // 읽지 않은 DM 합계
    const ht = el('span', 't', '조직도');
    hd.append(ar, ht, hc, rf);
    const body = el('div', 'body');
    const qb = searchBox('이름 · 부서 검색');
    const q = qb.input;
    const st = el('div', 'st');
    const treeEl = el('div', 'tree');
    const ucEl = el('div', 'uc'); // 읽지 않은 스페이스/채팅 (최상단)
    const rz = el('div', 'rz'); // 맨 아래 높이 조절 핸들
    rz.title = '끌어서 높이 조절 (더블클릭: 기본 높이)';
    // '모두 표시 / 간략히 보기' (Chat의 채팅 메시지 섹션과 같은 방식)
    const mr = el('div', 'mr');
    const mrSvg = document.createElementNS(NS, 'svg');
    mrSvg.setAttribute('viewBox', '0 0 24 24');
    const mrPath = document.createElementNS(NS, 'path');
    mrSvg.appendChild(mrPath);
    const mrText = el('span', null, '모두 표시');
    mr.append(mrSvg, mrText);
    body.append(qb.wrap, st, ucEl, treeEl, mr, rz);
    const sec = el('div', 'sec');
    sec.append(hd, body);
    root.appendChild(sec);

    // ---- 팝오버(헤더 위에 뜨는 카드) ----
    const popHost = el('div');
    popHost.setAttribute('data-oc-pop', '');
    popHost.style.cssText = 'all:initial;position:fixed;left:0;top:0;z-index:2147483646;display:none';
    const proot = popHost.attachShadow({ mode: 'open' });
    proot.appendChild(el('style', null, CSS));
    const pop = el('div', 'pop');
    const phd = el('div', 'phd');
    const prf = el('button', 'rf', '⟳'); prf.title = '조직도 새로고침';
    const phc = el('span', 'hc');
    phd.append(el('span', 'mn', '–'), el('span', 't', '조직도'), phc, prf);
    const pqb = searchBox('이름 · 부서 검색');
    const pq = pqb.input;
    const pst = el('div', 'st');
    const ptree = el('div', 'tree');
    const pucEl = el('div', 'uc');
    pop.append(phd, pqb.wrap, pst, pucEl, ptree);
    proot.appendChild(pop);

    // ---- 사원 카드(사원을 누르면 뜨는 정보 카드: 메시지 / 이메일 버튼) ----
    // Gmail 안의 Chat은 사이드바가 좁은 iframe이라 카드가 그 밖으로 나갈 수 없음 → 카드를 Gmail 최상위 페이지에 그려 달라고 요청(gmailHost.js).
    // 그 밖의 환경(chat.google.com, Chat 앱)에서는 이 문서 안에 직접 그림.
    const inGmail = window.top !== window && (location.ancestorOrigins && location.ancestorOrigins[0]) === 'https://mail.google.com';
    const cardHost = el('div');
    cardHost.setAttribute('data-oc-card', '');
    cardHost.style.cssText = 'all:initial;position:fixed;left:0;top:0;z-index:2147483647;display:none';
    const croot = cardHost.attachShadow({ mode: 'open' });
    croot.appendChild(el('style', null, OC.cardView.CSS));
    const card = el('div', 'card');
    croot.appendChild(card);
    let cardOpen = false;
    let remote = null; // Gmail 최상위에 그린 카드의 대상 {p, afterPick}
    let cardKey = ''; // 지금 떠 있는 카드의 사원
    let lastClosed = { key: '', t: 0 }; // 방금 닫힌 카드(같은 사원을 다시 눌러 닫는 동작을 구분하기 위함)
    let themeNow = 'light';

    function closeCard() {
      if (!cardOpen) return;
      cardOpen = false;
      if (remote) {
        remote = null;
        try { window.parent.postMessage({ ocFrame: 'card', op: 'close' }, 'https://mail.google.com'); } catch (e) {}
        return;
      }
      cardHost.style.display = 'none';
      card.textContent = '';
    }

    // 같은 사람의 소속(겸직이면 여러 줄)을 모음
    const affiliations = (p) => {
      const key = OC.pkey(p);
      const seen = new Set();
      const out = [];
      for (const x of people) {
        if (OC.pkey(x) !== key) continue;
        const t = x.path.join(' › ');
        if (t && !seen.has(t)) { seen.add(t); out.push(t); }
      }
      return out;
    };

    function openCard(p, anchorEl, afterPick) {
      // 같은 사원을 다시 누르면 카드를 닫음. 카드 바깥 클릭(pointerdown)이 먼저 카드를 닫기 때문에,
      // 방금 닫힌 카드가 같은 사원이면 다시 열지 않음
      const key = OC.pkey(p);
      if (lastClosed.key === key && Date.now() - lastClosed.t < 500) { lastClosed = { key: '', t: 0 }; return; }
      if (cardOpen && cardKey === key) { closeCard(); return; }
      cardKey = key;
      const isMe = !!self && !!p.email && p.email.toLowerCase() === self;
      const data = {
        name: p.name, title: p.title || '', initial: p.name.slice(0, 1), color: hashColor(p.email || p.name),
        photo: avatars.get(p.email) || '', aff: affiliations(p), email: p.email || '', isMe,
      };
      const r = anchorEl.getBoundingClientRect();
      const base = (anchorEl.getRootNode() === proot ? pop : host).getBoundingClientRect();
      if (inGmail) {
        cardOpen = true;
        remote = { p, afterPick };
        try {
          window.parent.postMessage({
            ocFrame: 'card', op: 'open', theme: themeNow, data, self,
            row: { top: r.top, bottom: r.bottom }, baseRight: base.right,
          }, 'https://mail.google.com');
        } catch (e) { cardOpen = false; remote = null; }
        return;
      }
      OC.cardView.fill(card, data, {
        onMsg: () => { closeCard(); if (afterPick) afterPick(); onDM(p); },
        onMail: () => { closeCard(); window.open(OC.cardView.composeUrl(p.email, self), '_blank', 'noopener'); },
      });
      if (!cardHost.isConnected) document.documentElement.appendChild(cardHost);
      cardHost.style.display = 'block';
      cardOpen = true;
      // 위치: 목록 오른쪽 옆. 눌린 행의 높이에 '메시지' 버튼이 오도록 맞춤(버튼까지 마우스 이동이 가로로만 되게).
      // 오른쪽에 자리가 없으면 행 아래/위
      const cr = card.getBoundingClientRect();
      const btn = croot.querySelector('.cb button');
      const btnMid = btn ? btn.getBoundingClientRect().top - cr.top + btn.getBoundingClientRect().height / 2 : 24;
      const W = cr.width, H = cr.height, vw = window.innerWidth, vh = window.innerHeight;
      let left, top;
      if (vw - base.right >= W + 16) {
        left = base.right + 8;
        top = Math.min(Math.max(8, (r.top + r.bottom) / 2 - btnMid), Math.max(8, vh - H - 8));
      } else {
        left = Math.min(Math.max(8, r.left), Math.max(8, vw - W - 8));
        top = r.bottom + 4 + H <= vh - 8 ? r.bottom + 4 : Math.max(8, r.top - H - 4);
      }
      card.style.position = 'fixed';
      card.style.left = left + 'px';
      card.style.top = top + 'px';
    }

    // Gmail 최상위 페이지가 보내는 카드 단추 결과/닫힘 알림
    if (inGmail) {
      window.addEventListener('message', (e) => {
        if (e.origin !== 'https://mail.google.com') return;
        const d = e.data;
        if (!d || d.ocCard === undefined) return;
        if (d.ocCard === 'closed') { cardOpen = false; remote = null; }
        else if (d.ocCard === 'msg' && remote) {
          const { p, afterPick } = remote;
          cardOpen = false; remote = null;
          if (afterPick) afterPick();
          onDM(p);
        }
      });
    }

    let open = localStorage.getItem(KEY) === '1';
    let popOpen = false;
    let popAnim = null;
    let people = [];
    let unread = new Map(); // email -> 읽지 않은 개수
    let self = ''; // 본인 이메일(소문자)
    let avatars = new Map(); // email -> 프로필 사진 기본 URL (Chat 화면에서 수집)
    let unreadChats = []; // 읽지 않은 스페이스/채팅 [{id,name,unread,icon,kind}]
    let knownChats = []; // 검색 대상 스페이스/그룹 채팅
    let tree = OC.buildTree([]);
    const toggled = new Map(); // key -> 사용자가 직접 연/닫은 상태
    let statusTimer = null;

    // ---- 높이: 기본 / 직접 조절(custom) / 모두 표시(all) ----
    // 직접 조절한 높이는 max-height로 적용 → 내용이 그보다 짧으면 내용 길이만큼만 차지하고,
    // 끌어서 늘려도 내용 높이(scrollHeight)까지만 늘어남.
    const UNFOLD_MORE = 'M12 5.83 15.17 9l1.41-1.41L12 3 7.41 7.59 8.83 9 12 5.83zm0 12.34L8.83 15l-1.41 1.41L12 21l4.59-4.59L15.17 15 12 18.17z';
    const UNFOLD_LESS = 'M7.41 18.59 8.83 20 12 16.83 15.17 20l1.41-1.41L12 14l-4.59 4.59zm9.18-13.18L15.17 4 12 7.17 8.83 4 7.41 5.41 12 10l4.59-4.59z';
    let customH = parseInt(localStorage.getItem(KEY_H) || '', 10);
    if (!Number.isFinite(customH)) customH = 0;
    let showAll = false;

    function applyHeight() {
      treeEl.classList.toggle('all', showAll);
      treeEl.style.maxHeight = !showAll && customH ? customH + 'px' : '';
      rz.classList.toggle('off', showAll);
      updateMore();
    }
    function updateMore() {
      const overflow = treeEl.scrollHeight > treeEl.clientHeight + 1;
      mr.classList.toggle('on', showAll || overflow);
      mrText.textContent = showAll ? '간략히 보기' : '모두 표시';
      mrPath.setAttribute('d', showAll ? UNFOLD_LESS : UNFOLD_MORE);
    }
    // 모두 표시/간략히 보기: 높이를 부드럽게 늘리고 줄임(Chat과 같은 0.3s 곡선).
    // 줄일 때는 눌렀던 버튼이 화면에서 같은 위치에 머물도록 스크롤을 프레임마다 보정(포커스 위치 유지).
    function findScroller() {
      for (let e = host.parentElement; e; e = e.parentElement) {
        const o = getComputedStyle(e).overflowY;
        if ((o === 'auto' || o === 'scroll') && e.scrollHeight > e.clientHeight) return e;
      }
      return null;
    }
    let anim = null;
    function toggleAll() {
      if (anim) anim.cancel();
      const oldH = treeEl.getBoundingClientRect().height;
      const pinTop = mr.getBoundingClientRect().top;
      showAll = !showAll;
      applyHeight();
      const newH = treeEl.getBoundingClientRect().height;
      if (Math.abs(newH - oldH) < 1 || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      const scroller = newH < oldH ? findScroller() : null;
      treeEl.style.overflow = 'hidden';
      const frames = [{ height: oldH + 'px', maxHeight: oldH + 'px' }, { height: newH + 'px', maxHeight: newH + 'px' }];
      anim = treeEl.animate(frames, { duration: showAll ? 300 : 200, easing: 'cubic-bezier(0.4, 0, 0.2, 1)' });
      let raf = 0;
      const pin = () => {
        if (scroller) {
          const d = mr.getBoundingClientRect().top - pinTop;
          if (Math.abs(d) > 0.5) scroller.scrollTop += d;
        }
        raf = requestAnimationFrame(pin);
      };
      pin();
      const done = () => {
        cancelAnimationFrame(raf);
        treeEl.style.overflow = '';
        anim = null;
        updateMore();
      };
      anim.onfinish = done;
      anim.oncancel = done;
    }
    mr.addEventListener('click', toggleAll);
    applyHeight();
    rz.addEventListener('pointerdown', (e) => {
      e.preventDefault();
      rz.setPointerCapture(e.pointerId);
      rz.classList.add('drag');
      const startY = e.clientY;
      const startH = treeEl.getBoundingClientRect().height;
      const move = (ev) => {
        const max = Math.max(60, treeEl.scrollHeight); // 내용 높이까지만
        customH = Math.round(Math.min(Math.max(startH + ev.clientY - startY, 60), max));
        applyHeight();
      };
      const up = () => {
        rz.classList.remove('drag');
        rz.removeEventListener('pointermove', move);
        rz.removeEventListener('pointerup', up);
        rz.removeEventListener('pointercancel', up);
        if (customH) localStorage.setItem(KEY_H, String(customH));
      };
      rz.addEventListener('pointermove', move);
      rz.addEventListener('pointerup', up);
      rz.addEventListener('pointercancel', up);
    });
    rz.addEventListener('dblclick', () => { localStorage.removeItem(KEY_H); customH = 0; applyHeight(); });

    function setOpen(v) {
      open = v;
      localStorage.setItem(KEY, v ? '1' : '0');
      body.classList.toggle('on', open);
      ar.classList.toggle('open', open);
      requestAnimationFrame(updateMore); // 펼친 뒤 레이아웃이 잡히면 '모두 표시' 필요 여부 갱신
    }

    const matches = (p, term) => OC.search.matches(p, term);
    let curTerm = ''; // 이름 강조에 사용하는 현재 검색어

    // 트리 렌더러. 인라인/팝오버가 같은 펼침 상태(toggled)를 공유
    function makeRenderer(container, input, afterPick, px) {
      function personRow(p, depth) {
        const row = el('div', 'p');
        row.style.paddingLeft = 8 + depth * 14 + 'px';
        const av = el('span', 'av', p.name.slice(0, 1));
        av.style.background = hashColor(p.email || p.name);
        // 구글 프로필 사진이 알려져 있으면 이미지로 교체(로드 실패 시 이니셜 유지)
        const photo = avatars.get(p.email);
        if (photo) {
          const im = document.createElement('img');
          im.alt = '';
          im.draggable = false;
          im.referrerPolicy = 'no-referrer';
          im.addEventListener('load', () => { av.textContent = ''; av.appendChild(im); });
          im.src = `${photo}=s${px * 2}-c`;
        }
        const n = el('span', 'n');
        OC.search.fill(n.appendChild(el('span')), p.name, curTerm);
        if (p.title) n.appendChild(el('span', 's', p.title));
        row.append(av, n);
        // 눌러서 사원 카드를 연다. 이메일이 없으면(흐리게) 버튼이 비활성, 본인이면 버튼 없이 정보만 표시
        row.addEventListener('click', () => openCard(p, row, afterPick));
        if (!p.email) {
          row.classList.add('nm');
          row.title = `${p.name} — 이메일 정보가 없어 채팅할 수 없습니다`;
          return row;
        }
        if (self && p.email.toLowerCase() === self) {
          row.title = `${p.name} (${p.email}) — 본인`;
          return row;
        }
        row.title = `${p.name} (${p.email}) — 클릭하면 사원 카드`;
        if (unread.get(p.email)) { row.classList.add('u'); row.append(el('span', 'dot')); }
        return row;
      }
      function group(node, key, depth, term, out) {
        const list = OC.allPeople(node).filter((p) => !term || matches(p, term));
        if (!list.length) return;
        const isOpen = term ? true : toggled.has(key) ? toggled.get(key) : depth === 0;
        const g = el('div', 'g');
        g.style.paddingLeft = 4 + depth * 14 + 'px';
        // 오른쪽: [읽지 않음 파란 배지] [소속 인원 "51명" 회색] — 의미가 다르게 보이도록 구분
        const members = [...new Set(list.map(OC.pkey))].length;
        const gu = list.reduce((a, p) => a + (unread.get(p.email) || 0), 0);
        g.append(el('span', 'ar', isOpen ? '▼' : '▶'), el('span', 'n', node.name));
        if (gu) {
          const ub = el('span', 'ub', String(gu));
          ub.title = `읽지 않은 메시지 ${gu}개`;
          g.appendChild(ub);
        }
        const cnt = el('span', 'c', `${members}명`);
        cnt.title = `소속 인원 ${members}명`;
        g.appendChild(cnt);
        g.addEventListener('click', () => { toggled.set(key, !isOpen); renderAll(); });
        out.appendChild(g);
        if (!isOpen) return;
        for (const p of node.people) if (!term || matches(p, term)) out.appendChild(personRow(p, depth + 1));
        for (const [name, child] of node.kids) group(child, key + '/' + name, depth + 1, term, out);
      }
      return function render() {
        const term = input.value.trim().toLowerCase();
        curTerm = term;
        const frag = document.createDocumentFragment();
        for (const [name, child] of tree.kids) group(child, name, 0, term, frag);
        for (const p of tree.people) if (!term || matches(p, term)) frag.appendChild(personRow(p, 0));
        container.replaceChildren(frag);
        if (!container.childNodes.length) {
          container.appendChild(el('div', 'empty', people.length ? '검색 결과가 없습니다.' : '조직도 데이터가 없습니다.'));
        }
      };
    }
    const renderInline = makeRenderer(treeEl, q, null, 20);
    const renderPop = makeRenderer(ptree, pq, null, 20); // 사람을 눌러도 팝오버 유지 (Chat 스페이스 팝오버와 동일)
    // 읽지 않은 스페이스/채팅 목록: 검색 중에는 숨김
    function renderUnread(box, input) {
      const term = input.value.trim().toLowerCase();
      // 읽지 않음은 검색 중에도 위에 그대로 두고, 검색어가 있으면 그 아래에 구분선과 함께 검색 결과를 따로 보여줌
      const found = term
        ? knownChats.filter((c) => OC.search.matches({ name: c.name }, term)).slice(0, 8)
          .map((c) => ({ ...c, unread: (unreadChats.find((u) => u.id === c.id) || {}).unread || 0 }))
        : [];
      const show = unreadChats.length > 0 || found.length > 0;
      box.classList.toggle('on', show);
      if (!show) { box.replaceChildren(); return; }
      const frag = document.createDocumentFragment();
      const addRows = (list, searching) => {
        for (const c of list) {
          const row = el('div', 'u');
          const ic = el('span', 'ui' + (c.kind === 'space' ? ' sp' : ''), c.name.slice(0, 1));
          if (c.icons && c.icons.length > 1) {
            // 단체 채팅: 참여자 사진을 2x2로 모아 표시
            ic.textContent = '';
            ic.classList.add('grp');
            for (const u of c.icons) {
              const gi = document.createElement('img');
              gi.alt = ''; gi.draggable = false; gi.referrerPolicy = 'no-referrer'; gi.src = u;
              ic.appendChild(gi);
            }
          } else if (c.icon) {
            const im = document.createElement('img');
            im.alt = '';
            im.draggable = false;
            im.referrerPolicy = 'no-referrer';
            im.addEventListener('load', () => { ic.textContent = ''; ic.appendChild(im); });
            im.src = c.icon;
          }
          row.title = c.kind === 'space' ? `${c.name} (스페이스)` : c.name;
          const nm = el('span', 'n');
          if (searching) { nm.style.fontWeight = '400'; OC.search.fill(nm, c.name, term); } else nm.textContent = c.name;
          if (c.unread > 0) {
            const ub = el('span', 'ub', String(c.unread));
            ub.title = `읽지 않은 메시지 ${c.unread}개`;
            row.append(ic, nm, ub);
          } else row.append(ic, nm);
          row.addEventListener('click', () => onOpenChat(c));
          frag.appendChild(row);
        }
      };
      if (unreadChats.length) {
        frag.appendChild(el('div', 'uh', '읽지 않음'));
        addRows(unreadChats, false);
      }
      if (found.length) {
        const hd = el('div', 'uh us', `검색 결과 · 스페이스/채팅 ${found.length}`);
        if (unreadChats.length) hd.classList.add('sep');
        frag.appendChild(hd);
        addRows(found, true);
      }
      box.replaceChildren(frag);
    }
    function renderAll() {
      renderUnread(ucEl, q);
      renderInline();
      if (popOpen) { renderUnread(pucEl, pq); renderPop(); }
      updateMore();
    }

    function updateTotal() {
      const total = unreadChats.reduce((a, c) => a + c.unread, 0);
      hc.textContent = phc.textContent = total ? String(total) : '';
    }

    // ---- 팝오버 열기/닫기 ----
    function openPop() {
      const r = host.getBoundingClientRect();
      const left = Math.max(8, r.left - 4);
      const top = Math.max(8, r.top - 2);
      const width = Math.min(Math.max(r.width + 8, 320), window.innerWidth - left - 8);
      pop.style.left = left + 'px';
      pop.style.top = top + 'px';
      pop.style.width = width + 'px';
      pop.style.maxHeight = Math.max(240, window.innerHeight - top - 12) + 'px';
      if (!popHost.isConnected) document.documentElement.appendChild(popHost);
      popHost.style.display = 'block';
      popOpen = true;
      renderUnread(pucEl, pq);
      renderPop();
      // Chat 팝오버와 동일: 헤더 행 높이에서 아래로 0.3s 늘어남 (측정값)
      if (popAnim) popAnim.cancel();
      const full = pop.getBoundingClientRect().height;
      popAnim = pop.animate(
        [{ height: r.height + 'px', opacity: 0.4 }, { height: full + 'px', opacity: 1 }],
        { duration: 300, easing: EASE });
      popAnim.onfinish = () => { popAnim = null; };
      pq.focus();
    }
    function closePop(immediate) {
      closeCard();
      if (!popOpen) return;
      popOpen = false;
      if (popAnim) popAnim.cancel();
      if (immediate || !popHost.isConnected) { popHost.style.display = 'none'; return; }
      const full = pop.getBoundingClientRect().height;
      const r = host.getBoundingClientRect();
      const a = (popAnim = pop.animate(
        [{ height: full + 'px', opacity: 1 }, { height: r.height + 'px', opacity: 0 }],
        { duration: 200, easing: EASE, fill: 'forwards' }));
      a.onfinish = () => {
        if (popAnim === a) { popAnim = null; if (!popOpen) popHost.style.display = 'none'; }
        a.cancel();
      };
    }

    // ---- 헤더를 끌어서 섹션 순서 바꾸기 (Chat의 스페이스/채팅 메시지/앱과 같은 모양) ----
    // Chat 원래 동작: 끌면 섹션이 헤더만 남은 알약(surface-container-high)으로 접혀 마우스를 따라다니고,
    // 놓을 자리에는 연한 파란색(primary-container) 알약 빈칸이 생겨 다른 섹션이 밀려남.
    let dragging = false;
    let justDragged = false;
    let ph = null; // 놓을 자리 표시(빈칸)
    const folded = []; // 끄는 동안 알약으로 접어 둔 Chat 섹션들 [요소, 원래 인라인 스타일]
    const NO_FOLD = /^(바로가기|shortcuts)$/i; // Chat도 접지 않는(끌 수 없는) 섹션
    const sectionsIn = (container) => [...container.children]
      .filter((c) => c !== host && c !== ph && c.getBoundingClientRect().height > 0 && sectionName(c));
    // 빈칸이 옮겨 갈 때 밑에 깔린 섹션들이 0.2초 동안 미끄러지듯 자리를 비켜 줌(FLIP: 바뀐 자리 차이만큼 되돌려 놓고 0으로 애니메이션)
    function slideAround(mutate) {
      const els = [ph, ...folded.map((f) => f[0])];
      const old = new Map(els.map((e) => [e, e.getBoundingClientRect().top]));
      mutate();
      void ph.offsetHeight;
      for (const e of els) {
        const d = old.get(e) - e.getBoundingClientRect().top;
        if (Math.abs(d) < 1) continue;
        e.style.transition = 'none';
        e.style.transform = `translateY(${d}px)`;
        void e.offsetHeight;
        e.style.transition = 'transform .2s';
        e.style.transform = '';
      }
    }
    // 마우스 높이(y)에 맞춰 빈칸을 옮김: 중심선이 y보다 아래인 첫 섹션 앞, 없으면 마지막 섹션 뒤
    function moveSlot(y) {
      const container = ph.parentElement;
      if (!container) return;
      const secs = sectionsIn(container);
      for (const c of secs) {
        const r = c.getBoundingClientRect();
        if (y < r.top + r.height / 2) { if (ph.nextElementSibling !== c) slideAround(() => c.before(ph)); return; }
      }
      const last = secs[secs.length - 1];
      if (last && ph.previousElementSibling !== last) slideAround(() => last.after(ph));
    }
    hd.addEventListener('selectstart', (e) => e.preventDefault());
    const blockDocSelect = (e) => e.preventDefault();
    hd.addEventListener('pointerdown', (e) => {
      if (e.button !== 0 || e.composedPath().includes(rf)) return;
      e.preventDefault();
      const sx = e.clientX, sy = e.clientY;
      let savedCss = '';
      let grabY = 0;
      const move = (ev) => {
        if (!dragging) {
          if (Math.hypot(ev.clientX - sx, ev.clientY - sy) < 6) return;
          dragging = true;
          try { window.getSelection()?.removeAllRanges(); } catch (_) {}
          document.documentElement.style.webkitUserSelect = 'none';
          document.documentElement.style.userSelect = 'none';
          document.addEventListener('selectstart', blockDocSelect, true);
          try { hd.setPointerCapture(e.pointerId); } catch (err) {}
          closePop(true);
          closeCard();
          const r = host.getBoundingClientRect();
          const cs = getComputedStyle(host);
          grabY = sy - r.top;
          savedCss = host.style.cssText;
          // 놓을 자리 빈칸: 접힌 알약(32px)과 같은 크기, 같은 왼쪽 여백
          ph = document.createElement('div');
          // Chat의 놓을 자리 표시는 secondary 색 8% 투명 틴트(진한 파랑이 아님). 실제 Chat 스타일에서 읽은 값
          const dark = host.getAttribute('data-theme') === 'dark';
          ph.style.cssText = `height:32px;margin:0 0 4px ${cs.marginLeft};border-radius:16px;background:color-mix(in srgb,var(--gm3-sys-color-secondary,${dark ? '#a8c7fa' : '#00639b'}) 8%,transparent)`;
          host.before(ph);
          ph.style.height = r.height + 'px';
          void ph.offsetHeight;
          ph.style.transition = 'height .2s';
          ph.style.height = '32px';
          // 다른 섹션도 헤더만 남은 알약(Chat과 같은 surface-container-high 배경, 4px 간격)으로 접음. 0.2초 동안 줄어듦
          for (const c of sectionsIn(ph.parentElement)) {
            if (NO_FOLD.test(sectionName(c))) continue;
            folded.push([c, c.style.cssText]);
            c.style.height = c.getBoundingClientRect().height + 'px';
          }
          void ph.offsetHeight; // 시작 높이를 먼저 적용해야 줄어드는 애니메이션이 동작
          for (const [c] of folded) {
            c.style.cssText += ';box-sizing:content-box;overflow:hidden;border-radius:16px;margin-bottom:4px;padding-bottom:0;height:32px;transition:height .2s,margin .2s;background:var(--gm3-sys-color-surface-container-high,#e9eef6)';
          }
          // 섹션을 접힌 알약으로 만들어 마우스를 따라다니게 함(문서 흐름에서는 빠짐)
          sec.classList.add('drag');
          host.style.cssText = `display:block;position:fixed;left:${r.left}px;top:${r.top}px;width:${r.width}px;margin:0;z-index:2147483645;pointer-events:none`;
          document.documentElement.style.cursor = 'grabbing';
        }
        host.style.top = ev.clientY - Math.min(grabY, 16) + 'px';
        moveSlot(ev.clientY);
      };
      const end = (ev) => {
        hd.removeEventListener('pointermove', move);
        hd.removeEventListener('pointerup', end);
        hd.removeEventListener('pointercancel', end);
        if (!dragging) return;
        try { hd.releasePointerCapture(e.pointerId); } catch (err) {}
        document.removeEventListener('selectstart', blockDocSelect, true);
        document.documentElement.style.webkitUserSelect = '';
        document.documentElement.style.userSelect = '';
        document.documentElement.style.cursor = '';
        sec.classList.remove('drag');
        // 접었던 섹션을 원래대로: 32px에서 원래 높이까지 0.2초 동안 부드럽게 펴짐
        for (const [c, css] of folded) {
          const h0 = c.getBoundingClientRect().height;
          c.style.cssText = css;
          const h1 = c.getBoundingClientRect().height;
          if (Math.abs(h1 - h0) < 1) continue;
          const ov = c.style.overflow;
          c.style.overflow = 'hidden';
          const an = c.animate([{ height: h0 + 'px' }, { height: h1 + 'px' }], { duration: 200, easing: EASE });
          an.onfinish = an.oncancel = () => { c.style.overflow = ov; };
        }
        folded.length = 0;
        host.style.cssText = savedCss;
        if (ph && ph.parentElement) {
          if (ev.type === 'pointerup') {
            ph.before(host);
            // 새 위치를 이웃 섹션 이름 기준으로 저장(다음에 Chat 목록이 다시 그려져도 같은 자리에 둠)
            const next = [...(function* () { for (let n = host.nextElementSibling; n; n = n.nextElementSibling) yield n; })()].find((n) => n !== ph && sectionName(n));
            const prev = [...(function* () { for (let n = host.previousElementSibling; n; n = n.previousElementSibling) yield n; })()].find((n) => n !== ph && sectionName(n));
            if (next) localStorage.setItem(KEY_POS, JSON.stringify({ name: sectionName(next), side: 'before' }));
            else if (prev) localStorage.setItem(KEY_POS, JSON.stringify({ name: sectionName(prev), side: 'after' }));
          } else {
            ph.before(host); // 취소: 원래 자리로
          }
        }
        if (ph) ph.remove();
        ph = null;
        justDragged = true; // 이어지는 click은 펼침/팝오버로 처리하지 않음
        setTimeout(() => { justDragged = false; dragging = false; }, 0);
      };
      hd.addEventListener('pointermove', move);
      hd.addEventListener('pointerup', end);
      hd.addEventListener('pointercancel', end);
    });

    // ---- Chat의 다른 섹션(스페이스/채팅 메시지/앱)을 끄는 동안: 조직도 섹션도 같이 헤더만 남은 알약으로 접음 ----
    // Chat은 자기 섹션만 접어서 조직도 섹션만 평소 크기로 남고 어긋나 보였음. 그 섹션의 헤더에서 눌러 6px 이상 움직이면 '끌기'로 간주.
    let nativeDown = null;
    let nativeDrag = false;
    // Chat은 끄는 동안의 이동 거리를 '끌기 전 레이아웃' 기준으로 계산하므로, 조직도가 차지하는 높이는 그대로 두고
    // 모양만 알약으로 바꿈(높이를 줄이면 아래 섹션이 당겨 올라가 놓일 자리 표시가 그만큼 어긋남)
    const foldSelf = (on) => {
      if (on === nativeDrag) return;
      nativeDrag = on;
      if (on) {
        const h0 = host.getBoundingClientRect().height;
        host.style.height = h0 + 'px';
        host.style.overflow = 'hidden';
      } else {
        host.style.height = '';
        host.style.overflow = '';
      }
      sec.classList.toggle('drag', on);
      host.style.marginBottom = on ? '4px' : '';
    };
    window.addEventListener('pointerdown', (e) => {
      if (dragging || e.button !== 0 || !host.isConnected || !host.parentElement) return;
      const path = e.composedPath();
      if (path.includes(host) || path.includes(popHost) || path.includes(cardHost)) return;
      const c = [...host.parentElement.children].find((x) => x !== host && path.includes(x));
      if (!c || !sectionName(c) || NO_FOLD.test(sectionName(c))) return;
      // 섹션 헤더(버튼)에서 시작한 경우만
      if (!path.some((n) => n instanceof Element && n.getAttribute('role') === 'button' && c.contains(n))) return;
      nativeDown = { x: e.clientX, y: e.clientY };
    }, true);
    window.addEventListener('pointermove', (e) => {
      if (!nativeDown && !nativeDrag) return;
      // 버튼이 이미 떼어진 상태(iframe 밖에서 놓은 경우 등)면 즉시 해제
      if (!(e.buttons & 1)) { releaseNative(); return; }
      if (nativeDrag) return;
      if (Math.hypot(e.clientX - nativeDown.x, e.clientY - nativeDown.y) >= 6) { closePop(true); closeCard(); guardedFold(true); }
    }, true);
    // 접힌 채 남는 일이 없도록 놓기/취소/포커스 이탈/Esc/오래 지속 등 모든 경로에서 해제
    function releaseNative() { nativeDown = null; clearTimeout(nativeGuard); if (nativeDrag) setTimeout(() => foldSelf(false), 0); }
    let nativeGuard = 0;
    const origFold = foldSelf;
    for (const t of ['pointerup', 'pointercancel', 'mouseup', 'dragend', 'contextmenu']) window.addEventListener(t, releaseNative, true);
    window.addEventListener('blur', (e) => { if (e.target === window) releaseNative(); }, true);
    document.addEventListener('visibilitychange', releaseNative, true);
    window.addEventListener('keydown', (e) => { if (e.key === 'Escape') releaseNative(); }, true);
    // 안전장치: 접은 지 12초가 지나도 안 풀리면 강제 해제
    const guardedFold = (on) => { origFold(on); clearTimeout(nativeGuard); if (on) nativeGuard = setTimeout(() => origFold(false), 12000); };

    hd.addEventListener('click', (e) => {
      if (justDragged) return;
      const path = e.composedPath();
      if (path.includes(rf)) return;
      // 화살표(주변 4px 포함)를 누르면 제자리 펼침/접힘, 그 밖의 헤더를 누르면 팝오버
      if (e.clientX < ar.getBoundingClientRect().right + 4) setOpen(!open);
      else popOpen ? closePop() : openPop();
    });
    phd.addEventListener('click', (e) => { if (!e.composedPath().includes(prf)) closePop(); });
    rf.addEventListener('click', () => onRefresh());
    prf.addEventListener('click', () => onRefresh());
    q.addEventListener('input', () => { renderUnread(ucEl, q); renderInline(); updateMore(); });
    pq.addEventListener('input', () => { renderUnread(pucEl, pq); renderPop(); });

    // 팝오버 바깥을 누르면 닫기 (헤더 클릭은 위 click 핸들러가 토글 처리)
    window.addEventListener('pointerdown', (e) => {
      // 자동화가 보내는 가짜(untrusted) 이벤트는 사용자의 바깥 클릭이 아님
      if (!popOpen || !e.isTrusted) return;
      const path = e.composedPath();
      if (!path.includes(popHost) && !path.includes(host) && !path.includes(cardHost)) closePop();
    }, true);
    // 다른 프레임(Gmail 본문, 메인 대화 iframe 등)을 누르면 이 창은 pointerdown을 못 받고 포커스만 잃음 → 카드/팝오버 닫기
    window.addEventListener('blur', () => { closeCard(); closePop(); });
    // 카드 바깥을 누르면 카드 닫기(다른 사원 행을 누르면 그 행의 click이 새 카드를 연다)
    window.addEventListener('pointerdown', (e) => {
      if (!cardOpen || !e.isTrusted) return;
      if (!e.composedPath().includes(cardHost)) { lastClosed = { key: cardKey, t: Date.now() }; closeCard(); }
    }, true);
    window.addEventListener('keydown', (e) => {
      if (e.key === 'Escape' && cardOpen) { e.stopPropagation(); closeCard(); }
    }, true);
    const guardKeys = (e) => {
      const path = e.composedPath();
      if (!path.includes(host) && !path.includes(popHost)) return;
      // 검색창 타이핑 중 Chat 단축키가 동작하지 않도록 차단
      e.stopPropagation();
      if (e.type === 'keydown' && e.key === 'Escape' && popOpen) closePop();
    };
    for (const t of ['keydown', 'keyup', 'keypress']) window.addEventListener(t, guardKeys, true);

    // 환경(단독 Chat / Gmail 안 iframe)마다 Chat 섹션의 들여쓰기·글자 크기가 달라서,
    // 실제 Chat 섹션 헤더의 글자 크기와 글자 시작 위치에 맞춰 보정
    function calibrate(anchor) {
      if (!host.isConnected) return;
      const h = headerText(anchor);
      if (!h) return;
      const fs = getComputedStyle(h.el).fontSize;
      if (host.style.getPropertyValue('--hfs') !== fs) host.style.setProperty('--hfs', fs);
      const r = document.createRange();
      r.selectNodeContents(ht);
      const b = r.getBoundingClientRect();
      if (b.width === 0) return;
      const d = h.left - b.left;
      if (Math.abs(d) >= 1) host.style.marginLeft = (parseFloat(host.style.marginLeft) || 0) + d + 'px';
    }

    setOpen(open);

    return {
      host,
      // 사이드바에 붙이기(이미 붙어 있으면 위치만 확인). 붙였으면 true
      mount() {
        const anchor = findAnchor();
        if (!anchor) { if (host.isConnected) host.remove(); closePop(true); return false; }
        // Gmail 안이면 Gmail이 알려 준 테마를 우선(왼쪽 Chat 목록은 Gmail 다크 테마를 그대로 따름)
        const theme = (OC.pageDark === true || isDarkAround(anchor)) ? 'dark' : 'light';
        if (host.getAttribute('data-theme') !== theme) {
          host.setAttribute('data-theme', theme);
          popHost.setAttribute('data-theme', theme);
          cardHost.setAttribute('data-theme', theme);
          themeNow = theme;
        }
        if (dragging) return true; // 끄는 중에는 위치를 건드리지 않음
        // 사용자가 옮겨 둔 위치(기준 섹션 이름 + 앞/뒤)가 있으면 우선
        const pos = loadPos();
        if (pos && pos.name) {
          const container = anchor.parentElement;
          const target = [...container.children].find((c) => c !== host && sectionName(c) === pos.name);
          if (target) {
            if (pos.side === 'after') {
              if (!(host.isConnected && host.previousElementSibling === target)) target.after(host);
            } else if (!(host.isConnected && host.nextElementSibling === target)) target.before(host);
            calibrate(anchor);
            return true;
          }
        }
        if (!(host.isConnected && host.nextElementSibling === anchor)) anchor.before(host);
        calibrate(anchor);
        return true;
      },
      unmount() { if (host.isConnected) host.remove(); closeCard(); closePop(true); },
      setPeople(list) { people = list; tree = OC.buildTree(list); toggled.clear(); updateTotal(); renderAll(); },
      setSelf(email) { self = email; renderAll(); },
      setAvatars(map) { avatars = map; renderAll(); },
      setKnownChats(list) { knownChats = list; renderAll(); },
      setUnreadChats(list) { unreadChats = list; updateTotal(); renderAll(); },
      // 읽지 않은 DM 표시. map: email -> 개수 (0 제외)
      setUnread(map) { unread = map; updateTotal(); renderAll(); },
      // 상태 한 줄. action: {label, fn}. sticky가 아니면 6초 뒤 사라짐
      setStatus(msg, isErr, action, sticky) {
        clearTimeout(statusTimer);
        for (const box of [st, pst]) {
          box.textContent = msg || '';
          box.classList.toggle('err', !!isErr);
          if (action) {
            const a = el('a', null, action.label);
            a.addEventListener('click', action.fn);
            box.appendChild(a);
          }
        }
        if (msg && !sticky) statusTimer = setTimeout(() => { st.textContent = ''; pst.textContent = ''; }, 6000);
      },
    };
  };
})();
