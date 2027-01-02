// packages.mjs <folder> <out> [packages…]: loads each package once and keeps the files that leaves (src/package.jl), for a site to
// serve: a visitor's page then reads those instead of the packages' sources. `folder` holds the page's own files (build/bundle.jl), the registry
// (registry.jl) and the sources (sources.jl), whose list of packages is taken where none are named.
import { existsSync, readFileSync, writeFileSync, mkdirSync, readdirSync } from 'node:fs';
import { resolve, join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { gunzipSync } from 'node:zlib';
import { nullGPU } from './null_gpu.mjs';
const [folder, out, ...named] = process.argv.slice(2), ONE = process.env.ONE_PACKAGE === '1';
const at = (name) => resolve(folder, name), own = (name) => import(pathToFileURL(at(name)));
const { makeJuliaHost } = await own('julia_host.mjs'), { makeFast, fileInput } = await own('fast.mjs');
const { aboutPackage, readLibraries, readPackages, readRegistry, readSources } = await own('registry.mjs');
const json = (name) => JSON.parse(readFileSync(at(name), 'utf8'));
const module = await WebAssembly.compile(readFileSync(at('page.wasm')), { builtins: ['js-string'] });
const whole = await WebAssembly.compile(readFileSync(at('compiler.wasm')));
const image = gunzipSync(readFileSync(at('julia.image.gz')));
const registry = readRegistry(gunzipSync(readFileSync(at('registry.gz'))));
const sources = readSources(json('sources/index.json'), (name) => readFileSync(at(join('sources', name))));
// (which a package may call as it is loaded, and whose names its file holds)
const onFile = existsSync(at('libraries/index.json')) ? readLibraries(() => json('libraries/index.json'), (name) => readFileSync(at(join('libraries', name)))) : () => null;
const library = (name) => name === 'webgpu' ? nullGPU() : onFile(name);
// what went wrong, without the lines a package wrote before it
const brief = (text) => text.slice(Math.max(0, text.search(/ERROR|the page itself failed/))).slice(0, 400).replaceAll('\n', ' ');
const names = named.length ? named : json('sources/packages.json');
mkdirSync(out, { recursive: true });
const made = new Map();                                      // by what each is called: its bytes, and what it was made with
const fileOf = (key) => key.replaceAll('/', '-') + '.txt';   // (servers compress a text)
const shipped = readPackages(() => Object.fromEntries([...made.keys()].map((k) => [k, [k]])), (key) => made.get(key).bytes);

// A package's file is made in a session of its own, in which only what it needs is loaded, as Julia makes one in a process of its own: the code
// compiled for it then counts on nothing else. What the session wrote comes back; `home` is what an earlier one had written.
async function session(home, lines, code = true) {
  let text = '';
  const files = [], decoder = new TextDecoder();
  const host = makeJuliaHost(module, { write: (fd, bytes) => { text += decoder.decode(bytes, { stream: true }); }, print: (line) => { text += line + '\n'; } });
  const read = (url) => { const p = shipped(url); return p !== undefined ? p : registry(url) ?? sources(url) ?? null; };       // (nothing here is asked of a network)
  const fast = makeFast(read, () => {}, (path, bytes) => files.push([path, bytes]), library, (said) => { text += said; });
  const instance = await WebAssembly.instantiate(module, { ...host.imports, ...fast.imports }), page = instance.exports;
  host.bind(instance); fast.bind(instance); fast.whole(whole, image.length);
  const give = (bytes) => {
    page.reserve(BigInt(bytes.length));
    const padded = new Uint8Array((bytes.length + 7) & ~7); padded.set(bytes);
    new BigInt64Array(padded.buffer).forEach((w, i) => page.put(BigInt(8 * i), w));
  };
  give(image); page.boot(); page.compile_after(20000n); if (code) page.generate(1n);
  for (const [path, bytes] of home) { give(fileInput(path, bytes)); page.put_file(); }
  const answers = [];
  for (const source of lines) {
    text = '';
    give(new TextEncoder().encode(source));
    await host.call(page.run_source);
    answers.push(text);
  }
  page.keep_files();
  return { files, answers };
}
const compiled = (path) => /\/compiled\/.*\.image$/.test(path);
function keep(files) {
  for (const [path, bytes] of files) {
    if (!bytes || !compiled(path)) continue;
    const { key, uses } = aboutPackage(bytes);
    if (made.has(key)) continue;
    made.set(key, { bytes, uses });
    writeFileSync(join(out, fileOf(key)), bytes);
  }
}
// each package the environment has that the page's image has not, after those it needs: its folder's name, its name and its UUID
const ORDER = `let all = Pkg.dependencies(), order = Base.UUID[], go(u) = u in order || (foreach(go, sort!(collect(values(all[u].dependencies)))); push!(order, u); nothing)
  foreach(go, sort!(collect(keys(all))))
  for u in order; s = all[u].source; s === nothing || haskey(Base.loaded_modules, Base.PkgId(u, all[u].name)) || println("needs ", startswith(s, Sys.STDLIB) ? "stdlib" : basename(s), " ", all[u].name, " ", u); end
end`;
// Without the code a package compiles for itself: CSV's is 5.3 MB more to download, compressed, and a first table read with it and DataFrames takes 4 s
// either way
const LIGHT = new Set(['CSV']);
async function load(name) {
  const first = await session([], [`using Pkg; Pkg.add("${name}")`, ORDER]);
  const home = first.files.filter(([path, bytes]) => bytes && !compiled(path));
  const needs = [...first.answers[1].matchAll(/^needs (\S+) (\S+) (\S+)$/gm)];
  if (!needs.length) throw new Error(first.answers.join(' '));
  for (const [, slug, one, uuid] of needs) {
    if (one !== name && [...made.keys()].some((k) => slug === 'stdlib' ? k === `stdlib/${one}` : k.startsWith(`${one}/${slug}/`))) continue;
    const line = [`ENV["JULIA_DEBUG"] = "Base"; Base.require(Base.PkgId(Base.UUID("${uuid}"), "${one}")); "it is " * "there now"`];
    let { files, answers } = await session(home, line, !LIGHT.has(one));
    if (!answers[0].includes('it is there now')) {                    // (a package's own workload may ask for what a page has not: its file then has no compiled code)
      console.log(`  ${one} without compiled code: ${brief(answers[0])}`);
      ({ files, answers } = await session(home, line, false));
    }
    const why = answers[0].match(/No file for.*/g);
    if (!answers[0].includes('it is there now')) { if (one === name) throw new Error(answers[0]); console.log(`  ${one} did not load on its own: ${brief(answers[0])}`); }
    if (why) console.log('  ' + why.join('\n  '));
    keep(files);
  }
}
function readMade() {                                        // (to go on where it stopped, with the same image)
  for (const file of readdirSync(out)) {
    if (!file.endsWith('.txt') || file === 'together.txt') continue;
    const bytes = new Uint8Array(readFileSync(join(out, file))), { key, uses } = aboutPackage(bytes);
    made.set(key, { bytes, uses });
  }
}
if (ONE) {
  readMade();
  const from = performance.now(), had = made.size, name = names[0];
  try { await load(name); } catch (e) { console.log(`${name} left out: ${brief(String(e.message ?? e))}`); process.exit(0); }
  console.log(`${name}: ${made.size - had} files, ${((performance.now() - from) / 1000).toFixed(1)} s`);
  process.exit(0);
}
// Files of code that takes several packages loaded at once (together/, one small package for each), for Base's page_joined (loading.jl) to load once
// they are. It is a package that nobody installs: it is made as one here, and its file is what a page gets.
const TOGETHER = new URL('./together/', import.meta.url), TABLE = 'together.txt';
async function join_(name) {
  const text = (file) => readFileSync(new URL(`${name}/${file}`, TOGETHER), 'utf8');
  const project = text('Project.toml'), needs = [...project.slice(project.indexOf('[deps]')).matchAll(/^(\w+) = "/gm)].map((m) => m[1]);
  const place = `joinpath(first(DEPOT_PATH), "packages", "${name}", "together")`, literal = (s) => JSON.stringify(s).replaceAll('$', '\\$');
  const first = await session([], [`using Pkg; Pkg.add(${JSON.stringify(needs)}); nothing`, `mkpath(joinpath(${place}, "src")); write(joinpath(${place}, "Project.toml"), ${literal(project)}); write(joinpath(${place}, "src", "${name}.jl"), ${literal(text(`src/${name}.jl`))}); Pkg.develop(path = ${place}); nothing`]);
  const home = first.files.filter(([path, bytes]) => bytes && !compiled(path));
  const { files, answers } = await session(home, [`using ${name}; "it is " * "there now"`]);
  if (!answers[0].includes('it is there now')) throw new Error(answers[0]);
  keep(files.filter(([path]) => path.includes(`/${name}/`)));
}
if (process.env.TOGETHER) {
  readMade();
  const from = performance.now();
  await join_(process.env.TOGETHER);
  console.log(`${process.env.TOGETHER}: ${((performance.now() - from) / 1000).toFixed(1)} s`);
  process.exit(0);
}
// (each named package in a process of its own: a session's memory is not given back soon enough for dozens of them in one)
for (const name of names) {
  const ran = spawnSync(process.execPath, [...process.execArgv, fileURLToPath(import.meta.url), folder, out, name], { stdio: 'inherit', env: { ...process.env, ONE_PACKAGE: '1' } });
  if (ran.status !== 0) console.log(`${name} stopped: ${ran.signal ?? ran.status}`);
}
const sets = named.length || !existsSync(TOGETHER) ? [] : readdirSync(TOGETHER).sort();
for (const name of sets) {
  const ran = spawnSync(process.execPath, [...process.execArgv, fileURLToPath(import.meta.url), folder, out], { stdio: 'inherit', env: { ...process.env, TOGETHER: name } });
  if (ran.status !== 0) { console.log(`${name} stopped: ${ran.signal ?? ran.status}`); process.exit(1); }
}
readMade();
// each with the files of all it needs, for a browser to get them side by side
const index = {};
for (const key of [...made.keys()].sort()) {
  const all = new Set(), add = (k) => { for (const u of made.get(k)?.uses ?? []) if (!all.has(u)) { all.add(u); add(u); } };
  add(key);
  if ([...all].every((k) => made.has(k))) index[key] = [key, ...all].map(fileOf);
}
const rows = [...made].filter(([key]) => key.includes('/together/')).map(([key, { bytes }]) => { const { name, uuid, with: all } = aboutPackage(bytes); return [key, name, uuid, ...all.flat()].join(' '); });
if (rows.length) { writeFileSync(join(out, TABLE), rows.join('\n') + '\n'); index.together = [TABLE]; for (const row of rows) { const key = row.split(' ')[0]; index[key] = [fileOf(key)]; } }
writeFileSync(join(out, 'index.json'), JSON.stringify(index));
console.log(`${Object.keys(index).length} files, ${Object.keys(index).reduce((n, k) => n + (made.get(k)?.bytes.length ?? 0), 0)} bytes`);
// (a package with no file would be compiled from its source in each visitor's page: 20 s of DataFrames)
const without = names.filter((name) => !Object.keys(index).some((k) => k.startsWith(`${name}/`) && k.endsWith(`/${name}`)));
if (without.length) { console.log(`no files for ${without.join(', ')}`); process.exit(1); }
