// Runs one compiled program away from the page, so a long run never freezes it.
import { makeJuliaHost } from "./julia_host.mjs";

let module = null;

// what the program writes, sent to the page in pieces of a sixtieth of a second
let pending = [], sent = 0, timer = null;
function send() {
  clearTimeout(timer);
  timer = null;
  if (pending.length) postMessage({ kind: "output", parts: pending });
  pending = [];
  sent = performance.now();
}
function write(stream, bytes) {
  const last = pending[pending.length - 1];
  if (last && last.stream === stream) last.bytes.push(...bytes);
  else pending.push({ stream, bytes: [...bytes] });
  if (performance.now() - sent > 16) send();
  else timer ??= setTimeout(send, 16);
}

onmessage = async ({ data: { url, n } }) => {
  try {
    if (!module) {
      postMessage({ kind: "loading" });
      const file = await fetch(url);
      if (!file.ok) throw new Error(`${url}: ${file.status}`);
      module = await WebAssembly.compile(await file.arrayBuffer(), {
        builtins: ["js-string"],
        importedStringConstants: "_",
      });
    }
    const uses = new Set(WebAssembly.Module.imports(module).map((i) => i.module));
    if (uses.has("julia_task") && !("Suspending" in WebAssembly)) {
      postMessage({ kind: "unsupported" });
      return;
    }
    const print = (line) => write(2, new TextEncoder().encode(line + "\n"));
    const host = makeJuliaHost(module, { write, print });
    const instance = await WebAssembly.instantiate(module, host.imports);
    host.bind(instance);
    postMessage({ kind: "running" });
    const start = performance.now();
    await host.call(instance.exports.main, BigInt(n));
    host.flush();
    const ms = performance.now() - start;
    send();
    postMessage({ kind: "done", ms });
  } catch (error) {
    send();
    // a Julia error the program does not catch arrives without its text
    const raised = error instanceof WebAssembly.Exception;
    postMessage({ kind: "failed", message: raised ? "the program raised an error" : String(error?.message ?? error) });
  }
};
