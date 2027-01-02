# routes/playground/index.jl: Julia's own prompt, running in the page. Its files come from lib/WasmREPL (docs/playground.jl).

# Nothing is downloaded until a reader opens this page. After that the card is kept while they look at other pages of the site, and put back
# with its session, whatever it is running, and where it was scrolled to. Its styles are the document's, so they are there before it is.
const _PLAYGROUND_JS = raw"""<script data-therapy-rerun>(async function () {
  var place = document.getElementById('playground'), kept = window.wasmrepl;
  if (!place) return;
  if (kept) {
    place.replaceWith(kept.card);
    kept.screen().scrollTop = kept.at;
    return;
  }
  kept = window.wasmrepl = { card: place, at: 0, screen: function () { return place.querySelector('.jr-screen') || place; } };
  window.addEventListener('therapy:router:before-swap', function () { if (place.isConnected) kept.at = kept.screen().scrollTop; });
  var base = new URL(place.dataset.files, location.href).href;
  try {
    var parts = await Promise.all([import(base + 'repl.mjs'), fetch(base + 'repl.css').then(function (r) { return r.text(); })]);
    var styles = new CSSStyleSheet();
    styles.replaceSync(parts[1]);
    document.adoptedStyleSheets = document.adoptedStyleSheets.concat(styles);
    parts[0].mountRepl(place, { base: base });
  } catch (e) {
    window.wasmrepl = null;
    place.textContent = 'The playground did not load: ' + e.message;
  }
})();</script>"""

() -> Div(
    :class => "space-y-8",
    Div(
        :class => "space-y-3",
        Div(:class => "flex flex-wrap items-center gap-3", H1(:class => "wt-display text-3xl sm:text-4xl", "Playground"), Span(:class => "wt-dev", "In development")),
        P(:class => "wt-lede", "An early look at Julia 1.14 itself in the browser. Its own parser, type inference and optimizer run here as WebAssembly, and no server runs your code."),
    ),
    Div(:id => "playground", :class => "wt-playground", Symbol("data-files") => docs_href("/" * Main.Playground.MOUNT) * "/"),
    RawHtml(_PLAYGROUND_JS),
    points(
        "It is not all of Julia yet. Some programs and packages fail, are slow, or print something else than Julia on your machine does.",
        ("Add packages written in Julia with ", code("]add"), ". 42 popular ones, DataFrames and Distributions among them, come already compiled and load in seconds."),
        ("It can use your GPU, in a browser with WebGPU. Press The GPU above the prompt for a first example, or add ", code("WasmGPU"), " and write your own function with KernelAbstractions.jl."),
        ("Packages that call C work if the playground has the library: FFTW, SQLite, Rmath and SuiteSparse today. ", page("/c-libraries/#playground", "C libraries"), " says what happens with the others."),
        "The first visit downloads about 23 MB. After that your browser has it, with the packages you added.",
        ("It is not part of the WasmTarget package. The work is on ", ext("https://github.com/GroupTherapyOrg/WasmTarget.jl/tree/feat/julia-in-the-page/lib/WasmREPL", "its own branch"), ", and ", ext("https://github.com/GroupTherapyOrg/WasmTarget.jl/issues", "reports"), " of what goes wrong help."),
    ),
)
