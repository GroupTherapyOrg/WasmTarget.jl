# Works.jl: the table of what works. Each row is a part of Julia, how it is done, and the file that checks it, or the plan.
# The build stops if a file is not there (repo_file, Page.jl).

const NATIVE, BRIDGED, NOT_YET, NEVER = "native", "bridged", "not yet", "not possible"

# what is not done yet and has no file that checks it
const PLAN = "dev/MARCH.md"

const WORKS = (
    "The language" => (
        ("Functions, loops, closures, keyword arguments, comprehensions", NATIVE, "test/smoke_corpus.jl"),
        ("Structs, abstract types, type parameters", NATIVE, "test/src/run_time_types.jl"),
        ("Multiple dispatch, also on types known only while the program runs", NATIVE, "test/src/run_time_calls.jl"),
        ("Arrays and lists of mixed types", NATIVE, "test/src/open_types.jl"),
        ("Broadcasting", NATIVE, "test/src/open_broadcasts.jl"),
        ("Splatting and functions of any number of arguments", NATIVE, "test/src/tuple_splats.jl"),
        (("try", ", ", "catch", " and ", "finally"), NATIVE, "test/src/task_exception_stack.jl"),
        ("Error messages", NATIVE, "test/src/printing.jl"),
        ("Scoped values", NATIVE, "test/src/scoped_values.jl"),
        (("Reading Julia code as text: ", "Meta.parse"), NATIVE, "test/src/meta_parse.jl"),
        (("Running code made by the program: ", "eval"), NOT_YET, "docs/checks/refused.jl"),
    ),
    "Numbers" => (
        ("Integers and floats of every size, 128 bits included", NATIVE, "test/smoke_corpus.jl"),
        (("Math functions such as ", "exp", ", ", "sinh", " and ", "hypot"), NATIVE, "test/src/float_guard.jl"),
        ("Fractions, also of big numbers", NATIVE, "test/src/big_numbers.jl"),
        (("BigInt", " (GMP) and ", "BigFloat", " (MPFR)"), BRIDGED, "test/src/big_numbers.jl"),
        ("Gamma, error and Bessel functions (openlibm, openspecfun)", BRIDGED, "test/src/special_functions.jl"),
        (("Random numbers: ", "rand", ", ", "randn", ", ", "Random.seed!", " and ", "Xoshiro"), NATIVE, "test/src/random_numbers.jl"),
        (("Random numbers: ", "MersenneTwister", " (dSFMT)"), BRIDGED, "test/src/stdlib_library.jl"),
    ),
    "Text and printing" => (
        ("Strings, characters, symbols, upper and lower case", NATIVE, "test/src/string_ops.jl"),
        (("print", ", ", "show", " and ", "repr"), NATIVE, "test/src/display.jl"),
        (("display",), NATIVE, "test/src/standard_streams.jl"),
        (("@sprintf",), NATIVE, "test/src/trim_and_ext.jl"),
        ("Regular expressions (PCRE2)", BRIDGED, "test/src/regex.jl"),
        (("Unicode.normalize", " (utf8proc)"), BRIDGED, "test/src/stdlib_library.jl"),
        ("Styled text", NATIVE, "test/src/styled_strings.jl"),
        ("Markdown", NATIVE, "test/src/markdown.jl"),
    ),
    "Standard library" => (
        ("Linear algebra: solve, factor, eigenvalues, matrix functions (OpenBLAS, LAPACK)", BRIDGED, "test/src/linked_library.jl"),
        ("Statistics", NATIVE, "test/src/trim_and_ext.jl"),
        ("Sparse matrices: build and multiply", NATIVE, "test/src/trim_and_ext.jl"),
        (("Sparse matrices: ", "lu", ", with a SuiteSparse you build and give"), BRIDGED, "test/packages/sparse_solvers.jl"),
        (("Sparse matrices: ", "A \\ b", ", ", "cholesky", " and ", "qr", " (SuiteSparse)"), NOT_YET, PLAN),
        ("Dates, times and formats", NATIVE, "test/src/dates.jl"),
        ("Logging", NATIVE, "test/src/logging.jl"),
        ("Tables of delimited text", NATIVE, "test/src/delimited_files.jl"),
        ("Reading TOML", NATIVE, "test/src/trim_and_ext.jl"),
        ("Compressing and expanding data (zlib)", BRIDGED, "test/src/zlib.jl"),
        ("Serialization", NOT_YET, PLAN),
    ),
    "Packages" => (
        ("StaticArrays", NATIVE, "test/packages/static_arrays.jl"),
        ("ForwardDiff", NATIVE, "test/packages/forward_diff.jl"),
        ("StatsBase and Distributions", NATIVE, "test/packages/stats.jl"),
        ("Interpolations", NATIVE, "test/packages/stats.jl"),
        ("JSON", NATIVE, "test/packages/json.jl"),
        ("OrdinaryDiffEq: Tsit5, Rodas5P, callbacks and reading a solution between steps", NATIVE, "test/packages/ode.jl"),
        ("OrdinaryDiffEq: Vern7", NATIVE, "test/packages/solvers.jl"),
        ("DataFrames: make, filter, sort, group and print a table", NATIVE, "test/packages/tables.jl"),
        (("DataFrames: ", "combine", " and joins"), NOT_YET, "docs/checks/refused.jl"),
        ("CSV: read and write", NATIVE, "test/packages/csv.jl"),
        (("CSV: ", "groupby", " of a table read from a file"), NOT_YET, "docs/checks/refused.jl"),
        ("Bumper: every buffer, and scratch arrays in all of them", NATIVE, "test/packages/bumper.jl"),
        ("UnsafeArrays", NATIVE, "test/packages/bumper.jl"),
        ("Primes: test, list, count and factor, of any size", NATIVE, "test/packages/number_theory.jl"),
        ("Combinatorics: combinations, partitions, factorials, Fibonacci and Jacobi", NATIVE, "test/packages/number_theory.jl"),
        ("LinearSolve: LU, QR and GMRES", NATIVE, "test/packages/solvers.jl"),
        ("NonlinearSolve: Newton and trust region", NATIVE, "test/packages/solvers.jl"),
        (("NonlinearSolve: ", "solve(problem)", " with no solver named"), NOT_YET, PLAN),
        (("LoopVectorization, whose ", "@turbo", " loops run as ordinary ones"), NATIVE, "test/images/turbo.jl"),
        ("FFTL: Fourier transforms", NATIVE, "test/images/fourier.jl"),
        ("FFTW, whose transforms FFTL does: load FFTL beside it", NATIVE, "test/images/fourier.jl"),
    ),
    "Images.jl" => (
        ("Pixels, colours and colour spaces (ImageCore, Colors)", NATIVE, "test/images/color.jl"),
        ("Filters, gradients, edges and image comparison (ImageFiltering, ImageEdgeDetection, ImageQualityIndexes)", NATIVE, "test/images/filter.jl"),
        ("Resize, rotate and warp (ImageTransformations)", NATIVE, "test/images/shape.jl"),
        ("Grow, shrink, label and split into regions (ImageMorphology, ImageSegmentation)", NATIVE, "test/images/shape.jl"),
        ("Thresholds and contrast (ImageBinarization, ImageContrastAdjustment)", NATIVE, "test/images/color.jl"),
        ("Reading and writing image files (PNG, JPEG)", NOT_YET, PLAN),
    ),
    "Machine learning" => (
        ("Reactant, with Lux and Enzyme: run and train a model, also on the GPU by WebGPU", BRIDGED, "test/reactant/runtests.jl"),
    ),
    "Tasks and time" => (
        (("@async", ", ", "@sync", ", ", "Channel", ", locks and conditions"), BRIDGED, "test/src/tasks.jl"),
        (("sleep", " and ", "Timer"), BRIDGED, "test/src/tasks.jl"),
        (("time", " and ", "time_ns"), BRIDGED, "test/src/standard_streams.jl"),
        (("Threads.@threads", " and ", "Threads.@spawn", ", on one thread"), BRIDGED, "test/src/tasks.jl"),
        ("Atomic values", NATIVE, "test/src/atomics.jl"),
        ("More than one thread", NEVER, "test/src/struct_reinterpret_threads.jl"),
    ),
    "The world outside" => (
        ("Standard output and standard error", BRIDGED, "test/src/standard_streams.jl"),
        ("Calling JavaScript, and being called by it", BRIDGED, "test/src/host_modules.jl"),
        (("Calling a C library you give it with ", "libraries", ", built for wasm32"), BRIDGED, "test/src/given_libraries.jl"),
        (("ENV", ", which starts empty"), NATIVE, "test/src/env.jl"),
        ("Weak references", BRIDGED, "test/src/finalizer.jl"),
        ("Finalizers that run when memory is reclaimed", NEVER, "test/src/finalizer.jl"),
        ("Files and folders", NOT_YET, "docs/checks/refused.jl"),
        ("Starting other programs", NEVER, "docs/checks/refused.jl"),
        ("Reading from the keyboard", NOT_YET, "docs/checks/refused.jl"),
        (("redirect_stdout",), NOT_YET, "test/src/standard_streams.jl"),
    ),
)

# a row's words: a text, or texts in turn plain and code, the code ones written as Julia would read them
function what_words(parts)
    parts isa AbstractString && return Any[parts]
    return Any[occursin(r"^[@A-Za-z_.]+$", p) ? code(p) : p for p in parts]
end

function status_tag(status::AbstractString)
    kind = status == NATIVE ? " wt-status-ok" : status == NOT_YET ? " wt-status-wip" : status == NEVER ? " wt-status-out" : ""
    return Span(:class => "wt-status" * kind, status)
end

# a group's place on the page, which the contents beside the table link to
works_id(group::AbstractString) = replace(lowercase(group), r"[^a-z0-9]+" => "-")
works_sections() = Tuple{String,String}[(works_id(group), group) for (group, _) in WORKS]

function WorksTable()
    rows = Any[]
    for (group, items) in WORKS
        push!(rows, Tr(:id => works_id(group), :class => "wt-group", Td(:colspan => "3", group)))
        for (what, status, test) in items
            push!(rows, Tr(Td(what_words(what)...), Td(status_tag(status)), Td(test == PLAN ? repo_file(test, "the plan") : repo_file(test))))
        end
    end
    return Div(
        :class => "wt-table-wrap",
        Table(:class => "wt-table", Thead(Tr(Th("Part of Julia"), Th("How"), Th("Checked by"))), Tbody(rows...)),
    )
end
