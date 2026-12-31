// What one session leaves in the home folder is there in the next: `node test/kept_files.mjs <page folder> <image>`
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { makeFast, fileInput } from '../src/fast.mjs';
const [folder, image] = process.argv.slice(2);
const { makeJuliaHost } = await import(pathToFileURL(resolve(folder, 'julia_host.mjs')));
const module = await WebAssembly.compile(readFileSync(folder + '/page.wasm'), { builtins: ['js-string'] });
const data = readFileSync(image), store = new Map();
async function session(...lines) {
  let out = '', given = 0;
  const text = new TextDecoder();
  const host = makeJuliaHost(module, { write: (fd, b) => { out += text.decode(b, { stream: true }); }, print: (l) => { out += l + '\n'; } });
  const fast = makeFast(() => null, () => {}, (path, bytes) => { given++; bytes ? store.set(path, bytes) : store.delete(path); });
  const instance = await WebAssembly.instantiate(module, { ...host.imports, ...fast.imports });
  host.bind(instance); fast.bind(instance);
  const { reserve, put, boot, run_source, keep_files, put_file } = instance.exports;
  const give = (b) => {
    reserve(BigInt(b.length));
    const padded = new Uint8Array((b.length + 7) & ~7); padded.set(b);
    new BigInt64Array(padded.buffer).forEach((w, i) => put(BigInt(8 * i), w));
  };
  give(data); boot();
  for (const [path, bytes] of store) { give(fileInput(path, bytes)); put_file(); }
  for (const line of lines) { give(new TextEncoder().encode(line)); host.tasks ? await host.call(run_source) : run_source(); keep_files(); }
  return [out, given];
}
let bad = 0;
const check = (what, got, want) => { if (got !== want) { bad++; console.log(`${what}: ${JSON.stringify(got)}, not ${JSON.stringify(want)}`); } };
const [, first] = await session('mkpath("/home/web_user/a/é"); write("/home/web_user/a/é/b.bin", UInt8[0, 255, 10]); write("/home/web_user/c.txt", "one"); write("/tmp/d.txt", "gone")', '1 + 1');
check('files given', first, 2);
check('files kept', [...store.keys()].sort().join(' '), '/home/web_user/a/é/b.bin /home/web_user/c.txt');
const [out, second] = await session('print(read("/home/web_user/a/é/b.bin"), read("/home/web_user/c.txt", String), isfile("/tmp/d.txt"))', 'write("/home/web_user/c.txt", "two"); rm("/home/web_user/a"; recursive = true)');
check('read again', out, 'UInt8[0x00, 0xff, 0x0a]onefalse');
check('given again', second, 2);
const [last, none] = await session('print(read("/home/web_user/c.txt", String), ispath("/home/web_user/a/é/b.bin"))');
check('changed and removed', last, 'twofalse');
check('nothing new', none, 0);
console.log(bad ? `${bad} wrong` : 'files are kept');
process.exit(bad ? 1 : 0);
