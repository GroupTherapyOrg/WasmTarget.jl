# Packages' files (src/package.jl) and the compiled code in them (src/compiled.jl): `julia +rc test/packages.jl <image>`. One session loads the toy packages
# from their sources and writes their files, as build/packages.mjs does for a site; the others read those, and then change what the code counted on.
const HERE = @__DIR__
if length(ARGS) == 1                                         # each session is a process of its own, as each is a page
    const image = abspath(ARGS[1])
    wrong = 0
    session(files, make, lines) = split(read(`$(Base.julia_cmd()) --startup-file=no $(@__FILE__) $image $files $make $lines`, String), '\x1e'; keepempty = false)
    function check(files, tests)
        for ((line, expected), had) in zip(tests, session(files, "0", first.(tests)))
            had == expected || (global wrong += 1; println("✗ ", line, "\n  gives    ", had, "\n  expected ", expected))
        end
    end
    mktempdir() do files
        # (one's file is there as the others' are made)
        session(files, "1", ["using ToyA"]); session(files, "1", ["using ToyB"])
        local made = session(files, "1", ["using ToyB, ToyC; ToyB.sum(ToyB.DEFAULT)"])
        for name in ("ToyA/aaaaa/ToyA", "ToyB/bbbbb/ToyB", "ToyA/aaaaa/ToyAToyBExt", "ToyC/ccccc/ToyC"); isfile(joinpath(files, "compiled", "v1.14", name * ".image")) || (global wrong += 1; println("✗ no file for ", name)); end
        made[1] == "3" || (global wrong += 1; println("✗ making the files: ", made[1]))
        # the same answers, with what the workload called compiled already and nothing compiled here
        check(files, ["using ToyC; using ToyC: ToyA; P = ToyC.Pair2; (ToyC.total([1, 2, 3]), ToyC.total(Any[1, P(1, 2), ToyA.Box(4)]), ToyC.words(P(1, 2.5)), ToyC.area(P(1, ToyA.Box(2))), ToyC.maybe(3), last(ToyC.sorted(9)))" =>
                "(18, 24, \"<1, 2.5>\", 9, 9, ToyC.Pair2{Int64, Int64}(6, 6))",
            "@stored" => "true",
            # a method for a call that had none, a constant with another value, a method of a package below
            "ToyC.extra(x::Int) = 42; ToyC.maybe(3)" => "42",
            "@eval ToyC const SCALE = 5; (ToyC.area(2), ToyC.area(ToyA.Box(2)), ToyC.total([1, 2]))" => "(10, 10, 15)",
            "ToyA.unbox(b::ToyA.Box{Int}) = 100; (ToyC.area(ToyA.Box(2)), ToyC.total(Any[ToyA.Box(4)]))" => "(500, 500)"])
        # the same, changed before the package is loaded
        check(files, ["using ToyA; ToyA.unbox(b::ToyA.Box{Int}) = 100; using ToyC; (ToyC.area(ToyA.Box(2)), ToyC.total(Any[ToyA.Box(4)]), ToyC.area(2))" => "(300, 300, 6)", "@stored" => "true"])
        check(files, ["Base.isodd(x::Int) = true; using ToyA, ToyB; (unbox(ToyB.DEFAULT), sum(ToyB.DEFAULT), ToyA.STARTED[], ToyB.COUNT === ToyA.SEEN, ToyA.Inner.g(3), ToyA.pear, zero(ToyA.Count).n, ToyA.met(ToyB), ToyA.met(1))" => "([1, 2], 3, true, true, 9, ToyA.pear, 0, \"ToyB\", \"nothing else\")"])
    end
    println(wrong == 0 ? "packages' files: all as expected" : "$wrong wrong")
    exit(wrong == 0 ? 0 : 1)
end
include(joinpath(HERE, "..", "src", "kernel.jl"))
const (image_, files_, make_) = ARGS
open_image!(read(image_)); start_files!()
function put_file(p, bytes)
    local up = folder(p)
    while !haskey(FILES, up); FILES[up] = new_file(true); up = folder(up); end
    append!((FILES[p] = new_file(false)).bytes, bytes)
end
put_tree(from, to) = for (at, _, names) in walkdir(from), f in names; put_file(string(to, joinpath(at, f)[ncodeunits(from)+1:end]), read(joinpath(at, f))); end
const KEPT = "/home/web_user/.julia/compiled"
const COMPILED = joinpath(files_, "compiled")
isdir(COMPILED) && put_tree(COMPILED, KEPT)
put_tree(joinpath(HERE, "packages"), "/home/web_user/.julia/packages")
Base.invokelatest(evaluate, "pushfirst!(LOAD_PATH, \"/home/web_user/.julia/packages/env\"); nothing")
COMPILE_AT[] = 20000; GENERATING[] = make_ == "1"
"Whether some package's compiled code has run, and none was compiled here."
stored() = any(p -> any(i -> isassigned(p.image.objects, i) && (local s = p.image.objects[i]; s isa PSpec && s.code isa PCode), eachindex(p.image.objects)), values(PACKAGES)) &&
    !any(b -> any(c -> c.runs < -1000, b), values(CALLS))
for line in ARGS[4:end]; print(line == "@stored" ? stored() : Base.invokelatest(evaluate, line), '\x1e'); end
make_ == "1" && for (p, f) in FILES
    startswith(p, KEPT) && !f.dir || continue
    local at = joinpath(COMPILED, p[ncodeunits(KEPT)+2:end])
    mkpath(dirname(at)); write(at, f.bytes)
end
