import { createRequire } from 'node:module'; import fs from 'node:fs';
const { chromium } = createRequire(process.env.PLAYWRIGHT_FROM ?? import.meta.url)('playwright');
const D = new URL('./out/', import.meta.url).pathname, cases = JSON.parse(fs.readFileSync(D + 'cases.json'));
const b64 = (f) => fs.readFileSync(D + f).toString('base64');
const browser = await chromium.launch({ args: ['--enable-unsafe-webgpu', '--use-angle=metal'] });
const page = await browser.newPage(); await page.route('**/*', (r) => r.fulfill({ contentType: 'text/html', body: '<p>' })); await page.goto('http://localhost/');
const input = { heap: b64('heap.bin'), cases: cases.map((c) => ({ ...c, code: fs.readFileSync(D + c.name + '.wgsl', 'utf8'), args: b64(c.name + '.args'), want: b64(c.name + '.want') })) };
const out = await page.evaluate(async ({ heap, cases }) => {
  const un = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0)), log = [];
  const a = await navigator.gpu.requestAdapter(), d = await a.requestDevice(); const bytes = un(heap), S = GPUBufferUsage;
  const layout = d.createBindGroupLayout({ entries: [{ binding: 0, visibility: 4, buffer: { type: 'read-only-storage' } }, { binding: 1, visibility: 4, buffer: { type: 'storage' } }] });
  for (const c of cases) {
    d.pushErrorScope('validation');
    const H = d.createBuffer({ size: bytes.length, usage: S.STORAGE | S.COPY_SRC | S.COPY_DST }); d.queue.writeBuffer(H, 0, bytes);
    const ab = un(c.args), A = d.createBuffer({ size: Math.max(16, ab.length), usage: S.STORAGE | S.COPY_DST }); d.queue.writeBuffer(A, 0, ab);
    const mod = d.createShaderModule({ code: c.code }); const info = (await mod.getCompilationInfo()).messages.filter((m) => m.type === 'error').slice(0, 2).map((m) => `${m.lineNum}: ${m.message} | ${c.code.split('\n')[m.lineNum - 1]}`);
    if (info.length) { log.push(`${c.name.padEnd(10)} REFUSED BY THE BROWSER ${info.join(' ;; ')}`); await d.popErrorScope(); continue; }
    const t0 = performance.now(); const p = d.createComputePipeline({ layout: d.createPipelineLayout({ bindGroupLayouts: [layout] }), compute: { module: mod, entryPoint: 'main', constants: { size_x: c.items[0], size_y: c.items[1], size_z: c.items[2] } } });
    const g = d.createBindGroup({ layout, entries: [{ binding: 0, resource: { buffer: A } }, { binding: 1, resource: { buffer: H } }] });
    const e = d.createCommandEncoder(), s = e.beginComputePass(); s.setPipeline(p); s.setBindGroup(0, g); s.dispatchWorkgroups(...c.groups); s.end();
    const want = un(c.want), R = d.createBuffer({ size: 4 + want.length, usage: S.MAP_READ | S.COPY_DST }); e.copyBufferToBuffer(H, 0, R, 0, 4); e.copyBufferToBuffer(H, 4 * c.at, R, 4, want.length); d.queue.submit([e.finish()]);
    const err = await d.popErrorScope(); if (err) { log.push(`${c.name.padEnd(10)} ERROR ${err.message.slice(0, 400)}`); continue; }
    await R.mapAsync(1); const ms = performance.now() - t0, r = R.getMappedRange().slice(0), flag = new Uint32Array(r, 0, 1)[0];
    const F = /Float32/.test(c.type), x = F ? new Float32Array(r.slice(4)) : new Uint32Array(r.slice(4)), y = F ? new Float32Array(want.buffer) : new Uint32Array(want.buffer);
    let same = 0, worst = 0; for (let i = 0; i < x.length; i++) { if (Object.is(x[i], y[i])) same++; else worst = Math.max(worst, F ? Math.abs(x[i] - y[i]) / Math.max(Math.abs(y[i]), 1e-6) : 1); }
    log.push(`${c.name.padEnd(10)} ${same} of ${x.length} equal, largest relative difference ${worst.toExponential(1)}, error flag ${flag}, ${ms.toFixed(1)} ms with making the pipeline`);
  }
  return log;
}, input);
console.log(out.join('\n')); await browser.close();
