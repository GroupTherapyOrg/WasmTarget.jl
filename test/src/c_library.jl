# The C libraries a module links, src/lib/julia_c.o (PCRE2, GMP and MPFR) and zlib of src/lib/stdlib.a, against the ports that call them.
module CLibraryTest
using Test, WasmTarget
const W = WasmTarget
const RUNTIME = joinpath(pkgdir(W), "src", "julia", "runtime")

# (the file is written by Julia 1.12, whose Base calls every function 1.13's does, where C's long has 64 bits as the module's)
VERSION < v"1.13-" && !Sys.iswindows() && @testset "every GMP and MPFR function this Julia's Base calls has its port" begin
    mktempdir() do dir
        local written = joinpath(dir, "ports.jl")
        run(pipeline(`$(Base.julia_cmd()) --startup-file=no $(joinpath(pkgdir(W), "dev", "clib", "ports.jl")) $written`; stdout = devnull))
        @test read(written, String) == read(joinpath(RUNTIME, "libgmp_libmpfr.jl"), String)
    end
end

# A C function called by another type than its own is no program wasm-merge links: all of them are read here at once.
@testset "every C function is called by its own type" begin
    local wasm_type = Dict("UInt32" => "i32", "Int32" => "i32", "Cint" => "i32", "UInt64" => "i64", "Int64" => "i64", "Float64" => "f64")
    local called = Dict{String,Tuple{Vector{String},Vector{String}}}()
    for file in readdir(RUNTIME; join = true), m in eachmatch(r"ccall\(\(:(\w+), \"julia_c\"\), (\w+), \(([^)]*)\)", read(file, String))
        m[1] == "wt_blas_refusal" && continue   # OpenBLAS's own library exports it (dev/clib/openblas.sh)
        called[m[1]] = ([wasm_type[strip(t)] for t in split(m[3], ','; keepempty = false) if !isempty(strip(t))], m[2] == "Cvoid" ? String[] : [wasm_type[m[2]]])
    end
    @test length(called) > 150
    mktempdir() do dir
        local library = joinpath(dir, "library.wasm")
        run(`$(Base.Linking.lld()) -flavor wasm --no-entry --strip-debug $(["--export=$f" for f in keys(called)]) $(joinpath(pkgdir(W), "src", "lib", "julia_c.o")) $(joinpath(pkgdir(W), "src", "lib", "stdlib.a")) -o $library`)
        local wat = String(W.run_binaryen("wasm-dis", `--all-features $library -o $library.wat`, "$library.wat", "c_library"))
        local heads = Dict(m[1] => m[2] for m in eachmatch(r"^ \(func (\$[^\s)]+)(.*)$"m, wat))
        local imports = count(r"^ \(import "m, wat)
        @test imports == 0   # a library that asks its host for nothing
        for m in eachmatch(r"^ \(export \"(\w+)\" \(func (\$\S+)\)\)"m, wat)
            haskey(called, m[1]) || continue
            local head = heads[m[2]]
            local params = [t[1] for t in eachmatch(r"\(param \S+ (\w+)\)", head)]
            local results = [t[1] for t in eachmatch(r"\(result (\w+)\)", head)]
            @test (m[1], params, results) == (m[1], called[m[1]]...)
        end
    end
end

end # module
