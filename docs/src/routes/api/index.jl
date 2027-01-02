# routes/api/index.jl: compile, its options, the host file, calling JavaScript, and replacing a method.

() -> begin
    file(name) = String(strip(read(joinpath("start", name), String)))
    sections = Tuple{String,String}[
        ("compile", "compile"),
        ("options", "Options"),
        ("host", "The host file"),
        ("javascript", "Call JavaScript"),
        ("libraries", "Link a C library"),
        ("reactant", "Models with Reactant"),
        ("overlay", "Replace a method"),
        ("more", "Everything else"),
    ]
    options = (
        ("optimize", "true", "Make the file smaller and faster with wasm-opt. Turn it off to compile sooner."),
        ("opt_level", ":Os", ":Os and :Oz for a small file, :O2 and :O3 for a fast one."),
        ("host_modules", "String[]", "The names of the JavaScript modules the program calls."),
        ("libraries", "[]", "The C libraries to put in the file, each a name and its archive."),
        ("trim", ":safe", ":safe refuses a program with a call it cannot compile. :unsafe_warn warns, and the program stops if it gets to that call."),
        ("exception_mode", ":values", ":values keeps Julia's exceptions. :control keeps try and catch but not the exception itself. :none leaves both out, for the smallest file."),
        ("exact_muladd", "false", "Round each muladd once, as most processors do, to get closer to native Julia's last digits. Most math functions are then several times slower."),
        ("show_errors", "false", "Print an error the program does not catch to standard error before JavaScript gets it. Adds 20 to 400 KB."),
        ("strip_names", "true", "Leave out function names. Turn it off to read a JavaScript stack trace."),
        ("ir_cache", "false", "Keep some work between compiles in one session."),
    )
    body = Div(
        :class => "space-y-12",
        heading("Options and API", "Most programs need one function: ", code("compile"), "."),
        section(
            "compile", "compile",
            CodeBlock("WasmTarget.compile(f, (Int64, Float64))"; lang = "julia"),
            prose(
                "Compiles ", code("f"), " for arguments of these types and returns the file as a ", code("Vector{UInt8}"),
                ". The function has the same name in JavaScript.",
            ),
            prose("To put several functions in one file, or to use every option, pass ", code("Entry"), " and ", code("Config"), ":"),
            CodeBlock("""using WasmTarget

WasmTarget.compile(
    [Entry(setup, (Int64,)), Entry(advance, (Float64,); name = "next")];
    config = Config(; opt_level = :O3),
)"""; lang = "julia"),
            prose(
                "Functions in one file share their globals. A method marked ", code("Base.@ccallable"), " that the program reaches is exported too. A program that cannot be compiled raises a ",
                code("WasmTarget.RejectionError"), ".",
            ),
        ),
        section(
            "options", "Options",
            Div(
                :class => "wt-table-wrap",
                Table(
                    :class => "wt-table",
                    Thead(Tr(Th("Option"), Th("Default"), Th("What it does"))),
                    Tbody([Tr(Td(code(name)), Td(code(value)), Td(what)) for (name, value, what) in options]...),
                ),
            ),
        ),
        section(
            "host", "The host file",
            prose(
                repo_file("src/js/julia_host.mjs"), " runs a compiled program in a browser or in Node.js. It needs ",
                repo_file("src/js/julia_task.mjs"), " beside it. ", code("WasmTarget.write_host_files(dir)"), " writes both in a folder.",
            ),
            points(
                (code("makeJuliaHost(module, { write })"), " makes a host. ", code("write(stream, bytes)"), " gets what the program prints: stream 1 is standard output, 2 is standard error. Without it, text goes to the console."),
                (code("host.imports"), " is what to pass to ", code("WebAssembly.instantiate"), "."),
                (code("host.bind(instance)"), " connects the two. Call it once, before the first call."),
                (code("host.call(f, ...args)"), " calls an exported function and returns a promise. Programs with tasks must be called this way."),
                (code("host.flush()"), " writes the last line to the console if the program did not end it."),
                (code("host.shutdown()"), " drops waiting tasks and stops timers."),
            ),
            prose(
                "A character can be split between two calls of ", code("write"), ", so decode with one ", code("TextDecoder"), " and ", code("{ stream: true }"),
                ", as in ", page("/getting-started/#page", "Getting started"), ".",
            ),
        ),
        section(
            "javascript", "Call JavaScript",
            prose(
                "Name a JavaScript function with ", code("ccall"), " and list its module in ", code("host_modules"), ". Text crosses with ",
                code("to_js_string"), " and ", code("from_js_string"), ".",
            ),
            CodePanel("greet.jl", "", file("greet.jl"); lang = "julia"),
            CodePanel("greet.mjs", "", file("greet.mjs"); lang = "javascript"),
        ),
        section(
            "libraries", "Link a C library",
            prose(
                "A ", code("ccall"), " of a C library works when you give ", code("compile"), " the library built for wasm32. The name is the one in the ", code("ccall"),
                ", so a package that calls ", code("libz"), " needs no change.",
            ),
            CodeBlock("""checksum(x::Int64) = ccall((:crc32, "libz"), Culong, (Culong, Ptr{UInt8}, Cuint), 0, UInt8[x], 1)

WasmTarget.compile(checksum, (Int64,); libraries = ["libz" => "libz.a"])"""; lang = "julia"),
            points(
                ("The library is linked into the file, and only the functions the program calls are kept."),
                ("It has its own memory. Arrays and text are copied there for a call and back after it, so a call with a large array costs a copy."),
                ("It can keep what it opens and give Julia a handle, as ", code("Ptr{Cvoid}"), "."),
                ("A pointer to a struct is refused, and so is a library that needs an operating system. The message names the function."),
                ("Give several archives as a list: ", code("\"libfoo\" => [\"libfoo.a\", \"libc.a\"]"), "."),
            ),
        ),
        section(
            "reactant", "Models with Reactant",
            prose(
                "With Reactant loaded, ", code("compile_reactant"), " compiles a function on arrays after Reactant has traced and optimized it. Gradients from Enzyme work inside the function, so a page can train a model.",
            ),
            CodePanel("reactant.jl", "", file("reactant.jl"); lang = "julia"),
            CodePanel("reactant.mjs", "", file("reactant.mjs"); lang = "javascript"),
            points(
                (code("bake"), " lists the arguments to keep in the file, here the trained parameters. The others become the inputs of ", code("run"), "."),
                (code("backend = :webgpu"), " runs on the GPU. Import ", code("instantiateReactantWebGPU"), ", and ", code("await"), " the result of ", code("run"), "."),
                ("The GPU takes ", code("Float32"), ", ", code("Bool"), " and integers of up to 32 bits. It cannot sort, loop or branch on a computed value, draw random numbers, or take the gradient of a max pooling or of an embedding. It promises nothing about NaN and infinity. Leave ", code("backend"), " out for those."),
                ("Sizes are fixed when you compile. An operation that is not supported is refused by name."),
            ),
        ),
        section(
            "overlay", "Replace a method",
            prose("Give a method another body in WebAssembly only. Native Julia keeps the original."),
            CodeBlock("""name_of_place() = gethostname()

WasmTarget.@wasm_overlay name_of_place() = "a browser\""""; lang = "julia"),
        ),
        section(
            "more", "Everything else",
            prose(
                "The package also has functions for memory shared with JavaScript (", code("linear_mem_*"), ") and for working on several numbers at once (", code("wasm_f32x4_*"), ", ", code("wasm_f64x2_*"), "). ",
                repo_file("src/julia/entry.jl", "entry.jl"), " lists every public name, and ", code("?"), " in the Julia REPL shows the help of each.",
            ),
        ),
    )
    return PageWithTOC(sections, body)
end
