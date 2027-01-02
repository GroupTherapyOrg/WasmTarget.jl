# The interpreter (julia/src/interpreter.c eval_body and eval_value) and the choice of a method (julia/src/gf.c). Lowered code is first
# turned into records with a number for each kind of statement, its names resolved to their bindings.

const O_CONST, O_SLOT, O_SSA, O_GLOBAL, O_CALL, O_NEW, O_SPLATNEW, O_SPARAM, O_DEFINED, O_COPYAST, O_EXC, O_FOREIGN, O_TUPLE, O_ASSIGN, O_GOTO, O_IFNOT, O_RETURN, O_ENTER,
    O_LEAVE, O_POPEXC, O_LATEST, O_NEWVAR, O_REFUSED, O_UNDEFCHECK, O_SPDEFINED, O_CFUNCTION, O_INVOKE, O_FOREIGNGLOBAL, O_PHI, O_PHIC, O_UPSILON, O_PI = 1:32
const NO_OPS = Op[]
op(c::Int, @nospecialize(x = nothing), args::Vector{Op} = NO_OPS, a::Int = 0, b::Int = 0) = Op(c, a, b, x, args)
const NOTHING_OP = op(O_CONST)

"The elements of a `Vector` of the page."
function array_elems(x::PObj)::Vector{Any}
    local r = x.f[1]::PRef
    local n = (x.f[2]::PTuple).v[1]::Int
    return Any[mem_get(r.mem, r.at + i) for i in 0:n-1]
end
"Those of an array of any number of dimensions, in the order Julia goes through them."
function all_elems(x::PObj)::Vector{Any}
    local r = x.f[1]::PRef
    local n = 1
    for d in (x.f[2]::PTuple).v; n *= d::Int; end
    return Any[mem_get(r.mem, r.at + i) for i in 0:n-1]
end
function new_vector(T::PData, xs::Vector{Any})::PObj       # T an Array type
    local m = new_mem(make_type(T_.Memory, Any[:not_atomic, T.params[1], T_.CPU]), length(xs))
    for i in eachindex(xs); mem_set!(m, i - 1, xs[i]); end
    return PObj(T, Any[ref_to(m), PTuple(Any[length(xs)])])
end
ref_to(m::PMem)::PRef = (local r = m.ref; r === nothing ? (m.ref = PRef(make_type(T_.MemoryRef, m.type.params), m, 0)) : r)::PRef

"What a C call names, as the compiler expects it: `(:name,)` or `(:name, library)`, or else a pointer (method.c normalize_foreignsymbol)."
function foreign_name(m::PModule, @nospecialize(x))
    local y = x isa PObj && x.type === T_.QuoteNode ? x.f[1] : x
    y isa PTuple && return make_expr(:tuple, Any[v isa String ? v : quoted(v) for v in y.v])
    y isa String && return make_expr(:tuple, Any[y])
    y isa Symbol && return y === x ? x : make_expr(:tuple, Any[x])
    is_expr(x, :tuple) || return x
    return make_expr(:tuple, Any[is_expr(v, :.) ? (local d = array_elems((v::PObj).f[2]::PObj);
        global_ref(binding(toplevel_eval(m, d[1])::PModule, (d[2]::PObj).f[1]::Symbol))) : v for v in array_elems((x::PObj).f[2]::PObj)])
end
"The names and the types of the C calls in new code, worked out as the method is defined (method.c resolve_definition_effects)."
function resolve_calls!(code::Vector{Any}, m::PModule, @nospecialize(sig))::Vector{Any}
    local vars = Any[]
    while sig isa PAll; push!(vars, sig.var); sig = sig.body; end
    local fr = nothing
    for s in code
        s isa PObj && s.type === T_.Expr && s.f[1] === :(=) && (s = array_elems(s.f[2]::PObj)[2])
        s isa PObj || continue
        s.type === T_.Expr && (s.f[1] === :foreigncall || s.f[1] === :foreignglobal || s.f[1] === :cfunction) || continue
        local xs = s.f[2]::PObj
        local first = xs.f[1]::PRef
        s.f[1] === :cfunction || mem_set!(first.mem, first.at, foreign_name(m, array_elems(xs)[1]))
        s.f[1] === :foreignglobal && continue
        if s.f[1] === :cfunction                              # the function itself, which the code names by an expression
            local q = array_elems(xs)[2]
            q isa PObj && q.type === T_.QuoteNode && (q.f[1] isa Symbol || q.f[1] isa PObj && (q.f[1]::PObj).type === T_.Expr) &&
                mem_set!(first.mem, first.at + 1, quoted(toplevel_eval(m, q.f[1])))
        end
        for i in (s.f[1] === :cfunction ? (3:4) : (2:3))      # the type of the result, and those of the arguments
            local x = array_elems(xs)[i]
            (ptype(x) || x isa PSvec) && continue
            fr === nothing && (fr = Frame(PCode(Op[], 0, Symbol[]), Any[], Any[], vars, nothing, 0, 0))
            local r = xs.f[1]::PRef
            mem_set!(r.mem, r.at + i - 1, value(operand(x), fr::Frame))
        end
    end
    return code
end
"Lowered code not yet turned into records."
struct Body <: Lazy; code::Vector{Any}; names::Vector{Symbol}; lines::Any; end
fill_code(b::Body, ::PMethod)::PCode = with_lines(compile_code(b.code, b.names), b.lines)
with_lines(c::PCode, @nospecialize(lines))::PCode = (c.lines = lines isa PObj ? lines : nothing; c)
function compile_code(code::Vector{Any}, names::Vector{Symbol})::PCode
    local ops = Op[statement(s) for s in code]
    for (i, s) in pairs(code)                                # each store for a handler names the place it stores to
        s isa PObj || continue
        s.type === T_.PhiCNode || continue
        for u in array_elems(s.f[1]::PObj); local at = (u::PObj).f[1]::Int; ops[at] = op(O_UPSILON, nothing, ops[at].args, i); end
    end
    return PCode(ops, length(names), names)
end
count_objects(xs::Vector{Any})::Int = (local n = 0; for x in xs; x isa PObj && (n += 1); end; n)
function statement(@nospecialize(s))::Op
    if s isa PObj
        local t = s.type
        t === T_.GotoNode && return op(O_GOTO, nothing, NO_OPS, s.f[1]::Int)
        t === T_.GotoIfNot && return op(O_IFNOT, nothing, Op[operand(s.f[1])], s.f[2]::Int)
        t === T_.ReturnNode && return s.f[1] isa Undef ? op(O_REFUSED, "unreachable code was reached") : op(O_RETURN, nothing, Op[operand(s.f[1])])
        t === T_.EnterNode && return op(O_ENTER, nothing, s.f[2] isa Undef ? NO_OPS : Op[operand(s.f[2])], s.f[1]::Int)
        t === T_.NewvarNode && return op(O_NEWVAR, nothing, NO_OPS, (s.f[1]::PObj).f[1]::Int)
        t === T_.LineNumberNode && return NOTHING_OP
        t === T_.PhiNode && return op(O_PHI, nothing, phi_values(array_elems(s.f[1]::PObj), array_elems(s.f[2]::PObj)))
        t === T_.PhiCNode && return op(O_PHIC)
        t === T_.UpsilonNode && return op(O_UPSILON, nothing, s.f[1] isa Undef ? NO_OPS : Op[operand(s.f[1])])
        if t === T_.Expr
            local h = s.f[1]::Symbol
            if h === :(=)
                local a = array_elems(s.f[2]::PObj)
                if (a[1]::PObj).type === T_.BindingPartition          # a global is written: optimized code has no other names
                    local b = binding_of(a[1]::PObj)
                    return op(O_CALL, Site(), Op[op(O_CONST, global_value(ROOT.Core, :setglobal!)), op(O_CONST, b.mod), op(O_CONST, b.name), operand(a[2])])
                end
                return op(O_ASSIGN, nothing, Op[operand(a[2])], (a[1]::PObj).f[1]::Int)
            elseif h === :leave
                return op(O_LEAVE, nothing, Op[operand(x) for x in array_elems(s.f[2]::PObj)], count_objects(array_elems(s.f[2]::PObj)))
            elseif h === :pop_exception
                return op(O_POPEXC, nothing, Op[operand(x) for x in array_elems(s.f[2]::PObj)])
            elseif h === :latestworld
                return op(O_CONST, s, NO_OPS, 0, 1)
            end
        end
    end
    return operand(s)
end
function operand(@nospecialize(s))::Op
    s isa PObj || return op(O_CONST, s)
    local t = s.type
    t === T_.SSAValue && return op(O_SSA, nothing, NO_OPS, s.f[1]::Int)
    (t === T_.SlotNumber || t === T_.Argument) && return op(O_SLOT, nothing, NO_OPS, s.f[1]::Int, t === T_.Argument ? 1 : 0)
    t === T_.QuoteNode && return op(O_CONST, s.f[1])
    t === T_.GlobalRef && return op(O_GLOBAL, binding(s.f[1]::PModule, s.f[2]::Symbol))
    t === T_.PiNode && return operand(s.f[1])
    t === T_.BindingPartition && return op(O_GLOBAL, binding_of(s))
    t === T_.Expr || return op(O_CONST, s)
    local h = s.f[1]::Symbol
    local a = array_elems(s.f[2]::PObj)
    h === :call && (a = by_name(a))
    h === :call && return op(O_CALL, Site(), Op[operand(x) for x in a])
    h === :invoke && a[1] isa PObj && return op(O_INVOKE, spec_of(instance_in(a[1]::PObj)), Op[operand(x) for x in a[2:end]])
    h === :invoke && return a[1] isa PSpec ? op(O_INVOKE, a[1], Op[operand(x) for x in a[2:end]]) : op(O_CALL, Site(), Op[operand(x) for x in a[2:end]])
    h === :invoke_modify && return op(O_CALL, Site(), Op[operand(x) for x in a[2:end]])
    h === :new && return op(O_NEW, nothing, Op[operand(x) for x in a])
    h === :static_parameter && return op(O_SPARAM, nothing, NO_OPS, a[1]::Int)
    h === :boundscheck && return op(O_CONST, isempty(a) ? true : a[1], NO_OPS, 1, isempty(a) ? 0 : 2)
    h === :isdefined && return (a[1]::PObj).type === T_.Expr ? op(O_SPDEFINED, nothing, NO_OPS, array_elems((a[1]::PObj).f[2]::PObj)[1]::Int) : op(O_DEFINED, nothing, NO_OPS, (a[1]::PObj).f[1]::Int)
    h === :the_exception && return op(O_EXC)
    h === :copyast && return op(O_COPYAST, nothing, Op[operand(a[1])])
    h === :splatnew && return op(O_SPLATNEW, nothing, Op[operand(x) for x in a])
    h === :foreigncall && return foreign_op(a)
    h === :foreignglobal && return (local f = foreign_op(Any[a[1], T_.PtrNothing, PSvec(Any[]), 0, nothing]); (f.x::PSvec).v[1] === BY_POINTER ? operand(a[1]) : op(O_FOREIGNGLOBAL, f.x))
    if h === :cfunction                                      # its pointer points to the function itself
        local f = a[2]
        while f isa PObj && f.type === T_.QuoteNode; f = f.f[1]; end
        return f isa Symbol ? op(O_CFUNCTION, f, Op[op(O_CONST, s)], 0, 1) : op(O_CFUNCTION, nothing, Op[operand(a[2]), op(O_CONST, s)])
    end
    h === :tuple && return op(O_TUPLE, nothing, Op[operand(x) for x in a])
    h === :throw_undef_if_not && return op(O_UNDEFCHECK, a[1], Op[operand(a[2])])
    (h === :meta || h === :inbounds || h === :loopinfo || h === :gc_preserve_begin || h === :gc_preserve_end || h === :coverageeffect || h === :aliasscope ||
        h === :popaliasscope || h === :inline || h === :noinline || h === :latestworld) && return op(O_CONST, s, NO_OPS, 0, 1)
    return op(O_REFUSED, string("a page cannot run a `", h, "` expression"), Op[op(O_CONST, s)])
end
const BY_POINTER = Symbol("a function of this address")
function foreign_op(a::Vector{Any})::Op
    local target = a[1]; local n = length(a[3]::PSvec)
    local name = nothing
    if target isa PObj && target.type === T_.Expr
        local ts = array_elems(target.f[2]::PObj)
        local q = isempty(ts) ? nothing : ts[1]
        q isa PObj && q.type === T_.QuoteNode && (q = q.f[1])
        name = q
    elseif target isa PObj && target.type === T_.QuoteNode
        name = target.f[1]
    end
    name isa PTuple && (name = name.v[1])
    name isa String && (name = Symbol(name))
    # a function whose address the program has: the address is the first operand
    name isa Symbol || return op(O_FOREIGN, PSvec(Any[BY_POINTER, nothing, a[3], a[4], a[5]]), Op[op(O_CONST, a[2]); operand(target); Op[operand(x) for x in a[6:5+n]]])
    return op(O_FOREIGN, PSvec(Any[name, target, a[3], a[4], a[5]]), Op[op(O_CONST, a[2]); Op[operand(x) for x in a[6:5+n]]])
end

"What a call in the code last meant: most mean the same each time (an inline cache, as V8 and Smalltalk have)."
mutable struct Cached; const types::Vector{Any}; const method::PMethod; const sparams::Vector{Any}; spec::Union{Nothing,PSpec}; runs::Int; end
"A place that calls: what it last meant, and in which world; how it is run without a list of arguments (`quick_of`); the type whose field it last read, and which."
mutable struct Site; last::Union{Nothing,Cached}; world::Int; quick::Int; type::Union{Nothing,PData}; at::Int; end
Site() = Site(nothing, 0, 0, nothing, 0)
"The exceptions being handled (`jl_excstack_t`)."
const EXCEPTIONS = PageThrow[]
const SCOPE = Ref{Any}(nothing)
const TASK = Ref{Any}(nothing)                              # the task that runs, once a program asks
const COUNTS = zeros(Int, 4)

function value(o::Op, fr::Frame)
    local c = o.code
    if c == O_SSA
        return @inbounds fr.ssa[o.a]
    elseif c == O_SLOT
        local v = @inbounds fr.slots[o.a]
        v isa Undef && err(:UndefVarError, fr.code.names[o.a], now(), :local)
        return v
    elseif c == O_CONST
        return o.x
    elseif c == O_GLOBAL
        local b = o.x::PBinding
        b.kind == IMPORT && (b = b.target::PBinding)
        local v = b.kind == CONST ? b.value : binding_value(b)
        v isa Undef && undef_var(o.x::PBinding)
        return v
    elseif c == O_CALL
        local s = o.x::Site
        s.quick == 0 && (s.quick = quick_of(o.args))
        return s.quick > 0 ? quick(s, o.args, fr) : call_at(s, values_of(o.args, fr))
    elseif c == O_INVOKE
        return run_spec(o.x::PSpec, values_of(o.args, fr))
    elseif c == O_NEW
        local a = values_of(o.args, fr)
        return new_object(popfirst!(a), a)
    elseif c == O_SPARAM
        local v = fr.sparams[o.a]
        v isa PVar && fr.method !== nothing && err(:UndefVarError, v.name, now(), :static_parameter)      # (a method being defined has its variables)
        return v
    elseif c == O_DEFINED
        return !(fr.slots[o.a] isa Undef)
    elseif c == O_SPDEFINED
        return !(fr.sparams[o.a] isa PVar)
    elseif c == O_EXC
        return last(EXCEPTIONS).value
    elseif c == O_COPYAST
        return copy_ast(value(o.args[1], fr))
    elseif c == O_FOREIGN
        local n = (o.x::PSvec).v[1]::Symbol; local a = values_of(o.args, fr)
        local out = foreign(n, a, fr)
        return out === NOT_OURS ? outside_call(o.x::PSvec, a) : answer_of(out, a[1], n)
    elseif c == O_TUPLE
        return PTuple(values_of(o.args, fr))
    elseif c == O_SPLATNEW
        local a = values_of(o.args, fr)
        return new_object(a[1], copy((a[2]::PTuple).v))
    elseif c == O_UNDEFCHECK
        value(o.args[1], fr)::Bool || (o.x === Symbol("##getfield##") ? err(:UndefRefError) : err(:UndefVarError, o.x, now(), :local))
        return nothing
    end
    c == O_CFUNCTION && return PPtr(T_.PtrNothing, callback(o.b == 1 ? global_value((local m = fr.method; m isa PMethod ? m.mod : fr.home::PModule), o.x::Symbol) : value(o.args[1], fr), last(o.args).x), 0)
    c == O_FOREIGNGLOBAL && return foreign_global(o.x::PSvec)
    err(:ErrorException, o.x isa String ? o.x : "a page cannot run this statement")
end
function values_of(args::Vector{Op}, fr::Frame, from::Int = 1)::Vector{Any}
    local out = Vector{Any}(undef, length(args) - from + 1)
    for i in from:length(args)
        local o = @inbounds args[i]
        @inbounds out[i-from+1] = o.code == O_SSA ? fr.ssa[o.a] : o.code == O_CONST ? o.x : value(o, fr)
    end
    return out
end
"The builtin or intrinsic a call names, where it is the same each time."
function callee(o::Op)
    o.code == O_CONST && return o.x
    o.code == O_GLOBAL || return nothing
    local b = o.x::PBinding
    while b.kind == IMPORT && b.target !== nothing; b = b.target::PBinding; end
    local f = b.kind == CONST ? b.value : nothing          # (a constant of another name may be defined anew)
    return f isa PBuiltin && f.name === b.name || f isa PIntrinsic && f.name === b.name ? f : nothing
end
"""How a call is run with no list of its arguments made (`Site.quick`): by the number of a builtin, by 100 and that of an intrinsic; -1 where it
needs the list. A place keeps the answer, as an interpreter with inline caches rewrites its instruction (Brunthaler, "Efficient interpretation
using quickening", 2010)."""
function quick_of(args::Vector{Op})::Int
    local f = callee(args[1]); local n = length(args) - 1
    if f isa PBuiltin
        local c = f.code
        (c == 1 || c == 4 || c == 16 || c == 31) && return n == 2 ? c : -1
        c == 2 && return n >= 2 ? c : -1
        c == 3 && return c
        (c == 5 || c == 24 || c == 30) && return n == 1 ? c : -1
        (c == 6 || c == 66) && return n >= 1 ? 6 : -1
        c == 7 && return n >= 2 ? c : -1
        c == 8 && return n >= 2 ? c : -1
        c == 17 && return n == 3 ? c : -1
    elseif f isa PIntrinsic
        local c = f.code
        (25 <= c <= 30 || 1 <= c <= 8 || 40 <= c <= 50 || c == 72 || 60 <= c <= 69) && 1 <= n <= 2 && return 100 + c
        51 <= c <= 59 && n == 2 && return 100 + c
    end
    return -1
end
function quick(s::Site, args::Vector{Op}, fr::Frame)
    local q = s.quick
    q == 3 && return PTuple(values_of(args, fr, 2))
    local x = value(args[2], fr)
    if q > 100
        local c = q - 100
        local y = length(args) > 2 ? value(args[3], fr) : x
        return 51 <= c <= 59 ? converted(c, x::PData, y) : integer(c, x, y)
    elseif q == 2
        local name = value(args[3], fr)
        if x isa PObj && args[3].code == O_CONST && name isa Symbol      # (most places read a field of one type)
            if s.type !== x.type
                local i = field_at(x.type, name)
                1 <= i <= length(x.f) || return get_field(x, name)
                s.type = x.type; s.at = i
            end
            local v = x.f[s.at]
            return v isa Undef ? get_field(x, name) : v
        end
        return x isa PModule ? global_value(x, name::Symbol) : get_field(x, name)
    elseif q == 1
        return values_egal(x, value(args[3], fr))
    elseif q == 4
        local T = value(args[3], fr)
        ptype(T) || type_error(:isa, TYPE[], T)
        return is_a(x, T)
    elseif q == 5
        return type_of(x)
    elseif q == 6
        local r = x::PRef
        r.at < r.mem.n || bounds(r.mem, 1)
        local v = mem_get(r.mem, r.at)
        v isa Undef && err(:UndefRefError)
        return v
    elseif q == 7
        local r = x isa PMem ? ref_to(x) : x::PRef
        local n = value(args[3], fr)
        local i = r.at + n::Int - 1
        0 <= i < r.mem.n || bounds(x, n)
        return PRef(r.type, r.mem, i)
    elseif q == 8
        local r = x::PRef; local v = value(args[3], fr)
        r.at < r.mem.n || bounds(r.mem, 1)
        is_a(v, elem_type(r.mem)) || type_error(Symbol("memoryrefset!"), elem_type(r.mem), v)
        mem_set!(r.mem, r.at, v)
        return v
    elseif q == 16
        local T = value(args[3], fr)
        is_a(x, T) || type_error(:typeassert, T, x)
        return x
    elseif q == 17
        local y, z = value(args[3], fr), value(args[4], fr)
        x isa Bool || type_error(:ifelse, T_.prims[1], x)
        return x ? y : z
    elseif q == 24
        return (x::PRef).at + 1
    elseif q == 30
        return length((x::PSvec).v)
    end
    local v = (x::PSvec).v; local i = value(args[3], fr)::Int      # (_svec_ref)
    1 <= i <= length(v) || bounds(x, i)
    return v[i]
end

"""Run a frame from a statement on. A call of interpreted code goes on in the same loop, in a frame of its own whose `caller` this is, so that a
program's calls take no place on the browser's stack, which holds few (as Lua's `luaV_execute` runs Lua to Lua calls)."""
function run(base::Frame, ip::Int)
    local fr = base
    local ops = fr.code.ops
    while true
        local o = @inbounds ops[ip]
        local c = o.code
        fr.at = ip
        if c == O_CALL || c == O_INVOKE
            local v = entered(o, fr)
            if v isa Frame
                v.caller = fr; fr = v; ops = fr.code.ops; ip = 1
                continue
            end
            @inbounds fr.ssa[ip] = v
            ip += 1
        elseif c < O_ASSIGN
            @inbounds fr.ssa[ip] = value(o, fr)
            ip += 1
        elseif c == O_ASSIGN
            local from = o.args[1]
            local v = from.code == O_CALL || from.code == O_INVOKE ? entered(from, fr) : value(from, fr)
            if v isa Frame
                v.caller = fr; fr = v; ops = fr.code.ops; ip = 1
                continue
            end
            fr.slots[o.a] = v
            fr.ssa[ip] = v
            ip += 1
        elseif c == O_GOTO
            o.a <= ip && (fr.turns += 1)
            ip = ops[o.a].code == O_PHI ? take_phis!(fr, ip, o.a) : o.a
        elseif c == O_IFNOT
            local v = value(o.args[1], fr)
            v isa Bool || type_error(:if, T_.prims[1], v)
            ip = v ? ip + 1 : ops[o.a].code == O_PHI ? take_phis!(fr, ip, o.a) : o.a
        elseif c == O_RETURN
            local v = value(o.args[1], fr)
            pop!(STACK)
            local counted = fr.counted
            counted === nothing ? (fr.code.runs += fr.turns) : ((counted::Cached).runs += 1 + fr.turns)
            fr === base && return v
            fr = fr.caller::Frame; ops = fr.code.ops; ip = fr.at
            ops[ip].code == O_ASSIGN && (fr.slots[ops[ip].a] = v)
            fr.ssa[ip] = v
            ip += 1
        elseif c == O_ENTER
            fr.ssa[ip] = length(EXCEPTIONS)
            local scope = SCOPE[]
            isempty(o.args) || (SCOPE[] = value(o.args[1], fr))
            local caught, depth, nested, deep = false, length(STACK), NESTED[], depth_now()
            local thrown::Union{Nothing,PageThrow} = nothing
            try
                run(fr, ip + 1)
            catch e
                caught = true
                thrown = e isa PageThrow ? e : PageThrow(host_error(e))
            end
            SCOPE[] = scope
            if caught
                resize!(STACK, depth); NESTED[] = nested; to_depth!(deep)
                fr.leaving = 0
                push!(EXCEPTIONS, thrown::PageThrow)
                o.a == 0 && throw(thrown::PageThrow)
                ip = o.a
            else
                fr.leaving -= 1
                fr.leaving > 0 && return nothing          # a `leave` of more than one
                ip = fr.next
            end
        elseif c == O_LEAVE
            if o.a == 0
                ip += 1
            else
                fr.leaving = o.a
                fr.next = ip + 1
                return nothing
            end
        elseif c == O_POPEXC
            resize!(EXCEPTIONS, value(o.args[1], fr)::Int)
            ip += 1
        elseif c == O_PHI
            ip = take_phis!(fr, ip - 1, ip)
        elseif c == O_UPSILON
            isempty(o.args) || (fr.ssa[o.a] = value(o.args[1], fr))
            ip += 1
        elseif c == O_PHIC
            ip += 1
        elseif c == O_NEWVAR
            fr.slots[o.a] = UNDEF
            ip += 1
        else
            fr.ssa[ip] = value(o, fr)
            ip += 1
        end
    end
end
"An error of the kernel's own, as the page's program sees it."
function host_error(@nospecialize(e))
    e isa DivideError && return make_error(:DivideError, Any[])
    e isa StackOverflowError && return make_error(:StackOverflowError, Any[])
    e isa ArgumentError && return make_error(:ArgumentError, Any[e.msg])
    e isa ErrorException && return make_error(:ErrorException, Any[e.msg])
    (DEBUG[] || e isa InterruptException) && rethrow()
    return make_error(:ErrorException, Any["the page's interpreter failed"])
end
const DEBUG = Ref(true)

copy_ast(@nospecialize(x)) = !(x isa PObj) ? x : x.type === T_.Expr ? PObj(x.type, Any[x.f[1], new_vector((x.f[2]::PObj).type, Any[copy_ast(y) for y in array_elems(x.f[2])])]) :
    x

# ---- calls ----------------------------------------------------------------------------------------------------------------------

const CALLS = Dict{UInt,Vector{Cached}}()
const WORLD = Ref(1)                                         # another once a method is added
forget_calls!()::Nothing = (isempty(CALLS) || empty!(CALLS); WORLD[] += 1; nothing)
function same_call(ts::Vector{Any}, a::Vector{Any})::Bool
    length(ts) == length(a) || return false
    for i in eachindex(a)
        local x, t = a[i], ts[i]
        (ptype(x) ? (t isa PTypeOf ? same_type(t.T, x) : x isa PBottomType && t === KINDS.TypeofBottom) : type_of(x) === t) || return false
    end
    return true
end
"What a call gives: its value, or the frame that has to run for it."
function entered(o::Op, fr::Frame)
    o.code == O_INVOKE && return enter_spec(o.x::PSpec, values_of(o.args, fr))
    local s = o.x::Site
    s.quick == 0 && (s.quick = quick_of(o.args))
    return s.quick > 0 ? quick(s, o.args, fr) : enter_at(s, values_of(o.args, fr))
end
"How many loops of the interpreter run inside each other, each on the browser's stack."
const NESTED = Ref(0)
const MOST_NESTED, MOST_FRAMES = Ref(100), 100_000           # (the browser's stack decides the first: `nest_most`)
# Each call of `run` is on the browser's stack, as whole functions are, and counted with them (build/weigh.jl): what one takes of it, and how much all
# may (`host_most`). Where that is reached the program goes on in a new stack, as rustc does (its crate `stacker`): that of a task of the Julia
# this runtime is written in.
const HOST_WEIGHT, MOST_DEEP = Ref(Int32(20)), Ref(Int32(3000))
function finish(@nospecialize(x))
    x isa Frame || return x
    return depth_now() < MOST_DEEP[] ? finish_here(x) : finish_onward(x)
end
function finish_here(x::Frame)
    local deep = depth_now()
    to_depth!(deep + HOST_WEIGHT[])
    NESTED[] += 1
    local at = length(STACK)
    local out = try
        run(x, 1)
    catch
        UNWIND_AT[] = at                                     # (the whole functions that called it come before it: whole.jl)
        to_depth!(deep)
        rethrow()
    end
    to_depth!(deep)
    NESTED[] -= 1
    return out
end
"A stack more, the frame it is to finish, and who waits for that."
mutable struct Onward; native::Union{Nothing,Task}; back::Union{Nothing,Task}; frame::Union{Nothing,Frame}; value::Any; thrown::Union{Nothing,PageThrow}; end
# those of no use now, each at the end of its loop; how many the running task has in use, and what all it may have would weigh
const IDLE, ONWARD, MOST_ONWARD = Onward[], Ref(0), 120_000
function finish_onward(x::Frame)
    ONWARD[] * max(MOST_DEEP[], 600) < MOST_ONWARD || (pop!(STACK); err(:StackOverflowError))
    local deep, nested, onward = depth_now(), NESTED[], ONWARD[]
    local o = isempty(IDLE) ? Onward(nothing, nothing, nothing, nothing, nothing) : pop!(IDLE)
    local native = o.native
    native === nothing && (native = o.native = Task(() -> carry_on(o)))
    o.back = current_task(); o.frame = x
    ONWARD[] = onward + 1
    yieldto(native)
    ONWARD[] = onward; NESTED[] = nested; to_depth!(deep)
    local value, thrown = o.value, o.thrown
    o.value = o.thrown = o.frame = o.back = nothing
    push!(IDLE, o)
    thrown === nothing || throw(thrown)
    return value
end
function carry_on(o::Onward)::Nothing
    while true
        NESTED[] = 0; to_depth!(Int32(0))
        try
            o.value = finish_here(o.frame::Frame)
        catch e
            e isa PageThrow || rethrow()
            o.thrown = e
        end
        yieldto(o.back::Task)
    end
end
call_at(s::Site, a::Vector{Any}) = finish(enter_at(s, a))
function enter_at(s::Site, a::Vector{Any})
    local f = a[1]
    f isa PBuiltin && return builtin(f.code, a)
    f isa PIntrinsic && return intrinsic(f.code, a)
    local c = s.last
    c !== nothing && s.world == WORLD[] && same_call(c.types, a) && return enter_cached(c, a)
    c = dispatch(a)
    s.last = c; s.world = WORLD[]
    return enter_cached(c, a)
end
"The methods of a call of anything (`(f::F)(x) where F`), which no one type's name leads to."
const OPEN_METHODS = Any[]
methods_of(n::PName)::Union{Nothing,Vector{Any}} = (local ms = n.methods; ms isa Lazy ? (n.methods = fill_methods(ms, n)) : ms)
constructors_of(n::PName)::Union{Nothing,Vector{Any}} = (local ms = n.constructors; ms isa Lazy ? (n.constructors = fill_methods(ms, n)) : ms)

call(a::Vector{Any}) = finish(enter(a))
function enter(a::Vector{Any})
    local f = a[1]
    f isa PBuiltin && return builtin(f.code, a)
    f isa PIntrinsic && return intrinsic(f.code, a)
    return enter_cached(dispatch(a), a)
end
"""Run a call and add to its count what it did itself: one, and the turns of its loops. What has done enough is compiled, as a browser does with
JavaScript (V8's interrupt budget); most of what a program at a prompt calls never does, and compiling costs more than running it."""
function enter_counted(c::Cached, a::Vector{Any})
    local x = enter_method(c.method, a, c.sparams)
    x isa Frame ? (x.counted = c) : (c.runs += 1)
    return x
end
"Whether a method of the program itself has a loop: it is compiled before it runs, for it may never return to be compiled later."
function has_own_loop(m::PMethod)::Bool
    local at = m.mod
    while at !== ROOT.Main; at !== ROOT.Base && at !== ROOT.Core && at.parent isa PModule && at.parent !== at || return false; at = at.parent::PModule; end
    m.generator === nothing || return false
    for (i, o) in enumerate(code_of_method(m).ops); (o.code == O_GOTO || o.code == O_IFNOT) && o.a <= i && return true; end
    return false
end
function enter_cached(c::Cached, a::Vector{Any})
    local s = c.spec
    if s === nothing && COMPILE_AT[] > 0 && !COMPILING[]
        c.runs >= COMPILE_AT[] || TAGGED[] > 0 && c.runs >= 0 || c.runs == 0 && has_own_loop(c.method) || return enter_counted(c, a)
        s = compile_call!(c)
        c.runs = typemin(Int) >> 1                           # (asked once)
    end
    s === nothing || return enter_code(c.method, spec_code(s), a, c.sparams, true)
    return enter_method(c.method, a, c.sparams)
end
@each_count 0 6 call(@nospecialize(f), xs...) = call(Any[f, xs...])

arg_id(@nospecialize(x))::UInt = ptype(x) ? mix(hash_type(x), UInt(1)) : x isa PObj ? x.type.id : (type_of(x)::PData).id
function dispatch(a::Vector{Any})::Cached
    local h = UInt(length(a))
    for x in a; h = mix(arg_id(x), h); end
    local bucket = get(CALLS, h, nothing)
    if bucket !== nothing
        for c in bucket
            same_call(c.types, a) && return c
        end
    end
    COUNTS[1] += 1
    local ts = Any[call_type(x) for x in a]
    local found = find_method(ts)
    found === nothing && err(:MethodError, a[1], PTuple(a[2:end]), now())
    local c = Cached(ts, found.method, found.sparams, find_spec(found.method, ts), 0)
    push!(get!(() -> Cached[], CALLS, h), c)
    return c
end

"Whether a callee known only by this type could be one of any number of functions, which no lists by name hold."
function any_callee(@nospecialize(ft))::Bool
    ft isa PAll && (ft = unwrap_all(ft))
    ft isa PVar && return any_callee(ft.ub)
    ft isa PUnion && return any_callee(ft.a) || any_callee(ft.b)
    ft isa PTypeOf && return unwrap_all(ft.T) isa PVar
    return ft isa PData && (ft === NAMES.any || filled(ft.name).abstract || is_kind(ft))
end
"The lists of methods a call of a function of this type could mean."
function candidates(@nospecialize(ft))::Vector{Vector{Any}}
    local out = Vector{Any}[]
    ft isa PAll && (ft = unwrap_all(ft))                        # (types only the compiler asks about)
    ft isa PVar && (ft = ft.ub)
    ft isa PUnion && return append!(candidates(ft.a), candidates(ft.b))
    if ft isa PTypeOf
        local b = unwrap_all(ft.T)
        b isa PVar && (b = unwrap_all(b.ub))
        b isa PData && add_list!(out, constructors_of(b.name))
        local k = kind_of(ft.T)
        while k isa PData && k !== NAMES.any; add_list!(out, methods_of(k.name)); k = super_of(k); end
    else
        local d = ft
        while d isa PData && d !== NAMES.any
            add_list!(out, methods_of(d.name))
            d = super_of(d)
        end
    end
    push!(out, OPEN_METHODS)
    return out
end
add_list!(out::Vector{Vector{Any}}, ms::Union{Nothing,Vector{Any}})::Nothing = (ms === nothing || push!(out, ms); nothing)
"Whether an argument of type `t` can be of the declared `p`, by names alone: false only where it cannot."
function may_match(@nospecialize(t), @nospecialize(p))::Bool
    p === NAMES.any && return true
    p isa PAll && (p = unwrap_all(p))
    p isa PVar && return p.ub === NAMES.any || may_match(t, p.ub)
    p isa PUnion && return may_match(t, p.a) || may_match(t, p.b)
    t isa PData || return true
    p isa PData || return p isa PTypeOf ? is_kind(t) || is_any_type(t) : true
    local up = t
    while up !== NAMES.any
        up.name === p.name && return true
        local s = super_of(up)
        s isa PData || return true
        up = s
    end
    return false
end
function may_match(ts::Vector{Any}, m::PMethod)::Bool
    local ps = (unwrap_all(m.sig)::PData).params
    local n = length(ps)
    local open = n > 0 && ps[n] isa PVararg
    (open ? length(ts) >= n - 1 : length(ts) == n) || return false
    for i in eachindex(ts)
        may_match(ts[i], i < n || !open ? ps[i] : (ps[n]::PVararg).T) || return false
    end
    return true
end
"A method, and what its static parameters are."
struct Found; method::PMethod; sparams::Vector{Any}; end
# A method table of a package's own (`Base.Experimental.@MethodTable`): an object that holds its methods, which only who asks for it by name is told of, as a
# compiler for GPUs does for what replaces Base's functions there.
own_table(@nospecialize(x))::Union{Nothing,PObj} = x isa PObj && x.type.name.name === :MethodTable && x.f[F_OWN] isa PSvec ? x : nothing
const F_OWN = 6                                               # (`contributors`, which only the C runtime reads)
function method_lists(@nospecialize(f), @nospecialize(table))::Vector{Vector{Any}}
    local own = own_table(table)
    own === nothing && return candidates(f)
    local ms = (own.f[F_OWN]::PSvec).v
    for m in ms; (m::PMethod).external = own; end             # (a table read from a package's file has its methods tell of it as they are first asked for)
    return Vector{Any}[ms]
end
function add_method!(m::PMethod, table::PObj)::PMethod
    m.external = table
    local ms = (table.f[F_OWN]::PSvec).v
    WORLD[] += 1
    # what Julia's own functions walk (`length` of a table): an entry for each definition, the newest first (typemap.c `jl_typemap_alloc`)
    table.f[1] = PObj(global_value(ROOT.Core, :TypeMapEntry)::PData, Any[table.f[1], m.sig, nothing, PSvec(Any[]), now(), typemax(UInt64), m, false, false, is_va(m)])
    for i in eachindex(ms); same_type((ms[i]::PMethod).sig, m.sig) && return ms[i] = m; end
    push!(ms, m)
    return m
end
is_va(m::PMethod)::Bool = (local ps = (unwrap_all(m.sig)::PData).params; !isempty(ps) && last(ps) isa PVararg)
find_method(ts::Vector{Any})::Union{Nothing,Found} = find_method(ts, nothing)
function find_method(ts::Vector{Any}, @nospecialize(table))::Union{Nothing,Found}
    local tt = tuple_type(copy(ts))
    local best::Union{Nothing,Found} = nothing; local rivals = PMethod[]
    for ms in method_lists(ts[1], table), m_ in ms
        local m = m_::PMethod
        may_match(ts, m) || continue
        local ok, e = subtype_env(tt, m.sig)
        ok || continue
        if best === nothing
            best = Found(m, e)
        elseif more_specific(m.sig, best.method.sig)
            push!(rivals, best.method)
            best = Found(m, e)
        else
            push!(rivals, m)
        end
    end
    best === nothing && return nothing
    for r in rivals
        more_specific(best.method.sig, r.sig) || return nothing          # ambiguous
    end
    return best
end

function enter_method(m::PMethod, a::Vector{Any}, sparams::Vector{Any})
    return enter_code(m, m.generator === nothing ? code_of_method(m) : generated_code(m, a, sparams), a, sparams)
end
"Run code on a call's arguments. Optimized code has no variables but these (`optimized`)."
function enter_code(m::PMethod, code::PCode, a::Vector{Any}, sparams::Vector{Any}, optimized::Bool = false)
    code.fast < 0 && (isempty(WHOLE_OF) ? (return run_ahead(-code.fast, consts_of(code), sparams, a)) : NESTED[] < MOST_NESTED[] && return run_whole(-code.fast, m, a))
    return new_frame(m, code, a, sparams, optimized)
end
function new_frame(m::PMethod, code::PCode, a::Vector{Any}, sparams::Vector{Any}, optimized::Bool)
    local as_given = !m.isva && (optimized || code.nslots == length(a))
    local slots = as_given ? a : Vector{Any}(undef, optimized ? m.nargs : code.nslots)
    as_given || optimized || fill!(slots, UNDEF)
    if as_given
    elseif m.isva
        for i in 1:m.nargs-1; slots[i] = a[i]; end
        slots[m.nargs] = PTuple(a[m.nargs:end])
    else
        for i in eachindex(a); slots[i] = a[i]; end
    end
    COUNTS[2] += 1
    COUNTS[4] > 0 && COUNTS[2] > COUNTS[4] && throw(InterruptException())
    local fr = Frame(code, slots, Vector{Any}(undef, length(code.ops)), sparams, m, 0, 0)
    length(STACK) < MOST_FRAMES || err(:StackOverflowError)
    push!(STACK, fr)
    code.fast > 0 && NESTED[] < MOST_NESTED[] || return fr
    NESTED[] += 1
    local out = run_fast(fr)
    NESTED[] -= 1
    pop!(STACK)
    return out
end
function code_of_method(m::PMethod)::PCode
    local c = m.code
    c isa PCode && return c
    return m.code = fill_code(c::Lazy, m)::PCode
end
const EXPANDING = Ref(false)
"Who has the expansions of the generated functions that lowering itself calls: the image, or the session that builds one."
abstract type Expander end
struct InImage <: Expander end
ready_expansion(::InImage, ::PMethod, ::Vector{Any}, ::Vector{Any}) = nothing
const EXPAND = Ref{Expander}(InImage())
"What a generated function's generator gives for these argument types (`jl_code_for_staged`)."
function generated_code(m::PMethod, a::Vector{Any}, sparams::Vector{Any})::PCode
    local h = UInt(length(a))
    for x in a; h = mix(arg_id(x), h); end
    return generated_as(m, h, Any[call_type(x) for x in a], sparams)
end
"The same for the types of a call."
function generated_for(m::PMethod, ts::Vector{Any}, sparams::Vector{Any})::PCode
    local h = UInt(length(ts))
    for t in ts; h = mix(t isa PTypeOf ? arg_id(t.T) : t === KINDS.TypeofBottom ? arg_id(BOTTOM) : t isa PData ? t.id : mix(hash_type(t), UInt(23)), h); end
    return generated_as(m, h, ts, sparams)
end
function generated_as(m::PMethod, h::UInt, ts::Vector{Any}, sparams::Vector{Any})::PCode
    local had = get(m.expanded, h, nothing)
    if had !== nothing
        had isa Lazy && (had = m.expanded[h] = fill_code(had, m))
        return had::PCode
    end
    local given = m.isva ? push!(ts[1:m.nargs-1], PTuple(ts[m.nargs:end])) : ts
    # what lowering itself calls is in the image, as native Julia's system image holds it: to lower it would ask for itself. So is
    # what else the programs called that the image was trained on.
    if EXPANDING[] || !(EXPAND[] isa InImage)
        local ready = ready_expansion(EXPAND[], m, ts, sparams)
        ready === nothing || return m.expanded[h] = ready
    end
    local outer = EXPANDING[]
    EXPANDING[] = true
    local out = try
        in_world(false, append!(append!(Any[m.generator, now(), m], sparams), given))
    finally
        EXPANDING[] = outer
    end
    out isa PObj && out.type === T_.Expr && (out = lower_generated(m, out))
    local info = out::PObj
    local code = compile_code(resolve_calls!(array_elems(info.f[1]::PObj), m.mod, m.sig), symbols(array_elems(info.f[5]::PObj)))
    m.expanded[h] = code
    return code
end
lower_generated(m::PMethod, e::PObj) = err(:ErrorException, string("the generator of ", m.name, " gave an expression that is not lowered"))

function add_method!(m::PMethod)::PMethod
    isempty(RECORDINGS) || RESTORING[] || push!(last(RECORDINGS).methods, m)
    push!(ADDED, m)
    local f = (unwrap_all(m.sig)::PData).params[1]
    f = unwrap_all(f)
    drop_specs!(f, m.sig)
    local list = if f isa PData
        local had = methods_of(f.name)
        had === nothing ? (f.name.methods = Any[]) : had
    elseif f isa PTypeOf && unwrap_all(f.T) isa PData
        local n = (unwrap_all(f.T)::PData).name
        local had = constructors_of(n)
        had === nothing ? (n.constructors = Any[]) : had
    else
        OPEN_METHODS
    end
    for i in eachindex(list)
        same_type((list[i]::PMethod).sig, m.sig) || continue
        list[i] = m
        forget_calls!()
        return m
    end
    push!(list, m)
    forget_calls!()
    return m
end
