// 사원 카드(프로필 사진, 이름, 직책, 소속, 이메일, 메시지/이메일 버튼)의 화면 구성.
// Chat 문서 안(sidebar.js)과 Gmail 최상위 페이지(gmailHost.js) 양쪽에서 같은 모양으로 그리기 위한 공용 코드입니다.
// 사용자 데이터는 textContent로만 넣습니다(Chat의 Trusted Types 때문에 innerHTML 금지).
(function () {
  const OC = (window.OC = window.OC || {});

  const CSS = `
:host{all:initial;--fg:#1f1f1f;--mut:#5f6368;--h3:rgba(31,31,31,.1);--card:#e9eef6;--link:#0b57d0}
:host([data-theme="dark"]){--fg:#e3e3e3;--mut:#a8abaf;--h3:rgba(255,255,255,.14);--card:#2d2f33;--link:#a8c7fa}
*{box-sizing:border-box;font-family:"Google Sans",Roboto,"Noto Sans KR",Arial,sans-serif}
.card{width:288px;max-width:calc(100vw - 16px);padding:20px 16px 16px;background:var(--card);color:var(--fg);border-radius:16px;
  box-shadow:0 1px 3px rgba(0,0,0,.3),0 4px 8px 3px rgba(0,0,0,.15);display:flex;flex-direction:column;align-items:center;text-align:center}
.cav{width:64px;height:64px;border-radius:50%;overflow:hidden;flex:none;display:flex;align-items:center;justify-content:center;
  color:#fff;font-size:26px;font-weight:500;margin-bottom:10px}
.cav img{width:100%;height:100%;display:block;object-fit:cover}
.cnm{font-size:18px;font-weight:500;line-height:24px}
.ctt{font-size:13px;color:var(--mut);margin-top:2px}
.cor{margin-top:10px;width:100%;display:flex;flex-direction:column;gap:3px;font-size:13px;line-height:18px}
.cem{margin-top:8px;width:100%;font-size:13px;color:var(--mut);word-break:break-all;user-select:text}
.cb{display:flex;gap:8px;margin-top:14px;width:100%}
.cb button{flex:1;height:36px;border:0;border-radius:18px;display:inline-flex;align-items:center;justify-content:center;gap:6px;
  font-size:13px;font-weight:500;cursor:pointer;background:var(--h3);color:var(--fg)}
.cb button.pri{background:var(--link);color:var(--card)}
.cb button:disabled{opacity:.4;cursor:default}
.cb svg{width:16px;height:16px;fill:currentColor}
`;

  const NS = 'http://www.w3.org/2000/svg';
  const ICON_CHAT = 'M20 2H4c-1.1 0-2 .9-2 2v18l4-4h14c1.1 0 2-.9 2-2V4c0-1.1-.9-2-2-2z';
  const ICON_MAIL = 'M20 4H4c-1.1 0-2 .9-2 2v12c0 1.1.9 2 2 2h16c1.1 0 2-.9 2-2V6c0-1.1-.9-2-2-2zm0 4-8 5-8-5V6l8 5 8-5v2z';

  function el(tag, cls, text) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  }
  function icon(d) {
    const sv = document.createElementNS(NS, 'svg');
    sv.setAttribute('viewBox', '0 0 24 24');
    const pa = document.createElementNS(NS, 'path');
    pa.setAttribute('d', d);
    sv.appendChild(pa);
    return sv;
  }

  // Gmail 작성 창을 새 탭으로 엽니다(보내지 않음). 본인 계정으로 열리도록 authuser 지정
  function composeUrl(to, self) {
    const au = self ? `authuser=${encodeURIComponent(self)}&` : '';
    return `https://mail.google.com/mail/?${au}view=cm&fs=1&to=${encodeURIComponent(to)}`;
  }

  // d = { name, title, initial, color, photo, aff: [문자열], email, isMe }, h = { onMsg(), onMail() }
  function fill(card, d, h) {
    card.textContent = '';
    const av = el('div', 'cav', d.initial || (d.name || '').slice(0, 1));
    av.style.background = d.color || '#455a64';
    if (d.photo) {
      const im = document.createElement('img');
      im.alt = '';
      im.draggable = false;
      im.referrerPolicy = 'no-referrer';
      im.addEventListener('load', () => { av.textContent = ''; av.appendChild(im); });
      im.src = `${d.photo}=s128-c`;
    }
    card.append(av, el('div', 'cnm', d.name));
    if (d.title) card.append(el('div', 'ctt', d.title));
    const cor = el('div', 'cor');
    for (const t of d.aff || []) cor.appendChild(el('div', null, t));
    if (cor.childNodes.length) card.appendChild(cor);
    card.appendChild(el('div', 'cem', d.email || '이메일 정보 없음'));
    if (d.isMe) return;
    const cb = el('div', 'cb');
    const bMsg = el('button', 'pri');
    bMsg.type = 'button';
    bMsg.append(icon(ICON_CHAT), document.createTextNode('메시지'));
    const bMail = el('button');
    bMail.type = 'button';
    bMail.append(icon(ICON_MAIL), document.createTextNode('이메일'));
    if (!d.email) {
      bMsg.disabled = bMail.disabled = true;
      cb.title = '이메일 정보가 없어 사용할 수 없습니다';
    } else {
      bMsg.addEventListener('click', () => h.onMsg());
      bMail.addEventListener('click', () => h.onMail());
    }
    cb.append(bMsg, bMail);
    card.appendChild(cb);
  }

  OC.cardView = { CSS, fill, composeUrl };
})();
