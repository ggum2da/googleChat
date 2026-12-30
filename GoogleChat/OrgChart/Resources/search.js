// 이름·부서 검색: 부분 일치(like) + 한글 초성 검색 + 조합 중인 글자 + 일치 부분 강조
(function () {
  const OC = (window.OC = window.OC || {});

  const CHO = 'ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ';
  // 받침(종성) 중 단일 자음만 초성으로 환산 (겹받침은 빈 문자열)
  const JONG_TO_CHO = ['', 'ㄱ', 'ㄲ', '', 'ㄴ', '', '', 'ㄷ', 'ㄹ', '', '', '', '', '', '', '', 'ㅁ', 'ㅂ', '', 'ㅅ', 'ㅆ', 'ㅇ', 'ㅈ', 'ㅊ', 'ㅋ', 'ㅌ', 'ㅍ', 'ㅎ'];

  const isSyl = (c) => c >= 0xac00 && c <= 0xd7a3;
  const choOf = (ch) => {
    const c = ch.charCodeAt(0);
    return isSyl(c) ? CHO[Math.floor((c - 0xac00) / 588)] : '';
  };
  const jongOf = (ch) => (isSyl(ch.charCodeAt(0)) ? (ch.charCodeAt(0) - 0xac00) % 28 : 0);

  function charEq(q, t) {
    if (q === t) return true;
    return CHO.includes(q) && choOf(t) === q; // 'ㅇ' 같은 초성만 입력한 경우
  }

  // 마지막 글자가 조합 중인 경우 (한글 입력기는 글자를 쌓아가며 바뀜)
  //  - '이가여' → '이가연': 받침 없는 글자는 같은 초성·중성이면 받침이 있어도 일치
  //  - '이강'   → '이가연': 받침 ㅇ은 다음 글자(연)의 초성이 될 수 있음
  function partialEq(q, text, idx) {
    const t = text[idx];
    if (!t || !isSyl(t.charCodeAt(0)) || !isSyl(q.charCodeAt(0))) return false;
    const j = jongOf(q);
    const qBase = q.charCodeAt(0) - j;
    const tBase = t.charCodeAt(0) - jongOf(t);
    if (qBase !== tBase) return false;
    if (j === 0) return true;
    if (jongOf(t) !== 0 || !JONG_TO_CHO[j]) return false;
    const next = text[idx + 1];
    return !!next && choOf(next) === JONG_TO_CHO[j];
  }

  // text 안에서 q가 처음 일치하는 위치(없으면 -1)
  function find(text, q) {
    const last = q.length - 1;
    for (let i = 0; i + q.length <= text.length; i++) {
      let ok = true;
      for (let j = 0; j <= last; j++) {
        if (!(charEq(q[j], text[i + j]) || (j === last && partialEq(q[j], text, i + j)))) { ok = false; break; }
      }
      if (ok) return i;
    }
    return -1;
  }

  const terms = (term) => (term || '').toLowerCase().split(/\s+/).filter(Boolean);

  // 공백으로 나눈 검색어가 모두 이름/이메일/직책/소속 중 어딘가에 일치해야 함
  function matches(p, term) {
    const ts = terms(term);
    if (!ts.length) return true;
    const fields = [p.name, p.email, p.title, ...(p.path || [])].map((s) => (s || '').toLowerCase());
    return ts.every((t) => fields.some((f) => find(f, t) >= 0));
  }

  // 텍스트에서 강조할 구간 [시작, 끝) 목록
  function ranges(text, term) {
    const low = (text || '').toLowerCase();
    const out = [];
    for (const t of terms(term)) {
      const i = find(low, t);
      if (i >= 0) out.push([i, i + t.length]);
    }
    out.sort((a, b) => a[0] - b[0]);
    const merged = [];
    for (const r of out) {
      const prev = merged[merged.length - 1];
      if (prev && r[0] <= prev[1]) prev[1] = Math.max(prev[1], r[1]);
      else merged.push([...r]);
    }
    return merged;
  }

  // elm에 text를 넣되 일치 부분은 <b>로 강조(Trusted Types 때문에 DOM API 사용)
  function fill(elm, text, term) {
    const rs = ranges(text, term);
    if (!rs.length) { elm.textContent = text; return elm; }
    elm.textContent = '';
    let pos = 0;
    for (const [s, e] of rs) {
      if (s > pos) elm.appendChild(document.createTextNode(text.slice(pos, s)));
      const b = document.createElement('b');
      b.style.fontWeight = '700';
      b.textContent = text.slice(s, e);
      elm.appendChild(b);
      pos = e;
    }
    if (pos < text.length) elm.appendChild(document.createTextNode(text.slice(pos)));
    return elm;
  }

  // 사람의 고유 키(이메일이 없으면 행 번호+이름) — 인원 수 계산용
  OC.pkey = (p) => p.email || '~' + p.seq + p.name;

  OC.search = { matches, ranges, fill, find };
  if (typeof module !== 'undefined') module.exports = OC.search;
})();
