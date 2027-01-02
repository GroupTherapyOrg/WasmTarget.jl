// What a compiled program asks of the browser's GPU: the JavaScript module "webgpu". Everything but reading back returns at once: the
// browser queues it. Reading waits, so a program that reads is called through WebAssembly.promising (`call` below).
//
//   const gpu = await makeWebGPU();
//   const { instance } = await WebAssembly.instantiate(bytes, { ...imports, webgpu: gpu.imports }, { builtins: ['js-string'] });
//   const result = await gpu.call(instance.exports.main, ...args);
const FEATURES = ['timestamp-query'];
const LIMITS = ['maxComputeWorkgroupStorageSize', 'maxStorageBufferBindingSize', 'maxBufferSize'];

export async function makeWebGPU(given = {}) {
  let device = given.device;
  if (!device) {
    const adapter = await globalThis.navigator?.gpu?.requestAdapter({ powerPreference: 'high-performance' });
    if (!adapter) throw new Error('this browser has no WebGPU');
    device = await adapter.requestDevice({ requiredFeatures: FEATURES.filter((f) => adapter.features.has(f)), requiredLimits: Object.fromEntries(LIMITS.map((n) => [n, adapter.limits[n]])) });
  }
  const U = GPUBufferUsage, errors = [], pipelines = new Map(), count = { runs: 0, pipelines: 0, written: 0, read: 0, reads: 0 };
  device.addEventListener('uncapturederror', (e) => errors.push(e.error.message));
  device.lost.then((l) => { if (l.reason !== 'destroyed') errors.push('the GPU was lost: ' + l.message); });
  const layout = device.createBindGroupLayout({ entries: [
    { binding: 0, visibility: GPUShaderStage.COMPUTE, buffer: { type: 'read-only-storage', hasDynamicOffset: true } },
    { binding: 1, visibility: GPUShaderStage.COMPUTE, buffer: { type: 'storage' } }] });
  const whole = device.createPipelineLayout({ bindGroupLayouts: [layout] });
  const STEP = device.limits.minStorageBufferOffsetAlignment, ROOM = 1 << 20, MOST = 16384;   // arguments of many runs in one buffer
  const given_ = new Uint32Array(ROOM / 4), args = device.createBuffer({ size: ROOM, usage: U.STORAGE | U.COPY_DST });
  let heap = null, group = null, at = 0, encoder = null, pass = null;
  // what the program hands over, a word at a time
  let words = new Uint32Array(1 << 16), n = 0;
  const grow = (k) => { if (k > words.length) { const w = new Uint32Array(Math.max(k, 2 * words.length)); w.set(words); words = w; } };
  let got = new Uint32Array(0), gotF = new Float32Array(0);

  // The GPU's own clock, for whoever asks with `time`: a browser may say that work is done long after it is (Firefox looks every 100 ms).
  const clock = device.features.has('timestamp-query') ? { set: device.createQuerySet({ type: 'timestamp', count: 2 }), at: device.createBuffer({ size: 16, usage: U.QUERY_RESOLVE | U.COPY_SRC }), on: false, first: true } : null;
  const beginPass = () => {
    if (!clock?.on) return enc().beginComputePass();
    const w = { querySet: clock.set, endOfPassWriteIndex: 1 }; if (clock.first) { w.beginningOfPassWriteIndex = 0; clock.first = false; } return enc().beginComputePass({ timestampWrites: w });
  };
  const endPass = () => { if (pass) { pass.end(); pass = null; } };
  const flush = () => { endPass(); if (at) device.queue.writeBuffer(args, 0, given_, 0, at / 4); if (encoder) { device.queue.submit([encoder.finish()]); encoder = null; } at = 0; };
  const enc = () => encoder ??= device.createCommandEncoder();
  const bind = () => { group = device.createBindGroup({ layout, entries: [{ binding: 0, resource: { buffer: args, size: MOST } }, { binding: 1, resource: { buffer: heap } }] }); };

  let screen = null;
  if (given.canvas) {
    const context = given.canvas.getContext('webgpu'), format = navigator.gpu.getPreferredCanvasFormat(); context.configure({ device, format });
    const module = device.createShaderModule({ code: `
@group(0) @binding(0) var<uniform> size: vec4<u32>;
@group(0) @binding(1) var<storage, read> heap: array<u32>;
@vertex fn corner(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> { return vec4<f32>(f32(i & 1u) * 4.0 - 1.0, f32(i >> 1u) * 4.0 - 1.0, 0.0, 1.0); }
@fragment fn colour(@builtin(position) p: vec4<f32>) -> @location(0) vec4<f32> { return unpack4x8unorm(heap[size.x + u32(p.x) + u32(p.y) * size.y]); }` });
    screen = { context, size: device.createBuffer({ size: 16, usage: U.UNIFORM | U.COPY_DST }), pipeline: device.createRenderPipeline({ layout: 'auto', vertex: { module, entryPoint: 'corner' }, fragment: { module, entryPoint: 'colour', targets: [{ format }] } }) };
  }

  const imports = {
    resize(k) {                                            // the heap has k words; what it held stays
      flush();
      const next = device.createBuffer({ size: 4 * k, usage: U.STORAGE | U.COPY_SRC | U.COPY_DST });
      if (heap) { enc().copyBufferToBuffer(heap, 0, next, 0, heap.size); flush(); heap.destroy(); }
      heap = next; bind();
    },
    begin(k) { grow(k); n = 0; },
    put(x) { words[n++] = x; },
    put2(x, y) { words[n] = x; words[n + 1] = y; n += 2; },
    put4(x, y, z, w) { words[n] = x; words[n + 1] = y; words[n + 2] = z; words[n + 3] = w; n += 4; },
    write(to) { flush(); device.queue.writeBuffer(heap, 4 * to, words, 0, n); count.written += 4 * n; },
    known(key) { return pipelines.has(key) ? 1 : 0; },
    pipeline(key, code, x, y, z) {
      const module = device.createShaderModule({ code });
      pipelines.set(key, device.createComputePipeline({ layout: whole, compute: { module, entryPoint: 'main', constants: { size_x: x, size_y: y, size_z: z } } })); count.pipelines++;
    },
    run(key, x, y, z) {
      const size = 4 * n; if (size > MOST) throw new Error('the arguments of a kernel take ' + size + ' bytes; the most is ' + MOST);
      if (at + MOST > ROOM) flush();
      given_.set(words.subarray(0, n), at / 4);
      pass ??= beginPass();
      pass.setPipeline(pipelines.get(key)); pass.setBindGroup(0, group, [at]); pass.dispatchWorkgroups(x, y, z);
      at += Math.ceil(size / STEP) * STEP; count.runs++;
    },
    draw(from, w, h) {                                     // w × h words 0xAABBGGRR of the heap, on the canvas
      if (!screen) throw new Error('makeWebGPU({ canvas }) says where to draw');
      endPass(); device.queue.writeBuffer(screen.size, 0, new Uint32Array([from, w, h, 0])); if (given.canvas.width !== w) given.canvas.width = w; if (given.canvas.height !== h) given.canvas.height = h;
      const p = enc().beginRenderPass({ colorAttachments: [{ view: screen.context.getCurrentTexture().createView(), loadOp: 'clear', storeOp: 'store' }] });
      p.setPipeline(screen.pipeline); p.setBindGroup(0, device.createBindGroup({ layout: screen.pipeline.getBindGroupLayout(0), entries: [{ binding: 0, resource: { buffer: screen.size } }, { binding: 1, resource: { buffer: heap } }] }));
      p.draw(3); p.end(); flush();
    },
    read: null, get(i) { return got[i]; }, flag() { return flag; },
  };
  // Reading: the words, and with them the heap's first, where a kernel leaves word of an error. (the small reads of a solver's sums use one buffer again and again)
  const LITTLE = 1024, readable = (size) => device.createBuffer({ size, usage: U.MAP_READ | U.COPY_DST }); let little = null, flag = 0;
  async function read(from, k) {
    const size = 4 * (k + 1), small = size <= LITTLE, b = small ? little ?? readable(LITTLE) : readable(size); if (small) little = null;
    endPass(); enc().copyBufferToBuffer(heap, 4 * from, b, 4, 4 * k); enc().copyBufferToBuffer(heap, 0, b, 0, 4); flush();
    let here = false; const mapped = b.mapAsync(GPUMapMode.READ, 0, size).then(() => { here = true; });
    const nudge = () => { if (!here) { device.queue.submit([]); setTimeout(nudge, 1); } }; setTimeout(nudge, 0);   // (Firefox looks for answers when something is submitted, else every 100 ms)
    await mapped; const all = new Uint32Array(b.getMappedRange(0, size).slice(0)); flag = all[0]; got = all.subarray(1); count.read += 4 * k; count.reads++;
    if (small && !little) { b.unmap(); little = b; } else b.destroy();
    if (errors.length) throw new Error('WebGPU: ' + errors.splice(0).join('\n'));
  }
  imports.read = new WebAssembly.Suspending(read);
  return {
    imports, device, count,
    call(f, ...a) { return WebAssembly.promising(f)(...a).then((r) => { flush(); return r; }, (e) => { flush(); throw e; }); },
    flush, done: () => { flush(); return device.queue.onSubmittedWorkDone(); },
    // Runs `f`, which starts kernels and returns at once, and answers how many ms the GPU had for them: a promise, to go on without. null where
    // the GPU has no clock.
    time(f) {
      if (!clock || clock.on) { f(); return null; }
      flush(); clock.on = clock.first = true; f(); clock.on = false; endPass(); if (clock.first) return null;
      const b = device.createBuffer({ size: 16, usage: U.MAP_READ | U.COPY_DST }), e = enc(); e.resolveQuerySet(clock.set, 0, 2, clock.at, 0); e.copyBufferToBuffer(clock.at, 0, b, 0, 16); flush();
      return b.mapAsync(GPUMapMode.READ).then(() => { const [x, y] = new BigUint64Array(b.getMappedRange().slice(0)); b.destroy(); return Number(y - x) / 1e6; });
    },
    heap: () => heap,
  };
}
