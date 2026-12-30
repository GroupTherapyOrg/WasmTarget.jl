# routes/getting-started/index.jl: install, compile a function, run it in a page. The code shown is docs/start's own files.

() -> begin
    file(name) = String(strip(read(joinpath("start", name), String)))
    sections = Tuple{String,String}[
        ("install", "Install"),
        ("compile", "Compile a function"),
        ("page", "Run it in a page"),
        ("numbers", "Call a function for its result"),
        ("refused", "When a program is refused"),
    ]
    body = Div(
        :class => "space-y-12",
        heading("Getting started", "Compile a Julia function, then run it in a web page."),
        section(
            "install", "Install",
            CodeBlock("using Pkg\nPkg.add(\"WasmTarget\")"; lang = "julia"),
            prose("WasmTarget needs Julia 1.12 or 1.13. All tests run on 1.12. On 1.13 a smaller set runs, and ", code("Meta.parse"), " and a few other calls are refused."),
        ),
        section(
            "compile", "Compile a function",
            prose("Give ", code("compile"), " a function and the types of its arguments. It returns the bytes of a WebAssembly file."),
            CodePanel("compile.jl", "", file("compile.jl"); lang = "julia"),
        ),
        section(
            "page", "Run it in a page",
            prose(
                "Save this as ", code("index.html"), " in the same folder. ", code("julia_host.mjs"),
                " gives the program what it needs from the browser, such as a place to print.",
            ),
            CodePanel("index.html", "", file("index.html"); lang = "html"),
            prose("Browsers load modules from a web server only, so start one in that folder and open the address it prints:"),
            CodeBlock("npx serve"; lang = "bash"),
            prose(
                "A Julia ", code("Int64"), " is a ", code("BigInt"), " in JavaScript, which is why the page passes ", code("5n"),
                " and not ", code("5"), ".",
            ),
        ),
        section(
            "numbers", "Call a function for its result",
            prose("A function that only works with numbers needs no host file. Node.js 24 or newer can run it too."),
            CodePanel("add.jl", "", file("add.jl"); lang = "julia"),
            CodePanel("add.mjs", "", file("add.mjs"); lang = "javascript"),
            points(
                (code("Int64"), " is a ", code("BigInt"), " in JavaScript."),
                (code("Int32"), ", ", code("Float32"), " and ", code("Float64"), " are ordinary JavaScript numbers."),
                ("To return text or an array, print it, or see ", page("/api/#javascript", "calling JavaScript"), "."),
            ),
        ),
        section(
            "refused", "When a program is refused",
            prose(
                "WasmTarget compiles the whole program before it runs, so it must find every method the program can call. If it cannot, ",
                code("compile"), " stops with a ", code("RejectionError"), " that says what it could not compile and where.",
            ),
            prose("Most refusals go away when a type is easier to work out:"),
            points(
                ("Mark globals ", code("const"), "."),
                ("Give struct fields a concrete type, such as ", code("Float64"), " or a type parameter, and not ", code("Real"), "."),
                ("Use arrays of one type, such as ", code("Vector{Float64}"), ", where you can."),
            ),
            prose(
                "Programs with values of mixed types do compile, as ", page("/examples/#shapes", "an example of multiple dispatch"),
                " shows. ", page("/works/", "What works"), " lists what does not.",
            ),
        ),
    )
    return PageWithTOC(sections, body)
end
