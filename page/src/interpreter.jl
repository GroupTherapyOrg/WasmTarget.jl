# The interpreter (julia/src/interpreter.c eval_body and eval_value) and the choice of a method (julia/src/gf.c). Lowered code is first
# turned into records with a number for each kind of statement, its names resolved to their bindings.

const O_CONST, O_SLOT, O_SSA, O_GLOBAL, O_CALL, O_NEW, O_SPLATNEW, O_SPARAM, O_DEFINED, O_COPYAST, O_EXC, O_FOREIGN, O_TUPLE, O_ASSIGN, O_GOTO, O_IFNOT, O_RETURN, O_ENTER,
    O_LEAVE, O_POPEXC, O_LATEST, O_NEWVAR, O_REFUSED, O_UNDEFCHECK, O_SPDEFINED, O_CFUNCTION, O_INVOKE, O_FOREIGNGLOBAL, O_PHI, O_PHIC, O_UPSILON, O_PI = 1:32
const NO_OPS = Op[]
op(c::Int; a::Int = 0, b::Int = 0, @nospecialize(x = nothing), args::Vector{Op} = NO_OPS) = Op(c, a, b, x, args)
const NOTHING_OP = op(O_CONST)

"The elements of a `Vector` of the page."
function array_elems(x::PObj)::Vector{Any}
    local r = x.f[1]::PRef
    local n = (x.f[2]::PTuple).v[1]::Int
    return Any[mem_get(r.mem, r.at + i) for i in 0:n-1]
end
function new_vector(T::PData, xs::Vector{Any})::PObj       # T an Array type
    local m = new_mem(make_type(T_.Memory, Any[:not_atomic, T.params[1], T_.CPU]), length(xs))
    for i in eachindex(xs); mem_set!(m, i - 1, xs[i]); end
    return PObj(T, Any[ref_to(m), PTuple(Any[length(xs)])])
end
ref_to(m::PMem)::PRef = (local r = m.ref; r === nothing ? (m.ref = PRef(make_type(T_.MemoryRef, m.type.params), m, 0)) : r)::PRef

"The types of the C calls in new code, worked out as the method is defined (method.c resolve_definition_effects)."
function resolve_calls!(code::Vector{Any}, @nospecialize(sig))::Vector{Any}
    local vars = Any[]
    while sig isa PAll; push!(vars, sig.var); sig = sig.body; end
    local fr = nothing
    for s in code
        s isa PObj && s.type === T_.Expr && s.f[1] === :(=) && (s = array_elems(s.f[2]::PObj)[2])
        s isa PObj && s.type === T_.Expr && s.f[1] === :foreigncall || continue
        local xs = s.f[2]::PObj
        for i in 2:3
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
struct Body <: Lazy; code::Vector{Any}; names::Vector{Symbol}; end
fill_code(b::Body, ::PMethod)::PCode = compile_code(b.code, b.names)
function compile_code(code::Vector{Any}, names::Vector{Symbol})::PCode
    local ops = Op[statement(s) for s in code]
    for (i, s) in pairs(code)                                # each store for a handler names the place it stores to
        s isa PObj && s.type === T_.PhiCNode || continue
        for u in array_elems(s.f[1]::PObj); local at = (u::PObj).f[1]::Int; ops[at] = op(O_UPSILON; a = i, args = ops[at].args); end
    end
    return PCode(ops, length(names), names)
end
count_objects(xs::Vector{Any})::Int = (local n = 0; for x in xs; x isa PObj && (n += 1); end; n)
function statement(@nospecialize(s))::Op
    if s isa PObj
        local t = s.type
        t === T_.GotoNode && return op(O_GOTO; a = s.f[1]::Int)
        t === T_.GotoIfNot && return op(O_IFNOT; a = s.f[2]::Int, args = Op[operand(s.f[1])])
        t === T_.ReturnNode && return s.f[1] isa Undef ? op(O_REFUSED; x = "unreachable code was reached") : op(O_RETURN; args = Op[operand(s.f[1])])
        t === T_.EnterNode && return op(O_ENTER; a = s.f[1]::Int, args = s.f[2] isa Undef ? NO_OPS : Op[operand(s.f[2])])
        t === T_.NewvarNode && return op(O_NEWVAR; a = (s.f[1]::PObj).f[1]::Int)
        t === T_.LineNumberNode && return NOTHING_OP
        t === T_.PhiNode && return op(O_PHI; args = phi_values(array_elems(s.f[1]::PObj), array_elems(s.f[2]::PObj)))
        t === T_.PhiCNode && return op(O_PHIC)
        t === T_.UpsilonNode && return op(O_UPSILON; args = s.f[1] isa Undef ? NO_OPS : Op[operand(s.f[1])])
        if t === T_.Expr
            local h = s.f[1]::Symbol
            if h === :(=)
                local a = array_elems(s.f[2]::PObj)
                if (a[1]::PObj).type === T_.BindingPartition          # a global is written: optimized code has no other names
                    local b = binding_of(a[1]::PObj)
                    return op(O_CALL; x = Site(), args = Op[op(O_CONST; x = global_value(ROOT.Core, :setglobal!)), op(O_CONST; x = b.mod), op(O_CONST; x = b.name), operand(a[2])])
                end
                return op(O_ASSIGN; a = (a[1]::PObj).f[1]::Int, args = Op[operand(a[2])])
            elseif h === :leave
                return op(O_LEAVE; a = count_objects(array_elems(s.f[2]::PObj)), args = Op[operand(x) for x in array_elems(s.f[2]::PObj)])
            elseif h === :pop_exception
                return op(O_POPEXC; args = Op[operand(x) for x in array_elems(s.f[2]::PObj)])
            elseif h === :latestworld
                return op(O_CONST; b = 1, x = s)
            end
        end
    end
    return operand(s)
end
function operand(@nospecialize(s))::Op
    s isa PObj || return op(O_CONST; x = s)
    local t = s.type
    t === T_.SSAValue && return op(O_SSA; a = s.f[1]::Int)
    (t === T_.SlotNumber || t === T_.Argument) && return op(O_SLOT; a = s.f[1]::Int, b = t === T_.Argument ? 1 : 0)
    t === T_.QuoteNode && return op(O_CONST; x = s.f[1])
    t === T_.GlobalRef && return op(O_GLOBAL; x = binding(s.f[1]::PModule, s.f[2]::Symbol))
    t === T_.PiNode && return operand(s.f[1])
    t === T_.BindingPartition && return op(O_GLOBAL; x = binding_of(s))
    t === T_.Expr || return op(O_CONST; x = s)
    local h = s.f[1]::Symbol
    local a = array_elems(s.f[2]::PObj)
    h === :call && (a = by_name(a))
    h === :call && return op(O_CALL; x = Site(), args = Op[operand(x) for x in a])
    h === :invoke && a[1] isa PObj && return op(O_INVOKE; x = spec_of(instance_in(a[1]::PObj)), args = Op[operand(x) for x in a[2:end]])
    h === :invoke && return a[1] isa PSpec ? op(O_INVOKE; x = a[1], args = Op[operand(x) for x in a[2:end]]) : op(O_CALL; x = Site(), args = Op[operand(x) for x in a[2:end]])
    h === :invoke_modify && return op(O_CALL; x = Site(), args = Op[operand(x) for x in a[2:end]])
    h === :new && return op(O_NEW; args = Op[operand(x) for x in a])
    h === :static_parameter && return op(O_SPARAM; a = a[1]::Int)
    h === :boundscheck && return op(O_CONST; a = 1, b = isempty(a) ? 0 : 2, x = isempty(a) ? true : a[1])
    h === :isdefined && return (a[1]::PObj).type === T_.Expr ? op(O_SPDEFINED; a = array_elems((a[1]::PObj).f[2]::PObj)[1]::Int) : op(O_DEFINED; a = (a[1]::PObj).f[1]::Int)
    h === :the_exception && return op(O_EXC)
    h === :copyast && return op(O_COPYAST; args = Op[operand(a[1])])
    h === :splatnew && return op(O_SPLATNEW; args = Op[operand(x) for x in a])
    h === :foreigncall && return foreign_op(a)
    h === :foreignglobal && return (local f = foreign_op(Any[a[1], T_.PtrNothing, PSvec(Any[]), 0, nothing]); f.code == O_FOREIGN ? op(O_FOREIGNGLOBAL; x = f.x) : f)
    if h === :cfunction                                      # its pointer points to the function itself
        local f = a[2]
        while f isa PObj && f.type === T_.QuoteNode; f = f.f[1]; end
        return f isa Symbol ? op(O_CFUNCTION; b = 1, x = f, args = Op[op(O_CONST; x = s)]) : op(O_CFUNCTION; args = Op[operand(a[2]), op(O_CONST; x = s)])
    end
    h === :tuple && return op(O_TUPLE; args = Op[operand(x) for x in a])
    h === :throw_undef_if_not && return op(O_UNDEFCHECK; x = a[1], args = Op[operand(a[2])])
    (h === :meta || h === :inbounds || h === :loopinfo || h === :gc_preserve_begin || h === :gc_preserve_end || h === :coverageeffect || h === :aliasscope ||
        h === :popaliasscope || h === :inline || h === :noinline || h === :latestworld) && return op(O_CONST; b = 1, x = s)
    return op(O_REFUSED; x = string("a page cannot run a `", h, "` expression"), args = Op[op(O_CONST; x = s)])
end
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
    name isa Symbol || return op(O_REFUSED; x = "a page cannot call a C function through a pointer", args = Op[op(O_CONST; x = make_expr(:foreigncall, a))])
    return op(O_FOREIGN; x = PSvec(Any[name, target, a[3], a[4], a[5]]), args = Op[op(O_CONST; x = a[2]); Op[operand(x) for x in a[6:5+n]]])
end

mutable struct Frame
    const code::PCode
    const slots::Vector{Any}
    const ssa::Vector{Any}
    const sparams::Vector{Any}
    const method::Any
    leaving::Int
    next::Int
end
"The exceptions being handled (`jl_excstack_t`)."
const EXCEPTIONS = Any[]
const SCOPE = Ref{Any}(nothing)
const TASK = Ref{Any}(nothing)                              # the task that runs, once a program asks
const COUNTS = zeros(Int, 4)

function value(o::Op, fr::Frame)
    local c = o.code
    if c == O_SSA
        return fr.ssa[o.a]
    elseif c == O_SLOT
        local v = fr.slots[o.a]
        v isa Undef && err(:UndefVarError, fr.code.names[o.a], NOW, :local)
        return v
    elseif c == O_CONST
        return o.x
    elseif c == O_GLOBAL
        local b = o.x::PBinding
        local v = b.kind == CONST ? b.value : binding_value(b)
        v isa Undef && undef_var(b)
        return v
    elseif c == O_CALL
        return call_at(o.x::Site, values_of(o.args, fr))
    elseif c == O_INVOKE
        return run_spec(o.x::PSpec, values_of(o.args, fr))
    elseif c == O_NEW
        local a = values_of(o.args, fr)
        return new_object(popfirst!(a), a)
    elseif c == O_SPARAM
        local v = fr.sparams[o.a]
        v isa PVar && err(:UndefVarError, v.name, NOW, :static_parameter)
        return v
    elseif c == O_DEFINED
        return !(fr.slots[o.a] isa Undef)
    elseif c == O_SPDEFINED
        return !(fr.sparams[o.a] isa PVar)
    elseif c == O_EXC
        return last(EXCEPTIONS)
    elseif c == O_COPYAST
        return copy_ast(value(o.args[1], fr))
    elseif c == O_FOREIGN
        return foreign((o.x::PSvec).v[1]::Symbol, values_of(o.args, fr), fr)
    elseif c == O_TUPLE
        return PTuple(values_of(o.args, fr))
    elseif c == O_SPLATNEW
        local a = values_of(o.args, fr)
        return new_object(a[1], copy((a[2]::PTuple).v))
    elseif c == O_UNDEFCHECK
        value(o.args[1], fr)::Bool || (o.x === Symbol("##getfield##") ? err(:UndefRefError) : err(:UndefVarError, o.x, NOW, :local))
        return nothing
    end
    c == O_CFUNCTION && return PPtr(T_.PtrNothing, o.b == 1 ? global_value((fr.method::PMethod).mod, o.x::Symbol) : value(o.args[1], fr), 0)
    c == O_FOREIGNGLOBAL && return foreign_global((o.x::PSvec).v[1]::Symbol)
    err(:ErrorException, o.x isa String ? o.x : "a page cannot run this statement")
end
function values_of(args::Vector{Op}, fr::Frame)::Vector{Any}
    local out = Vector{Any}(undef, length(args))
    for i in eachindex(args); out[i] = value(args[i], fr); end
    return out
end

function run(fr::Frame, ip::Int)
    local ops = fr.code.ops
    while true
        local o = ops[ip]
        local c = o.code
        if c < O_ASSIGN
            fr.ssa[ip] = value(o, fr)
            ip += 1
        elseif c == O_ASSIGN
            local v = value(o.args[1], fr)
            fr.slots[o.a] = v
            fr.ssa[ip] = v
            ip += 1
        elseif c == O_GOTO
            ip = ops[o.a].code == O_PHI ? take_phis!(fr, ip, o.a) : o.a
        elseif c == O_IFNOT
            local v = value(o.args[1], fr)
            v isa Bool || type_error(:if, T_.prims[1], v)
            ip = v ? ip + 1 : ops[o.a].code == O_PHI ? take_phis!(fr, ip, o.a) : o.a
        elseif c == O_RETURN
            return value(o.args[1], fr)
        elseif c == O_ENTER
            fr.ssa[ip] = length(EXCEPTIONS)
            local scope = SCOPE[]
            isempty(o.args) || (SCOPE[] = value(o.args[1], fr))
            local caught, depth = false, length(STACK)
            local thrown = nothing
            try
                run(fr, ip + 1)
            catch e
                caught = true
                DEBUG[] && (e isa PageThrow && !isempty(EXCEPTIONS) && last(EXCEPTIONS) === e.value || push!(PLACES, copy(WHERE[])))
                thrown = e isa PageThrow ? e.value : host_error(e)
            end
            SCOPE[] = scope
            if caught
                resize!(STACK, depth)
                fr.leaving = 0
                push!(EXCEPTIONS, thrown)
                o.a == 0 && throw(PageThrow(thrown))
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
const PLACES = Vector{PMethod}[]                            # where each caught exception was thrown, while testing

copy_ast(@nospecialize(x)) = !(x isa PObj) ? x : x.type === T_.Expr ? PObj(x.type, Any[x.f[1], new_vector((x.f[2]::PObj).type, Any[copy_ast(y) for y in array_elems(x.f[2])])]) :
    x

# ---- calls ----------------------------------------------------------------------------------------------------------------------

"What a call in the code last meant: most mean the same each time (an inline cache, as V8 and Smalltalk have)."
mutable struct Cached; const types::Vector{Any}; const method::PMethod; const sparams::Vector{Any}; spec::Union{Nothing,PSpec}; runs::Int; end
const CALLS = Dict{UInt,Vector{Cached}}()
mutable struct Site; last::Union{Nothing,Cached}; world::Int; end
Site() = Site(nothing, 0)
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
function call_at(s::Site, a::Vector{Any})
    local f = a[1]
    f isa PBuiltin && return builtin(f.code, a)
    f isa PIntrinsic && return intrinsic(f.code, a)
    local c = s.last
    c !== nothing && s.world == WORLD[] && same_call(c.types, a) && return run_cached(c, a)
    c = dispatch(a)
    s.last = c; s.world = WORLD[]
    return run_cached(c, a)
end
"The methods of a call of anything (`(f::F)(x) where F`), which no one type's name leads to."
const OPEN_METHODS = Any[]
methods_of(n::PName)::Union{Nothing,Vector{Any}} = (local ms = n.methods; ms isa Lazy ? (n.methods = fill_methods(ms, n)) : ms)
constructors_of(n::PName)::Union{Nothing,Vector{Any}} = (local ms = n.constructors; ms isa Lazy ? (n.constructors = fill_methods(ms, n)) : ms)

function call(a::Vector{Any})
    local f = a[1]
    f isa PBuiltin && return builtin(f.code, a)
    f isa PIntrinsic && return intrinsic(f.code, a)
    return run_cached(dispatch(a), a)
end
function run_cached(c::Cached, a::Vector{Any})
    local s = c.spec
    if s === nothing && COMPILE_AT[] > 0
        c.runs += 1
        c.runs == COMPILE_AT[] && (s = compile_call!(c))
    end
    s === nothing || return run_code(c.method, spec_code(s), a, c.sparams)
    return run_method(c.method, a, c.sparams)
end
call(@nospecialize(f), @nospecialize(xs...)) = call(Any[f, xs...])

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
    found === nothing && err(:MethodError, a[1], PTuple(a[2:end]), NOW)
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
        k isa PData && add_list!(out, methods_of(k.name))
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
    p isa PData || return p isa PTypeOf ? is_kind(t) : true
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
function find_method(ts::Vector{Any})::Union{Nothing,Found}
    local tt = tuple_type(copy(ts))
    local best::Union{Nothing,Found} = nothing; local rivals = PMethod[]
    for ms in candidates(ts[1]), m_ in ms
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

function run_method(m::PMethod, a::Vector{Any}, sparams::Vector{Any})
    return run_code(m, m.generator === nothing ? code_of_method(m) : generated_code(m, a, sparams), a, sparams)
end
function run_code(m::PMethod, code::PCode, a::Vector{Any}, sparams::Vector{Any})
    local slots = Vector{Any}(undef, code.nslots)
    fill!(slots, UNDEF)
    if m.isva
        for i in 1:m.nargs-1; slots[i] = a[i]; end
        slots[m.nargs] = PTuple(a[m.nargs:end])
    else
        for i in eachindex(a); slots[i] = a[i]; end
    end
    COUNTS[2] += 1
    COUNTS[4] > 0 && COUNTS[2] > COUNTS[4] && throw(InterruptException())
    push!(STACK, m)
    local depth = length(STACK)
    local out = run(Frame(code, slots, Vector{Any}(undef, length(code.ops)), sparams, m, 0, 0), 1)
    resize!(STACK, depth - 1)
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
    for t in ts; h = mix(t isa PTypeOf ? arg_id(t.T) : t === KINDS.TypeofBottom ? arg_id(BOTTOM) : (t::PData).id, h); end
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
        call(append!(append!(Any[m.generator, NOW, m], sparams), given))
    finally
        EXPANDING[] = outer
    end
    out isa PObj && out.type === T_.Expr && (out = lower_generated(m, out))
    local info = out::PObj
    local code = compile_code(resolve_calls!(array_elems(info.f[1]::PObj), m.sig), symbols(array_elems(info.f[5]::PObj)))
    m.expanded[h] = code
    return code
end
lower_generated(m::PMethod, e::PObj) = err(:ErrorException, string("the generator of ", m.name, " gave an expression that is not lowered"))

function add_method!(m::PMethod)::PMethod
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
