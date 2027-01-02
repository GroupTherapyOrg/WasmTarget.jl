// The race's other side: the same Julia functions compiled ahead of time to WebAssembly, on one thread.
import { makeJuliaHost } from './julia_host.mjs';
const W = 768, H = 512, pixels = new Uint32Array(W * H), at = new URL('.', import.meta.url);
let x = null, values = [0.037, 0.06], going = false, looping = false, steps = 0, ms = 0;
const screen = { four(i, a, b, c, d) { pixels[i] = a; pixels[i + 1] = b; pixels[i + 2] = c; pixels[i + 3] = d; } };
const ready = (async () => {
  const mod = await WebAssembly.compileStreaming(fetch(new URL('race_cpu.wasm', at)), { builtins: ['js-string'] }), host = makeJuliaHost(mod);
  const inst = await WebAssembly.instantiate(mod, { ...host.imports, screen }); host.bind(inst); x = inst.exports; x.start(W, H, 0);
})();
async function loop() {
  looping = true;
  while (going) {
    const t = performance.now(); let k = 0;
    do { x.frame(1, ...values); k++; } while (performance.now() - t < 60);
    const one = (performance.now() - t) / k; ms = ms ? 0.8 * ms + 0.2 * one : one; steps += k;
    x.show_(); const copy = pixels.slice().buffer; postMessage({ pixels: copy, steps, ms }, [copy]);
    await new Promise((r) => setTimeout(r));
  }
  looping = false;
}
onmessage = async ({ data: m }) => {
  try {
    await ready;
    if (m.touch) return x.touch_(...m.touch);
    if (m.again) { steps = 0; return x.start(W, H, 0); }
    values = m.values; going = m.going; if (going && !looping) loop();
  } catch (e) { postMessage({ error: String(e.message ?? e) }); }
};
