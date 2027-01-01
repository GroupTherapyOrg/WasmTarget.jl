# Writes the whole functions of an image (src/whole.jl): `julia +rc build/whole.jl <image> <out.wasm> [folder of sources]`. It runs the image's training
# programs, and reads the files of a few packages from the folder that build/sources.jl writes, by the
# interpreter, and makes a function of the optimized code of every method that ran: one pass over the statements, by emit.jl's treatment of numbers
# and of control, each other value in a local of type `anyref`. wasm-opt does the rest, and build/weigh.jl after it.
include("../src/kernel.jl")
const OBJ = 0x6e                                             # anyref
const WNAMES = Dict{Symbol,Int}(h[1] => i - 1 for (i, h) in enumerate(WHOLE_HELPERS))
valtype(T) = T === Int32 ? I32 : T === Int64 ? I64 : T === Float32 ? F32 : T === Float64 ? F64 : OBJ
"What one function is written by: its number, the kind of its result (0 for an object), what each spec's function is called with."
mutable struct Whole
    const number::Int
    const gives::Int
    const at::Int                                            # the local with the number of the statement that runs
    const called::Dict{PSpec,Tuple{Int,Vector{Int}}}
    const spec::PSpec
end
const N_HELP = length(WHOLE_HELPERS)
const WEIGHT_MARK = 0x35000000                               # a function's weight, of those on the browser's stack (`MOST` of src/fast.mjs), is this and its number until build/weigh.jl knows it

struct Refuse <: Exception; why::String; end
refuse(why...) = throw(Refuse(string(why...)))
ask_page!(e::Emitter, n::Symbol)::Nothing = index!(e, 0x10, WNAMES[n])
object_at!(e::Emitter, n::Int)::Nothing = (index!(e, 0x41, 0); pop!(e.out); signed!(e.out, WBASE[] + n); index!(e, 0x25, 0))
const WBASE = Ref(0)
"A number on the stack as an object, and an object as a number."
function box!(e::Emitter, k::Int, push::Function)::Nothing
    is_integer(k) && i32!(e, k)
    push()
    return ask_page!(e, HELD[k] == I32 ? :whole_box_i32 : HELD[k] == I64 ? :whole_box_i64 : HELD[k] == F32 ? :whole_box_f32 : :whole_box_f64)
end
unbox!(e::Emitter, k::Int)::Nothing = ask_page!(e, HELD[k] == I32 ? :whole_i32 : HELD[k] == I64 ? :whole_i64 : HELD[k] == F32 ? :whole_f32 : :whole_f64)
"`nothing` is wasm's null, as every object that may be `nothing` is a nullable reference (WasmTarget's choice, and dart2wasm's)."
is_nothing(o::Op)::Bool = o.code == O_CONST && o.a <= 0 && o.x === nothing || o.code == O_GLOBAL && settled(o.x::PBinding) && global_of(o.x::PBinding) === nothing
null!(e::Emitter)::Nothing = (byte!(e, 0xd0); byte!(e, 0x71))
"A value as an object."
function object!(e::Emitter, o::Op)::Nothing
    local k = kind_of(e, o)
    k > 0 && return box!(e, k, () -> number!(e, o))
    o.code == O_SSA && (isempty(e.parts[o.a]) || refuse("parts as one"); return index!(e, 0x20, e.places[o.a]))
    o.code == O_SLOT && return index!(e, 0x20, e.slot_places[o.a])
    if o.code == O_CONST || o.code == O_GLOBAL
        is_nothing(o) && return null!(e)
        o.a < 0 || refuse("a constant of no place")
        object_at!(e, -o.a)
        o.code == O_GLOBAL && !settled(o.x::PBinding) && ask_page!(e, :whole_global)
        return nothing
    end
    o.code == O_REFUSED && return (byte!(e, 0xd0); byte!(e, 0x71))   # (a merge's value that nobody reads)
    refuse("an operand ", o.code)
end
"A value as its user wants it: of kind `k`, or as an object where that is 0."
function give!(e::Emitter, o::Op, k::Int)::Nothing
    k == 0 && return object!(e, o)
    kind_of(e, o) == k && return number!(e, o)
    object!(e, o)
    return unbox!(e, k)
end
"The type of a value as far as inference said, with nothing more than a type in it."
function plain_type(e::Emitter, o::Op)
    o.code == O_CONST && return o.a == 1 ? T_.prims[1] : call_type(o.x)
    o.code == O_GLOBAL && return settled(o.x::PBinding) ? call_type(global_of(o.x)) : NAMES.any
    return plain_type(type_at(e, o))
end
function plain_type(@nospecialize(t))
    t = wide(t)
    t isa PObj && t.type.name.name === :Const && return call_type(t.f[1])
    return ptype(t) && !(t isa PAll && false) ? t : NAMES.any
end
fits(e::Emitter, o::Op, @nospecialize(T))::Bool = T === NAMES.any || (local t = plain_type(e, o); t === T || subtype(t, T))

"What inference says of each argument of a method for these types, the last a tuple's where it takes any number."
function argument_types(s::PSpec)::Vector{Any}
    local m = s.method::PMethod
    return Any[t === nothing ? NAMES.any : t for t in arguments(m, s.types::PData)]
end
kinds_given(s::PSpec)::Vector{Int} = Int[local_kind(t) for t in argument_types(s)]
"The kind of a function's result, where every return gives a number of it; else 0."
function kind_returned(ops::Vector{Op}, types::Vector{Any}, slots::Vector{Int})::Int
    local r = -1
    for o in ops
        o.code == O_RETURN || continue
        local v = o.args[1]
        local k = v.code == O_SSA ? local_kind(types[v.a]) : v.code == O_SLOT ? slots[v.a] : v.code == O_CONST ? (v.a == 1 ? 1 : local_prim(v.x)) : 0
        r == -1 || r == k || return 0
        r = k
    end
    return max(r, 0)
end

mutable struct Counter; n::Int; end
"The operations with the places of what they need, in the order `give_constants!` gives it."
function noted(o::Op, n::Counter, s::PSpec)::Op
    local a, code, x = o.a, o.code, o.x
    code == O_SPDEFINED && return s.sparams[a] isa PVar ? refuse("a parameter of no value") : Op(O_CONST, 1, o.b, true, NO_OPS)
    if needs(o)
        n.n += 1
        a = -n.n
        if code == O_SPARAM
            x = s.sparams[o.a]
            x isa PVar || x isa PSvec ? refuse("a parameter of no value") : (code = O_CONST)
        end
    end
    return Op(code, a, o.b, x, Op[noted(b, n, s) for b in o.args])
end

"Which statements are kept as a few numbers: sums that say whether they overflowed, and small tuples, where all that reads them reads a part."
function whole_parts!(e::Emitter)::Nothing
    local n = length(e.ops)
    for i in 1:n
        ends_block(e.ops[i].code) && continue
        local ks = split_kinds(e.types[i])
        isempty(ks) || (e.ops[i].code == O_PHI || makes_parts(e, i, ks)) && append!(e.parts[i], ks)
    end
    local again = true
    while again
        again = false
        local bad = BitSet()
        local whole_use(o::Op) = (o.code == O_SSA && push!(bad, o.a); foreach(whole_use, o.args))
        for i in 1:n
            local o = e.ops[i]
            if builtin_of(o) === :getfield && o.args[2].code == O_SSA && o.args[3].code == O_CONST && !isempty(e.parts[o.args[2].a])
                local x = o.args[3].x; local T = wide(e.types[o.args[2].a])::PData
                local at = x isa Int ? x : x isa Symbol && T.name !== NAMES.Tuple ? field_at(T, x) : 0
                1 <= at <= length(e.parts[o.args[2].a]) && e.kinds[i] == e.parts[o.args[2].a][at] || whole_use(o)
            elseif o.code == O_PHI && !isempty(e.parts[i])
                for v in o.args; v.code == O_REFUSED || v.code == O_SSA && e.parts[v.a] == e.parts[i] || push!(bad, i); end
            else
                whole_use(o)
            end
        end
        for i in bad; isempty(e.parts[i]) || (empty!(e.parts[i]); again = true); end
    end
    return nothing
end

"The code of a statement, what it gives left on the stack: the kind of that, 0 for an object, -1 for nothing."
function made!(e::Emitter, i::Int)::Int
    local o = e.ops[i]; local k = e.kinds[i]; local c = o.code
    if c == O_SSA || c == O_SLOT || c == O_CONST || c == O_GLOBAL
        give!(e, o, k)
        return k
    elseif c == O_CALL
        return call!(e, i, o, k)
    elseif c == O_INVOKE
        return invoke!(e, o)
    elseif c == O_NEW
        return make!(e, o)
    elseif c == O_TUPLE
        return tuple!(e, o.args)
    elseif c == O_SPLATNEW
        object!(e, o.args[1]); object!(e, o.args[2]); ask_page!(e, :whole_splatnew)
        return 0
    elseif c == O_COPYAST
        object!(e, o.args[1]); ask_page!(e, :whole_copy)
        return 0
    elseif c == O_FOREIGN
        given!(e, o.args); object_at!(e, -o.a); ask_page!(e, :whole_foreign)
        return 0
    elseif c == O_UNDEFCHECK
        give!(e, o.args[1], 1); byte!(e, 0x45); byte!(e, 0x04); byte!(e, 0x40)
        object_at!(e, -o.a); ask_page!(e, :whole_undefined); byte!(e, 0x0b)
        return -1
    end
    if c == O_FOREIGNGLOBAL
        object_at!(e, -o.a); ask_page!(e, :whole_foreign_global)
        return 0
    elseif c == O_ENTER
        isempty(o.args) ? (i32!(e, 0); append!(e.out, UInt8[0xd0, 0x71])) : (i32!(e, 1); object!(e, o.args[1]))
        ask_page!(e, :whole_enter)
        i32!(e, i); index!(e, 0x21, HANDLER[])
        return 0
    elseif c == O_LEAVE
        o.a == 0 && return -1
        i32!(e, o.a); ask_page!(e, :whole_leave)
        i32!(e, INSIDE[][i]); index!(e, 0x21, HANDLER[])
        return -1
    elseif c == O_EXC
        ask_page!(e, :whole_exception)
        return 0
    elseif c == O_POPEXC
        object!(e, o.args[1]); ask_page!(e, :whole_forget)
        return -1
    elseif c == O_UPSILON
        local k = e.kinds[o.a]
        isempty(o.args) ? (k > 0 ? constant!(e, k, UInt128(0)) : append!(e.out, UInt8[0xd0, 0x71])) : give!(e, o.args[1], k)
        index!(e, 0x21, e.places[o.a])
        return -1
    end
    refuse("a statement ", c)
end
given!(e::Emitter, args::Vector{Op})::Nothing = (for a in args; object!(e, a); ask_page!(e, :whole_arg); end; nothing)
function tuple!(e::Emitter, xs::AbstractVector{Op})::Int
    if 1 <= length(xs) <= 3
        for x in xs; object!(e, x); end
        ask_page!(e, (:whole_tuple1, :whole_tuple2, :whole_tuple3)[length(xs)])
    else
        given!(e, Op[xs...]); ask_page!(e, :whole_tuple)
    end
    return 0
end
"An object made: with no check where inference proved its values are of their fields' types."
function make!(e::Emitter, o::Op)::Int
    local T = o.args[1].code == O_CONST ? o.args[1].x : o.args[1].code == O_GLOBAL && settled(o.args[1].x) ? global_of(o.args[1].x) : nothing
    local xs = o.args[2:end]
    if T isa PData && concrete(T) && T.name !== NAMES.Tuple && T.name !== T_.MemoryRef && T.name.primitive == 0
        local ts = field_types(T)
        if length(xs) == length(ts) > 0 && all(j -> fits(e, xs[j], ts[j]), eachindex(xs))
            object!(e, o.args[1])
            if length(xs) <= 3
                for x in xs; object!(e, x); end
                ask_page!(e, (:whole_made1, :whole_made2, :whole_made3)[length(xs)])
            else
                given!(e, xs); ask_page!(e, :whole_made)
            end
            return 0
        end
    end
    given!(e, xs); object!(e, o.args[1]); ask_page!(e, :whole_new)
    return 0
end
"A settled call: of the callee's own function, or of the interpreter."
function invoke!(e::Emitter, o::Op)::Int
    local s = o.x::PSpec; local w = e.whole::Whole
    local to = get(w.called, s, nothing)
    if to !== nothing
        local k, sig = to; local m = s.method::PMethod; local n = length(sig) - 1
        for j in 1:(m.isva ? n - 1 : n); give!(e, o.args[j], sig[j]); end
        m.isva && tuple!(e, @view o.args[n:end])
        index!(e, 0x10, N_HELP + k)
        return sig[end]
    end
    if 1 <= length(o.args) <= 4
        object_at!(e, -o.a)
        for a in o.args; object!(e, a); end
        ask_page!(e, (:whole_invoke1, :whole_invoke2, :whole_invoke3, :whole_invoke4)[length(o.args)])
    else
        given!(e, o.args); object_at!(e, -o.a); ask_page!(e, :whole_invoke)
    end
    return 0
end
"A call by its method's table, or of a builtin that has nothing of its own here."
function any_call!(e::Emitter, o::Op)::Int
    if length(o.args) <= 4
        object_at!(e, -o.a)
        for a in o.args; object!(e, a); end
        ask_page!(e, (:whole_call1, :whole_call2, :whole_call3, :whole_call4)[length(o.args)])
    else
        given!(e, o.args); object_at!(e, -o.a); ask_page!(e, :whole_call)
    end
    return 0
end
type_named(o::Op) = o.code == O_CONST ? o.x : o.code == O_GLOBAL && settled(o.x::PBinding) ? global_of(o.x::PBinding) : nothing
"Whether the runtime holds values of a type as records of their fields."
function is_record(@nospecialize(T))::Bool
    T isa PData && concrete(T) || return false
    return !(T.name === T_.MemoryRef || T.name === T_.Memory || T.name === T_.Ptr || T.name === NAMES.Tuple || T === T_.String || T === T_.Symbol || T === T_.Module || T === T_.svec ||
        T === KINDS.DataType || T === KINDS.Union || T === KINDS.UnionAll || T.name.primitive > 0 || T.name.name in OWN_KINDS)
end
const OWN_KINDS = (:Method, :TypeName, :TypeVar, :Binding, :Nothing, :TypeEq, :TypeEgal, :TypeofBottom, :TypeofVararg, :IntrinsicFunction, :Builtin, :CodeInstance, :MethodInstance, :Task)
function call!(e::Emitter, i::Int, o::Op, k::Int)::Int
    local f = callee(o.args[1]); local a = o.args; local n = length(a) - 1
    if f isa PIntrinsic
        local before = length(e.out)
        k > 0 && intrinsic!(e, i, f.code, a, k) > 0 && return k
        resize!(e.out, before)
        return any_call!(e, o)
    end
    f isa PBuiltin || return any_call!(e, o)
    local name = f.name
    if name === :(===) && n == 2
        local p = kind_of(e, a[2])
        if p > 0 && p == kind_of(e, a[3])
            for j in 2:3; number!(e, a[j]); is_float(p) && byte!(e, of_two(p, 0xbc, 0xbd)); end
            byte!(e, of_two(p, 0x46, 0x51))
            return 1
        end
        for (x, y) in ((a[2], a[3]), (a[3], a[2]))
            is_nothing(x) && kind_of(e, y) == 0 && (object!(e, y); byte!(e, 0xd1); return 1)
        end
        object!(e, a[2]); object!(e, a[3]); ask_page!(e, :whole_egal)
        return 1
    elseif name === :isa && n == 2
        plain_type(e, a[3]) isa PTypeOf && kind_of(e, a[2]) == 0 && type_named(a[3]) === T_.Nothing && (object!(e, a[2]); byte!(e, 0xd1); return 1)
        object!(e, a[2]); object!(e, a[3]); ask_page!(e, :whole_isa)
        return 1
    elseif name === :typeassert && n == 2
        object!(e, a[2]); object!(e, a[3]); ask_page!(e, :whole_assert)
        return 0
    elseif name === :typeof && n == 1
        object!(e, a[2]); ask_page!(e, :whole_typeof)
        return 0
    elseif name === :tuple
        return n == 0 ? any_call!(e, o) : tuple!(e, @view a[2:end])
    elseif name === :ifelse && n == 3 && kind_of(e, a[2]) == 1
        give!(e, a[3], k); give!(e, a[4], k); number!(e, a[2])
        k > 0 ? byte!(e, 0x1b) : append!(e.out, UInt8[0x1c, 0x01, OBJ])
        return k
    elseif name === :throw && n == 1
        object!(e, a[2]); ask_page!(e, :whole_throw); null!(e)
        return 0
    elseif name === :memoryrefoffset && n == 1
        object!(e, a[2]); ask_page!(e, :whole_offset)
        return 8
    elseif name === :_svec_len && n == 1
        object!(e, a[2]); ask_page!(e, :whole_svec_length)
        return 8
    elseif name === :_svec_ref && n == 2 && kind_of(e, a[3]) == 8
        object!(e, a[2]); number!(e, a[3]); ask_page!(e, :whole_svec)
        return 0
    elseif name === :getfield && n >= 2
        return field!(e, i, o, k)
    elseif name === Symbol("setfield!") && n == 3 && a[3].code == O_CONST
        local T = plain_type(e, a[2]); local x = a[3].x
        if is_record(T) && filled(T.name).mutable
            local at = x isa Int ? x : x isa Symbol ? field_at(T, x) : 0
            if 1 <= at <= length(field_types(T)) && !(at in T.name.consts) && fits(e, a[4], field_types(T)[at])
                object!(e, a[2]); i32!(e, at); object!(e, a[4]); ask_page!(e, :whole_set)
                give!(e, a[4], k)
                return k
            end
        end
        return any_call!(e, o)
    elseif name === :memoryrefnew && n == 1
        object!(e, a[2]); ask_page!(e, :whole_ref)
        return 0
    elseif name === :memoryrefnew && kind_of(e, a[3]) == 8
        object!(e, a[2]); number!(e, a[3]); ask_page!(e, :whole_ref_at)
        return 0
    elseif name === :memoryrefget && n == 3 && is_named(a[3], :not_atomic)
        place!(e, i, a)
        ask_page!(e, k == 0 || HELD[k] == F32 ? :whole_load : HELD[k] == I32 ? :whole_load_i32 : HELD[k] == I64 ? :whole_load_i64 : :whole_load_f64)
        return k > 0 && HELD[k] == F32 ? 0 : k
    elseif name === Symbol("memoryrefset!") && n == 4 && is_named(a[4], :not_atomic)
        local T = plain_type(e, a[2])
        local sure = T isa PData && T.name === T_.MemoryRef && !(T.params[2] isa PVar) && fits(e, a[3], T.params[2])
        place!(e, i, a); object!(e, a[3]); ask_page!(e, sure ? :whole_store : :whole_put)
        give!(e, a[3], k)
        return k
    end
    return any_call!(e, o)
end
"The array or memory an element is of and its number: read past the reference made for it, or that reference and 1."
function place!(e::Emitter, i::Int, a::Vector{Op})::Nothing
    local by, m = e.past[i]
    if by != 0 && m != 0
        index!(e, 0x20, by > 0 ? e.places[by] : e.slot_places[-by]); number!(e, e.ops[m].args[3])
    else
        object!(e, a[2]); i64!(e, 1)
    end
    return nothing
end
function field!(e::Emitter, i::Int, o::Op, k::Int)::Int
    local x, name = o.args[2], o.args[3]
    if e.past[i][1] != 0
        local by = e.past[i][1]
        index!(e, 0x20, by > 0 ? e.places[by] : e.slot_places[-by]); i32!(e, name.x::Int); ask_page!(e, :whole_size)
        return 8
    end
    local T = plain_type(e, x)
    if name.code == O_CONST
        local n = name.x
        if x.code == O_SSA && !isempty(e.parts[x.a])
            local at = n isa Int ? n : field_at(T, n)
            part!(e, x, at, e.parts[x.a][at])
            return e.parts[x.a][at]
        end
        local how = k == 0 || is_float(k) ? "" : HELD[k] == I32 ? "_i32" : "_i64"
        if T isa PData && T.name === NAMES.Tuple && concrete(T) && n isa Int && 1 <= n <= length(T.params)
            object!(e, x); i32!(e, n); ask_page!(e, Symbol("whole_element", how))
            return how == "" ? 0 : k
        elseif is_record(T)
            local at = n isa Int ? n : n isa Symbol ? field_at(T, n) : 0
            if 1 <= at <= length(field_types(T))
                object!(e, x); i32!(e, at); ask_page!(e, Symbol("whole_part", how))
                return how == "" ? 0 : k
            end
        elseif T isa PData && T.name === T_.Memory && n === :length
            object!(e, x); ask_page!(e, :whole_mem_length)
            return 8
        end
        if n isa Symbol
            object_at!(e, -o.a); object!(e, x); object!(e, name); ask_page!(e, :whole_field)
            return 0
        end
    end
    kind_of(e, name) == 8 || return any_call!(e, o)
    object!(e, x); number!(e, name); ask_page!(e, :whole_nth)
    return 0
end
"Whether a statement can leave the function by an error: where that was is noted first."
quiet(e::Emitter, i::Int)::Bool = (local o = e.ops[i]; o.code in (O_SSA, O_SLOT, O_CONST) || o.code == O_CALL && (local f = callee(o.args[1]); f isa PIntrinsic && e.kinds[i] > 0 ||
    f isa PBuiltin && f.name in (:(===), :tuple, :typeof, :ifelse, :_svec_len)))

# what emit.jl leaves to the kind of function that is written
help!(e::Emitter, h::Int)::Nothing = h == H_OVERFLOWS ? ask_page!(e, :fast_overflows) : refuse("a frame's help ", h)
function statement!(e::Emitter, i::Int)::Nothing
    (e.how[i] == 3 || e.ops[i].code == O_PHIC) && return nothing
    local ps, k = e.parts[i], e.kinds[i]
    quiet(e, i) || (i32!(e, i); index!(e, 0x21, (e.whole::Whole).at))
    if !isempty(ps)
        make_parts!(e, i)
        for j in reverse(eachindex(ps)); index!(e, 0x21, e.part_places[i] + j - 1); end
        return nothing
    end
    local r = made!(e, i)
    r == -1 && return nothing
    if r != k
        r > 0 && k > 0 && refuse("a number of kind ", r, " for one of kind ", k)
        k > 0 ? unbox!(e, k) : box_top!(e, r)
    end
    return index!(e, 0x21, e.places[i])
end
"The number on top of the stack as an object."
function box_top!(e::Emitter, k::Int)::Nothing
    local spare = SPARE[][HELD[k]]
    index!(e, 0x21, spare)
    return box!(e, k, () -> index!(e, 0x20, spare))
end
const SPARE = Ref(Dict{UInt8,Int}())
leave!(e::Emitter, w::Int)::Nothing = deeper!(e, -w)
const WEIGHT = Ref(0)
function block!(e::Emitter, b::Int)::Nothing
    local i, stop = e.first[b], e.last[b]
    while i <= stop
        local o = e.ops[i]
        if o.code == O_GOTO
            return branch!(e, b, e.next[b][1])
        elseif o.code == O_IFNOT
            kind_of(e, o.args[1]) == 1 ? number!(e, o.args[1]) : (object!(e, o.args[1]); ask_page!(e, :whole_test))
            byte!(e, 0x04); byte!(e, 0x40); push!(e.around, 0)
            branch!(e, b, e.next[b][1])
            byte!(e, 0x05)
            branch!(e, b, e.next[b][2])
            byte!(e, 0x0b); pop!(e.around)
            return nothing
        elseif o.code == O_RETURN
            give!(e, o.args[1], (e.whole::Whole).gives); leave!(e, WEIGHT[]); byte!(e, 0x0f)
            return nothing
        elseif o.code == O_REFUSED
            o.a < 0 && (object_at!(e, -o.a); ask_page!(e, :whole_refused))
            byte!(e, 0x00)
            return nothing
        elseif o.code != O_PHI
            statement!(e, i)
        end
        i += 1
    end
    isempty(e.next[b]) ? byte!(e, 0x00) : branch!(e, b, e.next[b][1])
    return nothing
end
"""A merge's number, of a value held as an object. A variable that a path left unset comes as `nothing`, with a flag beside it that keeps it from
being read (`%2::Int64 = φ(%1::Nothing)`): then any number will do."""
function if_set!(write::Function, e::Emitter, v::Op, k::Int)::Nothing
    (k == 0 || kind_of(e, v) > 0 || !(v.code == O_SSA || v.code == O_SLOT) || v.code == O_SSA && !isempty(e.parts[v.a])) && return write()
    object!(e, v); byte!(e, 0xd1); byte!(e, 0x04); byte!(e, HELD[k])
    constant!(e, k, UInt128(0)); byte!(e, 0x05); write(); byte!(e, 0x0b)
    return nothing
end
function branch!(e::Emitter, b::Int, to::Int)::Nothing
    local ps = Int[]
    for i in e.first[to]:e.last[to]
        local o = e.ops[i]
        o.code == O_PHI ? push!(ps, i) : o.code == O_CONST || o.code == O_GLOBAL || break
    end
    local nowhere = Op(O_REFUSED, 0, 0, nothing, NO_OPS)
    for i in ps
        local o = e.ops[i]; local j = taken(e, o, b); local k = e.kinds[i]
        local v = j == 0 ? nowhere : o.args[j]
        if !isempty(e.parts[i])
            for (h, p) in enumerate(e.parts[i]); v.code == O_REFUSED ? constant!(e, p, UInt128(0)) : if_set!(() -> part!(e, v, h, p), e, v, p); end
        elseif v.code == O_REFUSED && k > 0
            constant!(e, k, UInt128(0))
        else
            if_set!(() -> give!(e, v, k), e, v, k)
        end
    end
    for i in Iterators.reverse(ps)
        if isempty(e.parts[i]); index!(e, 0x21, e.places[i])
        else; for h in reverse(eachindex(e.parts[i])); index!(e, 0x21, e.part_places[i] + h - 1); end; end
    end
    if PLACES[] !== nothing                                  # by its number, from the top
        local at = PLACES[]::Dict{Int,Int}
        i32!(e, at[to] - 1); index!(e, 0x21, NEXT[])
        return index!(e, 0x0c, length(e.around) + length(at) - HERE[])
    end
    if e.order[to] <= e.order[b] || e.entered[to] > 1
        local want = e.order[to] <= e.order[b] ? -to : to
        for (depth, x) in enumerate(Iterators.reverse(e.around)); x == want && return index!(e, 0x0c, depth - 1); end
        refuse("a branch to nowhere")
    end
    return tree!(e, to)
end
"Division that would throw is the interpreter's, which does."
function divided!(e::Emitter, i::Int, c::Int, x::Op, y::Op, p::Int, q::Int)::Int
    p == 1 && return 0
    local by_signs = c == 5 || c == 7
    local safe = y.code == O_CONST && prim_bits(y.x) != 0 && !(by_signs && low(prim_bits(y.x), WIDTHS[q]) == low(~UInt128(0), WIDTHS[q]))
    if !safe
        number!(e, y); byte!(e, of_two(q, 0x45, 0x50))
        if by_signs; number!(e, y); constant!(e, q, low(~UInt128(0), WIDTHS[q])); byte!(e, of_two(q, 0x46, 0x51)); byte!(e, 0x72); end
        byte!(e, 0x04); byte!(e, HELD[p])
        i32!(e, i); index!(e, 0x21, (e.whole::Whole).at)
        any_call!(e, e.ops[i]); unbox!(e, p)
        byte!(e, 0x05)
    end
    by_signs ? (by_sign!(e, x, p); by_sign!(e, y, q)) : (by_zeros!(e, x, p); by_zeros!(e, y, q))
    byte!(e, c == 5 ? of_two(p, 0x6d, 0x7f) : c == 6 ? of_two(p, 0x6e, 0x80) : c == 7 ? of_two(p, 0x6f, 0x81) : of_two(p, 0x70, 0x82))
    form!(e, p)
    safe || byte!(e, 0x0b)
    return safe ? 1 : 2
end

# ---- a `try`, and loops entered in the middle ----------------------------------------------------------------------------------------------------

# A function with either is one loop that goes to a block by its number, as a machine's jump table does: what an error's handler goes on with is
# such a number too. One `try_table` is around it all; a local says which `enter` the running statement is inside of, 0 for none.
const HANDLER, NEXT, HERE = Ref(0), Ref(0), Ref(0)
const PLACES = Ref{Union{Nothing,Dict{Int,Int}}}(nothing)    # each reached block's number
const INSIDE = Ref(Dict{Int,Int}())                          # after a `leave`, and in the handler of an `enter`: the `enter` around it
"The blocks that run, and around what each is: every path to a statement has entered and left the same."
function find_handlers!(e::Emitter)::Vector{Int}
    local around = Dict{Int,Vector{Int}}(1 => Int[]); local work, found = Int[1], Int[1]
    INSIDE[] = Dict{Int,Int}()
    while !isempty(work)
        local b = pop!(work); local now = copy(around[b])
        local go(to::Int, at::Vector{Int}) = haskey(around, to) ? (around[to] == at || refuse("blocks inside different tries")) : (around[to] = copy(at); push!(work, to); push!(found, to))
        for i in e.first[b]:e.last[b]
            local o = e.ops[i]
            if o.code == O_ENTER
                o.a > 0 || refuse("a try with no handler")
                INSIDE[][i] = isempty(now) ? 0 : last(now)
                go(e.block_of[o.a], now)
                push!(now, i)
            elseif o.code == O_LEAVE
                for _ in 1:o.a; pop!(now); end
                INSIDE[][i] = isempty(now) ? 0 : last(now)
            end
        end
        for to in e.next[b]; go(to, now); end
    end
    return sort!(found)
end
function switch!(e::Emitter, blocks::Vector{Int})::Nothing
    local n = length(blocks)
    PLACES[] = Dict(b => k for (k, b) in enumerate(blocks))
    byte!(e, 0x03); byte!(e, 0x40)
    for _ in 1:n; byte!(e, 0x02); byte!(e, 0x40); end
    index!(e, 0x20, NEXT[]); byte!(e, 0x0e); unsigned!(e.out, n - 1); for k in 0:n-1; unsigned!(e.out, k); end
    for (k, b) in enumerate(blocks)
        byte!(e, 0x0b); HERE[] = k
        block!(e, b)
    end
    byte!(e, 0x0b)
    return nothing
end
"What catches: it goes on in the handler of the `enter` the error was inside of."
function handler!(e::Emitter)::Nothing
    local at = PLACES[]::Dict{Int,Int}
    ask_page!(e, :whole_caught)
    for i in sort!([i for i in keys(INSIDE[]) if e.ops[i].code == O_ENTER])
        index!(e, 0x20, HANDLER[]); i32!(e, i); byte!(e, 0x46); byte!(e, 0x04); byte!(e, 0x40)
        i32!(e, at[e.block_of[e.ops[i].a]] - 1); index!(e, 0x21, NEXT[]); i32!(e, INSIDE[][i]); index!(e, 0x21, HANDLER[]); index!(e, 0x0c, 2)
        byte!(e, 0x0b)
    end
    return nothing
end

# ---- a function -------------------------------------------------------------------------------------------------------------------------------

"What is written: a spec, the record of its code, its operations with their places, its types and what it is called with and gives."
struct Job; spec::PSpec; record::Int; ops::Vector{Op}; needed::Int; types::Vector{Any}; args::Vector{Any}; sig::Vector{Int}; end
function job(s::PSpec, record::Int)::Job
    s.types isa PData || refuse("no types")
    local r = Reader(place(IMAGE, record), IMAGE); local code = read_code!(r); number!(r); local types = values!(r)
    length(types) == length(code.ops) || refuse("no types of statements")
    0 < length(code.ops) < 20_000 || refuse("long")
    for o in code.ops
        o.code in (O_ASSIGN, O_NEWVAR, O_CFUNCTION, O_LATEST, O_DEFINED) && refuse("a statement ", o.code)
    end
    code.ops[1].code == O_PHI && refuse("a merge at the start")
    local n = Counter(0)
    local ops = Op[noted(o, n, s) for o in code.ops]
    local args = argument_types(s); local slots = Int[local_kind(t) for t in args]
    return Job(s, record, ops, n.n, types, args, push!(copy(slots), kind_returned(ops, types, slots)))
end
"The types of a function's locals after its arguments, and its code."
function write_whole(j::Job, k::Int, base::Int, called::Dict{PSpec,Tuple{Int,Vector{Int}}})::Tuple{Vector{UInt8},Vector{UInt8}}
    local n, na = length(j.ops), length(j.args)
    WBASE[] = base
    local e = Emitter(j.ops, Int[local_kind(t) for t in j.types], j.sig[1:end-1], zeros(Int, n), zeros(Int, na), zeros(Int, n), fill(false, n), UInt8[],
        Int[], Int[], Vector{Int}[], Int[], Int[], Int[], Int[], Bool[], j.types, j.args, fill((0, 0), n), nothing, Vector{UInt8}[], false,
        [Int[] for _ in 1:n], zeros(Int, n), [Int[] for _ in 1:na], zeros(Int, na), Int[], Bool[], Bool[], Int[], Int[], false, Int[], Whole(k, j.sig[end], na, called, j.spec))
    whole_parts!(e)
    find_blocks!(e)
    local tries = any(o -> o.code == O_ENTER, j.ops); local by_number = tries || !find_order!(e)
    local blocks = by_number ? find_handlers!(e) : Int[]
    PLACES[] = nothing
    read_past!(e)
    for i in 1:n; e.how[i] == 3 && !isempty(e.parts[i]) && (e.how[i] = 0); end
    for i in 1:na; e.slot_places[i] = i - 1; end
    local held = UInt8[I32, I32, I64, F32, F64, 0x69, I32, I32]        # the statement that runs, a number of each kind on its way into an object, an error on its way out
    NEXT[], HANDLER[] = na + 6, na + 7
    SPARE[] = Dict(I32 => na + 1, I64 => na + 2, F32 => na + 3, F64 => na + 4)
    for i in 1:n
        ends_block(j.ops[i].code) && (e.kinds[i] = 0; continue)
        e.how[i] == 3 && continue
        if isempty(e.parts[i]); e.places[i] = na + length(held); push!(held, e.kinds[i] > 0 ? HELD[e.kinds[i]] : OBJ)
        else; e.part_places[i] = na + length(held); for p in e.parts[i]; push!(held, HELD[p]); end; end
    end
    local w = WEIGHT_MARK + k; WEIGHT[] = w; local r = j.sig[end]
    local mine() = (for i in 1:na; object!(e, Op(O_SLOT, i, 0, nothing, NO_OPS)); ask_page!(e, :whole_arg); end)
    local instead(h::Symbol) = (mine(); i32!(e, k); ask_page!(e, h); r > 0 && unbox!(e, r); byte!(e, 0x0f))
    # whether it has what it needs, and still holds
    i32!(e, 0); append!(e.out, UInt8[0x2d, 0x00]); unsigned!(e.out, k); i32!(e, 1); byte!(e, 0x47); byte!(e, 0x04); byte!(e, 0x40)
    i32!(e, 0); append!(e.out, UInt8[0x2d, 0x00]); unsigned!(e.out, k)
    byte!(e, 0x04); byte!(e, I32); i32!(e, 0); byte!(e, 0x05); i32!(e, k); i32!(e, base); index!(e, 0x10, N_HELP); byte!(e, 0x0b)
    byte!(e, 0x45); byte!(e, 0x04); byte!(e, 0x40); instead(:whole_slow); byte!(e, 0x0b); byte!(e, 0x0b)
    deeper!(e, w)
    index!(e, 0x23, 0); index!(e, 0x23, 2); byte!(e, 0x4a); byte!(e, 0x04); byte!(e, 0x40); deeper!(e, -w); instead(:whole_deep); byte!(e, 0x0b)
    tries && append!(e.out, UInt8[0x03, 0x40])               # (from the top again, once caught)
    append!(e.out, UInt8[0x02, 0x69, 0x1f, 0x40, 0x01, 0x03, 0x00])      # block (result exnref) try_table (catch_all_ref 0)
    by_number ? switch!(e, blocks) : tree!(e, 1)
    append!(e.out, UInt8[0x00, 0x0b, 0x00, 0x0b]); index!(e, 0x21, na + 5)
    if tries
        index!(e, 0x20, HANDLER[]); byte!(e, 0x04); byte!(e, 0x40); handler!(e); byte!(e, 0x0b)
    end
    i32!(e, k); index!(e, 0x20, na); ask_page!(e, :whole_left); index!(e, 0x20, na + 5); byte!(e, 0x0a)
    tries && append!(e.out, UInt8[0x0b, 0x00])
    return held, e.out
end
"What the interpreter calls: it takes the arguments from where they are given, and leaves the result."
function write_door(j::Job, k::Int)::Vector{UInt8}
    local e = Emitter(Op[], Int[], Int[], Int[], Int[], Int[], Bool[], UInt8[], Int[], Int[], Vector{Int}[], Int[], Int[], Int[], Int[], Bool[], Any[], Any[], Tuple{Int,Int}[], nothing,
        Vector{UInt8}[], false, Vector{Int}[], Int[], Vector{Int}[], Int[], Int[], Bool[], Bool[], Int[], Int[], false, Int[], nothing)
    local r = j.sig[end]
    is_integer(r) && i32!(e, r)
    for (i, p) in enumerate(j.sig[1:end-1]); i32!(e, i); ask_page!(e, :whole_given); p > 0 && unbox!(e, p); end
    index!(e, 0x10, N_HELP + k)
    r > 0 && ask_page!(e, HELD[r] == I32 ? :whole_box_i32 : HELD[r] == I64 ? :whole_box_i64 : HELD[r] == F32 ? :whole_box_f32 : :whole_box_f64)
    ask_page!(e, :whole_result)
    return e.out
end
"What a function takes for itself before it first runs: (number, base) -> whether it may."
function write_taking()::Vector{UInt8}
    local out = UInt8[]; local call(n::Symbol) = (push!(out, 0x10); unsigned!(out, WNAMES[n]))
    append!(out, UInt8[0x20, 0x00]); call(:whole_link); append!(out, UInt8[0x21, 0x02, 0x03, 0x40])          # n = whole_link(number); loop
    append!(out, UInt8[0x20, 0x03, 0x20, 0x02, 0x48, 0x04, 0x40])                                            # if i < n
    append!(out, UInt8[0x20, 0x03, 0x41, 0x01, 0x6a, 0x22, 0x03, 0x20, 0x01, 0x6a, 0x20, 0x03]); call(:whole_constant)      # i += 1; base + i, its object
    append!(out, UInt8[0x26, 0x00, 0x0c, 0x01, 0x0b, 0x0b, 0x20, 0x02, 0x41, 0x7f, 0x47])                    # table.set; again; n != -1
    return out
end
held_type(k::Int)::UInt8 = k > 0 ? HELD[k] : OBJ
"The module: the page's helpers, the functions, a door to each, and the records of the image their code is in."
function write_module(path::String, jobs::Vector{Job}, image::Int)::Nothing
    local called = Dict{PSpec,Tuple{Int,Vector{Int}}}()
    local why = Dict{String,Int}(); local base = 0
    local good = Job[]
    # what cannot be written is found first: a caller must know which callees have a function
    for (k, j) in enumerate(jobs); called[j.spec] = (k, j.sig); end
    for (k, j) in enumerate(jobs)
        try; write_whole(j, k, 0, called); push!(good, j)
        catch x; x isa Refuse || rethrow(); why[x.why] = get(why, x.why, 0) + 1; end
    end
    empty!(called); for (k, j) in enumerate(good); called[j.spec] = (k, j.sig); end
    local types = Vector{UInt8}[]; local number = Dict{Vector{UInt8},Int}()
    local type(ps::Vector{UInt8}, rs::Vector{UInt8}) = (local b = UInt8[0x60]; unsigned!(b, length(ps)); append!(b, ps); unsigned!(b, length(rs)); append!(b, rs); get!(() -> (push!(types, b); length(types) - 1), number, b))
    local out = UInt8[0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]
    local imports = UInt8[]; unsigned!(imports, N_HELP + 6)
    for (n, ps, r) in WHOLE_HELPERS
        text!(imports, "p"); text!(imports, String(n)); push!(imports, 0x00); unsigned!(imports, type(UInt8[valtype(p) for p in ps], r === nothing ? UInt8[] : UInt8[valtype(r)]))
    end
    for (n, what) in (("c", UInt8[0x01, 0x6e, 0x00, 0x00]), ("t", UInt8[0x01, 0x70, 0x00, 0x00]), ("m", UInt8[0x02, 0x00, 0x01]), ("d", UInt8[0x03, I32, 0x01]), ("b", UInt8[0x03, I32, 0x00]), ("w", UInt8[0x03, I32, 0x00]))
        text!(imports, "t"); text!(imports, n); append!(imports, what)
    end
    local n = length(good); local functions, code = UInt8[], UInt8[]
    unsigned!(functions, 2n + 1); unsigned!(code, 2n + 1)
    unsigned!(functions, type(UInt8[I32, I32], UInt8[I32]))
    local bodies = Vector{UInt8}[wrapped(UInt8[I32, I32], write_taking())]
    for (k, j) in enumerate(good)
        unsigned!(functions, type(UInt8[held_type(p) for p in j.sig[1:end-1]], UInt8[held_type(j.sig[end])]))
        local held, body = write_whole(j, k, base, called)
        push!(bodies, wrapped(held, body))
        base += j.needed
    end
    for _ in good; unsigned!(functions, type(UInt8[], UInt8[])); end
    for (k, j) in enumerate(good); push!(bodies, wrapped(UInt8[], write_door(j, k))); end
    for b in bodies; append!(code, b); end
    local listed = UInt8[]; unsigned!(listed, length(types)); for t in types; append!(listed, t); end
    local doors = UInt8[0x01, 0x02, 0x01, 0x23, 0x01, 0x0b, 0x00]      # into the table of functions, from `b` on
    unsigned!(doors, n); for k in 1:n; unsigned!(doors, N_HELP + n + k); end
    section!(out, 0x01, listed); section!(out, 0x02, imports); section!(out, 0x03, functions); section!(out, 0x09, doors); section!(out, 0x0a, code)
    local about = UInt8[]; text!(about, "whole"); append!(about, reinterpret(UInt8, Int32[n; base; [j.record for j in good]]))
    section!(out, 0x00, about)
    local of_ = UInt8[]; text!(of_, "image"); append!(of_, reinterpret(UInt8, Int32[image])); section!(out, 0x00, of_)      # (the image's size: its records are found by their place)
    local names, listed_ = UInt8[], UInt8[]                    # (what a stack of the browser's shows; Binaryen drops it unless asked)
    unsigned!(listed_, n)
    for (k, j) in enumerate(good); unsigned!(listed_, N_HELP + k); text!(listed_, string(j.spec.method === nothing ? "?" : (j.spec.method::PMethod).name, "#", k)); end
    text!(names, "name"); push!(names, 0x01); unsigned!(names, length(listed_)); append!(names, listed_)
    section!(out, 0x00, names)
    write(path, out)
    println(n, " functions, ", length(out), " bytes, ", base, " objects needed; not written: ", join(["$c × $w" for (w, c) in sort!(collect(why); by = p -> -last(p))], ", "))
    return nothing
end
"A body with its locals, those of one type in a run said once."
function wrapped(held::Vector{UInt8}, code::Vector{UInt8})::Vector{UInt8}
    local runs = Tuple{Int,UInt8}[]
    for w in held; !isempty(runs) && last(runs)[2] == w ? (runs[end] = (last(runs)[1] + 1, w)) : push!(runs, (1, w)); end
    local b = UInt8[]; unsigned!(b, length(runs)); for (c, w) in runs; unsigned!(b, c); push!(b, w); end
    append!(b, code); push!(b, 0x0b)
    local out = UInt8[]; unsigned!(out, length(b)); append!(out, b)
    return out
end

# ---- what is worth a function -------------------------------------------------------------------------------------------------------------------

const RAN = Dict{Int,PSpec}()                                # by the record its code is in
function fill_code(l::AtImage, s::PSpec)::PCode              # (the same, and it says who ran)
    local r = Reader(l); local code = read_code!(r)
    RAN[l.record] = s
    return code
end
"""
Programs that read packages' files, for what Julia's parser and lowering run on code as packages have it. Each file is read by itself, in a module
without what the package imports: one stops at the first statement that needs it.
"""
function package_lines(folder::String)::Vector{String}
    local out = ["module TrainPackage; using Base: @propagate_inbounds; import Base: length, push!, getindex; end; nothing"]
    for (package, most) in ("DataStructures" => 200_000, "OrderedCollections" => 100_000, "StaticArrays" => 130_000, "JSON" => 90_000)
        local file = last(filter(f -> startswith(f, string(package, "-")), readdir(folder)))
        local texts = Base.invokelatest(held_files, joinpath(folder, file)); local n = 0
        for m in eachmatch(r"include\(\"([^\"]+)\"\)", texts[string("/src/", package, ".jl")])
            local text = get(texts, string("/src/", m[1]), nothing)
            (text === nothing || n + length(text) >= most) && continue
            n += length(text)
            push!(out, string("try; include_string(TrainPackage, ", repr(text), "); catch; end; nothing"))
        end
    end
    return out
end
"The files that build/sources.jl wrote as one: a JSON object of strings, whose escapes are Julia's too."
held_files(path::String) = Dict{String,String}(Meta.parse(k.match) => Meta.parse(replace(v.match, "\$" => "\\\$")) for (k, v) in pairs_of(read(path, String)))
function pairs_of(text::String)
    local strings = collect(eachmatch(r"\"(?:[^\"\\]|\\.)*+\"", text))
    return zip(strings[1:2:end], strings[2:2:end])
end
"Adding packages that need many others, for what Pkg runs to choose their versions. The registry is the real one, and no source is found after that."
const ADDED_IN_TRAINING = ["using Pkg; Pkg.add(\"DataFrames\")", "Pkg.add(\"Distributions\")", "Pkg.add(\"UnicodePlots\")", "Pkg.add([\"Optim\", \"CSV\"])"]
include("registry.jl")
const GENERAL_REGISTRY = Ref("")
function fetched(url::String, other::String = "")::Union{Nothing,Vector{UInt8}}                 # (a page asks its browser)
    startswith(url, REGISTRY_FROM) || return nothing
    local file = string(GENERAL_REGISTRY[], url[length(REGISTRY_FROM)+1:end])
    return isfile(file) ? read(file) : nothing
end
if abspath(PROGRAM_FILE) == @__FILE__
    open_image!(read(ARGS[1])); start_files!()
    GENERAL_REGISTRY[] = RegistryFile.general()
    local lines = readlines(joinpath(@__DIR__, "training.txt"))
    length(ARGS) > 2 && append!(lines, package_lines(ARGS[3]))
    append!(lines, ADDED_IN_TRAINING)
    t = @elapsed for (i, s) in enumerate(lines)
        isempty(strip(s)) && continue
        COUNTS[4] = COUNTS[2] + (s in ADDED_IN_TRAINING ? 3_000_000_000 : 60_000_000)
        try; Base.invokelatest(evaluate, s, true); catch x; x isa InterruptException || println("line ", i, ": ", first(sprint(showerror, x), 200)); end
    end
    println(length(RAN), " bodies ran, ", round(t; digits = 1), " s"); flush(stdout)
    local jobs, why = Job[], Dict{String,Int}()
    for (r, s) in sort!(collect(RAN); by = first)
        try; push!(jobs, job(s, r)); catch x; x isa Refuse || rethrow(); why[x.why] = get(why, x.why, 0) + 1; end
    end
    println("no function: ", join(["$c × $w" for (w, c) in sort!(collect(why); by = p -> -last(p))], ", ")); flush(stdout)
    write_module(ARGS[2], jobs, filesize(ARGS[1]))
end
