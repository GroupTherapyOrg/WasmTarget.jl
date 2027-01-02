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
// The C libraries a program calls (src/library.jl), each an instance of its own file, which is got as it is first asked for: `find(name)` gives its bytes.
// Numbers cross one at a time, those of 64 bits as two halves: what a library is given before a call, and what it gives or calls back with.
function makeLibraries(find, text, given_bytes, print, back) {
  const open = [], named = new Map(), functions = [], utf8 = new TextDecoder();
  let given = [], taken = [];
  const low = (x) => typeof x === 'bigint' ? Number(BigInt.asIntN(32, x)) : x | 0, high = (x) => typeof x === 'bigint' ? Number(BigInt.asIntN(32, x >> 32n)) : x < 0 ? -1 : 0;
  const view = (l) => l.view.buffer === l.memory.buffer ? l.view : (l.view = new DataView(l.memory.buffer));     // (a memory that grew is another buffer)
  const values = () => { const all = given; given = []; return all; };
  // a function for a library's table, which takes none of JavaScript's: a module that imports it and exports it again
  const typed = (types, f) => {
    const code = { i: 0x7f, l: 0x7e, f: 0x7d, d: 0x7c }, [result, ...params] = types, r = result === 'v' ? [0] : [1, code[result]];
    const type = [1, 0x60, params.length, ...params.map((t) => code[t]), ...r];
    return new WebAssembly.Instance(new WebAssembly.Module(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 1, type.length, ...type, 2, 7, 1, 1, 101, 1, 102, 0, 0, 7, 5, 1, 1, 103, 0, 0])), { e: { f } }).exports.g;
  };
  const place = (l, f) => { const k = l.table.grow(1); l.table.set(k, f); return k; };
  const thrown = Symbol('thrown by a function of the program');
  return {
    library: () => {
      const file = find(text());
      if (!file) return -1;
      if (!named.has(file.name)) named.set(file.name, open.push({ file, view: new DataView(new ArrayBuffer(0)) }) - 1);
      return named.get(file.name);
    },
    library_file: () => { const bytes = given_bytes(); return open.push({ file: { name: 'a file of the page', bytes: () => bytes }, view: new DataView(new ArrayBuffer(0)) }) - 1; },
    // got and made ready as a program first asks for something of it, and not as it names it: 0 once it is, -1 where it could not be got
    library_ready: (k) => {
      const l = open[k];
      if (l.exports) return 0;
      try {
        const write = (fd, at, n) => { print(utf8.decode(new Uint8Array(l.memory.buffer, Number(at), Number(n)))); return 0; };
        // (a library may be the page's own JavaScript, with a memory as the others have)
        const { exports } = l.file.exports ? { exports: l.file.exports() } : new WebAssembly.Instance(new WebAssembly.Module(l.file.bytes()), { env: { write, now: () => Date.now() / 1000 } });
        Object.assign(l, { exports, memory: exports.memory, table: exports.__indirect_function_table });
        exports._initialize?.();
        if (!exports.memory || !exports.malloc || !exports.free) throw new Error('it exports no memory, malloc and free');
        try { exports.free(exports.malloc(8n)); } catch (e) { throw e instanceof TypeError ? new Error('it is built for 32-bit addresses, and Julia counts on 64') : e; }
        return 0;
      } catch (e) { l.exports = undefined; console.warn(`${l.file.name}: ${e.message ?? e}`); return -1; }
    },
    library_function: (l) => { const f = open[l].exports[text()]; return typeof f === 'function' ? functions.push({ f, l: open[l] }) - 1 : -1; },
    library_data: (l) => { const g = open[l].exports[text()]; return g instanceof WebAssembly.Global ? Number(g.value) : 0; },
    library_place: (k) => { const { f, l } = functions[k]; return functions[k].at ??= place(l, f); },
    library_callback: (l, k) => {
      const types = text();
      return place(open[l], typed(types, (...args) => {
        const outer = [given, taken];
        given = []; taken = args;
        try {
          if (back(k)) throw thrown;
          return types[0] === 'v' ? undefined : given[0];
        } finally { [given, taken] = outer; }
      }));
    },
    give_int: (x) => { given.push(x); },
    give_long: (a, b) => { given.push(BigInt.asIntN(64, (BigInt(b) << 32n) | BigInt(a >>> 0))); },
    give_number: (x) => { given.push(x); },
    // what came of it: 0 nothing, 1 a number of 32 bits, 2 one of 64, 3 a float; -1 a trap, -2 operands of other types, -3 a function of the program's threw
    library_call: (k) => {
      let x;
      const { f } = functions[k], all = values();
      if (f.length !== all.length) return -2;
      try { x = f(...all); } catch (e) { if (e === thrown) return -3; console.debug(e); return e instanceof WebAssembly.RuntimeError || e instanceof RangeError ? -1 : e instanceof TypeError || e instanceof SyntaxError ? -2 : -1; }
      taken = [x];
      return x === undefined ? 0 : typeof x === 'bigint' ? 2 : Number.isInteger(x) ? 1 : 3;
    },
    taken_low: (k) => low(taken[k] ?? 0),
    taken_high: (k) => high(taken[k] ?? 0),
    taken_number: (k) => Number(taken[k] ?? 0),
    peek: (l, at) => view(open[l]).getInt32(at >>> 0, true),
    peek_byte: (l, at) => view(open[l]).getUint8(at >>> 0),
    poke: (l, at, x) => { view(open[l]).setInt32(at >>> 0, x, true); },
    poke_byte: (l, at, x) => { view(open[l]).setUint8(at >>> 0, x); },
  };
}
// `library(name)`: the file that has a C library, `{ name, bytes() }`, or `{ name, exports() }` where that is JavaScript, or null; `print(text)`: what one prints
// `keep(path, bytes)` is given each file of the home folder that a program changed, null for one it removed
// `read(url)`: the bytes at an address, null where the server says there is none, or a throw where it could not be asked
export function makeFast(read = () => null, ahead = () => {}, keep = () => {}, library = () => null, print = () => {}) {
  const { t: table, r: run } = new WebAssembly.Instance(new WebAssembly.Module(caller)).exports;
  let bytes = [], page, got = null;
  const depth = new WebAssembly.Global({ value: 'i32', mutable: true }, 0);
  let states, name;
  const text = () => { const all = new TextDecoder().decode(new Uint8Array(bytes)); bytes = []; return all; };
  return {
    imports: {
      julia_fast: {
        ...makeLibraries(library, text, () => { const all = new Uint8Array(bytes); bytes = []; return all; }, print, (k) => page.called_back(k)),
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
