// The room, in the browser: the same rules as lib/livepoll/polls.ex (one answer each, changing an answer,
// closed questions, three words each, three questions a minute) and the same markup as the LiveViews, so the
// demo page opens on a working session without waking the server. The session lives in localStorage; every
// open tab of this page follows it through the storage event, much as LiveViews follow PubSub.
const KEY = 'livepoll-room-2';
const STALE = 30 * 60e3;
const CROWD = 40;
const WORDS_EACH = 3;
export const REACTIONS = ['👍', '👏', '❤️', '😂', '🎉', '🤔'];
const LABEL = { choice: 'Multiple choice', scale: 'Rating 1 to 5', words: 'Word cloud' };
const HINT = { choice: 'Pick one of up to six options', scale: 'Rate from 1 to 5, with the average', words: 'Up to three words each, as a cloud' };

/* ---- the sample sessions (lib/livepoll/demo.ex and templates.ex) ---- */
const W = 'growth growth growth growth growth focus focus focus focus teamwork teamwork teamwork customers customers customers momentum momentum calm calm quality quality launch launch learning balance speed clarity fun mobile simplify trust'.split(' ').concat(['ship it', 'ship it', 'ship it', 'less meetings', 'bold']);
export const SESSIONS = {
  allhands: {
    name: 'Company all-hands', title: 'Northwind all-hands, Q4', code: 'TEAM24', current: 1,
    questions: [
      { kind: 'scale', prompt: 'How was this quarter for you?', counts: [1, 2, 6, 14, 10] },
      { kind: 'choice', prompt: 'Which day suits the team offsite?', options: ['Thursday', 'Friday', 'Monday'], counts: [14, 9, 5] },
      { kind: 'words', prompt: 'One word for next year?', words: W, pool: 'growth focus customers teamwork momentum calm quality launch speed clarity trust bold'.split(' ') },
      { kind: 'choice', prompt: 'Where should we put more effort next quarter?', options: ['Faster sync', 'Mobile app', 'Team plans', 'Integrations'], counts: [11, 8, 6, 3] },
    ],
    asks: [
      ["Will the offsite be remote-friendly for people who can't travel?", 'Priya', 14, 'open'],
      ['Any plans to hire more support people next quarter?', null, 11, 'open'],
      ["What's the timeline for the mobile app redesign?", 'Diego', 9, 'open'],
      ['Can we get a shared calendar of release dates?', 'Hana', 6, 'open'],
      ['How did the new pricing land with existing customers?', null, 4, 'open'],
      ['Is the Friday no-meeting rule staying?', 'Sam', 12, 'answered'],
    ],
  },
  retro: {
    name: 'Team retro', title: 'Sprint 24 retro', code: 'RETR24', current: 0,
    questions: [
      { kind: 'scale', prompt: 'How did this sprint feel?', counts: [0, 1, 3, 4, 2] },
      { kind: 'words', prompt: 'Describe the sprint in one word', words: ['busy', 'busy', 'busy', 'focused', 'focused', 'messy', 'solid', 'rushed'], pool: ['busy', 'focused', 'steady', 'rushed', 'solid', 'long'] },
      { kind: 'choice', prompt: 'What should we change first?', options: ['Fewer meetings', 'Clearer priorities', 'Better handoffs', 'More focus time'], counts: [4, 3, 1, 2] },
    ],
    asks: [['Can we move the demo to Thursday?', 'Lena', 5, 'open'], ['Who picks up the flaky login test?', null, 3, 'open']],
  },
  workshop: {
    name: 'Workshop check-in', title: 'Intro to data storytelling', code: 'WRKS24', current: 0,
    questions: [
      { kind: 'scale', prompt: "How familiar are you with today's topic?", counts: [4, 7, 6, 2, 1] },
      { kind: 'words', prompt: 'What do you hope to learn today?', words: ['charts', 'charts', 'charts', 'story', 'story', 'colour', 'dashboards', 'confidence'], pool: ['charts', 'story', 'dashboards', 'clarity', 'tools', 'confidence'] },
      { kind: 'choice', prompt: 'Which format suits you best?', options: ['Talk', 'Hands-on', 'A mix'], counts: [3, 9, 7] },
    ],
    asks: [['Will the slides be shared afterwards?', 'Mei', 8, 'open'], ['Do we need our own data for the exercise?', null, 4, 'open']],
  },
};

function build(key) {
  const t = SESSIONS[key];
  let id = 1;
  const next = () => id++;
  const questions = t.questions.map((q) => {
    const out = { id: next(), kind: q.kind, prompt: q.prompt, allow_change: true, locked: false, options: (q.options ?? []).map((label) => ({ id: next(), label })), votes: {}, words: [], pool: q.pool };
    let voter = 0;
    if (q.counts) q.counts.forEach((n, i) => { for (let k = 0; k < n; k++) out.votes[`c${voter++}`] = q.kind === 'choice' ? out.options[i].id : i + 1; });
    if (q.words) out.words = q.words.map((text, i) => ({ v: `c${i >> 1}`, text }));
    return out;
  });
  const now = Date.now();
  const asks = t.asks.map(([body, name, up, status], i) => ({ id: next(), body, name, status, up, by: 'crowd', voted: [], at: now - (30 - i * 4) * 60e3 }));
  return { key, title: t.title, code: t.code, show_results: true, qa: true, current: questions[t.current].id, questions, asks, seq: id, seen: now };
}

/* ---- the store ---- */
let memory = null; // when the browser refuses storage, the session lives in the top page
function read() {
  try {
    const s = JSON.parse(localStorage.getItem(KEY));
    if (s && Date.now() - s.seen < STALE) return s;
  } catch { if (memory) return memory; }
  return write(build('allhands'));
}
function write(s) {
  memory = s;
  try { localStorage.setItem(KEY, JSON.stringify(s)); } catch { /* private mode */ }
  return s;
}
const subs = new Set();
const channel = 'BroadcastChannel' in window ? new BroadcastChannel('livepoll-room') : null;
const publish = (msg) => { subs.forEach((f) => f(msg)); channel?.postMessage(msg); };
if (channel) channel.onmessage = (e) => subs.forEach((f) => f(e.data));
export const subscribe = (f) => subs.add(f);
export const load = read;
/** Applies one change to the session and tells every screen. `person` marks a visitor's own action. */
function change(fn, person = true) {
  const s = read();
  const r = fn(s);
  if (person) s.seen = Date.now();
  write(s);
  publish({ type: 'deck' });
  return r;
}
export const start = (key) => { write(build(key)); publish({ type: 'deck', fresh: true }); };
export const react = (emoji) => publish({ type: 'reaction', emoji });

/* ---- the rules ---- */
export const currentOf = (s) => s.questions.find((q) => q.id === s.current) ?? s.questions[0];
const percent = (n, total) => (total ? Math.round((n * 100) / total) : 0);
const spread = (t) => { let h = 7; for (const c of t) h = (h * 33 + c.codePointAt(0)) % 9973; return h; };
export function results(q) {
  if (q.kind === 'words') {
    const by = new Map();
    const off = q.off ?? []; // words the presenter took off the cloud
    const sent = q.words.filter((w) => !off.includes(w.text.toLowerCase()));
    sent.forEach((w) => by.set(w.text.toLowerCase(), (by.get(w.text.toLowerCase()) ?? 0) + 1));
    const rows = [...by].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, 40);
    const top = rows[0]?.[1] ?? 1;
    return { kind: 'words', total: new Set(sent.map((w) => w.v)).size, hidden: off.length, words: rows.map(([text, count]) => ({ text, count, size: 1 + Math.round((4 * count) / top) })).sort((a, b) => spread(a.text) - spread(b.text)) };
  }
  const all = Object.values(q.votes);
  const total = all.length;
  const n = (v) => all.filter((x) => x === v).length;
  if (q.kind === 'scale') return { kind: 'scale', total, average: total ? (all.reduce((a, b) => a + b, 0) / total).toFixed(1) : null, levels: [1, 2, 3, 4, 5].map((value) => ({ value, votes: n(value), percent: percent(n(value), total) })) };
  const lead = Math.max(0, ...q.options.map((o) => n(o.id)));
  return { kind: 'choice', total, options: q.options.map((o) => ({ ...o, votes: n(o.id), percent: percent(n(o.id), total), leading: total > 0 && n(o.id) === lead })) };
}
const mineOf = (q, me) => (q.kind === 'words' ? q.words.filter((w) => w.v === me).map((w) => w.text) : q.votes[me] ?? null);
const asksOf = (s) => s.asks.filter((a) => a.status !== 'hidden').sort((a, b) => (a.status !== 'open') - (b.status !== 'open') || b.up - a.up || a.at - b.at);

function respond(s, id, voter, value) {
  const q = s.questions.find((x) => x.id === id);
  if (!q || q.locked) return 'Answers are closed for this question.';
  if (q.votes[voter] != null && !q.allow_change) return "You've already answered this question.";
  q.votes[voter] = value;
  return null;
}
function addWord(s, id, voter, raw) {
  const q = s.questions.find((x) => x.id === id);
  const text = raw.trim().replace(/\s+/g, ' ');
  if (!q || q.locked) return 'Answers are closed for this question.';
  if (!text) return '';
  if ([...text].length > 25) return 'Keep it to 25 characters.';
  if (q.words.filter((w) => w.v === voter).length >= WORDS_EACH) return "You've sent all three words.";
  q.words.push({ v: voter, text });
  return null;
}
function step(s, by) {
  const i = s.questions.indexOf(currentOf(s)) + by;
  if (s.questions[i]) s.current = s.questions[i].id;
}
function checkQuestion(f) {
  const e = {};
  const prompt = f.prompt.trim();
  if (!prompt) e.prompt = 'write a question';
  else if (prompt.length < 3) e.prompt = 'should be at least 3 character(s)';
  const labels = f.options.split('\n').map((l) => l.trim()).filter(Boolean);
  if (f.kind === 'choice') {
    if (labels.length < 2) e.options = 'add at least two options, one per line';
    else if (labels.length > 6) e.options = 'use at most six options';
    else if (labels.some((l) => l.length > 80)) e.options = 'keep each option under 80 characters';
    else if (new Set(labels.map((l) => l.toLowerCase())).size !== labels.length) e.options = 'options must be different';
  }
  return { e, prompt, labels: f.kind === 'choice' ? labels : [] };
}

/* ---- the made-up audience (lib/livepoll/demo/crowd.ex) ---- */
export function crowd() {
  const pick = (a) => a[Math.floor(Math.random() * a.length)];
  const weighted = (pairs) => { let r = Math.random() * pairs.reduce((n, p) => n + p[1], 0); return (pairs.find((p) => (r -= p[1]) < 0) ?? pairs[0])[0]; };
  let tick = 0;
  const run = () => {
    if (!document.hidden) {
      const s = read();
      const q = currentOf(s);
      if (q && !q.locked) {
        const used = new Set(q.kind === 'words' ? q.words.map((w) => w.v) : Object.keys(q.votes));
        const free = Array.from({ length: CROWD }, (_, i) => `c${i}`).filter((v) => !used.has(v));
        if (free.length) {
          if (q.kind === 'choice') { const r = results(q); change((x) => respond(x, q.id, free[0], weighted(r.options.map((o) => [o.id, o.votes + 2]))), false); }
          if (q.kind === 'scale') change((x) => respond(x, q.id, free[0], weighted([[2, 1], [3, 2], [4, 5], [5, 3]])), false);
          if (q.kind === 'words' && q.pool) change((x) => addWord(x, q.id, free[0], pick(q.pool)), false);
        }
      }
      if (tick % 3 === 1) react(pick(REACTIONS));
      const open = s.asks.filter((a) => a.status === 'open' && a.up < CROWD);
      if (tick % 5 === 2 && open.length) { const id = pick(open).id; change((x) => { x.asks.find((a) => a.id === id).up++; }, false); }
      tick++;
    }
    setTimeout(run, 2600 + Math.random() * 1800);
  };
  // One tab plays the audience, however many are open.
  if (navigator.locks) navigator.locks.request('livepoll-crowd', () => new Promise(() => setTimeout(run, 1800)));
  else setTimeout(run, 1800);
}

/* ---- drawing ---- */
const esc = (t) => String(t ?? '').replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const plural = (n, one, many) => `${n} ${n === 1 ? one : many}`;
const badge = (k) => `<span class="kind kind-${k}">${LABEL[k]}</span>`;
function resultsHtml(r, { big = false, mine = null, take = false } = {}) {
  const b = big ? ' big' : '';
  if (r.kind === 'choice') return `<ol class="bars${b}" aria-label="Results">${r.options.map((o) => `<li class="bar${mine === o.id ? ' mine' : ''}${o.leading ? ' leading' : ''}" id="result-${o.id}"><span class="label">${esc(o.label)}</span><span class="track"><span class="fill" style="width: ${o.percent}%"></span></span><span class="count"><b>${o.percent}%</b> <small>${o.votes}</small></span></li>`).join('')}</ol><p class="total" id="total">${plural(r.total, 'vote', 'votes')}</p>`;
  if (r.kind === 'scale') return `<div class="scale-result${b}"><div class="avg" id="average"><strong>${r.average ?? '-'}</strong><span>average out of 5</span></div><div class="cols">${r.levels.map((l) => `<div class="col${mine === l.value ? ' mine' : ''}" id="level-${l.value}"><span class="n">${l.votes}</span><span class="colbar"><span style="height: ${Math.max(l.percent, 2)}%"></span></span><span class="v">${l.value}</span></div>`).join('')}</div></div><p class="total" id="total">${plural(r.total, 'rating', 'ratings')}</p>`;
  return `<div class="cloud${b}" id="cloud">${r.words.map((w) => take
    ? `<button id="word-${spread(w.text)}-${w.text.length}" class="w s${w.size}" title="${w.count}, press to take it off" data-act="ask_hide_word" data-word="${esc(w.text)}">${esc(w.text)}</button>`
    : `<span id="word-${spread(w.text)}-${w.text.length}" class="w s${w.size}" title="${w.count}">${esc(w.text)}</span>`).join('') || '<p class="muted">No words yet. They appear here as people send them.</p>'}</div><p class="total" id="total">${plural(r.total, 'person', 'people')}</p>`;
}
/** Changes only what differs, like LiveView's patches, so bars slide and a half-typed word stays put. */
function morph(from, to) {
  if (from.nodeType !== to.nodeType || from.nodeName !== to.nodeName || (from.id ?? '') !== (to.id ?? '')) { from.replaceWith(to); return; }
  if (from.nodeType === 3) { if (from.data !== to.data) from.data = to.data; return; }
  for (const a of [...from.attributes]) if (!to.hasAttribute(a.name)) from.removeAttribute(a.name);
  for (const a of [...to.attributes]) if (from.getAttribute(a.name) !== a.value) from.setAttribute(a.name, a.value);
  if (from.dataset.keep !== undefined) return;
  if (from.nodeName === 'INPUT' && /checkbox|radio/.test(from.type)) from.checked = to.checked;
  if (from.nodeName === 'TEXTAREA') return;
  const have = [...from.childNodes];
  const want = [...to.childNodes];
  want.forEach((w, i) => {
    let h = have[i];
    if (w.id && (!h || h.id !== w.id)) {
      const known = have.find((x, j) => j >= i && x.id === w.id);
      if (known) { have.splice(have.indexOf(known), 1); have.splice(i, 0, known); from.insertBefore(known, h ?? null); h = known; } else { from.insertBefore(w, h ?? null); have.splice(i, 0, w); return; }
    }
    if (h) morph(h, w); else from.append(w);
  });
  while (from.childNodes.length > want.length) from.lastChild.remove();
}
function mount(root, view) {
  const draw = () => { const t = document.createElement('div'); t.innerHTML = view().trim(); const next = t.firstElementChild; if (root.firstElementChild) morph(root.firstElementChild, next); else root.append(next); };
  addEventListener('storage', (e) => { if (e.key === KEY) draw(); });
  subscribe((m) => { if (m.type === 'deck') draw(); });
  draw();
  return draw;
}
/** A view's small local state: its flash message, open tab, open form. */
function flashes(ui) { return `<div class="flashes">${ui.flash ? `<div class="flash ${ui.flash[0]}" role="${ui.flash[0] === 'error' ? 'alert' : 'status'}" data-act="clear">${esc(ui.flash[1])}</div>` : ''}</div>`; }
function handle(root, ui, draw, acts) {
  let timer;
  const flash = (kind, text) => { ui.flash = text ? [kind, text] : null; clearTimeout(timer); timer = setTimeout(() => { ui.flash = null; draw(); }, 4000); };
  acts.clear = () => { ui.flash = null; };
  const run = (name, el, e) => { if (acts[name]) { acts[name](el, flash, e); draw(); } };
  root.addEventListener('click', (e) => { const el = e.target.closest('[data-act]'); if (el && !el.disabled) run(el.dataset.act, el, e); });
  root.addEventListener('submit', (e) => { e.preventDefault(); run(e.target.dataset.submit, e.target, e); });
  root.addEventListener('input', (e) => { const f = e.target.closest('form'); if (f?.dataset.change) run(f.dataset.change, f, e); });
}

/* ---- the audience's phone (live/vote_live.ex) ---- */
export function phone(root) {
  const me = 'you';
  const ui = { tab: 'poll', last: 0 };
  const view = () => {
    const s = load();
    const q = currentOf(s);
    const asks = asksOf(s);
    if (!s.qa) ui.tab = 'poll';
    const mine = q && mineOf(q, me);
    const answered = q && (q.kind === 'words' ? mine.length > 0 : mine != null);
    const fixed = answered && !q.allow_change ? ' disabled' : '';
    let body = '';
    if (!q) body = '<div class="waiting"><span class="pulse"></span><p>Waiting for the first question. It appears here as soon as the presenter starts.</p></div>';
    else {
      body = `<div class="q-meta">${badge(q.kind)}<span class="muted">Question ${s.questions.indexOf(q) + 1} of ${s.questions.length}</span></div><h1 id="prompt">${esc(q.prompt)}</h1>`;
      if (q.locked) body += '<div class="notice" id="closed">Answers are closed for this question.</div>';
      else if (q.kind === 'choice') body += `<div class="choices" id="choices-${q.id}">${q.options.map((o) => `<button id="option-${o.id}" data-act="answer" data-pick="${o.id}" class="choice${mine === o.id ? ' chosen' : ''}" aria-pressed="${mine === o.id}"${fixed}><span class="dot"></span> ${esc(o.label)}</button>`).join('')}</div>`;
      else if (q.kind === 'scale') body += `<div class="scale" id="scale-${q.id}"><div class="scale-row">${[1, 2, 3, 4, 5].map((v) => `<button id="rate-${v}" data-act="answer" data-pick="${v}" class="rate${mine === v ? ' chosen' : ''}" aria-pressed="${mine === v}"${fixed}>${v}</button>`).join('')}</div><div class="scale-ends"><span>Not at all</span><span>Very much</span></div></div>`;
      else body += `<div id="words-${q.id}">${mine.length < WORDS_EACH ? '<form id="word-form" data-submit="word" class="word-form"><input name="text" maxlength="25" placeholder="A word or two" aria-label="Your word" autocomplete="off"><button type="submit" class="primary">Send</button></form>' : ''}<p class="muted small" id="sent">${mine.length} of ${WORDS_EACH} sent ${mine.map((w) => `<span class="chip">${esc(w)}</span>`).join('')}</p></div>`;
      if (answered && !q.locked) body += `<p class="thanks" id="voted">Your answer is in.${q.allow_change && q.kind !== 'words' ? ' You can change it until the presenter closes the question.' : ''}</p>`;
      if ((answered || q.locked) && s.show_results) body += `<div class="aud-results" id="aud-results">${resultsHtml(results(q), { mine: q.kind === 'words' ? null : mine })}</div>`;
      if (answered && !s.show_results) body += '<p class="muted" id="results-hidden">Results are on the main screen.</p>';
    }
    const qa = `<section class="aud-qa" id="qa"><form id="ask-form" data-submit="ask" class="card"><label class="field"><span class="field-label">Ask the speaker</span><textarea name="body" rows="3" maxlength="280" placeholder="Type your question"></textarea>${ui.askError ? `<span class="error">${ui.askError}</span>` : ''}</label><div class="ask-row"><label class="field"><input name="name" placeholder="Your name (optional)" aria-label="Your name (optional)" maxlength="40"></label><button type="submit" class="primary">Send</button></div></form>${asks.length ? '' : '<p class="muted">No questions yet. Be the first.</p>'}<ul class="asks">${asks.map((a) => { const v = a.voted.includes(me); return `<li id="ask-${a.id}" class="ask${a.status === 'answered' ? ' answered' : ''}"><button class="upvote${v ? ' voted' : ''}" data-act="upvote" data-id="${a.id}" aria-pressed="${v}" aria-label="Upvote: ${a.up}"><span class="arrow">▲</span> ${a.up}</button><div><p>${esc(a.body)}</p><small class="muted">${esc(a.name || 'Anonymous')}${a.by === me ? ' · you asked' : ''}${a.status === 'answered' ? ' <span class="badge done">Answered</span>' : ''}</small></div></li>`; }).join('')}</ul></section>`;
    return `<div class="aud"><header class="top"><a class="brand" href="./" target="_top"><span class="logo">L</span> Livepoll</a><span class="aud-code">Code <strong>${s.code}</strong></span></header><main class="aud-main">${flashes(ui)}<p class="aud-title">${esc(s.title)}</p><div class="tabs" role="tablist"><button role="tab" id="tab-poll" data-act="tab" data-tab="poll" aria-selected="${ui.tab === 'poll'}">Poll</button>${s.qa ? `<button role="tab" id="tab-qa" data-act="tab" data-tab="qa" aria-selected="${ui.tab === 'qa'}">Q&amp;A <span class="pill">${asks.length}</span></button>` : ''}</div>${ui.tab === 'poll' ? `<section class="card aud-card" id="poll">${body}</section>` : qa}</main><footer class="reactions-bar" id="reactions-bar">${REACTIONS.map((e) => `<button data-act="react" data-emoji="${e}" aria-label="React with ${e}">${e}</button>`).join('')}</footer></div>`;
  };
  const draw = mount(root, view);
  handle(root, ui, draw, {
    tab: (el) => { ui.tab = el.dataset.tab; },
    answer: (el, flash) => flash('error', change((s) => respond(s, currentOf(s).id, me, Number(el.dataset.pick)))),
    word: (form, flash) => { const err = change((s) => addWord(s, currentOf(s).id, me, form.text.value)); if (err === null) form.reset(); if (err) flash('error', err); },
    ask: (form, flash) => {
      const body = form.body.value.trim();
      ui.askError = body ? '' : 'write your question';
      if (!body) return;
      const ok = change((s) => {
        if (s.asks.filter((a) => a.by === me && a.at > Date.now() - 60e3).length >= 3) return false;
        s.asks.push({ id: s.seq++, body, name: form.name.value.trim() || null, status: 'open', up: 0, by: me, voted: [], at: Date.now() });
        return true;
      });
      if (ok) { form.reset(); flash('info', 'Your question is in.'); } else flash('error', "That's a lot of questions. Try again in a minute.");
    },
    upvote: (el) => change((s) => { const a = s.asks.find((x) => x.id === Number(el.dataset.id)); if (!a) return; const had = a.voted.includes(me); a.voted = had ? a.voted.filter((v) => v !== me) : [...a.voted, me]; a.up += had ? -1 : 1; }),
    react: (el) => { if (Date.now() - ui.last < 700) return; ui.last = Date.now(); react(el.dataset.emoji); },
  });
}

/* ---- the presenter's screen (live/present_live.ex) ---- */
export function screen(root, { host, focus = false } = {}) {
  const ui = { focus };
  const view = () => {
    const s = load();
    const q = currentOf(s);
    const n = q ? s.questions.indexOf(q) + 1 : 0;
    const r = q && results(q);
    const asks = asksOf(s);
    const last = s.questions.length;
    const deck = s.questions.map((x, i) => `<li id="deck-${x.id}" class="deck-item${x === q ? ' current' : ''}"><button class="deck-main" data-act="go" data-id="${x.id}"><span class="num">${i + 1}</span><span class="deck-text">${badge(x.kind)}<span class="deck-prompt">${esc(x.prompt)}</span></span><span class="deck-count" title="People who answered">${results(x).total}</span></button><div class="deck-tools">${x.locked ? '<span class="badge locked">Closed</span>' : ''}<button data-act="move" data-id="${x.id}" data-by="-1"${i === 0 ? ' disabled' : ''} aria-label="Move up">↑</button><button data-act="move" data-id="${x.id}" data-by="1"${i === last - 1 ? ' disabled' : ''} aria-label="Move down">↓</button><button data-act="edit" data-id="${x.id}">Edit</button></div></li>`).join('');
    const stage = !q
      ? '<div class="empty-stage" id="empty-stage"><h2>Add your first question</h2><p class="muted">Multiple choice, a 1 to 5 rating or a word cloud. People who join now wait on a holding screen until it\'s ready.</p><button data-act="new_question" class="primary">Add a question</button></div>'
      : `<div class="stage-inner" id="stage-inner"><div class="stage-head">${badge(q.kind)}<span class="muted">Question ${n} of ${last}</span>${q.locked ? '<span class="badge locked">Answers closed</span>' : ''}${s.show_results ? '' : '<span class="badge">Results hidden on phones</span>'}</div><h1 id="prompt">${esc(q.prompt)}</h1><div class="stage-results" id="results-${q.id}">${resultsHtml(r, { big: true, take: true })}${wordTools(q, r)}</div><div class="stage-controls"><button data-act="step" data-by="-1" id="previous"${n <= 1 ? ' disabled' : ''}>← Previous</button><div class="mid-controls">${q.locked ? '<button id="reopen" data-act="lock" data-on="">Reopen answers</button>' : '<button id="close" data-act="lock" data-on="1">Close answers</button>'}<button id="toggle-results" data-act="toggle_results">${s.show_results ? 'Hide results on phones' : 'Show results on phones'}</button>${ui.reset === q.id ? `<span class="confirm" id="confirm">Remove all ${r.total} answers? <button id="confirm-reset" data-act="reset" class="danger">Clear them</button><button data-act="keep" class="link">Keep them</button></span>` : '<button id="reset" data-act="ask_reset" class="link">Clear answers</button>'}</div><button data-act="step" data-by="1" class="primary" id="next"${n >= last ? ' disabled' : ''}>Next →</button></div></div>`;
    const qa = `<aside class="qa-panel" id="qa-panel" aria-label="Audience questions"><div class="panel-head"><h2>Audience Q&amp;A <span class="pill">${asks.filter((a) => a.status === 'open').length}</span></h2><button data-act="toggle_qa" class="link small" id="toggle-qa">${s.qa ? 'Turn off' : 'Turn on'}</button></div>${s.qa ? '' : '<p class="muted small">Q&amp;A is off, so the audience can\'t send questions.</p>'}${asks.length ? '' : '<p class="muted small">Questions from the audience appear here, the most upvoted first.</p>'}<ul class="asks">${asks.map((a) => `<li id="ask-${a.id}" class="ask${a.status === 'answered' ? ' answered' : ''}"><span class="votes" title="Upvotes">▲ ${a.up}</span><div class="ask-body"><p>${esc(a.body)}</p><small class="muted">${esc(a.name || 'Anonymous')}</small><div class="ask-tools"><button data-act="ask_status" data-id="${a.id}" data-status="${a.status === 'open' ? 'answered' : 'open'}" class="link small">${a.status === 'open' ? 'Mark answered' : 'Reopen'}</button><button data-act="ask_status" data-id="${a.id}" data-status="hidden" class="link small quiet">Hide</button></div></div></li>`).join('')}</ul></aside>`;
    return `<div class="present${ui.focus ? ' focus' : ''}" id="present">${flashes(ui)}<header class="pbar"><a href="./" target="_top" class="brand" title="Livepoll home"><span class="logo">L</span></a><div class="ptitle"><h1 class="session-title">${esc(s.title)}</h1><button data-act="settings" class="link small" id="open-settings">Settings</button></div><div class="joinbox" id="joinbox"><span>Join at <strong>${esc(host)}</strong></span><span>code <strong class="code" id="code">${s.code}</strong></span></div><span class="watching" id="watching"><span class="live-dot"></span>${CROWD + 1} watching</span><button class="small" data-act="export" id="export">Export CSV</button><button class="small" id="focus" data-act="focus">${ui.focus ? 'Show deck and Q&amp;A' : 'Focus view'}</button></header><div class="pgrid"><aside class="deck" id="deck" aria-label="Questions"><div class="panel-head"><h2>Questions</h2><span class="muted small">← → to move</span></div><ol class="deck-list">${deck}</ol><button data-act="new_question" class="add-question" id="add-question">+ Add a question</button></aside><main class="stage" id="stage">${stage}<div id="reactions" class="reaction-layer" data-keep aria-hidden="true"></div></main>${qa}</div>${ui.edit ? editor(s) : ''}${ui.settings ? settings(s) : ''}</div>`;
  };
  const wordTools = (q, r) => `${ui.word && q.kind === 'words' ? `<p class="confirm" id="confirm-word">Take "${esc(ui.word)}" off the cloud? <button id="hide-word" data-act="hide_word" class="danger">Take it off</button> <button data-act="keep_word" class="link">Keep it</button></p>` : ''}${r.hidden ? `<p class="muted small" id="hidden-words">${plural(r.hidden, 'word', 'words')} taken off. <button id="show-words" data-act="show_words" class="link small">Bring back</button></p>` : ''}`;
  const editor = (s) => {
    const f = ui.edit;
    const q = s.questions.find((x) => x.id === f.id);
    const answers = q ? results(q).total : 0;
    return `<div class="modal-backdrop" id="editor"><div class="modal" role="dialog" aria-labelledby="editor-title"><h2 id="editor-title">${f.id ? 'Edit question' : 'New question'}</h2><form id="question-form" data-submit="save_question" data-change="editor_change"><fieldset class="kinds"><legend class="field-label">Kind</legend>${Object.keys(LABEL).map((k) => `<label class="kind-card${f.kind === k ? ' selected' : ''}"><input type="radio" name="kind" value="${k}"${f.kind === k ? ' checked' : ''}><strong>${LABEL[k]}</strong><small>${HINT[k]}</small></label>`).join('')}</fieldset><label class="field" id="f-prompt"><span class="field-label">Question</span><input name="prompt" maxlength="200" value="${esc(f.start.prompt)}">${f.errors.prompt ? `<span class="error">${f.errors.prompt}</span>` : ''}</label>${f.kind === 'choice' ? `<label class="field" id="f-options"><span class="field-label">Options</span><textarea name="options" rows="5">${esc(f.options)}</textarea><span class="hint">One per line, two to six.</span>${f.errors.options ? `<span class="error">${f.errors.options}</span>` : ''}</label>` : ''}${f.kind === 'words' ? '' : `<label class="check" id="f-change"><input type="checkbox" name="allow"${f.allow ? ' checked' : ''}><span>People can change their answer until you close the question</span></label>`}${f.id && answers ? `<p class="muted small" id="f-note">This question has ${answers} answers. Changing its kind clears them, and rewording or removing an option clears the answers that option had.</p>` : ''}<div class="modal-actions" id="f-actions">${f.id ? (f.confirm ? '<span class="confirm">Delete it and its answers? <button type="button" class="danger" data-act="delete_question">Delete</button></span>' : '<button type="button" class="link danger" data-act="ask_delete">Delete question</button>') : ''}<span class="spacer"></span><button type="button" data-act="cancel">Cancel</button><button type="submit" class="primary">Save</button></div></form></div></div>`;
  };
  const settings = (s) => `<div class="modal-backdrop" id="settings"><div class="modal" role="dialog" aria-labelledby="settings-title"><h2 id="settings-title">Session settings</h2><form id="settings-form" data-submit="save_settings"><label class="field"><span class="field-label">Name</span><input name="title" maxlength="200" value="${esc(s.title)}"></label><label class="check"><input type="checkbox" name="show"${s.show_results ? ' checked' : ''}><span>Show results on people's phones after they answer</span></label><label class="check"><input type="checkbox" name="qa"${s.qa ? ' checked' : ''}><span>Audience Q&amp;A is on</span></label><div class="modal-actions"><span class="spacer"></span><button type="button" data-act="cancel">Cancel</button><button type="submit" class="primary">Save</button></div></form></div></div>`;

  const paint = mount(root, view);
  let writing = false;
  const draw = () => { paint(); if (writing !== !!ui.edit) { writing = !!ui.edit; publish({ type: 'writing', on: writing }); } };
  const focusField = (name) => setTimeout(() => root.querySelector(`[name="${name}"]`)?.focus(), 30);
  const acts = {
    go: (el) => change((s) => { s.current = Number(el.dataset.id); }),
    step: (el) => change((s) => step(s, Number(el.dataset.by))),
    move: (el) => change((s) => { const i = s.questions.findIndex((q) => q.id === Number(el.dataset.id)); const j = i + Number(el.dataset.by); if (s.questions[j]) [s.questions[i], s.questions[j]] = [s.questions[j], s.questions[i]]; }),
    lock: (el) => change((s) => { currentOf(s).locked = !!el.dataset.on; }),
    toggle_results: () => change((s) => { s.show_results = !s.show_results; }),
    toggle_qa: () => change((s) => { s.qa = !s.qa; }),
    ask_reset: () => { ui.reset = currentOf(load()).id; },
    keep: () => { ui.reset = null; },
    reset: () => { change((s) => { const q = currentOf(s); q.votes = {}; q.words = []; q.off = []; }); ui.reset = null; },
    ask_hide_word: (el) => { ui.word = el.dataset.word; },
    keep_word: () => { ui.word = null; },
    hide_word: () => { const word = ui.word; change((s) => { const q = currentOf(s); (q.off ??= []).push(word); }); ui.word = null; },
    show_words: () => change((s) => { currentOf(s).off = []; }),
    focus: () => { ui.focus = !ui.focus; },
    settings: () => { ui.settings = true; },
    save_settings: (f) => { change((s) => { s.title = f.title.value.trim() || s.title; s.show_results = f.show.checked; s.qa = f.qa.checked; }); ui.settings = false; },
    ask_status: (el) => change((s) => { s.asks.find((a) => a.id === Number(el.dataset.id)).status = el.dataset.status; }),
    new_question: () => { ui.edit = { kind: 'choice', start: { prompt: '' }, prompt: '', options: '', allow: true, errors: {} }; focusField('prompt'); },
    edit: (el) => { const q = load().questions.find((x) => x.id === Number(el.dataset.id)); ui.edit = { id: q.id, kind: q.kind, start: { prompt: q.prompt }, prompt: q.prompt, options: q.options.map((o) => o.label).join('\n'), allow: q.allow_change, errors: {} }; focusField('prompt'); },
    editor_change: (f) => { Object.assign(ui.edit, { kind: f.kind.value, prompt: f.prompt.value, options: f.options?.value ?? ui.edit.options, allow: f.allow?.checked ?? ui.edit.allow }); if (Object.keys(ui.edit.errors).length) ui.edit.errors = checkQuestion(ui.edit).e; },
    save_question: (f, flash) => {
      acts.editor_change(f);
      const { e, prompt, labels } = checkQuestion(ui.edit);
      if (Object.keys(e).length) { ui.edit.errors = e; return; }
      const isNew = !ui.edit.id;
      change((s) => {
        const q = isNew ? { id: s.seq++, options: [], votes: {}, words: [], locked: false } : s.questions.find((x) => x.id === ui.edit.id);
        if (isNew || q.kind !== ui.edit.kind) Object.assign(q, { votes: {}, words: [], off: [], pool: undefined });
        // An option that is still there keeps its votes, wherever it moved to.
        q.options = labels.map((label) => ({ id: q.options.find((o) => o.label.toLowerCase() === label.toLowerCase())?.id ?? s.seq++, label }));
        if (ui.edit.kind === 'choice') q.votes = Object.fromEntries(Object.entries(q.votes).filter(([, id]) => q.options.some((o) => o.id === id)));
        Object.assign(q, { kind: ui.edit.kind, prompt, allow_change: ui.edit.allow });
        // The server keeps the question on screen; here the new one goes straight up, so a visitor sees people answer it.
        if (isNew) { s.questions.push(q); s.current = q.id; }
      });
      ui.edit = null;
      flash('info', isNew ? 'Question added.' : 'Question saved.');
    },
    ask_delete: () => { ui.edit.confirm = true; },
    delete_question: (_, flash) => { change((s) => { const i = s.questions.findIndex((q) => q.id === ui.edit.id); s.questions.splice(i, 1); if (!s.questions.some((q) => q.id === s.current)) s.current = (s.questions[i] ?? s.questions.at(-1))?.id; }); ui.edit = null; flash('info', 'Question deleted.'); },
    cancel: () => { ui.edit = null; ui.settings = false; },
    export: () => {
      const s = load();
      const rows = [['Question', 'Kind', 'Answer', 'Responses', 'Share']];
      s.questions.forEach((q) => { const r = results(q); if (r.kind === 'choice') r.options.forEach((o) => rows.push([q.prompt, 'choice', o.label, o.votes, `${o.percent}%`])); if (r.kind === 'scale') { r.levels.forEach((l) => rows.push([q.prompt, 'rating', l.value, l.votes, `${l.percent}%`])); rows.push([q.prompt, 'rating', 'average', r.average ?? '', '']); } if (r.kind === 'words') r.words.forEach((w) => rows.push([q.prompt, 'word cloud', w.text, w.count, ''])); });
      s.asks.forEach((a) => rows.push(['Audience Q&A', a.status, a.body, a.up, a.name ?? '']));
      // Quote every cell, and defuse values a spreadsheet would run as a formula, as the server does.
      const csv = rows.map((r) => r.map((c) => { let t = String(c); if (/^[=+\-@\t\r]/.test(t)) t = `'${t}`; return `"${t.replaceAll('"', '""')}"`; }).join(',')).join('\r\n') + '\r\n';
      const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(new Blob([csv], { type: 'text/csv' })), download: `livepoll-${s.code}.csv` });
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 5000);
    },
  };
  handle(root, ui, draw, acts);
  const key = (k) => { if (ui.edit || ui.settings) { if (k === 'Escape') { acts.cancel(); draw(); } return; } if (k === 'ArrowRight' || k === 'PageDown') change((s) => step(s, 1)); if (k === 'ArrowLeft' || k === 'PageUp') change((s) => step(s, -1)); };
  addEventListener('keydown', (e) => { if (!/INPUT|TEXTAREA/.test(e.target.tagName) || e.key === 'Escape') key(e.key); });
  subscribe((m) => {
    if (m.type === 'reaction') { const el = Object.assign(document.createElement('span'), { className: 'float', textContent: m.emoji }); el.style.left = `${8 + Math.random() * 84}%`; const layer = root.querySelector('#reactions'); layer.append(el); while (layer.children.length > 16) layer.firstChild.remove(); setTimeout(() => el.remove(), 3300); }
    if (m.type === 'ask-editor') { acts.new_question(); draw(); }
    if (m.type === 'key') key(m.key);
    if (m.type === 'deck' && m.fresh) { ui.edit = null; ui.settings = false; ui.reset = null; draw(); }
  });
}
export const openEditor = () => publish({ type: 'ask-editor' });
export const pressKey = (key) => publish({ type: 'key', key });
