// run compiled GPU programs in headless Chromium: node page.mjs p1:1000 p2:1000 ...
import { createRequire } from 'node:module'; import fs from 'node:fs';
const { chromium } = createRequire(process.env.PLAYWRIGHT_FROM ?? import.meta.url)('playwright'), D = new URL('.', import.meta.url).pathname;
const browser = await chromium.launch({ args: ['--enable-unsafe-webgpu', '--use-angle=metal'] }), page = await browser.newPage();
await page.route('**/*', (r) => { const p = new URL(r.request().url()).pathname; if (p === '/') return r.fulfill({ contentType: 'text/html', body: '<p>' }); const f = D + p.slice(1); return fs.existsSync(f) ? r.fulfill({ contentType: f.endsWith('mjs') ? 'text/javascript' : 'application/wasm', body: fs.readFileSync(f) }) : r.fulfill({ status: 404 }); });
await page.goto('http://localhost/');
for (const a of process.argv.slice(2)) {
  const [f, n] = a.split(':');
  const r = await page.evaluate(async ([f, n]) => { try {
    const { makeWebGPU } = await import('/webgpu.mjs'); const gpu = await makeWebGPU();
    const bytes = await (await fetch('/' + f + '.wasm')).arrayBuffer(), mod = await WebAssembly.compile(bytes, { builtins: ['js-string'] });
    const { makeJuliaHost } = await import('/julia_host.mjs'), host = makeJuliaHost(mod);
    const inst = await WebAssembly.instantiate(mod, { ...host.imports, webgpu: gpu.imports }); host.bind(inst); const g = inst.exports[f] ?? Object.values(inst.exports).find((x) => typeof x === 'function'); const t = []; let v;
    for (let i = 0; i < 5; i++) { const s = performance.now(); v = await gpu.call(g, n); t.push((performance.now() - s).toFixed(2)); }
    return { v: String(v), ms: t, count: gpu.count }; } catch (e) { return { error: String(e.stack ?? e).slice(0, 900) }; } }, [f, +n]);
  console.log(a, JSON.stringify(r));
}
await browser.close();
