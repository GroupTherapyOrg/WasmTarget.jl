// Runs the compiled runtime away from the page's own thread, so that a long program does not stop the page.
import { makeJuliaHost } from './julia_host.mjs';
const text = new TextDecoder();
let exports, host;
const say = (kind, value) => postMessage({ kind, value });

function give(bytes) {
  exports.reserve(BigInt(bytes.length));
  const padded = new Uint8Array((bytes.length + 7) & ~7);
  padded.set(bytes);
  const words = new BigInt64Array(padded.buffer);
  for (let i = 0; i < words.length; i++) exports.put(BigInt(8 * i), words[i]);
}

async function start() {
  const from = performance.now();
  const image = fetch('./julia.image.gz').then((r) => {
    if (!r.ok) throw new Error(`julia.image.gz: ${r.status}`);
    return new Response(r.body.pipeThrough(new DecompressionStream('gzip'))).arrayBuffer();
  });
  const module = await WebAssembly.compileStreaming(fetch('./page.wasm'), { builtins: ['js-string'] });
  host = makeJuliaHost(module, {
    write: (fd, bytes) => say('output', text.decode(bytes, { stream: true })),
    print: (line) => say('output', line + '\n'),
  });
  const instance = await WebAssembly.instantiate(module, host.imports);
  host.bind(instance);
  exports = instance.exports;
  give(new Uint8Array(await image));
  exports.boot();
  say('ready', performance.now() - from);
}

const started = start().catch((e) => say('broken', String(e)));
onmessage = async ({ data }) => {
  await started;
  if (!exports) return;
  const from = performance.now();
  try {
    give(new TextEncoder().encode(data));
    host.tasks ? await host.call(exports.run_prompt) : exports.run_prompt();
  } catch (e) {
    say('output', `\nThe runtime stopped: ${e.message ?? e}`);
  }
  say('done', performance.now() - from);
};
