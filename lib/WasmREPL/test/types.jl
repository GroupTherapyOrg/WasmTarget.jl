# the page's subtyping and specificity against Julia's own, over the signatures of Base's methods
include("../src/kernel.jl"); include("../src/lift.jl"); init_types!()
using Random; Random.seed!(1)
ms = Method[]; Base.visit(m -> push!(ms, m), Core.methodtable)
byf = Dict{Any,Vector{Method}}()
for m in ms; push!(get!(() -> Method[], byf, Base.unwrap_unionall(m.sig).parameters[1]), m); end
function run(byf)
    n = bad = 0; slow = 0.0; errs = 0; shown = 0
    n2 = bad2 = 0
    for (f, v) in byf
        length(v) > 1 || continue
        for _ in 1:min(40, length(v)^2)
            a, b = rand(v).sig, rand(v).sig; a === b && continue
            want = a <: b
            t = time(); got = try; subtype(lift(a), lift(b)); catch e; errs += 1; errs < 4 && println("ERR ", first(sprint(showerror, e, catch_backtrace()), 900)); nothing; end; slow = max(slow, time() - t)
            n += 1
            got === want || got === nothing || (bad += 1; (shown += 1) <= 25 && println("SUB ", want, "\n   ", a, "\n   ", b))
            want2 = ccall(:jl_type_morespecific, Cint, (Any, Any), a, b) != 0
            got2 = try; more_specific(lift(a), lift(b)); catch e; errs += 1; errs < 4 && println("ERR ", first(sprint(showerror, e, catch_backtrace()), 900)); nothing; end
            n2 += 1
            got2 === want2 || got2 === nothing || (bad2 += 1; bad2 <= 25 && println("SPEC ", want2, "\n   ", a, "\n   ", b))
        end
    end
    println("subtype: ", n, " asked, ", bad, " wrong; specificity: ", n2, " asked, ", bad2, " wrong; errors ", errs, "; slowest ", round(slow; digits = 3), " s")
end
run(byf)
# types of types, each pair of them: `Type`, `Core.AnyType` above the kinds, the kinds, and `Type{…}` of one, of some and of any
let all = Any[Any, Type, Type{T} where T<:Int, Type{<:Integer}, Type{Int}, Type{Vector}, Type{Vector{T}} where T, Type{Union{}}, Type{Union{Int,String}}, Type{Tuple}, DataType, UnionAll, Union, typeof(Union{}),
        Union{DataType,UnionAll}, Union{Int,Type}, Int, Function, typeof(sin)], bad = 0, n = 0
    isdefined(Core, :AnyType) && push!(all, Core.AnyType, Union{Int,Core.AnyType}, Union{Nothing,Core.AnyType})
    for a in all, b in all, wrap in (identity, x -> Tuple{typeof(show),IO,x}, x -> Tuple{Vararg{x}})
        local x, y = wrap(a), wrap(b)
        n += 1
        subtype(lift(x), lift(y)) === (x <: y) || (bad += 1; println("SUB ", x <: y, "  ", x, "  ", y))
        types_equal(meet(lift(x), lift(y)), lift(typeintersect(x, y))) || (bad += 1; println("MEET ", typeintersect(x, y), "  ", x, "  ", y))
        x === y || more_specific(lift(x), lift(y)) === (ccall(:jl_type_morespecific, Cint, (Any, Any), x, y) != 0) || (bad += 1; println("SPEC ", ccall(:jl_type_morespecific, Cint, (Any, Any), x, y) != 0, "  ", x, "  ", y))
    end
    println("types of types: ", n, " pairs, ", bad, " wrong")
end
# one object for the types of one name with `==` parameters, outside a `Tuple`
let all = Any[Type, Type{T} where T<:Int, Type{Int}, Vector, Vector{T} where T, Vector{S} where S, Vector{S} where S<:Real, Vector{T} where T<:Real, Union{Nothing,Type}, Union{Int,Nothing}, Union{Nothing,Int}, Any, Int, 1, 1.0,
        Pair{A,B} where {A,B}, Pair{B,A} where {B,A}, Pair{A,B} where {B,A}, Tuple{Type}, Tuple{Vector{T} where T}, Tuple{Vector{S} where S}, Union{}, typeof(Union{}), Type{Union{}}, Tuple, Tuple{Vararg{Any}}], n = 0, bad = 0
    isdefined(Core, :AnyType) && push!(all, Core.AnyType, Union{Nothing,Core.AnyType}, Tuple{Core.AnyType})
    for a in all, b in all, T in (Val, Tuple)
        T === Tuple && !(a isa Type && b isa Type && a !== Union{} && b !== Union{}) && continue
        local one(x) = make_type(lift(T === Tuple ? Tuple{} : Val{1}).name, Any[lift(x)])
        n += 1
        (one(a) === one(b) || same_type(one(a), one(b))) === (T{a} === T{b}) || (bad += 1; println("ONE ", T{a} === T{b}, "  ", T{a}, "  ", T{b}))
    end
    println("one object each: ", n, " pairs, ", bad, " wrong")
end
