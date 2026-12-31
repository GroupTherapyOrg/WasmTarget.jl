// Makes the functions that a page's Julia compiler writes (lib/WasmREPL/src/emit.jl): `const fast = makeFast()`, its `imports` beside the host's,
// then `fast.bind(instance)`. A page calls one through a table, from one WebAssembly function to another, with no JavaScript between them.
const caller = new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 1, 8, 2, 96, 0, 0, 96, 1, 127, 0, 3, 2, 1, 1, 4, 4, 1, 112, 0, 1, 7, 9, 2, 1, 116, 1, 0, 1, 114, 0, 0, 10, 9, 1, 7, 0, 32, 0, 17, 0, 0, 11]);
export function makeFast() {
  const { t: table, r: run } = new WebAssembly.Instance(new WebAssembly.Module(caller)).exports;
  let bytes = [], page;
  return {
    imports: {
      julia_fast: {
        run,
        byte: (b) => { bytes.push(b); },
        make: () => {
          const module = new WebAssembly.Module(new Uint8Array(bytes));
          bytes = [];
          const { f, g } = new WebAssembly.Instance(module, { p: page, t: { t: table } }).exports;
          const k = table.grow(1, f);
          table.grow(1, g ?? f);
          return k;
        },
      },
    },
    bind: (instance) => { page = instance.exports; page.fast(); },
  };
}
