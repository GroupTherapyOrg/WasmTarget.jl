# routes/differences/index.jl: what is not as in native Julia, each with the file that shows it.

() -> begin
    sections = Tuple{String,String}[
        ("compiling", "Compiling"),
        ("types", "Types as values"),
        ("numbers", "Numbers"),
        ("errors", "Errors"),
        ("tasks", "Tasks and threads"),
        ("system", "Files, input and memory"),
        ("licences", "Licences"),
    ]
    see(path) = Span(" (", repo_file(path), ")")
    body = Div(
        :class => "space-y-12",
        heading("Differences from Julia", "These are the differences we know of. Each links to a file that shows it."),
        section(
            "compiling", "Compiling",
            points(
                ("The whole program is compiled before it runs. There is no ", code("eval"), ", and no new methods can be added later.", see("docs/checks/refused.jl")),
                ("A name that nothing defines is refused where every call of the program would reach it. Elsewhere it raises an ", code("UndefVarError"), " as the program runs.", see("test/src/undef_global.jl")),
                ("A call such as ", code("f(list...)"), " can take a list of any length where ", code("f"), " has a method for any number of arguments. Where the number decides which code runs, more than ten arguments past the fixed ones stop the program with a message.", see("src/julia/apply_iterate.jl")),
                ("Asking for the ", code("eltype"), " of an ", code("Enumerate"), " or ", code("Zip"), " type stops the program with a message when the tuple inside has no fixed length, such as ", code("Tuple{Vararg{Int}}"), ".", see("src/patch/iterators.jl")),
                ("A type that the program makes only as it runs, such as a named tuple whose names come from data, can be refused. The error says which call.", see("test/src/trim_modes.jl")),
            ),
        ),
        section(
            "types", "Types as values",
            points(
                ("Two types can be equal and still be written differently, such as ", code("Tuple{Int}"), " and ", code("Tuple{T} where T<:Int"), ". Asked whether one ", code("isa Type{X}"), " of the other, code compiled by Julia 1.12 can say no where its interpreter says yes. WasmTarget says yes, and so does Julia 1.14.", see("test/src/type_equality.jl")),
                ("The names and types of a ", code("Tables.Schema"), " are vectors. In Julia they are tuples. They hold the same values.", see("ext/WasmTargetTablesExt.jl")),
            ),
        ),
        section(
            "numbers", "Numbers",
            points(
                (code("muladd(x, y, z)"), " of ", code("Float16"), ", ", code("Float32"), " and ", code("Float64"), " is ", code("x * y + z"), ", rounded twice. WebAssembly has no instruction that rounds once, as most processors do. So ", code("exp"), ", ", code("sin"), " and long calculations can differ from native Julia in the last digits, and by more where you subtract nearly equal numbers. Compile with ", code("exact_muladd = true"), " to round once. The math functions are then several times slower.", see("src/patch/floatfuncs.jl")),
                ("An empty broadcast over a tuple whose element types are known only when the program runs has element type ", code("Any"), ". Native Julia picks a narrower type.", see("test/src/open_broadcasts.jl")),
                ("Matrix results can differ in the last digits, because OpenBLAS has different code for each processor. The tests compare nine digits.", see("test/src/linked_library.jl")),
                ("ForwardDiff carries 1, 2, 3, 4, 8 or 12 derivatives at once, where native Julia can carry any number up to 12. The derivatives are the same, and some inputs take one more pass.", see("ext/WasmTargetForwardDiffExt.jl")),
                ("A scratch array of Bumper's has memory of its own, not a piece of its buffer's, because the browser cannot read bytes as numbers. The buffer counts, runs out and is given back as in Julia. The distance between two arrays' addresses means nothing, so subtracting them ends the program.", see("ext/WasmTargetBumperExt.jl")),
            ),
        ),
        section(
            "errors", "Errors",
            points(
                ("An error that the program does not catch reaches JavaScript as a ", code("WebAssembly.Exception"), ", without its message. Compile with ", code("show_errors = true"), " to print the message to standard error first, as Julia does.", see("test/src/standard_streams.jl")),
                ("Error messages end before the hints and the list of closest methods.", see("src/patch/show_errors.jl")),
                ("There is no Julia stack trace. ", code("catch_backtrace()"), " is empty.", see("src/patch/show_errors.jl")),
                ("Of a failed task only its last exception is kept: ", code("current_exceptions(t)"), " has one entry, also where the task threw inside a ", code("catch"), " block. The running task's own exceptions are all there.", see("src/julia/runtime/task.jl")),
                ("A log message names its file without the folder.", see("test/src/logging.jl")),
            ),
        ),
        section(
            "tasks", "Tasks and threads",
            points(
                ("There is one thread, and ", code("Threads.nthreads()"), " is 1: the default pool has it, and the interactive pool has none. Threads in a browser cannot share Julia's objects. ", code("Threads.@threads"), " and ", code("Threads.@spawn"), " work, on that one thread.", see("src/patch/runtime_internals.jl")),
                ("Tasks need a browser with JavaScript Promise Integration. The tasks example runs in current versions of Chromium, Firefox and WebKit, the engine of Safari.", see("docs/checks/browser.mjs")),
                ("When every task is waiting and nothing can wake one, the call stops with an error. Native Julia waits forever.", see("test/src/tasks.jl")),
            ),
        ),
        section(
            "system", "Files, input and memory",
            points(
                ("There are no files. A program can write to standard output and standard error, and it cannot read standard input.", see("docs/checks/refused.jl")),
                (code("ENV"), " starts empty.", see("src/patch/env.jl")),
                ("The browser decides when to free memory. ", code("GC.gc()"), " does nothing, and a finalizer runs only when the program calls ", code("finalize"), ".", see("src/julia/runtime/gc.jl")),
                ("Julia on Windows cannot compile a program that uses ", code("BigFloat"), ", because numbers of the C library have another size there. Compile it on macOS, Linux or WSL. The module runs in any browser.", see("src/intrinsics.jl")),
                ("Regular expressions give the same matches but can be slower, because PCRE2 cannot turn a pattern into machine code here.", see("src/julia/runtime/pcre2.jl")),
            ),
        ),
        section(
            "licences", "Licences",
            prose(
                "WasmTarget is under the Apache License 2.0, except the parts ported from other projects, which ", repo_file("NOTICE.md", "keep their licences"), ". A compiled program also contains the parts of the C libraries it uses, and each has its own licence.",
            ),
            prose(
                "Take care with ", code("BigInt"), " and ", code("BigFloat"),
                ". They bring in GMP and MPFR, which are under the LGPL v3. If you share such a program, the LGPL asks that people can swap in their own build of those libraries. ",
                repo_file("src/lib/README.md", "The list of libraries"), " names every licence and says how to rebuild them.",
            ),
        ),
    )
    return PageWithTOC(sections, body)
end
