// Runs the compiled runtime away from the page's own thread, so that a long program does not stop the page.
import { makeJuliaHost } from './julia_host.mjs';
import { makeFast } from './fast.mjs';
let text = new TextDecoder();
let exports, host, kept = null;
const say = (kind, value, id) => postMessage({ kind, value, id });
const write = (s) => { if (kept !== null) kept += s; else say('output', s); };

function give(bytes) {
  exports.reserve(BigInt(bytes.length));
  const padded = new Uint8Array((bytes.length + 7) & ~7);
  padded.set(bytes);
  const words = new BigInt64Array(padded.buffer);
  for (let i = 0; i < words.length; i++) exports.put(BigInt(8 * i), words[i]);
}

// a file from the network, for a program that waits for it: a worker may
function read(url) {
  const r = new XMLHttpRequest();
  r.open('GET', url, false);
  r.responseType = 'arraybuffer';
  r.timeout = 30000;
  try { r.send(); } catch { return null; }
  return r.status === 200 ? new Uint8Array(r.response) : null;
}

async function start() {
  const from = performance.now();
  const image = fetch('./julia.image.gz').then((r) => {
    if (!r.ok) throw new Error(`julia.image.gz: ${r.status}`);
    const size = Number(r.headers.get('content-length')) || 0;
    let had = 0;
    const counted = r.body.pipeThrough(new TransformStream({
      transform(part, to) { had += part.length; if (size) say('loading', had / size); to.enqueue(part); },
    }));
    return new Response(counted.pipeThrough(new DecompressionStream('gzip'))).arrayBuffer();
  });
  // Julia's own compiler, written ahead for this image; a page without it runs the same, more slowly
  const compiler = WebAssembly.compileStreaming(fetch('./compiler.wasm')).catch(() => null);
  const module = await WebAssembly.compileStreaming(fetch('./page.wasm'), { builtins: ['js-string'] });
  host = makeJuliaHost(module, {
    write: (fd, bytes) => write(text.decode(bytes, { stream: true })),
    print: (line) => write(line + '\n'),
  });
  const fast = makeFast(read, (urls) => say('ahead', urls));
  const instance = await WebAssembly.instantiate(module, { ...host.imports, ...fast.imports });
  host.bind(instance);
  fast.bind(instance);
  exports = instance.exports;
  const bytes = new Uint8Array(await image), ahead = await compiler;
  if (ahead) fast.whole(ahead, bytes.length);
  give(bytes);
  exports.boot();
  exports.compile_after(20000n);
  kept = '';
  await run('run_source', 'using InteractiveUtils');       // (as Julia's own prompt does)
  kept = null;
  say('ready', performance.now() - from);
}
const started = start().catch((e) => say('broken', String(e)));

const run = async (what, source) => {
  give(new TextEncoder().encode(source));
  host.tasks ? await host.call(exports[what]) : exports[what]();
};
// one request at a time: `run` shows what the program prints and its value, `ask` gives back the value's text
let last = started;
onmessage = ({ data: { kind, source, id } }) => {
  last = last.then(async () => {
    if (!exports) return;
    const from = performance.now();
    if (kind === 'ask') kept = '';
    try { await run(kind === 'ask' ? 'run_source' : 'run_prompt', source); } catch (e) {
      write(`\nThe runtime stopped: ${e.message ?? e}`);
    }
    const value = kind === 'ask' ? kept : performance.now() - from;
    kept = null;
    say(kind === 'ask' ? 'answer' : 'done', value, id);
  });
};
