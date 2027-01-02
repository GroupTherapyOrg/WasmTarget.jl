// Runs the demos of the GPU page. Each is a compiled Julia program with start, frame and touch_; it runs while it can be seen.
import { makeWebGPU } from './webgpu.mjs'; import { makeJuliaHost } from './julia_host.mjs';
const W = 768, H = 512, at = new URL('.', import.meta.url);
const say = (x) => x >= 100 ? Math.round(x).toLocaleString('en') : x >= 10 ? x.toFixed(1) : x.toFixed(2);

const say2 = (k) => k >= 10 ? Math.round(k) : k.toFixed(1);
async function load(name, canvas) {
  if (!navigator.gpu) throw new Error('This browser has no WebGPU. Recent versions of Chrome, Edge, Safari and Firefox have it.');
  const [gpu, mod] = await Promise.all([makeWebGPU({ canvas }), WebAssembly.compileStreaming(fetch(new URL(name + '.wasm', at)), { builtins: ['js-string'] })]);
  const host = makeJuliaHost(mod), inst = await WebAssembly.instantiate(mod, { ...host.imports, webgpu: gpu.imports }); host.bind(inst);
  return { gpu, x: inst.exports };
}
function whenSeen(card, run, stop) {
  let on = false; const o = new IntersectionObserver(([e]) => { if (e.isIntersecting !== on) (on = e.isIntersecting) ? run() : stop(); }, { threshold: 0.25 }); o.observe(card);
}
const values = (card) => [...card.querySelectorAll('[data-arg]')].map((i) => +i.value);
function controls(card, again) {
  for (const i of card.querySelectorAll('[data-arg]')) i.value = i.defaultValue;      // (a browser may put back where it stood before a reload)
  for (const i of card.querySelectorAll('[data-arg]')) i.addEventListener('input', () => { i.nextElementSibling.textContent = i.value; if (i.dataset.again) again(); });
  for (const b of card.querySelectorAll('[data-set]')) b.addEventListener('click', () => { b.dataset.set.split(',').forEach((v, k) => { const i = card.querySelectorAll('[data-arg]')[k]; i.value = v; i.nextElementSibling.textContent = i.value; }); again(true); });
}
function pointer(canvas, touch) {
  let last = null; const p = (e) => { const r = canvas.getBoundingClientRect(); return [(e.clientX - r.left) / r.width * W, (e.clientY - r.top) / r.height * H]; };
  canvas.addEventListener('pointerdown', (e) => { last = p(e); canvas.setPointerCapture(e.pointerId); touch(...last, 0, 0); });
  canvas.addEventListener('pointermove', (e) => { if (last) { const q = p(e); touch(...q, q[0] - last[0], q[1] - last[1]); last = q; } });
  for (const n of ['pointerup', 'pointercancel']) canvas.addEventListener(n, () => { last = null; });
}

async function demo(card) {
  const canvas = card.querySelector('canvas'), note = card.querySelector('[data-note]'), stats = card.querySelector('[data-stats]'), aside = card.querySelector('[data-aside]') ?? {}, size = +card.dataset.size || 0;
  let d = null, going = false, failed = false;
  const restart = () => d && ('reads' in card.dataset ? d.gpu.call(d.x.start, W, H, size) : d.x.start(W, H, size));
  async function loop() {
    try {
      if (!d) { note.textContent = 'Loading'; d = await load(card.dataset.gpuDemo, canvas); await restart(); note.remove(); controls(card, (all) => all || !d.x.again ? restart() : d.x.again()); pointer(canvas, (...p) => d.x.touch_(...p)); card.ready = d; }
    } catch (e) { failed = true; note.textContent = e.message; return; }
    let n = 0, since = performance.now(), cpu = 0, gpu = 0, asked = false, runs = 0;
    // a program that reads from the GPU as it goes: each frame is waited for, and what it took is all of it, GPU and program
    if ('reads' in card.dataset) {
      // The steps of a frame are as many as asked for, as long as they fit in 30 ms, so that a slow browser shows slower water and not fewer pictures.
      let steps = 0, took = 0, each = 0, done = 0, ready = false;
      while (going && card.isConnected) {
        if (took < 15) await new Promise(requestAnimationFrame);
        const t = performance.now(), [most, ...others] = values(card), k = Math.max(1, Math.min(most, each ? Math.floor(30 / each) : 1));
        try { await d.gpu.call(d.x.frame, k, ...others); } catch (e) { stats.textContent = String(e.message || e); return; }
        if (!ready) { ready = true; since = performance.now(); continue; }      // (the first picture waits for its shaders to be made, which says nothing of the speed)
        took = performance.now() - t; each = each ? 0.8 * each + 0.2 * took / k : took / k; cpu += took; n++; done += k; steps += k;
        const now = performance.now();
        if (now - since > 800) { card.stats = { fps: 1000 * n / (now - since), step: cpu / done, steps }; stats.textContent = Math.round(1000 * done / (now - since)) + ' time steps a second'; aside.textContent = say(cpu / done) + ' ms per step'; n = cpu = done = 0; since = now; }
      }
      if (!card.isConnected) d.gpu.device.destroy(); return;
    }
    const frame = () => {
      if (!card.isConnected) return d.gpu.device.destroy();
      if (!going) return;
      const t = performance.now(), run = () => { d.x.frame(...values(card)); d.gpu.flush(); };
      if (asked) run(); else { const ms = d.gpu.time(run); asked = true; ms?.then((v) => { gpu = gpu ? 0.8 * gpu + 0.2 * v : v; asked = false; }); }
      cpu += performance.now() - t; n++;
      if (t - since > 800) { card.stats = { fps: 1000 * n / (t - since), gpu, cpu: cpu / n }; stats.textContent = Math.round(card.stats.fps) + ' fps'; aside.textContent = gpu ? say(gpu) + ' ms per frame on the GPU' : ''; n = cpu = 0; since = t; }
      requestAnimationFrame(frame);
    };
    requestAnimationFrame(frame);
  }
  whenSeen(card, () => { if (!failed && !going) { going = true; loop(); } }, () => { going = false; });
}

// the same simulation twice, each as fast as it goes: compiled Julia loops in a worker, and kernels on the GPU
async function race(card) {
  const [left, right] = card.querySelectorAll('canvas'), q = (n) => card.querySelector(`[data-race="${n}"]`), fail = (e) => { q('note').textContent = e.message ?? e; };
  let worker = null, d = null, going = false, best = { cpu: 0, gpu: 0 };
  const show = () => {
    if (!best.cpu || !best.gpu) return;
    const k = best.cpu / best.gpu; q('times').textContent = k >= 1 ? `The GPU is ${say2(k)}× as fast` : `The CPU is ${say2(1 / k)}× as fast`; card.stats = { ...best, times: k };
    for (const n of ['cpu', 'gpu']) { q(n + '-bar').style.width = Math.max(0.6, 100 * best[n] / Math.max(best.cpu, best.gpu)) + '%'; q(n + '-ms').textContent = say(best[n]) + ' ms'; }
  };
  async function begin() {
    const pen = left.getContext('2d'); worker = new Worker(new URL('race.worker.js', at), { type: 'module' });
    worker.onmessage = ({ data: m }) => {
      if (m.error) return fail(m.error);
      pen.putImageData(new ImageData(new Uint8ClampedArray(m.pixels), W, H), 0, 0); best.cpu = m.ms; q('cpu-steps').textContent = m.steps.toLocaleString('en'); show();
    };
    d = await load('race_gpu', right); d.x.start(W, H, 0); q('note').remove(); card.ready = d;
    pointer(right, (...p) => { d.x.touch_(...p); worker.postMessage({ touch: p }); }); pointer(left, (...p) => { d.x.touch_(...p); worker.postMessage({ touch: p }); });
    controls(card, () => { steps = 0; d.x.start(W, H, 0); worker.postMessage({ again: true }); });
    for (const i of card.querySelectorAll('[data-arg]')) i.addEventListener('input', tell);
  }
  const tell = () => worker?.postMessage({ values: values(card), going });
  // The GPU gets as many steps a frame as take it about 11 ms by its own clock, and nothing waits for it. Without a clock: a longer and a shorter run,
  // whose difference has no waiting in it.
  let steps = 0, many = 8;
  async function without_clock() {
    const run = async (k) => { const t = performance.now(); d.x.frame(k, ...values(card)); await d.gpu.done(); steps += k; return performance.now() - t; };
    let k = 64, short = await run(4), long = await run(k); while (long - short < 400 && k < 8192) long = await run(k *= 2);
    return (long - short) / (k - 4);
  }
  async function loop() {
    try { if (!d) await begin(); } catch (e) { return fail(e); }
    tell(); let asked = false, clock = true; const seen = (ms) => { best.gpu = best.gpu ? 0.9 * best.gpu + 0.1 * ms : ms; many = Math.max(1, Math.min(256, Math.round(11 / best.gpu))); };
    while (going && card.isConnected) {
      await new Promise(requestAnimationFrame);
      const k = many, run = () => { d.x.frame(k, ...values(card)); d.gpu.flush(); };
      if (asked) run(); else { const ms = d.gpu.time(run); asked = true; if (ms) ms.then((v) => { seen(v / k); asked = false; }); else if (clock) { clock = false; seen(await without_clock()); } }
      steps += k; q('gpu-steps').textContent = steps.toLocaleString('en'); show();
    }
    if (!card.isConnected) { worker.terminate(); d.gpu.device.destroy(); }
  }
  whenSeen(card, () => { if (!going) { going = true; loop(); } }, () => { going = false; tell(); });
}

export function mount() {
  for (const c of document.querySelectorAll('[data-gpu-demo],[data-gpu-race]')) if (!c.mounted) { c.mounted = true; 'gpuRace' in c.dataset ? race(c) : demo(c); }
}
