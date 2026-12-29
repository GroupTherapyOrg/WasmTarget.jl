empty!(ARGS); push!(ARGS, "1"); include("calls.jl")
let ok = 0, n = 0
    for k in 1:3000
        m = rand(0:6); locs = Int32[rand((0, rand(1:3), rand(1:300), rand(1:80000))) for _ in 1:3m]; f = Int32(rand((-1, 0, 5, 700)))
        want = @ccall jl_compress_codelocs(f::Int32, locs::Any, m::Csize_t)::String
        n += 1; ok += compress_codelocs(Int(f), Int.(locs)) == want
    end
    println("codelocs ", ok, " of ", n)
end
f = getglobal(Base.Cartesian, Symbol("@ntuple")); println(methods(f))
JL_ = Base.JuliaLowering
for tt in (Tuple{typeof(f),JL_.MacroContext,JL_.Syntax,JL_.Syntax}, Tuple{typeof(f),JL_.MacroContext,Vararg{JL_.Syntax}}, Tuple{typeof(f),LineNumberNode,Module,Int,Expr}, Tuple{typeof(f),LineNumberNode,Module,Core.TypeEgal{Int},Expr})
    want = Base._methods_by_ftype(tt, -1, Base.get_world_counter())
    got = array_elems(matching_methods(lift(tt), -1, nothing))
    println(length(want), " native, ", length(got), " here: ", [string(show_type(g.f[1]), " ", show_type(g.f[3].sig)) for g in got])
end
