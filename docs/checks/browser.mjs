// Opens every page of the built site in a browser, presses Run on every example, and runs the pages of docs/start.
//   node docs/checks/browser.mjs [site] [chromium|firefox|webkit]
// What each example prints is compared with native Julia by run.jl; here the page must show what Node was given.
import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const SITE = path.resolve(process.argv[2] ?? path.join(HERE, "..", "dist"));
const START = path.join(HERE, "..", ".cache", "start");
const ENGINE = process.argv[3] ?? "chromium";
const ORIGIN = "http://site.test", BASE = "/WasmTarget.jl";

const require = createRequire((process.env.PLAYWRIGHT_NODE_MODULES ?? path.join(HERE, "..", "..", "node_modules")) + "/");
const browser = await require("playwright")[ENGINE].launch();
const { makeJuliaHost } = await import(path.join(SITE, "programs", "julia_host.mjs"));

const TYPES = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".css": "text/css", ".wasm": "application/wasm" };
// the file a page asks for, read from the site's folder: no server, so no port
function fileOf(url) {
  const asked = decodeURIComponent(new URL(url).pathname).replace(BASE, "");
  const folder = asked.startsWith("/start/") ? path.dirname(START) : SITE;
  let file = path.join(folder, asked);
  if (fs.existsSync(file) && fs.statSync(file).isDirectory()) file = path.join(file, "index.html");
  return file.startsWith(folder) && fs.existsSync(file) ? file : null;
}
async function serve(route) {
  const file = fileOf(route.request().url());
  if (!file) return route.fulfill({ status: 404 });
  return route.fulfill({ contentType: TYPES[path.extname(file)] ?? "application/octet-stream", body: fs.readFileSync(file) });
}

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
await page.route(`${ORIGIN}/**`, serve);
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
page.on("console", (message) => { if (message.type() === "error" && !message.text().includes("fonts.g")) errors.push(message.text()); });
const at = (route) => page.goto(`${ORIGIN}${BASE}${route}`, { waitUntil: "load" });

for (const route of ["/", "/getting-started/", "/playground/", "/works/", "/c-libraries/", "/examples/", "/differences/", "/api/"]) {
  await at(route);
  // a link inside the site must open a page, and one to a heading must find it
  const links = await page.$$eval("#page-content a[href], header a[href]", (all) => all.map((a) => a.href));
  for (const link of new Set(links.filter((l) => l.startsWith(ORIGIN)))) {
    const url = new URL(link);
    const file = fileOf(link);
    const found = file && (!url.hash || fs.readFileSync(file, "utf8").includes(`id="${url.hash.slice(1)}"`));
    if (!found) check(`${route} links ${url.pathname}${url.hash}`, false);
  }
  const wide = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  check(`${route} opens, fits its width and holds text`, wide <= 1 && (await page.locator("h1").count()) === 1, `${wide}px too wide`);
}

// the network trains in the page, and what it draws changes
{
  await at("/examples/");
  const error = async () => Number(await page.locator("[data-error]").innerText());
  const drawn = () => page.locator(".wt-plot canvas:not([data-pictures])").evaluate((c) => c.toDataURL());
  await page.waitForFunction(() => document.querySelector("[data-error]")?.textContent !== "0.0", null, { timeout: 30000 });
  const [before, plot] = [await error(), await drawn()];
  await page.locator("[data-train]").click();
  await page.waitForFunction(() => document.querySelector("[data-step]").textContent === "320", null, { timeout: 60000 }).catch(() => {});
  const after = await error();
  check("the network learns the force and the plot follows", before > 0.3 && after < 0.001 && (await drawn()) !== plot, `error ${before} to ${after}`);
}

// the pictures: each button and the slider draw another one
{
  await at("/examples/");
  const drawn = () => page.locator("canvas[data-pictures]").evaluate((c) => c.toDataURL());
  const blank = await page.evaluate(() => Object.assign(document.createElement("canvas"), { width: 640, height: 340 }).toDataURL());
  await page.waitForTimeout(1500);
  const seen = [blank, await drawn()];
  for (const name of ["blur", "tones"]) { await page.locator(`[data-picture=${name}]`).click(); await page.waitForTimeout(500); seen.push(await drawn()); }
  await page.locator('input[aria-label="Width of the blur"]').fill("8");
  await page.waitForTimeout(500);
  seen.push(await drawn());
  check("each filter draws a picture of its own", new Set(seen).size === seen.length, `${new Set(seen).size} of ${seen.length} differ`);
}

// the playground: nothing of it is downloaded before a reader opens it, and its session goes on while they read another page
{
  const asked = [];
  page.on("request", (request) => { if (request.url().includes("/repl/")) asked.push(path.basename(request.url())); });
  const answered = (text) => page.waitForFunction((t) => [...document.querySelectorAll(".jr-out")].at(-1)?.textContent.trim() === t, text, { timeout: 60000 }).then(() => true, () => false);
  const enter = async (text) => { await page.locator(".jr textarea").fill(text); await page.locator(".jr textarea").press("Enter"); };
  const go = (name) => page.locator("header nav a:visible", { hasText: name }).first().click();
  await at("/");
  const before = asked.length;
  await go("Playground");
  await page.locator(".jr textarea").waitFor();
  await enter("x = 41");
  check("the playground downloads when it is opened, and answers", (await answered("41")) && before === 0, `${before} files before`);
  await enter("foreach(println, 1:60)");
  await page.waitForFunction(() => document.querySelector(".jr").dataset.state === "ready" && /\n60\s*$/.test([...document.querySelectorAll(".jr-out")].at(-1)?.textContent));   // (the output itself: it says ready for a run's first moments)
  await page.locator(".jr-screen").evaluate((e) => { e.scrollTop = 200; });
  const had = asked.length;
  await go("What Works");
  await page.locator("h1", { hasText: "works" }).waitFor();
  await page.goBack();
  await page.locator(".jr textarea").waitFor();
  const place = await page.locator(".jr-screen").evaluate((e) => e.scrollTop);
  await enter("x + 1");
  check("its session goes on after another page, where it was", (await answered("42")) && place === 200 && asked.length === had, `at ${place}, ${asked.slice(had)}`);
  await enter("while true end");
  await go("Getting Started");
  await page.locator("h1", { hasText: "Getting started" }).waitFor();
  check("another page opens while it runs", true);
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

if (fs.existsSync(START)) {
  await at("/start/index.html");
  await page.waitForFunction(() => document.getElementById("output").textContent.includes("5 squared is 25\n"), null, { timeout: 20000 })
    .then(() => check("docs/start/index.html prints the squares", true), () => check("docs/start/index.html prints the squares", false));
  await at("/start/greet.html");
  await page.waitForFunction(() => document.title === "Hello, visitor number 42", null, { timeout: 20000 })
    .then(() => check("docs/start/greet.mjs sets the title", true), () => check("docs/start/greet.mjs sets the title", false));
}
check("no error in the console", errors.length === 0, errors.join("\n"));

await browser.close();
if (problems.length) process.exit(1);
