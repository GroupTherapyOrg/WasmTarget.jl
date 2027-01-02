// A GPU that runs nothing and reads zeros, as Dawn's null backend: what the package WasmGPU calls (web/gpu.mjs) while its file is made, where there
// is no browser. Its workload then goes the way a program does, and the code for that is in the file.
export function nullGPU() {
  const memory = new WebAssembly.Memory({ initial: 16 });
  let top = 16, live = 0;
  const malloc = (n) => {
    const p = top; top += (Number(n) + 15) & ~15; live++;
    const need = top - memory.buffer.byteLength; if (need > 0) memory.grow(Math.ceil(need / 65536) + 64);
    return BigInt(p);
  };
  const exports = {
    __indirect_function_table: new WebAssembly.Table({ initial: 1, element: 'anyfunc' }),
    memory, malloc, free: (p) => { if (p && --live <= 0) { live = 0; top = 16; } },
    // (with the arguments of the browser's: a call is held to how many a function takes)
    gpu_resize: (n) => {}, gpu_write: (to, p, n) => {}, gpu_pipeline: (key, p, size, x, y, z) => 0, gpu_run: (key, p, n, x, y, z) => 0, gpu_draw: (from, w, h) => 0, gpu_live: (f) => {}, gpu_said: (p, n) => {},
    gpu_read: (from, p, n) => { new Uint32Array(memory.buffer, Number(p), n).fill(0); return 0; },
    gpu_message: () => { const p = malloc(1); new Uint8Array(memory.buffer)[Number(p)] = 0; return p; },
  };
  return { name: 'webgpu', exports: () => exports };
}
