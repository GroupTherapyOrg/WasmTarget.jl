# Folding Core._compute_sparams + Core._svec_ref in NIR (julia/src/builtins.c:2087, :2108),
# skipping TRIM_RESET_FIELDS (Core.Binding.backedges) in _meet_constant!, rejecting host runtime
# object graphs (HOST_RUNTIME_CONSTANT_TYPES) at their statement location, and walking deep
# constant object graphs iteratively without overflowing the stack (issue #132).
module ComputeSparamsTest
using Test, WasmTarget
const W = WasmTarget
isdefined(Main, :WTChild) || Base.include(Main, joinpath(@__DIR__, "..", "run_child.jl"))
const WTChild = Main.WTChild

module Cases
struct MyCallable
    a::Float64
end
(f::MyCallable)(x::Float64) = f.a * x

struct Wrapper{itd, F}
    f::F
    function Wrapper{itd, F}(f::F) where {itd, F}
        return isa(itd, Bool) ? new(f) : throw(ArgumentError("itd must be a boolean."))
    end
end
Wrapper(f; flag::Bool = false) = Wrapper{flag, typeof(f)}(f)
(w::Wrapper{false})(x) = w.f(x)
(w::Wrapper{true})(x) = w.f(x) + 1.0

function entry_false(a::Float64)::Float64
    w = Wrapper(MyCallable(a); flag = false)
    return w(2.0)
end

function entry_true(a::Float64)::Float64
    w = Wrapper(MyCallable(a); flag = true)
    return w(2.0)
end

function entry_dyn(a::Float64, flag::Bool)::Float64
    w = Wrapper(MyCallable(a); flag = flag)
    return w(2.0)
end

# Union-typed operand whose exact runtime types all produce the same sparam env.
@inline _const_sparam_helper(::Type{Val{N}}, x) where {N} = (N, x)
const _CONST_SPARAM_M = only(methods(_const_sparam_helper))
function entry_union_same_env(flag::Bool)::Int64
    x = flag ? Int64(7) : Float64(3.5)
    sv = Core._compute_sparams(_CONST_SPARAM_M, _const_sparam_helper, Val{42}, x)
    return Core._svec_ref(sv, 1)::Int64
end

# GlobalRef whose Core.Binding.backedges holds host Method / CodeInstance entries.
const _GR_PUSH = GlobalRef(Base, :push!)
const _GR_APPLY = GlobalRef(Core, :apply_type)
gref_push_name(x::Int64)::Int64 = Int64(_GR_PUSH.name === :push!) * 10 + x
gref_apply_name(x::Int64)::Int64 = Int64(_GR_APPLY.name === :apply_type) * 10 + x

# Host runtime constants (direct and nested) that must reject cleanly with location.
const _HOST_METHOD = only(methods(entry_false))
const _HOST_MI = Core.Compiler.specialize_method(_HOST_METHOD, Tuple{typeof(entry_false), Float64}, Core.svec())
const _HOST_TASK = Task(() -> 1)
bad_method() = _HOST_METHOD
bad_nested_method() = (1, _HOST_METHOD)
bad_mi() = _HOST_MI
bad_task() = _HOST_TASK

# Type values themselves (DataType instances, not instances of Method/Task) remain valid.
type_value_ok(x::Int64)::Int64 = Int64(x isa Task) + Int64(x isa Core.Method) + x

# Deep linked-list constant to verify iterative worklist in _meet_constant!.
struct DeepNode
    val::Int64
    next::Union{Nothing,DeepNode}
end
const _DEEP_HEAD = let n = DeepNode(0, nothing)
    for i in 1:5000
        n = DeepNode(Int64(i), n)
    end
    n
end
deep_head_val(x::Int64)::Int64 = _DEEP_HEAD.val + x
end
const C = Cases

@testset "Core._compute_sparams folding and constant graph guards" begin
    # 1. Issue #132: Core._compute_sparams + Core._svec_ref + isa(itd, Bool) fold away in NIR,
    # leaving no Core._compute_sparams call or Core.Method constant.
    local cw = W.check_subset(C.entry_false, (Float64,), "entry_false", Base.get_world_counter())
    local nir = W.NirWorld(cw, "entry_false")
    for b in nir
        for st in b.stmts
            @test !(st isa W.NirCall && W.nir_callee(st) === Core._compute_sparams)
            for v in W.nir_value_operands(st)
                @test !(v isa W.NirConst && v.c.val isa Core.Method)
            end
        end
    end

    # 2. Differential execution: native vs Wasm parity for #132 (flag=false/true),
    # finite-union same-env folding, GlobalRef with populated backedges, type values,
    # and a 5000-deep linked-list constant.
    local cases = WTChild.RunCase[
        WTChild.compiled_case("entry_false(3.5)", W.compile, C.entry_false, (3.5,)),
        WTChild.compiled_case("entry_false(-1.25)", W.compile, C.entry_false, (-1.25,)),
        WTChild.compiled_case("entry_true(3.5)", W.compile, C.entry_true, (3.5,)),
        WTChild.compiled_case("entry_union_same_env(true)", W.compile, C.entry_union_same_env, (true,)),
        WTChild.compiled_case("entry_union_same_env(false)", W.compile, C.entry_union_same_env, (false,)),
        WTChild.compiled_case("gref_push_name(5)", W.compile, C.gref_push_name, (Int64(5),)),
        WTChild.compiled_case("gref_apply_name(7)", W.compile, C.gref_apply_name, (Int64(7),)),
        WTChild.compiled_case("type_value_ok(9)", W.compile, C.type_value_ok, (Int64(9),)),
        WTChild.compiled_case("deep_head_val(4)", W.compile, C.deep_head_val, (Int64(4),)),
    ]
    for r in WTChild.run_cases(cases)
        @test (r.label => r.why) == (r.label => "")
    end

    # 3. Unfoldable Core._compute_sparams (dynamic flag::Bool produces distinct envs)
    # fails fast with a located RejectionError naming the statement rather than hanging.
    local dyn_err = try
        W.compile(C.entry_dyn, (Float64, Bool))
        nothing
    catch e
        e
    end
    @test dyn_err isa W.RejectionError
    @test occursin("entry_dyn", dyn_err.at)
    @test occursin("statement", dyn_err.at)
    @test occursin("host_runtime_constant_unmade", sprint(showerror, dyn_err))

    # 4. Direct and nested host-runtime constants reject fast with located RejectionError.
    for (fn, expected_type) in (
        (C.bad_method, "Method"),
        (C.bad_nested_method, "Method"),
        (C.bad_mi, "MethodInstance"),
        (C.bad_task, "Task"),
    )
        local err = try
            W.compile(fn, ())
            nothing
        catch e
            e
        end
        @test err isa W.RejectionError
        @test occursin(string(nameof(fn)), err.at)
        @test occursin("statement", err.at)
        @test occursin(expected_type, sprint(showerror, err))
    end
end
end
