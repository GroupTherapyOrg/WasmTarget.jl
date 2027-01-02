// node page_check.mjs <chromium|firefox> <address>: every demo of the GPU page, scrolled to, used for a while, and looked at
import { createRequire } from 'node:module'; const pw = createRequire(process.env.PLAYWRIGHT_FROM)('playwright'); const [name, url] = process.argv.slice(2);
const b = name === 'firefox' ? await pw.firefox.launch({ headless: false, firefoxUserPrefs: { 'dom.webgpu.enabled': true, 'javascript.options.wasm_js_promise_integration': true } }) : await pw.chromium.launch({ args: ['--enable-unsafe-webgpu', '--use-angle=metal'] });
const p = await b.newPage({ viewport: { width: 1300, height: 860 } }); const said = []; p.on('console', (m) => ['error', 'warning'].includes(m.type()) && said.push(m.text().slice(0, 200))); p.on('pageerror', (e) => said.push('page error ' + String(e).slice(0, 200))); p.on('response', (r) => r.status() >= 400 && said.push(r.status() + ' ' + r.url()));
await p.goto(url, { waitUntil: 'load' }); const n = await p.locator('canvas').count(); console.log(n, 'canvases');
for (let k = 0; k < n; k++) {
  const c = p.locator('canvas').nth(k); await c.scrollIntoViewIfNeeded(); await p.waitForTimeout(k === 0 ? 6000 : 4500); const r = await c.boundingBox(); if (!r) { console.log(k, 'no box'); continue; }
  // rough use: fast strokes, circles, jumps from corner to corner, with the button down for half of it, and every slider to both its ends
  const until = Date.now() + 1000 * +(process.env.SECONDS_EACH ?? 20); let j = 0;
  while (Date.now() < until) {
    const kind = (j >> 6) % 3, a = j / 1.7, [fx, fy] = kind === 0 ? [0.5 + 0.45 * Math.cos(a), 0.5 + 0.42 * Math.sin(a * 1.3)] : kind === 1 ? [(j % 2) * 0.9 + 0.05, ((j >> 1) % 2) * 0.9 + 0.05] : [0.5 + 0.1 * Math.cos(a * 2), 0.5 + 0.1 * Math.sin(a * 2)];
    const q = await c.boundingBox(); await p.mouse.move(q.x + q.width * fx, Math.min(Math.max(q.y + q.height * fy, 70), 850)); if (j % 128 === 40) await p.mouse.down(); if (j % 128 === 104) await p.mouse.up(); j++; await p.waitForTimeout(8);
  }
  await p.mouse.up();
  await p.waitForTimeout(800); const shot = (await c.screenshot()).toString('base64');
  const kinds = await p.evaluate(async (s) => { const i = new Image(); i.src = 'data:image/png;base64,' + s; await i.decode(); const o = new OffscreenCanvas(i.width, i.height), x = o.getContext('2d'); x.drawImage(i, 0, 0); const d = x.getImageData(0, 0, i.width, i.height).data, q = new Set(); for (let t = 0; t < d.length; t += 404) q.add((d[t] >> 3) * 1024 + (d[t + 1] >> 3) * 32 + (d[t + 2] >> 3)); return q.size; }, shot);
  const text = await c.evaluate((e) => { let f = e; while (f && !/step|second|ms/.test(f.innerText ?? '')) f = f.parentElement; return (f?.innerText ?? '').split('\n').filter((l) => /second|ms/.test(l)).slice(0, 3).join(' | '); });
  console.log(k, 'colours', kinds, kinds < 12 ? 'FLAT' : '', text.slice(0, 160));
}
console.log(said.length ? said.slice(0, 12).join('\n') : 'no errors'); await b.close();
