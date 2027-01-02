# Whole functions: Julia's optimized code as WebAssembly that keeps each of its values in a local, objects too, and calls the next such function
# directly, with no frame of the interpreter anywhere (emit.jl's functions run on one). build/whole.jl writes one module of them for an image, of what
# ran as the image was tried: Julia's own inference and optimizer first of all, as native Julia has them compiled in its system image.
#
# A function of the module is known by its number. Its objects (constants, bindings, callees) are in a table of the page, put there when it first
# runs; a byte for each function says whether they are (1), and whether a new method has made its code wrong (2), when the interpreter runs the call.

"What a value of the page can be. A page's module is told that nothing else comes from outside it: an `Any` there would be of any type at all, and all that is known of the runtime's own objects lost."
const Value = Union{Prim,Nothing,PObj,PTuple,String,Symbol,PRef,PMem,PPtr,PBits,PData,PUnion,PAll,PTypeOf,PBottomType,PVar,PVararg,PSvec,PModule,PName,PIntrinsic,PMethod,PBuiltin,PBinding}
# (the spec each function is of, once a caller or the interpreter met it, and the record of the image that has its code)
const WHOLE_SPECS, WHOLE_RECORDS = Any[], Int[]
const WHOLE_READY = Bool[]
const WHOLE_OF = Dict{Int,Int}()                             # the number of the function of a record
const WHOLE_BASE = Ref(0)                                    # what comes before the first of them in the table of functions
const GIVEN = Ref(Any[])                                     # what the interpreter calls one with
const GIVING = Ref(Any[])                                    # the arguments of a call of many

@noinline host_state(k::Int32, s::Int32)::Nothing = ccall((:state, "julia_fast"), Cvoid, (Int32, Int32), k, s)
@noinline host_depth()::Int32 = ccall((:depth, "julia_fast"), Int32, ())
@noinline host_to_depth(n::Int32)::Nothing = ccall((:to_depth, "julia_fast"), Cvoid, (Int32,), n)
depth_now()::Int32 = FAST[] ? host_depth() : Int32(0)
to_depth!(n::Int32)::Nothing = (FAST[] && host_to_depth(n); nothing)

"The page has a module of whole functions: one for each of these records, the table's after the first `base`."
whole_record(record::Int64)::Nothing = (push!(WHOLE_RECORDS, record); push!(WHOLE_SPECS, nothing); push!(WHOLE_READY, false); WHOLE_OF[record] = length(WHOLE_RECORDS); nothing)
whole_base(base::Int64)::Nothing = (WHOLE_BASE[] = base; nothing)
"The number of the function of a spec, noted where it is first met; 0 for none."
function whole_of(s::PSpec)::Int
    s.whole == 0 || return max(s.whole, 0)
    isempty(WHOLE_OF) && return 0
    local c = s.code
    c isa AtImage && c.from === IMAGE || return 0
    local k = get(WHOLE_OF, c.record, 0)
    s.whole = k == 0 ? -1 : k
    k > 0 && (WHOLE_SPECS[k] = s)
    return k
end
"Which operations have something the function needs at hand, in one order for whoever writes the function and whoever gives it: numbers are in the code."
needs(o::Op)::Bool = o.code == O_CONST ? o.a == 0 && local_prim(o.x) == 0 : o.code in (O_GLOBAL, O_CALL, O_INVOKE, O_SPARAM, O_FOREIGN, O_UNDEFCHECK, O_FOREIGNGLOBAL) || o.code == O_REFUSED && o.x isa String
local_prim(@nospecialize(x))::Int = (local k = prim_code(x); k > 0 && HELD[k] != 0 ? k : 0)
"A binding, or its value where that is settled."
settled(b::PBinding)::Bool = (local c = b.kind == IMPORT ? b.target : b; c isa PBinding && c.kind == CONST && !(c.value isa Undef))
function give_constants!(out::Vector{Any}, o::Op, s::PSpec)::Nothing
    if needs(o)
        local x = o.x
        push!(out, o.code == O_SPARAM ? s.sparams[o.a] : x isa PBinding && settled(x) ? global_of(x) : x)
        x isa PSpec && whole_of(x)
    end
    for a in o.args; give_constants!(out, a, s); end
    return nothing
end
const WHOLE_NEEDS = Ref(Any[])
"""Whether a function may run, and how many objects it takes for itself first (`whole_constant`); -1 where it may not. One whose code a new method
made wrong is still the compiler's, so it asks each time (its byte is 2)."""
function whole_link(k::Int32)::Int32
    local s = WHOLE_SPECS[k]::PSpec
    s.valid || IN_COMPILER[] || return Int32(-1)
    local all = Any[]
    if !WHOLE_READY[k]
        for o in read_code!(Reader(place(IMAGE, WHOLE_RECORDS[k]), IMAGE)).ops; give_constants!(all, o, s); end
        WHOLE_READY[k] = true
        WHOLE_NEEDS[] = all
    end
    host_state(k, s.valid ? Int32(1) : Int32(2))
    return length(all) % Int32
end
whole_constant(i::Int32) = WHOLE_NEEDS[][i]
"A call of a function whose code no longer holds, or for which the browser's stack has no room: the interpreter's."
function whole_slow(k::Int32)
    local s = WHOLE_SPECS[k]::PSpec; local a = whole_taken(); local m = s.method::PMethod
    m.isva && append!(a, (pop!(a)::PTuple).v)
    return whole_run(s, a)
end
function whole_deep(k::Int32)
    local nested = NESTED[]; local deep = host_depth()
    NESTED[] = MOST_NESTED[]
    local out = whole_slow(k)
    NESTED[] = nested; host_to_depth(deep)
    return out
end
"Run a function for the interpreter."
function run_whole(k::Int, m::PMethod, a::Vector{Any})
    GIVEN[] = m.isva ? push!(a[1:m.nargs-1], PTuple(a[m.nargs:end])) : a
    NESTED[] += 1
    host_run((WHOLE_BASE[] + k) % Int32)
    NESTED[] -= 1
    return RESULT[]
end

# ---- where an error was -----------------------------------------------------------------------------------------------------------------------

# These functions leave no frame, so an error's list of places is taken without them; each adds itself as the error leaves it, which costs nothing
# until then (the way a machine's unwinder reads tables beside the code). `finish` says before which place of the interpreter the next belongs.
const UNWINDING = Ref(Place[])
const UNWIND_AT = Ref(1)
unwinding!(places::Vector{Place})::Vector{Place} = (UNWINDING[] = places; UNWIND_AT[] = length(places) + 1; places)
function whole_left(k::Int32, at::Int32)::Nothing
    local s = WHOLE_SPECS[k]::PSpec; local places = UNWINDING[]
    local fr = Frame(PCode(NO_OPS, 0, Symbol[]), Any[], Any[], s.sparams, s.method, 0, Int(at))
    fr.counted = s
    insert!(places, clamp(UNWIND_AT[], 1, length(places) + 1), Place(fr, Int(at)))
    return nothing
end

# ---- what the functions call -------------------------------------------------------------------------------------------------------------------

whole_arg(@nospecialize(x::Value))::Nothing = (push!(GIVING[], x); nothing)
whole_taken()::Vector{Any} = (local a = GIVING[]; GIVING[] = Any[]; a)
whole_given(i::Int32) = @inbounds GIVEN[][i]
whole_result(@nospecialize(x::Value))::Nothing = (RESULT[] = x; nothing)
# (a function that always gives one kind of number would answer it bare: these are asked for an object)
const BOXED = Ref{Any}(nothing)
boxed(@nospecialize(x::Value)) = (BOXED[] = x; BOXED[])
whole_box_i32(k::Int32, x::Int32) = small(k, x)
whole_box_i64(k::Int32, x::Int64) = k == 8 ? x : x % UInt64
whole_box_f32(x::Float32) = boxed(x)
whole_box_f64(x::Float64) = boxed(x)
whole_i32(@nospecialize(x::Value))::Int32 = i32_of(x)
whole_i64(@nospecialize(x::Value))::Int64 = i64_of(x)
whole_f32(@nospecialize(x::Value))::Float32 = x::Float32
whole_f64(@nospecialize(x::Value))::Float64 = x::Float64
whole_test(@nospecialize(x::Value))::Int32 = (x isa Bool || type_error(:if, T_.prims[1], x); Int32(x))
whole_global(b::PBinding) = global_of(b)
whole_undefined(@nospecialize(n::Value))::Nothing = n === Symbol("##getfield##") ? err(:UndefRefError) : err(:UndefVarError, n, now(), :local)
whole_refused(s::String)::Nothing = err(:ErrorException, s)

whole_egal(@nospecialize(x::Value), @nospecialize(y::Value))::Int32 = Int32(values_egal(x, y))
whole_isa(@nospecialize(x::Value), @nospecialize(T::Value))::Int32 = (ptype(T) || type_error(:isa, TYPE[], T); Int32(is_a(x, T)))
whole_assert(@nospecialize(x::Value), @nospecialize(T::Value)) = (is_a(x, T) || type_error(:typeassert, T, x); x)
whole_typeof(@nospecialize(x::Value)) = type_of(x)
"A field of a record of a known type, by its place; an element of a tuple."
whole_part(x::PObj, i::Int32) = (local v = @inbounds x.f[i]; v isa Undef ? late_field(x, Int(i)) : v)
whole_part_i32(x::PObj, i::Int32)::Int32 = (local v = @inbounds x.f[i]; v isa Undef ? i32_of(late_field(x, Int(i))) : i32_of(v))
whole_part_i64(x::PObj, i::Int32)::Int64 = (local v = @inbounds x.f[i]; v isa Undef ? i64_of(late_field(x, Int(i))) : i64_of(v))
whole_element(x::PTuple, i::Int32) = @inbounds x.v[i]
whole_element_i32(x::PTuple, i::Int32)::Int32 = i32_of(@inbounds x.v[i])
whole_element_i64(x::PTuple, i::Int32)::Int64 = i64_of(@inbounds x.v[i])
whole_field(s::Site, @nospecialize(x::Value), n::Symbol) = field_at_site(s, x, n)
whole_nth(@nospecialize(x::Value), i::Int64) = get_field(x, i)
whole_set(x::PObj, i::Int32, @nospecialize(v::Value))::Nothing = (@inbounds x.f[i] = v; nothing)
whole_svec(x::PSvec, i::Int64) = svec_at(x, i)
whole_svec_length(x::PSvec)::Int64 = length(x.v)
whole_tuple1(@nospecialize(a::Value)) = PTuple(Any[a])
whole_tuple2(@nospecialize(a::Value), @nospecialize(b::Value)) = PTuple(Any[a, b])
whole_tuple3(@nospecialize(a::Value), @nospecialize(b::Value), @nospecialize(c::Value)) = PTuple(Any[a, b, c])
whole_tuple() = PTuple(whole_taken())
"An object of a type that takes just these values, as inference proved; and one of any type."
whole_made1(T::PData, @nospecialize(a::Value)) = PObj(T, Any[a])
whole_made2(T::PData, @nospecialize(a::Value), @nospecialize(b::Value)) = PObj(T, Any[a, b])
whole_made3(T::PData, @nospecialize(a::Value), @nospecialize(b::Value), @nospecialize(c::Value)) = PObj(T, Any[a, b, c])
whole_made(T::PData) = PObj(T, whole_taken())
whole_new(@nospecialize(T::Value)) = new_object(T, whole_taken())
whole_splatnew(@nospecialize(T::Value), x::PTuple) = new_object(T, copy(x.v))
whole_copy(@nospecialize(x::Value)) = copy_ast(x)

whole_ref(@nospecialize(x::Value)) = x isa PMem ? ref_to(x) : x
whole_ref_at(@nospecialize(x::Value), i::Int64) = ref_at(ref_in(x), i)
"The memory of an array, or what a reference is of."
ref_in(@nospecialize(x))::PRef = x isa PRef ? x : x isa PMem ? ref_to(x) : (x::PObj).f[1]::PRef
whole_size(x::PObj, n::Int32)::Int64 = (x.f[2]::PTuple).v[n]::Int64
whole_mem_length(x::PMem)::Int64 = x.n
whole_load(@nospecialize(x::Value), i::Int64) = read_at(ref_in(x), i)
whole_load_i32(@nospecialize(x::Value), i::Int64)::Int32 = i32_of(read_at(ref_in(x), i))
whole_load_i64(@nospecialize(x::Value), i::Int64)::Int64 = i64_of(read_at(ref_in(x), i))
whole_load_f64(@nospecialize(x::Value), i::Int64)::Float64 = read_at(ref_in(x), i)::Float64
whole_store(@nospecialize(x::Value), i::Int64, @nospecialize(v::Value))::Nothing = write_at(ref_in(x), i, v)
"A store of a value that inference did not prove to be of the memory's type."
function whole_put(@nospecialize(x::Value), i::Int64, @nospecialize(v::Value))::Nothing
    local r = ref_in(x); local T = elem_type(r.mem)
    is_a(v, T) || type_error(Symbol("memoryrefset!"), T, v)
    return write_at(r, i, v)
end

"A call that leaves by an error of the page's Julia, if by one: an error of the runtime's own becomes one."
function whole_at(s::Site, a::Vector{Any})
    try
        return call_at(s, a)
    catch e
        whole_error(e)
    end
end
function whole_run(s::PSpec, a::Vector{Any})
    try
        return run_spec(s, a)
    catch e
        whole_error(e)
    end
end
@noinline function whole_error(@nospecialize(e))::Union{}
    e isa PageThrow && (THROWN[] = e; rethrow())             # (another may have been thrown and caught since)
    e isa InterruptException && rethrow()
    throw(thrown!(PageThrow(host_error(e))))
end
whole_call1(s::Site, @nospecialize(f::Value)) = whole_at(s, Any[f])
whole_call2(s::Site, @nospecialize(f::Value), @nospecialize(a::Value)) = whole_at(s, Any[f, a])
whole_call3(s::Site, @nospecialize(f::Value), @nospecialize(a::Value), @nospecialize(b::Value)) = whole_at(s, Any[f, a, b])
whole_call4(s::Site, @nospecialize(f::Value), @nospecialize(a::Value), @nospecialize(b::Value), @nospecialize(c::Value)) = whole_at(s, Any[f, a, b, c])
whole_call(s::Site) = whole_at(s, whole_taken())
whole_invoke1(s::PSpec, @nospecialize(f::Value)) = whole_run(s, Any[f])
whole_invoke2(s::PSpec, @nospecialize(f::Value), @nospecialize(a::Value)) = whole_run(s, Any[f, a])
whole_invoke3(s::PSpec, @nospecialize(f::Value), @nospecialize(a::Value), @nospecialize(b::Value)) = whole_run(s, Any[f, a, b])
whole_invoke4(s::PSpec, @nospecialize(f::Value), @nospecialize(a::Value), @nospecialize(b::Value), @nospecialize(c::Value)) = whole_run(s, Any[f, a, b, c])
whole_invoke(s::PSpec) = whole_run(s, whole_taken())
const NO_FRAME = Frame(PCode(NO_OPS, 0, Symbol[]), Any[], Any[], Any[], nothing, 0, 0)
function whole_foreign(x::PSvec)
    local n = x.v[1]::Symbol; local a = whole_taken()
    try
        local out = foreign(n, a, NO_FRAME)
        return out === NOT_OURS ? outside_call(x, a) : answer_of(out, a[1], n)
    catch e
        whole_error(e)
    end
end
whole_foreign_global(x::PSvec) = foreign_global(x)

# ---- a `try` in one -------------------------------------------------------------------------------------------------------------------------------

"What was so when it was entered, and is again where it catches."
struct Try; depth::Int; nested::Int; scope::Any; deep::Int32; end
const TRIES = Try[]
function whole_enter(scoped::Int32, @nospecialize(scope::Value))
    push!(TRIES, Try(length(STACK), NESTED[], SCOPE[], depth_now()))
    scoped == 1 && (SCOPE[] = scope)
    return boxed(length(EXCEPTIONS))
end
whole_offset(x::PRef)::Int64 = x.at + 1
whole_throw(@nospecialize(x::Value))::Nothing = throw(thrown!(PageThrow(x)))
whole_leave(n::Int32)::Nothing = (for _ in 1:n; SCOPE[] = pop!(TRIES).scope; end; nothing)
function whole_caught()::Nothing
    local t = pop!(TRIES)
    resize!(STACK, t.depth); NESTED[] = t.nested; SCOPE[] = t.scope; to_depth!(t.deep)
    push!(EXCEPTIONS, THROWN[]::PageThrow)
    return nothing
end
whole_exception() = last(EXCEPTIONS).value
whole_forget(@nospecialize(n::Value))::Nothing = (resize!(EXCEPTIONS, n::Int); nothing)

const WHOLE_HELPERS = Tuple{Symbol,Vector{Type},Union{Nothing,Type}}[
    (:whole_link, [Int32], Int32), (:whole_constant, [Int32], Any), (:whole_slow, [Int32], Any), (:whole_deep, [Int32], Any), (:whole_left, [Int32, Int32], nothing),
    (:whole_arg, [Value], nothing), (:whole_given, [Int32], Any), (:whole_result, [Value], nothing),
    (:whole_box_i32, [Int32, Int32], Any), (:whole_box_i64, [Int32, Int64], Any), (:whole_box_f32, [Float32], Any), (:whole_box_f64, [Float64], Any),
    (:whole_i32, [Value], Int32), (:whole_i64, [Value], Int64), (:whole_f32, [Value], Float32), (:whole_f64, [Value], Float64),
    (:whole_test, [Value], Int32), (:fast_overflows, [Int64, Int64], Int32), (:whole_global, [PBinding], Any), (:whole_undefined, [Value], nothing), (:whole_refused, [String], nothing),
    (:whole_egal, [Value, Value], Int32), (:whole_isa, [Value, Value], Int32), (:whole_assert, [Value, Value], Any), (:whole_typeof, [Value], Any),
    (:whole_part, [PObj, Int32], Any), (:whole_part_i32, [PObj, Int32], Int32), (:whole_part_i64, [PObj, Int32], Int64),
    (:whole_element, [PTuple, Int32], Any), (:whole_element_i32, [PTuple, Int32], Int32), (:whole_element_i64, [PTuple, Int32], Int64),
    (:whole_field, [Site, Value, Symbol], Any), (:whole_nth, [Value, Int64], Any), (:whole_set, [PObj, Int32, Value], nothing),
    (:whole_svec, [PSvec, Int64], Any), (:whole_svec_length, [PSvec], Int64),
    (:whole_tuple1, [Value], Any), (:whole_tuple2, [Value, Value], Any), (:whole_tuple3, [Value, Value, Value], Any), (:whole_tuple, [], Any),
    (:whole_made1, [PData, Value], Any), (:whole_made2, [PData, Value, Value], Any), (:whole_made3, [PData, Value, Value, Value], Any), (:whole_made, [PData], Any),
    (:whole_new, [Value], Any), (:whole_splatnew, [Value, PTuple], Any), (:whole_copy, [Value], Any),
    (:whole_ref, [Value], Any), (:whole_ref_at, [Value, Int64], Any), (:whole_size, [PObj, Int32], Int64), (:whole_mem_length, [PMem], Int64),
    (:whole_load, [Value, Int64], Any), (:whole_load_i32, [Value, Int64], Int32), (:whole_load_i64, [Value, Int64], Int64), (:whole_load_f64, [Value, Int64], Float64),
    (:whole_store, [Value, Int64, Value], nothing),
    (:whole_call1, [Site, Value], Any), (:whole_call2, [Site, Value, Value], Any), (:whole_call3, [Site, Value, Value, Value], Any), (:whole_call4, [Site, Value, Value, Value, Value], Any), (:whole_call, [Site], Any),
    (:whole_invoke1, [PSpec, Value], Any), (:whole_invoke2, [PSpec, Value, Value], Any), (:whole_invoke3, [PSpec, Value, Value, Value], Any), (:whole_invoke4, [PSpec, Value, Value, Value, Value], Any),
    (:whole_invoke, [PSpec], Any), (:whole_foreign, [PSvec], Any), (:whole_foreign_global, [PSvec], Any),
    (:whole_enter, [Int32, Value], Any), (:whole_leave, [Int32], nothing), (:whole_caught, [], nothing), (:whole_exception, [], Any), (:whole_forget, [Value], nothing),
    (:whole_offset, [PRef], Int64), (:whole_throw, [Value], nothing), (:whole_put, [Value, Int64, Value], nothing)]
