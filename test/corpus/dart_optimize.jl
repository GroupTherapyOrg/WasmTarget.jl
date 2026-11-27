# dart's tests/language/optimize/, its behavior ported with native Julia as the answer (test/dart_tests.toml): each
# test is a regression of a dart VM or dart2js optimisation (inlining, deoptimisation, bailouts, code motion), and
# its checks are a computation whose answer Julia decides. A dart variable typed dynamic that holds two classes is a
# Julia Union of the two; a dart class extended by another is an abstract Julia type with a concrete one each; a
# setter is a method; dart's null is nothing. A warm-up loop the dart test runs to trigger an optimisation is kept
# where its iterations change state. Each case packs its checks into one Int64, a bit per check, every value made
# at run time from x (x is 1 in every registration).

_dop_bits(v::Vector{Bool})::Int64 = (local r = 0; for k in 1:length(v); r |= Int64(v[k]) << (k - 1); end; r)

# allocation_sinking_inlining_test.dart: a method of either class increments or decrements a new object's field
mutable struct _DopC
    f::Int64
end
struct _DopA end
struct _DopB end
_dop_foo(::_DopA, c::_DopC)::Int64 = (c.f += 1)
_dop_foo(::_DopB, c::_DopC)::Int64 = (c.f -= 1)
_dop_test(obj::Union{_DopA,_DopB})::Int64 = _dop_foo(obj, _DopC(0))
function _dop_allocation_sinking(x::Int64)::Int64
    local a::Union{_DopA,_DopB} = x > 0 ? _DopA() : _DopB()
    local b::Union{_DopA,_DopB} = x > 0 ? _DopB() : _DopA()
    local r1, r2 = _dop_test(a) == 1, _dop_test(b) == -1
    for i in 1:20
        _dop_test(a)
    end
    return _dop_bits(Bool[r1, r2, _dop_test(a) == 1, _dop_test(b) == -1])
end

# bailout2_test.dart: a[a.length] on an object whose length and index operator both answer 42
struct _DopL end
_dop_length(::_DopL)::Int64 = 42
_dop_index(::_DopL, i::Int64)::Int64 = 42
_dop_b2foo(a::_DopL)::Int64 = _dop_index(a, _dop_length(a))
function _dop_bailout2(x::Int64)::Int64
    local ok = true
    for i in 0:9
        ok &= _dop_b2foo(_DopL()) == 41 + x
    end
    return Int64(ok)
end

# bailout3_test.dart: a map's absent key reads as null, never 0; a loop's stores leave it one entry
function _dop_b3bar(a::Dict{Int64,Int64})::Dict{Int64,Int64}
    get(a, 0, nothing) == 0 && error("0")
    for i in 0:9
        a[0] = 42
    end
    return a
end
function _dop_bailout3(x::Int64)::Int64
    local a = Dict{Int64,Int64}()
    _dop_b3bar(a)
    get(a, 0, nothing) == 0 && error("0")
    return Int64(length(_dop_b3bar(a)) == x)
end

# bailout4_test.dart: an index operator answering 42 in three nested loops, run eight times
struct _DopIdx end
_dop_at(::_DopIdx, i::Int64)::Int64 = 42
function _dop_bailout4(x::Int64)::Int64
    local a, count, ok = _DopIdx(), 0, true
    for i in 0:1, j in 0:1, k in 0:1
        ok &= _dop_at(a, i + j + k) == 42
        count += x
    end
    return _dop_bits(Bool[ok, count == 8])
end

# bailout5_test.dart, bailout6_test.dart, bailout7_test.dart: a global that is a list or a map, read at key 0
# (a map's absent key null), through loops that skip a map element and stop at null or a number
const _DopG = Union{Vector{Int64},Dict{Int64,Int64}}
const _DopArr = Union{Vector{Union{Nothing,Int64}},Dict{Int64,Int64}}
_dop_g0(g::Vector{Int64})::Union{Nothing,Int64} = g[1]
_dop_g0(g::Dict{Int64,Int64})::Union{Nothing,Int64} = get(g, 0, nothing)
_dop_a0(a::Vector{Union{Nothing,Int64}})::Union{Nothing,Int64} = a[1]
_dop_a0(a::Dict{Int64,Int64})::Union{Nothing,Int64} = get(a, 0, nothing)
_dop_b5init(g::_DopG)::_DopArr = _dop_g0(g) === nothing ? Union{Nothing,Int64}[nothing] : Dict{Int64,Int64}()
function _dop_b5bar(g::_DopG)::Union{Nothing,Int64}
    local array = _dop_b5init(g)
    while true
        local element = _dop_a0(array)
        element isa AbstractDict && continue
        element === nothing && break
    end
    return _dop_g0(g)
end
function _dop_b5baz(g::_DopG)::Union{Nothing,Int64}
    while true
        local element = _dop_b5bar(g)
        element === nothing && return _dop_g0(g)
        element isa AbstractDict && continue
        element isa Number && break
    end
    return _dop_g0(g)
end
function _dop_bailout5(x::Int64)::Int64
    local v = Bool[]
    local g1::_DopG = Int64[x]
    for i in 0:1
        push!(v, _dop_b5baz(g1) === x, _dop_b5bar(g1) === x)
    end
    local g2::_DopG = Dict{Int64,Int64}()
    for i in 0:1
        push!(v, _dop_b5baz(g2) === nothing, _dop_b5bar(g2) === nothing)
    end
    (g2::Dict{Int64,Int64})[0] = 42 * x
    for i in 0:1
        push!(v, _dop_b5baz(g2) === 42, _dop_b5bar(g2) === 42)
    end
    return _dop_bits(v)
end
function _dop_b6foo(array::_DopG, global_::Union{Nothing,Int64,Dict{Int64,Int64}})::Union{Nothing,Int64}
    while true
        local element = global_
        element isa AbstractDict && continue
        element isa Number && break
    end
    return _dop_g0(array)
end
function _dop_bailout6(x::Int64)::Int64
    local v = Bool[]
    local global_::Union{Nothing,Int64,Dict{Int64,Int64}} = 42 * x
    local array::_DopG = Int64[42]
    for i in 0:1
        push!(v, _dop_b6foo(array, global_) === 42)
    end
    local m = Dict{Int64,Int64}()
    m[0] = 42
    array = m
    for i in 0:1
        push!(v, _dop_b6foo(array, global_) === 42)
    end
    return _dop_bits(v)
end
function _dop_b7init(g::_DopG)::_DopArr
    _dop_g0(g) === nothing && return Union{Nothing,Int64}[2]
    local map = Dict{Int64,Int64}()
    map[0] = 2
    return map
end
function _dop_b7bar(g::_DopG)::Union{Nothing,Int64}
    local array = _dop_b7init(g)
    local element::Union{Nothing,Int64} = nothing
    while true
        element = _dop_a0(array)
        element isa AbstractDict && continue
        element === nothing && break
        element != 2 || break
    end
    return _dop_g0(g)
end
function _dop_bailout7(x::Int64)::Int64
    local v = Bool[]
    local g::_DopG = Int64[2 * x]
    for i in 0:1
        push!(v, _dop_b7bar(g) === 2)
    end
    local m = Dict{Int64,Int64}()
    m[0] = 2 * x
    g = m
    for i in 0:1
        push!(v, _dop_b7bar(g) === 2)
    end
    return _dop_bits(v)
end

# bailout_container_type_test.dart: a phi of a list and an empty list, the empty one taken
function _dop_bailout_container(x::Int64)::Int64
    local a, b = Int64[1, 2, 3], Int64[]
    local phi = x < 0 ? a : b
    return Int64(length(phi) == 0)
end

# bailout_test.dart: a subclass's method calls its superclass's through super (Julia's invoke), the overriding
# one never reached, and an object whose + returns itself counts the calls
mutable struct _DopCounter
    value::Int64
end
abstract type _DopBA end
struct _DopBA1 <: _DopBA end
struct _DopBB <: _DopBA end
_dop_bfoo(::_DopBA, c::_DopCounter)::Nothing = (c.value += 1; nothing)
_dop_bfoo(::_DopBB, c::_DopCounter)::Nothing = (c.value += 1; error("Should never reach B.foo"))
_dop_bbar(b::_DopBB, c::_DopCounter)::Nothing = invoke(_dop_bfoo, Tuple{_DopBA,_DopCounter}, b, c)
function _dop_bailout(x::Int64)::Int64
    local c = _DopCounter(x - 1)
    while c.value != 0
        _dop_bfoo(_DopBA1(), c)
        _dop_bfoo(_DopBB(), c)
    end
    _dop_bbar(_DopBB(), c)
    return Int64(c.value == x)
end

# code_motion_crash_test.dart: a final field initialised from a list's element, read twice around calls, and a
# plain field read twice
struct _DopCmA_ end
struct _DopCmB end
_dop_cm_foo(::_DopCmB)::Nothing = nothing
_dop_cm_bar(::_DopCmB)::Nothing = nothing
mutable struct _DopCm
    const final_field::_DopCmB
    field::Int64
end
_dop_cm_new(x::Int64) = _DopCm((_DopCmA_(), _DopCmB(), x)[2], 2 * x)
function _dop_code_motion(x::Int64)::Int64
    local a = _dop_cm_new(x)
    local b, d = a.final_field, a.field
    _dop_cm_bar(b)
    local c = a.final_field
    _dop_cm_foo(c)
    local e = a.field
    return Int64(d + e == 4)
end

# constant_fold_equals_test.dart: a variable holding a string then an int, compared to each
function _dop_constant_fold_equals(x::Int64)::Int64
    local a::Union{String,Int64} = string("fo", 'o')
    local ok = true
    for i in 0:9
        ok &= i == 0 ? a === "foo" : a == 2
        a = 2 * x
    end
    return Int64(ok)
end

# constant_propagation_phis_test.dart: a key's value found by a backward search of a constant list
function _dop_index_of(keys::Vector{String}, key::String)::Int64
    for i in length(keys):-1:1
        keys[i] == key && return i
    end
    return -1
end
function _dop_key2value(keys::Vector{String}, values::Vector{String}, key::String)::Union{Nothing,String}
    local index = _dop_index_of(keys, key)
    return index == -1 ? nothing : values[index]
end
function _dop_constant_propagation_phis(x::Int64)::Int64
    local keys, values = String["keyA"], String[string('a')]
    local ok = true
    for i in 1:20
        local ref = _dop_key2value(keys, values, keys[x])
        ok &= (ref === nothing ? "-" : ref) == "a"
    end
    return Int64(ok)
end

# critical_edge_test.dart and critical_edge2_test.dart: a scan for ':' that breaks at code unit 1234
function _dop_parse1(uri::String)::String
    local index, char = 0, -1
    while index < 1000
        char = Int64(codeunit(uri, index + 1))
        char == 1234 && break
        char == 0x3A && return "good"
        index += 1
    end
    return "bad"
end
function _dop_parse2(uri::String)::String
    local index, char, state = 0, -1, 0
    while true
        char = Int64(codeunit(uri, index + 1))
        if char == 1234
            state = index == 0 ? 1 : 2
            break
        end
        char == 0x3A && return "good"
        index += 1
    end
    return "bad"
end
_dop_critical_edge(x::Int64)::Int64 = (local s = string("dart", ':', "_foreign_helper", x);
    _dop_bits(Bool[_dop_parse2(s) == "good", _dop_parse1(s) == "good"]))

# dead_field_access_test.dart: a function reading a field it discards answers its constant
mutable struct _DopFoo
    field::Int64
end
@noinline _dop_get_field(o::_DopFoo)::Int64 = (o.field; 34)
_dop_dead_field_access(x::Int64)::Int64 = Int64(_dop_get_field(_DopFoo(10 * x)) == 34)

# deopt_inlined_function_lazy_test.dart: a call reached only for a negative argument, inside a try, and the
# result assigned after it
_dop_call_native(x::Int64)::Int64 = (local r = 0; try; r = x + 9223372036854775807; finally; end; r)
_dop_dl_bar(x::Int64)::Int64 = (x < 0 && _dop_call_native(x); x = 42; x)
_dop_dl_foo(x::Int64)::Int64 = _dop_dl_bar(x)
function _dop_deopt_inlined_lazy(x::Int64)::Int64
    local r1 = _dop_dl_foo(x) == 42
    for i in 1:20
        _dop_dl_foo(7)
    end
    return _dop_bits(Bool[r1, _dop_dl_foo(x + 1) == 42, _dop_dl_foo(-x) == 42])
end

# deopt_inlined_function_test.dart: a call on an object of either class inside an inlined function
struct _DopDa end
struct _DopDb end
_dop_deopt_here(::_DopDa)::Int64 = 1
_dop_deopt_here(::_DopDb)::Int64 = 2
_dop_di_bar(x::Int64, obj::Union{_DopDa,_DopDb})::Int64 = (x = 42; _dop_deopt_here(obj); x)
_dop_di_foo(x::Int64, obj::Union{_DopDa,_DopDb})::Int64 = _dop_di_bar(x, obj)
function _dop_deopt_inlined(x::Int64)::Int64
    local obj::Union{_DopDa,_DopDb} = x > 0 ? _DopDa() : _DopDb()
    local r1 = _dop_di_foo(x, obj) == 42
    for i in 1:2000
        _dop_di_foo(7, obj)
    end
    local r2 = _dop_di_foo(2, obj) == 42
    obj = x > 0 ? _DopDb() : _DopDa()
    return _dop_bits(Bool[r1, r2, _dop_di_foo(3, obj) == 42])
end

# deopt_lazy_finalization_test.dart: a loop summing a method that a sub-subclass overrides
abstract type _DopLA end
abstract type _DopLAa <: _DopLA end
struct _DopLA1 <: _DopLA end
struct _DopLB <: _DopLAa end
_dop_lfoo(::_DopLA)::Int64 = 2
_dop_lfoo(::_DopLB)::Int64 = -2
function _dop_lloop(a::_DopLA)::Int64
    local sum = 0
    for i in 0:9999
        sum += _dop_lfoo(a)
    end
    return sum
end
_dop_deopt_lazy_finalization(x::Int64)::Int64 = (local a, b = _DopLA1(), _DopLB(); _dop_lloop(a); _dop_lloop(b);
    _dop_bits(Bool[_dop_lloop(a) == 20000 * x, _dop_lloop(b) == -20000 * x]))

# deopt_no_feedback_test.dart: an indexed store's value, and a local incremented, on a branch first not taken
_dop_store_indexed(a::Vector{Union{Nothing,Int64}}, i::Int64, v::Int64, flag::Bool)::Int64 =
    flag ? (a[i + 1] = v) : (a[i + 1] = i)
_dop_incr_local(a::Int64, flag::Bool)::Int64 = flag ? (a += 1; a) : -1
function _dop_deopt_no_feedback(x::Int64)::Int64
    local a = Vector{Union{Nothing,Int64}}(nothing, 10)
    local ok1 = true
    for i in 0:19
        ok1 &= _dop_store_indexed(a, 3 * x, 888, false) == 3 && a[4] === 3
    end
    local r = _dop_store_indexed(a, 3 * x, 888, true)
    local ok2 = true
    for i in 0:19
        ok2 &= _dop_incr_local(10 * x, false) == -1
    end
    return _dop_bits(Bool[ok1, r == 888 && a[4] === 888, ok2, _dop_incr_local(10 * x, true) == 11])
end

# deopt_smi_op_test.dart: a product and a negation past a small integer's range (Int64 arithmetic wraps, as dart's;
# dart's hex literals 0x3fffffffffffffff, 0x40000000 and 0x4000000000000000 written in decimal, since Julia's are unsigned)
_dop_test_mul(h::Int64)::Int64 = (local r = 0; for i in 0:2; r = h * 100000; end; r)
_dop_test_neg(h::Int64)::Int64 = (local r = 0; for i in 0:2; r = -h; end; r)
_dop_deopt_smi_op(x::Int64)::Int64 = _dop_bits(Bool[_dop_test_mul(10x) == 1000000,
    _dop_test_mul(1000000x) == 100000000000, _dop_test_mul(4611686018427387903 * x) == 100000 * 4611686018427387903,
    _dop_test_neg(10x) == -10, _dop_test_neg(-1073741824 * x) == 1073741824,
    _dop_test_neg(-4611686018427387904 * x) == 4611686018427387904])

# deoptimized_function_on_stack_test.dart: a recursive sum of a method over a list of two classes
struct _DopSa end
struct _DopSb end
_dop_sfoo(::_DopSa)::Int64 = 1
_dop_sfoo(::_DopSb)::Int64 = 2
function _dop_scall(a::Vector{Union{_DopSa,_DopSb}}, n::Int64)::Int64
    if n < length(a)
        local sum = _dop_scall(a, n + 1)
        for i in n:length(a)-1
            sum += _dop_sfoo(a[i + 1])
        end
        return sum
    end
    return 0
end
function _dop_deoptimized_on_stack(x::Int64)::Int64
    local w = Union{_DopSa,_DopSb}[_DopSa(), _DopSa(), _DopSa(), _DopSa()]
    local res = 0
    for i in 0:19
        res = _dop_scall(w, x - 1)
    end
    local r = Union{_DopSa,_DopSb}[_DopSa(), _DopSa(), _DopSb(), _DopSa(), _DopSb(), _DopSb()]
    return _dop_bits(Bool[res == 10, _dop_scall(r, x - 1) == 35])
end

# hoisting_checked_mode_assert_test.dart: a loop that never runs leaves its double local unassigned
_dop_hoist(x::Union{Float64,Int64}, n::Int64)::Int64 = (local z = 0.0; for i in 0:n-1; z = Float64(x); end; 0)
_dop_hoisting(x::Int64)::Int64 = _dop_bits(Bool[_dop_hoist(Float64(x), 10) == 0, _dop_hoist(2x, 0) == 0])

# inferrer_closure_test.dart: a closure read through a getter, called on an int, prints it
_dop_closure_get(f::F) where {F} = f
_dop_inferrer_closure(x::Int64)::Int64 = Int64(_dop_closure_get((a::Int64) -> string(a))(42x) == "42")

# inferrer_named_parameter_test.dart: an omitted named parameter is null, no String
@noinline _dop_np_foo(; path::Union{Nothing,String} = nothing) = path
_dop_inferrer_named_parameter(x::Int64)::Int64 =
    _dop_bits(Bool[_dop_np_foo(path = string(42x)) == "42", !(_dop_np_foo() isa String)])

# inferrer_synthesized_constructor_test.dart: an optional field parameter given, A(42).x + 42
struct _DopSynA
    x::Union{Int64,String}
end
_DopSynA() = _DopSynA("foo")
_dop_inferrer_synthesized(x::Int64)::Int64 = Int64((_DopSynA(42x).x::Int64) + 42 == 84)

# inline_argument_test.dart: an argument field++ is the field's old value, the field incremented
mutable struct _DopIa
    field::Int64
end
_dop_ia_foo(b::Int64)::Bool = b == 0 && b == 0
_dop_ia_bar(a::_DopIa)::Bool = (local old = a.field; a.field += 1; _dop_ia_foo(old))
_dop_inline_argument(x::Int64)::Int64 = (local a = _DopIa(x - 1); _dop_bits(Bool[_dop_ia_bar(a), a.field == x]))

# inline_closure_with_constant_arguments_test.dart: a local closure on constant arguments
function _dop_prime_for_smis(b::Bool)::Int64
    local smi_op = (a, c) -> a + c
    return b ? smi_op(1, 2) : Int64(smi_op(true, false))
end
_dop_inline_closure_constants(x::Int64)::Int64 = (local ok = true; for i in 0:19; ok &= _dop_prime_for_smis(x > 0) == 3; end; Int64(ok))

# inline_conditional_test.dart: a function argument is a Function, so foo answers null (the call on the result,
# toString or hashCode of an Object, is not ported: Julia's string of a struct prints its type)
_dop_ic_foo(c::F) where {F} = c isa Function ? nothing : c
_dop_inline_conditional(x::Int64)::Int64 = Int64(_dop_ic_foo(_dop_bits) === nothing && _dop_ic_foo(x) === x)

# inline_effect_context_test.dart, inline_test_context_test.dart, inline_value_context_test.dart: a field read of
# an object of either class inside an inlined call, used for effect, as a test and as a value
mutable struct _DopXa
    x::Int64
end
mutable struct _DopXb
    x::Int64
end
_DopXa() = _DopXa(1)
_DopXb() = _DopXb(0)
_dop_x_bar_int(o::Union{_DopXa,_DopXb})::Int64 = o.x > 0 ? 1 : 0
_dop_x_bar_bool(o::Union{_DopXa,_DopXb})::Bool = o.x > 0
_dop_effect_foo(o::Union{_DopXa,_DopXb})::Int64 = (_dop_x_bar_int(o); 1)
_dop_test_foo(o::Union{_DopXa,_DopXb})::Int64 = _dop_x_bar_bool(o) ? 1 : 0
_dop_value_foo(o::Union{_DopXa,_DopXb})::Int64 = _dop_x_bar_int(o) > 0 ? 1 : 0
function _dop_inline_contexts(x::Int64)::Int64
    local sums = Int64[0, 0, 0]
    local o::Union{_DopXa,_DopXb} = x > 0 ? _DopXa() : _DopXb()
    for i in 0:19
        sums[1] += _dop_effect_foo(o); sums[2] += _dop_test_foo(o); sums[3] += _dop_value_foo(o)
    end
    o = x > 0 ? _DopXb() : _DopXa()
    sums[1] += _dop_effect_foo(o); sums[2] += _dop_test_foo(o); sums[3] += _dop_value_foo(o)
    return _dop_bits(Bool[sums[1] == 21, sums[2] == 20, sums[3] == 20])
end

# inline_getter_test.dart: an inlined getter of a field set by three classes' constructors
abstract type _DopGA end
struct _DopGA1 <: _DopGA
    f::Int64
end
struct _DopGB <: _DopGA
    f::Int64
end
struct _DopGC <: _DopGA
    f::Int64
end
_DopGB() = _DopGB(2)
_DopGC() = _DopGC(10)
_dop_gfoo(a::_DopGA)::Int64 = a.f
function _dop_inline_getter(x::Int64)::Int64
    local a, b = _DopGA1(x), _DopGB()
    local sum = 0
    for i in 0:19
        sum += _dop_gfoo(a); sum += _dop_gfoo(b)
    end
    sum += _dop_gfoo(_DopGC())
    return Int64(sum == 70)
end

# inline_in_for_initializer_and_bailout_test.dart: a for loop's initialiser an inlined call indexing a list
_dop_inline_me(a::Union{Int64,Vector{Int64}})::Int64 = a isa Int64 ? a : a[1]
function _dop_inline_in_for_initializer(x::Int64)::Int64
    local a::Union{Int64,Vector{Int64}} = Int64[42x]
    local i = _dop_inline_me(a)
    while i < 42
        i += 1
    end
    return Int64(i == 42)
end

# inline_super_test.dart with inline_super_part.dart: a subclass's constructor reaching its grandparent's through
# its parent's, which makes the field (Julia: the subtype's constructor makes it)
struct _DopPercept end
abstract type _DopActor end
abstract type _DopLivingActor <: _DopActor end
struct _DopPlayer <: _DopLivingActor
    percept::_DopPercept
end
_DopPlayer() = _DopPlayer(_DopPercept())
_dop_inline_super(x::Int64)::Int64 = Int64(_DopPlayer().percept isa _DopPercept && x > 0)

# inline_throw_test.dart: a throw in every expression and statement position, and whether a call before it ran
mutable struct _DopCalled
    v::Bool
end
_dop_kast(s::String) = throw(s)
_dop_me_true(st::_DopCalled)::Bool = (st.v = true; true)
_dop_me_false(st::_DopCalled)::Bool = (st.v = true; false)
_dop_me(st::_DopCalled)::Nothing = (st.v = true; nothing)
function _dop_throws(f::F, st::_DopCalled)::Bool where {F}
    try
        f(st)
    catch
        return true
    end
    return false
end
_dop_call_then_throw(f::F, st::_DopCalled) where {F} = (st.v = false; _dop_throws(f, st) && st.v)
_dop_call(f::F, st::_DopCalled) where {F} = (st.v = false; f(st); st.v)
_dop_no_throw(f::F, st::_DopCalled) where {F} = (st.v = false; _dop_throws(f, st) && !st.v)
_dop_ternary(a, b, c)::Nothing = nothing
struct _DopThrowConstructor
    foo::Bool
    bar::Int64
end
function _dop_expression_throws(x::Int64)::Int64
    local st = _DopCalled(false)
    local t = x > 0
    return _dop_bits(Bool[
        _dop_throws(s -> _dop_kast("hest"), st),                                     # hest
        _dop_throws(s -> (return _dop_kast("hest2")), st),                           # hest2
        (t || _dop_kast("foo")) == true,                                             # foo
        _dop_throws(s -> (!t || _dop_kast("foo")), st),                              # bar
        _dop_call(s -> (_dop_me_true(s) || _dop_kast("foo")), st),                   # barc
        _dop_call_then_throw(s -> (_dop_me_false(s) || _dop_kast("foo")), st),       # barCallThrow
        (!t ? _dop_kast("baz") : 0) == 0,                                            # baz(false)
        _dop_throws(s -> (t ? _dop_kast("baz") : 0), st),                            # baz(true)
        _dop_call(s -> (_dop_me_false(s) ? _dop_kast("baz") : 0), st),               # bazc
        _dop_call_then_throw(s -> (_dop_me_true(s) ? _dop_kast("baz") : 0), st),     # bazCallThrow
        _dop_throws(s -> (!t ? 0 : _dop_kast("baz")), st),                           # fizz(false)
        _dop_call(s -> (_dop_me_true(s) ? 0 : _dop_kast("baz")), st),                # fizzc
        _dop_call_then_throw(s -> (_dop_me_false(s) ? 0 : _dop_kast("baz")), st),    # fizzCallThrow
        _dop_throws(s -> (_dop_kast("baz") ? 0 : 1), st),                            # fuzz
        _dop_throws(s -> !_dop_kast("baz"), st),                                     # farce
        _dop_throws(s -> ~_dop_kast("baz"), st),                                     # unary
        _dop_call_then_throw(s -> (_dop_me(s); local y = _dop_kast("boo"); y), st),  # boo
        _dop_throws(s -> throw(_dop_kast("yo")), st),                                # yo
        _dop_throws(s -> 5 * _dop_kast("bin"), st),                                  # bin
        _dop_call_then_throw(s -> (_dop_me(s), _dop_kast("binct")), st),             # binCallThrow
        _dop_throws(s -> (local v = Int64[0]; v[_dop_kast("hoo")] = 0), st),         # hoo
        _dop_throws(s -> (local k = _dop_kast("switcheroo"); k == 0 && _dop_me(s)), st), # switcheroo
        _dop_throws(s -> string("inter", _dop_kast("tada!"), "pole"), st),           # interpole
        _dop_call_then_throw(s -> string("inter", _dop_me_true(s), "...", _dop_kast("tada!"), "pole"), st), # interpoleCallThrow
        _dop_throws(s -> _dop_ternary(0, _dop_kast("call1"), 1), st),                # call1
        _dop_throws(s -> _dop_ternary(_dop_kast("call2"), 0, 1), st),                # call2
        _dop_throws(s -> _dop_ternary(0, 1, _dop_kast("call3")), st),                # call3
        _dop_call_then_throw(s -> _dop_ternary(_dop_me(s), _dop_kast("call1"), 1), st),   # call1c
        _dop_call_then_throw(s -> _dop_ternary(_dop_me_true(s), 1, _dop_kast("call3")), st), # call3c
        _dop_call_then_throw(s -> _dop_ternary(0, _dop_me_true(s), _dop_kast("call3")), st), # call4c
        _dop_throws(s -> (local y = _dop_kast("sendSet"); y), st),                   # sendSet
        _dop_call_then_throw(s -> (local y, z = _dop_me(s), _dop_kast("sendSet"); z), st), # sendSetCallThrow
        _dop_throws(s -> _dop_kast("isSend") isa Int64, st),                         # isSend
        _dop_call_then_throw(s -> _DopThrowConstructor(_dop_me_true(s), _dop_kast("ThrowConstructor")), st), # throwConstructor
        _dop_call_then_throw(s -> (local l = Bool[]; push!(l, _dop_me_true(s)); push!(l, _dop_kast("cascade")); l), st), # cascade
    ])
end
# the loops: dart's do-while is Julia's while true with the condition last, a C for loop its init, a while on its
# condition, its body and its step
function _dop_loop_throws(x::Int64)::Int64
    local st = _DopCalled(false)
    return _dop_bits(Bool[
        _dop_no_throw(s -> (while _dop_kast("vile"); _dop_me(s); end), st),                                   # vile
        _dop_call_then_throw(s -> (local y = 0; while true; _dop_me(s); y = 1; _dop_kast("vile") || break; end; y), st), # dovile
        _dop_call(s -> (local y = 0; while true; _dop_me(s); y = 1; break; end; y), st),                     # dovileBreak
        _dop_call_then_throw(s -> (local y = 0; while true; _dop_me(s); y = 1; _dop_kast("vile") || break; end; y), st), # dovileContinue
        (local s0 = _DopCalled(false); local y0 = x; while true; _dop_me(s0); y0 == 1 && break; _dop_kast("vile") || break; end; y0 == 1), # dovileBreakContinue(1)
        _dop_call_then_throw(s -> (_dop_me(s); _dop_kast("faar"); while (s.v = false); s.v = false; end), st),  # faar1
        _dop_call_then_throw(s -> (_dop_me(s); while _dop_kast("faar"); s.v = false; s.v = false; end), st),   # faar2
        _dop_call_then_throw(s -> (while true; _dop_me(s); _dop_kast("faar"); end; s.v = false), st),          # faar3
        _dop_call_then_throw(s -> (_dop_me(s); _dop_kast("faar"); while (s.v = false); s.v = false; continue; end), st), # faar4
        _dop_call_then_throw(s -> (_dop_me(s); while _dop_kast("faar"); s.v = false; s.v = false; end), st),   # faar5
        _dop_call_then_throw(s -> (while true; _dop_me(s); _dop_kast("faar"); end; s.v = false), st),          # faar6
        _dop_call_then_throw(s -> (_dop_me(s); _dop_kast("faar"); while (s.v = false); s.v = false; break; end), st), # faar7
        _dop_call_then_throw(s -> (_dop_me(s); while _dop_kast("faar"); s.v = false; break; end), st),         # faar8
        _dop_call(s -> (while true; _dop_me(s); break; end; nothing), st),                                     # faar9
    ])
end

# isempty_test.dart: isEmpty of a string and of a list
_dop_isempty(x::Int64)::Int64 = (local s, l = string("ab", 'c'), Int64[123, 12345, 765 * x];
    local ok = true; for i in 0:19; ok &= !isempty(s) && !isempty(l); end; Int64(ok))

# licm_test.dart: a loop's two nested breaks, each after a sum
function _dop_licm(x::Int64)::Int64
    local sum, foo, bar = 0, x - 1, x
    while true
        if 0 == foo
            sum += 2
            if 1 == bar
                sum += 3
                break
            end
            break
        end
    end
    return Int64(sum == 5)
end

# licm3_test.dart: a field read cast to int, summed three times
mutable struct _DopZ
    z::Int64
end
_dop_lfoo3(o::_DopZ)::Int64 = (local r = 0; for i in 0:2; r += o.z; end; r)
_dop_licm3(x::Int64)::Int64 = (local a = _DopZ(3x); for i in 1:10000; _dop_lfoo3(a); end; Int64(_dop_lfoo3(a) == 9))

# lists_test.dart: a growable, a fixed-size and a constant list, each indexed
function _dop_lists(x::Int64)::Int64
    local ok = true
    for i in 0:19
        local a, b, c = Int64[], Vector{Union{Nothing,Int64}}(nothing, 10), Int64[1, 2, 3, 4]
        push!(a, 4x); b[1] = 5
        local v = c[2x + 1]
        ok &= a[1] == 4 && b[1] === 5 && c[2] == 2 && v == c[2x + 1]
    end
    return Int64(ok)
end

# pure_function_test.dart and pure_function2_test.dart: calls that add to a trace are kept in order, and their
# results traced
_dop_pf_foo(trace::Vector{Union{Bool,String}})::String = (push!(trace, "foo"); "foo")
_dop_pf_bar(trace::Vector{Union{Bool,String}})::String = (push!(trace, "bar"); "bar")
_dop_confuse(f::F, x::Int64) where {F} = x == 42 ? f : f
_dop_pf_add(trace::Vector{Union{Bool,String}}, s::String)::Nothing = (push!(trace, s); nothing)
struct _DopPA
    x::Nothing
    y::Nothing
end
_dop_pa_string(::_DopPA)::String = "a"
function _dop_pure_function(x::Int64)::Int64
    local trace = Union{Bool,String}[]
    local f, b = _dop_confuse(_dop_pf_foo, x), _dop_confuse(_dop_pf_bar, x)
    local t1 = f(trace)
    local t2 = b(trace)
    local t3 = t2 === "foo"
    push!(trace, t1); push!(trace, t3); push!(trace, t3)
    local trace1 = Union{Bool,String}[]
    local u1, u2 = _dop_pf_add(trace1, "foo"), _dop_pf_add(trace1, "bar")
    push!(trace1, _dop_pa_string(_DopPA(u1, u2)))
    return _dop_bits(Bool[trace == Union{Bool,String}["foo", "bar", "foo", false, false],
        trace1 == Union{Bool,String}["foo", "bar", "a"]])
end

# redundant_array_load_test.dart: a list element incremented between two loads of it
_dop_ral1(a::Vector{Int64})::Int64 = (local y = a[2]; a[1] += 1; a[1] + y + a[3])
_dop_ral2(a::Vector{Int64})::Int64 = a[3] + a[3]
function _dop_redundant_array_load(x::Int64)::Int64
    local a = Int64[0, 2x, 3]
    for i in 0:19
        _dop_ral1(a); _dop_ral2(a)
    end
    return _dop_bits(Bool[_dop_ral1(a) == 26, _dop_ral2(a) == 6])
end

# setter_test.dart: implicit setters of a field and of a subclass's inherited one, and explicit setters whose
# getter answers 10 (a setter here a method; the result of an assignment its value)
abstract type _DopSA end
mutable struct _DopSA1 <: _DopSA
    field::Int64
end
mutable struct _DopSB <: _DopSA
    field::Int64
end
mutable struct _DopSX
    p_field::Int64
end
mutable struct _DopSY
    field::Int64
end
_dop_set_field!(a::Union{_DopSA1,_DopSB,_DopSY}, v::Int64)::Int64 = (a.field = v)
_dop_field_of(a::Union{_DopSA1,_DopSB,_DopSY})::Int64 = a.field
_dop_set_field!(a::_DopSX, v::Int64)::Int64 = (a.p_field = v; v)
_dop_field_of(a::_DopSX)::Int64 = 10
_dop_maybe_set(a::_DopSA1, v::Int64, set_it::Bool)::Int64 = set_it ? _dop_set_field!(a, v) : -1
function _dop_setter(x::Int64)::Int64
    local v = Bool[]
    local a, b = _DopSA1(0), _DopSB(0)
    local ok = true
    for i in 0:19; _dop_set_field!(a, 5x); ok &= a.field == 5; end
    _dop_set_field!(b, 6x); ok &= b.field == 6
    for i in 0:19; _dop_set_field!(a, 7x); ok &= a.field == 7; end
    _dop_set_field!(b, 8x); ok &= b.field == 8
    push!(v, ok)                                                         # sameImplicitSetter
    local c = _DopSA1(0); ok = true
    for i in 0:19; ok &= _dop_maybe_set(c, 5x, false) == -1 && c.field == 0; end
    ok &= _dop_maybe_set(c, 5x, true) == 5 && c.field == 5
    for i in 0:19; ok &= _dop_maybe_set(c, 6x, true) == 6 && c.field == 6; end
    push!(v, ok)                                                         # setterNoFeedback
    local sx = _DopSX(0); ok = true
    for i in 0:19; ok &= _dop_set_field!(sx, 3x) == 3 && sx.p_field == 3; end
    _dop_set_field!(sx, 0)
    for i in 0:19; _dop_set_field!(sx, _dop_field_of(sx) + 1); end
    push!(v, ok && sx.p_field == 11)                                     # sameNotImplicitSetter
    local y = _DopSY(0); ok = true
    for i in 0:19; ok &= _dop_set_field!(a, 5x) == 5 && a.field == 5 && _dop_set_field!(y, 6x) == 6 && y.field == 6; end
    push!(v, ok)                                                         # multiImplicitSetter
    local z = _DopSX(0); ok = true
    for i in 0:19; ok &= _dop_set_field!(y, 8x) == 8 && y.field == 8 && _dop_set_field!(z, 12x) == 12 && z.p_field == 12; end
    local a2 = _DopSA1(0)
    push!(v, ok && _dop_set_field!(a2, 11x) == 11 && a2.field == 11)     # multiNotImplicitSetter
    return _dop_bits(v)
end

# string_charat_test.dart: a string's character at an index, of a one-byte, a two-byte and a three-code-point
# string, and an index past the end throws (dart's s[i] a UTF-16 code unit; Julia's i-th character, the same for
# these strings' code points, all below U+10000)
_dop_charat(s::String, i::Int64)::String = string(s[nextind(s, 0, i + 1)])
_dop_charat_throws(s::String, i::Int64)::Bool = (try; _dop_charat(s, i); catch; return true; end; false)
function _dop_string_charat(x::Int64)::Int64
    local a, b, c = string("ab", 'c'), string('ø', "bc"), string(Char(123x), Char(456), Char(789))
    return _dop_bits(Bool[_dop_charat(a, 0) == "a", _dop_charat(a, 1) == "b", _dop_charat(a, 2) == "c",
        _dop_charat_throws(a, 3), _dop_charat("abc", x - 1) == "a", _dop_charat_throws("abc", 3x),
        _dop_charat(b, 0) == "ø", _dop_charat(b, 1) == "b", _dop_charat(b, 2) == "c", _dop_charat_throws(b, 3),
        _dop_charat(c, 0) == string(Char(123)), _dop_charat(c, 1) == string(Char(456)),
        _dop_charat(c, 2) == string(Char(789)), _dop_charat_throws(c, 3), _dop_charat_throws(a, 3x)])
end

# string_charcodeat_test.dart: a string's code unit at an index and their sum (dart's codeUnitAt; Julia's code
# point, the same below U+10000); dart's two checks of an int receiver, which has no length, are not ported
_dop_code_at(s::String, j::Int64)::Int64 = Int64(s[nextind(s, 0, j + 1)])
_dop_code_sum(s::String)::Int64 = (local r = 0; for i in 0:length(s)-1; r += _dop_code_at(s, i); end; r)
function _dop_string_charcodeat(x::Int64)::Int64
    local one_byte, two_byte = string("hes", 't'), string('h', Char(8233x), "ns")
    local ok = true
    for j in 0:9
        ok &= _dop_code_at(one_byte, x) == 101 && _dop_code_at(two_byte, x) == 8233 && _dop_code_at("høns", x) == 248
    end
    for j in 0:19
        ok &= _dop_code_sum(one_byte) == 436 && _dop_code_sum(two_byte) == 8562
    end
    return Int64(ok)
end

# a null or mistyped receiver throws (dart's NoSuchMethodError and TypeError): inferrer_constructor_test.dart,
# inferrer_constructor2_test.dart and inferrer_constructor3_test.dart (a field left null, + 42),
# inferrer_synthesized_constructor_test.dart (B().x + 42, its default 'foo'), dead_field_access_test.dart (a field
# of null), licm2_test.dart (null's length, after a store the loop made), licm3_test.dart (a field of an int);
# Julia's form of each is a call no method matches, a MethodError
mutable struct _DopNf
    field::Union{Nothing,Int64}
end
_dop_nf_new(test::Bool)::_DopNf = (local a = _DopNf(nothing); test && return a; a.field = 54; a)
_dop_nf_plus(a::_DopNf)::Int64 = a.field + 42
_dop_syn_plus(a::_DopSynA)::Int64 = a.x + 42
_dop_null_field(o::Union{Nothing,_DopFoo})::Int64 = (o.field; 34)
_dop_null_length(b::Union{Nothing,Vector{Int64}})::Int64 = length(b)
_dop_int_z(o::Union{Int64,_DopZ})::Int64 = o.z
function _dop_ethrows(f::F)::Bool where {F}
    try
        f()
    catch
        return true
    end
    return false
end
function _dop_receiver_errors(x::Int64)::Int64
    local a = Int64[0]
    local b::Union{Nothing,Vector{Int64}} = x > 0 ? nothing : Int64[]
    return _dop_bits(Bool[
        _dop_ethrows(() -> _dop_nf_plus(_dop_nf_new(x > 0))),
        _dop_ethrows(() -> _dop_nf_plus(_DopNf(x > 0 ? nothing : x))),
        _dop_ethrows(() -> _dop_syn_plus(_DopSynA())),
        _dop_ethrows(() -> _dop_null_field(x > 0 ? nothing : _DopFoo(x))),
        _dop_ethrows(() -> (while true; a[1] = 54; _dop_null_length(b); end)) && a[1] == 54,
        _dop_ethrows(() -> _dop_int_z(x > 0 ? 42x : _DopZ(x))),
    ])
end

_g("dart_optimize", Any[
    ("allocation_sinking_inlining", (x::Int64) -> _dop_allocation_sinking(x), Int64(1)),
    ("bailout2", (x::Int64) -> _dop_bailout2(x), Int64(1)),
    ("bailout3", (x::Int64) -> _dop_bailout3(x), Int64(1)),
    ("bailout4", (x::Int64) -> _dop_bailout4(x), Int64(1)),
    ("bailout5", (x::Int64) -> _dop_bailout5(x), Int64(1)),
    ("bailout6", (x::Int64) -> _dop_bailout6(x), Int64(1)),
    ("bailout7", (x::Int64) -> _dop_bailout7(x), Int64(1)),
    ("bailout_container_type", (x::Int64) -> _dop_bailout_container(x), Int64(1)),
    ("bailout", (x::Int64) -> _dop_bailout(x), Int64(1)),
    ("code_motion_crash", (x::Int64) -> _dop_code_motion(x), Int64(1)),
    ("constant_fold_equals", (x::Int64) -> _dop_constant_fold_equals(x), Int64(1)),
    ("constant_propagation_phis", (x::Int64) -> _dop_constant_propagation_phis(x), Int64(1)),
    ("critical_edge", (x::Int64) -> _dop_critical_edge(x), Int64(1)),
    ("dead_field_access", (x::Int64) -> _dop_dead_field_access(x), Int64(1)),
    ("deopt_inlined_function_lazy", (x::Int64) -> _dop_deopt_inlined_lazy(x), Int64(1)),
    ("deopt_inlined_function", (x::Int64) -> _dop_deopt_inlined(x), Int64(1)),
    ("deopt_lazy_finalization", (x::Int64) -> _dop_deopt_lazy_finalization(x), Int64(1)),
    ("deopt_no_feedback", (x::Int64) -> _dop_deopt_no_feedback(x), Int64(1)),
    ("deopt_smi_op", (x::Int64) -> _dop_deopt_smi_op(x), Int64(1)),
    ("deoptimized_function_on_stack", (x::Int64) -> _dop_deoptimized_on_stack(x), Int64(1)),
    ("hoisting_checked_mode_assert", (x::Int64) -> _dop_hoisting(x), Int64(1)),
    ("inferrer_closure", (x::Int64) -> _dop_inferrer_closure(x), Int64(1)),
    ("inferrer_named_parameter", (x::Int64) -> _dop_inferrer_named_parameter(x), Int64(1)),
    ("inferrer_synthesized_constructor", (x::Int64) -> _dop_inferrer_synthesized(x), Int64(1)),
    ("inline_argument", (x::Int64) -> _dop_inline_argument(x), Int64(1)),
    ("inline_closure_with_constant_arguments", (x::Int64) -> _dop_inline_closure_constants(x), Int64(1)),
    ("inline_conditional", (x::Int64) -> _dop_inline_conditional(x), Int64(1)),
    ("inline_contexts", (x::Int64) -> _dop_inline_contexts(x), Int64(1)),
    ("inline_getter", (x::Int64) -> _dop_inline_getter(x), Int64(1)),
    ("inline_in_for_initializer_and_bailout", (x::Int64) -> _dop_inline_in_for_initializer(x), Int64(1)),
    ("inline_super", (x::Int64) -> _dop_inline_super(x), Int64(1)),
    ("inline_throw_expressions", (x::Int64) -> _dop_expression_throws(x), Int64(1)),
    ("inline_throw_loops", (x::Int64) -> _dop_loop_throws(x), Int64(1)),
    ("isempty", (x::Int64) -> _dop_isempty(x), Int64(1)),
    ("licm", (x::Int64) -> _dop_licm(x), Int64(1)),
    ("licm3", (x::Int64) -> _dop_licm3(x), Int64(1)),
    ("lists", (x::Int64) -> _dop_lists(x), Int64(1)),
    ("pure_function", (x::Int64) -> _dop_pure_function(x), Int64(1)),
    ("redundant_array_load", (x::Int64) -> _dop_redundant_array_load(x), Int64(1)),
    ("setter", (x::Int64) -> _dop_setter(x), Int64(1)),
    ("string_charat", (x::Int64) -> _dop_string_charat(x), Int64(1)),
    ("string_charcodeat", (x::Int64) -> _dop_string_charcodeat(x), Int64(1)),
    ("receiver_errors", (x::Int64) -> _dop_receiver_errors(x), Int64(1)),
])
