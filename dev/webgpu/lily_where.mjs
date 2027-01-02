// where a step of WaterLily goes, in Firefox (or chromium): handing runs over, waiting for reads, the GPU's own time, and which kernels run how often
import { createRequire } from 'node:module'; const { chromium, firefox } = createRequire(process.env.PLAYWRIGHT_FROM)('playwright');
const ff = process.argv[2] === 'firefox', b = ff ? await firefox.launch({ headless: false, firefoxUserPrefs: { 'dom.webgpu.enabled': true, 'javascript.options.wasm_js_promise_integration': true } }) : await chromium.launch({ args: ['--enable-unsafe-webgpu', '--use-angle=metal'] }), p = await b.newPage();
await p.goto('http://localhost:4197/WasmTarget.jl/gpu-files/demos.js');
console.log(JSON.stringify(await p.evaluate(async () => { try {
  const canvas = document.createElement('canvas'), { makeWebGPU } = await import('./webgpu.mjs'), { makeJuliaHost } = await import('./julia_host.mjs'), gpu = await makeWebGPU({ canvas }), I = { ...gpu.imports }, names = new Map(), count = new Map(), t = { run: 0, read: 0, other: 0 };
  const pipeline = I.pipeline, run = I.run; I.pipeline = (key, code, x, y, z) => { const m = String(code).match(/\/\/ *(.*)/); names.set(key, (m ? m[1] : String(code).slice(0, 80)) + ` ${x},${y},${z}`); return pipeline(key, code, x, y, z); };
  I.run = (key, ...a) => { const s = performance.now(); run(key, ...a); t.run += performance.now() - s; const k = key + ' ' + a.join('x'); count.set(k, (count.get(k) ?? 0) + 1); };
  let waited = 0, from = 0; const d = gpu.device, map = GPUBuffer.prototype.mapAsync; GPUBuffer.prototype.mapAsync = function (...a) { const s = performance.now(); return map.apply(this, a).then((r) => { waited += performance.now() - s; return r; }); };
  const m = await WebAssembly.compileStreaming(fetch('waterlily.wasm'), { builtins: ['js-string'] }), h = makeJuliaHost(m), i = await WebAssembly.instantiate(m, { ...h.imports, webgpu: I }); h.bind(i); const x = i.exports;
  await gpu.call(x.start, 768, 512, 250); await gpu.call(x.frame, 30, 8, 0); t.run = waited = 0; count.clear(); const K = 100, s = performance.now(); await gpu.call(x.frame, K, 8, 0); const all = performance.now() - s;
  // one dispatch's own cost: the same small kernel many times over
  const groups = {}; for (const [k, n] of count) { const a = k.split(' '), g = a[1].split('x').reduce((u, v) => u * v, 1); const size = g <= 1 ? '1 group' : g <= 16 ? '2 to 16 groups' : g <= 256 ? '17 to 256' : 'more'; groups[size] = (groups[size] ?? 0) + n / K; }
  return { step: all / K, handing: t.run / K, waiting: waited / K, rest: (all - t.run - waited) / K, groups, most: [...count].sort((a, b) => b[1] - a[1]).slice(0, 8).map(([k, n]) => [n / K, k.split(' ')[1]]) };
} catch (e) { return String(e.stack ?? e).slice(0, 600); } }))); await b.close();
