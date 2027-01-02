# A module's bytes come from the serializer or wasm-opt alone (dev/CHARTER.md C7, K7.3;
# src/julia/module_bytes.jl): a ModuleBytes has two constructors, the serializer's over a built module and
# wasm-opt's over another ModuleBytes, and the codegen and opt results hold ModuleBytes. Each refusal is
# planted here: raw bytes are no ModuleBytes, a third constructor, one defined elsewhere, a holder of
# plain bytes.

module ModuleBytesTest

using Test
using WasmTarget

const WT = WasmTarget
const W = WT.WasmBuilder
const I = W.IR

# a scratch newtype and holders for the faults
module Scratch
    import ..WT
    struct Bytes
        bytes::Vector{UInt8}
        Bytes(m::WT.AbstractModule) = new(UInt8[])
        Bytes(b::Bytes, flags::Vector{String}, at::String) = new(b.bytes)
        Bytes(b::Bytes, functions::Vector{String}, exports::Vector{String}, features::Vector{String}, strip_names::Bool, archives::Vector{String}, at::String) = new(b.bytes)
    end
    struct Holder
        wasm_files::WT.LinkedHashMap{String,Bytes}
    end
    struct RawHolder
        wasm_files::WT.LinkedHashMap{String,Vector{UInt8}}
    end
    struct Extra
        bytes::Vector{UInt8}
        Extra(m::WT.AbstractModule) = new(UInt8[])
        Extra(b::Extra, flags::Vector{String}, at::String) = new(b.bytes)
        Extra(b::Extra, functions::Vector{String}, exports::Vector{String}, features::Vector{String}, strip_names::Bool, archives::Vector{String}, at::String) = new(b.bytes)
        Extra(b::Vector{UInt8}) = new(b)
    end
end

@testset "a module's bytes are the serializer's or wasm-opt's alone (K7.3)" begin
    @testset "the serializer's constructor encodes a built module" begin
        local mb = W.ModuleBuilder("m", nothing)
        local f = W.define(mb.functions[], W.define_function(mb.types[], I.ValueType[], I.ValueType[I.NumType_i32]), "f")
        W.i32_const(W.body(f), 7); W.var"end"(W.body(f))
        W.var"export"(mb.exports, "f", f)
        local m = W.build(mb)
        local s = W.Serializer(); W.serialize(s, m)
        local mbytes = WT.ModuleBytes(m)
        @test mbytes isa WT.ModuleBytes && mbytes.bytes == W.data(s)
        @test mbytes.bytes[1:8] == UInt8[0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]
        # raw bytes are no ModuleBytes: no constructor takes them
        @test_throws MethodError WT.ModuleBytes(UInt8[0x00, 0x61, 0x73, 0x6d])
        @test_throws MethodError WT.ModuleBytes(W.data(s), String[], "test")
    end
    @testset "WasmTarget's ModuleBytes and its holders hold" begin
        @test WT.construction_check(Val(:ModuleBytes)) == 0
        @test fieldtype(WT.Dart2Wasm.CodegenResult, :wasm_files) === WT.LinkedHashMap{String,WT.ModuleBytes}
        @test fieldtype(WT.Dart2Wasm.OptResult, :wasm_files) === WT.LinkedHashMap{String,WT.ModuleBytes}
    end
    @testset "the check refuses each wrong newtype or holder" begin
        local here = @__FILE__
        @test isempty(WT.module_bytes_faults(Scratch.Bytes, here, Tuple{DataType,Symbol}[(Scratch.Holder, :wasm_files)]))
        # a holder of plain bytes
        @test WT.module_bytes_faults(Scratch.Bytes, here, Tuple{DataType,Symbol}[(Scratch.RawHolder, :wasm_files)]) ==
              ["RawHolder.wasm_files holds $(WT.LinkedHashMap{String,Vector{UInt8}}), not LinkedHashMap{String,Bytes}"]
        # a fourth constructor, of raw bytes
        local extra = WT.module_bytes_faults(Scratch.Extra, here, Tuple{DataType,Symbol}[])
        @test any(f -> occursin("Extra has 4 constructor methods", f), extra)
        @test any(f -> occursin("none of the serializer's, wasm-opt's and the linker's", f), extra)
        # constructors defined outside the newtype's file
        local elsewhere = WT.module_bytes_faults(Scratch.Bytes, joinpath(pkgdir(WT), "src", "julia", "module_bytes.jl"), Tuple{DataType,Symbol}[])
        @test length(elsewhere) == 3 && all(f -> occursin("outside module_bytes.jl", f), elsewhere)
    end
end

end # module ModuleBytesTest
