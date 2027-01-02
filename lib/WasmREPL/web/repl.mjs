// A Julia prompt in a card: `mountRepl(element, { base, examples })`. `base` is the folder that worker.js and what it loads are in.
//
// The page is never blocked: Julia runs in a worker. What is typed or clicked while it loads or runs waits its turn, each input at its own prompt.
const examplesOfJulia = {
  'The GPU': [`using Pkg; Pkg.add(["KernelAbstractions", "WasmGPU"])`, `using KernelAbstractions, WasmGPU`,
    `@kernel function julia!(image, a, zoom)
    i, j = @index(Global, NTuple)
    w, h = size(image)
    z = ComplexF32(3.2f0 * i / w - 1.6f0, 1.8f0 * j / h - 0.9f0) / zoom
    c = 0.7885f0 * cis(a)
    n = 0
    while abs2(z) < 256 && n < 150
        z = z^2 + c; n += 1
    end
    v = 3 + 0.15f0 * (n - log2(log2(abs2(z))))
    shade(s) = 0.5f0 + 0.5f0 * cos(s)
    @inbounds image[i, j] = abs2(z) < 256 ? rgb(0f0, 0f0, 0f0) : rgb(shade(v), shade(v + 0.6f0), shade(v + 1))
end`,
    `image = WebGPUArray{UInt32}(undef, 960, 540)`, `animate(image) do x, y, t              # move the mouse over it
    julia!(WebGPUBackend())(image, 6x + t / 10, 0.6f0 + 2y; ndrange = size(image))
end`],
  'GPU arrays': [`using Pkg; Pkg.add("WasmGPU")`, `using WasmGPU`, `x = WebGPUArray(rand(Float32, 1_000_000))`, `y = x .^ 2 .+ 1`, `sum(y)`, `maximum(y)`, `a = WebGPUArray(rand(Float32, 200, 200)); a * a`],
  'Types and methods': [`abstract type Shape end`, `struct Circle <: Shape; r::Float64; end`, `struct Box <: Shape; w::Float64; h::Float64; end`,
    `area(c::Circle) = π * c.r^2`, `area(b::Box) = b.w * b.h`, `sum(area, Shape[Circle(1), Box(2, 3), Circle(0.5)])`],
  'Matrices': [`using LinearAlgebra`, `A = [4.0 1 0; 1 3 1; 0 1 2]`, `A \\ [1.0, 2, 3]`, `eigvals(A)`],
  'What the compiler sees': [`f(x) = 2x + 1`, `@code_typed f(1.0)`],
  'A macro': [`macro twice(ex)
    :($(esc(ex)); $(esc(ex)))
end`, `n = 1`, `@twice n *= 3`, `@macroexpand @twice f(x)`],
  'Tasks': [`ch = Channel{Int}(2) do c
    foreach(i -> put!(c, i^2), 1:5)
end`, `collect(ch)`],
  'Tests': [`using Test`, `@testset "arithmetic" begin
    @test 1 + 1 == 2
    @test sqrt(2)^2 ≈ 2
    @test_throws DomainError sqrt(-1)
end`],
  'A package': [`using Pkg; Pkg.add("Primes")`, `using Primes`, `factor(2026)`],
  'An error': [`g(x) = x > 2 ? error("too large: ", x) : g(x + 1)`, `g(1)`],
};
const seconds = (ms) => ms < 1000 ? `${Math.round(ms)} ms` : `${(ms / 1000).toFixed(1)} s`;
const quoted = (s) => '"' + s.replace(/[\\"$]/g, '\\$&').replace(/\n/g, '\\n') + '"';
const make = (tag, name = '', ...inside) => { const e = document.createElement(tag); if (name) e.className = name; e.append(...inside); return e; };
const marks = { julia: 'julia> ', help: 'help?> ', pkg: 'pkg> ' };
const sources = {
  julia: (text) => text,
  help: (text) => `import REPL; Core.eval(Main, REPL.helpmode(${quoted(text)}))`,
  pkg: (text) => `import Pkg; Pkg.REPLMode.pkgstr(${quoted(text)})`,
};
const opens = /\b(function|for|while|if|let|begin|struct|module|macro|try|quote|do)\b/g;
const depth = (text) => { const l = text.split('\n').at(-1); return /^\s*/.exec(l)[0].length + (/^\s*(function|for|while|if|let|begin|struct|mutable|module|macro|try|quote|do)\b|\bdo\b|\bbegin\s*$/.test(l) ? 4 : 0); };
// whether more is to come, asked while Julia's own parser is busy
const seemsOpen = (text) => { const bare = text.replace(/"(\\.|[^"\\])*"|#.*/g, ''); const n = (r) => (bare.match(r) ?? []).length; return n(opens) > n(/\bend\b/g) || n(/[([{]/g) > n(/[)\]}]/g); };
// an input as it is shown once entered
const words = /(#.*)|("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])')|(@[\w.]+)|\b(abstract|baremodule|begin|break|catch|const|continue|do|else|elseif|end|export|false|finally|for|function|global|if|import|in|isa|let|local|macro|module|mutable|nothing|primitive|public|quote|return|struct|true|try|type|using|where|while)\b|(?<![\w])(\d[\w.]*)/g;
function colored(text) {
  const out = make('pre'); let at = 0;
  for (const m of text.matchAll(words)) {
    out.append(text.slice(at, m.index), make('span', ['jr-say', 'jr-text', 'jr-macro', 'jr-key', 'jr-num'][m.slice(1).findIndex((x) => x !== undefined)], m[0]));
    at = m.index + m[0].length;
  }
  out.append(text.slice(at));
  return out;
}
// what a download is for, from its address
function about(url) {
  let m = /\/General(?:@master|\/master)\/(?:jll\/)?\w\/([^/]+)\//.exec(url); if (m) return `Reading the registry: ${m[1]}`;
  m = /\/gh\/[^/]+\/([^/@]+?)(?:\.jl)?@(?:.*-)?(v[\d.]+)/.exec(url) ?? /packages\/gh\/[^/]+\/([^/@]+?)(?:\.jl)?@(?:.*-)?(v[\d.]+)/.exec(url);
  return m ? `Downloading ${m[1]} ${m[2]}` : 'Downloading';
}

export function mountRepl(root, { base = './', examples = examplesOfJulia, title = 'Julia 1.14' } = {}) {
  const button = (name, text, tip, act) => { const b = make('button', name, text); b.type = 'button'; b.title = tip; b.onclick = act; return b; };
  const tries = make('div', 'jr-tries', make('span', '', 'Try'));
  const dot = make('span', 'jr-dot'), state = make('span', 'jr-state'), track = make('span', 'jr-line', make('i'));
  const stop = button('jr-stop', 'Stop', 'Ends the running program and starts a new session', () => halt());
  const clear = button('jr-clear', 'Clear', 'Clears the screen (Ctrl+L)', () => { wipe(); source.focus({ preventScroll: true }); });
  const bar = make('div', 'jr-bar', dot, make('b', '', title), state, clear, stop, track);
  const hello = make('p', 'jr-hello', 'Type Julia and press Enter, or pick an example. No server runs your code.');
  const log = make('div'), mark = make('span', 'jr-mark'), source = make('textarea'), choices = make('pre', 'jr-choices');
  const line = make('div', 'jr-in jr-prompt', mark, source), screen = make('div', 'jr-screen', hello, log);
  const keys = make('div', 'jr-keys');
  keys.innerHTML = '<span><kbd>Enter</kbd> run</span><span><kbd>Shift Enter</kbd> new line</span><span><kbd>Tab</kbd> complete</span><span><kbd>↑</kbd> <kbd>↓</kbd> history</span><span><kbd>?</kbd> help</span><span><kbd>]</kbd> packages</span>';
  root.classList.add('jr'); root.replaceChildren(tries, bar, screen, keys);
  Object.assign(source, { rows: 1, spellcheck: false, autocapitalize: 'off', autocomplete: 'off' }); source.setAttribute('aria-label', 'Julia input');
  log.setAttribute('role', 'log'); state.setAttribute('role', 'status');

  let worker, ready = false, current = null, waiting = [], group = null, now = 'julia', ticking = 0, count = 0, live = null, ended = null;
  const asked = new Map(), past = JSON.parse(sessionStorage.getItem('past') ?? '[]');
  let at = past.length, draft = '';

  // ---- the state, said in the bar and at the running input ----
  function say(kind, text) { root.dataset.state = kind; state.textContent = text; stop.hidden = kind !== 'running'; }
  // the view stays at the end as more is written, until its reader scrolls up, by however little, and again once they are back. (Told by the way it
  // moves, not by how far it is from the end: a browser that scrolls smoothly starts with less than a pixel.)
  let atEnd = true, lastTop = 0, lastHeight = 0;
  screen.addEventListener('wheel', (e) => { if (e.deltaY < 0 && screen.scrollTop > 0) atEnd = false; }, { passive: true });
  screen.addEventListener('scroll', () => {
    const top = screen.scrollTop, height = screen.scrollHeight;
    if (top < lastTop && height >= lastHeight) atEnd = false;
    else if (height - top - screen.clientHeight < 2) atEnd = true;
    lastTop = top; lastHeight = height;
  }, { passive: true });
  const near = () => atEnd;
  const endOf = (row) => row.offsetTop - screen.offsetTop + row.offsetHeight + 8;
  const follow = (was) => { if (was) screen.scrollTop = screen.scrollHeight; };
  function tick() {
    if (!current) return;
    const ms = performance.now() - current.from;
    if (ms < 150) return;                                    // (most answers are there before a sign of work could be read)
    const was = near(), text = `${current.doing ?? 'Running'} · ${(ms / 1000).toFixed(1)} s`;
    if (!current.tail) { current.tail = make('div', 'jr-tail', make('span', 'jr-spin'), make('span')); current.row.append(current.tail); }
    current.tail.lastChild.textContent = text;
    say('running', text);
    follow(was);
  }

  // ---- inputs: each has a row, and runs when its turn comes ----
  function begin(name) {                                     // a group of inputs, with the prompt after its last
    const typing = document.activeElement === source;
    if (group) group.style.minHeight = '';
    group = make('section'); if (name) group.append(make('div', 'jr-name', name));
    group.append(line, choices); log.append(group);
    if (typing) source.focus({ preventScroll: true });
  }
  function submit(text, as = 'julia', chip = null) {
    const row = make('div', `jr-entry jr-${as}`), took = make('span', 'jr-took'), out = make('pre', 'jr-out');
    row.append(make('div', 'jr-in', make('span', 'jr-mark', marks[as]), as === 'julia' ? colored(text) : make('pre', '', text), took), out);
    line.before(row);
    if (!text.trim()) return;
    const entry = { text, as, row, took, out, chip, said: '' };
    waiting.push(entry);
    if (current || !ready) row.classList.add('jr-waiting');
    next();
  }
  function next() {
    if (!ready || current || !waiting.length) return;
    current = waiting.shift();
    current.row.classList.remove('jr-waiting');
    current.from = performance.now();
    stop.hidden = false;
    ticking = setInterval(tick, 100);
    worker.postMessage({ kind: 'run', source: sources[current.as](current.text) });
  }
  function finish(ms) {
    clearInterval(ticking);
    const was = near(), done = current;
    current = null;
    done.tail?.remove();
    if (ms >= 100) done.took.textContent = seconds(ms);
    if (done.chip && !waiting.some((e) => e.chip === done.chip)) done.chip.setAttribute('aria-pressed', 'false');
    say('ready', 'Ready');
    if (done.as === 'help' && !waiting.length) screen.scrollTop = done.row.offsetTop - screen.offsetTop - 8;      // (help is read from its top)
    else follow(was);
    next();
  }
  // a picture a program made on the GPU: one canvas for each input, whose picture the next takes the place of
  function draw(picture, entry) {
    if (!entry) return picture.close();
    const first = !entry.pen;
    if (first) {
      const canvas = make('canvas', 'jr-picture');
      canvas.setAttribute('role', 'img'); canvas.setAttribute('aria-label', 'The picture the program drew');
      entry.row.append(canvas); entry.pen = canvas.getContext('bitmaprenderer');
    }
    const canvas = entry.pen.canvas;
    if (canvas.width !== picture.width || canvas.height !== picture.height) { canvas.width = picture.width; canvas.height = picture.height; }
    entry.pen.transferFromImageBitmap(picture);
    if (first && near()) screen.scrollTop = Math.max(screen.scrollTop, endOf(entry.row) - screen.clientHeight);      // (a program's picture is what it is run for)
  }
  // a live picture: the worker draws it, and is told where the mouse is and whether it can be seen
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  function animate(on) {
    if (!on || !current?.pen) { live = null; return; }
    const l = live = ended = { entry: current, x: 0.5, y: 0.5, told: '' }, canvas = l.entry.pen.canvas;
    canvas.onpointermove = (e) => { const r = canvas.getBoundingClientRect(), part = (v) => Math.min(Math.max(v, 0), 1); l.x = part((e.clientX - r.left) / r.width); l.y = part((e.clientY - r.top) / r.height); };
    function tell() {
      if (live !== l) return document.removeEventListener('visibilitychange', tell);
      const r = canvas.getBoundingClientRect(), s = screen.getBoundingClientRect(), top = Math.max(s.top, 0), bottom = Math.min(s.bottom, innerHeight);
      const look = { x: l.x, y: l.y, seen: !document.hidden && canvas.isConnected && r.bottom > top && r.top < bottom, still: still.matches }, as = JSON.stringify(look);
      if (as !== l.told) { l.told = as; worker.postMessage({ kind: 'look', source: look }); }
    }
    document.addEventListener('visibilitychange', tell);     // (a page that is hidden has no next frame)
    (function step() { tell(); if (live === l) requestAnimationFrame(step); })();
  }
  // what a program printed; Julia's error line in its own color, and the stack trace folded
  function show(value, entry = current) {
    if (!entry) return;
    const was = near(), out = entry.out;
    entry.said += value;
    const text = entry.said, error = text.search(/^ERROR: /m);
    if (error < 0) { out.append(value); return follow(was); }
    const rest = text.slice(error), trace = rest.search(/^Stacktrace:$/m);
    out.replaceChildren(text.slice(0, error), make('span', 'jr-bad', 'ERROR:'), rest.slice(6, trace < 0 ? undefined : trace).trimEnd());
    if (trace >= 0) {
      const lines = rest.slice(trace).trimEnd().split('\n').slice(1), frames = lines.filter((l) => /^\W*\[\d+\]/.test(l)).length;
      const fold = make('details', '', make('summary', '', `Stacktrace, ${frames} ${frames === 1 ? 'frame' : 'frames'}`), make('pre', '', lines.join('\n')));
      out.append(fold);
    }
    follow(was);
  }
  function example(chip, name, lines) {
    begin(name);
    chip.setAttribute('aria-pressed', 'true');
    for (const text of lines) { submit(text, 'julia', chip); past.push(text); }
    at = past.length; mode('julia');
    atEnd = true;
    group.style.minHeight = `${screen.clientHeight - 32}px`;   // (room for it to start at the top)
    screen.scrollTo({ top: group.offsetTop - screen.offsetTop - 8, behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' });
    if (matchMedia('(pointer: fine)').matches) source.focus({ preventScroll: true });
  }
  function wipe() { hello.remove(); begin(); log.replaceChildren(group); for (const e of [current, ...waiting]) if (e) line.before(e.row); }
  function halt() {
    worker.terminate(); asked.clear(); clearInterval(ticking);
    current?.tail?.remove();
    current?.out.append(make('div', 'jr-note', 'Stopped. Julia starts again, without what was defined.'));
    for (const e of waiting) e.row.remove();
    for (const c of tries.querySelectorAll('button')) c.setAttribute('aria-pressed', 'false');
    current = null; waiting = []; live = null;
    start();
  }

  // ---- the worker ----
  function start() {
    ready = false;
    say('loading', 'Loading'); track.classList.add('jr-unknown');
    worker = new Worker(new URL('worker.js', new URL(base, document.baseURI)), { type: 'module' });
    worker.onmessage = ({ data: { kind, value, id } }) => {
      if (kind === 'loading') {
        const { had, size } = value, mb = (n) => (n / 1e6).toFixed(1);
        track.classList.toggle('jr-unknown', !size || had >= size); track.firstChild.style.setProperty('--jr-part', size ? had / size : 0);
        say('loading', size && had >= size ? 'Starting' : size ? `Downloading, ${mb(had)} of ${mb(size)} MB` : `Downloading, ${mb(had)} MB`);
      } else if (kind === 'output') show(value);
      else if (kind === 'picture') draw(value, id === 'live' ? live?.entry : current);
      else if (kind === 'live') animate(value);
      else if (kind === 'ended') show(value, ended?.entry);
      else if (kind === 'download') { if (current) current.doing = about(value); }
      else if (kind === 'compiled') { if (current) current.doing = `Running, ${value} ${value === 1 ? 'function' : 'functions'} compiled`; }
      else if (kind === 'ahead') { for (const l of value) ahead(...l.split(' ')); }      // (into the browser's cache, where the worker finds them)
      else if (kind === 'answer') { asked.get(id)?.(value); asked.delete(id); }
      else if (kind === 'broken') say('broken', `This browser could not start Julia: ${value}`);
      else if (kind === 'ready') { ready = true; say('ready', 'Ready'); next(); }
      else if (kind === 'done') finish(value);
    };
    worker.onerror = (e) => say('broken', `Julia did not start: ${e.message || 'its worker did not load'}`);
  }
  const ahead = (url, other) => fetch(url).then((r) => r.ok || !other ? r.arrayBuffer() : ahead(other)).catch(() => {});
  const ask = (text) => new Promise((done) => { asked.set(++count, done); worker.postMessage({ kind: 'ask', source: text, id: count }); });

  // ---- the prompt ----
  function mode(m) { now = m; line.className = `jr-in jr-prompt jr-${m}`; mark.textContent = marks[m]; }
  function type(s) { source.setRangeText(s, source.selectionStart, source.selectionEnd, 'end'); screen.scrollTop = screen.scrollHeight; }
  async function enter() {
    const text = source.value, as = now;
    source.value = '';                                       // (what is typed from here on is the next input's, or this one's next line)
    if (as === 'julia' && text.trim()) {
      const open = ready && !current && !waiting.length ? await ask(`Base.incomplete_tag(Meta.parseall(${quoted(text)}).args[end]) !== :none`) === 'true' : seemsOpen(text);
      if (open) { source.setRangeText(`${text}\n${' '.repeat(depth(text))}`, 0, 0, 'end'); source.selectionStart = source.selectionEnd = source.value.length; screen.scrollTop = screen.scrollHeight; return; }
    }
    past.push(text); at = past.length; draft = ''; sessionStorage.setItem('past', JSON.stringify(past.slice(-200)));
    choices.textContent = '';
    submit(text, as);
    if (as === 'help') mode('julia');
    screen.scrollTop = screen.scrollHeight;
  }
  async function complete() {
    const text = source.value.slice(0, source.selectionStart);
    if (/(^|\n)\s*$/.test(text)) return type('    ');
    if (!ready || current) return;
    const said = await ask(`import REPL; let (c, r, ok) = REPL.completions(${quoted(text)}, ${new TextEncoder().encode(text).length}); println(first(r), " ", last(r)); foreach(println, unique!(map(REPL.completion_text, c))); end`);
    const [place, ...names] = said.split('\n').filter((s) => s);
    if (!names.length || !/^\d+ \d+$/.test(place ?? '')) return;
    const from = new TextDecoder().decode(new TextEncoder().encode(text).slice(0, Number(place.split(' ')[0]) - 1)).length;
    let same = names[0]; for (const n of names) while (!n.startsWith(same)) same = same.slice(0, -1);
    if (same.length > text.length - from) source.setRangeText(same, from, text.length, 'end');
    choices.textContent = names.length > 1 ? names.slice(0, 80).join('  ') + (names.length > 80 ? `  and ${names.length - 80} more` : '') : '';
    screen.scrollTop = screen.scrollHeight;
  }
  source.onkeydown = (e) => {
    if (e.key !== 'Tab') choices.textContent = '';
    if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); enter(); }
    else if (e.key === 'Tab' && !e.shiftKey && source.value) { e.preventDefault(); complete(); }
    else if ((e.key === '?' || e.key === ']') && !source.value && now === 'julia') { e.preventDefault(); mode(e.key === '?' ? 'help' : 'pkg'); }
    else if (e.key === 'Backspace' && !source.value && now !== 'julia') mode('julia');
    else if (e.key === 'ArrowUp' && !source.value.slice(0, source.selectionStart).includes('\n') && at > 0) { e.preventDefault(); if (at === past.length) draft = source.value; source.value = past[--at]; }
    else if (e.key === 'ArrowDown' && !source.value.slice(source.selectionStart).includes('\n') && at < past.length) { e.preventDefault(); source.value = ++at === past.length ? draft : past[at]; }
    else if (e.key === 'l' && e.ctrlKey) { e.preventDefault(); wipe(); }
  };
  screen.onclick = (e) => { if (!getSelection().toString() && !e.target.closest('summary')) source.focus({ preventScroll: true }); };
  for (const [name, lines] of Object.entries(examples)) {
    const chip = button('', name, `Runs in the prompt: ${name}`, () => example(chip, name, lines));
    chip.setAttribute('aria-pressed', 'false'); tries.append(chip);
  }
  if (!Object.keys(examples).length) tries.remove();
  mode('julia'); begin();
  start();
  return { submit, stop: halt, clear: wipe };
}
