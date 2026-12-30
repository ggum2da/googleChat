// CSV 파서 + 시트 행 → 사람 목록 변환

export function parseCsv(text) {
  const rows = [];
  let row = [];
  let cell = '';
  let inQuotes = false;
  if (text.charCodeAt(0) === 0xfeff) text = text.slice(1);
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (inQuotes) {
      if (c === '"') {
        if (text[i + 1] === '"') { cell += '"'; i++; } else inQuotes = false;
      } else cell += c;
    } else if (c === '"') inQuotes = true;
    else if (c === ',') { row.push(cell); cell = ''; }
    else if (c === '\n' || c === '\r') {
      if (c === '\r' && text[i + 1] === '\n') i++;
      row.push(cell); cell = '';
      rows.push(row); row = [];
    } else cell += c;
  }
  if (cell !== '' || row.length) { row.push(cell); rows.push(row); }
  return rows.filter((r) => r.some((v) => v.trim() !== ''));
}

const ALIASES = {
  name: ['이름', '성명', 'name'],
  email: ['이메일', '메일', '메일주소', 'email', 'mail'],
  title: ['직책', '직위', '직급', 'title', 'position'],
  order: ['정렬순서', '정렬', '순서', 'order', 'sort'],
  // 한 칸에 전체 경로를 적는 컬럼: "조선비즈 > 개발본부 > 솔루션셀"
  path: ['조직경로', '조직 경로', '경로', '소속경로', 'path', 'orgpath'],
};

// 조직 단계 컬럼. 시트에서 왼쪽 → 오른쪽 순서가 상위 → 하위 순서입니다.
// 단계 수는 자유이고, 빈 칸은 건너뜁니다(사람마다 깊이가 달라도 됨).
const LEVEL_NAMES = new Set([
  '회사', '법인', '본부', '부문', '사업부', '실', '국', '부서', '부', '팀', '파트', '셀', '그룹', '조',
  'company', 'division', 'department', 'dept', 'team', 'part', 'group', 'cell',
]);
const LEVEL_NUMBERED = /^(조직|레벨|단계|level|org)\s*\d+$/i;
const PATH_SPLIT = /\s*(?:>|›|»|→|\|)\s*/;

export function rowsToPeople(rows) {
  if (!rows.length) return [];
  const header = rows[0].map((h) => h.trim().toLowerCase());
  const idx = {};
  for (const [key, names] of Object.entries(ALIASES)) {
    idx[key] = header.findIndex((h) => names.includes(h));
  }
  if (idx.name < 0 || idx.email < 0) {
    throw new Error('시트 1행에 "이름", "이메일" 컬럼이 필요합니다.');
  }
  const levelCols = header
    .map((h, i) => (LEVEL_NAMES.has(h) || LEVEL_NUMBERED.test(h) ? i : -1))
    .filter((i) => i >= 0);
  const cell = (r, i) => (i >= 0 ? (r[i] || '').trim() : '');
  const people = [];
  rows.slice(1).forEach((r, n) => {
    const rawEmail = cell(r, idx.email).toLowerCase();
    const email = rawEmail.includes('@') ? rawEmail : ''; // 이메일이 없어도 조직도에는 표시(채팅만 불가)
    const name = cell(r, idx.name);
    if (!name) return;
    const order = parseFloat(cell(r, idx.order));
    let path = cell(r, idx.path).split(PATH_SPLIT).map((x) => x.trim()).filter(Boolean);
    if (!path.length) path = levelCols.map((i) => cell(r, i)).filter(Boolean);
    people.push({
      name,
      email,
      title: cell(r, idx.title),
      path,
      order: Number.isFinite(order) ? order : 1e9,
      seq: n,
    });
  });
  people.sort((a, b) => a.order - b.order || a.seq - b.seq);
  return people;
}

// ---- 정규화 방식: 부서 시트(부서코드·부서명·상위부서코드·정렬순서) + 사원 시트(…·부서코드) ----
const DEPT_COLS = {
  code: ['부서코드', '코드', '부서id', 'id', 'code', 'dept_id', 'dept_code'],
  name: ['부서명', '부서', '조직명', '조직', 'name', 'dept_name'],
  parent: ['상위부서코드', '상위부서', '상위코드', '상위', 'parent', 'parent_id', 'parent_code'],
  company: ['회사코드', '회사', '법인코드', '법인', 'company', 'company_code', 'company_id'],
  order: ALIASES.order,
};
const COMPANY_COLS = {
  code: ['회사코드', '코드', '법인코드', 'id', 'code', 'company_code', 'company_id'],
  name: ['회사명', '회사', '법인명', '법인', 'name', 'company_name'],
  order: ALIASES.order,
};
const EMP_COMPANY_COLS = ['회사코드', '회사', '법인코드', '법인', 'company', 'company_code'];
const EMP_DEPT_COLS = ['부서코드', '부서', '소속', '소속부서', '부서명', 'dept', 'department', 'dept_code', 'dept_id'];
const CODE_SPLIT = /[,;|\n]/;

function colIndex(header, names) { return header.findIndex((h) => names.includes(h)); }
const norm = (rows) => rows[0].map((h) => h.trim().toLowerCase());
const cellOf = (r, i) => (i >= 0 ? (r[i] || '').trim() : '');
const numOf = (v) => { const n = parseFloat(v); return Number.isFinite(n) ? n : 1e9; };

// 회사 시트가 있으면 부서코드는 "회사 안에서만" 유일하면 됩니다(다른 회사와 같은 코드 가능).
// 부서 조회는 (회사, 코드) 기준이고, 상위부서도 같은 회사 안에서만 찾습니다.
function parseDepartments(rows, resolveCompany) {
  if (!rows.length) throw new Error('부서 시트가 비어 있습니다.');
  const header = norm(rows);
  const ci = {};
  for (const [k, names] of Object.entries(DEPT_COLS)) ci[k] = colIndex(header, names);
  if (ci.name < 0) throw new Error('부서 시트 1행에 "부서명" 컬럼이 필요합니다.');
  if (resolveCompany && ci.company < 0) throw new Error('부서 시트 1행에 "회사코드" 컬럼이 필요합니다. (모든 행에 회사코드를 적어 주세요)');

  const scoped = new Map(); // `${회사}\u0000${코드}` -> dept
  const scopedName = new Map(); // `${회사}\u0000${이름}` -> [dept]
  const globalCode = new Map(); // 코드 -> [dept] (회사를 모를 때 유일하면 사용)
  const globalName = new Map();
  const push = (m, k, d) => m.set(k, [...(m.get(k) || []), d]);
  const noCompanyRows = [];

  rows.slice(1).forEach((r, n) => {
    const name = cellOf(r, ci.name);
    if (!name) return;
    const code = cellOf(r, ci.code) || name; // 코드 컬럼이 없으면 부서명이 코드
    const co = resolveCompany ? resolveCompany(cellOf(r, ci.company)) : null;
    const d = { code, name, parent: cellOf(r, ci.parent), co, order: numOf(cellOf(r, ci.order)), seq: n };
    if (resolveCompany && !co) noCompanyRows.push(cellOf(r, ci.company) || '(빈 칸)');
    const ck = co ? co.code.toLowerCase() : '';
    scoped.set(ck + '\u0000' + code.toLowerCase(), d);
    push(scopedName, ck + '\u0000' + name.toLowerCase(), d);
    push(globalCode, code.toLowerCase(), d);
    push(globalName, name.toLowerCase(), d);
  });

  // ref → dept. company가 주어지면 그 회사 안에서만, 없으면 전체에서 유일할 때만. 모호하면 { ambiguous: true }
  const resolve = (ref, company) => {
    const k = (ref || '').trim().toLowerCase();
    if (!k) return null;
    if (company) {
      const ck = company.code.toLowerCase() + '\u0000';
      if (scoped.has(ck + k)) return scoped.get(ck + k);
      const L = scopedName.get(ck + k);
      return L && L.length === 1 ? L[0] : null;
    }
    for (const m of [globalCode, globalName]) {
      const L = m.get(k);
      if (L && L.length === 1) return L[0];
      if (L && L.length > 1) return { ambiguous: true };
    }
    return null;
  };
  // 최상위 → 해당 부서. 순환/끊긴 상위코드는 거기서 멈춤. 상위는 같은 회사 안에서만 찾음
  const chain = (d) => {
    const out = [];
    const seen = new Set();
    for (let cur = d; cur && !cur.ambiguous && !seen.has(cur) && out.length < 50;
      cur = cur.parent ? resolve(cur.parent, cur.co) : null) {
      seen.add(cur);
      out.unshift(cur);
    }
    return out;
  };
  return { resolve, chain, noCompanyRows };
}

// 부서 계층 순서 비교: 정렬순서(같으면 시트 행 순서)를 위에서부터 비교
function cmpVec(a, b) {
  for (let i = 0; i < Math.min(a.length, b.length); i++) {
    if (a[i][0] !== b[i][0]) return a[i][0] - b[i][0];
    if (a[i][1] !== b[i][1]) return a[i][1] - b[i][1];
  }
  return a.length - b.length;
}

function parseCompanies(rows) {
  if (!rows.length) throw new Error('회사 시트가 비어 있습니다.');
  const header = norm(rows);
  const ci = {};
  for (const [k, names] of Object.entries(COMPANY_COLS)) ci[k] = colIndex(header, names);
  if (ci.name < 0) throw new Error('회사 시트 1행에 "회사명" 컬럼이 필요합니다.');
  const byCode = new Map();
  const byName = new Map();
  rows.slice(1).forEach((r, n) => {
    const name = cellOf(r, ci.name);
    if (!name) return;
    const code = cellOf(r, ci.code) || name;
    const c = { code, name, order: numOf(cellOf(r, ci.order)), seq: n };
    byCode.set(code.toLowerCase(), c);
    const k = name.toLowerCase();
    byName.set(k, [...(byName.get(k) || []), c]);
  });
  return (ref) => {
    const k = (ref || '').trim().toLowerCase();
    if (!k) return null;
    if (byCode.has(k)) return byCode.get(k);
    const L = byName.get(k);
    return L && L.length === 1 ? L[0] : null;
  };
}

const NO_COMPANY = { name: '(회사 미지정)', order: 1e9, seq: 1e9 };
const NO_DEPT = { name: '미분류', order: 1e9, seq: 1e9 };

// companyRows가 있으면 경로 맨 앞에 회사가 붙음: 회사 > 부서 > 하위부서
export function tablesToPeople(deptRows, empRows, companyRows = null) {
  const resolveCompany = companyRows ? parseCompanies(companyRows) : null;
  const { resolve, chain, noCompanyRows } = parseDepartments(deptRows, resolveCompany);
  if (!empRows.length) return { people: [], warnings: [] };
  const header = norm(empRows);
  const ix = {
    name: colIndex(header, ALIASES.name),
    email: colIndex(header, ALIASES.email),
    title: colIndex(header, ALIASES.title),
    order: colIndex(header, ALIASES.order),
    dept: colIndex(header, EMP_DEPT_COLS),
    company: colIndex(header, EMP_COMPANY_COLS),
  };
  if (ix.name < 0 || ix.email < 0) throw new Error('사원 시트 1행에 "이름", "이메일" 컬럼이 필요합니다.');
  if (ix.dept < 0 && !(resolveCompany && ix.company >= 0)) {
    throw new Error('사원 시트 1행에 "부서코드"(또는 "부서") 컬럼이 필요합니다.');
  }
  const unknownDept = new Set();
  const unknownCompany = new Set();
  const ambiguous = new Set();
  const mismatch = new Set();
  let noCompany = 0;

  const people = [];
  empRows.slice(1).forEach((r, n) => {
    const rawEmail = cellOf(r, ix.email).toLowerCase();
    const email = rawEmail.includes('@') ? rawEmail : ''; // 이메일이 없어도 조직도에는 표시(채팅만 불가)
    const name = cellOf(r, ix.name);
    if (!name) return;
    const deptRefs = cellOf(r, ix.dept).split(CODE_SPLIT).map((x) => x.trim()).filter(Boolean);
    const coRefs = resolveCompany ? cellOf(r, ix.company).split(CODE_SPLIT).map((x) => x.trim()).filter(Boolean) : [];
    const coOf = (ref) => {
      const c = resolveCompany(ref);
      if (!c) unknownCompany.add(ref);
      return c;
    };
    const entries = [];
    if (!deptRefs.length) {
      // 부서 없이 회사에 직속(대표 등). 회사 정보도 없으면 최상위
      if (!coRefs.length) entries.push([]);
      for (const cr of coRefs) { const c = coOf(cr); entries.push([c || NO_COMPANY]); if (!c) noCompany++; }
    }
    // 겸직: 회사코드·부서코드를 같은 순서로 짝지음. 회사코드가 1개면 모든 부서에 적용
    deptRefs.forEach((ref, i) => {
      let co = null;
      if (coRefs.length === 1) co = coOf(coRefs[0]);
      else if (coRefs.length > 1) {
        if (i < coRefs.length) co = coOf(coRefs[i]);
        else mismatch.add(name);
      }
      const given = coRefs.length >= 1 && (coRefs.length === 1 || i < coRefs.length);
      const d = resolve(ref, co);
      if (d && d.ambiguous) { ambiguous.add(ref); entries.push([...(resolveCompany ? [NO_COMPANY] : []), NO_DEPT]); noCompany += resolveCompany ? 1 : 0; return; }
      if (!d) {
        unknownDept.add(given && co ? `${co.code}/${ref}` : ref);
        entries.push([...(resolveCompany ? [co || NO_COMPANY] : []), NO_DEPT]);
        if (resolveCompany && !co) noCompany++;
        return;
      }
      const dc = chain(d);
      let company = null;
      if (resolveCompany) {
        company = d.co || NO_COMPANY;
        if (!d.co) noCompany++;
      }
      entries.push(company ? [company, ...dc] : dc);
    });
    for (const c of entries) {
      people.push({
        name, email,
        title: cellOf(r, ix.title),
        path: c.map((d) => d.name),
        vec: c.map((d) => [d.order, d.seq]),
        order: numOf(cellOf(r, ix.order)),
        seq: n,
      });
    }
  });
  people.sort((a, b) => cmpVec(a.vec, b.vec) || a.order - b.order || a.seq - b.seq);
  for (const p of people) delete p.vec;
  const list = (set) => `${[...set].slice(0, 5).join(', ')}${set.size > 5 ? ' …' : ''}`;
  const warnings = [];
  const noEmail = new Set(people.filter((p) => !p.email).map((p) => p.seq + p.name)).size;
  if (noEmail) warnings.push(`이메일이 없는 사원 ${noEmail}명은 조직도에 표시만 되고 채팅·체크는 할 수 없습니다.`);
  if (noCompanyRows.length) warnings.push(`부서 시트의 회사코드가 비었거나 회사 시트에 없는 행 ${noCompanyRows.length}개: ${list(new Set(noCompanyRows))}`);
  if (unknownDept.size) warnings.push(`부서 시트에 없는 부서코드 ${unknownDept.size}개는 "미분류"로 표시됩니다: ${list(unknownDept)}`);
  if (ambiguous.size) warnings.push(`여러 회사에 같은 부서코드가 있어 사원 시트에 회사코드가 필요합니다: ${list(ambiguous)}`);
  if (unknownCompany.size) warnings.push(`회사 시트에 없는 회사코드 ${unknownCompany.size}개: ${list(unknownCompany)}`);
  if (mismatch.size) warnings.push(`회사코드와 부서코드의 개수가 달라 일부 겸직이 누락됐습니다: ${list(mismatch)}`);
  if (noCompany) warnings.push(`회사를 알 수 없는 항목 ${noCompany}건은 "(회사 미지정)"에 표시됩니다.`);
  return { people, warnings };
}

export function parseSheetUrl(input) {
  const s = (input || '').trim();
  if (!s) return null;
  const m = s.match(/\/d\/([a-zA-Z0-9_-]+)/) || s.match(/[?&]id=([a-zA-Z0-9_-]+)/);
  const id = m ? m[1] : /^[a-zA-Z0-9_-]{20,}$/.test(s) ? s : null;
  if (!id) return null;
  const g = s.match(/[#&?]gid=(\d+)/);
  // drive.google.com/file/d/ID (업로드한 CSV 등 일반 파일) vs docs.google.com/spreadsheets (스프레드시트)
  const kind = /drive\.google\.com\/(file\/d\/|open\?|uc\?)/.test(s) ? 'file' : 'sheet';
  return { id, gid: g ? g[1] : '0', kind };
}
