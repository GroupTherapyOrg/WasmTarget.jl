// node test/after_packages.mjs <folder of a site> <folder of packages> [names…]: after each package is loaded from its file, in a session of its own, does
// what has nothing to do with it still work? A file holds compiled code for functions of Julia's own, and one wrong piece would break them for everyone.
import { readFileSync } from 'node:fs'; import { join, resolve } from 'node:path'; import { pathToFileURL } from 'node:url'; import { gunzipSync } from 'node:zlib';
const [folder, packages, ...named] = process.argv.slice(2), at = (name) => resolve(folder, name), own = (name) => import(pathToFileURL(at(name)));
const { makeJuliaHost } = await own('julia_host.mjs'), { makeFast } = await own('fast.mjs'), { readLibraries, readPackages, readRegistry, readSources } = await own('registry.mjs');
const json = (path) => JSON.parse(readFileSync(path, 'utf8'));
const module = await WebAssembly.compile(readFileSync(at('page.wasm')), { builtins: ['js-string'] }), whole = await WebAssembly.compile(readFileSync(at('compiler.wasm')));
const image = gunzipSync(readFileSync(at('julia.image.gz'))), registry = readRegistry(gunzipSync(readFileSync(at('registry.gz'))));
const sources = readSources(json(at('sources/index.json')), (name) => readFileSync(at(join('sources', name))));
const shipped = readPackages(() => json(join(packages, 'index.json')), (file) => readFileSync(join(packages, file)));
const library = readLibraries(() => json(at('libraries/index.json')), (name) => readFileSync(at(join('libraries', name))));
const ASKED = `show(stdout, MIME("text/plain"), [1.0, 2.5]); show(stdout, MIME("text/plain"), Dict("a" => [1])); print(Matrix{Int}, " ", (GlobalRef(Base, :sin), :b => 1:3)); print(sort([3, 1, 2]), string(1.5, 'x'), Base.infer_return_type(getindex, (Tuple{GlobalRef,Core.SimpleVector}, Int)))`;
async function session(lines) {
  let text = ''; const decoder = new TextDecoder();
  const host = makeJuliaHost(module, { write: (fd, bytes) => { text += decoder.decode(bytes, { stream: true }); }, print: (line) => { text += line + '\n'; } });
  const fast = makeFast((url) => shipped(url) ?? (url.startsWith('package:') ? null : registry(url) ?? sources(url) ?? null), undefined, undefined, library);
  const instance = await WebAssembly.instantiate(module, { ...host.imports, ...fast.imports }), page = instance.exports;
  host.bind(instance); fast.bind(instance); fast.whole(whole, image.length);
  const give = (bytes) => { page.reserve(BigInt(bytes.length)); const p = new Uint8Array((bytes.length + 7) & ~7); p.set(bytes); new BigInt64Array(p.buffer).forEach((w, i) => page.put(BigInt(8 * i), w)); };
  give(image); page.boot(); page.compile_after(20000n);
  const answers = [];
  for (const line of lines) { text = ''; give(new TextEncoder().encode(line)); await host.call(page.run_source); answers.push(text.trim()); }
  return answers;
}
const [want] = await session([ASKED]); console.log(want.replaceAll('\n', ' '));
let wrong = 0;
for (const name of named.length ? named : json(at('sources/packages.json'))) {
  let said; try { said = await session([`using Pkg; Pkg.add("${name}"); nothing`, `using ${name}; "load" * "ed"`, ASKED]); } catch (e) { said = ['', String(e.message ?? e), '']; }
  const ok = said[1].includes('loaded') && said[2] === want; if (!ok) wrong++;
  console.log(`${ok ? '✓' : '✗'} ${name}${ok ? '' : ` ${said[1].slice(0, 200)} ${said[2].slice(0, 300)}`.replaceAll('\n', ' ')}`);
}
console.log(wrong ? `${wrong} WRONG` : 'all as without a package'); process.exit(wrong ? 1 : 0);
