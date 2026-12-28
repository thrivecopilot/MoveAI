// Turns pose frames into reps, measurements and findings. It does not touch the page.
import { LIMITS as L, POINTS, ISSUES, MOVES } from './rules.js';
import { MOVE } from './moves.js';

// Joints that are kept, with their index in the MediaPipe pose model.
export const JOINTS = { nose: 0, lShoulder: 11, rShoulder: 12, lElbow: 13, rElbow: 14, lWrist: 15, rWrist: 16, lHip: 23, rHip: 24, lKnee: 25, rKnee: 26, lAnkle: 27, rAnkle: 28, lHeel: 29, rHeel: 30, lToe: 31, rToe: 32 };
export const NAMES = Object.keys(JOINTS);
const IX = Object.fromEntries(NAMES.map((n, i) => [n, i]));
export const DEG = 180 / Math.PI, clamp = (v, a, b) => Math.min(b, Math.max(a, v));
export const mean = a => a.reduce((s, v) => s + v, 0) / (a.length || 1);
export const quant = (a, q) => { const s = [...a].sort((x, y) => x - y); return s[clamp(Math.round((s.length - 1) * q), 0, s.length - 1)]; };
export const dist = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
export const mid = (a, b) => ({ x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, v: Math.min(a.v, b.v) });

export function smooth(arr, r) {
  return arr.map((_, i) => { let s = 0, w = 0; for (let k = -r; k <= r; k++) { const v = arr[i + k]; if (v == null) continue; const g = Math.exp(-(k * k) / (r * r / 2 + .5)); s += v * g; w += g; } return s / w; });
}

// frames: [{t: seconds, p: [[x, y, confidence], ...] | null}], x and y from 0 to 1, y points down.
export function clean(raw, w, h) {
  const f = raw.filter(r => r.p);
  if (f.length < 8) return [];
  const tracks = NAMES.map((_, j) => {
    const med = k => f.map((r, i) => quant([f[Math.max(0, i - 1)].p[j][k], r.p[j][k], f[Math.min(f.length - 1, i + 1)].p[j][k]], .5));
    return [smooth(med(0), 2), smooth(med(1), 2)];
  });
  return f.map((r, i) => ({ t: r.t, j: Object.fromEntries(NAMES.map((n, j) => [n, { x: tracks[j][0][i] * w, y: tracks[j][1][i] * h, v: r.p[j][2] }])) }));
}

export function poseAt(fr, t) {
  if (!fr.length) return null;
  let a = 0, b = fr.length - 1;
  while (b - a > 1) { const m = (a + b) >> 1; fr[m].t <= t ? a = m : b = m; }
  if (t < fr[0].t - .3 || t > fr[b].t + .3 || fr[b].t - fr[a].t > .6) return null;
  const k = clamp((t - fr[a].t) / (fr[b].t - fr[a].t || 1), 0, 1), o = {};
  for (const n of NAMES) { const p = fr[a].j[n], q = fr[b].j[n]; o[n] = { x: p.x + (q.x - p.x) * k, y: p.y + (q.y - p.y) * k, v: Math.min(p.v, q.v) }; }
  return { j: o, i: k < .5 ? a : b, a, b, k };
}

// The target pose: same feet and same limb lengths, with the bar over the middle of the foot.
export function targetPose(j, m, frac, side, dir) {
  const A = j[side + 'Ankle'], foot = mid(j[side + 'Heel'], j[side + 'Toe']);
  const s = (4 + (L.shinTarget - 4) * frac) / DEG;
  const knee = { x: A.x + dir * m.shin * Math.sin(s), y: A.y - m.shin * Math.cos(s) };
  const standV = m.thigh * .99, v = standV * (1 - frac) + Math.min(0, m.over) * frac;
  const back = Math.sqrt(Math.max(0, m.thigh ** 2 - v ** 2));
  const hip = { x: knee.x - dir * back, y: knee.y - v };
  const lean = Math.asin(clamp(((foot.x - hip.x) * dir) / m.torso, -.1, .85));
  return { ankle: A, knee, hip, shoulder: { x: hip.x + dir * m.torso * Math.sin(lean), y: hip.y - m.torso * Math.cos(lean) }, lean: lean * DEG };
}

export function analyze(raw, w, h, move = 'squat') { return move === 'squat' ? squat(raw, w, h) : MOVE(raw, w, h, move); }

// Groups hits by fault, scores each rep and sorts the findings.
export function wrap(move, reps, view) {
  const issues = reps.flatMap(r => r.issues);
  for (const r of reps) r.score = Math.max(0, 100 - r.issues.reduce((s, x) => s + POINTS[x.level], 0));
  const ids = MOVES[move].checks.filter(id => !ISSUES[id].views || !view || ISSUES[id].views.includes(view));
  const findings = ids.map(id => {
    const hits = issues.filter(x => x.id === id); if (!hits.length) return null;
    const fix = hits.filter(x => x.level === 'fix');
    return { id, hits, level: fix.length ? 'fix' : 'watch', worst: fix[0] || hits[0] };
  }).filter(Boolean).sort((a, b) => (a.level === b.level ? 0 : a.level === 'fix' ? -1 : 1) || b.hits.length - a.hits.length || ISSUES[a.id].order - ISSUES[b.id].order);
  return { findings, good: reps.length ? ids.filter(id => !findings.some(f => f.id === id)) : [], score: reps.length ? Math.round(mean(reps.map(r => r.score))) : null };
}

function squat(raw, w, h) {
  const fr = clean(raw, w, h), sampled = raw.length;
  const base = { frames: fr, reps: [], findings: [], good: [], score: null, sampled, w, h };
  if (!fr.length) return { ...base, quality: [{ ok: false, k: 'Body in view', msg: 'I could not find a person in this video.', fix: 'Film your full body, from head to feet.' }], view: 'none' };

  // Camera view: shoulder and hip width against torso length.
  const wide = quant(fr.map(({ j }) => (Math.abs(j.lShoulder.x - j.rShoulder.x) + Math.abs(j.lHip.x - j.rHip.x)) / 2 / (dist(mid(j.lShoulder, j.rShoulder), mid(j.lHip, j.rHip)) || 1)), .5);
  const view = wide < .27 ? 'side' : wide < .42 ? 'angle' : 'front';
  const vis = s => mean(fr.map(({ j }) => (j[s + 'Hip'].v + j[s + 'Knee'].v + j[s + 'Ankle'].v) / 3));
  const side = vis('l') >= vis('r') ? 'l' : 'r';
  const dir = Math.sign(quant(fr.map(({ j }) => j[side + 'Toe'].x - j[side + 'Heel'].x), .5)) || 1;

  // Limb lengths change on screen when the camera moves, so measure them near each frame.
  const len = fr.map(({ j }) => ({ shin: dist(j[side + 'Ankle'], j[side + 'Knee']), thigh: dist(j[side + 'Knee'], j[side + 'Hip']), torso: dist(j[side + 'Hip'], j[side + 'Shoulder']) }));
  const near = (i, k, q) => { const o = []; for (let n = 0; n < fr.length; n++) if (Math.abs(fr[n].t - fr[i].t) < 1.6) o.push(len[n][k]); return quant(o, q); };
  const m = fr.map((_, i) => ({ shin: near(i, 'shin', .8), thigh: near(i, 'thigh', .8), torso: near(i, 'torso', .6), over: 0 }));

  const front = view === 'front';
  const P = (j, n) => front ? mid(j['l' + n], j['r' + n]) : j[side + n];
  let height = smooth(fr.map(({ j }, i) => (P(j, 'Ankle').y - P(j, 'Hip').y) / (m[i].shin + m[i].thigh)), 2);
  const above = fr.map(({ j }, i) => (P(j, 'Knee').y - P(j, 'Hip').y) / m[i].thigh);
  const lean = smooth(fr.map(({ j }) => { const S = P(j, 'Shoulder'), H = P(j, 'Hip'); return Math.atan2((S.x - H.x) * dir, H.y - S.y) * DEG; }), 1);

  // Reps: a clear drop of the hips from standing, then a return.
  const stand = quant(height, .85), low = quant(height, .02), need = Math.max(.14, (stand - low) * .5);
  const reps = [];
  let i = 0;
  while (i < fr.length) {
    if (height[i] > stand - need) { i++; continue; }
    let e = i; while (e < fr.length && height[e] <= stand - need) e++;
    let b = i; for (let k = i; k < e; k++) if (height[k] < height[b]) b = k;
    let s = i; while (s > 0 && height[s] < stand - .045 && height[s - 1] >= height[s] - .004) s--;
    let z = Math.min(e, fr.length - 1); while (z < fr.length - 1 && height[z] < stand - .045 && height[z + 1] >= height[z] - .004) z++;
    if (b > 1 && b < fr.length - 2 && fr[z].t - fr[s].t > .7 && e < fr.length) reps.push({ n: reps.length + 1, s, b, e: z });
    i = e + 1;
  }

  const frac = (i, r) => clamp((stand - height[i]) / (stand - height[r.b] || 1), 0, 1);
  const add = (rep, id, level, i, value, target) => { if (ISSUES[id].views.includes(view)) rep.issues.push({ rep: rep.n, id, level, i, t: fr[i].t, value, target, side }); };
  for (const r of reps) {
    Object.assign(r, { issues: [], t0: fr[r.s].t, tb: fr[r.b].t, t1: fr[r.e].t });
    r.down = r.tb - r.t0; r.up = r.t1 - r.tb;
    r.above = Math.min(...above.slice(Math.max(0, r.b - 1), r.b + 2));
    m[r.b].over = Math.min(0, r.above * m[r.b].thigh);
    r.lean = lean[r.b];
    r.target = targetPose(fr[r.b].j, m[r.b], 1, side, dir).lean;
    let worst = r.b; for (let k = r.b; k <= r.e && fr[k].t - r.tb < r.up * .5; k++) if (lean[k] > lean[worst]) worst = k;
    r.tip = lean[worst] - r.lean;
    const pc = v => `${Math.abs(Math.round(v * 100))}% of thigh ${v > 0 ? 'above' : 'below'} knee`;
    const slack = view === 'side' ? 0 : .1; // depth is less exact when the camera is not square to the side
    if (r.above > L.depthGood + slack) add(r, 'depth', r.above > L.depthMiss && !slack ? 'fix' : 'watch', r.b, pc(r.above), 'level with knee');
    if (r.tip > L.hipsWatch) add(r, 'hips', r.tip > L.hipsFix ? 'fix' : 'watch', worst, `tips ${Math.round(r.tip)}° forward`, `under ${L.hipsWatch}°`);
    if (r.lean - r.target > L.leanWatch) add(r, 'lean', r.lean - r.target > L.leanFix ? 'fix' : 'watch', r.b, `${Math.round(r.lean)}° lean`, `about ${Math.round(r.target)}°`);
    if (r.down < L.dropSeconds) add(r, 'drop', 'watch', Math.round((r.s + r.b) / 2), `${r.down.toFixed(1)} s down`, `${L.dropSeconds} s or more`);
    if (front) {
      const k = i => Math.abs(fr[i].j.lKnee.x - fr[i].j.rKnee.x) / (Math.abs(fr[i].j.lAnkle.x - fr[i].j.rAnkle.x) || 1);
      const sh = i => Math.abs(P(fr[i].j, 'Hip').x - P(fr[i].j, 'Ankle').x) / (m[i].shin + m[i].thigh);
      let c = r.b, q = r.s;
      for (let n = r.b; n <= r.e && frac(n, r) > .45; n++) if (k(n) < k(c)) c = n;
      for (let n = r.s; n <= r.e; n++) if (sh(n) > sh(q)) q = n;
      const cave = k(r.b) - k(c), shift = sh(q) - sh(r.s);
      if (cave > L.caveWatch) add(r, 'cave', cave > L.caveFix ? 'fix' : 'watch', c, `${Math.round(cave * 100)}% of stance width`, `under ${L.caveWatch * 100}%`);
      if (shift > L.shiftWatch) add(r, 'shift', shift > L.shiftFix ? 'fix' : 'watch', q, `${Math.round(shift * 100)}% of leg length`, `under ${L.shiftWatch * 100}%`);
    }
  }
  const { findings, good, score } = wrap('squat', reps, view);

  // Film check.
  const seen = fr.length / sampled;
  const cut = mean(fr.map(({ j }) => [j[side + 'Shoulder'], j[side + 'Ankle'], j[side + 'Hip']].every(p => p.y > -.01 * h && p.y < 1.01 * h && p.x > -.02 * w && p.x < 1.02 * w && p.v > .5) ? 1 : 0));
  const size = quant(fr.map((_, i) => (m[i].shin + m[i].thigh + m[i].torso) / h), .5);
  const set = reps.length ? fr.slice(reps[0].s, reps[reps.length - 1].e + 1) : fr, span = k => { const a = set.map(f => f.j[side + 'Ankle'][k]); return quant(a, .95) - quant(a, .05); };
  const drift = Math.hypot(span('x'), span('y')) / h;
  const quality = [
    { k: 'Body in view', ok: seen > .85 && cut > .8, msg: seen > .85 && cut > .8 ? 'Shoulders to feet stay in the picture.' : 'Part of your body leaves the picture.', fix: 'Move the phone back until you see your head and feet.' },
    { k: 'Camera angle', ok: view !== 'angle', msg: view === 'side' ? 'Side view. Best for depth and torso.' : view === 'front' ? 'Front view. Best for knees and balance.' : 'Between side and front. Some checks are off.', fix: 'Turn the phone until it is square to your side.' },
    { k: 'Distance', ok: size > .3, msg: size > .3 ? 'You are large enough to measure.' : 'You are small in the picture.', fix: 'Move the phone closer, or zoom in.' },
    { k: 'Steady phone', ok: drift < .07, msg: drift < .07 ? 'The phone is steady.' : 'The phone or your feet move during the set. Angles can be off.', fix: 'Put the phone on a stand or against a plate.' },
    { k: 'Reps found', ok: reps.length > 0, msg: reps.length ? `${reps.length} full ${reps.length === 1 ? 'rep' : 'reps'}.` : 'I found no full squat.', fix: 'Start before the first rep. Stop after you stand up.' }
  ];
  return { ...base, view, side, dir, m, height, lean, above, stand, reps, findings, good, quality, score };
}

export function repAt(a, t) { return a.reps.find(r => t >= r.t0 && t <= r.t1); }
export function fraction(a, i, r) { return clamp((a.stand - a.height[i]) / (a.stand - a.height[r.b] || 1), 0, 1); }
