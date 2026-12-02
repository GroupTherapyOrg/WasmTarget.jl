# The runtime ports a closed world holds (src/julia/subset.jl runtime_port_rows, libjulia_ports, reached_runtime_ports): one table from a
# libjulia foreign call to the ports it lowers to, which check_subset queues for each foreign call the closed world
# holds and carries in the ClosedWorld and its NirWorld (`ports`), and which the code generator reads for the port it
# calls and the egal arm for whether the world holds jl_egal_unionall.
module RuntimePortsTest
using Test, WasmTarget

module PortCases
# Julia's inliner makes a foreign call of jl_type_unionall of UnionAll(v, t) (Compiler/src/ssair/inlining.jl:1745)
mk(n::Int64) = (local v = TypeVar(:T, n > 0 ? Integer : Real); UnionAll(v, Vector{v}))
with_unionall(n::Int64)::Int64 = Int64(mk(n) === mk(n))
without(n::Int64)::Int64 = n + 1
# Core's _Symbol makes a foreign call of jl_symbol_n of a byte Vector's address and length (julia/base/boot.jl:683)
with_symbol(n::Int64)::Int64 = Int64(Symbol(UInt8[0x61, UInt8(n)]) === :ab)
end

@testset "one table from a foreign call to its runtime ports, carried by the closed world" begin
    @test WasmTarget.libjulia_ports(:jl_type_unionall) === (WasmTarget.jl_type_unionall, WasmTarget.jl_egal_unionall)
    @test WasmTarget.libjulia_ports(:jl_types_equal) === (WasmTarget.jl_types_equal,)
    @test WasmTarget.libjulia_ports(:jl_type_hash) === (WasmTarget.jl_type_hash,)
    @test WasmTarget.libjulia_ports(:jl_symbol_n) === (WasmTarget.jl_symbol_n,)
    @test WasmTarget.libjulia_ports(Core.finalizer) === (WasmTarget.jl_gc_add_finalizer_,)
    @test WasmTarget.libjulia_ports(Core.tuple) === ()
    @test WasmTarget.libjulia_ports(:julia__gnu_h2f_ieee) === (WasmTarget.julia_half_to_float,)
    @test WasmTarget.libjulia_ports(:julia__gnu_f2h_ieee) === (WasmTarget.julia_float_to_half,)
    @test WasmTarget.libjulia_ports(:__extendhfsf2) === (WasmTarget.extendhfsf2,)
    @test WasmTarget.libjulia_ports(:jl_get_tls_world_age) === ()
    @test WasmTarget.libjulia_ports((:__gmpz_init2, Base.GMP.libgmp)) === (WasmTarget.__gmpz_init2,)
    @test WasmTarget.libjulia_ports((:__gmpz_init2, "libother")) === ()
    @test WasmTarget.libjulia_ports(Core.:(<:)) === (WasmTarget.jl_subtype,)
    local w = Base.get_world_counter()
    local cw = WasmTarget.check_subset(PortCases.with_unionall, (Int64,), "runtime_ports", w)
    @test cw.ports == Function[WasmTarget.jl_type_unionall, WasmTarget.jl_egal_unionall]
    # each port is in the closed world it was queued into
    @test all(f -> any(x -> x isa Core.CodeInstance && x.def.def in methods(f), cw.codeinfos), cw.ports)
    @test WasmTarget.build_nir(cw, "runtime_ports").ports === cw.ports
    @test isempty(WasmTarget.check_subset(PortCases.without, (Int64,), "runtime_ports", w).ports)
    @test WasmTarget.check_subset(PortCases.with_symbol, (Int64,), "runtime_ports", w).ports == Function[WasmTarget.jl_symbol_n]
end

# the plants of the one table's check (check_runtime_ports, K1.4): a port that is no runtime function, the arms a
# function of their own
module PortPlant
not_runtime() = 0
lower(self::Int, ::Val{:a}, node::Vector{Int}) = 1
lower_extra(self::Int, ::Val{:a}, node::Vector{Int}) = 1
lower_extra(self::Int, ::Union{Val{:c},Val{:d}}, node::Vector{Int}) = 3
end
port_refusal(f) = try; f(); nothing; catch e; e isa WasmTarget.ConstructionViolation ? e : rethrow(); end

@testset "the one table of runtime ports: a name lowered is a name queued, each port one row's" begin
    local W = WasmTarget
    # the package's own table passes; each libjulia name's row is its arm and its ports, a builtin's its ports alone
    @test W.RUNTIME_PORTS === W.runtime_port_rows
    @test W.construction_check(Val(:RUNTIME_PORTS)) == 0
    @test W.construction_check(Val(:precedent)) == 0
    @test W.libjulia_func(:jl_type_unionall) === (:type_unionall, (W.jl_type_unionall, W.jl_egal_unionall))
    @test W.libjulia_func(:jl_ptr_to_array_1d) === (:ptr_to_array_1d, ())
    @test W.libjulia_func(Core.isdefinedglobal) === (nothing, (W.jl_f_isdefinedglobal,))
    @test W.libjulia_func(:jl_no_such_function) === nothing
    local row(k, arm, ports...) = k => (arm, ports)
    @test W.check_runtime_ports((row(:x, :a, W.jl_type_hash),), PortPlant.lower, Int, Vector{Int}) == 0
    local r = port_refusal(() -> W.check_runtime_ports((row(:x, :a), row(:x, :a)), PortPlant.lower, Int, Vector{Int}))
    @test r !== nothing && occursin("x is two rows", r.what)
    r = port_refusal(() -> W.check_runtime_ports((row(:x, :a, W.jl_type_hash), row(:y, nothing, W.jl_type_hash)), PortPlant.lower, Int, Vector{Int}))
    @test r !== nothing && occursin("more than one row", r.what)
    r = port_refusal(() -> W.check_runtime_ports((row(:x, :a, PortPlant.not_runtime),), PortPlant.lower, Int, Vector{Int}))
    @test r !== nothing && occursin("not in src/julia/runtime", r.what)
    r = port_refusal(() -> W.check_runtime_ports((row(:x, :b),), PortPlant.lower, Int, Vector{Int}))
    @test r !== nothing && occursin("arm b is no method", r.what)
    r = port_refusal(() -> W.check_runtime_ports((row(:x, :a),), PortPlant.lower_extra, Int, Vector{Int}))
    @test r !== nothing && occursin("the arm c", r.what) && occursin("the arm d", r.what) && occursin("lowers no row", r.what)
end

# the standalone build's own roots (STANDALONE_ROOTS: the fatal arm's printer, the standalone patch's printToConsole)
# are queued only for a standalone build, as dart compiles the standalone target's patch libraries only for one
# (pkg/dart2wasm/lib/target.dart:156 WasmTarget.extraRequiredLibraries); the closed world records the build's option
@testset "the standalone build's roots, in a standalone build's closed world alone" begin
    @test ((:Runtime,), :printToConsole) in WasmTarget.STANDALONE_ROOTS
    @test !(((:Runtime,), :printToConsole) in WasmTarget.RUNTIME_ROOTS)
    local w = Base.get_world_counter()
    local printer = only(methods(WasmTarget.Runtime.printToConsole))
    local holds(cw) = any(x -> x isa Core.CodeInstance && x.def.def === printer, cw.codeinfos)
    local js = WasmTarget.check_subset(PortCases.without, (Int64,), "runtime_ports", w; standalone = false)
    local sa = WasmTarget.check_subset(PortCases.without, (Int64,), "runtime_ports", w; standalone = true)
    @test !js.standalone && !holds(js)
    @test sa.standalone && holds(sa)
    # the default is the product entry's own build, standalone, and compile's module is compile_world's over a
    # standalone closed world
    @test WasmTarget.check_subset(PortCases.without, (Int64,), "runtime_ports", w).standalone
    @test WasmTarget.compile(PortCases.without, (Int64,); world = w) == WasmTarget.compile_world(sa, string(PortCases.without, (Int64,)))
end

# each target's patch libraries' entry points are its own build's roots (STANDALONE_ROOTS, JS_ROOTS): the standalone
# StackTrace.current and the embedder's string makers a standalone build's, the JS StackTrace.current a JS-target
# program's, as dart compiles one target's patch libraries for a build (pkg/dart2wasm/lib/target.dart:156)
@testset "each target's patch roots, in its own build's closed world alone" begin
    local R = WasmTarget.Runtime
    @test ((:Runtime,), :StackTrace_current) in WasmTarget.STANDALONE_ROOTS && ((:Runtime,), :string_from_ascii_bytes) in WasmTarget.STANDALONE_ROOTS
    @test ((:Runtime,), :current) in WasmTarget.JS_ROOTS
    @test isempty(intersect(WasmTarget.RUNTIME_ROOTS, WasmTarget.STANDALONE_ROOTS)) && isempty(intersect(WasmTarget.RUNTIME_ROOTS, WasmTarget.JS_ROOTS)) &&
          isempty(intersect(WasmTarget.STANDALONE_ROOTS, WasmTarget.JS_ROOTS))
    local w = Base.get_world_counter()
    local holds(cw, f) = any(x -> x isa Core.CodeInstance && x.def.def === only(methods(f)), cw.codeinfos)
    local js = WasmTarget.check_subset(PortCases.without, (Int64,), "runtime_ports", w; standalone = false)
    local sa = WasmTarget.check_subset(PortCases.without, (Int64,), "runtime_ports", w; standalone = true)
    @test holds(js, R.current) && holds(js, R.JavaScriptStack_current) && !holds(js, R.StackTrace_current) && !holds(js, R.string_from_ascii_bytes)
    @test holds(sa, R.StackTrace_current) && holds(sa, R.string_from_ascii_bytes) && !holds(sa, R.current) && !holds(sa, R.JavaScriptStack_current)
    # dart:core's StackTrace.current is a leaf of both, its body never inferred (src/julia/lowered.jl)
    @test !holds(js, R.StackTrace_get_current) && !holds(sa, R.StackTrace_get_current)
end

end # module
