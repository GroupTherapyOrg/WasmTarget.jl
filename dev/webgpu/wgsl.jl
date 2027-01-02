# Prototype: Julia's typed, optimized code -> nested control flow (IRStructurizer) -> WGSL. No LLVM.
# 64-bit integers are vec2<u32>, by the helpers of WebGPU.jl (MIT, JuliaAPlavin/WebGPU.jl src/compiler/prelude.jl).
using IRStructurizer; const I = IRStructurizer
include("prelude.jl")
const HELP = Ref(WGSL_PRELUDE)
struct Unsupported <: Exception; why::String; end
Base.showerror(io::IO, e::Unsupported) = print(io, "not for the GPU: ", e.why)
ty(T) = T === Float32 ? "f32" : T === Int32 ? "i32" : T === UInt32 ? "u32" : T === Bool ? "bool" : T in (Int64, UInt64) ? "vec2<u32>" : throw(Unsupported("a value of type $T"))
lit(x::Float32) = isfinite(x) ? (signbit(x) ? "(-$(string(-x))f)" : "$(string(x))f") : "jl_nonfinite($(reinterpret(UInt32, x))u)"
lit(x::Int32) = x == typemin(Int32) ? "(-2147483647i - 1i)" : "($(x)i)"; lit(x::UInt32) = "$(Int(x))u"; lit(x::Bool) = string(x)
lit(x::Union{Int64,UInt64}) = (u = x % UInt64; "vec2<u32>($(Int(u % UInt32))u, $(Int((u >> 32) % UInt32))u)")
lit(x) = throw(Unsupported("the constant $(repr(x))"))
mutable struct W; out::IOBuffer; depth::Int; names::Dict{Any,Any}; used::Set{Symbol}; types::Dict{Any,Any}; loops::Vector{Any}; n::Int; end
say(w, s...) = println(w.out, "  "^w.depth, s...)
h!(w, n) = (n in w.used || (push!(w.used, n); hasproperty(HELP[], n) || throw(Unsupported("no helper $n")); foreach(d -> h!(w, d), HELP[][n].deps)); string(n))
val(w, x) = x isa Core.SSAValue ? w.names[x.id] : x isa I.BlockArgument ? w.names[(:arg, x.id)] : x isa Core.Argument ? w.names[(:par, x.n)] : x isa I.Undef ? "$(ty(x.type))()" : x isa GlobalRef ? lit(getglobal(x.mod, x.name)) : x isa QuoteNode ? lit(x.value) : lit(x)
typ(w, x) = x isa Core.SSAValue ? w.types[x.id] : x isa I.BlockArgument ? x.type : x isa Core.Argument ? w.types[(:par, x.n)] : x isa I.Undef ? x.type : x isa QuoteNode ? typeof(x.value) : typeof(x)
fresh!(w, p) = (w.n += 1; "$p$(w.n)")
const INTRINSIC = IdDict{Any,Symbol}(getglobal(Core.Intrinsics, n) => n for n in names(Core.Intrinsics; all = true) if isdefined(Core.Intrinsics, n) && getglobal(Core.Intrinsics, n) isa Core.IntrinsicFunction)
const FL = Dict(:add_float => "+", :sub_float => "-", :mul_float => "*", :div_float => "/", :add_float_fast => "+", :sub_float_fast => "-", :mul_float_fast => "*", :div_float_fast => "/")
const CMP = Dict(:lt_float => "<", :le_float => "<=", :eq_float => "==", :lt_float_fast => "<", :le_float_fast => "<=", :eq_float_fast => "==")
const ONE = Dict(:abs_float => "abs", :floor_llvm => "floor", :ceil_llvm => "ceil", :trunc_llvm => "trunc", :rint_llvm => "round", :sqrt_llvm => "sqrt", :sqrt_llvm_fast => "sqrt")
function call(w, f, a)
    n = f isa Core.IntrinsicFunction ? INTRINSIC[f] : nameof(f)
    v = [f in (Core.Intrinsics.sitofp, Core.Intrinsics.uitofp, Core.Intrinsics.trunc_int, Core.Intrinsics.sext_int, Core.Intrinsics.zext_int) && i == 1 ? "" : val(w, x) for (i, x) in enumerate(a)]
    T = typ(w, a[end]); wide = T in (Int64, UInt64)
    haskey(FL, n) && return "($(v[1]) $(FL[n]) $(v[2]))"
    haskey(CMP, n) && return "($(v[1]) $(CMP[n]) $(v[2]))"
    haskey(ONE, n) && return "$(ONE[n])($(v[1]))"
    n in (:neg_float, :neg_float_fast) && return "(-$(v[1]))"
    n in (:muladd_float, :fma_float) && return "fma($(join(v, ", ")))"
    n === :copysign_float && return "bitcast<f32>((bitcast<u32>($(v[1])) & 0x7fffffffu) | (bitcast<u32>($(v[2])) & 0x80000000u))"
    n in (:add_int, :sub_int, :mul_int) && return wide ? "$(h!(w, Symbol(:jl_i64_, string(n)[1:3])))($(v[1]), $(v[2]))" : "($(v[1]) $(Dict(:add_int => "+", :sub_int => "-", :mul_int => "*")[n]) $(v[2]))"
    n === :slt_int && return wide ? "$(h!(w, :jl_i64_slt))($(v[1]), $(v[2]))" : "($(v[1]) < $(v[2]))"
    n === :sle_int && return wide ? "(!$(h!(w, :jl_i64_slt))($(v[2]), $(v[1])))" : "($(v[1]) <= $(v[2]))"
    n in (:eq_int, :(===)) && return wide ? "all($(v[1]) == $(v[2]))" : "($(v[1]) == $(v[2]))"
    n === :ne_int && return wide ? "any($(v[1]) != $(v[2]))" : "($(v[1]) != $(v[2]))"
    n === :not_int && T === Bool && return "(!$(v[1]))"
    n in (:and_int, :or_int, :xor_int) && return "($(v[1]) $(T === Bool && n === :xor_int ? "!=" : Dict(:and_int => "&", :or_int => "|", :xor_int => "^")[n]) $(v[2]))"
    n === :sitofp && return wide ? "$(h!(w, :jl_i64_to_f32))($(v[2]))" : "$(h!(w, :jl_i32_to_f32))(bitcast<u32>($(v[2])))"
    n === :ifelse && return "select($(v[3]), $(v[2]), $(v[1]))"
    throw(Unsupported("a call of $n"))
end
carry!(w, vars, vals) = (t = [fresh!(w, "t") for _ in vars]; for (x, v, u) in zip(t, vals, vars); v isa I.Undef || say(w, "let $x = $(val(w, v));"); end; for (x, v, u) in zip(t, vals, vars); v isa I.Undef || say(w, "$u = $x;"); end)
function block!(w, b, yields)
    for i in I.instructions(b)
        s, T = i[:stmt], i[:type]; id = i.ssa_idx; w.types[id] = T = Core.Compiler.widenconst(T)
        if s === nothing || s isa Core.Const || (s isa GlobalRef && T === Nothing); continue
        elseif s isa I.IfOp
            res = T <: Tuple ? [fresh!(w, "r") for _ in T.parameters] : String[]
            for (r, E) in zip(res, T <: Tuple ? T.parameters : ()); say(w, "var $r: $(ty(E));"); end
            w.names[id] = res
            say(w, "if ($(val(w, s.condition))) {"); w.depth += 1; block!(w, s.then_region, res); w.depth -= 1
            say(w, "} else {"); w.depth += 1; block!(w, s.else_region, res); w.depth -= 1; say(w, "}")
        elseif s isa I.LoopOp || s isa I.ForOp
            vars = [fresh!(w, "c") for _ in s.init_values]; w.names[id] = vars
            for (v, a, x) in zip(vars, s.body.args, s.init_values); w.names[(:arg, a.id)] = v * "_"; say(w, "var $v: $(ty(a.type)) = $(val(w, x));"); end
            step = ""
            if s isa I.ForOp
                k = fresh!(w, "k"); K = s.iv_arg.type; w.names[(:arg, s.iv_arg.id)] = k * "_"
                lo, hi = val(w, s.lower), val(w, s.upper)
                less = K in (Int64, UInt64) ? "$(h!(w, :jl_i64_slt))($k, $hi)" : "$k < $hi"
                inc = K in (Int64, UInt64) ? "$(h!(w, :jl_i64_add))($k, $(val(w, s.step)))" : "$k + $(val(w, s.step))"
                say(w, "for (var $k: $(ty(K)) = $lo; $less; $k = $inc) {"); w.depth += 1; say(w, "let $(k)_ = $k;")
            else
                say(w, "loop {"); w.depth += 1
            end
            for v in vars; say(w, "let $(v)_ = $v;"); end
            push!(w.loops, vars); block!(w, s.body, String[]); pop!(w.loops); w.depth -= 1; say(w, "}")
        elseif s isa I.ControlFlowOp; throw(Unsupported("$(typeof(s))"))
        else
            e = if Meta.isexpr(s, (:call, :invoke))
                f, a = I.resolve_call(b, i)
                if f === getfield && a[1] isa Core.SSAValue && w.names[a[1].id] isa Vector
                    w.names[id] = w.names[a[1].id][a[2] isa QuoteNode ? a[2].value : a[2]]; continue
                end
                f isa Union{Core.IntrinsicFunction,Core.Builtin} || throw(Unsupported("a call of $f"))
                call(w, f, collect(a))
            elseif s isa Core.PiNode; val(w, s.val)
            elseif Meta.isexpr(s, (:meta, :code_coverage_effect, :loopinfo, :boundscheck)); continue
            else val(w, s) end
            e isa Vector && (w.names[id] = e; continue)
            w.names[id] = "v$id"; say(w, "let v$id = $e;")
        end
    end
    t = b.terminator
    t isa I.YieldOp ? carry!(w, yields, t.values) : t isa I.ContinueOp ? (carry!(w, last(w.loops), t.values); say(w, "continue;")) : t isa I.BreakOp ? (carry!(w, last(w.loops), t.values); say(w, "break;")) : t isa Core.ReturnNode ? say(w, "return $(val(w, t.val));") : nothing
end
"A compute shader that puts `f` of each element of its first array in its last."
function wgsl_map(f, T::Type)
    sci, rt = only(code_structured(f, T)); w = W(IOBuffer(), 1, Dict{Any,Any}(), Set{Symbol}([:jl_nonfinite]), Dict{Any,Any}(), [], 0)
    ps = collect(T.parameters); for (i, P) in enumerate(ps); w.names[(:par, i + 1)] = "p$i"; w.types[(:par, i + 1)] = P; end
    block!(w, sci.entry, String[]); n = length(ps); body = String(take!(w.out))
    io = IOBuffer(); for x in sort!(collect(w.used)); println(io, HELP[][x].code); end
    println(io, "fn f(", join(("p$i: $(ty(P))" for (i, P) in enumerate(ps)), ", "), ") -> ", ty(rt), " {\n", body, "}")
    for (i, P) in enumerate(ps); println(io, "@group(0) @binding($(i-1)) var<storage, read> x$i: array<$(ty(P))>;"); end
    println(io, "@group(0) @binding($n) var<storage, read_write> y: array<$(ty(rt))>;")
    print(io, "@compute @workgroup_size(64) fn main(@builtin(global_invocation_id) g: vec3<u32>, @builtin(num_workgroups) n: vec3<u32>) {\n  let i = g.x + g.y * n.x * 64u;\n  if (i < arrayLength(&y)) { y[i] = f(", join(("x$i[i]" for i in 1:n), ", "), "); }\n}\n")
    return String(take!(io)), rt
end
