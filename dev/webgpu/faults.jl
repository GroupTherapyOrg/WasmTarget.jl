# What an outside review of the shader writer said would differ from Julia: each kernel on the GPU beside the answer of Julia itself.
# PLAYWRIGHT_FROM=… julia faults.jl
include("live.jl"); using Random, LinearAlgebra
const B = WebGPUBackend(); const FAILS = Ref(0)
# run `k` with arrays; `want` is the first argument after it, or :error, or :refused
function check(name, k, want, args...; n = 1, group = 64)
    got = try
        on = map(a -> a isa Array ? WebGPUArray(a) : a, args); k(B, group)(on...; ndrange = n); Array(on[1])
    catch e; e isa KernelError ? :error : (m = first(split(sprint(showerror, e), '\n')); occursin("cannot run on the GPU", m) || occursin("ArgumentError", m) ? (occursin(r"loop|fma", name) && println("   ", m, sprint(showerror, e)[1:min(end,300)]); :refused) : "crashed: " * first(m, 160)); end
    ok = want isa Symbol ? got === want : got isa Array && size(got) == size(want) && all(map((a, b) -> a isa Float32 ? (reinterpret(UInt32, a) == reinterpret(UInt32, b) || isnan(a) && isnan(b) || b != 0 && abs(a - b) <= 4eps(b)) : a === b, got, want))
    ok || (FAILS[] += 1); println(ok ? "✓ " : "✗ ", name, ok ? "" : ": got $(repr(got)), want $(repr(want))")
end
@kernel function oob_with_barrier!(b, a, idx); i = @index(Global); a[idx] = 0x00000000; @synchronize(); b[i] = 0x00000001; end
let b = WebGPUArray(zeros(UInt32, 4)), a = WebGPUArray(fill(0x00000007, 16)), c = WebGPUArray(fill(0x00000009, 16))
    got = try; oob_with_barrier!(B, 4)(b, a, 17; ndrange = 4); Array(c); catch e; e; end; r = try; Array(c); catch e; e; end
    ok = got isa KernelError && r == fill(0x00000009, 16); ok || (FAILS[] += 1); println(ok ? "✓ " : "✗ ", "out of bounds beside a barrier: ", ok ? "" : "$got $(repr(r))")
end
let p = WebGPUArray(UInt8[1:8;]), v = GPUArrays.derive(UInt8, p, (5,), 0)
    copyto!(v, 1, UInt8[10, 20, 30, 40, 50], 1, 5); ok = Array(p) == UInt8[10, 20, 30, 40, 50, 6, 7, 8]; ok || (FAILS[] += 1); println(ok ? "✓ " : "✗ ", "a copy into part of a word")
    r = try; Array(GPUArrays.derive(UInt32, GPUArrays.derive(UInt8, p, (4,), 1), (1,), 0)); catch e; e isa ArgumentError ? :refused : e; end
    ok = r === :refused || r == [0x0601320a]; ok || (FAILS[] += 1); println(ok ? "✓ " : "✗ ", "a view that begins within a word: ", r)
end
@kernel function early_break!(out, a)
    i = @index(Global); res = -1f0; k = 1
    while k <= 10; if a[k] > 5f0; res = a[k]; break; end; k += 1; end
    out[i] = res
end
check("a loop left early", early_break!, Float32[7], zeros(Float32, 1), Float32[1, 2, 7, 3, 9, 1, 1, 1, 1, 1])
@kernel function break_two!(out, a)
    i = @index(Global); s = 0f0; k = 1; hit = 0
    while true; k > 10 && break; x = a[k]; if x > 6f0; hit = k; s *= 2f0; break; end; x < 0f0 && (k += 2; continue); s += x; k += 1; end
    out[i] = s + 100f0 * hit
end
check("a loop with several ways out", break_two!, Float32[508], zeros(Float32, 1), Float32[1, -2, 7, 3, 9, 1, 1, 1, 1, 1])
@kernel function oob_tuple!(out, idx); t = (10f0, 20f0, 30f0); out[1] = t[idx]; end
check("t[0]", oob_tuple!, :error, zeros(Float32, 1), 0); check("t[99]", oob_tuple!, :error, zeros(Float32, 1), 99); check("t[2]", oob_tuple!, Float32[20], zeros(Float32, 1), 2)
@kernel function loop_tuple!(out); t = (10f0, 20f0, 30f0); s = 0f0; j = 1; for _ in 1:3; s += t[j]; j = 4 - j; end; out[1] = s; end
check("a tuple by a loop's variable", loop_tuple!, Float32[50], zeros(Float32, 1))
@kernel function smul!(out, a, b); i = @index(Global); out[i] = Base.checked_mul(a[i], b[i]); end
@kernel function smulo!(out, a, b); i = @index(Global); (v, o) = Base.mul_with_overflow(a[i], b[i]); out[i] = v; out[i + 1] = o % eltype(out); end
@kernel function saddo!(out, a, b); i = @index(Global); (v, o) = Base.add_with_overflow(a[i], b[i]); (w, p) = Base.sub_with_overflow(a[i], b[i]); out[1] = v; out[2] = o % eltype(out); out[3] = w; out[4] = p % eltype(out); end
for T in (Int8, Int16, UInt8, Int32, UInt32), (x, y) in ((20, 10), (-100, 3), (7, 9), (100, 100), (typemax(T) ÷ 2, 3))
    (T <: Unsigned && x < 0) && continue
    a, b = T(x % T), T(y); v, o = Base.add_with_overflow(a, b); w, p = Base.sub_with_overflow(a, b)
    check("$T $a ± $b", saddo!, T[v, o, w, p], zeros(T, 4), T[a], T[b])
    T === UInt8 || T === UInt32 || (r = Base.mul_with_overflow(a, b); check("$T $a * $b", smulo!, T[r...], zeros(T, 2), T[a], T[b]); check("checked $T $a * $b", smul!, r[2] ? :error : T[r[1]], zeros(T, 1), T[a], T[b]))
end
@kernel function div!(out, a, b); i = @index(Global); out[i] = div(a[i], b[i]); end
for T in (Int8, Int16, Int32, Int64); check("$T typemin ÷ -1", div!, :error, zeros(T, 1), T[typemin(T)], T[-1]); check("$T typemin ÷ 2", div!, T[typemin(T) ÷ 2], zeros(T, 1), T[typemin(T)], T[2]); end
@kernel function pow!(out, x, y); i = @index(Global); out[i] = x[i]^y[i]; end
let x = Float32[-2, -2, 0, 0, 3, -0.0, -8, 1, 2, -1], y = Float32[3, 2, 0, -1, 0.5, 3, -1, 1000, -3, 7]; check("x ^ y", pow!, x .^ y, zero(x), x, y; n = 10); end
check("x ^ 2^32", pow!, Float32[Inf, 0, 1, -1, 1], zeros(Float32, 5), Float32[2, 0.5, 1, -1, -1], Int64[1 << 32, 1 << 32, 1 << 40, 1 << 32 + 1, 1 << 32]; n = 5)
check("x ^ 0xffffffff", pow!, Float32[Inf, -1, 0], zeros(Float32, 3), Float32[2, -1, 0.5], fill(0xffffffff, 3); n = 3)
check("x ^ small", pow!, Float32[8, 0.125, 1, 4], zeros(Float32, 4), Float32[2, 2, 5, -2], Int32[3, -3, 0, 2]; n = 4)
@kernel function minmax!(out, x, y); i = @index(Global); out[2i-1] = min(x[i], y[i]); out[2i] = max(x[i], y[i]); end
let x = Float32[-0.0, 0.0, 1, NaN, 2, -Inf], y = Float32[0.0, -0.0, NaN, 1, 3, Inf]; check("min and max", minmax!, collect(Iterators.flatten(zip(min.(x, y), max.(x, y)))), zeros(Float32, 12), x, y; n = 6); end
@kernel function hyp!(out, x, y); i = @index(Global); out[i] = hypot(x[i], y[i]); end
let x = Float32[Inf, Inf, NaN, 3, 0, 1f30], y = Float32[Inf, NaN, -Inf, 4, 0, 1f30]; check("hypot", hyp!, hypot.(x, y), zero(x), x, y; n = 6); end
@kernel function trigpi!(out, x); i = @index(Global); out[2i-1] = sinpi(x[i]); out[2i] = cospi(x[i]); end
let x = Float32[1, 0.5, -0.0, 0, -1, 2, 1.5, 0.25, -0.75, 101.5]; check("sinpi and cospi", trigpi!, collect(Iterators.flatten(zip(sinpi.(x), cospi.(x)))), zeros(Float32, 20), x; n = 10); end
@kernel function range_last!(out, a, s, b); out[1] = last(a:s:b); end
check("the last of a long range", range_last!, Int32[last(Int32(-2_000_000_000):Int32(3):Int32(1_000_000_000))], zeros(Int32, 1), Int32(-2_000_000_000), Int32(3), Int32(1_000_000_000))
check("and of one that falls", range_last!, Int32[last(Int32(2_000_000_000):Int32(-7):Int32(-1_000_000_000))], zeros(Int32, 1), Int32(2_000_000_000), Int32(-7), Int32(-1_000_000_000))
@kernel function tiny!(out, x); i = @index(Global); out[i] = (x[i] < -1e-40) | (1e-40 < x[i]); end
check("beside a tiny constant", tiny!, [false, true, true, false], zeros(Bool, 4), Float32[0, 1, -1, -0.0]; n = 4)
@kernel function undef!(out, a); i = @index(Global); local x::Float32; if a[i] > 0f0; x = a[i]; end; out[i] = x; end
check("a variable with no value", undef!, :error, zeros(Float32, 1), Float32[-1]); check("and with one", undef!, Float32[2], zeros(Float32, 1), Float32[2])
@kernel function unused_div!(out, a); i = @index(Global); div(Int32(7), a[i]); out[i] = 1f0; end
check("an unused division by zero", unused_div!, :error, zeros(Float32, 1), Int32[0])
@kernel function loop_then_barrier!(out, a); i = @index(Global); k = 0; while a[i] > k; k += 1; end; @synchronize(); out[i] = k; end
check("a loop before a barrier", loop_then_barrier!, Float32[3, 5, 1, 0], zeros(Float32, 4), Float32[3, 5, 1, 0]; n = 4, group = 4)
const PRED = >(0.5f0); @kernel function use_fix2!(out, x); i = @index(Global); out[i] = PRED(x[i]); end
check("a function that holds a number", use_fix2!, [true, false], zeros(Bool, 2), Float32[0.7, 0.2]; n = 2)
@kernel function do_fma!(out, a); i = @index(Global); out[i] = fma(a[i], a[i], a[i]); end
@kernel function do_fma3!(out, a, b, c); i = @index(Global); out[i] = reinterpret(UInt32, fma(a[i], b[i], c[i])); end
let n = 200_000, r = Xoshiro(3)     # (numbers and answers that are not subnormal, which a shader compiler may take for 0)
    a, b = (randn(r, Float32, n) .* 2f0 .^ rand(r, -30:30, n) for _ in 1:2); c = Float32[i % 3 == 0 ? nextfloat(-(a[i] * b[i]), rand(r, -3:3)) : i % 3 == 1 ? a[i] * b[i] * 2f0^rand(r, -50:50) : randn(r, Float32) for i in 1:n]
    for (x, y, z) in ((a, b, c), (Float32[1f30, -1f30, 1f30, 2], Float32[1f30, 1f30, 1f30, 3], Float32[-Inf, Inf, 1, 4]))
        got = WebGPUArray(zeros(UInt32, length(x))); do_fma3!(B)(got, WebGPUArray.((x, y, z))...; ndrange = length(x))
        bad = count(Array(got) .!= reinterpret.(UInt32, fma.(x, y, z))); bad == 0 || (FAILS[] += 1); println(bad == 0 ? "✓ " : "✗ ", "fma of ", length(x), ", ", bad, " unlike the processor's")
    end
end
for f in (() -> copyto!(WebGPUArray(zeros(Float32, 9)), 5, zeros(Float32, 9), 5, -2), () -> WebGPUArray{Float32}(undef, -5)); r = try; f(); :nothing_; catch e; e isa ArgumentError ? :refused : e; end
    r === :refused || (FAILS[] += 1); println(r === :refused ? "✓ " : "✗ ", "a negative length: ", r); end
@kernel function small_atomic!(a); i = @index(Global); Atomix.@atomic a[1] += one(eltype(a)); end
check("an atomic sum of Int16", small_atomic!, :refused, Int16[0]); check("an atomic sum of Int64", small_atomic!, :refused, Int64[0]); check("an atomic sum of Int32", small_atomic!, Int32[4], Int32[0]; n = 4)
for v in (Float32[floatmax(Float32) / 2, floatmax(Float32) / 2], Float32[floatmax(Float32) / 2, 0.3f0], Float32[3, 4]), p in (1, 1.5, 2, 3, Inf)
    got = norm(WebGPUArray(v), p); want = norm(v, p); ok = isapprox(got, want; rtol = 1f-5); ok || (FAILS[] += 1); println(ok ? "✓ " : "✗ ", "norm ", p, " of ", v, ": ", got, " and ", want)
end
struct M2; a::UInt32; b::UInt32; c::UInt32; d::UInt32; end      # (a product that minds its order)
mat(x, y) = M2(x.a * y.a + x.b * y.c, x.a * y.b + x.b * y.d, x.c * y.a + x.d * y.c, x.c * y.b + x.d * y.d)
for n in (1, 2, 100, 5000, 300_000)
    v = [M2(rand(UInt32, 4)...) for _ in 1:n]; one_ = M2(1, 0, 0, 1)
    got = reduce(mat, WebGPUArray(v); init = one_); want = reduce(mat, v; init = one_); ok = got === want; ok || (FAILS[] += 1); println(ok ? "✓ " : "✗ ", "the product of ", n, " matrices in their order")
end
# more groups than one dispatch may have: 65,535 in each dimension
@kernel function numbered!(out); i = @index(Global); g = @index(Group); l = @index(Local); @inbounds out[i] = (i % Int32, g % Int32, l % Int32); end
for (n, group) in ((65535, 1), (65536, 1), (200_001, 1), (300_007, 3))
    check("$n work-items in groups of $group", numbered!, [(Int32(i), Int32(cld(i, group)), Int32(mod1(i, group))) for i in 1:n], fill((Int32(0), Int32(0), Int32(0)), n); n, group)
end
@kernel function summed!(out, @Const(x))
    i = @index(Global); l = @index(Local); t = @localmem Int32 (2,); @inbounds t[l] = x[i]
    @synchronize
    @inbounds out[i] = t[1] + t[2]
end
let n = 2 * 140_000, x = Int32.(1:n) .% Int32(1000); check("140,000 groups with a barrier", summed!, [x[2cld(i, 2)-1] + x[2cld(i, 2)] for i in 1:n], zeros(Int32, n), x; n, group = 2); end
plain!(a) = (g = KI.get_group_id(); m = KI.get_num_groups(); @inbounds a[g.x + (g.y - 1) * m.x + (g.z - 1) * m.x * m.y] = (g.x + 100003 * g.y + 300007 * g.z) % Int32; nothing)
for groups in ((70_000, 3, 2), (3, 70_000, 1), (2, 2, 65_537))
    a = WebGPUArray(zeros(Int32, prod(groups))); KI.launch(KI.kernel_function(B, plain!, Tuple{typeof(Adapt.adapt(ToDevice(), a))}), groups, (1, 1, 1), (a,))
    want = [(x + 100003y + 300007z) % Int32 for x in 1:groups[1], y in 1:groups[2], z in 1:groups[3]]; ok = Array(a) == vec(want); ok || (FAILS[] += 1); println(ok ? "✓ " : "✗ ", groups, " groups")
end
# whole powers: written out, in a variable, of each kind of integer, and by @fastmath
@kernel function power!(out, @Const(x), @Const(n)); i = @index(Global); @inbounds out[i] = x[i]^n[i]; end
@kernel function power_fast!(out, @Const(x), @Const(n)); i = @index(Global); @inbounds @fastmath out[i] = x[i]^n[i]; end
@kernel function squares!(out, @Const(x)); i = @index(Global); @inbounds out[i] = @fastmath(x[i]^2) + x[i]^3 + @fastmath(x[i]^-1); end
# (by products of 32-bit floats, so the last digits may differ: within a part in 100,000 here)
function powers(name, k, want, x, n...)
    out = WebGPUArray(zeros(Float32, length(x))); k(B, 64)(out, WebGPUArray(x), map(WebGPUArray, n)...; ndrange = length(x)); got = Array(out)
    bad = findall(.!isapprox.(got, want; rtol = 1f-5, atol = 1f-36)); isempty(bad) || (FAILS[] += 1); println(isempty(bad) ? "✓ " : "✗ ", name, (": $(x[j])^$(isempty(n) ? "" : n[1][j]) got $(got[j]), want $(want[j])" for j in first(bad, 3))...)
end
let bases = Float32[0.5, 2, 3, -1.5, 1, -1, 1.0001, -0.999, 0], more = Float32[1, -1, 1, -1]
    for I in (Int8, Int16, Int32, Int64, UInt8, UInt16, UInt32, UInt64)
        ns = I[n for n in (-7, -3, -2, -1, 0, 1, 2, 3, 5, 10, 31, 64, 100) if I <: Signed || n >= 0]
        x = Float32[b for b in bases for n in ns]; n = I[n for b in bases for n in ns]
        if sizeof(I) == 8; append!(x, more); append!(n, I[typemax(Int64), typemax(Int64), 2147483648, 2147483649]); end
        for (w, k) in (("", power!), (" with @fastmath", power_fast!)); powers("powers of $I$w", k, Float32.(Float64.(x) .^ n), x, n); end
    end
    b = filter(!iszero, bases); powers("powers written out", squares!, b .^ 2 .+ b .^ 3 .+ 1 ./ b, b)
end
println(FAILS[], " differ"); exit(FAILS[] > 0)
