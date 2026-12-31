ARGS_ = copy(ARGS); empty!(ARGS); push!(ARGS, "1"); include("calls.jl")
JL = global_value(ROOT.Base, :JuliaLowering)
const PROFILE = Dict{Any,Int}()
for (ex, cap) in ((:(1 + 2), 30_000_000), (:(x -> x + 1), 30_000_000), (:(begin; $(Expr(:meta, :inline)); muladd(x, 2.0, 3.0); end), 30_000_000))
    empty!(EXCEPTIONS); empty!(STACK); n0, c0 = COUNTS[2], COUNTS[1]; COUNTS[4] = COUNTS[2] + cap
    t = @elapsed (r = try; call(Any[global_value(JL, :_core_lowering_hook), ROOT.Main, lift_object(ex), UInt64(1), false, lift_object(LineNumberNode(1, :a))]); catch e; WHERE_ = join(map(frame_name, (e isa PageThrow ? e.places : trace())[max(1, end - 40):end]), " > "); e isa PageThrow ? "THROWS " * shown(e.value) * " at " * WHERE_ : string(typeof(e), " ", first(sprint(showerror, e), 200), " in ", WHERE_); end)
    println(ex, ": ", first(r isa String ? r : shown(r.v[1]), 1500), "\n   ", round(t; digits = 2), " s, ", COUNTS[2] - n0, " calls, ", COUNTS[1] - c0, " looked up")
end
