// Deadlift, bench press, jab, cross, round kick and running. Same output shape as the squat in engine.js.
import { clean, wrap, clamp, quant, dist, mid, mean, smooth, DEG } from './engine.js';
import { LIM as L, MOVES, plural } from './rules.js';

// Peaks that stand out from their neighbours by "prom" and are at least "gap" seconds apart.
function peaks(e, fr, prom, gap) {
  const out = [], c = []; for (let i = 1; i < e.length - 1; i++) if (e[i] >= e[i - 1] && e[i] > e[i + 1]) c.push(i);
  for (const i of c.sort((a, b) => e[b] - e[a])) {
    if (out.some(j => Math.abs(fr[i].t - fr[j].t) < gap)) continue;
    let l = i, r = i, lo = e[i], ro = e[i];
    while (l > 0 && e[l - 1] <= e[i]) lo = Math.min(lo, e[--l]);
    while (r < e.length - 1 && e[r + 1] <= e[i]) ro = Math.min(ro, e[++r]);
    if (e[i] - Math.max(lo, ro) >= prom) out.push(i);
  }
  return out.sort((a, b) => a - b);
}
const angle = (a, b, c) => { const x = Math.atan2(a.y - b.y, a.x - b.x) - Math.atan2(c.y - b.y, c.x - b.x), d = Math.abs(x) * DEG; return d > 180 ? 360 - d : d; };
const deg = v => `${Math.round(v)}°`, pct = v => `${Math.round(v * 100)}%`;

export function MOVE(raw, w, h, move) {
  const fr = clean(raw, w, h), M = MOVES[move], n = fr.length, lift = move === 'deadlift' || move === 'bench', strike = move === 'jab' || move === 'cross' || move === 'kick';
  const base = { move, frames: fr, reps: [], findings: [], good: [], score: null, w, h, m: null, stand: 1 };
  if (!n) return { ...base, view: 'none', quality: [{ ok: false, k: 'Body in view', msg: 'I could not find a person in this video.', fix: 'Film your full body, from head to feet.' }] };
  const J = fr.map(f => f.j), MS = J.map(j => mid(j.lShoulder, j.rShoulder)), MH = J.map(j => mid(j.lHip, j.rHip));
  const sc = quant(J.map((_, i) => dist(MS[i], MH[i])), .5) || 1, leg = quant(J.map(j => Math.max(dist(j.lHip, j.lKnee) + dist(j.lKnee, j.lAnkle), dist(j.rHip, j.rKnee) + dist(j.rKnee, j.rAnkle))), .6) || 1;
  const vis = s => mean(J.map(j => (j[s + 'Hip'].v + j[s + 'Shoulder'].v + j[s + 'Elbow'].v) / 3));
  const near = vis('l') >= vis('r') ? 'l' : 'r', far = near === 'l' ? 'r' : 'l';
  const wide = quant(J.map(j => (Math.abs(j.lShoulder.x - j.rShoulder.x) + Math.abs(j.lHip.x - j.rHip.x)) / 2 / sc), .5);
  let view = wide < .3 ? 'side' : wide < .55 ? 'angle' : 'front'; if (move === 'bench') view = 'side';
  let dir = Math.sign(quant(J.map((j, i) => j.nose.x - MS[i].x), .5)) || 1;
  if (move === 'deadlift' || move === 'run') dir = Math.sign(quant(J.map(j => j[near + 'Toe'].x - j[near + 'Heel'].x), .5)) || dir;
  const lean = smooth(J.map((_, i) => Math.atan2((MS[i].x - MH[i].x) * dir, MH[i].y - MS[i].y) * DEG), 1);
  // The front foot tells the stance.
  const lead = quant(J.map(j => (j.lAnkle.x - j.rAnkle.x) * dir), .5) > 0 ? 'l' : 'r', rear = lead === 'l' ? 'r' : 'l';

  let e, keys, hand, side = near, trail;
  if (move === 'deadlift') { hand = near; e = J.map(j => (j[near + 'Ankle'].y - j[near + 'Wrist'].y) / leg); keys = peaks(e, fr, .22, 1); trail = near + 'Wrist'; }
  if (move === 'bench') { hand = near; e = J.map(j => (j[near + 'Shoulder'].y - j[near + 'Wrist'].y) / sc); keys = peaks(e.map(v => -v), fr, .3, .8); trail = near + 'Wrist'; }
  if (move === 'jab') { hand = side = lead; e = J.map(j => dist(j[lead + 'Wrist'], j[lead + 'Shoulder']) / sc); keys = peaks(e, fr, .28, .45); trail = lead + 'Wrist'; }
  if (move === 'cross') { hand = side = rear; e = J.map((j, i) => (j[rear + 'Wrist'].x - MH[i].x) * dir / sc); keys = peaks(e, fr, .35, .45); trail = rear + 'Wrist'; }
  if (move === 'kick') {
    const up = s => J.map(j => (Math.max(j.lAnkle.y, j.rAnkle.y) - j[s + 'Ankle'].y) / sc), A = up('l'), B = up('r'); side = hand = peaks(A, fr, .7, .5).length > peaks(B, fr, .7, .5).length ? 'l' : 'r';
    e = side === 'l' ? A : B; keys = peaks(e, fr, .7, .5); trail = side + 'Ankle';
  }
  if (move === 'run') { e = smooth(J.map(j => Math.abs(j.lAnkle.x - j.rAnkle.x) / leg), 1); keys = peaks(e, fr, .25, .18); trail = near + 'Ankle'; }
  if (keys.length > 2 && !lift) { const top = quant(keys.map(k => e[k]), .7); keys = keys.filter(k => e[k] > top * .62); }

  const lo = Math.min(...e), hi = Math.max(...e), g = move === 'bench' ? -1 : 1;
  const reps = keys.map((b, x) => {
    const from = x ? Math.round((keys[x - 1] + b) / 2) : 0, to = x < keys.length - 1 ? Math.round((keys[x + 1] + b) / 2) : n - 1;
    let fl = from, fr2 = to; for (let k = from; k <= b; k++) if (g * e[k] <= g * e[fl]) fl = k; for (let k = to; k >= b; k--) if (g * e[k] <= g * e[fr2]) fr2 = k;
    const cutL = e[b] + (e[fl] - e[b]) * .88, cutR = e[b] + (e[fr2] - e[b]) * .88; let s = b, z = b;
    while (s > from && g * e[s] > g * cutL) s--; while (z < to && g * e[z] > g * cutR) z++;
    const maxT = lift ? 9 : 1; while (fr[b].t - fr[s].t > maxT) s++; while (fr[z].t - fr[b].t > maxT) z--;
    return { n: x + 1, floor: Math.max(fl, s - 6), s, b, e: z, lowL: e[fl], lowR: e[fr2], issues: [], t0: fr[s].t, tb: fr[b].t, t1: fr[z].t, down: fr[b].t - fr[s].t, up: fr[z].t - fr[b].t, lean: lean[b] };
  });
  const add = (r, id, [w1, f1], v, i, value, target, sd = side) => { const up = f1 > w1; if (up ? v > w1 : v < w1) r.issues.push({ rep: r.n, id, level: (up ? v > f1 : v < f1) ? 'fix' : 'watch', i, t: fr[i].t, value, target, side: sd }); };
  const range = (r, f) => { let q = r.s; for (let k = r.s; k <= r.e; k++) if (f(k) > f(q)) q = k; return q; };

  for (const r of reps) {
    const b = r.b, j = J[b];
    const rest = Math.max(0, b - Math.round(.7 / Math.max(.02, (fr[n - 1].t - fr[0].t) / n)));
    if (move === 'deadlift') {
      let k = r.s; while (k < b && e[k] < e[r.s] + (e[b] - e[r.s]) * .45) k++;
      const s0 = r.floor; let q = s0; for (let i = s0; i <= k; i++) if (lean[i] > lean[q]) q = i;
      add(r, 'dl_hips', L.dlHips, lean[q] - lean[s0], q, `tips ${deg(lean[q] - lean[s0])} forward`, `under ${L.dlHips[0]}°`);
      const off = i => (J[i][near + 'Wrist'].x - mid(J[i][near + 'Heel'], J[i][near + 'Toe']).x) * dir / leg; let o = r.s; for (let i = r.s; i <= b; i++) if (off(i) > off(o)) o = i;
      if (view === 'side') add(r, 'dl_bar', L.dlBar, off(o), o, `${pct(off(o))} of leg length ahead`, 'over the mid-foot');
      const hip = angle(j[near + 'Shoulder'], j[near + 'Hip'], j[near + 'Knee']);
      if (lean[b] > -4) add(r, 'dl_lock', L.dlLock, hip, b, `${deg(hip)} at the hip`, 'about 175°');
      if (view === 'side') add(r, 'dl_back', L.dlBack, lean[b], b, `${deg(-lean[b])} behind vertical`, 'vertical');
    }
    if (move === 'bench') {
      const S = near, el = i => angle(J[i][S + 'Shoulder'], J[i][S + 'Elbow'], J[i][S + 'Wrist']), fa = Math.abs(Math.atan2(j[S + 'Wrist'].x - j[S + 'Elbow'].x, j[S + 'Elbow'].y - j[S + 'Wrist'].y)) * DEG;
      add(r, 'bp_high', L.bpHigh, el(b), b, `${deg(el(b))} at the elbow`, `under ${L.bpHigh[0]}°`); add(r, 'bp_stack', L.bpStack, fa, b, `${deg(fa)} off vertical`, `under ${L.bpStack[0]}°`);
      const t = range(r, k => k >= b ? el(k) : 0); add(r, 'bp_lock', L.bpLock, el(t), t, `${deg(el(t))} at the elbow`, 'about 170°');
      if (r.down < L.bpDrop) r.issues.push({ rep: r.n, id: 'bp_drop', level: 'watch', i: b, t: r.tb, value: `${r.down.toFixed(1)} s down`, target: `${L.bpDrop} s or more`, side });
    }
    if (move === 'jab' || move === 'cross') {
      add(r, 'st_lean', L.lean, lean[b], b, `${deg(lean[b])} forward`, `under ${L.lean[0]}°`);
      if (move === 'jab') {
        const G = j[rear + 'Wrist'], chin = j.nose.y + .18 * sc, dropBy = (G.y - chin) / sc, backBy = (G.x - MS[b].x) * dir / sc;
        add(r, 'st_guard', L.guard, dropBy, b, `hand ${pct(dropBy)} of torso below chin`, 'at the chin', rear);
        if (dropBy <= L.guard[0]) add(r, 'st_pull', L.pull, backBy, b, `hand ${pct(-backBy)} of torso behind chest`, 'at the cheek', rear);
        const dip = i => (J[i][lead + 'Wrist'].y - J[i][lead + 'Shoulder'].y) / sc; let q = b; for (let i = b; i < n && fr[i].t - r.tb < .55; i++) if (dip(i) > dip(q)) q = i;
        add(r, 'st_return', L.back, dip(q), q, `hand ${pct(dip(q))} of torso below shoulder`, 'shoulder height');
        const low = Math.min(...e.slice(rest, b + 1)), half = low + (e[b] - low) * .5; let x = b; while (x < n - 1 && e[x] > half) x++; const hold = fr[x].t - r.tb; r.back = hold;
        add(r, 'st_push', L.push, hold, Math.min(n - 1, Math.round((b + x) / 2)), `${hold.toFixed(2)} s to come back`, `under ${L.push[0]} s`);
      } else { const thru = (j[rear + 'Hip'].x - j[rear + 'Ankle'].x) * dir / sc; add(r, 'cr_hip', L.hip, thru, b, `hip ${pct(thru)} of torso past the rear foot`, `${pct(L.hip[0])} or more`); }
    }
    if (move === 'kick') {
      const o = side === 'l' ? 'r' : 'l', turn = (j[side + 'Hip'].x - j[o + 'Hip'].x) * dir / sc; add(r, 'kk_turn', L.turn, turn, b, `hips show ${pct(Math.max(0, turn))} of torso width`, `${pct(L.turn[0])} or more`, side);
      const xs = []; for (let i = Math.max(0, b - 1); i >= 0 && r.tb - fr[i].t < .42; i--) xs.push((J[i][side + 'Wrist'].x - MS[i].x) / sc); for (let i = b; i < n && fr[i].t - r.tb < .14; i++) xs.push((J[i][side + 'Wrist'].x - MS[i].x) / sc);
      const travel = Math.max(...xs) - Math.min(...xs); add(r, 'kk_arm', L.arm, travel, b, `hand moves ${pct(travel)} of torso`, `${pct(L.arm[0])} or more`, side);
    }
    if (move === 'run') {
      const f = (j.lAnkle.x - j.rAnkle.x) * dir > 0 ? 'l' : 'r', ahead = (j[f + 'Ankle'].x - MH[b].x) * dir / leg; r.foot = f;
      add(r, 'rn_over', L.over, ahead, b, `foot ${pct(ahead)} of leg length ahead`, `under ${pct(L.over[0])}`, f);
      if (lean[b] > L.runLean[1]) add(r, 'rn_lean', [L.runLean[1], 22], lean[b], b, `${deg(lean[b])} forward`, `${L.runLean[0]}° to ${L.runLean[1]}°`, f); else add(r, 'rn_lean', [L.runLean[0], -4], lean[b], b, `${deg(lean[b])} lean`, `${L.runLean[0]}° to ${L.runLean[1]}°`, f);
    }
  }
  let cadence;
  if (move === 'run' && reps.length > 3) { cadence = 60 / quant(reps.slice(1).map((r, i) => r.tb - reps[i].tb), .5); for (const r of reps) add(r, 'rn_cad', L.cad, cadence, r.b, `${Math.round(cadence)} steps a minute`, '165 to 185', r.foot); }

  const seen = n / raw.length, need = move === 'bench' ? ['Shoulder', 'Wrist', 'Hip'] : ['Shoulder', 'Hip', 'Ankle'], S0 = strike ? lead : near;
  const cut = mean(J.map(j => need.every(k => { const p = j[S0 + k]; return p.y > 0 && p.y < h && p.x > 0 && p.x < w && p.v > .45; }) ? 1 : 0)), size = move === 'bench' ? sc * 2 / Math.max(w, h) : (sc + leg) / h, ok1 = seen > .85 && cut > .75, u = plural(move, reps.length);
  const quality = [
    { k: 'Body in view', ok: ok1, msg: ok1 ? 'Your body stays in the picture.' : 'Part of your body leaves the picture.', fix: 'Move the phone back.' },
    ...(move === 'bench' ? [] : [{ k: 'Camera angle', ok: strike ? wide < .75 : view === 'side', msg: strike ? (wide < .75 ? 'Side view. Best for strikes.' : 'The camera is too far in front.') : view === 'side' ? 'Side view. Best for this movement.' : 'Not a true side view. Some checks are off.', fix: 'Put the phone square to your side.' }]),
    { k: 'Distance', ok: size > .2, msg: size > .2 ? 'You are large enough to measure.' : 'You are small in the picture.', fix: 'Move the phone closer, or zoom in.' },
    { k: `${M.name} found`, ok: reps.length > 0, msg: reps.length ? `${reps.length} ${u}.` : `I found no full ${M.unit}.`, fix: 'Check that you chose the right movement.' }
  ];
  return { ...base, view, side, dir, lead, rear, near, trail, height: e, stand: hi, low: lo, lean, sc, reps, cadence, quality, ...wrap(move, reps, view) };
}
