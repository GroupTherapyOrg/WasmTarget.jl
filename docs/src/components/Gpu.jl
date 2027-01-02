# Gpu.jl: the demos of the GPU page. Each is a Julia file of docs/gpu/demos beside what it draws (docs/gpu/demos.js runs it).

const GPU_FILES = joinpath(@__DIR__, "..", "..", "gpu")
"The part of a demo's file from the line that starts with `from` to the one before `to`."
function gpu_code(file::AbstractString, from::AbstractString, to::AbstractString)
    text = read(joinpath(GPU_FILES, "demos", file * ".jl"), String)
    first_ = findfirst(from, text); last_ = first_ === nothing ? nothing : findnext(to, text, last(first_))
    last_ === nothing && error("docs/gpu/demos/$file.jl has no part from `$from` to `$to`")
    return strip(text[first(first_):prevind(text, first(last_))])
end

gpu_slider((label, lo, hi, step, value, again)) = Label(
    :class => "wt-example-input", label,
    Input(
        Symbol("autocomplete") => "off", :type => "range", :min => lo, :max => hi, :step => step, :value => value, :class => "wt-range", Symbol("data-arg") => "",
        Symbol("data-again") => again ? "1" : "", Symbol("aria-label") => label,
    ),
    Span(:class => "tabular-nums min-w-[2rem]", value),
)
gpu_button((label, set)) = Button(:type => "button", :class => "wt-btn wt-btn-sm", Symbol("data-set") => set, label)
gpu_canvas(label) = Canvas(:width => 768, :height => 512, Symbol("aria-label") => label)

"A demo: its controls and picture, and the kernel that makes it. `controls` are (label, least, most, step, value, whether a change starts it again);
`fixed` are values its program takes before those."
GpuExample(name; size = 0, fixed = (), controls, buttons = (), code, reads = false, about = "runs on the GPU") = Div(
    :class => "wt-example", Symbol("data-gpu-demo") => name, Symbol("data-size") => string(size), (reads ? (Symbol("data-reads") => "",) : ())...,
    Div(:class => "wt-example-bar", gpu_button.(buttons)..., (Input(:type => "hidden", :value => v, Symbol("data-arg") => "") for v in fixed)..., gpu_slider.(controls)...),
    Div(:class => "wt-gpu-screen", gpu_canvas(name), Span(Symbol("data-note") => "", :class => "wt-gpu-note", "Loading")),
    Div(:class => "wt-live-foot", Span(Symbol("data-stats") => "", RawHtml("&nbsp;")), Span(Symbol("data-aside") => "")),
    Div(:class => "wt-gpu-code", CodePanel(name * ".jl", about, code)),
)

race_side(name, title, about) = Div(
    Div(:class => "wt-race-head", Strong(title), Span(:class => "tabular-nums", Span(Symbol("data-race") => name * "-steps", "0"), " steps")),
    gpu_canvas(title), P(:class => "wt-race-about", about),
)
race_bar(name, title) = Div(
    :class => "wt-race-row", Span(title), Div(:class => "wt-race-track", Div(:class => "wt-race-bar", Symbol("data-kind") => name, Symbol("data-race") => name * "-bar")),
    Span(:class => "tabular-nums", Symbol("data-race") => name * "-ms", RawHtml("&nbsp;")),
)
GpuRace() = Div(
    :class => "wt-example", Symbol("data-gpu-race") => "",
    Div(:class => "wt-example-bar", gpu_button.((("Maze", "0.029,0.057"), ("Coral", "0.055,0.062"), ("Rings", "0.039,0.058"), ("Cells", "0.018,0.051")))..., gpu_slider.((("Feed rate", "0.01", "0.07", "0.001", "0.055", false), ("Kill rate", "0.045", "0.068", "0.0005", "0.062", false)))...),
    Div(:class => "wt-race", race_side("cpu", "CPU", "Plain Julia loop, compiled to WebAssembly"), race_side("gpu", "GPU", "The same Julia function, run for every cell at once"), Span(Symbol("data-race") => "note", :class => "wt-gpu-note", "Loading")),
    Div(:class => "wt-race-bars", P(:class => "wt-race-times", Strong(Symbol("data-race") => "times", RawHtml("&nbsp;")), Span("Time per step, measured on your machine right now. Shorter is faster")), race_bar("cpu", "CPU"), race_bar("gpu", "GPU")),
    Div(:class => "wt-gpu-code", CodePanel("race.jl", "the same function on both", gpu_code("race", "@inline function react", "@inline function shade") * "\n\n# on the CPU\n" * gpu_code("race_cpu", "function step!", "function frame") * "\n\n# on the GPU\n" * gpu_code("race_gpu", "@kernel function step!", "@kernel function colour!"))),
)

"Where the work stands, in order: (when, what, text)."
GpuPath(steps...) = Div(
    :class => "wt-table-wrap",
    Table(:class => "wt-table", Tbody([Tr(Td(:class => "whitespace-nowrap", state), Td(Strong(title), ". ", text...)) for (state, title, text) in steps]...)),
)

const GPU_SCRIPT = raw"""<script data-therapy-rerun>import(document.querySelector('[data-gpu-files]').dataset.gpuFiles + 'demos.js').then(function (m) { m.mount(); });</script>"""
