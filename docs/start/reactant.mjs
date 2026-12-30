import { instantiateReactantWasm } from "./model.mjs";

const bytes = await (await fetch("./model.wasm")).arrayBuffer();
const model = await instantiateReactantWasm(bytes);
const y = model.run(new Float32Array(16));    // 2 x 8 numbers, a column at a time
