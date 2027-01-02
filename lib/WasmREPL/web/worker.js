// Runs the compiled runtime away from the page's own thread, so that a long program does not stop the page.
import { makeJuliaHost } from './julia_host.mjs';
import { makeFast, fileInput } from './fast.mjs';
import { openRegistry, readLibraries, readPackages, readSources, withBackup } from './registry.mjs';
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

// Julia's registry of packages, in one file beside the page's: asked for once a program first names Pkg. Without it, each of the registry's files
// comes from the network as it is read.
let registry, sources, asked = false;
async function needRegistry(source) {
  if (asked || !/\bPkg\b|\bpkg"/.test(source)) return;
  asked = true;
  say('download', 'registry.gz');
  try { registry = await openRegistry('./registry.gz'); } catch (e) { console.debug('no registry file:', e.message ?? e); }
  try {
    const r = await fetch('./sources/index.json');
    if (r.ok) sources = readSources(await r.json(), (name) => get('./sources/' + encodeURIComponent(name), false));
  } catch (e) { console.debug('no sources of packages:', e.message ?? e); }
}
// what the site holds itself: null where the registry has no such file, undefined where the address is not the registry's nor a held package's
const held = (url) => { const r = registry?.(url); return r !== undefined ? r : sources?.(url); };

// a file from the network, for a program that waits for it: a worker may
function get(url, quick) {
  say('download', url);
  let why;
  for (let tries = 0; tries < (quick ? 2 : 3); tries++) {
    const r = new XMLHttpRequest();
    r.open('GET', url, false);
    r.responseType = 'arraybuffer';
    r.timeout = quick ? 10000 : 30000;
    try { r.send(); } catch (e) { why = e; continue; }
    if (r.status === 200) return new Uint8Array(r.response);
    if (r.status === 404) return null;
    why = new Error(`the server answered ${r.status}`);
    if (r.status < 500 && r.status !== 429) break;           // (it will say so again)
  }
  throw why;
}
const fromNetwork = withBackup(get);
// packages as loading them once left them, for those the site has: the list is asked for with the first
let loaded;
const packages = readPackages(() => {
  if (!loaded) { loaded = {}; try { const b = get('./packages/index.json', true); if (b) loaded = JSON.parse(new TextDecoder().decode(b)); } catch (e) { console.debug('no loaded packages:', e.message ?? e); } }
  return loaded;
}, (file) => get(`./packages/${file}`, false), (files) => say('ahead', files.map((f) => new URL(`./packages/${f}`, import.meta.url).href)));
// the C libraries the site has, each got as a program first calls it
let libraries;
const onFile = readLibraries(() => {
  if (!libraries) { libraries = {}; const b = get('./libraries/index.json', true); if (b) libraries = JSON.parse(new TextDecoder().decode(b)); }
  return libraries;
}, (file) => get(`./libraries/${file}`, false));
// the GPU, asked for once a program first names its package: a browser gives it only to who waits
let gpu = null, askedGPU = false, inFrame = false, next = null, heard = '', busy = 0;
async function needGPU(source) {
  if (askedGPU || !/\bWasmGPU\b/.test(source)) return;
  askedGPU = true;
  try { const { makeGPU } = await import('./gpu.mjs'); gpu = await makeGPU((picture) => postMessage({ kind: 'picture', value: picture, id: inFrame ? 'live' : undefined }, [picture]), (f) => { next = f; shown = was = 0; say('live', !!f); }, (text) => { heard += text; }); } catch (e) { write(`${e.message ?? e}\n`); }
}
const library = (name) => name === 'webgpu' ? gpu?.library ?? null : onFile(name);
function read(url) {
  const found = packages(url) ?? (url.startsWith('package:') ? null : held(url));
  return found !== undefined ? found : fromNetwork(url);
}

// The home folder's files, kept in the browser between visits: by path, their bytes. Where the browser keeps nothing (a private window), nothing is.
const files = new Promise((done) => {
  try {
    const open = indexedDB.open('julia-home', 1);
    open.onupgradeneeded = () => open.result.createObjectStore('files');
    open.onsuccess = () => done(open.result);
    open.onerror = open.onblocked = () => done(null);
  } catch { done(null); }
});
let changes = [];
async function save() {
  try { exports.keep_files(); } catch (e) { console.warn('files not kept:', e); }
  const those = changes, db = await files;
  changes = [];
  if (!db || !those.length) return;
  await new Promise((done) => {
    const t = db.transaction('files', 'readwrite'), all = t.objectStore('files');
    for (const [path, bytes] of those) bytes ? all.put(bytes, path) : all.delete(path);
    t.oncomplete = done;
    t.onerror = t.onabort = () => { console.warn('files not kept:', t.error); done(); };
  });
}
async function restore() {
  const db = await files;
  if (!db) return;
  const had = await new Promise((done) => {
    const all = db.transaction('files').objectStore('files'), paths = all.getAllKeys(), values = all.getAll();
    values.onsuccess = () => done(paths.result.map((p, i) => [p, values.result[i]]));
    values.onerror = () => done([]);
  });
  for (const [path, bytes] of had) { give(fileInput(path, bytes)); exports.put_file(); }
}

async function start() {
  const from = performance.now();
  const sizes = fetch('./sizes.json').then((r) => r.json()).catch(() => ({}));       // (a server need not say how long a file is)
  const image = fetch('./julia.image.gz').then(async (r) => {
    if (!r.ok) throw new Error(`julia.image.gz: ${r.status}`);
    const size = Number(r.headers.get('content-length')) || (await sizes)['julia.image.gz'] || 0;
    let had = 0;
    const counted = r.body.pipeThrough(new TransformStream({
      transform(part, to) { had += part.length; say('loading', { had, size }); to.enqueue(part); },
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
  const fast = makeFast(read, (urls) => { urls = urls.filter((u) => held(u.split(' ')[0]) === undefined); if (urls.length) say('ahead', urls); }, (path, bytes) => { changes.push([path, bytes]); }, library, write);
  const make = fast.imports.julia_fast.make;
  let made = 0;
  fast.imports.julia_fast.make = () => { say('compiled', ++made); return make(); };
  const instance = await WebAssembly.instantiate(module, { ...host.imports, ...fast.imports });
  host.bind(instance);
  fast.bind(instance);
  exports = instance.exports;
  const bytes = new Uint8Array(await image), ahead = await compiler;
  // Safari gives a worker a smaller stack than the others
  const safari = /AppleWebKit/.test(navigator.userAgent) && !/Chrom/.test(navigator.userAgent);
  if (ahead) fast.whole(ahead, bytes.length, safari ? 600 : undefined);
  give(bytes);
  exports.boot();
  exports.compile_after(20000n);
  if (safari) {
    exports.nest_most(20n);                                  // (adding StaticArrays ran out of its stack at 50 programs inside each other, and not at 25)
    exports.host_most(40n, 600n);                            // (with more, `eval` inside `eval` ran out of it at 14)
  }
  await restore();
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
// A live picture (`animate` of WasmGPU) is drawn from here, while it can be seen and no program runs. The next frame is asked for before one is drawn, and
// waits its turn with what else comes in. So the worker always has something to do: Firefox collects all of a worker's memory five seconds after it had
// nothing, which takes a second with Julia's (SetGCTimerMode in its WorkerPrivate.cpp).
const bell = new MessageChannel();
let look = { x: 0.5, y: 0.5, seen: false, still: false }, moved = false, ringing = false, shown = 0, was = 0;
const ring = () => { if (!ringing && next && look.seen && !busy && (!look.still || moved)) { ringing = true; bell.port2.postMessage(0); } };
bell.port1.onmessage = () => {
  ringing = false;
  if (!next || !look.seen || busy) { was = 0; return; }
  const now = performance.now(); shown += was ? Math.min(now - was, 100) : 0; was = now; moved = false;      // (its clock stands while it is not seen)
  ring(); inFrame = true; heard = '';
  try { next(look.x, look.y, shown / 1000); } catch (e) { next = null; say('live', false); heard += `\nThe runtime stopped: ${e.message ?? e}`; }
  inFrame = false; if (heard) say('ended', heard);
};
// one request at a time: `run` shows what the program prints and its value, `ask` gives back the value's text
let last = started;
onmessage = ({ data: { kind, source, id } }) => {
  if (kind === 'look') { look = source; moved = true; return ring(); }
  busy++;
  last = last.then(async () => {
    if (!exports) return;
    const from = performance.now();
    await needRegistry(source);
    await needGPU(source);
    if (kind === 'ask') kept = '';
    try { await run(kind === 'ask' ? 'run_source' : 'run_prompt', source); } catch (e) {
      write(`\nThe runtime stopped: ${e.message ?? e}`);
    }
    const value = kind === 'ask' ? kept : performance.now() - from;
    kept = null;
    if (kind !== 'ask') await save();
    say(kind === 'ask' ? 'answer' : 'done', value, id);
  }).finally(() => { busy--; ring(); });
};
