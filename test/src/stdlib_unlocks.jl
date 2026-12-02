# Regression tests for Tier 1 stdlib unlocks:
# 1. Base.mapreduce_empty_iter / mapreduce_empty specialization (norm, Statistics.mean/std/var)
# 2. Dead-path error formatting overlays (Statistics.median/quantile/cor, IOContext Symbol write)
# 3. uitofp / sitofp from Bool to Float32 / Float64 (Matrix{Float64}(I, m, n), Float64(b))
# 4. Pure-Julia LinearAlgebra BLAS/LAPACK overlays (dot, norm, *, det, lu\, qr\, cholesky\, eigvals, svd)
# 5. Base.CoreLogging dead-code folding (@warn / @info / @debug stripped to dead code)
# 6. Random.XoshiroSimd pure-Julia bulk generation (bit-exact with native SIMD stream)
# 7. Base.hvcat_fill! specialization (matrix literals [a b; c d])
module StdlibUnlocksTest

using Test, WasmTarget, LinearAlgebra, Statistics, Random
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module Cases
using LinearAlgebra, Statistics, Random

function bool_to_float(b::Bool)::Float64
    local f64 = Core.Intrinsics.uitofp(Float64, b)
    local f32 = Core.Intrinsics.uitofp(Float32, b)
    local s64 = Core.Intrinsics.sitofp(Float64, b)
    local s32 = Core.Intrinsics.sitofp(Float32, b)
    local id = Matrix{Float64}(I, 3, 3)
    return f64 + Float64(f32) + s64 + Float64(s32) + id[1, 1] + id[1, 2] + id[3, 3]
end

function hvcat_literal(x::Float64)::Float64
    local A = [1.0 2.0 x; 4.0 5.0 6.0; 7.0 8.0 10.0]
    local B = [x 1.0 0.0; 0.0 2.0 1.0; 1.0 0.0 3.0]
    return sum(A * B)
end

function la_dot_norm_det(x::Float64)::Float64
    local u = Float64[1.0, x, 3.0, -2.0]
    local v = Float64[2.0, -1.0, x, 4.0]
    local A = [2.0 1.0 0.0; 1.0 (3.0 + x) 1.0; 0.0 1.0 2.0]
    return dot(u, v) + norm(u) + det(A)
end

function la_lu_cholesky_qr(x::Float64)::Bool
    local A = [4.0 1.0 0.5; 1.0 (5.0 + x) 1.0; 0.5 1.0 3.0]
    local b = Float64[1.0, 2.0, 3.0]
    local x_lu = lu(A) \ b
    local x_qr = qr(A) \ b
    local x_ch = cholesky(Symmetric(A)) \ b
    return norm(A * x_lu - b) < 1e-12 &&
           norm(A * x_qr - b) < 1e-12 &&
           norm(A * x_ch - b) < 1e-12
end

function la_eigvals_svd(x::Float64)::Bool
    local S = [4.0 1.0 0.5; 1.0 (5.0 + x) 1.0; 0.5 1.0 3.0]
    local w = eigvals(Symmetric(S))
    local tr_ok = abs(sum(w) - tr(S)) < 1e-12
    local A = [1.0 2.0; 3.0 (4.0 + x); 5.0 6.0]
    local F = svd(A)
    local rec = F.U * Diagonal(F.S) * F.Vt
    local svd_ok = norm(rec - A) < 1e-12
    return tr_ok && svd_ok
end

function stats_all(x::Float64)::Float64
    local v = Float64[1.0, 2.5, x, 4.5, 7.0, 9.5]
    local w = Float64[2.0, 3.0, x + 1.0, 5.0, 8.0, 10.0]
    return mean(v) + std(v) + var(v) + cor(v, w)
end

function random_bulk(seed::Int64)::Float64
    local rng = Random.Xoshiro(UInt64(seed))
    local vf = rand(rng, Float64, 16)
    local vf32 = rand(rng, Float32, 16)
    local vb = rand(rng, Bool, 20)
    local vu = rand(rng, UInt8, 25)
    return sum(vf) + Float64(sum(vf32)) + Float64(count(vb)) + Float64(sum(Int64(u) for u in vu))
end

function logging_folded(x::Float64)::Float64
    @debug "debug message" x
    @info "info message" x
    @warn "warn message" x
    return x * 2.0 + 1.0
end

end # module Cases

@testset "Tier 1 stdlib unlocks execute with native parity" begin
    local runs = Main.WTChild.RunCase[]
    for (name, f, argtypes, args_list) in (
        ("bool_to_float", Cases.bool_to_float, (Bool,), ((true,), (false,))),
        ("hvcat_literal", Cases.hvcat_literal, (Float64,), ((3.0,),)),
        ("la_dot_norm_det", Cases.la_dot_norm_det, (Float64,), ((2.5,),)),
        ("la_lu_cholesky_qr", Cases.la_lu_cholesky_qr, (Float64,), ((1.5,),)),
        ("la_eigvals_svd", Cases.la_eigvals_svd, (Float64,), ((1.5,),)),
        ("stats_all", Cases.stats_all, (Float64,), ((3.5,),)),
        ("random_bulk", Cases.random_bulk, (Int64,), ((Int64(42),),)),
        ("logging_folded", Cases.logging_folded, (Float64,), ((3.25,),)),
    )
        local bytes = WasmTarget.compile(f, argtypes)
        for args in args_list
            push!(runs, Main.WTChild.RunCase("$name$args", bytes, args, Main.WTChild.native_answer(f, args)))
        end
    end
    local results = Main.WTChild.run_cases(runs)
    foreach(r -> r.ok || println(r.label, ": ", r.why), results)
    @test length(results) == length(runs) && all(r -> r.ok, results)
end

end # module StdlibUnlocksTest
