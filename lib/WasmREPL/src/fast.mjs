// Makes the functions that a page's Julia compiler writes (lib/WasmREPL/src/emit.jl): `const fast = makeFast()`, its `imports` beside the host's,
// then `fast.bind(instance)`. A page calls one through a table, from one WebAssembly function to another, with no JavaScript between them.
const caller = new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 1, 8, 2, 96, 0, 0, 96, 1, 127, 0, 3, 2, 1, 1, 4, 4, 1, 112, 0, 1, 7, 9, 2, 1, 116, 1, 0, 1, 114, 0, 0, 10, 9, 1, 7, 0, 32, 0, 17, 0, 0, 11]);
// what `put_file` reads: the length of the path in eight bytes, the path, the file's bytes
export function fileInput(path, bytes) {
  const p = new TextEncoder().encode(path), all = new Uint8Array(8 + p.length + bytes.length);
  new DataView(all.buffer).setBigInt64(0, BigInt(p.length), true);
  all.set(p, 8); all.set(bytes, 8 + p.length);
  return all;
}
// `keep(path, bytes)` is given each file of the home folder that a program changed, null for one it removed
// `read(url)`: the bytes at an address, null where the server says there is none, or a throw where it could not be asked
export function makeFast(read = () => null, ahead = () => {}, keep = () => {}) {
  const { t: table, r: run } = new WebAssembly.Instance(new WebAssembly.Module(caller)).exports;
  let bytes = [], page, got = null;
  const depth = new WebAssembly.Global({ value: 'i32', mutable: true }, 0);
  let states, name;
  return {
    imports: {
      julia_fast: {
        run,
        byte: (b) => { bytes.push(b); },
        // a file at an address, whose text the bytes before are: its length, or -1; then its bytes, four at a time
        fetch: () => {
          const url = new TextDecoder().decode(new Uint8Array(bytes));
          bytes = [];
          let all;
          try { all = read(url); } catch (e) { console.debug(`${url}: ${e.message ?? e}`); return -2; }
          if (!all) return -1;
          got = new DataView(new ArrayBuffer((all.length + 3) & ~3));
          new Uint8Array(got.buffer).set(all);
          return all.length;
        },
        ahead: () => { ahead(new TextDecoder().decode(new Uint8Array(bytes)).split('\n')); bytes = []; },
        keep: (what) => {
          const all = new Uint8Array(bytes);
          bytes = [];
          if (what === 0) name = new TextDecoder().decode(all); else keep(name, what === 1 ? all : null);
        },
        word: (at) => got.getInt32(at, true),
        zone: (t) => -new Date(1000 * t).getTimezoneOffset(),
        calm: () => { depth.value = 0; },
        depth: () => depth.value,
        to_depth: (n) => { depth.value = n; },
        state: (k, s) => { states[k] = s; },
        make: () => {
          const module = new WebAssembly.Module(new Uint8Array(bytes));
          bytes = [];
          const { f, g } = new WebAssembly.Instance(module, { p: page, t: { t: table, d: depth } }).exports;
          const k = table.grow(1, f);
          table.grow(1, g ?? f);
          return k;
        },
      },
    },
    bind: (instance) => { page = instance.exports; page.fast(); },
    // the whole functions written for an image (build/whole.jl), a module of them: called between `fast.bind` and `boot`. `most` is how much they may
    // weigh inside each other (build/weigh.jl) before the interpreter, which needs little of the browser's stack, takes over
    whole: (module, size, most = 3000) => {
      const [image] = WebAssembly.Module.customSections(module, 'image');
      if (image && size && new Int32Array(image)[0] !== size) throw new Error('the compiler module was written for another image');
      const [about] = WebAssembly.Module.customSections(module, 'whole');
      const [count, needed, ...records] = new Int32Array(about);
      // a table of objects, made by a module of its own: Safari's engine makes none from JavaScript
      const size5 = [0, 7, 14, 21, 28].map((by) => ((needed + 1) >>> by) & 127 | (by < 28 ? 128 : 0));
      const maker = new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 4, 8, 1, 0x6e, 0, ...size5, 7, 5, 1, 1, 99, 1, 0]);
      const constants = new WebAssembly.Instance(new WebAssembly.Module(maker)).exports.c;
      const memory = new WebAssembly.Memory({ initial: (count >> 16) + 1 });
      states = new Uint8Array(memory.buffer);
      const base = table.grow(count + 1);
      new WebAssembly.Instance(module, { p: page, t: { t: table, d: depth, c: constants, m: memory, b: base + 1, w: most } });
      page.whole_base(BigInt(base));
      for (const r of records) page.whole_record(BigInt(r));
    },
  };
}
