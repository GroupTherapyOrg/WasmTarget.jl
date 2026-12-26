# What a program names or keeps only as it runs: a field read or asked for by a name of the running program, a named tuple of values
# of unknown type, the error that names a type's fields, an Expr and a list made of any values, a hash of a primitive type of the
# program's own, references to globals, and the values made once for a process, a thread or a task. Against native Julia.
module NamedValuesTest

using Test
using WasmTarget
const W = WasmTarget
include(joinpath(@__DIR__, "..", "programs.jl"))

module Names
struct Pair2; color::Symbol; bold::Bool; end
struct Bare end
const KEYS = (:bold, :color, :none)
a1(n::Int64) = (t = (color = :red, bold = n > 1); string(get(t, KEYS[n], "no"), haskey(t, KEYS[n]), isdefined(t, KEYS[n])))
a2(n::Int64) = (p = Pair2(:a, n > 1); try string(getfield(p, KEYS[n])) catch e; sprint(showerror, e) end)
a3(n::Int64) = try string((color = :red, bold = true)[KEYS[n]]) catch e; sprint(showerror, e) end
a4(n::Int64) = try string(getproperty(n > 1 ? Bare() : Dict(:a => n), :zz)) catch e; sprint(showerror, e) end
a5(n::Int64) = try string(getfield((1, n, 'c'), :q)) catch e; sprint(showerror, e) end
a6(n::Int64) = (r = Ref{Any}(); t = Base.RefValue{Any}[r, Ref{Any}(n)]; string(isdefined(t[1], (:x, :y)[1 + n % 2]), isdefined(t[2], (:x, :y)[1 + n % 2])))
end

module Tuples
a1(n::Int64) = (v = Any[:a, n, 2.5, "x"]; t = (; label = :q, value = v[n]); string(t, typeof(t.value), t.label))
a2(n::Int64) = (v = Any[:a, n, 2.5, "x"]; string(NamedTuple{(:p, :q)}((v[n], v[n + 1]))))
a3(n::Int64) = (v = Any[(1, 2), (n, "a"), ('c', 2.0)]; string(NamedTuple{(:p, :q)}(v[n])))
a5(n::Int64) = (v = Any[(1, 2), (n,), (n, 2, 'c')]; try string(NamedTuple{(:p, :q)}(v[n])) catch e; sprint(showerror, e) end)
a4(n::Int64) = (v = Any[1, "b", :c]; w = [(; k, x) for (k, x) in enumerate(v)]; string(w[n].x, w[n].k))
end

module Kept
primitive type Tag 16 end
primitive type Wide 128 end
struct Marked; tag::Tag; n::UInt16; end
a1(n::Int64) = (v = [n, n + 1]; k = reinterpret(Tag, UInt16(v[1])); string(hash(k), hash(reinterpret(Wide, UInt128(v[2]) << 70)), hash(Marked(k, 0x0003)), Dict(k => n)[k]))
a2(n::Int64) = (e = Expr(:call, :f, n, ErrorException("m$n")); string(length(e.args), sprint(showerror, e.args[3]), e.args[2]))
a3(n::Int64) = (v = Any[:a, (1, n), "xy"]; try string(Expr(:call, v[n]...).args) catch e; string(e isa MethodError) end)
a4(n::Int64) = (v = Any[n, "s", :t]; w = Any[v..., 1.5]; x = Any[v[n], v]; string(length(w), w[n], x[1]))
end

module Once
const PROCESS = Base.OncePerProcess{Vector{Int64}}(() -> [1, 2])
const THREAD = Base.OncePerThread{Vector{Int64}}(() -> [3, 4])
const TASK = Base.OncePerTask{Vector{Int64}}(() -> [5, 6])
# the compiling process has made them already, and added to them: a module makes its own
push!(PROCESS(), 100); push!(THREAD(), 100); push!(TASK(), 100)
a1(n::Int64) = (a = PROCESS(); b = PROCESS(); push!(a, n); push!(THREAD(), n); push!(TASK(), n); string(a === b, b[1], THREAD()[1], TASK()[2], last(b), last(THREAD())))
once(n::Int64)::Int64 = (push!(PROCESS(), n); push!(THREAD(), n); 100length(PROCESS()) + length(THREAD()))
end

# a GlobalRef made as the program runs, the binding one the module holds or not, and a Module's id
module Refs
a1(n::Int64) = (a = GlobalRef(Core, Symbol("@doc")); b = GlobalRef(Core, (Symbol("@doc"), Symbol("@cmd"), :Int)[n]); string(a === b, a == b, a.name, b.mod, b))
a2(n::Int64) = (a = GlobalRef(Main, Symbol("zz", n)); b = GlobalRef(Main, Symbol("zz", n)); c = GlobalRef(Main, Symbol("zz", n + 1)); string(a === b, a === c, a.name, isequal(a, b), length(Set([a, b, c]))))
a3(n::Int64) = (d = Dict(GlobalRef(Base, :sin) => n); string(d[GlobalRef(Base, Symbol("si", "n"))], GlobalRef(Base, :sin) === GlobalRef(Base, Symbol("s", "in"))))
a4(n::Int64) = string(Expr(:macrocall, GlobalRef(Core, Symbol("@cmd")), nothing, "x$n"))
a5(n::Int64) = string(objectid(Main), " ", objectid((Base, Core, Base.Iterators)[n]), " ", hash(Base.Iterators))
end

@testset "references to globals" begin
    texts_match(Refs; inputs = 1:3)
end

@testset "fields named as the program runs" begin
    texts_match(Names; inputs = 1:3)
end

@testset "named tuples of values of unknown type" begin
    texts_match(Tuples; inputs = 1:3)
end

@testset "hashes, expressions and lists of any values" begin
    texts_match(Kept; inputs = 1:3)
end

@testset "values made once" begin
    texts_match(Once; inputs = 1:3)
    # the values of the process that compiled are not the module's: each is made as the program first asks for it
    @test Main.WTChild.run_cases([Main.WTChild.RunCase("once", W.compile(Once.once, (Int64,); optimize = false), (Int64(7),), 303)])[1].ok
end

end # module
