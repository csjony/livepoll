// The hall: the big screen and a phone side by side, forty seats that light up as people answer.
import { SESSIONS, crowd, load, openEditor, pressKey, start, subscribe } from './room.js';

const $ = (id) => document.getElementById(id);
const seats = $('seats');
seats.innerHTML = Array.from({ length: 40 }, (_, i) => `<i style="--n:${i % 20};--s:${(((i * 37) % 11) - 5) / 60}"></i>`).join('');

// A seat's phone glows for a moment when that person's answer lands.
const answered = () => new Set(load().questions.flatMap((q) => (q.kind === 'words' ? q.words.map((w) => `${q.id}:${w.v}`) : Object.keys(q.votes).map((v) => `${q.id}:${v}`))));
let known = answered();
const look = () => {
  const now = answered();
  for (const k of now) {
    const m = !known.has(k) && /:c(\d+)$/.exec(k);
    const seat = m && seats.children[(Number(m[1]) * 17) % 40];
    if (seat) { seat.classList.add('lit'); setTimeout(() => seat.classList.remove('lit'), 1600); }
  }
  known = now;
};

const pick = $('session');
pick.innerHTML = Object.entries(SESSIONS).map(([k, s]) => `<option value="${k}">${s.name}</option>`).join('');
const sync = () => {
  const s = load();
  pick.value = s.key;
  const last = s.questions.at(-1);
  const end = !last || s.current === last.id;
  $('next').querySelector('span').textContent = end ? 'Back to the first question' : 'Put the next question on the screen';
};
subscribe((m) => {
  if (m.type === 'writing') document.body.classList.toggle('writing', m.on);
  if (m.type !== 'deck') return;
  if (m.fresh) known = answered();
  look();
  sync();
});
sync();

$('next').onclick = () => {
  const s = load();
  if (s.current === s.questions.at(-1)?.id) for (let i = 1; i < s.questions.length; i++) pressKey('ArrowLeft'); else pressKey('ArrowRight');
};
$('own').onclick = () => { openEditor(); setTimeout(() => { document.querySelector('.hall').scrollIntoView({ block: innerWidth > 820 ? 'nearest' : 'start' }); $('screen').focus(); }, 60); };
$('over').onclick = () => start(load().key);
pick.onchange = () => start(pick.value);
addEventListener('keydown', (e) => { if (/^Arrow(Left|Right)$/.test(e.key) && !e.target.closest('select')) pressKey(e.key); });

fetch('live.json').then((r) => (r.ok ? r.json() : null)).then((c) => { if (c?.url) for (const id of ['live-link', 'live-link-2']) $(id).href = c.url; }).catch(() => {});
crowd();
