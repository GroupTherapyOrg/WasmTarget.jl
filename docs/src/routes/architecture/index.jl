# architecture/index.jl - Compilation pipeline, type mapping, and verification overview.

() -> begin
    sec_cls = "wt-divider pt-12 space-y-5"
    h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"
    p(args...) = P(:class => "wt-body text-[15.5px]", args...)
    c(s) = Code(:class => "wt-code", s)

    sections = [
        ("pipeline", "Compilation Pipeline"),
        ("closed-world", "Closed-World Verification"),
        ("control-flow", "Structured Control Flow"),
        ("type-mapping", "Julia to WasmGC Types"),
        ("verification", "Correctness Guarantees"),
        ("formal-models", "TLA+ & Differential Fuzzing"),
    ]

    PageWithTOC(
        sections,
        Div(
            :class => "max-w-3xl space-y-12",
            Div(
                :class => "space-y-4",
                P(:class => "wt-eyebrow", "Compiler Design · Verified End to End"),
                H1(:class => "wt-display text-4xl sm:text-5xl", "Architecture & Verification"),
                P(
                    :class => "wt-lede",
                    "WasmTarget.jl pairs Julia's own compiler frontend with a pure-Julia WasmGC backend, backed by automated verification checks, 50 TLA+ formal specifications, and differential tests against native Julia.",
                ),
            ),

            # 01 Compilation Pipeline
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "pipeline", :class => h2_cls, "End-to-End Compilation Pipeline"),
                ),
                p(
                    "Rather than re-implementing parsing, macro expansion, or type inference, WasmTarget.jl reads optimized typed code directly from Julia's native type inference. Every stage checks its inputs before handing off to the next.",
                ),
                PipelineDiagram(),
            ),

            # 02 Closed-World Verification
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "closed-world", :class => h2_cls, "Closed-World Inference & Verification"),
                ),
                p(
                    "Compilation starts by pinning a single ",
                    c("world"),
                    " age and running Julia type inference over your entry function with ",
                    c("WasmTarget.METHOD_TABLE"),
                    " layered on top of ",
                    c("Base"),
                    ". WasmTarget.jl collects every reachable function and immediately checks the whole call graph with ",
                    c("Core.Compiler.TrimVerifier"),
                    ".",
                ),
                p(
                    "Because code generation only accepts a verified ",
                    c("ClosedWorld"),
                    " value, any dynamic dispatch or unsupported call fails early with an exact source location before a single WebAssembly byte is emitted. Module constants and bindings are also snapshotted at that same pinned ",
                    c("world"),
                    " age into a verified intermediate representation.",
                ),
                CodeBlock(
                    """# Check trimmability without emitting bytes, or compile directly
world_age = Base.get_world_counter()
cw = WasmTarget.check_subset(f, argtypes, at, world_age; host_modules)
wasm_bytes = WasmTarget.compile(f, argtypes; world = world_age, optimize = true)""";
                    lang = "julia",
                ),
            ),

            # 03 Structured Control Flow & Exceptions
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "control-flow", :class => h2_cls, "Structured Control Flow & Exceptions"),
                ),
                p(
                    "Julia's typed intermediate representation expresses control flow as a flat list of basic blocks with arbitrary jumps, phi values, and exception regions. WebAssembly requires structured control flow (",
                    c("block"),
                    ", ",
                    c("loop"),
                    ", ",
                    c("br"),
                    ", ",
                    c("try/catch"),
                    ").",
                ),
                p(
                    "WasmTarget.jl transforms Julia's control-flow graph and dominator tree into nested WebAssembly blocks and loops, handling irreducible loops, phi-node copies, and ",
                    c("try"),
                    " / ",
                    c("catch"),
                    " / ",
                    c("finally"),
                    " exception scopes cleanly.",
                ),
            ),

            # 04 Julia to WasmGC Types
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "type-mapping", :class => h2_cls, "Julia to WasmGC Type Mapping"),
                ),
                p(
                    "Every concrete Julia type maps directly into the WebAssembly GC type section. Heap objects are managed by the browser or Node.js garbage collector with no linear-memory allocator overhead.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Julia Type"), Th("WasmGC Representation"), Th("Notes"))),
                        Tbody(
                            Tr(
                                Td(c("Int32"), " / ", c("Int64")),
                                Td(c("i32"), " / ", c("i64")),
                                Td("Unboxed scalar integers; smaller integer types pack cleanly in struct and array fields."),
                            ),
                            Tr(
                                Td(c("Float32"), " / ", c("Float64")),
                                Td(c("f32"), " / ", c("f64")),
                                Td("IEEE-754 scalars; Float16 converts through standard half-precision arithmetic."),
                            ),
                            Tr(
                                Td(c("struct"), " / ", c("mutable struct")),
                                Td(c("struct"), " (WasmGC)"),
                                Td("Immutable or mutable typed fields with runtime type IDs for subtype dispatch."),
                            ),
                            Tr(
                                Td(c("Tuple"), " / ", c("NamedTuple")),
                                Td(c("Record"), " struct"),
                                Td("Fixed-arity typed records with compile-time field layout."),
                            ),
                            Tr(
                                Td(c("Vector{T}"), " / ", c("Memory{T}")),
                                Td(c("struct"), " + ", c("WasmArray{T}")),
                                Td("Mutable GC-managed backing array with length and optional unassigned-element tracking."),
                            ),
                            Tr(
                                Td(c("String")),
                                Td(c("WasmArray{WasmI8}")),
                                Td("UTF-8 byte array internally; crosses to JS via wasm:js-string builtins."),
                            ),
                            Tr(
                                Td(c("WasmExternRef")),
                                Td(c("externref")),
                                Td("Opaque host reference for JS strings, DOM nodes, and canvas contexts."),
                            ),
                            Tr(
                                Td(c("Union{A, B}"), " / Closures"),
                                Td("Type ID + dispatch table"),
                                Td("Small unions branch on runtime type IDs; closures compile to typed capture structs."),
                            ),
                        ),
                    ),
                ),
            ),

            # 05 Correctness Guarantees
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "verification", :class => h2_cls, "Correctness Guarantees"),
                ),
                p(
                    "WasmTarget.jl relies on automated verification checks throughout the compiler and CI pipeline so bugs are caught before they reach users.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Guarantee"), Th("How It Is Checked"))),
                        Tbody(
                            Tr(
                                Td("Julia is ground truth"),
                                Td("Differential tests run native Julia and compiled WasmGC side by side and assert identical results."),
                            ),
                            Tr(
                                Td("Type-checked before code generation"),
                                Td("Core.Compiler.TrimVerifier rejects dynamic dispatch with located OutsideSubset errors."),
                            ),
                            Tr(
                                Td("Valid WebAssembly instructions"),
                                Td("The pure-Julia binary encoder validates operand types and control stacks as every instruction is written."),
                            ),
                            Tr(
                                Td("Single pinned world age"),
                                Td("Inference, method overlays, and constant lookups all read the same pinned world age."),
                            ),
                            Tr(
                                Td("Formal TLA+ specifications"),
                                Td("Core compiler algorithms are specified in TLA+ and exhaustively model-checked with TLC."),
                            ),
                            Tr(
                                Td("Zero regressions across Julia versions"),
                                Td("Full test, fuzz, and QA matrices run across supported Julia releases in CI."),
                            ),
                        ),
                    ),
                ),
            ),

            # 06 TLA+ & Differential Fuzzing
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "formal-models", :class => h2_cls, "TLA+ Specifications, Fuzzing & Package QA"),
                ),
                p(
                    "Core compiler passes carry formal TLA+ specifications under ",
                    c("dev/formal/"),
                    " (50 models verified with TLC, including negative counterexample checks that TLC must reject). Alongside formal model checking, differential fuzzing tests randomized Julia programs against native execution.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Layer"), Th("Scope"), Th("Tooling"))),
                        Tbody(
                            Tr(
                                Td("Formal Specs"),
                                Td("Control-flow structuring, exception handling, phi elimination, subtype dispatch, and record layout (50 models)"),
                                Td(c("TLC"), " + ", c("dev/formal/run_tlc.sh")),
                            ),
                            Tr(
                                Td("Differential Fuzzing"),
                                Td("5 bit-exact property suites (numerics, control flow, structs, vectors, strings) tested with optimize=false and optimize=true"),
                                Td(c("Supposition.jl"), " + Node 26+"),
                            ),
                            Tr(
                                Td("Package QA"),
                                Td("Method ambiguities, unbound type args, undefined exports, compat bounds, piracies, and single-dependency check"),
                                Td(c("Aqua.jl")),
                            ),
                        ),
                    ),
                ),
            ),
        ),
    )
end
