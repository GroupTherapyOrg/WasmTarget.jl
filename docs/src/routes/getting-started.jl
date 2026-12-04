# getting-started.jl - Installation, quick start, @ccallable exports, and trimmable Julia guide.

() -> begin
    sec_cls = "wt-divider pt-12 space-y-5"
    h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"
    p(args...) = P(:class => "wt-body text-[15.5px]", args...)
    c(s) = Code(:class => "wt-code", s)

    sections = [
        ("installation", "Installation"),
        ("quick-start", "First Module"),
        ("exports", "Multi-Function Exports"),
        ("trimmable-julia", "Trimmable Julia"),
        ("optimization", "Config & Caching"),
        ("testing", "Running Tests"),
    ]

    PageWithTOC(
        sections,
        Div(
            :class => "max-w-3xl space-y-12",
            Div(
                :class => "space-y-4",
                P(:class => "wt-eyebrow", "Guide · Pure Julia to WasmGC"),
                H1(:class => "wt-display text-4xl sm:text-5xl", "Getting Started"),
                P(
                    :class => "wt-lede",
                    "Compile statically typed Julia functions to standalone WebAssembly GC binaries for modern browsers and Node.js 26+.",
                ),
            ),

            # 01 Installation
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "installation", :class => h2_cls, "Installation"),
                ),
                p(
                    "WasmTarget.jl installs directly from the Julia General registry. Its only package dependency is ",
                    c("Binaryen_jll"),
                    ", installed automatically for ",
                    c("wasm-opt"),
                    " optimization.",
                ),
                CodeBlock(
                    """using Pkg
Pkg.add("WasmTarget")""";
                    lang = "julia",
                ),
                p(
                    "To run compiled WasmGC modules outside the browser, use ",
                    Strong(:class => "text-[var(--text)]", "Node.js 26+"),
                    " (required for WasmGC and ",
                    c("try/catch"),
                    " exception handling) or any modern Chromium, Firefox, or Safari release.",
                ),
            ),

            # 02 Quick Start
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "quick-start", :class => h2_cls, "First Standalone Module"),
                ),
                p(
                    "Call ",
                    c("WasmTarget.compile(f, argtypes)"),
                    " with any Julia function and a tuple of concrete argument types. Pure numeric functions compile to standalone ",
                    c(".wasm"),
                    " binaries with zero host imports.",
                ),
                CodeBlock(
                    """using WasmTarget

add(a, b) = a + b

wasm_bytes = WasmTarget.compile(add, (Int32, Int32))
write("add.wasm", wasm_bytes)""";
                    lang = "julia",
                ),
                p("Load and call the exported function directly from JavaScript:"),
                CodeBlock(
                    """import fs from "node:fs";

const bytes = fs.readFileSync("add.wasm");
const { instance } = await WebAssembly.instantiate(bytes);
console.log(instance.exports.add(5, 3)); // 8""";
                    lang = "javascript",
                ),
            ),

            # 03 Multi-Function Exports
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "exports", :class => h2_cls, "Multi-Function Exports with @ccallable"),
                ),
                p(
                    "The entry function ",
                    c("f"),
                    " is exported under its method name. To export extra functions from the same WasmGC module (sharing the same types and globals), mark reachable methods with ",
                    c("Base.@ccallable"),
                    ", just like ",
                    c("juliac"),
                    ". Duplicate export names throw a ",
                    c("ProgramError"),
                    " at compile time.",
                ),
                CodeBlock(
                    """using WasmTarget

Base.@ccallable "vec_new" function _vec_new(n::Int64)::Vector{Float64}
    return zeros(Float64, n)
end

Base.@ccallable "vec_sum" function _vec_sum(v::Vector{Float64})::Float64
    s = 0.0
    for x in v
        s += x
    end
    return s
end

# Entry function references the reachable exports or compiles them together
function entry(n::Int64)::Float64
    return _vec_sum(_vec_new(n))
end

bytes = WasmTarget.compile(entry, (Int64,))""";
                    lang = "julia",
                ),
            ),

            # 04 Trimmable Julia
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "trimmable-julia", :class => h2_cls, "Writing Trimmable Julia"),
                ),
                p(
                    "WasmTarget.jl checks every program with ",
                    c("Core.Compiler.TrimVerifier"),
                    ". Because ",
                    c("WasmTarget.compile"),
                    " specializes on the entry argument types you provide, regular Julia code needs very few type annotations. In practice, trimmable code avoids abstract struct fields, non-",
                    c("const"),
                    " globals, and ",
                    c("Any"),
                    "-typed containers.",
                ),
                Div(
                    :class => "grid grid-cols-1 lg:grid-cols-2 gap-4 items-stretch",
                    CodePanel(
                        "Dynamic (Rejected)",
                        "OutsideSubset",
                        """struct Body
    mass::Real
    vel::Vector
end

scale = 2.0

function energy(bodies::Vector{Any})
    total = 0.0
    for b in bodies
        v2 = sum(x -> x^2, b.vel)
        total += 0.5 * b.mass * v2 * scale
    end
    return total
end""";
                        lang = "julia",
                    ),
                    CodePanel(
                        "Trimmable (Compiles)",
                        "Static WasmGC",
                        """struct Body{T}
    mass::T
    vel::Vector{T}
end

const SCALE = 2.0

function energy(bodies)
    total = 0.0
    for b in bodies
        v2 = 0.0
        for x in b.vel
            v2 += x * x
        end
        total += 0.5 * b.mass * v2 * SCALE
    end
    return total
end""";
                        lang = "julia",
                    ),
                ),
                p(
                    "When a call cannot be resolved statically, ",
                    c("WasmTarget.compile"),
                    " throws ",
                    c("RejectionError"),
                    " with an ",
                    c("OutsideSubset"),
                    " diagnostic showing Julia's verifier message and the exact call stack.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Diagnostic Tool"), Th("Macro"), Th("How It Helps"))),
                        Tbody(
                            Tr(
                                Td(A(:href => "https://github.com/aviatesk/JET.jl", :target => "_blank", :class => "wt-link", "JET.jl")),
                                Td(c("@report_call")),
                                Td("Finds type instabilities and dynamic dispatches before compilation."),
                            ),
                            Tr(
                                Td(A(:href => "https://github.com/JuliaLang/AllocCheck.jl", :target => "_blank", :class => "wt-link", "AllocCheck.jl")),
                                Td(c("@check_allocs")),
                                Td("Pinpoints unexpected heap allocations and runtime calls in hot numeric loops."),
                            ),
                            Tr(
                                Td(A(:href => "https://github.com/MilesCranmer/DispatchDoctor.jl", :target => "_blank", :class => "wt-link", "DispatchDoctor.jl")),
                                Td(c("@stable")),
                                Td("Enforces type stability across functions in unit tests so regressions fail fast."),
                            ),
                        ),
                    ),
                ),
            ),

            # 05 Configuration, Caching & Exception Modes
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "optimization", :class => h2_cls, "Configuration, Caching & Exception Modes"),
                ),
                p(
                    "Pass a ",
                    c("WasmTarget.Config"),
                    " and one or more ",
                    c("WasmTarget.Entry"),
                    " descriptors to control optimization level, incremental IR caching, exception lowering, and host imports:",
                ),
                CodeBlock(
                    """cfg = WasmTarget.Config(
    optimize = true,
    opt_level = :Os,
    exception_mode = :values,
    ir_cache = true,
    host_modules = String[],
)
bytes = WasmTarget.compile(WasmTarget.Entry(entry, (Int64,)); config = cfg)""";
                    lang = "julia",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Option"), Th("Default"), Th("Behavior"))),
                        Tbody(
                            Tr(
                                Td(c("optimize"), " / ", c("opt_level")),
                                Td(c("true"), " / ", c(":Os")),
                                Td("Runs Binaryen_jll wasm-opt passes (:Os, :Oz, :O1 through :O4). Set optimize = false for faster local iteration."),
                            ),
                            Tr(
                                Td(c("ir_cache")),
                                Td(c("false")),
                                Td("Caches validated world-pinned IR across repeated compiles in multi-island apps and notebook builds."),
                            ),
                            Tr(
                                Td(c("exception_mode")),
                                Td(c(":values")),
                                Td("Controls exception lowering: :values preserves Julia exception payloads, :control keeps try/catch control flow without payload boxes, and :none strips Wasm EH."),
                            ),
                            Tr(
                                Td(c("world")),
                                Td(c("Base.get_world_counter()")),
                                Td("Pins one world age across type inference, TrimVerifier, and global constant lookups."),
                            ),
                            Tr(
                                Td(c("host_modules")),
                                Td(c("String[]")),
                                Td("Lists JavaScript host modules (such as \"dom\" or \"canvas2d\") that typed ccall stubs are allowed to import."),
                            ),
                        ),
                    ),
                ),
            ),

            # 06 Running Tests
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "testing", :class => h2_cls, "Running the Test & Fuzz Suites"),
                ),
                CodeBlock(
                    """# Core unit test suite
julia --project=. -e 'using Pkg; Pkg.test()'

# Native-vs-Wasm differential test suite (requires Node.js 26+)
julia --project=. test/smoke.jl

# Aqua.jl package QA and Supposition.jl differential fuzzing
julia --project=test/fuzz test/fuzz/run.jl smoke""";
                    lang = "bash",
                ),
            ),
        ),
    )
end
