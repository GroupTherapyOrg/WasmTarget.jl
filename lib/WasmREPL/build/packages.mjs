// packages.mjs <folder> <out> [packages…]: loads each package once, as a page would, and keeps the files that leaves (src/package.jl), for a site to
// serve: a visitor's page then reads those instead of the packages' sources. `folder` holds the page's own files (build/bundle.jl), the registry
// (registry.jl) and the sources (sources.jl), whose list of packages is taken where none are named.
import { readFileSync, writeFileSync, mkdirSync, existsSync } from 'node:fs';
import { resolve, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { gunzipSync } from 'node:zlib';
const [folder, out, ...named] = process.argv.slice(2);
const at = (name) => resolve(folder, name), own = (name) => import(pathToFileURL(at(name)));
const { makeJuliaHost } = await own('julia_host.mjs'), { makeFast } = await own('fast.mjs');
const { aboutPackage, readPackages, readRegistry, readSources } = await own('registry.mjs');
const json = (name) => JSON.parse(readFileSync(at(name), 'utf8'));
const module = await WebAssembly.compile(readFileSync(at('page.wasm')), { builtins: ['js-string'] });
const whole = await WebAssembly.compile(readFileSync(at('compiler.wasm')));
const image = gunzipSync(readFileSync(at('julia.image.gz')));
const registry = readRegistry(gunzipSync(readFileSync(at('registry.gz'))));
const sources = readSources(json('sources/index.json'), (name) => readFileSync(at(join('sources', name))));
const names = named.length ? named : json('sources/packages.json');
mkdirSync(out, { recursive: true });
const made = new Map();                                      // by what each is called: its bytes, and what it was made with
const fileOf = (key) => key.replaceAll('/', '-') + '.txt';   // (servers compress a text)
const shipped = readPackages(() => Object.fromEntries([...made.keys()].map((k) => [k, [k]])), (key) => made.get(key).bytes);

async function load(name) {
  let text = '';
  const files = [], decoder = new TextDecoder();
  const host = makeJuliaHost(module, { write: (fd, bytes) => { text += decoder.decode(bytes, { stream: true }); }, print: (line) => { text += line + '\n'; } });
  const read = (url) => { const p = shipped(url); return p !== undefined ? p : registry(url) ?? sources(url) ?? null; };       // (nothing here is asked of a network)
  const fast = makeFast(read, () => {}, (path, bytes) => files.push([path, bytes]));
  const instance = await WebAssembly.instantiate(module, { ...host.imports, ...fast.imports }), page = instance.exports;
  host.bind(instance); fast.bind(instance); fast.whole(whole, image.length);
  const give = (bytes) => {
    page.reserve(BigInt(bytes.length));
    const padded = new Uint8Array((bytes.length + 7) & ~7); padded.set(bytes);
    new BigInt64Array(padded.buffer).forEach((w, i) => page.put(BigInt(8 * i), w));
  };
  give(image); page.boot(); page.compile_after(20000n); page.generate(1n);
  for (const source of [`using Pkg; Pkg.add("${name}")`, `using ${name}; "load" * "ed"`]) {
    text = '';
    give(new TextEncoder().encode(source));
    await host.call(page.run_source);
  }
  if (!text.includes('"loaded"') && !text.includes('loaded')) throw new Error(text.slice(0, 300).replaceAll('\n', ' '));
  page.keep_files();
  for (const [path, bytes] of files) {
    if (!bytes || !/\/compiled\/.*\.image$/.test(path)) continue;
    const { key, uses } = aboutPackage(bytes);
    if (!made.has(key)) made.set(key, { bytes, uses });
  }
}
for (const name of names) {
  const from = performance.now(), had = made.size;
  try { await load(name); } catch (e) { console.log(`${name} left out: ${String(e.message ?? e).slice(0, 300)}`); continue; }
  console.log(`${name}: ${made.size - had} files, ${((performance.now() - from) / 1000).toFixed(1)} s`);
}
// each with the files of all it needs, for a browser to get them side by side
const index = {};
for (const key of [...made.keys()].sort()) {
  const all = new Set(), add = (k) => { for (const u of made.get(k)?.uses ?? []) if (!all.has(u)) { all.add(u); add(u); } };
  add(key);
  if ([...all].every((k) => made.has(k))) index[key] = [key, ...all].map(fileOf);
}
for (const key of Object.keys(index)) writeFileSync(join(out, fileOf(key)), made.get(key).bytes);
writeFileSync(join(out, 'index.json'), JSON.stringify(index));
console.log(`${Object.keys(index).length} files, ${Object.keys(index).reduce((n, k) => n + made.get(k).bytes.length, 0)} bytes`);
