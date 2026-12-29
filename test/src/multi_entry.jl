# Multi-entry compilation (dev/MARCH.md 2.0): Entry + typed Config compile multiple declared
# entrypoints (with optional custom export names) in one ClosedWorld and one Wasm module.
module MultiEntryTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

module MultiEntryCases
@noinline shared_scale(x::Int64)::Int64 = x * Int64(3) + Int64(1)
entry_a(x::Int64)::Int64 = shared_scale(x) + Int64(10)
entry_b(x::Int64, y::Int64)::Int64 = shared_scale(x) - y
overloaded(x::Int32)::Int32 = x + Int32(1)
overloaded(x::Float64)::Float64 = x + 2.5
end
const ME = MultiEntryCases

@testset "multi-entry Entry + Config compilation and differential execution" begin
    # 1. Multi-entry with shared helper and custom export names in one Wasm module
    local entries = [
        Entry(ME.entry_a, (Int64,)),
        Entry(ME.entry_b, (Int64, Int64); name = "compute_b"),
        Entry(ME.overloaded, (Int32,); name = "overloaded_i32"),
        Entry(ME.overloaded, (Float64,); name = "overloaded_f64"),
    ]
    local raw = W.compile(entries; config = Config(; optimize = false))
    local opt = W.compile(entries; config = Config(; optimize = true, opt_level = :Os))
    @test raw[1:8] == UInt8[0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]
    @test opt[1:8] == raw[1:8] && length(opt) < length(raw)

    local cases = WTChild.RunCase[
        WTChild.RunCase("entry_a(7)", raw, opt, (Int64(7),), ME.entry_a(Int64(7)), "entry_a"),
        WTChild.RunCase("compute_b(7, 5)", raw, opt, (Int64(7), Int64(5)), ME.entry_b(Int64(7), Int64(5)), "compute_b"),
        WTChild.RunCase("overloaded_i32(4)", raw, opt, (Int32(4),), ME.overloaded(Int32(4)), "overloaded_i32"),
        WTChild.RunCase("overloaded_f64(1.5)", raw, opt, (1.5,), ME.overloaded(1.5), "overloaded_f64"),
    ]
    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end

    # 2. Single-Entry shorthand agrees with compile(f, argtypes)
    @test W.compile(Entry(ME.entry_a, (Int64,)); config = Config(; optimize = false)) ==
          W.compile(ME.entry_a, (Int64,); optimize = false)

    # 3. Duplicate export names across entries reject with ProgramError
    local dup = try
        W.compile([Entry(ME.overloaded, (Int32,)), Entry(ME.overloaded, (Float64,))]; config = Config(; optimize = false))
        nothing
    catch e
        e
    end
    @test dup isa W.RejectionError && dup.rejection isa W.ProgramError

    # 4. Empty entries and invalid Config.host reject with ProgramError
    local empty_err = try; W.compile(Entry[]); nothing; catch e; e; end
    @test empty_err isa W.RejectionError && empty_err.rejection isa W.ProgramError
    local host_err = try; Config(; host = :invalid); nothing; catch e; e; end
    @test host_err isa W.RejectionError && host_err.rejection isa W.ProgramError

    # 5. Telemetry benchmark script exists beside test/
    @test isfile(joinpath(@__DIR__, "..", "bench_sizes.jl"))
end

# a closure's captured values and a struct's fields: the page that calls the entry has none to give
struct EntryAdder; k::Int64; end
(a::EntryAdder)(i::Int64) = a.k + i
@testset "an entry point that holds values is refused by their names" begin
    closure = let scale = 5; (i::Int64) -> scale * i; end
    for (f, field) in ((closure, "scale"), (EntryAdder(5), "k"))
        text = try; WasmTarget.compile(f, (Int64,); optimize = false); ""; catch e; sprint(showerror, e); end
        @test occursin("holds values of its own ($field)", text) && occursin("pass them as arguments", text)
    end
    @test WasmTarget.compile(i -> i + 1, (Int64,); optimize = false) isa Vector{UInt8}
end

end
