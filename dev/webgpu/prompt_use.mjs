// node prompt_use.mjs <chromium|firefox> <page> <picture>: the GPU example used as a person would
import { createRequire } from 'node:module'; const pw = createRequire(process.env.PLAYWRIGHT_FROM)('playwright'); const [name, url, png] = process.argv.slice(2);
const b = name === 'firefox' ? await pw.firefox.launch({ headless: false, firefoxUserPrefs: { 'dom.webgpu.enabled': true, 'javascript.options.wasm_js_promise_integration': true } }) : await pw.chromium.launch({ args: ['--enable-unsafe-webgpu', '--use-angle=metal'] });
const p = await b.newPage({ viewport: { width: 1200, height: 900 } }); const said = []; p.on('pageerror', (e) => said.push('page error ' + String(e).slice(0, 300))); p.on('console', (m) => m.type() === 'error' && said.push(m.text().slice(0, 200)));
await p.addInitScript(() => { window.shown = 0; window.turns = 0; const C = ImageBitmapRenderingContext.prototype, f = C.transferFromImageBitmap; C.transferFromImageBitmap = function (b) { window.shown++; return f.call(this, b); }; const r = window.requestAnimationFrame.bind(window); (function go() { window.turns++; r(go); })(); });
const frames = () => p.evaluate(() => [window.shown, window.turns]);
// up to the top, in as many turns of the wheel as it takes, and a while after
const toTop = async () => { for (let i = 0; i < 8 && (await top())[0] > 1; i++) { await p.mouse.wheel(0, -3000); await rest(); } await p.waitForTimeout(900); };
const ok = (what, good, more = '') => console.log(good ? '✓' : '✗', what, more);
const ready = (ms = 90000) => p.waitForFunction(() => document.querySelector('.jr-status, [class*=jr-]')?.closest('body').innerText.includes('Ready'), null, { timeout: ms });
const top = () => p.evaluate(() => { const s = document.querySelector('.jr-screen'); return [s.scrollTop, s.scrollHeight - s.clientHeight]; });
// where a scroll comes to rest
const rest = async () => { let a = -1, same = 0; for (let i = 0; i < 60 && same < 4; i++) { const t = (await top())[0]; same = Math.abs(t - a) < 1 ? same + 1 : 0; a = t; await p.waitForTimeout(100); } };
const entries = () => p.evaluate(() => [...document.querySelectorAll('.jr-entry')].map((e) => e.innerText));
const settle = async (ms = 60000) => { const t = Date.now(); let calm = 0; while (Date.now() - t < ms) { calm = await p.evaluate(() => !document.querySelector('.jr-waiting, .jr-spin')) ? calm + 1 : 0; if (calm > 6) return Date.now() - t; await p.waitForTimeout(100); } return -1; };
const enter = async (text) => { await p.locator('.jr-screen textarea').fill(text); await p.keyboard.press('Enter'); await p.waitForTimeout(250); await settle(); };
// the picture's pixels, a few hundred of them
const look = () => p.evaluate(() => { const c = [...document.querySelectorAll('canvas.jr-picture')].pop(); if (!c) return null; const o = new OffscreenCanvas(64, 36), x = o.getContext('2d'); x.drawImage(c, 0, 0, 64, 36); return [...x.getImageData(0, 0, 64, 36).data].join(); });
const differs = (a, b) => { if (!a || !b) return -1; const x = a.split(','), y = b.split(','); return x.reduce((n, v, i) => n + (Math.abs(v - y[i]) > 6), 0) / x.length; };
const box = async () => p.evaluate(() => { const c = [...document.querySelectorAll('canvas.jr-picture')].pop().getBoundingClientRect(), s = document.querySelector('.jr-screen').getBoundingClientRect(); return { x: c.x, y: c.y, w: c.width, h: c.height, top: s.y, bottom: s.bottom }; });
await p.goto(url, { waitUntil: 'load' }); await p.locator('.jr-screen').scrollIntoViewIfNeeded(); await ready();
await p.getByRole('button', { name: 'The GPU' }).click(); await p.waitForSelector('canvas.jr-picture', { timeout: 60000 }); await settle(); await p.waitForTimeout(1500);
const all = (await entries()).join('\n'); ok('the example ran', !/ERROR/.test(all), /ERROR/.test(all) ? all.slice(all.indexOf('ERROR'), all.indexOf('ERROR') + 500) : '');
const q = await box(); ok('the whole picture fits above the prompt', q.y >= q.top - 1 && q.y + q.h <= q.bottom, JSON.stringify(Object.values(q).map(Math.round))); await p.screenshot({ path: png });
let n0 = await frames(), a = await look(); await p.waitForTimeout(2000); let c = await look(), n1 = await frames(); console.log('  pictures and turns of the browser in 2 s:', n1[0] - n0[0], n1[1] - n0[1]); ok('it goes on by itself', differs(a, c) > 0.02, differs(a, c).toFixed(3));
await p.mouse.move(q.x + q.w * 0.2, q.y + q.h * 0.3); await p.waitForTimeout(300); a = await look(); await p.mouse.move(q.x + q.w * 0.8, q.y + q.h * 0.8, { steps: 8 }); await p.waitForTimeout(300); c = await look(); ok('it follows the mouse', differs(a, c) > 0.1, differs(a, c).toFixed(3));
let t0 = await top(); await p.mouse.wheel(0, -40); await rest(); let t1 = await top(); ok('a small scroll up stays', t1[0] < t0[0] && t1[0] > 0, `${t0} → ${t1}`);
await toTop(); t1 = await top(); ok('a long scroll up stays', t1[0] < 5, `${t1}`);
await p.mouse.wheel(0, 9000); await rest();
let t = Date.now(); await enter('1 + 1'); let last = (await entries()).pop(); ok('the prompt answers while it goes on', /\b2\b/.test(last.split('\n').slice(1).join(' ')), `${Date.now() - t} ms, ${JSON.stringify(last)}`);
a = await look(); await p.waitForTimeout(1200); ok('and the picture goes on after', differs(a, await look()) > 0.02);
await enter('animate((x, y, t) -> error("oh no"), image)'); last = (await entries()).pop(); ok('an error in it is said', /oh no/.test(last), JSON.stringify(last.slice(0, 120)));
await enter('n = Ref(0); animate((x, y, t) -> (n[] += 1; n[] > 30 && error("later"); julia!(WebGPUBackend())(image, t, 1f0; ndrange = size(image))), image)'); await p.waitForTimeout(3000); last = (await entries()).pop(); ok('an error in a later frame is said, and ends it', /later/.test(last), JSON.stringify(last.slice(-120)));
// a loop that draws, as in the example before: its reader scrolls up while it runs
await p.locator('.jr-screen textarea').fill('for a in 0:0.02:8\n julia!(WebGPUBackend())(image, Float32(a), 1f0; ndrange = size(image)); show_image(image)\nend'); await p.keyboard.press('Enter'); await p.waitForTimeout(1500);
const s = await p.locator('.jr-screen').boundingBox(); await p.mouse.move(s.x + 200, s.y + 200); t0 = await top(); await p.mouse.wheel(0, -30); await rest(); t1 = await top(); ok('while a loop runs, a small scroll up stays', t1[0] < t0[0] - 10, `${t0} → ${t1}`);
await toTop(); ok('and a long one', (await top())[0] < 30, `${await top()}`);
await settle(); ok('no errors on the page', !said.length, said.slice(0, 4).join(' | ')); await b.close();
