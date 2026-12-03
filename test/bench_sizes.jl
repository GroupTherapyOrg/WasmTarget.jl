# Size and compile-time telemetry baseline for WasmTarget.jl v0.8.0 (dev/MARCH.md 2.0).
# Run: julia --project=. test/bench_sizes.jl
using WasmTarget
using LinearAlgebra

module BenchCases
using LinearAlgebra

mini_island(x::Int64)::Int64 = x * Int64(3) + Int64(1)

function dict_build(n::Int64)::Int64
    d = Dict{Int64,Int64}()
    for i in Int64(1):n
        d[i] = i * i
    end
    s = Int64(0)
    for i in Int64(1):n
        s += d[i]
    end
    return s
end

function la_lu_solve(x::Float64)::Float64
    A = Float64[4.0 1.0 0.0; 1.0 4.0 1.0; 0.0 1.0 4.0]
    b = Float64[x, 2.0 * x, 3.0 * x]
    u = lu(A) \ b
    return u[1] + u[2] + u[3]
end

entry_inc(x::Int64)::Int64 = x + Int64(1)
entry_dec(x::Int64)::Int64 = x - Int64(1)
end

function _gzip_size(bytes::Vector{UInt8})::Int
    return mktemp() do path, io
        write(io, bytes)
        close(io)
        return length(read(`gzip -c -9 $path`))
    end
end

function run_benchmarks()
    benchmarks = [
        ("mini_island", [Entry(BenchCases.mini_island, (Int64,))]),
        ("multi_entry_pair", [Entry(BenchCases.entry_inc, (Int64,)), Entry(BenchCases.entry_dec, (Int64,))]),
        ("dict_build", [Entry(BenchCases.dict_build, (Int64,))]),
        ("la_lu_solve", [Entry(BenchCases.la_lu_solve, (Float64,))]),
    ]
    # Warm up compiler once
    WasmTarget.compile(BenchCases.mini_island, (Int64,); optimize = true)
    println("benchmark	raw_bytes	opt_bytes	gzip_bytes	compile_ms")
    for (label, entries) in benchmarks
        t0 = time_ns()
        raw = WasmTarget.compile(entries; config = Config(; optimize = false))
        opt = WasmTarget.compile(entries; config = Config(; optimize = true, opt_level = :Os))
        ms = round((time_ns() - t0) / 1e6; digits = 1)
        gz = _gzip_size(opt)
        println("$label\t$(length(raw))\t$(length(opt))\t$gz\t$ms")
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    run_benchmarks()
end
