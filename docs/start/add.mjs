import fs from "node:fs";

const { instance } = await WebAssembly.instantiate(fs.readFileSync("add.wasm"));
console.log(instance.exports.add(2.5, 4)); // 6.5
