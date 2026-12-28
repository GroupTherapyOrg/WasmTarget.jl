// The Run buttons. A program is downloaded when its button is first pressed, and kept until the reader leaves the page.
const workers = new Map();

function stop(example) {
  workers.get(example)?.terminate();
  workers.delete(example);
  example.removeAttribute("data-running");
  example.querySelector("[data-run]").textContent = "Run";
}

function run(example) {
  const input = example.querySelector("[data-n]");
  const output = example.querySelector("[data-output]");
  const status = example.querySelector("[data-status]");
  if (!input.reportValidity()) return;

  let worker = workers.get(example);
  if (!worker) {
    worker = new Worker(new URL("./worker.mjs", import.meta.url), { type: "module" });
    workers.set(example, worker);
  }
  // a character can be split between two writes, so each stream keeps its own decoder
  const decoders = {};
  const finish = (text) => {
    status.textContent = text;
    example.removeAttribute("data-running");
    example.querySelector("[data-run]").textContent = "Run";
  };
  worker.onmessage = ({ data }) => {
    if (data.kind === "loading") status.textContent = `Loading ${example.dataset.size}`;
    if (data.kind === "running") status.textContent = "Running";
    if (data.kind === "output") {
      for (const { stream, bytes } of data.parts) {
        const decoder = (decoders[stream] ??= new TextDecoder());
        output.append(decoder.decode(Uint8Array.from(bytes), { stream: true }));
      }
    }
    if (data.kind === "done") finish(data.ms < 1 ? "Ran in under 1 ms" : `Ran in ${Math.round(data.ms)} ms`);
    if (data.kind === "failed") finish(`Stopped: ${data.message}`);
    if (data.kind === "unsupported") finish("This browser cannot run tasks yet. Current Chrome and Edge can.");
  };
  worker.onerror = (event) => { stop(example); status.textContent = `Stopped: ${event.message}`; };

  output.textContent = "";
  example.setAttribute("data-running", "");
  example.querySelector("[data-run]").textContent = "Stop";
  worker.postMessage({ url: new URL(`./${example.dataset.example}.wasm`, import.meta.url).href, n: input.value });
}

document.addEventListener("click", (event) => {
  const example = event.target.closest("[data-run]")?.closest("[data-example]");
  if (!example) return;
  if (example.hasAttribute("data-running")) {
    stop(example);
    example.querySelector("[data-status]").textContent = "Stopped";
  } else run(example);
});
document.addEventListener("keydown", (event) => {
  const example = event.key === "Enter" && event.target.closest?.("[data-n]")?.closest("[data-example]");
  if (example && !example.hasAttribute("data-running")) run(example);
});
window.addEventListener("therapy:router:before-swap", () => {
  for (const example of [...workers.keys()]) stop(example);
});
