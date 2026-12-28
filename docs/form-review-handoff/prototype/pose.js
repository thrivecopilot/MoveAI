// Runs the MediaPipe pose model in this browser. The video is never uploaded.
import { JOINTS } from './engine.js';
let ready, clock = 0;
const path = f => new URL('vendor/' + f, import.meta.url).href;

export function loadModel(onBytes = () => {}) {
  return ready ||= (async () => {
    const [{ PoseLandmarker }, buf] = await Promise.all([import('./vendor/vision_bundle.js'), (async () => {
      const r = await fetch(path('pose_landmarker_full.task')); if (!r.ok) throw new Error('model ' + r.status);
      const rd = r.body.getReader(), parts = []; let n = 0;
      for (;;) { const { done, value } = await rd.read(); if (done) break; parts.push(value); n += value.length; onBytes(n); }
      const out = new Uint8Array(n); let o = 0; for (const p of parts) { out.set(p, o); o += p.length; } return out;
    })()]);
    const files = { wasmLoaderPath: path('vision_wasm_internal.js'), wasmBinaryPath: path('vision_wasm_internal.wasm') };
    const make = delegate => PoseLandmarker.createFromOptions(files, { baseOptions: { modelAssetBuffer: buf.slice(), delegate }, runningMode: 'VIDEO', numPoses: 1, minPoseDetectionConfidence: .5, minTrackingConfidence: .5 });
    try { return await make('GPU'); } catch { return await make('CPU'); }
  })().catch(e => { ready = null; throw e; });
}

const once = (el, ev, ms) => new Promise((ok, no) => { const t = setTimeout(() => no(new Error(ev + ' timeout')), ms); el.addEventListener(ev, () => { clearTimeout(t); ok(); }, { once: true }); });

export async function track(video, { from = 0, to, fps: want = 12, signal, onFrame }) {
  const lm = await loadModel(), end = Math.min(to ?? video.duration, video.duration), fps = Math.min(want, 540 / (end - from)), out = [];
  const base = clock + 1000, total = Math.max(1, Math.floor((end - from) * fps));
  let misses = 0;
  for (let i = 0; i < total; i++) {
    if (signal.aborted) throw new DOMException('stopped', 'AbortError');
    const t = from + i / fps;
    if (Math.abs(video.currentTime - t) > .001) { const w = once(video, 'seeked', 4000); video.currentTime = t; try { await w; misses = 0; } catch (e) { if (++misses > 3) throw e; continue; } }
    clock = base + Math.round((t - from) * 1000) + i;
    const r = lm.detectForVideo(video, clock), l = r.landmarks[0];
    const f = { t: +t.toFixed(3), p: l ? Object.values(JOINTS).map(k => [+l[k].x.toFixed(4), +l[k].y.toFixed(4), +(l[k].visibility ?? 1).toFixed(2)]) : null };
    out.push(f); onFrame(f, (i + 1) / total);
    await new Promise(r => setTimeout(r));
  }
  return out;
}
