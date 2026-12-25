# A varargs method's trailing arguments reach its body as one tuple (src/julia/nir.jl NirVarargPacking),
# its type Julia's own, Core.Compiler.va_process_argtypes: a specialization of a fixed count takes each
# argument as a parameter and packs them at entry (Julia's specsig, codegen.cpp's emit_new_struct); one
# of an open count takes the tuple as one parameter, which the call packs from its operands (Julia's
# jl_f_tuple over the argument array, moved to the caller, a wasm function's arity being fixed), and
# its body reads it by nfields and a position over the tuple's run-time class.

module VarargsTest

using Test
using WasmTarget

const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

module Cases
# a closed world compiles a varargs method for each count its program calls (src/julia/wasm_interpreter.jl
# compileable_specialization), one that asks not to be specialized on its trailing arguments too
@noinline g(a::Int, @nospecialize(xs...)) = a + length(xs) + (xs[1]::Int)
@noinline gn(a::Int, xs::Vararg{Int,N}) where {N} = a + N + xs[1] * xs[2]
h(x::Int) = g(x, 2, 3) + gn(x, 2, 3)
# a fixed count: gn's tail packed at its entry into the Tuple{Int,Int} its body reads
fixed(x::Int) = gn(x, x + 1, 3)
# g asks not to be specialized on its tail, which it reads by a position
marked(x::Int) = g(x, 2, 3)
cat3(a::String, b::String, c::String) = string(a, b, c)
# string(a, b, c) read back as numbers: its length and its bytes at both ends
function cat3_read(n::Int64)::Int64
    local s = cat3(n > 0 ? "x" : "yy", "-", n > 1 ? "zzzé" : "w")
    return Int64(ncodeunits(s)) * 1_000_000 + Int64(codeunit(s, 1)) * 1000 + Int64(codeunit(s, ncodeunits(s)))
end
end

world_of(f, at) = W.build_nir(W.check_subset(f, at, "varargs", Base.get_world_counter()), "varargs")
rejection(f) = try; f(); nothing; catch e; e isa W.RejectionError ? e : rethrow(); end

@testset "varargs: Julia's packing of a varargs method's trailing arguments" begin
    # a specialization of a fixed count (gn names its count): each argument its own parameter, packed at entry
    local hw = world_of(Cases.h, (Int,))
    local gn = only(b.ci.def for b in hw if b.ci.def.def.name === :gn)
    local gp = W.nir_vararg_packing(gn)
    @test gp.first == 3 && gp.packed === Tuple{Int,Int} && gp.at_entry
    @test W.nir_parameter_types(gn) == Type[typeof(Cases.gn), Int, Int, Int]
    @test W.nir_argument_type(gn, W.NirArgument(3)) === Tuple{Int,Int} && W.nir_method_nargs(gn) == 3
    # so is one of g, whose mark asks for no specialization: a closed world compiles g for the arguments its program gives
    local g = only(b.ci.def for b in hw if b.ci.def.def.name === :g)
    @test W.nir_parameter_types(g) == Type[typeof(Cases.g), Int, Int, Int] && W.nir_vararg_packing(g).at_entry
    @test all(b -> (local p = W.nir_vararg_packing(b.ci.def); p === nothing || p.at_entry), hw)
    # Julia's own body of an open count takes its trailing arguments as one packed parameter, Julia's own tuple type
    local open = [Core.Compiler.specialize_method(only(methods(Cases.g)), Tuple{typeof(Cases.g),Int,Vararg{Any}}, Core.svec())]
    for mi in open
        local m = mi.def::Method
        local p = W.nir_vararg_packing(mi)
        local julia = Core.Compiler.widenconst(Core.Compiler.va_process_argtypes(Core.Compiler.fallback_lattice,
            Core.Compiler.most_general_argtypes(m, mi.specTypes), UInt(m.nargs), true)[m.nargs])
        @test p.first == m.nargs && p.packed === julia
        @test last(W.nir_parameter_types(mi)) === julia && length(W.nir_parameter_types(mi)) == m.nargs
    end
    # a method with no varargs packs nothing
    @test W.nir_vararg_packing(only(b.ci.def for b in hw if b.ci.def.def.name === :h)) === nothing
end

@testset "varargs: a fixed count packs at entry and answers as native Julia" begin
    local f = Cases.fixed
    local bytes = W.compile(f, (Int,))
    for r in WTChild.run_cases([WTChild.RunCase("fixed$(a)", bytes, a, f(a...)) for a in [(1,), (0,), (-7,)]])
        @test r.ok || (@info r.label r.why; false)
    end
end

@testset "varargs: a tail marked @nospecialize, read by a position or splatted on, answers as native Julia" begin
    for (f, args) in ((Cases.marked, [(1,), (0,), (-9,)]), (Cases.cat3_read, [(Int64(0),), (Int64(1),), (Int64(2),)]))
        local bytes = W.compile(f, (Int64,))
        for r in WTChild.run_cases([WTChild.RunCase("$(nameof(f))$(a)", bytes, a, f(a...)) for a in args])
            @test r.ok || (@info r.label r.why; false)
        end
    end
end

# an open count's tuple whose elements' classes only run time knows (A70S3): InexactError(::Symbol, ::Any,
# ::Vararg{Any}) packs Tuple{Type, UInt64}, which Julia's codegen types by its values at run time
# (jl_f_tuple); the call builds the record of its arity (src/julia/classes.jl TupleRecord), each element
# boxed, each checked conversion that can raise now compiling, whatever classes the open element has
module OpenTupleCases
const KEYS = ["k$i" for i in 1:4]
const ANYS = Any[1, "s"]
function open_tuple(k::Int64, n::Int64)
    k == 1 && return UInt(n) % Int64                                    # InexactError for n < 0
    k == 2 && return Int64(UInt8(n))                                    # InexactError past 255
    k == 3 && return (hash(KEYS[1], UInt(n)) % UInt(1000003)) % Int64   # a String hash under UInt(n)
    local d = Dict{Int64,Int64}()
    for i in 1:n; d[i] = Int64(UInt16(i)); end
    return length(d)
end
over(n::Int64) = throw(InexactError(:over, Int64, ANYS[n]))
end
@testset "varargs: a tuple of open elements packs as jl_f_tuple, the record of its arity" begin
    local f = OpenTupleCases.open_tuple
    local bytes = W.compile(f, (Int64, Int64); optimize = false)
    local argsets = [(1, 5), (1, -1), (2, 7), (2, 300), (3, 2), (3, -3), (4, 10)]
    local cases = [WTChild.RunCase("open_tuple$(a)", bytes, Int64.(a), WTChild.native_answer(f, Int64.(a))) for a in argsets]
    @test count(c -> c.native == WTChild.Throws(InexactError), cases) == 3
    for r in WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
    # Tuple{Type{Int64}, Any}: an element of every class the closed world has, one record, raised as native
    local over_bytes = W.compile(OpenTupleCases.over, (Int64,); optimize = false)
    local over_cases = [WTChild.RunCase("over($n)", over_bytes, (Int64(n),), WTChild.native_answer(OpenTupleCases.over, (Int64(n),))) for n in 1:2]
    @test all(c -> c.native == WTChild.Throws(InexactError), over_cases)
    for r in WTChild.run_cases(over_cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

end
