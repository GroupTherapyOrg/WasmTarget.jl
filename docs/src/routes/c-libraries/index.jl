# routes/c-libraries/index.jl: which C libraries a program can call, in a compiled program and in the playground, and how to use one's own.

() -> begin
    file(name) = String(strip(read(joinpath("start", name), String)))
    sections = Tuple{String,String}[
        ("included", "What comes with WasmTarget"),
        ("own", "Use your own"),
        ("limits", "What a library can and cannot do"),
        ("playground", "In the playground"),
        ("bring", "Bring your own to the playground"),
        ("jll", "Julia's library packages"),
    ]
    yes, later, no = status_tag("works"), status_tag(NOT_YET), status_tag(NEVER)
    body = Div(
        :class => "space-y-12",
        heading("C libraries", "Many Julia packages call a library written in C. In a web page that library has to be WebAssembly too."),
        section(
            "included", "What comes with WasmTarget",
            prose("Nothing to set up. Your program gets the parts it calls."),
            points(
                "Matrices: OpenBLAS and LAPACK",
                "Big numbers: GMP and MPFR",
                "Regular expressions: PCRE2",
                "Compression: zlib",
                "Special functions: openlibm and openspecfun",
            ),
        ),
        section(
            "own", "Use your own",
            prose("You can bring any other library yourself. Compile the C code once:"),
            CodePanel("mine.c", "", file("mine.c"); lang = "c"),
            CodeBlock("clang --target=wasm32-unknown-unknown -O2 -c mine.c -o mine.o"; lang = "bash"),
            prose("Then name it when you compile. The ", code("ccall"), " is the same as in any Julia program."),
            CodePanel("library.jl", "", file("library.jl"); lang = "julia"),
            prose("It prints ", code("1.75"), ". A library of many files is an archive, ", code("mine.a"), ", and is given the same way. On a Mac, make it with ", code("ar -rcS"), "."),
        ),
        section(
            "limits", "What a library can and cannot do",
            points(
                (yes, " Take and return numbers, text and arrays. Arrays are copied to the library and back."),
                (yes, " Open something, give Julia a handle to it, and take the handle again later."),
                (later, " Take a pointer to a struct, or call a Julia function back. The playground does both."),
                (no, " Start threads or programs, open network connections, or use a graphics driver. A page gives C no way to."),
            ),
            prose(code("compile"), " refuses what it can see will not work, and names the function."),
            prose("Two mistakes it cannot see. The first is an array of C's ", code("long"), " or ", code("size_t"), ". Those are 4 bytes in this C and 8 in Julia, so the library reads wrong numbers and nothing reports it. Use ", code("int64_t"), " in the C code, or pass an ", code("Int32"), " array declared as ", code("Ptr{Int32}"), ". A single ", code("long"), " is converted for you."),
            prose("The second is a library that keeps a pointer to your array and reads it in a later call. The library has a copy of the array, which is gone when the call ends."),
            prose("A library keeps its own licence, and a program that contains it has to follow that."),
        ),
        section(
            "playground", "In the playground",
            prose("The playground has these libraries beside the ones above. Each is downloaded when your code first calls it, so a visit that needs none stays small."),
            points(
                "FFTW, for FFTW.jl",
                "SQLite, for SQLite.jl",
                "Rmath, for Rmath.jl",
                "SuiteSparse, for sparse matrices",
                "zlib, for CSV.jl and CodecZlib.jl",
            ),
            prose("A package that needs another library can still be added, and its Julia code runs. The first call into the missing library stops with an error that names it."),
        ),
        section(
            "bring", "Bring your own to the playground",
            prose("A library is a file, as it is in Julia. Put it in your package and call it by its path. It needs no place on this site and nobody's approval."),
            CodeBlock("module MyPackage\nconst libmine = joinpath(@__DIR__, \"libmine.wasm\")\nweighted_sum(xs, ws) =\n    ccall((:weighted_sum, libmine), Float64, (Ptr{Float64}, Ptr{Float64}, Int64), xs, ws, length(xs))\nend"; lang = "julia"),
            prose("This is another file than the one ", code("compile"), " takes, because structs here have to look as they do on a 64-bit computer. ", ext("https://github.com/GroupTherapyOrg/WasmTarget.jl/tree/feat/julia-in-the-page/lib/WasmREPL/build/libraries", "Two scripts"), " make it: ", code("base.sh"), " once, then ", code("library.sh"), " with your C files. Structs and calls back into Julia both work."),
            prose("The playground reads files of up to 4 MB from a package."),
        ),
        section(
            "jll", "Julia's library packages",
            prose("In ordinary Julia you install a package and its C library comes along, as a package whose name ends in ", code("_jll"), ". Anyone can make one. We want the same here: whoever maintains a library builds it for WebAssembly once, and every program can use it."),
            prose("Julia's package tools do not know WebAssembly yet. ", ext("https://github.com/JuliaPackaging/BinaryBuilder2.jl/pull/254", "Work on that"), " is under way in BinaryBuilder, which builds these packages. WasmTarget will read what it makes, and will not add a format of its own."),
        ),
    )
    return PageWithTOC(sections, body)
end
