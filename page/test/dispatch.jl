# the method Julia picks, and its variables' values, for calls of Base's own functions
include("../src/kernel.jl"); include("../src/lift.jl"); init_types!()
ms = Method[]; Base.visit(m -> push!(ms, m), Core.methodtable)
byf = Dict{Any,Vector{Method}}()
for m in ms; push!(get!(() -> Method[], byf, Base.unwrap_unionall(m.sig).parameters[1]), m); end
vals = Any[1, 2.0, "a", 'c', :s, nothing, [1,2], [1.0 2; 3 4], Any[1], (1,2), (1,2.0), (), (;a=1), Dict(1=>2), 1:3, 1:2:5, true, 0x01, big(1), 1//2, 1im, sin, Int, Vector, Vector{Int}, Union{}, Union{Int,String}, stdout, IOBuffer(), Ref(1), 1=>2, Set([1]), missing, r"a", Base, Int32(1), Float32(1), ["a"], [:a 1], Val(1), view([1,2],1:1), (i for i in 1:3), pi, UInt, Float64, Number, Tuple{Int,Int}, NTuple{3,Int}]
T(x) = Core.Typeof(x)
function run()
    n = bad = 0; t0 = 0.0
    for f in (+, -, *, ==, <, isless, convert, getindex, setindex!, length, show, print, map, iterate, promote_type, zero, one, similar, vcat, hcat, string, collect, reduce, sum, broadcasted=Base.broadcasted, copy, eltype, size, axes, hash, isequal, sort, push!, in, keys, values, typemax, float, abs, div, Base.promote_rule, Base.IteratorSize, merge, first, last, reshape, Base.materialize, repr, parse, ntuple, Base.tail, isempty, get, haskey, Pair, Dict, Array, Vector, Ref, Complex, Rational, String, Symbol, Int, Float64)
        for k in 0:3, _ in 1:60
            args = Any[rand(vals) for _ in 1:k]; tt = Tuple{T(f), map(T, args)...}
            native = Base._which(tt; raise = false, world = Base.get_world_counter())
            lt = make_type(NAMES.Tuple, Any[PTypeOf_or(f); Any[PTypeOf_or(a) for a in args]])
            t = time()
            cand = Any[]
            for m in get(byf, Base.typename(T(f)) === Base.typename(Type) ? T(f) : T(f), Method[]); ok, env = subtype_env(lt, lift(m.sig)); ok && push!(cand, (m, env)); end
            for (ft, mm) in byf; ft isa DataType && ft !== T(f) && isabstracttype(ft) || ft isa UnionAll || ft isa TypeVar || ft isa Union || (Core.TypeEq === typeof(ft) && ft !== T(f)) || continue; for m in mm; ok, env = subtype_env(lt, lift(m.sig)); ok && push!(cand, (m, env)); end; end
            best = findall(c -> all(d -> d === c || more_specific(lift(c[1].sig), lift(d[1].sig)), cand), cand)
            t0 += time() - t; n += 1
            got = length(best) == 1 ? cand[best[1]][1] : nothing
            want = native === nothing ? nothing : native.method
            if got !== want; bad += 1; bad < 14 && println("WHICH ", tt, "\n  want ", want, "\n  got ", got, "  of ", length(cand)); continue; end
            got === nothing && continue
            w = Any[x isa TypeVar ? nothing : lift(x) for x in native.sparams]; e = Any[x isa PVar ? nothing : x for x in cand[best[1]][2]]
            length(w) == length(e) && all(i -> w[i] === nothing || e[i] === nothing ? w[i] === e[i] : types_equal(w[i], e[i]), eachindex(w)) || (bad += 1; bad < 14 && println("PARAMS ", tt, " ", want.sig, "\n  want ", native.sparams, "\n  got ", map(show_type, e)))
        end
    end
    println(n, " calls, ", bad, " wrong, ", round(1000t0 / n; digits = 2), " ms each uncached")
end
PTypeOf_or(x) = x isa Type ? PTypeOf(lift(x)) : lift(typeof(x))
run()
