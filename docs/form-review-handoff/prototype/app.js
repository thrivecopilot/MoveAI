import { analyze, poseAt, repAt, fraction, targetPose, NAMES } from './engine.js';
import { ISSUES, GOOD, LIMITS, POINTS, MOVES, plural } from './rules.js';
import { loadModel, track } from './pose.js';

const $ = s => document.querySelector(s), esc = s => String(s).replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`);
const vid = $('#vid'), over = $('#over'), stage = $('#stage'), find = $('#find'), line = $('#line'), sheet = $('#sheet');
const COL = { fix: '#d8232a', watch: '#f5c400', good: '#1f9d55' };
const plate = (level, hole) => `<i class="pl" style="--c:${COL[level]};--s:${{ fix: 42, watch: 32, good: 24 }[level]}px;${hole ? '--h:' + hole : ''}" aria-hidden="true"></i>`;
const layerName = n => ['Body', MOVES[S.move].guide, 'Video only'][n];
const ICON = { play: '<svg viewBox="0 0 24 24"><path d="M7 4v16l13-8z"/></svg>', pause: '<svg viewBox="0 0 24 24"><path d="M6 4h4v16H6zM14 4h4v16h-4z"/></svg>' };
const store = { get(k, d) { try { return JSON.parse(localStorage.getItem(k)) ?? d; } catch { return d; } }, set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); return true; } catch { return false; } } };

const S = { a: null, move: 'squat', name: '', sample: 0, lift: 'Front squat', layer: 1, rate: 1, focus: null, stop: null, zoom: true, sheet: 0, off: {}, ai: null, aiState: '', saved: false, view: 'review', load: '', seq: 0 };

/* ---------- drawing on the video ---------- */
const BONES = [['Shoulder', 'Hip'], ['Hip', 'Knee'], ['Knee', 'Ankle'], ['Heel', 'Toe'], ['Ankle', 'Heel'], ['Shoulder', 'Elbow'], ['Elbow', 'Wrist']];
const strike = () => ['jab', 'cross', 'kick', 'run'].includes(S.move);
function fit(cv, vw, vh) {
  const r = cv.getBoundingClientRect(), d = Math.min(devicePixelRatio || 1, 2), W = Math.round(r.width * d), H = Math.round(r.height * d);
  if (cv.width !== W || cv.height !== H) { cv.width = W; cv.height = H; }
  const c = cv.getContext('2d'), k = Math.min(r.width / vw, r.height / vh); c.setTransform(d, 0, 0, d, 0, 0); c.clearRect(0, 0, r.width, r.height);
  return { c, X: x => (r.width - vw * k) / 2 + x * k, Y: y => (r.height - vh * k) / 2 + y * k, k, w: r.width, h: r.height };
}
// Fills the screen like a reel and keeps the body in the clear area. "Full picture" shows the whole frame.
function frame() {
  const a = S.a, W = stage.clientWidth, H = stage.clientHeight, full = Math.min(W / a.w, H / a.h), open = S.sheet && innerWidth < 860, top = open ? 8 : 56, bot = open ? 56 : 168;
  let k = full, bx = a.w / 2, by = a.h / 2, mid = H / 2;
  if (S.zoom && a.frames.length) {
    if (!a.box) { const xs = [], ys = []; for (const f of a.frames) for (const n of NAMES) if (f.j[n].v > .4) { xs.push(f.j[n].x); ys.push(f.j[n].y); } xs.sort((p, q) => p - q); ys.sort((p, q) => p - q); const q = (l, v) => l[Math.floor((l.length - 1) * v)]; a.box = [q(xs, .004), q(ys, .004), q(xs, .996), q(ys, .996)]; }
    const [x0, y0, x1, y1] = a.box, bw = x1 - x0, bh = y1 - y0, body = Math.min(full * 3.2, W / (bw * 1.14), (H - top - bot) / (bh * 1.12)), cover = Math.max(W / a.w, H / a.h);
    k = cover * bw <= W * 1.04 && cover * bh <= H ? Math.max(cover, body) : Math.max(full, body); bx = (x0 + x1) / 2; by = (y0 + y1) / 2 - bh * .03; mid = top + (H - top - bot) / 2;
  }
  const place = (at, c, size, room) => size * k <= room ? (room - size * k) / 2 : Math.min(0, Math.max(room - size * k, at - c * k));
  const ox = place(W / 2, bx, a.w, W), oy = place(mid, by, a.h, H); vid.style.cssText = `width:${a.w * k}px;height:${a.h * k}px;left:${ox}px;top:${oy}px`; return { k, ox, oy };
}
function stroke(g, a, b, col, w, dash) { const { c, X, Y } = g; c.setLineDash(dash || []); c.lineCap = 'round'; c.strokeStyle = col; c.lineWidth = w; c.beginPath(); c.moveTo(X(a.x), Y(a.y)); c.lineTo(X(b.x), Y(b.y)); c.stroke(); c.setLineDash([]); }
function body(g, j, side, hot, col, both, hs = side) {
  const far = side === 'l' ? 'r' : 'l';
  if (both) for (const k of ['Shoulder', 'Hip']) if (Math.min(j['l' + k].v, j['r' + k].v) > .3) stroke(g, j['l' + k], j['r' + k], '#ffffff8c', 2);
  for (const [s, al] of [[far, both ? .55 : .25], [side, 1]]) for (const [a, b] of BONES) {
    const p = j[s + a], q = j[s + b]; if (Math.min(p.v, q.v) < .4) continue;
    const on = hot && s === hs && hot.includes(a.toLowerCase()) && hot.includes(b.toLowerCase());
    if (al === 1 || on) stroke(g, p, q, '#00000059', on ? 9 : 5);
    stroke(g, p, q, on ? col : `rgba(255,255,255,${al})`, on ? 6 : al === 1 ? 3 : 2);
  }
  const { c, X, Y } = g;
  for (const s of both ? [side, far] : [side]) for (const n of ['Shoulder', 'Hip', 'Knee', 'Ankle']) { const p = j[s + n]; if (p.v < .4) continue; c.beginPath(); c.arc(X(p.x), Y(p.y), 3.5, 0, 7); c.fillStyle = s === side ? '#fff' : '#ffffffa6'; c.fill(); }
}
function chip(g, x, y, text, col, ink) {
  const { c } = g; c.font = '600 14px Barlow,sans-serif'; const w = c.measureText(text).width + 14; x = Math.max(4, Math.min(g.w - w - 4, x)); y = Math.max(52, Math.min(g.h - 64, y));
  c.fillStyle = col; c.beginPath(); c.roundRect ? c.roundRect(x, y - 13, w, 26, 6) : c.rect(x, y - 13, w, 26); c.fill(); c.fillStyle = ink; c.textBaseline = 'middle'; c.fillText(text, x + 7, y + 1);
}
function paint() {
  const a = S.a; if (!a || !vid.videoWidth) return;
  const g = fit(over, a.w, a.h), v = frame(), t = vid.currentTime, p = poseAt(a.frames, t), r = repAt(a, t);
  Object.assign(g, { k: v.k, X: x => v.ox + x * v.k, Y: y => v.oy + y * v.k }); let now = '';
  const gap = strike() ? .06 : .12, M = MOVES[S.move], sq = S.move === 'squat';
  if (r) now = `${cap(M.unit)} ${r.n} of ${a.reps.length} · ${M.phase[t < r.tb - gap ? 0 : t > r.tb + gap ? 2 : 1]}`;
  $('#now').textContent = now || `${a.reps.length} ${plural(S.move, a.reps.length)}`;
  if (p && S.layer < 2) {
    const m = a.m?.[p.i], j = p.j, f = S.focus, side = a.side;
    if (S.layer === 1 && !sq) path(g, a, t);
    if (S.layer === 1 && r && sq && a.view === 'side') {
      const q = targetPose(j, { ...m, over: a.m[r.b].over / a.m[r.b].thigh * m.thigh }, a.frames.length ? fraction(a, p.a, r) * (1 - p.k) + fraction(a, p.b, r) * p.k : 0, side, a.dir);
      for (const [u, v] of [['ankle', 'knee'], ['knee', 'hip'], ['hip', 'shoulder']]) { stroke(g, q[u], q[v], '#f5c400', 3, [1, 7]); }
    }
    body(g, j, side, f && ISSUES[f.id].part, f && COL[f.level], sq ? a.view === 'front' : strike(), f?.side);
    if (S.move === 'jab' && r && t > r.tb - .5 && t < r.tb + .5) guard(g, a, j, t, r);
    if (sq && a.view !== 'front' && r && Math.abs(t - r.tb) < .35) {
      const K = j[side + 'Knee'], H = j[side + 'Hip'], x0 = Math.min(K.x, H.x) - m.thigh * .5, x1 = Math.max(K.x, H.x) + m.thigh * .5;
      stroke(g, { x: x0, y: K.y }, { x: x1, y: K.y }, '#fff', 2, [5, 6]);
      const ab = (K.y - H.y) / m.thigh, ok = ab <= LIMITS.depthGood + (a.view === 'side' ? 0 : .1);
      chip(g, g.X(a.dir < 0 ? x1 : x0) - (a.dir < 0 ? 0 : 120), g.Y(K.y), ok ? 'Depth good' : 'Hip is high', ok ? COL.good : COL.watch, ok ? '#fff' : '#141518');
    }
    if (r && f && ['hips', 'lean', 'dl_hips', 'dl_back', 'st_lean'].includes(f.id)) { const s = j[side + 'Shoulder'], h = j[side + 'Hip'], L = Math.atan2((s.x - h.x) * a.dir, h.y - s.y) * 57.3; chip(g, g.X((s.x + h.x) / 2) + (a.dir < 0 ? 26 : -100), g.Y((s.y + h.y) / 2), `Torso ${Math.round(L)}°`, '#0c0d0fcc', '#fff'); }
  }
  timeline();
}

// The path of the bar, hand or foot over the last moments.
function path(g, a, t) {
  const back = strike() ? .5 : 1.4, f = a.frames, pts = []; for (let i = 0; i < f.length && f[i].t <= t; i++) if (f[i].t > t - back) pts.push([f[i].j[a.trail], f[i].t]);
  const p = poseAt(f, t); if (p) pts.push([p.j[a.trail], t]);
  for (let i = 1; i < pts.length; i++) { const k = 1 - (t - pts[i][1]) / back; stroke(g, pts[i - 1][0], pts[i][0], `rgba(245,196,0,${(.15 + .85 * k).toFixed(2)})`, 1 + 3 * k); }
}
// A line at the chin shows where the rear hand belongs.
function guard(g, a, j, t, r) {
  const y = j.nose.y + .18 * a.sc, x = j.nose.x, w = a.sc * .42; stroke(g, { x: x - w, y }, { x: x + w, y }, '#fff', 2, [5, 6]);
  if (!S.focus && Math.abs(t - r.tb) < .15) { const low = live(r).some(q => q.id === 'st_guard'); chip(g, g.X(a.dir > 0 ? x - w : x + w) - (a.dir > 0 ? 110 : 0), g.Y(y), low ? 'Guard is low' : 'Guard is good', low ? COL.watch : COL.good, low ? '#141518' : '#fff'); }
}

$('#zoom').onclick = () => { S.zoom = !S.zoom; $('#zoom').ariaLabel = S.zoom ? 'Show the full picture' : 'Fill the screen'; toast(S.zoom ? 'Fill the screen' : 'Full picture'); paint(); };
let tt; function toast(m) { const t = $('#toast'); t.textContent = m; t.classList.add('on'); clearTimeout(tt); tt = setTimeout(() => t.classList.remove('on'), 1100); }

/* ---------- timeline: the main signal through the set ---------- */
function timeline() {
  const a = S.a, cv = line.firstElementChild, R = cv.getBoundingClientRect(); if (!a || !R.width) return;
  const g = fit(cv, R.width, R.height), c = g.c, d = vid.duration || 1, W = R.width, top = 8, bot = R.height - 8, now = 6 + vid.currentTime / d * (W - 12);
  const X = t => 6 + t / d * (W - 12), lo = Math.min(...(a.height?.length ? a.height : [0])), hi = a.stand || 1, Y = v => top + (hi - v) / Math.max(.2, hi - lo) * (bot - top);
  if (a.height) {
    const p = new Path2D(); a.frames.forEach((f, i) => p.lineTo(X(f.t), Y(Math.min(hi * 1.03, a.height[i])))); c.lineJoin = 'round'; c.lineWidth = 2;
    c.strokeStyle = '#ffffff66'; c.stroke(p); c.save(); c.beginPath(); c.rect(0, 0, now, R.height); c.clip(); c.strokeStyle = '#fff'; c.stroke(p); c.restore();
    for (const r of a.reps) { const l = levelOf(r); if (l === 'good') continue; c.beginPath(); c.arc(X(r.tb), Y(a.height[r.b]), l === 'fix' ? 5 : 4, 0, 7); c.fillStyle = l === 'fix' ? '#ff4a4f' : COL[l]; c.fill(); }
  }
  c.fillStyle = '#fff'; c.beginPath(); c.roundRect ? c.roundRect(now - 1.5, 0, 3, R.height, 1.5) : c.rect(now - 1.5, 0, 3, R.height); c.fill();
  line.setAttribute('aria-valuemax', d.toFixed(1)); line.setAttribute('aria-valuenow', vid.currentTime.toFixed(1)); line.setAttribute('aria-valuetext', `${vid.currentTime.toFixed(1)} seconds`);
}
const live = r => r.issues.filter(x => !S.off[x.id]);
const levelOf = r => live(r).some(x => x.level === 'fix') ? 'fix' : live(r).length ? 'watch' : 'good';

/* ---------- playback ---------- */
let want = null;
function seek(t) { want = Math.max(0, Math.min((vid.duration || 0) - .02, t)); if (!vid.seeking) { const w = want; want = null; vid.currentTime = w; } }
vid.addEventListener('seeked', () => { if (want != null) seek(want); paint(); state(); });
function setFocus(f) { S.focus = f; caption(); }
// Two lines on the video: what to fix, and the cue.
function caption() {
  if (!S.a) return; const f = S.focus || kept()[0], none = !S.a.reps.length; $('#ct').textContent = none ? `No ${MOVES[S.move].unit} found` : f ? ISSUES[f.id].title : 'No faults found'; $('#cc').textContent = none ? 'Open for the film check' : f ? `“${ISSUES[f.id].cue}”` : 'Every check is in range';
  $('#cd').style.background = none ? '#fff' : f ? (f.level === 'fix' ? '#ff4a4f' : COL.watch) : '#3ccf7c';
}
function play(rate) { vid.playbackRate = rate || S.rate; vid.play().catch(() => {}); }
function toggle() { if (vid.paused) { S.stop = null; setFocus(null); if (vid.ended || vid.currentTime > vid.duration - .1) vid.currentTime = 0; play(); } else { S.stop = null; vid.pause(); } }
function show(x) { // plays into the fault in slow motion, then holds on it
  setFocus(x); S.stop = x.t; vid.pause(); vid.currentTime = Math.max(0, x.t - (strike() ? .5 : .9)); play(strike() ? .25 : .5); if (S.layer === 2) setLayer(0); setSheet(1);
}
function tick() { if (!vid.paused) { if (S.stop != null && vid.currentTime >= S.stop) { const t = S.stop; S.stop = null; vid.pause(); seek(t); } paint(); requestAnimationFrame(tick); } }
vid.addEventListener('play', () => { state(); requestAnimationFrame(tick); }); vid.addEventListener('pause', () => { state(); paint(); }); vid.addEventListener('ended', state);
vid.addEventListener('loadeddata', paint);
function state() { const p = vid.paused; $('#play').innerHTML = p ? ICON.play : ICON.pause; $('#play').ariaLabel = $('#big').ariaLabel = p ? 'Play' : 'Pause'; $('#big').classList.toggle('on', !p || vid.currentTime > .05); stage.classList.toggle('paused', p); }
$('#play').onclick = toggle;
{ // Tap to play or pause. Swipe up for details, down to close them.
  const b = $('#big'); let y0, x0, moved; b.onpointerdown = e => { y0 = e.clientY; x0 = e.clientX; moved = false; b.setPointerCapture(e.pointerId); };
  b.onpointermove = e => { if (y0 == null || moved) return; const d = e.clientY - y0; if (Math.abs(d) > 44 && Math.abs(d) > Math.abs(e.clientX - x0)) { moved = true; setSheet(d < 0 ? Math.min(2, S.sheet + 1) : 0); } };
  b.onpointerup = b.onpointercancel = () => y0 = null; b.onclick = () => { if (!moved) toggle(); moved = false; };
}
const step = d => { vid.pause(); S.stop = null; seek(vid.currentTime + d / 30); }; $('#back').onclick = () => step(-1); $('#fwd').onclick = () => step(1);
$('#rate').onclick = () => { S.rate = { 1: .5, .5: .25, .25: 1 }[S.rate]; vid.playbackRate = S.rate; $('#rate').textContent = { 1: '1×', .5: '½×', .25: '¼×' }[S.rate]; };
function setLayer(n) { S.layer = n; $('#layer').ariaLabel = 'Overlay: ' + layerName(n); paint(); } $('#layer').onclick = () => { setLayer(S.move === 'squat' && S.a?.view !== 'side' && !S.layer ? 2 : (S.layer + 1) % 3); toast(layerName(S.layer)); };
let held = false; const scrub = e => { const r = line.getBoundingClientRect(); seek((e.clientX - r.left - 6) / (r.width - 12) * vid.duration); };
let from;
line.onpointerdown = e => { held = true; from = e.clientX; line.setPointerCapture(e.pointerId); vid.pause(); S.stop = null; setFocus(null); stage.classList.add('scrub'); scrub(e); }; line.onpointermove = e => held && scrub(e);
line.onpointerup = line.onpointercancel = e => { // a tap near a dot plays that rep
  if (held && Math.abs(e.clientX - from) < 5) { const R = line.getBoundingClientRect(), r = S.a.reps.find(r => Math.abs(R.left + 6 + r.tb / vid.duration * (R.width - 12) - e.clientX) < 13); if (r) goRep(r.n); }
  held = false; stage.classList.remove('scrub');
};
line.onkeydown = e => { const d = { ArrowLeft: -.1, ArrowRight: .1, PageDown: -1, PageUp: 1 }[e.key]; if (d) { e.preventDefault(); vid.pause(); seek(vid.currentTime + d); } };

/* ---------- details sheet: closed, half, full ---------- */
function setSheet(n) { S.sheet = n; $('#review').dataset.sheet = n; $('#more').setAttribute('aria-expanded', n > 0); if (innerWidth < 860) $('#panel').inert = !n; }
{ const g = $('#grip'), P = $('#panel'), R = $('#review'); let y0, h0, moved; g.onpointerdown = e => { y0 = e.clientY; h0 = P.offsetHeight; moved = false; g.setPointerCapture(e.pointerId); };
  g.onpointermove = e => { if (y0 == null) return; const d = y0 - e.clientY; if (Math.abs(d) > 4) moved = true; if (moved) { R.classList.add('drag'); R.style.setProperty('--sh', Math.max(0, Math.min(R.clientHeight * .92, h0 + d)) + 'px'); } };
  g.onpointerup = g.onpointercancel = () => { if (y0 == null) return; y0 = null; R.classList.remove('drag'); if (moved) { const k = P.offsetHeight / R.clientHeight; R.style.removeProperty('--sh'); setSheet(k < .35 ? 0 : k < .74 ? 1 : 2); } }; g.onclick = () => { if (!moved) setSheet(S.sheet === 1 ? 2 : 1); }; }
$('#more').onclick = $('#score').onclick = () => setSheet(S.sheet ? 0 : 1); $('#shut').onclick = () => setSheet(0);
addEventListener('keydown', e => { if (e.key === 'Escape' && !sheet.open) setSheet(0); });
new ResizeObserver(() => paint()).observe(stage);

/* ---------- findings ---------- */
const cap = s => s[0].toUpperCase() + s.slice(1), list = n => n.length > 1 ? n.slice(0, -1).join(', ') + ' and ' + n[n.length - 1] : n[0];
const kept = () => S.a.findings.filter(f => !S.off[f.id]);
function score() { const a = S.a; if (!a.reps.length) return null; return Math.round(a.reps.reduce((s, r) => s + Math.max(0, 100 - live(r).reduce((q, x) => q + POINTS[x.level], 0)), 0) / a.reps.length); }
const where = (h, n) => h.length === n && n > 1 ? `every ${MOVES[S.move].unit}` : h.length > 5 ? `${h.length} of ${n} ${plural(S.move, n)}` : `${plural(S.move, h.length)} ${list(h)}`;
function headline() {
  const k = kept(), n = S.a.reps.length, u = MOVES[S.move].unit, all = `${n} ${plural(S.move, n)}${S.a.cadence ? ` at ${Math.round(S.a.cadence)} a minute` : ''}`;
  if (!k.length) return ['No faults found', `${all}. Every check is in range.`];
  const f = k[0], h = f.hits.map(x => x.rep);
  return [f.level === 'fix' ? `Fix this first: ${ISSUES[f.id].title.toLowerCase()}` : `Good set. One thing to refine: ${ISSUES[f.id].title.toLowerCase()}`, `${all}. It shows on ${where(h, n)}.`];
}
const CHEV = '<svg class="chev" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 9l6 6 6-6"/></svg>';
const isSample = () => S.sample != null;
function title() { const v = S.view === 'progress'; $('#menu').inert = v; $('#menu svg').style.display = v ? 'none' : ''; if (v) { $('#ttl').textContent = 'Progress'; $('#sub').textContent = ''; return; } $('#ttl').textContent = MOVES[S.move].name; $('#sub').textContent = isSample() ? 'Sample clip' : S.lift === MOVES[S.move].name ? 'Your video' : S.lift; }
function render() {
  const a = S.a, M = MOVES[S.move]; title();
  $('#score').innerHTML = a.reps.length ? `<svg viewBox="0 0 44 44"><circle cx="22" cy="22" r="19" stroke="#ffffff40"/><circle cx="22" cy="22" r="19" pathLength="100" stroke-dasharray="${score()} 100" transform="rotate(-90 22 22)"/></svg><b>${score()}</b>` : ''; $('#score').ariaLabel = `Score ${score()} of 100. Open details`; $('#score').hidden = !a.reps.length; caption();
  const fold = (id, name, note, inner, open) => `<details class="fold" id="${id}"${open ? ' open' : ''}><summary><b>${name}</b><span>${note}</span>${CHEV}</summary><div>${inner}</div></details>`, bad = a.quality.filter(q => !q.ok), check = o => fold('film', 'Film check', bad.length ? `${bad.length} to improve` : 'All good', film(a), o);
  if (!a.reps.length) { find.innerHTML = `<div class="sum"><h2>No ${M.unit} found</h2><p>Fix the points below, then film again.</p></div>` + check(true) + `<div class="sec"><button class="btn b" data-do="new">Choose another video</button></div>`; return; }
  const [h, p] = headline(), top = kept()[0];
  find.innerHTML = `<div class="sum"><h2>${h}</h2><p>${p}</p></div>` +
    (isSample() && M.samples.length > 1 ? `<div class="seg mini" role="group" aria-label="Sample clip">${M.samples.map((q, i) => `<button data-do="sample" data-i="${i}" aria-pressed="${i === S.sample}">${q[1]}</button>`).join('')}</div>` : '') +
    a.findings.map(f => card(f, f === top)).join('') +
    (isSample() ? '' : `<div class="sec"><h3>Save this set</h3><div class="two"><label class="fld">${M.group === 'Lifting' ? 'Weight on the bar' : 'Note'}<input id="load" autocomplete="off" placeholder="${M.group === 'Lifting' ? '135 lb' : M.group === 'Running' ? '5 miles' : 'Heavy bag'}" value="${esc(S.load)}"></label><label class="fld">Type<select id="lift">${M.variants.map(l => `<option${l === S.lift ? ' selected' : ''}>${l}</option>`).join('')}</select></label></div><button class="btn b" data-do="save" ${S.saved ? 'disabled' : ''}>${S.saved ? 'Saved to Progress' : 'Save to Progress'}</button></div>`) +
    (a.good.length ? fold('good', 'What you do well', a.good.length, `<ul class="ok">${a.good.map(id => `<li>${plate('good')}<b>${GOOD[id][0]}</b><p>${GOOD[id][1]}</p></li>`).join('')}</ul>`) : '') +
    fold('each', `Every ${M.unit}`, a.reps.length, table(a)) + check() + fold('claude', 'Ask Claude', S.ai ? 'Ready' : 'Second opinion', '<div class="ai" id="ai"></div>', !!S.ai || !!S.aiState) + (M.limit ? fold('limit', 'What this cannot see', '', `<p>${M.limit}</p>`) : '');
  ai();
}
function card(f, open) {
  const I = ISSUES[f.id], w = f.worst, u = MOVES[S.move].unit, hits = [w, ...f.hits.filter(x => x !== w)].slice(0, 5);
  if (S.off[f.id]) return `<div class="fold off"><b>${I.title}</b><span>Removed</span><button class="link" data-do="keep" data-id="${f.id}">Undo</button></div>`;
  return `<details class="fold iss" name="fault"${open ? ' open' : ''}><summary>${plate(f.level)}<b>${I.title}</b><span>${f.hits.length} of ${S.a.reps.length}</span>${CHEV}</summary><div>
  <p class="cue">“${I.cue}”</p><p>${I.why}</p>
  <dl class="cmp"><dt>You, ${u} ${w.rep}</dt><dd>${cap(w.value)}</dd><dt>Target</dt><dd>${cap(w.target)}</dd></dl>
  <div class="row">${hits.map((x, i) => `<button class="btn ${i ? 'q' : ''}" data-do="show" data-id="${f.id}" data-r="${x.rep}" aria-label="Watch ${u} ${x.rep}">${i ? x.rep : `Watch ${u} ${x.rep}`}</button>`).join('')}</div>
  <details class="in"><summary>Drills${CHEV}</summary><ul class="dr">${I.drills.map(d => `<li><b>${d[0]}</b>${d[1]}</li>`).join('')}</ul></details>
  <button class="link quiet" data-do="drop" data-id="${f.id}">This is wrong</button></div></details>`;
}
function table(a) {
  const s = S.move === 'squat' ? a.view !== 'front' : S.move !== 'bench' && S.move !== 'kick', lift = MOVES[S.move].group === 'Lifting', rows = a.reps.length > 12 ? a.reps.filter(r => live(r).length).slice(0, 12) : a.reps, P = MOVES[S.move].phase;
  return `<ul class="hist">${rows.map(r => `<li><span class="s">${r.n}</span><span><b>${levelOf(r) === 'good' ? 'Clean' : live(r).map(x => ISSUES[x.id].title).join('. ')}</b><br><span class="meta">${s ? `Torso ${Math.round(r.lean)}°. ` : ''}${lift ? `${cap(P[0])} ${r.down.toFixed(1)} s. ${cap(P[2])} ${r.up.toFixed(1)} s.` : ''}</span></span><button class="link" data-do="rep" data-r="${r.n}">View</button></li>`).join('')}</ul>`;
}
const film = a => `<ul class="ok">${a.quality.map(q => `<li>${plate(q.ok ? 'good' : 'watch').replace('32px', '24px')}<b>${q.k}</b><p>${esc(q.msg)}${q.ok ? '' : ' ' + esc(q.fix)}</p></li>`).join('')}</ul>`;

/* ---------- Claude review (optional) ---------- */
let sampler, imagesOk = false;
(async () => { try { sampler = await window.claude?.use?.('sample'); imagesOk = !!(sampler && (await sampler.limits()).images); } catch { sampler = null; } if (S.a) ai(); })();
function ai() {
  const el = $('#ai'); if (!el) return; $('#claude').hidden = !sampler; if (!sampler) return;
  const r = S.ai;
  el.innerHTML = (r ? `<p><b>${esc(r.summary)}</b></p>${(r.points || []).map(p => `<p>${esc(p)}</p>`).join('')}<p style="margin-top:12px"><b>Next set:</b> ${esc(r.next || '')}</p>` :
    `<p>${imagesOk ? 'This sends up to 4 still pictures and the measurements to Claude.' : 'This sends the measurements to Claude.'} The video stays here.</p><div class="row" style="margin-top:12px"><button class="btn" data-do="ask" ${S.aiState === 'busy' ? 'disabled' : ''}>${S.aiState === 'busy' ? 'Claude is looking at your set…' : 'Ask Claude'}</button></div>${S.aiState && S.aiState !== 'busy' ? `<p class="err" role="alert">${esc(S.aiState)}</p>` : ''}`);
}
async function still(t) {
  await new Promise((ok, no) => { const k = setTimeout(no, 3000); vid.addEventListener('seeked', () => { clearTimeout(k); ok(); }, { once: true }); vid.currentTime = t + .001; });
  const k = Math.min(1, 720 / Math.max(vid.videoWidth, vid.videoHeight)), c = Object.assign(document.createElement('canvas'), { width: vid.videoWidth * k, height: vid.videoHeight * k });
  c.getContext('2d').drawImage(vid, 0, 0, c.width, c.height); return new Promise(r => c.toBlob(r, 'image/jpeg', .82));
}
async function ask() {
  const id = S.seq, a = S.a; S.aiState = 'busy'; ai(); vid.pause(); setFocus(null);
  try {
    const at = [...new Set([a.reps[0].t0, ...kept().slice(0, 2).map(f => f.worst.t), a.reps[a.reps.length - 1].tb].map(t => +t.toFixed(2)))].slice(0, 4), images = [];
    if (imagesOk) for (const t of at) images.push(await still(t));
    const data = { movement: MOVES[S.move].name, type: S.lift, view: a.view, cadence: a.cadence && Math.round(a.cadence), reps: S.move !== 'squat' ? a.reps.slice(0, 20).map(r => ({ n: r.n, second: +r.tb.toFixed(2), torsoLean: Math.round(r.lean), faults: r.issues.map(x => `${ISSUES[x.id].title} (${x.level}): ${x.value}, target ${x.target}`) })) : a.reps.map(r => ({ rep: r.n, hipAboveKneeShareOfThigh: +r.above.toFixed(2), torsoLeanAtBottom: Math.round(r.lean), targetLean: a.view === 'side' ? Math.round(r.target) : null, torsoTipsForwardOnWayUp: Math.round(r.tip), secondsDown: +r.down.toFixed(1), secondsUp: +r.up.toFixed(1), faults: r.issues.map(x => x.id + ':' + x.level) })), film: a.quality.filter(q => !q.ok).map(q => q.msg) };
    const v = await sampler.json(`You are a ${{ Lifting: 'strength', 'Muay Thai': 'Muay Thai', Running: 'running' }[MOVES[S.move].group]} coach. Review one set: ${MOVES[S.move].name}.\n${images.length ? `The pictures are stills at ${at.join(', ')} seconds, in order: the start of the first ${MOVES[S.move].unit}, the worst moments, and the key moment of the last one.` : 'You have no pictures.'}\nMeasurements from a pose model (they can be wrong; the pictures win if they disagree):\n${JSON.stringify(data)}\nWrite for the lifter. Use short sentences, active voice and one idea in each sentence. Do not diagnose injuries. Say what you cannot see. If you disagree with a measured fault, say so.\nReturn JSON only: {"summary": one sentence, "points": 2 to 4 strings of at most 30 words, "next": one instruction for the next set}`, images.length ? { images } : {});
    if (id !== S.seq) return; S.ai = v; S.aiState = '';
  } catch (e) { if (id !== S.seq) return; S.aiState = e?.code === 'rate_limited' ? 'Claude is busy. Wait a minute, then try again.' : e?.code === 'not_granted' ? 'Claude is not allowed on this page. Allow it, then try again.' : 'Claude could not review this set. Try again.'; }
  ai();
}

find.onclick = e => {
  const b = e.target.closest('[data-do]'); if (!b) return; const { do: d, id, r } = b.dataset, a = S.a;
  if (d === 'new') openAdd();
  if (d === 'sample') sample(S.move, +b.dataset.i);
  if (d === 'show') show(a.findings.find(f => f.id === id).hits.find(x => x.rep === +r));
  if (d === 'rep') goRep(+r);
  if (d === 'drop' || d === 'keep') { S.off[id] = d === 'drop'; if (S.focus?.id === id) setFocus(null); const y = find.scrollTop; render(); find.scrollTop = y; paint(); }
  if (d === 'ask') ask();
  if (d === 'save') save();
};
find.oninput = e => { if (e.target.id === 'load') S.load = e.target.value; if (e.target.id === 'lift') S.lift = e.target.value; };
function goRep(n) { const r = S.a.reps[n - 1]; setFocus(null); S.stop = r.t1; vid.pause(); vid.currentTime = r.t0; play(); }

/* ---------- new video ---------- */
const FIG = {
  squat: ['M30 94h24M42 92l-14-32 40-4-22-32', 50, 10, 36, 26, 17], deadlift: ['M32 94h24M46 92l-4-26 26-14-32-20M36 34l0 38', 28, 22, 36, 77, 15], bench: ['M4 74h58M12 74v18M56 74v18M24 63l36 0 20-8 8 37h-12M30 60v-34', 12, 60, 30, 22, 15],
  jab: ['M54 28l4 32M57 60l-18 14-4 20h-9M57 60l16 14 8 20h-9M53 32l-22 0-24-2M54 32l-6 14-6-18', 46, 14], cross: ['M52 28l6 32M57 60l-18 14-4 20h-9M57 60l18 16 12 18h-7M54 30l-24-2-26 0M52 34l-10 8-2-16', 44, 15],
  kick: ['M62 30l-6 28M57 58l6 18 0 18h-10M57 58l-24-10-28-4M63 34l16 12 8 12M61 34l-12 8-4-14', 64, 17], run: ['M46 28l6 28M52 56l-20 8-3 26h-9M52 56l12 18 20-2 4-7M47 32l-12 14-13-6M47 32l14 10 8 14', 43, 14]
};
const fig = (m, tint = 'currentColor', dot = 'var(--red)') => { const f = FIG[m]; return `<path d="${f[0]}" fill="none" stroke="${tint}" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/>${f[5] ? `<circle cx="${f[3]}" cy="${f[4]}" r="${f[5]}" fill="${dot}"/><circle cx="${f[3]}" cy="${f[4]}" r="${f[5] * .28}" fill="#fff"/>` : ''}<circle cx="${f[1]}" cy="${f[2]}" r="9" fill="${tint}"/>`; };
const TIPS = { Lifting: ['Put the phone square to your side, on a stand.', 'Keep your head and feet in the picture.', 'Film 1 to 8 reps. Stop after the last one is complete.'], 'Muay Thai': ['Film from the side. Your chest can turn a little to the camera.', 'Keep the full punch or kick in the picture.', 'Repeat one technique 3 to 10 times. Return to your stance each time.'], Running: ['Film from the side. A treadmill works best.', 'Keep your full body in the picture.', 'Film 10 to 20 seconds at a steady pace.'] };
const GUIDE = m => `<svg class="pic" viewBox="0 0 400 190" role="img" aria-label="Film from the side, with the phone at hip height, three metres away" style="stroke-width:0"><rect y="158" width="400" height="32" fill="#0c0d0f"/><path d="M62 108L262 20v136z" fill="#fff" opacity=".13"/><g transform="translate(248 28) scale(1.36)">${fig(m, '#fff', '#d8232a')}</g><rect x="48" y="84" width="17" height="46" rx="4" fill="#f5c400"/><path d="M56 130v28M44 158l12-22 12 22" stroke="#fff" stroke-width="4" fill="none"/><path d="M76 171h190" stroke="#fff" stroke-width="2.5" stroke-dasharray="3 6"/><text x="172" y="186" text-anchor="middle" fill="#fff" font-family="Barlow,sans-serif" font-size="14" font-weight="600">3 m, or 10 ft</text><text x="16" y="70" fill="#fff" font-family="Barlow,sans-serif" font-size="14" font-weight="600">Hip height</text></svg>`;
let draft = { move: 'squat', lift: 'Front squat' };
function openAdd(err, move) {
  loadModel().catch(() => {}); if (move) draft = { move, lift: MOVES[move].variants[0] }; else if (!sheet.open) draft = { move: S.move, lift: S.lift };
  const M = MOVES[draft.move];
  $('#sheetIn').innerHTML = `<header><h2 id="sh">Film your ${M.name.toLowerCase()}</h2><button class="link" data-x>Close</button></header>${err ? `<p class="err" role="alert">${esc(err)}</p>` : ''}
  <div class="pills" role="group" aria-label="Movement">${Object.entries(MOVES).map(([k, v]) => `<button data-m="${k}" aria-pressed="${k === draft.move}">${v.name}</button>`).join('')}</div>
  ${M.variants.length > 1 ? `<div class="seg" role="group" aria-label="Type">${M.variants.map(l => `<button data-l="${l}" aria-pressed="${l === draft.lift}">${l.replace(' squat', '')}</button>`).join('')}</div>` : ''}${GUIDE(draft.move)}
  <ul class="tips">${TIPS[M.group].map(t => `<li>${t}</li>`).join('')}</ul>${M.samples.length ? '' : '<p class="note" style="margin:0 -16px 14px">I have no test clip for this movement yet. Expect some wrong calls.</p>'}
  <div class="stack2"><button class="btn b" data-pick>Choose a video</button><button class="btn q" data-shoot>Record now</button></div><p class="meta" style="margin-top:12px">The video stays on this device.</p>`;
  if (!sheet.open) sheet.showModal();
  $('.pills [aria-pressed=true]').scrollIntoView({ inline: 'center', block: 'nearest' });
}
// The movement menu, by sport.
function openMenu() {
  vid.pause(); const log = store.get(KEY, []), groups = [...new Set(Object.values(MOVES).map(m => m.group))];
  $('#sheetIn').innerHTML = `<header><h2 id="sh">Movements</h2><button class="link" data-x>Close</button></header>` + groups.map(g => `<h3 class="gr">${g}</h3><div class="moves">${Object.entries(MOVES).filter(([, m]) => m.group === g).map(([k, m]) => { const last = log.filter(x => (x.move || 'squat') === k).pop(); return `<button data-move="${k}" ${k === S.move ? 'aria-current="true"' : ''}><svg viewBox="-4 0 108 100" style="stroke-width:0">${fig(k)}</svg><b>${m.name}</b><span>${last ? `Last score ${last.score}` : m.samples.length ? `${m.samples.length} sample ${m.samples.length > 1 ? 'clips' : 'clip'}` : 'Add a video'}</span></button>`; }).join('')}</div>`).join('');
  if (!sheet.open) sheet.showModal();
}
$('#menu').onclick = openMenu;
let job;
$('#sheetIn').onclick = e => { const b = e.target.closest('button'); if (!b) return; if ('x' in b.dataset) { job?.abort(); sheet.close(); } if (b.dataset.l) { draft.lift = b.dataset.l; document.querySelectorAll('#sheetIn .seg button').forEach(q => q.setAttribute('aria-pressed', q === b)); }
  if (b.dataset.m) openAdd('', b.dataset.m);
  if (b.dataset.move) { const k = b.dataset.move; if (MOVES[k].samples.length) { sheet.close(); sample(k, 0); } else openAdd('', k); } if ('pick' in b.dataset) $('#pick').click(); if ('shoot' in b.dataset) $('#shoot').click(); };
sheet.addEventListener('cancel', () => job?.abort());
$('#pick').onchange = $('#shoot').onchange = e => { const f = e.target.files[0]; e.target.value = ''; if (f) take(f); };
addEventListener('dragover', e => e.preventDefault()); addEventListener('drop', e => { e.preventDefault(); const f = [...(e.dataTransfer?.files || [])].find(f => f.type.startsWith('video/')); if (f) take(f); });
$('#add').onclick = () => { vid.pause(); openAdd(); };

const MAX = 45;
async function take(file) {
  job?.abort(); const ctl = job = new AbortController(), url = URL.createObjectURL(file); vid.pause(); if (!sheet.open) sheet.showModal();
  $('#sheetIn').innerHTML = `<header><h2 id="sh">Reading your set</h2><button class="link" data-x>Stop</button></header><div id="live"><video muted playsinline preload="auto"></video><canvas></canvas></div><div id="trim"></div><p id="msg" role="status" style="margin-bottom:8px">Opening the video</p><progress max="1" value="0" aria-label="Progress"></progress>`;
  const v = $('#live video'), c = $('#live canvas'), msg = $('#msg'), bar = $('#sheetIn progress');
  let kept = false;
  try {
    await new Promise((ok, no) => { const t = setTimeout(() => no(new Error('open')), 20000); v.onloadeddata = () => { clearTimeout(t); ok(); }; v.onerror = () => { clearTimeout(t); no(new Error('open')); }; v.src = url; v.load(); v.play().then(() => v.pause()).catch(() => {}); });
    let from = 0, to = v.duration;
    if (!isFinite(to)) throw new Error('open');
    if (to > MAX) from = await trim(v, ctl.signal), to = from + MAX;
    msg.textContent = 'Loading the pose model'; bar.value = 0;
    await loadModel(n => { bar.value = n / 9398198 * .95; msg.textContent = `Loading the pose model: ${(n / 1e6).toFixed(1)} of 9.4 MB. This happens once.`; });
    if (ctl.signal.aborted) return;
    msg.textContent = 'Starting the pose model'; await new Promise(r => setTimeout(r, 30));
    const raw = await track(v, { from, to, fps: MOVES[draft.move].fps, signal: ctl.signal, onFrame(f, k) {
      bar.value = k; msg.textContent = `Following your joints: ${Math.round(k * 100)}%`;
      const g = fit(c, v.videoWidth, v.videoHeight);
      if (f.p) { const j = Object.fromEntries(NAMES.map((n, i) => [n, { x: f.p[i][0] * v.videoWidth, y: f.p[i][1] * v.videoHeight, v: f.p[i][2] }])); body(g, j, j.lKnee.v > j.rKnee.v ? 'l' : 'r'); }
    } });
    kept = true; open(url, raw, v.videoWidth, v.videoHeight, file.name); sheet.close();
  } catch (e) {
    if (e.name === 'AbortError') return;
    openAdd(e.message === 'open' ? 'I cannot open this video. Try an MP4 or MOV from your camera roll.' : /^model|fetch|import/i.test(e.message) ? 'The pose model did not load. Check your connection, then try again.' : 'The review stopped. Try again, or try a shorter video.'); console.error(e);
  } finally { if (!kept) URL.revokeObjectURL(url); v.removeAttribute('src'); v.load(); }
}
function trim(v, signal) {
  return new Promise((ok, no) => { const el = $('#trim'); $('#msg').textContent = ''; el.innerHTML = `<label class="fld">Where does the set start? I review ${MAX} seconds from here.<input id="from" type="range" min="0" max="${Math.floor(v.duration - MAX)}" step=".5" value="0" style="padding:0;border:0"></label><button class="btn b" style="width:100%;margin:10px 0" type="button">Start here</button>`;
    el.querySelector('input').oninput = e => v.currentTime = +e.target.value; el.querySelector('button').onclick = () => { const t = +el.querySelector('input').value; el.innerHTML = ''; ok(t); }; signal.addEventListener('abort', () => no(new DOMException('', 'AbortError'))); });
}
let blob;
function open(url, raw, w, h, name) {
  if (blob) URL.revokeObjectURL(blob); blob = url;
  Object.assign(S, { a: analyze(raw, w, h, draft.move), move: draft.move, lift: draft.lift, name, sample: null, load: '', off: {}, ai: null, aiState: '', saved: false, seq: S.seq + 1, stop: null }); setFocus(null);
  setLayer(S.move === 'squat' && S.a.view !== 'side' ? 0 : 1); vid.src = url; vid.load(); go('review'); find.scrollTop = 0; setSheet(0); render(); state();
  vid.addEventListener('loadeddata', first, { once: true });
}
// Plays at once, on a loop, like a reel. With reduced motion it stops on the key moment.
function first() { if (S.view !== 'review') return; if (!S.a.reps.length) return setSheet(1); if (matchMedia('(prefers-reduced-motion:reduce)').matches) { const f = kept()[0]; return seek(f ? f.worst.t : S.a.reps[0].tb); } play(); }
const clips = {};
async function sample(move, i) {
  const [file] = MOVES[move].samples[i], id = ++S.seq; vid.pause(); go('review');
  try {
    const j = clips[file] ||= await (await fetch(file + '.json')).json(); if (id !== S.seq) return;
    Object.assign(S, { a: analyze(j.frames, j.w, j.h, move), move, lift: MOVES[move].variants[0], name: file, sample: i, off: {}, ai: null, aiState: '', saved: false, stop: null }); setFocus(null); setLayer(1);
    if (blob) { URL.revokeObjectURL(blob); blob = null; }
    if (vid.getAttribute('src') !== file + '.mp4') { vid.src = file + '.mp4'; vid.load(); }
    find.scrollTop = 0; setSheet(0); render(); state(); if (vid.readyState >= 2) first(); else vid.addEventListener('loadeddata', first, { once: true });
  } catch (e) { console.error(e); if (id === S.seq) find.innerHTML = '<div class="sum" style="grid-template-columns:1fr"><h2>The sample did not load</h2><p>Your own video still works.</p></div><div class="sec"><button class="btn b" data-do="new">Add video</button></div>'; }
}

/* ---------- progress ---------- */
const KEY = 'squat-review-log', DAY = 864e5;
const demo = () => [[33, 62, '115 lb', { hips: 'fix', depth: 'watch' }], [26, 68, '115 lb', { hips: 'fix', depth: 'watch' }], [19, 74, '125 lb', { hips: 'watch', depth: 'watch' }], [10, 83, '125 lb', { depth: 'watch' }], [3, 90, '135 lb', { depth: 'watch' }]].map(([d, s, load, f], i) => ({ id: 'd' + i, at: Date.now() - d * DAY, score: s, load, move: 'squat', lift: 'Front squat', reps: 5, view: 'side', faults: f })).concat([[24, 70, { st_guard: 'fix', st_push: 'watch' }], [12, 81, { st_guard: 'fix' }], [2, 92, { st_guard: 'watch' }]].map(([d, s, f], i) => ({ id: 'j' + i, at: Date.now() - d * DAY, score: s, load: 'Heavy bag', move: 'jab', lift: 'Jab', reps: 8, faults: f })));
function save() {
  const log = store.get(KEY, []); log.push({ id: Date.now().toString(36), at: Date.now(), score: score(), load: S.load.trim(), move: S.move, lift: S.lift, reps: S.a.reps.length, view: S.a.view, faults: Object.fromEntries(kept().map(f => [f.id, f.level])) });
  S.saved = store.set(KEY, log); render(); if (S.saved) { pick = S.lift; go('progress'); } else $('[data-do=save]').textContent = 'This browser cannot save';
}
let pick;
function progress() {
  const own = store.get(KEY, []), all = own.length ? own : demo(), lifts = [...new Set(all.map(x => x.lift))]; if (!lifts.includes(pick)) pick = lifts.includes(S.lift) ? S.lift : all[all.length - 1].lift;
  const log = all.filter(x => x.lift === pick).sort((a, b) => a.at - b.at), last = log[log.length - 1], mv = MOVES[last.move] ? last.move : 'squat', d = last.score - log[0].score, day = t => new Date(t).toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
  const recent = log.slice(-3), ever = [...new Set(log.flatMap(x => Object.keys(x.faults)))], work = ever.filter(id => recent.some(x => x.faults[id]) && (last.faults[id] || recent.filter(x => x.faults[id]).length > 1)), done = ever.filter(id => !work.includes(id));
  const top = work.find(id => last.faults[id] === 'fix') || work[0];
  $('#progress').innerHTML = `<div class="wrap">${own.length ? '' : '<div class="note"><span>These are sample sessions. They go away when you save a set.</span></div>'}
  <div class="sum"><div class="n">${last.score}</div><h2>${log.length < 2 ? 'First set saved' : d > 0 ? `Up ${d} points since ${day(log[0].at)}` : d < 0 ? `Down ${-d} points since ${day(log[0].at)}` : `Level since ${day(log[0].at)}`}</h2><p>${esc(pick)}. ${log.length} ${log.length === 1 ? 'set' : 'sets'} reviewed.</p></div>
  ${lifts.length > 1 ? `<div class="pills" style="padding:0 0 18px;margin:0">${lifts.map(l => `<button data-lift="${esc(l)}" aria-pressed="${l === pick}">${esc(l)}</button>`).join('')}</div>` : ''}
  <div class="sec"><h3>Score for each set</h3><svg id="trend" role="img" aria-label="Scores: ${log.map(x => x.score).join(', ')}"></svg></div>
  <div class="sec"><h3>Cues to keep in mind</h3><ul class="ok">${work.map(id => `<li>${plate(last.faults[id] || 'watch').replace(/--s:\d+px/, '--s:24px')}<b>“${ISSUES[id].cue}”</b><p>${ISSUES[id].title}</p></li>`).join('') || '<li><p>None. Your last sets are clean.</p></li>'}</ul></div>
  ${done.length ? `<div class="sec"><h3>Cues you have mastered</h3><ul class="ok">${done.map(id => `<li>${plate('good')}<b>“${ISSUES[id].cue}”</b><p>${GOOD[id][0]}</p></li>`).join('')}</ul></div>` : ''}
  <div class="sec"><h3>Your next week</h3><ul class="dr"><li><b>${{ Lifting: `${MOVES[mv].name} 2 times`, 'Muay Thai': `${MOVES[mv].name} drills 3 times`, Running: 'Run 3 times' }[MOVES[mv].group]}</b>${{ Lifting: 'Film the last warm-up set and one work set each time.', 'Muay Thai': 'Film one round at the start and one when you are tired.', Running: 'Film 15 seconds at the start and 15 at the end.' }[MOVES[mv].group]}</li>${top ? ISSUES[top].drills.slice(0, 2).map(x => `<li><b>${x[0]}</b>${x[1]}</li>`).join('') : `<li><b>${MOVES[mv].group === 'Lifting' ? 'Add a small amount of weight' : 'Add a little speed'}</b>Film the first set after the change.</li>`}</ul></div>
  <div class="sec"><h3>Sets</h3><ul class="hist">${[...log].reverse().map(x => `<li><span class="s">${x.score}</span><span><b>${day(x.at)}${x.load ? ', ' + esc(x.load) : ''}</b><br><span class="meta">${x.reps} ${plural(mv, x.reps)}. ${Object.keys(x.faults).map(k => ISSUES[k]?.title).filter(Boolean).join('. ') || 'Clean'}.</span></span>${own.length ? `<button class="link" data-del="${esc(x.id)}">Delete</button>` : ''}</li>`).join('')}</ul><p class="meta" style="margin-top:10px">Sets are saved in this browser only. Videos are not saved.</p></div></div>`;
  const s = $('#trend'), W = s.clientWidth || 340, H = 190, X = i => log.length < 2 ? W / 2 : 34 + i * (W - 62) / (log.length - 1), Y = v => 14 + (100 - v) / 100 * (H - 44), n = log.length;
  s.innerHTML = [0, 50, 100].map(v => `<path d="M30 ${Y(v)}H${W}" stroke="var(--line)" stroke-width="1"/><text x="0" y="${Y(v) + 4}">${v}</text>`).join('') + `<path d="M${log.map((x, i) => X(i) + ' ' + Y(x.score)).join('L')}" stroke="var(--act)" stroke-width="3"/>` + log.map((x, i) => `<circle cx="${X(i)}" cy="${Y(x.score)}" r="5" fill="var(--act)" stroke="none"/>` + (i === 0 || i === n - 1 ? `<text x="${X(i)}" y="${H - 6}" text-anchor="${n < 2 ? 'middle' : i ? 'end' : 'start'}">${day(x.at)}</text>` : '')).join('');
  s.style.stroke = 'none'; s.style.fill = 'none';
}
$('#progress').onclick = e => { const b = e.target.closest('button'); if (!b) return; if (b.dataset.lift) { pick = b.dataset.lift; progress(); } if (b.dataset.del) { if (b.dataset.sure) { store.set(KEY, store.get(KEY, []).filter(x => x.id !== b.dataset.del)); progress(); } else { b.dataset.sure = 1; b.textContent = 'Delete it?'; } } };
function go(v) { S.view = v; $('#app').dataset.view = v; title(); if (v === 'progress') setSheet(0); $('#review').hidden = v !== 'review'; $('#progress').hidden = v !== 'progress'; if (v !== 'review') vid.pause(); document.querySelectorAll('nav [data-go]').forEach(b => b.dataset.go === v ? b.setAttribute('aria-current', 'page') : b.removeAttribute('aria-current')); if (v === 'progress') progress(); else requestAnimationFrame(paint); }
document.querySelector('nav').onclick = e => { const b = e.target.closest('[data-go]'); if (b) go(b.dataset.go); };

/* ---------- start ---------- */
window.claude?.hot?.snapshot?.(() => ({ view: S.view, move: MOVES[S.move].samples.length ? S.move : 'squat', i: S.sample || 0 }));
const start = d => { state(); sample(MOVES[d?.move] ? d.move : 'squat', d?.i || 0).then(() => { if (d?.view === 'progress') go('progress'); }); };
window.claude?.hot?.ready ? window.claude.hot.ready(start) : start(window.claude?.hot?.data);
