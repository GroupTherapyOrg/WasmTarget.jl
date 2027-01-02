# the same simulation with its arrays in the program's memory, run by the processor: julia --project=../kaenv6 lily_cpu.jl
using WasmTarget, WaterLily, StaticArrays
using WaterLily: BC!, MultiLevelPoisson, Clock, applyV!, ic_function, measure!, quick
println(WaterLily.backend)
src = read("demos/waterlily.jl", String); a = first(findfirst("disc(radius", src)); b = first(findfirst("WaterLily.workgroup(", src))
s = replace(src[a:prevind(src, b)], "gpu, cells, inflow = WebGPUBackend(), (n + 2, m + 2)" => "cells, inflow = (n + 2, m + 2)", "zeros_on(gpu, Float32, " => "zeros(Float32, ", "ones_on(gpu, Float32, " => "ones(Float32, ")
include_string(Main, s)
function WaterLily.restrictML(b::WaterLily.Poisson{T,<:Array{T,n}}) where {T,n}
    N = size(b.x); c = WaterLily.coarsen_mask(N); half = ntuple(j -> c[j] ? 1 + N[j] ÷ 2 : N[j], Val(n))
    L = zeros(T, (half..., n)); WaterLily.restrictL!(L, b.L, c; b.perdir)
    return WaterLily.Poisson(zeros(T, half), L, zeros(T, half); b.perdir)
end
const S_ = Ref{Base.promote_op(circle, Int, Int)}(); println(isconcretetype(eltype(S_)))
make(n::Int32, m::Int32)::Nothing = (S_[] = circle(Int(n), Int(m)); nothing)
step(k::Int32)::Float64 = (for _ in 1:k; sim_step!(S_[]; remeasure = false, poisson_kwargs = (; itmx = S_[].clock.it < 5 ? 32 : 1)); end; Float64(sum(abs2, S_[].flow.u)))
make(Int32(384), Int32(256)); step(Int32(5)); t = @elapsed step(Int32(40)); println("native ", 1000t / 40, " ms a step")
t = @elapsed w = WasmTarget.compile([WasmTarget.Entry(make, (Int32, Int32)), WasmTarget.Entry(step, (Int32,))]); write("out/waterlily_cpu.wasm", w); println(length(w), " bytes ", t)
