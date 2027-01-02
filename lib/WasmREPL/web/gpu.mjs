// The GPU as a library of the page's Julia: what the package WasmGPU calls by `ccall`. Nothing here waits, for a program in the page cannot: reading
// back draws the buffer on a canvas and takes its pixels, as TensorFlow.js does (tfjs-backend-webgpu, readSyncGPUBuffer).
const LIMITS = ['maxComputeWorkgroupStorageSize', 'maxStorageBufferBindingSize', 'maxBufferSize'];
const ROOM = 1 << 20, MOST = 16384;                          // the arguments of many runs, in one buffer
const SIDE = 512, TILE = SIDE * SIDE;                        // the canvas a buffer is read by, and its words

// `show(bitmap)`: where a picture goes; `setLive(f)`: what gives the last one's next frame, or null; `said(text)`: what that says
export async function makeGPU(show, setLive = () => {}, said = () => {}) {
  const adapter = await navigator.gpu?.requestAdapter({ powerPreference: 'high-performance' });
  if (!adapter) throw new Error('This browser has no WebGPU. Recent versions of Chrome, Edge, Safari and Firefox have it.');
  const device = await adapter.requestDevice({ requiredLimits: Object.fromEntries(LIMITS.map((n) => [n, adapter.limits[n]])) });
  const U = GPUBufferUsage, C = GPUShaderStage.COMPUTE, errors = [], pipelines = new Map(), text = new TextDecoder();
  device.addEventListener('uncapturederror', (e) => errors.push(e.error.message));
  device.lost.then((l) => errors.push('the GPU was lost: ' + l.message));
  const layout = device.createBindGroupLayout({ entries: [{ binding: 0, visibility: C, buffer: { type: 'read-only-storage', hasDynamicOffset: true } }, { binding: 1, visibility: C, buffer: { type: 'storage' } }] });
  const whole = device.createPipelineLayout({ bindGroupLayouts: [layout] }), step = device.limits.minStorageBufferOffsetAlignment;
  const args = device.createBuffer({ size: ROOM, usage: U.STORAGE | U.COPY_DST });
  let heap = null, group = null, at = 0, encoder = null, pass = null, message = '';
  const enc = () => encoder ??= device.createCommandEncoder(), endPass = () => { pass?.end(); pass = null; };
  const flush = () => { endPass(); if (encoder) device.queue.submit([encoder.finish()]); encoder = null; at = 0; };

  // the memory a call's strings and arrays are copied into, all free again after it
  const memory = new WebAssembly.Memory({ initial: 16 });
  let top = 16, live = 0;
  const malloc = (n) => { const p = top; top += (Number(n) + 15) & ~15; live++; const need = top - memory.buffer.byteLength; if (need > 0) memory.grow(Math.ceil(need / 65536) + 64); return BigInt(p); };
  const free = (p) => { if (p && --live <= 0) { live = 0; top = 16; } };
  const words = (p, n) => new Uint32Array(memory.buffer, Number(p), n);
  // 0, or 1 with `message` for the program to raise
  const tried = (f) => { try { f(); } catch (e) { errors.push(e.message ?? String(e)); } if (!errors.length) return 0; message = 'WebGPU: ' + errors.splice(0).join('\n'); return 1; };

  // A canvas holds colors with their alpha multiplied in, which loses bits of them: one that is opaque gives the colors, another the alpha.
  let eyes = null;
  function read(from, to, n) {
    flush();
    eyes ??= ['opaque', 'premultiplied'].map((alphaMode) => {
      const canvas = new OffscreenCanvas(SIDE, SIDE), context = canvas.getContext('webgpu');
      context.configure({ device, format: 'bgra8unorm', usage: GPUTextureUsage.COPY_DST, alphaMode });
      return { canvas, context, pen: new OffscreenCanvas(SIDE, SIDE).getContext('2d', { willReadFrequently: true }) };
    });
    const rows = device.createBuffer({ size: 4 * TILE, usage: U.COPY_SRC | U.COPY_DST });
    for (let done = 0; done < n; done += TILE) {
      const k = Math.min(TILE, n - done), h = Math.ceil(k / SIDE);
      const [colors, alpha] = eyes.map(({ canvas, context, pen }) => {
        const e = device.createCommandEncoder();
        e.copyBufferToBuffer(heap, 4 * (from + done), rows, 0, 4 * k);
        e.copyBufferToTexture({ buffer: rows, bytesPerRow: 4 * SIDE }, { texture: context.getCurrentTexture() }, [SIDE, h]);
        device.queue.submit([e.finish()]);
        pen.clearRect(0, 0, SIDE, h); pen.drawImage(canvas, 0, 0);
        return pen.getImageData(0, 0, SIDE, h).data;
      });
      const out = new Uint8Array(memory.buffer, to + 4 * done, 4 * k);
      for (let i = 0; i < 4 * k; i += 4) { out[i] = colors[i + 2]; out[i + 1] = colors[i + 1]; out[i + 2] = colors[i]; out[i + 3] = alpha[i + 3]; }
    }
    rows.destroy();
  }

  // A worker sleeps where it waits on memory that is shared, which any page can make this way; one that cannot spins
  let bed; try { bed = new Int32Array(new WebAssembly.Memory({ initial: 1, maximum: 1, shared: true }).buffer); } catch { }
  const sleep = (ms) => { const from = performance.now(); if (bed && ms >= 1) try { Atomics.wait(bed, 0, 0, ms); } catch { bed = null; } while (performance.now() - from < ms); };

  let screen = null, last = 0, unfinished = 0;
  function draw(from, w, h) {
    if (!screen) {
      const format = navigator.gpu.getPreferredCanvasFormat(), canvas = new OffscreenCanvas(w, h), context = canvas.getContext('webgpu');
      const module = device.createShaderModule({ code: `
@group(0) @binding(0) var<uniform> size: vec4<u32>;
@group(0) @binding(1) var<storage, read> heap: array<u32>;
@vertex fn corner(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> { return vec4<f32>(f32(i & 1u) * 4.0 - 1.0, f32(i >> 1u) * 4.0 - 1.0, 0.0, 1.0); }
@fragment fn color(@builtin(position) p: vec4<f32>) -> @location(0) vec4<f32> { return unpack4x8unorm(heap[size.x + u32(p.x) + u32(p.y) * size.y]); }` });
      screen = { canvas, context, format, size: device.createBuffer({ size: 16, usage: U.UNIFORM | U.COPY_DST }), pipeline: device.createRenderPipeline({ layout: 'auto', vertex: { module, entryPoint: 'corner' }, fragment: { module, entryPoint: 'color', targets: [{ format }] } }) };
    }
    const { canvas, context, format, size, pipeline } = screen;
    flush(); device.queue.writeBuffer(size, 0, new Uint32Array([from, w, h, 0]));
    if (canvas.width !== w) canvas.width = w; if (canvas.height !== h) canvas.height = h;
    context.configure({ device, format });                     // each time: Firefox forgets it where the picture is taken (transferToImageBitmap)
    const p = enc().beginRenderPass({ colorAttachments: [{ view: context.getCurrentTexture().createView(), loadOp: 'clear', storeOp: 'store' }] });
    p.setPipeline(pipeline); p.setBindGroup(0, device.createBindGroup({ layout: pipeline.getBindGroupLayout(0), entries: [{ binding: 0, resource: { buffer: size } }, { binding: 1, resource: { buffer: heap } }] }));
    p.draw(3); p.end(); flush();
    show(canvas.transferToImageBitmap());
    // What draws goes no faster than a screen shows, and a few pictures ahead of the GPU at most: then one word is read, which waits for what came before.
    // (Not each time: Firefox waits for a read in a loop of its own, and takes a worker that does for idle. See worker.js)
    unfinished++; device.queue.onSubmittedWorkDone().then(() => { unfinished--; });
    if (unfinished > 4) read(from, 0, 1);
    sleep(15 - (performance.now() - last)); last = performance.now();
  }

  const exports = {
    // (where the page puts the functions of Julia's that are given to this library)
    __indirect_function_table: new WebAssembly.Table({ initial: 1, element: 'anyfunc' }),
    memory, malloc: (n) => malloc(n), free: (p) => free(p),
    gpu_resize: (n) => {                                     // the heap has n words; what it held stays
      flush();
      const next = device.createBuffer({ size: 4 * n, usage: U.STORAGE | U.COPY_SRC | U.COPY_DST });
      if (heap) { enc().copyBufferToBuffer(heap, 0, next, 0, heap.size); flush(); heap.destroy(); }
      heap = next; group = device.createBindGroup({ layout, entries: [{ binding: 0, resource: { buffer: args, size: MOST } }, { binding: 1, resource: { buffer: heap } }] });
    },
    gpu_write: (to, p, n) => { flush(); device.queue.writeBuffer(heap, 4 * to, words(p, n)); },
    gpu_read: (from, p, n) => tried(() => read(from, Number(p), n)),
    gpu_pipeline: (key, p, size, x, y, z) => tried(() => {
      const code = text.decode(new Uint8Array(memory.buffer, Number(p), size));
      pipelines.set(key, device.createComputePipeline({ layout: whole, compute: { module: device.createShaderModule({ code }), entryPoint: 'main', constants: { size_x: x, size_y: y, size_z: z } } }));
    }),
    gpu_run: (key, p, n, x, y, z) => tried(() => {
      if (4 * n > MOST) throw new Error(`the arguments of a kernel take ${4 * n} bytes, and the most is ${MOST}`);
      if (at + MOST > ROOM) flush();
      device.queue.writeBuffer(args, at, words(p, n));
      pass ??= enc().beginComputePass();
      pass.setPipeline(pipelines.get(key)); pass.setBindGroup(0, group, [at]); pass.dispatchWorkgroups(x, y, z);
      at += Math.ceil(4 * n / step) * step;
    }),
    gpu_draw: (from, w, h) => tried(() => draw(from, w, h)),
    gpu_live: (f) => setLive(f ? exports.__indirect_function_table.get(Number(f)) : null),
    gpu_said: (p, n) => said(text.decode(new Uint8Array(memory.buffer, Number(p), n))),
    gpu_message: () => { const b = new TextEncoder().encode(message), p = Number(malloc(b.length + 1)); live--; new Uint8Array(memory.buffer, p, b.length + 1).set([...b, 0]); return BigInt(p); },
  };
  return { flush, library: { name: 'webgpu', exports: () => exports } };
}
