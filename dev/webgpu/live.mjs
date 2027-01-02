// A browser's WebGPU for a native Julia: commands on standard input, one JSON line each, answers on standard output.
import { createRequire } from 'node:module'; import readline from 'node:readline';
const { chromium } = createRequire(process.env.PLAYWRIGHT_FROM ?? import.meta.url)('playwright');
const browser = await chromium.launch({ args: ['--enable-unsafe-webgpu', '--use-angle=metal'] });
const page = await browser.newPage(); await page.route('**/*', (r) => r.fulfill({ contentType: 'text/html', body: '<p>' })); await page.goto('http://localhost/');
await page.evaluate(async () => {
  const a = await navigator.gpu.requestAdapter(), most = Object.fromEntries(["maxComputeWorkgroupStorageSize", "maxStorageBufferBindingSize", "maxBufferSize"].map((n) => [n, a.limits[n]])), d = await a.requestDevice({ requiredLimits: most }), S = GPUBufferUsage; let heap = null; const made = new Map(), errors = [];
  d.addEventListener('uncapturederror', (e) => errors.push(e.error.message));
  const un = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
  const layout = d.createBindGroupLayout({ entries: [{ binding: 0, visibility: 4, buffer: { type: 'read-only-storage' } }, { binding: 1, visibility: 4, buffer: { type: 'storage' } }] }), whole = d.createPipelineLayout({ bindGroupLayouts: [layout] });
  globalThis.ops = {
    resize({ words }) { const n = d.createBuffer({ size: 4 * words, usage: S.STORAGE | S.COPY_SRC | S.COPY_DST }); if (heap) { const e = d.createCommandEncoder(); e.copyBufferToBuffer(heap, 0, n, 0, heap.size); d.queue.submit([e.finish()]); } heap = n; },
    write({ at, data }) { d.queue.writeBuffer(heap, 4 * at, un(data)); },
    async run({ key, code, args, items, groups }) {
      const k = key + items; let p = made.get(k);
      if (!p) { const module = d.createShaderModule({ code }); const bad = (await module.getCompilationInfo()).messages.filter((m) => m.type === 'error').map((m) => `line ${m.lineNum}: ${m.message} | ${code.split('\n')[m.lineNum - 1]}`); if (bad.length) return { error: bad.slice(0, 3).join('\n') };
        p = d.createComputePipeline({ layout: whole, compute: { module, entryPoint: 'main', constants: { size_x: items[0], size_y: items[1], size_z: items[2] } } }); made.set(k, p); }
      const ab = un(args), A = d.createBuffer({ size: ab.length, usage: S.STORAGE | S.COPY_DST }); d.queue.writeBuffer(A, 0, ab);
      const e = d.createCommandEncoder(), s = e.beginComputePass(); s.setPipeline(p); s.setBindGroup(0, d.createBindGroup({ layout, entries: [{ binding: 0, resource: { buffer: A } }, { binding: 1, resource: { buffer: heap } }] })); s.dispatchWorkgroups(...groups); s.end(); d.queue.submit([e.finish()]);
    },
    async read({ at, words }) {
      const R = d.createBuffer({ size: 4 * words, usage: S.MAP_READ | S.COPY_DST }), e = d.createCommandEncoder(); e.copyBufferToBuffer(heap, 4 * at, R, 0, 4 * words); d.queue.submit([e.finish()]); await R.mapAsync(1);
      const b = new Uint8Array(R.getMappedRange()); let t = ''; for (let i = 0; i < b.length; i += 32768) t += String.fromCharCode(...b.subarray(i, i + 32768)); R.destroy(); return errors.length ? { error: errors.splice(0).join('\n') } : { data: btoa(t) };
    },
  };
});
console.log('ready');
for await (const line of readline.createInterface({ input: process.stdin })) { const c = JSON.parse(line); const r = (await page.evaluate((c) => ops[c.op](c), c)) ?? {}; console.log(r.error ? 'E' + JSON.stringify(r.error) : 'D' + (r.data ?? '')); }
await browser.close();
