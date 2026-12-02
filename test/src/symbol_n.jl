# jl_symbol_n (julia/src/symbol.c:113), the foreign call Core's _Symbol makes (julia/base/boot.jl:683) for Symbol of
# a Vector{UInt8} (its MemoryRef's address), of a String (its jl_string_ptr) and of a SubString{String} (its
# pointer), ported in src/julia/runtime/rtutils.jl over WasmTarget's managed pointer: the bytes read through it,
# a NUL raising Julia's ArgumentError, the rest interned in the module's symbol table, so the Symbol is the
# constant of its name. Each case's answer is native Julia's, compared in both modules.
module SymbolNTest
using Test, WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))

module SymbolNCases
# a Vector's bytes, the constant of their name
from_bytes(x::Int64)::Int64 = Int64(Symbol(UInt8[0x61, UInt8(x)]) === :ab) + 2 * Int64(Symbol(UInt8[0x61, UInt8(x)]) === :ac)
# a Vector whose data begins past its Memory's first byte: the pointer's offset
function from_offset_bytes(x::Int64)::Int64
    local v = UInt8[0x7a, 0x61, UInt8(x)]
    popfirst!(v)
    return Int64(Symbol(v) === :ab)
end
# a String's and a SubString's bytes, one object with the Vector's
from_string(x::Int64)::Int64 = Int64(Symbol(string('a', Char(x))) === Symbol(UInt8[0x61, UInt8(x)]))
from_substring(x::Int64)::Int64 = Int64(Symbol(SubString(string('x', 'a', Char(x), 'z'), 2, 3)) === :ab)
# a NUL among the bytes: jl_symbol_n's ArgumentError, its message Julia's
nul_bytes(x::Int64)::Int64 = try; Symbol(UInt8[0x61, UInt8(x)]); 1; catch e
    e isa ArgumentError && (e.msg::String) == "Symbol name may not contain \\0" ? 2 : 3
end
end

const SC = SymbolNCases

@testset "jl_symbol_n reads its bytes through the managed pointer" begin
    local cases = Main.WTChild.RunCase[]
    for (f, xs) in ((SC.from_bytes, (98, 99)), (SC.from_offset_bytes, (98, 99)), (SC.from_string, (98,)),
                    (SC.from_substring, (98, 99)), (SC.nul_bytes, (0, 98)))
        local (p, o) = Main.WTVerdict._modules(WasmTarget.compile, f, (Int64(98),))
        for x in xs
            push!(cases, Main.WTChild.RunCase("symbol_n/$(nameof(f))($x)", p, (Int64(x),), Main.WTChild.native_answer(f, (Int64(x),)); optimized = o))
        end
    end
    # native's answers: the constant of the name, through each of Core's and Base's Symbol methods; a NUL's error
    @test [c.native for c in cases] == [1, 2, 1, 0, 1, 1, 0, 2, 1]
    for r in Main.WTChild.run_cases(cases)
        @test r.ok || (@info r.label r.why; false)
    end
end

end # module
