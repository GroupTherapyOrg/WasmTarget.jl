// Runs Julia source text in the compiled runtime, in Node: node run.mjs <folder with page.wasm> <image> <source text>...
// With --test and no source text it runs test/programs.txt, a fresh runtime for each, and compares with native Julia's answers.
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { download } from './download.mjs';
import { readLibraries } from '../web/registry.mjs';
const [folder, image, ...sources] = process.argv.slice(2);
const { makeJuliaHost } = await import(pathToFileURL(resolve(folder, 'julia_host.mjs')));
const { makeFast } = await import(new URL('../src/fast.mjs', import.meta.url));
const ms = (from) => `${Math.round(performance.now() - from)} ms`;
const testing = sources[0] === '--test';
let t = performance.now();
const module = await WebAssembly.compile(readFileSync(resolve(folder, 'page.wasm')), { builtins: ['js-string'] });
const data = readFileSync(image);
const whole = process.env.WHOLE ? await WebAssembly.compile(readFileSync(process.env.WHOLE)) : null;       // the image's whole functions (build/whole.jl)
// LIBRARIES: a folder of C libraries (build/libraries), with its index.json
const at = (name) => resolve(process.env.LIBRARIES, name);
const library = process.env.LIBRARIES ? readLibraries(() => JSON.parse(readFileSync(at('index.json'), 'utf8')), (name) => readFileSync(at(name))) : undefined;
async function start() {
  const out = [];
  const host = makeJuliaHost(module, { write: (fd, bytes) => out.push(Buffer.from(bytes)), print: (line) => out.push(Buffer.from(line + '\n')) });
  const fast = makeFast(download, undefined, undefined, library, (said) => out.push(Buffer.from(said)));
  const instance = await WebAssembly.instantiate(module, { ...host.imports, ...fast.imports });
  host.bind(instance);
  if (process.env.FAST !== '0') fast.bind(instance);
  if (whole) fast.whole(whole, data.length);
  const { reserve, put, boot, run_source } = instance.exports;
  const give = (bytes) => {
    reserve(BigInt(bytes.length));
    const padded = new Uint8Array((bytes.length + 7) & ~7); padded.set(bytes);
    const words = new BigInt64Array(padded.buffer);
    for (let i = 0; i < words.length; i++) put(BigInt(8 * i), words[i]);
  };
  give(data); boot();
  if (process.env.COMPILE_AFTER) instance.exports.compile_after(BigInt(process.env.COMPILE_AFTER));
  return async (source) => {
    out.length = 0;
    give(new TextEncoder().encode(source));
    let why = '';
    try { host.tasks ? await host.call(run_source) : run_source(); } catch (e) { why = `STOPPED: ${e.stack?.split('\n').slice(0, 14).join('\n') ?? e}`; }
    return Buffer.concat(out).toString() + why;
  };
}
if (testing) {
  const texts = (name) => readFileSync(new URL(`../test/${name}`, import.meta.url), 'utf8').split(/^-- .*\n/m).slice(1).map((x) => x.trim());
  const of = process.env.PROGRAMS;                                // (`libraries`: those of test/libraries.txt, which need LIBRARIES)
  const programs = texts(of ? `${of}.txt` : 'programs.txt'), answers = texts(of ? `${of}_answers.txt` : 'answers.txt'), these = sources.slice(1).map(Number);
  // (native ran each program in a module of its own, whose name it writes; and a test's seconds differ)
  // the numbers of the names a macro introduces count from the first of the answer: their order and what is left out between them are Julia's
  const counted = (s) => { const least = Math.min(...[...s.matchAll(/#(\d+)#/g)].map((m) => Number(m[1]))); return s.replaceAll(/#(\d+)#/g, (_, n) => `#${n - least + 1}#`); };
  const plain = (s) => counted(s.trim().replaceAll(/Main\.|Dates\./g, '').replaceAll(/\d+\.\ds/g, '0.0s'));
  let alike = 0, asked = 0;
  for (const [i, program] of programs.entries()) {
    if (these.length && !these.includes(i + 1)) continue;
    const run = await start(); asked++;
    t = performance.now();
    const got = (await run(program)).trim(), ok = plain(got) === plain(answers[i]);
    alike += ok;
    console.log(`${ok ? '✓' : '✗'} ${i + 1} ${program.replaceAll('\n', ' ; ').slice(0, 60)}   ${Math.round(performance.now() - t)} ms`);
    if (!ok) console.log(`   want ${answers[i].slice(0, 300)}\n   got  ${got.slice(0, 900)}`);
  }
  console.log(`${alike} of ${asked} alike`);
} else {
  const run = await start();
  console.error(`ready in ${ms(t)}`);
  for (const source of sources) {
    t = performance.now();
    const got = await run(source);
    console.log(`julia> ${source}   (${ms(t)})\n${got}`);
  }
}
