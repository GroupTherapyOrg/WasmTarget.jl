import { makeJuliaHost } from "./julia_host.mjs";

const file = await fetch("greet.wasm");
const module = await WebAssembly.compile(await file.arrayBuffer(), {
  builtins: ["js-string"],
  importedStringConstants: "_",
});
const host = makeJuliaHost(module);
const page = { set_title: (text) => { document.title = text; } };
const instance = await WebAssembly.instantiate(module, { ...host.imports, page });
host.bind(instance);
await host.call(instance.exports.greet, 42n);
