import { createRequire } from 'node:module'; import fs from 'node:fs'; const { chromium } = createRequire(process.env.PLAYWRIGHT_FROM)('playwright'), D = new URL('.', import.meta.url).pathname;
const b = await chromium.launch({ args: ['--enable-unsafe-webgpu', '--use-angle=metal'] }), p = await b.newPage({ viewport: { width: 768, height: 512 } }), T = { mjs: 'text/javascript', html: 'text/html', wasm: 'application/wasm' };
p.on('console', (m) => console.log('console', m.text().slice(0, 300)));
await p.route('**/*', (r) => { const f = D + new URL(r.request().url()).pathname.slice(1); return fs.existsSync(f) ? r.fulfill({ contentType: T[f.split('.').pop()], body: fs.readFileSync(f) }) : r.fulfill({ status: 404 }); });
await p.goto('http://localhost/demo.html'); await p.waitForFunction(() => window.result, null, { timeout: 40000 }); console.log(JSON.stringify(await p.evaluate(() => window.result))); await p.screenshot({ path: D + 'demo.png' }); await b.close();
