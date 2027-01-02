// the race's two sides after the same steps: do they agree? (in Chromium)
import { createRequire } from 'node:module'; const { chromium } = createRequire(process.env.PLAYWRIGHT_FROM)('playwright');
const b = await chromium.launch({ args: ['--enable-unsafe-webgpu', '--use-angle=metal'] }), p = await b.newPage(); await p.goto('http://localhost:4197/WasmTarget.jl/gpu-files/demos.js');
console.log(JSON.stringify(await p.evaluate(async () => { const { makeWebGPU } = await import('./webgpu.mjs'), { makeJuliaHost } = await import('./julia_host.mjs'), gpu = await makeWebGPU();
  const load = async (f, more) => { const m = await WebAssembly.compileStreaming(fetch(f), { builtins: ['js-string'] }), h = makeJuliaHost(m), i = await WebAssembly.instantiate(m, { ...h.imports, ...more }); h.bind(i); return i.exports; };
  const c = await load('race_cpu.wasm', { screen: { four() {} } }), g = await load('race_gpu.wasm', { webgpu: { ...gpu.imports, draw() {} } }), out = [];
  for (const [f, k] of [[0.055, 0.062], [0.018, 0.051], [0.039, 0.058], [0.029, 0.057]]) { c.start(768, 512, 0); g.start(768, 512, 0); for (let i = 0; i < 10; i++) { c.frame(20, f, k); g.frame(20, f, k); } out.push([f, k, c.total(1), await gpu.call(g.total, 1), c.total(2), await gpu.call(g.total, 2)]); } return out; }))); await b.close();
