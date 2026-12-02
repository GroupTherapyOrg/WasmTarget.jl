# architecture/index.jl - Compilation pipeline, type lowering, and 12/12 Formal Charter verification.

() -> begin
    sec_cls = "wt-divider pt-12 space-y-5"
    h2_cls = "wt-title text-2xl sm:text-3xl scroll-mt-24"
    p(args...) = P(:class => "wt-body text-[15.5px]", args...)
    c(s) = Code(:class => "wt-code", s)

    sections = [
        ("pipeline", "Compilation Pipeline"),
        ("closed-world", "Closed-World Typestate"),
        ("control-flow", "CFG Stackifier & EH"),
        ("type-lowering", "WasmGC Type Lowering"),
        ("verification", "12/12 Formal Charter"),
        ("formal-models", "TLA+ & Differential Fuzzing"),
    ]

    PageWithTOC(
        sections,
        Div(
            :class => "max-w-3xl space-y-12",
            Div(
                :class => "space-y-4",
                P(:class => "wt-eyebrow", "Internals · Valid by Construction"),
                H1(:class => "wt-display text-4xl sm:text-5xl", "Architecture & Verification"),
                P(
                    :class => "wt-lede",
                    "WasmTarget.jl pairs Julia's own compiler frontend with a clean-room WasmGC backend structured after dart2wasm, enforced by load-time construction checks and 50 TLA+ formal models.",
                ),
            ),

            # 01 Compilation Pipeline
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "pipeline", :class => h2_cls, "End-to-End Compilation Pipeline"),
                ),
                p(
                    "Rather than re-implementing parsing, macro expansion, or type inference, WasmTarget.jl consumes Julia 1.12 and 1.13 optimized typed IR directly. Every stage enforces its preconditions through Julia's type system.",
                ),
                PipelineDiagram(),
            ),

            # 02 Closed-World Typestate
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "closed-world", :class => h2_cls, "Closed-World Inference & Typestate"),
                ),
                p(
                    "Inference runs in exactly one place: the sole verifying inner constructor of ",
                    c("ClosedWorld"),
                    ". It drives ",
                    c("WasmInterpreter"),
                    " (an overlay interpreter reading ",
                    c("WasmTarget.METHOD_TABLE"),
                    " on top of ",
                    c("Base"),
                    " at a single pinned ",
                    c("world"),
                    " age), resolves bare ",
                    c(":invoke"),
                    " targets, queues reachable runtime ports, and immediately runs ",
                    c("Core.Compiler.TrimVerifier"),
                    ".",
                ),
                p(
                    "Because ",
                    c("ClosedWorld"),
                    " exposes no unverified constructor, no downstream lowering stage can ever receive an unverified program. Likewise, ",
                    c("NirWorld"),
                    " converts a verified ",
                    c("ClosedWorld"),
                    " into closed-sum ",
                    c("NirStmt"),
                    " and ",
                    c("NirValue"),
                    " nodes where module bindings are snapshotted once at ",
                    c("world"),
                    ".",
                ),
                CodeBlock(
                    """# Pipeline dataflow inside WasmTarget.compile
world_age  = Base.get_world_counter()
cw         = check_subset(f, argtypes, at, world_age; standalone = true, host_modules)
nir_world  = NirWorld(cw)             # Closed-sum NIR, bindings frozen at world_age
wasm_bytes = compile_world(cw, at; optimize = true)""";
                    lang = "julia",
                ),
            ),

            # 03 CFG Stackifier & EH
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "control-flow", :class => h2_cls, "CFG Stackifier & Exception Handling"),
                ),
                p(
                    "Julia's optimized SSA IR represents control flow as a flat list of basic blocks with arbitrary branches, phi nodes, and exception regions. WebAssembly requires structured control flow (",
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
                    "WasmTarget.jl ports LLVM's WebAssembly CFG Stackifier directly over Julia's CFG and dominator tree, handling irreducible loops (",
                    c("FixIrreducible.tla"),
                    "), phi elimination (",
                    c("PhiElimination.tla"),
                    "), and structured ",
                    c("try"),
                    " / ",
                    c("catch"),
                    " / ",
                    c("finally"),
                    " lowering onto Wasm ",
                    c("try/catch"),
                    " tags (",
                    c("CFGStackifyEH.tla"),
                    ").",
                ),
            ),

            # 04 WasmGC Type Lowering
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "type-lowering", :class => h2_cls, "Julia to WasmGC Representation"),
                ),
                p(
                    "Two canonical translators (",
                    c("translate_type"),
                    " and ",
                    c("translate_storage_type"),
                    ") map every Julia type into the WasmGC type section. Heap objects use native browser and Node.js garbage collection with zero linear-memory allocator overhead.",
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
                                Td("Unboxed scalar primitives; Int8/Int16/UInt* pack in struct and array storage."),
                            ),
                            Tr(
                                Td(c("Float32"), " / ", c("Float64")),
                                Td(c("f32"), " / ", c("f64")),
                                Td("IEEE-754 scalars; Float16 lowers via soft-promoted half precision."),
                            ),
                            Tr(
                                Td(c("struct"), " / ", c("mutable struct")),
                                Td(c("struct"), " (WasmGC)"),
                                Td("Immutable or mutable typed fields with class-ID headers for subtype dispatch."),
                            ),
                            Tr(
                                Td(c("Tuple"), " / ", c("NamedTuple")),
                                Td(c("Record"), " struct"),
                                Td("Fixed-arity typed records with compile-time layout and splat lowering."),
                            ),
                            Tr(
                                Td(c("Vector{T}"), " / ", c("Memory{T}")),
                                Td(c("struct"), " + ", c("WasmArray{T}")),
                                Td("Mutable GC-managed backing array plus length and optional isSet tracking."),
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
                                Td(c("ClassId"), " + ", c("DispatchTable")),
                                Td("Small unions narrow via class-ID checks; closures lower to typed env structs."),
                            ),
                        ),
                    ),
                ),
            ),

            # 05 12/12 Formal Charter
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "verification", :class => h2_cls, "12/12 Formal Charter Verification"),
                ),
                p(
                    "WasmTarget.jl enforces its architecture by construction at package load time through 12 closed Charter clauses (",
                    c("C0"),
                    " through ",
                    c("C11"),
                    "). Violations reject the package load itself rather than waiting for downstream tests.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Clause"), Th("Guarantee"), Th("Enforcement Mechanism"))),
                        Tbody(
                            Tr(Td(c("C0")), Td("Charter holds by construction"), Td("Every lock carries a planted negative test run in every gate.")),
                            Tr(Td(c("C1")), Td("One path per fact"), Td("Single inference entry, ClassIdNumbering, NirBinding, and RUNTIME_PORTS.")),
                            Tr(Td(c("C2")), Td("Ported, never invented"), Td("Every definition carries a resolved @parity or @quarantine pin anchor.")),
                            Tr(Td(c("C3")), Td("Julia is ground truth"), Td("Differential oracle compares native Julia directly against WasmGC.")),
                            Tr(Td(c("C4")), Td("Strict internal typing"), Td("Typed signatures, fields, return annotations, and checked stack emissions.")),
                            Tr(Td(c("C5")), Td("Wrong choices cannot land"), Td("Closed @closed sums matched @exhaustive and sealed cyclic owners.")),
                            Tr(Td(c("C6")), Td("Correct or loud, located"), Td("ClosedWorld and NirWorld typestates; located OutsideSubset errors.")),
                            Tr(Td(c("C7")), Td("Valid by construction"), Td("WasmBuilder validates every instruction into sealed ModuleBytes.")),
                            Tr(Td(c("C8")), Td("Formal methods throughout"), Td("Bidirectional TLA+ anchors verified at package load against dev/formal.")),
                            Tr(Td(c("C9")), Td("Zero bloat or staleness"), Td("No dead files, fossil comments, or duplicate derived state.")),
                            Tr(Td(c("C10")), Td("Monotone landing gate"), Td("Differential corpus and ladder prevent passing cases from regressing.")),
                            Tr(Td(c("C11")), Td("100% port completeness"), Td("Total coverage of pinned dart2wasm and wasm_builder definitions.")),
                        ),
                    ),
                ),
            ),

            # 06 TLA+ & Differential Fuzzing
            Section(
                :class => sec_cls,
                Div(:class => "space-y-1",
                    H2(:id => "formal-models", :class => h2_cls, "TLA+ Models, Supposition.jl Fuzzing & Aqua.jl"),
                ),
                p(
                    "Algorithmic subsystems carry TLA+ specifications under ",
                    c("dev/formal/"),
                    " (50 base models, 56 ",
                    c("MC*.tla"),
                    " instances, and 176 ",
                    c("*Broken.cfg"),
                    " negative specs that TLC must reject). At package load, ",
                    c("check_formal_anchors"),
                    " and ",
                    c("check_formal_implements"),
                    " verify that every source definition and TLA+ model reference resolve bidirectionally.",
                ),
                Div(
                    :class => "wt-table-wrap",
                    Table(
                        :class => "wt-table",
                        Thead(Tr(Th("Layer"), Th("Scope"), Th("Tooling"))),
                        Tbody(
                            Tr(
                                Td("Formal Specs"),
                                Td("CFGStackify, CFGStackifyEH, PhiElimination, ClassIdNumbering, SubtypeRelation, RecordLayout, NirHandoff (50 models)"),
                                Td(c("TLC"), " + ", c("dev/formal/run_tlc.sh")),
                            ),
                            Tr(
                                Td("Property Fuzzing"),
                                Td("5 bit-exact differential suites (numerics, controlflow, structs, vectors, strings) compiled with optimize=false and optimize=true"),
                                Td(c("Supposition.jl"), " + Node 26+"),
                            ),
                            Tr(
                                Td("Package QA"),
                                Td("Ambiguities, unbound args, undefined exports, compat, piracies, persistent tasks, single dependency check"),
                                Td(c("Aqua.jl")),
                            ),
                        ),
                    ),
                ),
            ),
        ),
    )
end
