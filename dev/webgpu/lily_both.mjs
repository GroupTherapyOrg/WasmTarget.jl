// WaterLily in the page, the processor and the GPU one after the other: ms a step at three sizes
import { createRequire } from 'node:module'; const { chromium, firefox } = createRequire(process.env.PLAYWRIGHT_FROM)('playwright');
const b = process.argv[2] === 'firefox' ? await firefox.launch({ headless: false, firefoxUserPrefs: { 'dom.webgpu.enabled': true, 'javascript.options.wasm_js_promise_integration': true } }) : await chromium.launch({ args: ['--enable-unsafe-webgpu', '--use-angle=metal'] }), p = await b.newPage();
p.on('pageerror', (e) => console.log('error:', String(e.stack).slice(0, 900))); await p.goto('http://localhost:4197/WasmTarget.jl/gpu-files/demos.js');
for (const z of [4, 2, 1]) console.log(JSON.stringify(await p.evaluate(async (z) => {
  const canvas = document.createElement('canvas'), { makeWebGPU } = await import('./webgpu.mjs'), { makeJuliaHost } = await import('./julia_host.mjs'), said = { cells: (768 / z) * (512 / z) };
  const load = async (f, more) => { const m = await WebAssembly.compileStreaming(fetch(f), { builtins: ['js-string'] }), h = makeJuliaHost(m), i = await WebAssembly.instantiate(m, { ...h.imports, ...more }); h.bind(i); return i.exports; };
  try { const c = await load('waterlily_cpu.wasm'); c.make(768 / z, 512 / z); c.step(8); const t = performance.now(), k = z === 1 ? 20 : 60; said.sum = c.step(k); said.cpu = (performance.now() - t) / k; } catch (e) { said.cpu = String(e.stack ?? e).slice(0, 600); }
  const gpu = await makeWebGPU({ canvas }), x = await load('waterlily.wasm', { webgpu: gpu.imports }); x.size_(z); await gpu.call(x.start, 768, 512, 250); await gpu.call(x.frame, 8, 8, 0); await gpu.call(x.frame, 20, 8, 0);
  const t = performance.now(); for (let k = 0; k < 5; k++) await gpu.call(x.frame, 20, 8, 0); said.gpu = (performance.now() - t) / 100; const r = gpu.time(() => 0); return said;
}, z)));
await b.close();
