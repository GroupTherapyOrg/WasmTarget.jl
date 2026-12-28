// Opens every page of the built site in a browser, presses Run on every example, and runs the pages of docs/start.
//   node docs/checks/browser.mjs [site] [chromium|firefox|webkit]
// What each example prints is compared with native Julia by run.jl; here the page must show what Node was given.
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SITE = path.resolve(process.argv[2] ?? path.join(HERE, "..", "dist"));
const ENGINE = process.argv[3] ?? "chromium";
const BASE = "/WasmTarget.jl";
const PORT = Number(process.env.PORT ?? 4190);

const require = createRequire((process.env.PLAYWRIGHT_NODE_MODULES ?? path.join(HERE, "..", "..", "node_modules")) + "/");
const browser = await require("playwright")[ENGINE].launch();
const { makeJuliaHost } = await import(path.join(SITE, "programs", "julia_host.mjs"));

const TYPES = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".css": "text/css", ".wasm": "application/wasm" };
const server = http.createServer((request, response) => {
  let file = path.join(SITE, decodeURIComponent(request.url.split("?")[0]).replace(BASE, ""));
  if (fs.existsSync(file) && fs.statSync(file).isDirectory()) file = path.join(file, "index.html");
  if (!file.startsWith(SITE) || !fs.existsSync(file)) return response.writeHead(404).end();
  response.writeHead(200, { "Content-Type": TYPES[path.extname(file)] ?? "application/octet-stream" }).end(fs.readFileSync(file));
}).listen(PORT, "127.0.0.1");

const problems = [];
const check = (what, holds, detail = "") => {
  console.log(`${holds ? "ok  " : "FAIL"} ${what}${holds ? "" : ` ${detail}`}`);
  if (!holds) problems.push(what);
};

// what a program prints in Node
async function printed(name, n) {
  const module = new WebAssembly.Module(fs.readFileSync(path.join(SITE, "programs", `${name}.wasm`)), { builtins: ["js-string"], importedStringConstants: "_" });
  const parts = [];
  const host = makeJuliaHost(module, { write: (stream, bytes) => { parts.push(Buffer.from(bytes)); } });
  const instance = new WebAssembly.Instance(module, host.imports);
  host.bind(instance);
  await host.call(instance.exports.main, BigInt(n));
  return Buffer.concat(parts).toString();
}

const page = await browser.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
page.on("console", (message) => { if (message.type() === "error" && !message.text().includes("fonts.g")) errors.push(message.text()); });
const at = (route) => page.goto(`http://127.0.0.1:${PORT}${BASE}${route}`, { waitUntil: "load" });

for (const route of ["/", "/getting-started/", "/works/", "/examples/", "/differences/", "/api/"]) {
  await at(route);
  // a link inside the site must open a page, and one to a heading must find it
  const links = await page.$$eval("#page-content a[href], header a[href]", (all) => all.map((a) => a.href));
  for (const link of new Set(links.filter((l) => l.startsWith(`http://127.0.0.1:${PORT}`)))) {
    const url = new URL(link);
    const reply = await page.request.get(link);
    const found = reply.ok() && (!url.hash || (await reply.text()).includes(`id="${url.hash.slice(1)}"`));
    if (!found) check(`${route} links ${url.pathname}${url.hash}`, false);
  }
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  check(`${route} opens, fits its width and holds text`, wide <= 1 && (await page.locator("h1").count()) === 1, `${wide}px too wide`);
}

for (const route of ["/", "/examples/"]) {
  await at(route);
  for (const example of await page.locator("[data-example]").all()) {
    const name = await example.getAttribute("data-example");
    const input = example.locator("[data-n]");
    const status = example.locator("[data-status]");
    // the number the page starts with, then the smallest it takes
    for (const n of [await input.inputValue(), await input.getAttribute("min")]) {
      await input.fill(n);
      await example.locator("[data-run]").click();
      await example.locator("[data-run]", { hasText: "Run" }).waitFor({ timeout: 60000 });
      const said = await status.textContent();
      if (said.startsWith("This browser")) { check(`${route} ${name}: says this browser cannot run it`, true); break; }
      const got = await example.locator("[data-output]").evaluate((e) => e.textContent);
      const want = await printed(name, n);
      check(`${route} ${name} n = ${n}: ${said}`, said.startsWith("Ran in") && got === want && want !== "", `\n--- page\n${got}\n--- node\n${want}`);
    }
  }
}

if (fs.existsSync(path.join(SITE, "start"))) {
  await at("/start/index.html");
  await page.waitForFunction(() => document.getElementById("output").textContent.includes("5 squared is 25\n"), null, { timeout: 20000 })
    .then(() => check("docs/start/index.html prints the squares", true), () => check("docs/start/index.html prints the squares", false));
  await at("/start/greet.html");
  await page.waitForFunction(() => document.title === "Hello, visitor number 42", null, { timeout: 20000 })
    .then(() => check("docs/start/greet.mjs sets the title", true), () => check("docs/start/greet.mjs sets the title", false));
}
check("no error in the console", errors.length === 0, errors.join("\n"));

await browser.close();
server.close();
if (problems.length) process.exit(1);
