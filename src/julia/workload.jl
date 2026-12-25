# The programs compiled while the package image is written (src/WasmTarget.jl), so a session's first compile finds the
# compiler's native code in the image. precedent(PrecompileTools.jl: src/workloads.jl @compile_workload, the workload
# the packages of Julia's ecosystem run).

import PrecompileTools

@quarantine pin"precedent(PrecompileTools.jl: src/workloads.jl @compile_workload)" "the programs the image's workload compiles: a number printed, a call dispatched at run time, an error caught and printed" Core.throw function _workload(n::Int64)::Int64
    local v = Any[n, "a", 2.5]
    local text = string(v[n % 3 + 1], ' ', n / 7)
    try
        n > 3 && throw(ArgumentError(text))
        n > 2 && error(text, n)
    catch e
        return Int64(ncodeunits(sprint(showerror, e)))
    end
    return Int64(length(text))
end
@quarantine pin"precedent(PrecompileTools.jl: src/workloads.jl @compile_workload)" "an array made, written, grown, sorted and folded" Base.sort function _workload_arrays(n::Int64)::Float64
    local a = Float64[1.0, n]
    push!(a, sqrt(abs(n / 3)))
    a[1] = sum(abs2, a) + maximum(a)
    local counts = Dict{String,Int64}("a" => n)
    counts["b"] = length(sort(a))
    return sum(a .* 2.0) + counts["b"]
end

PrecompileTools.@compile_workload begin
    compile(Entry[Entry(_workload, (Int64,)), Entry(_workload_arrays, (Int64,))]; config = Config(; optimize = false))
end
