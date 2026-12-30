# Tests for Milestone 2.4 (dev/MARCH.md 2.4):
#   - Config.exception_mode (:values, :control, :none) matching dev/formal/ExceptionMode.tla
#   - Binaryen --traps-never-happen and --enable-exception-handling stripping in :none
#   - World-independent CFG + stackifier cache (Config.ir_cache = true)
module ExceptionModeAndCacheTest

using Test
using WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

function guarded_div(x::Int64)::Int64
    x <= 0 && throw(DomainError(x, "must be positive"))
    return div(Int64(100), x)
end

function catch_control_div(x::Int64)::Int64
    try
        return div(Int64(100), x)
    catch
        return Int64(-1)
    end
end

function catch_control_rethrow(x::Int64)::Int64
    try
        try
            x == 0 && throw(ArgumentError("zero"))
            return x * Int64(2)
        catch
            rethrow()
        end
    catch
        return Int64(-99)
    end
end

function catch_reads_payload(x::Int64)::Int64
    try
        x == 0 && throw(DomainError(x, "bad"))
        x < 0 && throw(ArgumentError("neg"))
        return x + Int64(1)
    catch e
        return e isa DomainError ? Int64(77) : Int64(88)
    end
end

catch_counts_exceptions(x::Int64)::Int64 = try x > 0 && throw(DomainError(x)); 0 catch; length(current_exceptions()) end

function catch_rethrow_other(x::Int64)::Int64
    try
        try
            x == 0 && throw(DomainError(x))
            return x
        catch
            rethrow(ArgumentError("replaced"))
        end
    catch
        return Int64(-7)
    end
end

function complex_cacheable(n::Int64)::Int64
    local d = Dict{Int64,Int64}()
    local s = Int64(0)
    for i in Int64(1):n
        d[i] = i * i
    end
    for i in Int64(1):n
        s += get(d, i, Int64(0))
    end
    return s
end

const _WORLD_CONST = Ref{Int64}(10)
_world_bump_helper()::Int64 = Int64(100)
function uses_world_binding(x::Int64)::Int64
    return x + _world_bump_helper()
end

function run_node_trap_check(bytes::Vector{UInt8}, ok_arg::Int64, trap_arg::Int64)::Tuple{Bool,String,String}
    local path = tempname() * ".wasm"
    write(path, bytes)
    local script = """
    const fs = require('fs');
    const m = new WebAssembly.Module(fs.readFileSync(process.argv[1]));
    const exps = WebAssembly.Module.exports(m);
    const hasTag = exps.some(e => e.kind === 'tag');
    const fnName = exps.find(e => e.kind === 'function').name;
    const inst = new WebAssembly.Instance(m, {});
    const f = inst.exports[fnName];
    let okRes = String(f(BigInt(process.argv[2])));
    let trapRes = 'no-trap';
    try {
      trapRes = 'returned:' + String(f(BigInt(process.argv[3])));
    } catch (e) {
      trapRes = (e instanceof WebAssembly.RuntimeError) ? 'RuntimeError' : ('Other:' + e.constructor.name);
    }
    console.log(JSON.stringify([hasTag, okRes, trapRes]));
    """
    local node = something(WTChild.node_binary(), "node")
    local out = readchomp(`$node -e $script $path $(string(ok_arg)) $(string(trap_arg))`)
    rm(path)
    # parse ["false","20","RuntimeError"]
    local has_tag = startswith(out, "[true")
    local m = match(r"^\[(true|false),\"([^\"]+)\",\"([^\"]+)\"\]$", out)
    m === nothing && error("unexpected node output: $out")
    return (has_tag, String(m.captures[2]), String(m.captures[3]))
end

@testset "Milestone 2.4: exception_mode (:values, :control, :none) & ir_cache" begin
    # 1. Invalid mode rejects with ProgramError
    @test_throws W.RejectionError Config(; exception_mode = :bogus)

    # 2. :none mode — TrapPreserved + NoEHInNone + size reduction
    none_unopt = W.compile(Entry(guarded_div, (Int64,)); config = Config(; optimize = false, exception_mode = :none))
    none_opt   = W.compile(Entry(guarded_div, (Int64,)); config = Config(; optimize = true,  exception_mode = :none))
    val_opt    = W.compile(Entry(guarded_div, (Int64,)); config = Config(; optimize = true,  exception_mode = :values))
    @test length(none_opt) < length(val_opt)
    has_tag_u, ok_u, trap_u = run_node_trap_check(none_unopt, Int64(5), Int64(0))
    @test !has_tag_u && ok_u == "20" && trap_u == "RuntimeError"
    has_tag_o, ok_o, trap_o = run_node_trap_check(none_opt, Int64(5), Int64(-3))
    @test !has_tag_o && ok_o == "20" && trap_o == "RuntimeError"

    # 3. :none mode rejects reachable try/catch with ProgramError + provenance (NoneNoCatch)
    err_none = try
        W.compile(Entry(catch_control_div, (Int64,)); config = Config(; exception_mode = :none))
        nothing
    catch e
        e
    end
    @test err_none isa W.RejectionError
    @test err_none.rejection isa W.ProgramError
    @test occursin("exception_mode = :none", err_none.rejection.text)
    @test occursin("catch_control_div", err_none.rejection.text)

    # 4. :control mode — catches exceptions & 0-arg rethrow() without excstack, smaller than :values
    cases = WTChild.RunCase[]
    for (lbl, f, args) in [
        ("ctrl_div_ok", catch_control_div, (Int64(4),)),
        ("ctrl_div_zero", catch_control_div, (Int64(0),)),
        ("ctrl_rethrow_ok", catch_control_rethrow, (Int64(7),)),
        ("ctrl_rethrow_zero", catch_control_rethrow, (Int64(0),)),
        ("val_payload_ok", catch_reads_payload, (Int64(5),)),
        ("val_payload_err", catch_reads_payload, (Int64(0),)),
    ]
        mode = startswith(lbl, "ctrl_") ? :control : :values
        u = W.compile(Entry(f, (Int64,)); config = Config(; optimize = false, exception_mode = mode))
        o = W.compile(Entry(f, (Int64,)); config = Config(; optimize = true,  exception_mode = mode))
        push!(cases, WTChild.RunCase(lbl, u, o, args, f(args...), String(nameof(f))))
    end
    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end
    ctrl_opt = W.compile(Entry(catch_control_div, (Int64,)); config = Config(; optimize = true, exception_mode = :control))
    val_div_opt = W.compile(Entry(catch_control_div, (Int64,)); config = Config(; optimize = true, exception_mode = :values))
    @test length(ctrl_opt) < length(val_div_opt)

    # 5. :control mode rejects reading caught exception payload or rethrow(e) (ControlNoPayload)
    for (fn, label) in [(catch_reads_payload, "the_exception"), (catch_rethrow_other, "rethrow(e)"), (catch_counts_exceptions, "current_exceptions")]
        err = try
            W.compile(Entry(fn, (Int64,)); config = Config(; exception_mode = :control))
            nothing
        catch e
            e
        end
        @test err isa W.RejectionError
        @test err.rejection isa W.ProgramError
        @test occursin("exception_mode = :control", err.rejection.text)
    end

    # 6. ir_cache = true produces bit-for-bit identical output and populates caches safely
    W.clear_ir_cache!()
    @test isempty(W._CFG_CACHE) && isempty(W._STACKIFY_CACHE)
    bytes_nocache = W.compile(Entry(complex_cacheable, (Int64,)); config = Config(; optimize = true, ir_cache = false))
    @test isempty(W._CFG_CACHE) && isempty(W._STACKIFY_CACHE)
    bytes_cold = W.compile(Entry(complex_cacheable, (Int64,)); config = Config(; optimize = true, ir_cache = true))
    @test !isempty(W._CFG_CACHE) && !isempty(W._STACKIFY_CACHE)
    bytes_warm = W.compile(Entry(complex_cacheable, (Int64,)); config = Config(; optimize = true, ir_cache = true))
    @test bytes_nocache == bytes_cold
    @test bytes_cold == bytes_warm

    # Verify ir_cache = true stays sound across world age bumps
    b1 = W.compile(Entry(uses_world_binding, (Int64,)); config = Config(; optimize = true, ir_cache = true))
    @eval _world_bump_helper()::Int64 = Int64(250)
    b2 = W.compile(Entry(uses_world_binding, (Int64,)); config = Config(; optimize = true, ir_cache = true))
    @test b1 != b2
    res_world = WTChild.run_cases([
        WTChild.RunCase("world_v1", b1, b1, (Int64(5),), Int64(105), "uses_world_binding"),
        WTChild.RunCase("world_v2", b2, b2, (Int64(5),), Int64(255), "uses_world_binding"),
    ])
    for r in res_world
        @test (r.label => r.why) == (r.label => "")
    end
end

end # module ExceptionModeAndCacheTest
