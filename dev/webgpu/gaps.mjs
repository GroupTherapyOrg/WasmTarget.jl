// node gaps.mjs <browser> <page>: how long each live frame takes the worker, for 12 s
import { createRequire } from 'node:module'; const pw = createRequire(process.env.PLAYWRIGHT_FROM)('playwright'); const [name, url] = process.argv.slice(2);
const b = name === 'firefox' ? await pw.firefox.launch({ headless: false, firefoxUserPrefs: { 'dom.webgpu.enabled': true, 'javascript.options.wasm_js_promise_integration': true } }) : await pw.chromium.launch({ args: ['--enable-unsafe-webgpu', '--use-angle=metal'] });
const p = await b.newPage({ viewport: { width: 1200, height: 900 } });
await p.addInitScript(() => { window.T = []; const W = Worker.prototype, f = W.postMessage; W.postMessage = function (m, ...r) { if (!this.seen) { this.seen = true; this.addEventListener('message', (e) => { const k = e.data.kind; if (['framed', 'picture', 'compiled', 'download'].includes(k)) window.T.push([k, performance.now()]); }); } if (m.kind === 'frame') window.T.push(['ask', performance.now()]); return f.call(this, m, ...r); }; });
await p.goto(url, { waitUntil: 'load' }); await p.locator('.jr-screen').scrollIntoViewIfNeeded(); await p.waitForFunction(() => document.body.innerText.includes('Ready'), null, { timeout: 60000 });
await p.getByRole('button', { name: 'The GPU' }).click(); await p.waitForSelector('canvas.jr-picture', { timeout: 60000 }); await p.waitForTimeout(+(process.argv[4] ?? 12000));
const t = (await p.evaluate(() => window.T)).filter(([k]) => k === 'picture').map((x) => x[1]), g = t.slice(1).map((x, i) => [x - t[i], t[i] - t[0]]), ms = g.map((x) => x[0]).sort((x, y) => x - y);
console.log(name, t.length, 'pictures in', ((t.at(-1) - t[0]) / 1000).toFixed(1), 's; between two, ms: middle', ms[ms.length >> 1].toFixed(1), '99%', ms[Math.floor(ms.length * .99)].toFixed(1), 'most', ms.at(-1).toFixed(0), '; over 100:', g.filter((x) => x[0] > 100).map((x) => `${(x[1] / 1000).toFixed(1)} s: ${x[0].toFixed(0)}`).join('  '));
await b.close();
