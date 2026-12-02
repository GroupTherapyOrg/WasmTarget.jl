# dart's tests/language/unsorted/, its behavior ported with native Julia as the answer (test/dart_tests.toml). Each case
# is the dart test's program written in Julia, named by the dart file less `_test`, packing its checks into one Int64 (a
# bit per check, `_dus_bits`) or returning the program's value, every value made at run time from the argument. dart's
# Object and dynamic are Julia's Any, its null `nothing`, num Real, List Vector, a class with subclasses an abstract type
# (a Julia concrete type has none), a static member a function or global of its own name, a getter or a method a
# function of the receiver, a tear-off a closure, and a failing `as` a typeassert throwing TypeError; dart's RangeError
# is Julia's BoundsError and NoSuchMethodError Julia's MethodError. A list index is 0-based in dart, 1-based in Julia.

_dus_bits(v::Vector{Bool})::Int64 = (local r = 0; for k in 1:length(v); r |= Int64(v[k]) << (k - 1); end; r)
_dus_throws(f) = try; f(); false; catch; true; end
_dus_throws_type(f) = try; f(); false; catch e; e isa TypeError; end
_dus_throws_bounds(f) = try; f(); false; catch e; e isa BoundsError; end
_dus_throws_method(f) = try; f(); false; catch e; e isa MethodError; end
_dus_inscrutable(x::Int64)::Int64 = x == 0 ? 0 : x | _dus_inscrutable(x & (x - 1))

# ackermann_test.dart: the two-argument Ackermann-Peter function
_dus_ack(m::Int64, n::Int64)::Int64 = m == 0 ? n + 1 : (n == 0 ? _dus_ack(m - 1, 1) : _dus_ack(m - 1, _dus_ack(m, n - 1)))

# additional_interface_adds_optional_args_test.dart: B extends A implements I, where I re-declares foo() as foo([x]); B
# is abstract, so I's foo is no method; C's foo([x]) calls super.foo(), A's, by invoke; f calls b.foo(42)
abstract type _DusAiA end
abstract type _DusAiB <: _DusAiA end
struct _DusAiC <: _DusAiB end
_dus_ai_foo(a::_DusAiA) = nothing
_dus_ai_foo(c::_DusAiC, x = nothing) = invoke(_dus_ai_foo, Tuple{_DusAiA}, c)
_dus_ai_f(b::_DusAiB, n::Int64) = _dus_ai_foo(b, 42n)

# allocate_large_object_test.dart: an object of fifteen fields, and a static variable its method reads
mutable struct _DusAlo
    a::Int64
    d1::Union{Nothing,Float64}
    d2::Union{Nothing,Float64}
    d3::Union{Nothing,Float64}
    d4::Union{Nothing,Float64}
    d5::Union{Nothing,Float64}
    d6::Union{Nothing,Float64}
    d7::Union{Nothing,Float64}
    d8::Union{Nothing,Float64}
    d9::Union{Nothing,Float64}
    d10::Union{Nothing,Float64}
    d11::Union{Nothing,Float64}
    d12::Union{Nothing,Float64}
    d13::Union{Nothing,Float64}
    d14::Union{Nothing,Float64}
end
_DusAlo(a::Int64) = _DusAlo(a, nothing, nothing, nothing, nothing, nothing, nothing, nothing, nothing, nothing, nothing,
                            nothing, nothing, nothing, nothing)
const _DUS_ALO_S = Int64[0]
_dus_alo_foo() = _DUS_ALO_S[1]
_dus_alo_value(a::_DusAlo) = a.a + _dus_alo_foo()
_dus_allocate_large_object(x::Int64) = (local a = _DusAlo(x); _DUS_ALO_S[1] = 4; _dus_alo_value(a))

# allocate_test.dart: a const constructor's optional argument stored in a final field
struct _DusMyAllocate
    value_::Int64
end
_DusMyAllocate() = _DusMyAllocate(0)
_dus_get_value(m::_DusMyAllocate) = m.value_

# bind_test.dart: a method torn off its receiver, called
struct _DusBound
    k::Int64
end
_dus_run(b::_DusBound) = 42 + b.k
_dus_bind(x::Int64) = (local runner = () -> _dus_run(_DusBound(x)); runner())

# branch_canonicalization_test.dart: == on doubles, on 64-bit integers and on a class whose == is identity, each
# between two writes of a global the caller reads
const _DUS_BC_SIDE = Bool[true]
abstract type _DusBcA end
mutable struct _DusBcA0 <: _DusBcA end
mutable struct _DusBcB <: _DusBcA end
mutable struct _DusBcC <: _DusBcA end
Base.:(==)(a::_DusBcA, other::_DusBcA) = a === other
function _dus_bc_bar_double(a, b)
    _DUS_BC_SIDE[1] = false
    local result = a == b
    _DUS_BC_SIDE[1] = !_DUS_BC_SIDE[1]
    return result
end
_dus_bc_foo_double(a, b) = _dus_bc_bar_double(a, b) ? 1 : 0
function _dus_bc_bar_mint(a, b)
    _DUS_BC_SIDE[1] = false
    local result = a == b
    _DUS_BC_SIDE[1] = !_DUS_BC_SIDE[1]
    return result
end
_dus_bc_foo_mint(a, b) = _dus_bc_bar_mint(a, b) ? 1 : 0
function _dus_bc_bar_poly(a, b)
    _DUS_BC_SIDE[1] = false
    local result = a == b
    _DUS_BC_SIDE[1] = !_DUS_BC_SIDE[1]
    return result
end
_dus_bc_foo_poly(a, b) = _dus_bc_bar_poly(a, b) ? 1 : 0
function _dus_branch_canonicalization(n::Int64)::Int64
    local a = Float64(n)
    local b = n << 62
    local x, y, z = _DusBcA0(), _DusBcB(), _DusBcC()
    local c = fill(true, 6)
    for i in 0:19
        c[1] &= _dus_bc_foo_double(a, a) == 1
        c[2] &= _DUS_BC_SIDE[1]
        c[3] &= _dus_bc_foo_mint(b, 0) == 0
        c[4] &= _DUS_BC_SIDE[1]
        c[5] &= _dus_bc_foo_poly(x, x) == 1
        c[6] &= _dus_bc_foo_poly(y, x) == 0
    end
    return _dus_bits(Bool[c[1], c[2], c[3], c[4], c[5], c[6],
        _dus_bc_foo_double(z, z) == 1, _DUS_BC_SIDE[1], _dus_bc_foo_mint(z, z) == 1, _DUS_BC_SIDE[1],
        _dus_bc_foo_poly(z, z) == 1, _DUS_BC_SIDE[1]])
end

# branches_test.dart: a short-circuit `||` over 55 operands, the first true, and a never-taken branch of 55 statements
_dus_br_f()::Bool = error("Never reached")
function _dus_branches(t::Int64)::Int64
    local cnt = 1
    local c1, c2, c3, c4, c5, c6 = 0, 0, 0, 0, 0, 0
    for i in 0:1
        if i == 0
            c1 += cnt; cnt += 1
            if t > 0 ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f() ||
               _dus_br_f()
                c2 += cnt; cnt += 1
            end
        else
            c3 += cnt; cnt += 1
            if t < 0
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
                c4 = cnt; cnt += 1
            end
        end
        c5 += cnt; cnt += 1
    end
    c6 += cnt; cnt += 1
    return c1 + 10c2 + 100c3 + 1000c4 + 10000c5 + 100000c6
end

# callable_runtime_test.dart: instances of classes with a call method called as functions, a generic one returning
# its field, static methods, and a subclass's named constructor inheriting call
abstract type _DusX end
struct _DusX0 <: _DusX end
struct _DusXX <: _DusX end
(x::_DusX)() = 42
struct _DusY end
(y::_DusY)(x::Int64) = 87 + x
_dus_y_static_method(x::Int64) = x + 1
struct _DusZ{T}
    value::T
end
(z::_DusZ{T})() where {T} = z.value
_dus_z_static_method(x::Int64) = x + 1
function _dus_callable(n::Int64)::Int64
    local f = _DusX0()
    local g = _DusY()
    local z = _DusZ{Int64}(123 + n)
    local xx = _DusXX()
    return _dus_bits(Bool[f() == 42, g(100 + n) == 187 + n, z() == 123 + n, _dus_y_static_method(6 + n) == 7 + n,
        _dus_z_static_method(6 + n) == 7 + n, xx() == 42])
end

# cast2_test.dart: a cast evaluates its operand for its effects, and a member C lacks, read through dynamic
mutable struct _DusC2C
    foo::Int64
    val::Int64
end
_DusC2C() = _DusC2C(42, 0)
_dus_c2_inc(c::_DusC2C) = (c.val += 1; nothing)
function _dus_cast2(n::Int64)::Int64
    local oc = _DusC2C(42, n)
    _dus_c2_inc(oc)::Any
    local v1 = oc.val
    _dus_c2_inc(oc)::Union{Nothing,Any}
    return v1 * 10 + oc.val
end
_dus_cast2_no_member(n::Int64)::Int64 = (try; _DusC2C(42, n).bar; 0; catch e; e isa FieldError ? 1 : 2; end)

# cast_test.dart: `as` casts of Object-typed values that hold a C, a D, null, a list, an int and a string; the
# failing ones (the multitest's runtime-error lines) each throw TypeError
abstract type _DusCaCt end
struct _DusCaC <: _DusCaCt
    foo::Int64
end
struct _DusCaD <: _DusCaCt
    foo::Int64
    bar::Int64
end
function _dus_cast(n::Int64)::Int64
    local oc = n > 0 ? _DusCaC(42) : _DusCaD(42, 37)
    local od = n > 0 ? _DusCaD(42, 37) : _DusCaC(42)
    local on = n > 0 ? nothing : _DusCaC(42)
    local ol = n > 0 ? Int64[2] : "a string"
    local oi = n > 0 ? 87 : "x"
    local os = n > 0 ? "a string" : 87
    local r = Bool[(oc::_DusCaCt).foo == 42, (od::_DusCaCt).foo == 42, (od::_DusCaD).foo == 42,
        (od::_DusCaD).bar == 37, ((od::_DusCaCt)::_DusCaD).bar == 37, string(on::Union{Nothing,_DusCaD}) == "nothing",
        string(on::Any) == "nothing", (ol::AbstractVector)[1] == 2, (ol::Vector{Int64})[1] == 2,
        length(os::String) == 8, (oi::Int64) + 2 == 89]
    (ol::Vector{Int64})[1] = oi::Int64
    push!(r, (ol::Vector{Int64})[1] == 87)
    return _dus_bits(r)
end
function _dus_cast_errors(n::Int64)::Int64
    local oc = n > 0 ? _DusCaC(42) : _DusCaD(42, 37)
    local on = n > 0 ? nothing : _DusCaC(42)
    local ol = n > 0 ? Int64[2] : "a string"
    local oi = n > 0 ? 87 : "x"
    local os = n > 0 ? "a string" : 87
    return _dus_bits(Bool[_dus_throws_type(() -> (oc::_DusCaD).foo), _dus_throws_type(() -> (on::_DusCaD).foo),
        _dus_throws_type(() -> (on::_DusCaCt).foo), _dus_throws_type(() -> oc::_DusCaD),
        _dus_throws_type(() -> length(ol::String)), _dus_throws_type(() -> length(oi::String)),
        _dus_throws_type(() -> length(os::AbstractVector)), _dus_throws_type(() -> length(oi::AbstractVector))])
end

# check_method_override_runtime_test.dart: an inherited method's optional positional arguments, omitted
abstract type _DusCmoA end
struct _DusCmoA0 <: _DusCmoA end
struct _DusCmoC <: _DusCmoA end
_dus_cmo_f(a::_DusCmoA, x = nothing) = nothing
_dus_cmo_foo(self::_DusCmoA, a, x = nothing, y = nothing) = (a, x, y)
function _dus_check_method_override(n::Int64)::Int64
    local r1 = _dus_cmo_foo(_DusCmoA0(), 2n)
    local r2 = _dus_cmo_foo(_DusCmoC(), n)
    return _dus_bits(Bool[r1[1] == 2n, r1[2] === nothing, r1[3] === nothing, r2[1] == n, r2[2] === nothing])
end

# checked_method_error_order_test.dart: a named argument of the wrong type is checked in its declaration order, i
# first, each failure a TypeError naming i's type (dart's message texts are not ported)
_dus_cm_required(; i::Int64, a::String) = (i, a)
_dus_cm_optional(; i::Union{Nothing,Int64} = nothing, a::Union{Nothing,String} = nothing) = (i, a)
function _dus_checked_method_error_order(n::Int64)::Int64
    local x = n > 0 ? "e" : n
    local y = n > 0 ? 3 : "s"
    local t1 = try; _dus_cm_required(i = x, a = y); 0; catch e; e isa TypeError && e.expected === Int64 ? 1 : 2; end
    local t2 = try; _dus_cm_optional(i = x, a = y); 0; catch e; e isa TypeError && e.expected === Union{Nothing,Int64} ? 1 : 2; end
    return t1 + 4t2
end

# combiner_type_lookup_*_test.dart: a compound assignment `+= 1` whose getter returns a B, B's + returning itself,
# and whose setter takes an A: the setter receives the B (recorded with the index or 1)
abstract type _DusCtA end
struct _DusCtB <: _DusCtA end
Base.:+(b::_DusCtB, i::Int64) = b
const _DUS_CT_SEEN = Int64[0]
_dus_ct_seen!(value::_DusCtA, k::Int64) = (_DUS_CT_SEEN[1] = Int64(value isa _DusCtB) + 10k; nothing)
# indexed: C's operator [] and []=
struct _DusCtC end
Base.getindex(c::_DusCtC, i::Int64) = _DusCtB()
Base.setindex!(c::_DusCtC, value::_DusCtA, i::Int64) = _dus_ct_seen!(value, i)
_dus_combiner_indexed(n::Int64)::Int64 = (local c = _DusCtC(); c[n] += 1; _DUS_CT_SEEN[1])
# instance: C's property getter and setter
struct _DusCtP end
Base.getproperty(c::_DusCtP, s::Symbol) = s === :property ? _DusCtB() : getfield(c, s)
Base.setproperty!(c::_DusCtP, s::Symbol, value::_DusCtA) = s === :property ? _dus_ct_seen!(value, 1) : setfield!(c, s, value)
_dus_combiner_instance(n::Int64)::Int64 = (local c = _DusCtP(); c.property += n; _DUS_CT_SEEN[1])
# static: C's static getter and setter
_dus_ct_c_static_property() = _DusCtB()
_dus_ct_c_set_static_property!(value::_DusCtA) = _dus_ct_seen!(value, 2)
_dus_combiner_static(n::Int64)::Int64 = (_dus_ct_c_set_static_property!(_dus_ct_c_static_property() + n); _DUS_CT_SEEN[1])
# top level: a top-level getter and setter
_dus_ct_top_level() = _DusCtB()
_dus_ct_set_top_level!(value::_DusCtA) = _dus_ct_seen!(value, 3)
_dus_combiner_top_level(n::Int64)::Int64 = (_dus_ct_set_top_level!(_dus_ct_top_level() + n); _DUS_CT_SEEN[1])

# condition_bailout_test.dart: a unary minus on a global before an if, a while, a for and a do-while that each
# return true when their condition holds
struct _DusCbA end
Base.:-(a::_DusCbA) = a
global _dus_cb_a::_DusCbA
_dus_cb_foo(self::_DusCbA, x::Bool) = (-_dus_cb_a; if x; return true; end; false)
_dus_cb_loop1(self::_DusCbA, x::Bool) = (-_dus_cb_a; while x; return true; end; false)
_dus_cb_loop2(self::_DusCbA, x::Bool) = (-_dus_cb_a; while x; return true; end; false)
function _dus_cb_loop3(self::_DusCbA, x::Bool)
    -_dus_cb_a
    local i = 0
    while true
        local t = i
        i += 1
        t == 1 && return false
        x && break
    end
    return true
end
function _dus_condition_bailout(n::Int64)::Int64
    global _dus_cb_a = _DusCbA()
    local a = _dus_cb_a
    local x = n > 0
    return _dus_bits(Bool[_dus_cb_foo(a, x), _dus_cb_loop1(a, x), _dus_cb_loop2(a, x), _dus_cb_loop3(a, x)])
end

# context2_test.dart: a continue that skips a switch whose case makes a closure; each iteration sees its input
struct _DusV end
_dus_v_not_called(v::_DusV, x) = x()
_dus_v_foofoo(v::_DusV, x) = x
function _dus_v_hoop(v::_DusV, input::Int64, n::Int64)::Int64
    local c = 0
    while (n -= 1) >= 0
        c += Int64(input == 5)
        continue
        if input == 3
            local values = x -> _dus_v_foofoo(v, x)
            _dus_v_not_called(v, () -> values(input))
        end
    end
    return c
end

# context_args_with_defaults_test.dart: a closure capturing a fixed argument and an optional one given
_dus_crasher(fixed::Int64, optional::String = "") = () -> Bool[fixed == 1, optional == "foo"]

# context_test.dart: a closure capturing a local the function increments after making it
_dus_ctx_foo(f) = f()
function _dus_context(n::Int64)::Int64
    local x = n
    bar() = x
    x += 1
    return _dus_ctx_foo(bar)
end

# cyclic_default_values_test.dart: two functions whose default argument values are each other, positional and named,
# called with no argument and with one (dart's Function.apply is the call)
_dus_cdv_bar(x = _dus_cdv_foo) = x(_ -> "bar")
_dus_cdv_foo(y = _dus_cdv_bar) = y(_ -> "foo")
_dus_cdv_bar2_k(; f = nothing) = "bar2"
_dus_cdv_foo2_k(; f = nothing) = "foo2"
_dus_cdv_main2_k(; f = nothing) = "main2"
_dus_cdv_foo2(; f = _dus_cdv_bar2) = f(f = _dus_cdv_foo2_k)
_dus_cdv_bar2(; f = _dus_cdv_foo2) = f(f = _dus_cdv_bar2_k)
function _dus_cyclic_default_values(x::Int64)::Int64
    local main = string("mai", Char(x))
    return _dus_bits(Bool[_dus_cdv_bar() == "bar", _dus_cdv_bar(_ -> main) == "main", _dus_cdv_bar2() == "bar2",
        _dus_cdv_bar2(f = _dus_cdv_main2_k) == string(main, '2')])
end

# cyclic_type_test.dart, sections 00 and 01: a class whose superclass's type argument names the class itself, and the
# type argument Base<T> sees; dart's `new Derived()` is Derived<dynamic>, Julia's Derived{Any}. Section 02's
# non-contractive `Derived<T> extends Base<Derived<Derived<T>>>` is not ported: Julia's definition of that struct does
# not terminate (julia/src/subtype.c obviously_egal recurses without end, measured on Julia 1.12.7)
abstract type _DusCyBase{T} end
_dus_cy_t(::_DusCyBase{T}) where {T} = T
struct _DusCy0{T} <: _DusCyBase{_DusCy0{T}} end
struct _DusCy1{T} <: _DusCyBase{_DusCy1{_DusCy1{Int64}}} end
function _dus_cyclic_type(n::Int64)::Int64
    local d0 = n > 0 ? _DusCy0{Any}() : _DusCy0{Bool}()
    local d0b = n > 0 ? _DusCy0{Bool}() : _DusCy0{Any}()
    local d0d = n > 0 ? _DusCy0{_DusCy0{Any}}() : _DusCy0{Any}()
    local d1 = n > 0 ? _DusCy1{Any}() : _DusCy1{Bool}()
    local d1b = n > 0 ? _DusCy1{Bool}() : _DusCy1{Any}()
    return _dus_bits(Bool[_dus_cy_t(d0) === _DusCy0{Any}, _dus_cy_t(d0b) === _DusCy0{Bool},
        _dus_cy_t(d0d) === _DusCy0{_DusCy0{Any}}, _dus_cy_t(d1) === _DusCy1{_DusCy1{Int64}},
        _dus_cy_t(d1b) === _DusCy1{_DusCy1{Int64}}])
end

# default_implementation_test.dart (and default_implementation2_test.dart's section 01): an abstract class's factory
# constructor redirecting to its implementation class
abstract type _DusPoint end
struct _DusPointImpl <: _DusPoint
    x::Int64
    y::Int64
end
_DusPoint(x::Int64, y::Int64) = _DusPointImpl(x, y)
_dus_default_implementation(n::Int64)::Int64 = (local p = _DusPoint(n, 2); 10 * p.x + p.y)

# default_init_test.dart: static constants, a static field and instance fields left null, two constructors, and const
# instances of classes whose fields a const constructor initializes
const _DUS_DI_A_A = 0
const _DUS_DI_A_B = 2
global _dus_di_a_c::Union{Nothing,Int64} = nothing
mutable struct _DusDiA
    d::Union{Nothing,Int64}
    e::Union{Nothing,Int64}
end
_DusDiA(val::Int64) = _DusDiA(val, nothing)
_dus_di_a_named(val::Int64) = _DusDiA(nothing, val)
struct _DusDiB
    x::Int64
end
_DusDiB() = _DusDiB(41 + 1)
_dus_di_b_instance() = _DusDiB()
struct _DusDiD
    z::Int64
end
_DusDiD() = _DusDiD(3)
_dus_di_c_instance() = _DusDiD()
function _dus_default_init(n::Int64)::Int64
    local a1 = _DusDiA(n)
    local a2 = _dus_di_a_named(n + 1)
    return _dus_bits(Bool[_DUS_DI_A_A == 0, _DUS_DI_A_B == 2, _dus_di_a_c === nothing, a1.d == n, a1.e === nothing,
        a2.d === nothing, a2.e == n + 1, _dus_di_b_instance().x == 42, _dus_di_c_instance().z == 3])
end

# efficient_length_warning_test.dart: the first element of a list or a set, chosen at run time
_dus_efficient_length(n::Int64)::Int64 = Int64(first(n > 0 ? Int64[1] : Set{Int64}(Int64[1])) == 1)

# emit_const_fields_test.dart: a class's static constants, an int and a map whose value is a list
const _DUS_LTUAE = 42
const _DUS_TITLE = "Life, the Universe and Everything"
_dus_earth() = Dict("Sector" => "ZZ9 Plural Z Alpha", "Status" => ["Scheduled for demolition", "1978-03-08"],
                    "Description" => "Mostly harmless")
_dus_emit_const_fields(n::Int64)::Int64 = Int64(n == _DUS_LTUAE) + 2 * Int64(startswith(_DUS_TITLE, string(Char(n + 34))))
_dus_emit_const_fields_map(n::Int64)::Int64 = Int64("1978-03-08" == (_dus_earth()["Status"]::Vector{String})[n])

# extract_type_arguments_test.dart (its called flags Refs, which a closure sets): a function called with an iterable's element type and a map's key and value types,
# for Base's collections and user-defined ones (dart's extractIterableTypeArgument is Julia's eltype, its
# extractMapTypeArguments keytype and valtype); a map type whose parameters are in the other order
struct _DusTwo{A,B} end
struct _DusCustomIterable end
Base.eltype(::Type{_DusCustomIterable}) = String
struct _DusCustomMap <: AbstractDict{Int64,Bool} end
struct _DusFlippedMap{V,K} <: AbstractDict{K,V} end
_dus_eta_iter(x, f::F) where {F} = f(eltype(x))
_dus_eta_map(m, f::F) where {F} = f(keytype(m), valtype(m))
_dus_eta_make_set(::Type{T}) where {T} = Set{T}()
_dus_eta_make_two(::Type{K}, ::Type{V}) where {K,V} = _DusTwo{K,V}()
function _dus_extract_type_arguments(n::Int64)::Int64
    local object = Int64[n]
    local called = Ref(false)
    local r1 = _dus_eta_iter(object, t -> (called[] = true; t === Int64))
    local result = _dus_eta_iter(object, _dus_eta_make_set)
    local custom = _dus_eta_iter(_DusCustomIterable(), _dus_eta_make_set)
    local m = Dict{String,Int64}("k" => n)
    local mcalled = Ref(false)
    local r2 = _dus_eta_map(m, (k, v) -> (mcalled[] = true; k === String && v === Int64))
    local mr = _dus_eta_map(m, _dus_eta_make_two)
    local cm = _dus_eta_map(_DusCustomMap(), _dus_eta_make_two)
    local fm = _dus_eta_map(_DusFlippedMap{Float64,Nothing}(), _dus_eta_make_two)
    return _dus_bits(Bool[r1, called[], result isa Set{Int64}, !(result isa Set{Bool}), custom isa Set{String},
        !(custom isa Set{Bool}), r2, mcalled[], mr isa _DusTwo{String,Int64}, !(mr isa _DusTwo{Int64,String}),
        cm isa _DusTwo{Int64,Bool}, !(cm isa _DusTwo{Bool,Int64}), fm isa _DusTwo{Nothing,Float64},
        !(fm isa _DusTwo{Float64,Nothing})])
end

# fannkuch_test.dart: the benchmarks game's fannkuch, its checksum and its maximum flips (checksum * 100 + flips)
function _dus_fannkuch(n::Int64)::Int64
    local p, q, s = zeros(Int64, n), zeros(Int64, n), zeros(Int64, n)
    local sign, maxflips, sum, m = 1, 0, 0, n - 1
    for i in 0:n-1
        p[i+1] = i
        q[i+1] = i
        s[i+1] = i
    end
    while true
        local q0 = p[1]
        if q0 != 0
            for i in 1:n-1
                q[i+1] = p[i+1]
            end
            local flips = 1
            while true
                local qq = q[q0+1]
                if qq == 0
                    sum += sign * flips
                    if flips > maxflips
                        maxflips = flips
                    end
                    break
                end
                q[q0+1] = q0
                if q0 >= 3
                    local i, j = 1, q0 - 1
                    while true
                        local t = q[i+1]
                        q[i+1] = q[j+1]
                        q[j+1] = t
                        i += 1
                        j -= 1
                        i < j || break
                    end
                end
                q0 = qq
                flips += 1
            end
        end
        if sign == 1
            local t = p[2]
            p[2] = p[1]
            p[1] = t
            sign = -1
        else
            local t = p[2]
            p[2] = p[3]
            p[3] = t
            sign = 1
            for i in 2:n-1
                local sx = s[i+1]
                if sx != 0
                    s[i+1] = sx - 1
                    break
                end
                if i == m
                    return sum * 100 + maxflips
                end
                s[i+1] = i
                t = p[1]
                for j in 0:i
                    p[j+1] = p[j+2]
                end
                p[i+2] = t
            end
        end
    end
end

# fast_method_extraction_test.dart: methods torn off a monomorphic and a polymorphic receiver, off a generic class
# whose method tests its type argument, off `this` inside an overridden method, and off null (toString, whose Julia
# text is "nothing")
struct _DusFmA
    f::Int64
end
_dus_fm_foo(a::_DusFmA) = 40 + a.f
struct _DusFmB
    f::Int64
end
_dus_fm_foo(b::_DusFmB) = -40 - b.f
struct _DusFmX end
struct _DusFmC{T} end
_dus_fm_foo(c::_DusFmC{T}, v) where {T} = v isa T
abstract type _DusChaAbs end
struct _DusChaA <: _DusChaAbs
    magic::String
end
struct _DusChaB <: _DusChaAbs
    magic::String
end
_dus_cha_foo(a::_DusChaA) = (a isa _DusChaA && a.magic == "magicA") ? "A" : "bad"
_dus_cha_foo(b::_DusChaB) = (b isa _DusChaB && b.magic == "magicB") ? "B" : "bad"
_dus_cha_bar(a::_DusChaAbs) = () -> _dus_cha_foo(a)
_dus_fm_mono(a) = (local f = () -> _dus_fm_foo(a); f())
_dus_fm_poly(a) = (local f = () -> _dus_fm_foo(a); f())
_dus_fm_types(a, b) = (local f = v -> _dus_fm_foo(a, v); f(b))
_dus_fm_cha(a) = (local f = _dus_cha_bar(a); f())
_dus_fm_extract_from_null() = (local f = () -> string(nothing); f() == "nothing")
function _dus_fast_method_extraction(x::Int64)::Int64
    local a, b = _DusFmA(x), _DusFmB(x)
    local c = fill(true, 6)
    for i in 0:19
        c[1] &= _dus_fm_mono(a) == 42
    end
    for i in 0:19
        c[2] &= _dus_fm_poly(a) == 42
        c[2] &= _dus_fm_poly(b) == -42
    end
    local cx, xx = _DusFmC{_DusFmX}(), _DusFmX()
    for i in 0:19
        c[3] &= _dus_fm_types(cx, xx)
    end
    local cha_a = _DusChaA(string("magic", Char(63 + x)))
    for i in 0:19
        c[4] &= _dus_fm_cha(cha_a) == "A"
    end
    local cha_b = _DusChaB(string("magic", Char(64 + x)))
    for i in 0:19
        c[5] &= _dus_fm_cha(cha_b) == "B"
    end
    for i in 0:19
        c[6] &= _dus_fm_extract_from_null()
    end
    return _dus_bits(c)
end

# fauxverride_runtime_test.dart: static methods and variables are not inherited: each class's own, and the top
# level's, by the name the instance method's class sees
global _dus_fv_m_top::String = "top level"
_dus_fv_m() = _dus_fv_m_top
abstract type _DusFvSuperT end
struct _DusFvSuper <: _DusFvSuperT end
struct _DusFvSub <: _DusFvSuperT end
global _dus_fv_super_name::String = "super"
_dus_fv_super_m() = _dus_fv_super_name
global _dus_fv_super_i::String = "super"
global _dus_fv_super_i2::String = "super"
_dus_fv_instance_method(::_DusFvSuper) = _dus_fv_super_m()
_dus_fv_instance_method2(::_DusFvSuperT) = _dus_fv_super_m()
global _dus_fv_sub_name::String = "sub"
_dus_fv_sub_m() = _dus_fv_sub_name
global _dus_fv_sub_i::String = "sub"
_dus_fv_instance_method(::_DusFvSub) = _dus_fv_sub_m()
_dus_fv_sub_i2() = _dus_fv_sub_m()
_dus_fv_foo(::_DusFvSub) = "foo"
function _dus_fauxverride(n::Int64)::Int64
    local sup = n > 0 ? _DusFvSuper() : _DusFvSub()
    local sub = n > 0 ? _DusFvSub() : _DusFvSuper()
    return _dus_bits(Bool[_dus_fv_foo(_DusFvSub()) == "foo", _dus_fv_m() == "top level", _dus_fv_super_m() == "super",
        _dus_fv_sub_m() == "sub", _dus_fv_super_i == "super", _dus_fv_sub_i == "sub", _dus_fv_super_i2 == "super",
        _dus_fv_sub_i2() == "sub", _dus_fv_instance_method(sup) == "super", _dus_fv_instance_method(sub) == "sub",
        _dus_fv_instance_method2(sup) == "super", _dus_fv_instance_method2(sub) == "super"])
end

# fibo_test.dart: the Fibonacci sequence by a while loop: fib(n) * 64 plus a bit each for fib(0) .. fib(5)
function _dus_fib(n::Int64)::Int64
    local a, b, i = 0, 1, 0
    while (i += 1) - 1 < n
        a = a + b
        b = a - b
    end
    return a
end
_dus_fibo(n::Int64)::Int64 = _dus_fib(n) * 64 + _dus_bits(Bool[_dus_fib(n - 40) == 0, _dus_fib(n - 39) == 1,
    _dus_fib(n - 38) == 1, _dus_fib(n - 37) == 2, _dus_fib(n - 36) == 3, _dus_fib(n - 35) == 5])

# fixed_length_test.dart: a fixed-length list filled with -i, then the first descent a bubble scan finds
function _dus_fixed_length(n::Int64)::Int64
    local list = fill(0, n)
    for i in 0:length(list)-1
        list[i+1] = -i
    end
    local m = length(list)
    while m > 1
        for i in 0:m-2
            if list[i+1] > list[i+2]
                return list[i+2]
            end
        end
        m -= 1
    end
    error("unreachable")
end

# guess_cid_test.dart: comparisons and additions on a branch never taken while warming up, then taken; and a sum of
# typemax(Int64) + 2, which wraps
function _dus_compare_int(i::Int64)::Int64
    if i < 0
        if i == -1
            return 0
        end
    end
    return i
end
function _dus_compare_double(i::Float64)::Float64
    if i < 0.0
        if i == -1.0
            return 0.0
        end
    end
    return i
end
_dus_bin_op_int(i::Int64, x::Int64)::Int64 = i < 0 ? x + 2 : i
_dus_bin_op_double(i::Float64, x::Float64)::Float64 = i < 0.0 ? x + 2.0 : i
function _dus_test_loop(N::Int64, x::Int64)::Int64
    local sum = 0
    for i in 0:N-1
        sum += x + 2
    end
    return sum
end
function _dus_guess_cid(n::Int64)::Int64
    local w = true
    for i in 0:n-1
        w &= _dus_compare_int(i) == i
        w &= _dus_compare_double(Float64(i)) == Float64(i)
        w &= _dus_bin_op_int(i, i) == i
        w &= _dus_bin_op_double(Float64(i), Float64(i)) == Float64(i)
    end
    local big = 9223372036854775807 - (n - 100)
    return _dus_bits(Bool[w, _dus_compare_int(3) == 3, _dus_compare_int(-2) == -2, _dus_compare_int(-1) == 0,
        _dus_bin_op_int(3, 3) == 3, _dus_bin_op_int(-2, -2) == 0, _dus_bin_op_double(3.0, 3.0) == 3.0,
        _dus_bin_op_double(-2.0, -2.0) == 0.0, _dus_compare_double(3.0) == 3.0, _dus_compare_double(-2.0) == -2.0,
        _dus_compare_double(-1.0) == 0.0, (big + 2) * 10 == _dus_test_loop(10, big), (big + 2) * 10 == _dus_test_loop(10, big)])
end

# gvn_field_access_test.dart: a field read before a loop that increments it, read again after
mutable struct _DusGfA
    y::Int64
end
function _dus_gf_foo(a::_DusGfA, x::Int64)::Int64
    local t = a.y
    if t < x
        local i = a.y
        while i < x
            a.y += 1
            i += 1
        end
    end
    return a.y
end

# gvn_interceptor_test.dart: a list's length read before a loop that grows it, read again after
function _dus_gi_foo(a::Vector{Int64}, index::Int64)::Int64
    if length(a) < index
        for i in length(a):index
            push!(a, i)
        end
    end
    return a[length(a)]
end

# gvn_test.dart: a do-while incrementing a field until its counter reaches 10
mutable struct _DusGvnA
    x::Int64
end
function _dus_gvn_foo(a::_DusGvnA, i::Int64)
    local start = a.x
    while true
        a.x += 1
        i += 1
        i != 10 || break
    end
    return nothing
end
_dus_gvn(n::Int64)::Int64 = (local a = _DusGvnA(0); _dus_gvn_foo(a, n); a.x)

# hash_code_mangling_test.dart: a field named `$identityHash` beside the object's identity hash, which stays the same
mutable struct _DusHcFoo
    var"$identityHash"::Any
end
function _dus_hash_code_mangling(n::Int64)::Int64
    local foo = _DusHcFoo(nothing)
    setfield!(foo, 1, string("fisk", n))
    local r1 = getfield(foo, 1) isa String
    local h = hash(foo)
    return _dus_bits(Bool[r1, h isa UInt64, getfield(foo, 1) isa String, h == hash(foo)])
end

# hello_script_test.dart: a top-level variable of an imported library, set and incremented there and read here
global _dus_hs_x::Union{Nothing,Int64} = nothing
function _dus_hs_do_test(n::Int64)
    global _dus_hs_x = n
    local t = _dus_hs_x::Int64
    global _dus_hs_x = t + 1
    return t
end
_dus_hello_script(n::Int64)::Int64 = (local r = _dus_hs_do_test(n); _dus_bits(Bool[r == 17, _dus_hs_x == 18]))

# implicit_scope_test.dart: the body of an if, a while, a for and a do-while declaring a variable is its own scope;
# Julia's if is no scope, so its arm is a let, and a loop body's `local` declares the inner variable
_dus_always_true(n::Int64) = n + n == 2n
function _dus_implicit_scope(n::Int64)::Int64
    local a = string("fo", Char(n))
    local b = nothing
    if _dus_always_true(n)
        let a = "bar"
        end
    else
        let b = a
        end
    end
    local r = Bool[a == "foo", b === nothing]
    while !_dus_always_true(n)
        local a, b = "bar", "baz"
    end
    push!(r, a == "foo"); push!(r, b === nothing)
    for i in 0:9
        local a, b = "bar", "baz"
    end
    push!(r, a == "foo"); push!(r, b === nothing)
    while true
        local a, b = "bar", "baz"
        "black" == "white" || break
    end
    push!(r, a == "foo"); push!(r, b === nothing)
    return _dus_bits(r)
end

# indirect_const_null_test.dart: a constant conditional whose chosen arm is null
_dus_indirect_const_null(n::Int64)::Int64 = (local v = n == 1 ? nothing : false; Int64(v === nothing))

# inference_list_or_null_test.dart: indexing a variable that holds a list or, as at run time, null throws (Julia's
# MethodError: no getindex of Nothing)
function _dus_inference_list_or_null(n::Int64)::Int64
    local list = n == 0 ? fill(nothing, 4) : nothing
    return try; list[6]; 0; catch e; e isa MethodError ? 1 : 2; end
end

# intrinsified_methods_test.dart: a double's sign (dart's isNegative is Julia's signbit) and NaN-ness, sin, cos and
# sqrt, checked n + 1 times
function _dus_intrinsified_methods(n::Int64)::Int64
    local x = Float64(n)
    local zero = x - x
    local nan = zero / zero
    local inf = x / zero
    local c = fill(true, 13)
    for i in 0:n
        c[1] &= !signbit(x)
        c[2] &= signbit(-x)
        c[3] &= !signbit(nan)
        c[4] &= !signbit(zero)
        c[5] &= signbit(-zero)
        c[6] &= !signbit(inf)
        c[7] &= signbit(-inf)
        c[8] &= !isnan(x / x)
        c[9] &= isnan(nan)
        c[10] &= abs(1.0 - sin(pi / (x / 6))) <= 0.0001
        c[11] &= abs(1.0 - cos(n - 12)) <= 0.0001
        c[12] &= abs(1.0 - cos(zero)) <= 0.0001
        c[13] &= sqrt(x / 3) == 2.0
    end
    return _dus_bits(c)
end

# inv_cse_licm_test.dart: loops reading a[0] and a[i] of an Int32 list that may be null (dart's `a!`, Julia's
# typeassert, throws TypeError) or empty (BoundsError), where the reads may or may not be hoisted; the global a loop
# increments before the throwing read, and a loop bound with a side effect. Each function's value, or 0 for a
# TypeError and -1 for a BoundsError, its outcome; dart reads an Int32List's elements as int, Julia's Int64
const _DUS_ICL_GLOBAL = Int64[-1]
_dus_icl_nn(a) = a::Vector{Int32}
function _dus_cse1(a::Union{Nothing,Vector{Int32}}, n::Int64)::Int64
    local x = Int64(_dus_icl_nn(a)[1])
    for i in 0:n-1
        x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
    end
    return x
end
function _dus_cse2(a::Union{Nothing,Vector{Int32}}, n::Int64)::Int64
    local x = Int64(_dus_icl_nn(a)[1])
    for i in 0:n-1
        _dus_icl_nn(a)[i+1] = _dus_icl_nn(a)[1] + Int32(1)
    end
    return x
end
function _dus_licm1(a::Union{Nothing,Vector{Int32}}, n::Int64)::Int64
    local x = 0
    for i in 0:n-1
        x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
    end
    return x
end
function _dus_licm2(a::Union{Nothing,Vector{Int32}})::Int64
    local x = 0
    for i in 0:15
        x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
    end
    return x
end
function _dus_licm3(a::Union{Nothing,Vector{Int32}}, cond::Bool)::Int64
    local x = 0
    for i in 0:15
        if cond
            x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
        end
    end
    return x
end
function _dus_licm3_brk(a::Union{Nothing,Vector{Int32}}, cond::Bool)::Int64
    local x = 0
    for i in 0:15
        cond && break
        x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
    end
    return x
end
function _dus_licm4(a::Union{Nothing,Vector{Int32}})::Int64
    local x = 0
    for i in 0:15
        _DUS_ICL_GLOBAL[1] += 1
        x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
    end
    return x
end
function _dus_licm5(a::Union{Nothing,Vector{Int32}})::Int64
    local x = 0
    local i = 0
    while i < _dus_icl_nn(a)[2]
        x += 1
        i += 1
    end
    return x
end
function _dus_licm6(a::Union{Nothing,Vector{Int32}}, n::Int64)::Int64
    local x, i = 0, 0
    while true
        x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
        i += 1
        i < n || break
    end
    return x
end
function _dus_licm7(a::Union{Nothing,Vector{Int32}}, n::Int64)::Int64
    local x, i = 0, 0
    while true
        x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
        i += 1
        i >= n && break
    end
    return x
end
function _dus_licm8(a::Union{Nothing,Vector{Int32}}, n::Int64)::Int64
    local x, i = 0, 0
    while true
        i >= n && break
        x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
        i += 1
    end
    return x
end
function _dus_licm9(a::Union{Nothing,Vector{Int32}})::Int64
    local x, i = 0, 0
    while true
        i >= 16 && break
        x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
        i += 1
    end
    return x
end
function _dus_licm10(a::Union{Nothing,Vector{Int32}}, cond::Bool)::Int64
    local x, i = 0, 0
    while true
        i >= 16 && break
        if cond
            x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
        end
        i += 1
    end
    return x
end
function _dus_licm10_brk(a::Union{Nothing,Vector{Int32}}, cond::Bool)::Int64
    local x, i = 0, 0
    while true
        i >= 16 && break
        cond && break
        x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
        i += 1
    end
    return x
end
function _dus_licm11(a::Union{Nothing,Vector{Int32}})::Int64
    local x = 0
    while true
        x > _dus_icl_nn(a)[2] && break
        x += 1
    end
    return x
end
_dus_icl_foo() = (local t = _DUS_ICL_GLOBAL[1]; _DUS_ICL_GLOBAL[1] = t - 1; t)
function _dus_licm12(a::Union{Nothing,Vector{Int32}})::Int64
    local x = 0
    local i = 0
    while i < _dus_icl_foo()
        x += Int64(_dus_icl_nn(a)[1]) * Int64(_dus_icl_nn(a)[i+1])
        i += 1
        i += 1
    end
    return x
end
# a call's outcome: its value, 0 for a TypeError, -1 for a BoundsError, -2 for any other throw
_dus_icl(f) = try; f(); catch e; e isa TypeError ? 0 : e isa BoundsError ? -1 : -2; end
function _dus_icl_arrays(n::Int64)
    local x = Int32[]
    local a = zeros(Int32, n)
    for i in 0:n-1
        a[i+1] = Int32(i + 1)
    end
    return x, a
end
function _dus_inv_cse(n::Int64)::Vector{Int64}
    local xa = _dus_icl_arrays(n)
    local x, a = xa[1], xa[2]
    local r = Int64[_dus_icl(() -> _dus_cse1(nothing, 0)), _dus_icl(() -> _dus_cse1(nothing, 1)),
        _dus_icl(() -> _dus_cse1(x, 0)), _dus_icl(() -> _dus_cse1(x, 1)), _dus_icl(() -> _dus_cse1(a, 0)),
        _dus_icl(() -> _dus_cse1(a, 16)),
        _dus_icl(() -> _dus_cse2(nothing, 0)), _dus_icl(() -> _dus_cse2(nothing, 1)), _dus_icl(() -> _dus_cse2(x, 0)),
        _dus_icl(() -> _dus_cse2(x, 1)), _dus_icl(() -> _dus_cse2(a, 0)), _dus_icl(() -> _dus_cse2(a, 16))]
    for i in 0:15
        push!(r, Int64(a[i+1]))
    end
    return r
end
function _dus_licm_a(n::Int64)::Vector{Int64}
    local xa = _dus_icl_arrays(n)
    local x, a = xa[1], xa[2]
    _dus_cse2(a, n)
    return Int64[_dus_icl(() -> _dus_licm1(nothing, 0)), _dus_icl(() -> _dus_licm1(nothing, 1)),
        _dus_icl(() -> _dus_licm1(x, 0)), _dus_icl(() -> _dus_licm1(x, 1)), _dus_icl(() -> _dus_licm1(a, 0)),
        _dus_icl(() -> _dus_licm1(a, 16)),
        _dus_icl(() -> _dus_licm2(nothing)), _dus_icl(() -> _dus_licm2(x)), _dus_icl(() -> _dus_licm2(a)),
        _dus_icl(() -> _dus_licm3(nothing, false)), _dus_icl(() -> _dus_licm3(nothing, true)),
        _dus_icl(() -> _dus_licm3(x, false)), _dus_icl(() -> _dus_licm3(x, true)), _dus_icl(() -> _dus_licm3(a, false)),
        _dus_icl(() -> _dus_licm3(a, true)),
        _dus_icl(() -> _dus_licm3_brk(nothing, true)), _dus_icl(() -> _dus_licm3_brk(nothing, false)),
        _dus_icl(() -> _dus_licm3_brk(x, true)), _dus_icl(() -> _dus_licm3_brk(x, false)),
        _dus_icl(() -> _dus_licm3_brk(a, true)), _dus_icl(() -> _dus_licm3_brk(a, false))]
end
function _dus_licm_b(n::Int64)::Vector{Int64}
    local xa = _dus_icl_arrays(n)
    local x, a = xa[1], xa[2]
    _dus_cse2(a, n)
    local r = Int64[]
    _DUS_ICL_GLOBAL[1] = 0
    push!(r, _dus_icl(() -> _dus_licm4(nothing))); push!(r, _DUS_ICL_GLOBAL[1])
    push!(r, _dus_icl(() -> _dus_licm4(x))); push!(r, _DUS_ICL_GLOBAL[1])
    push!(r, _dus_icl(() -> _dus_licm4(a))); push!(r, _DUS_ICL_GLOBAL[1])
    append!(r, Int64[_dus_icl(() -> _dus_licm5(nothing)), _dus_icl(() -> _dus_licm5(x)), _dus_icl(() -> _dus_licm5(a)),
        _dus_icl(() -> _dus_licm6(nothing, 0)), _dus_icl(() -> _dus_licm6(nothing, 1)), _dus_icl(() -> _dus_licm6(x, 0)),
        _dus_icl(() -> _dus_licm6(x, 1)), _dus_icl(() -> _dus_licm6(a, 0)), _dus_icl(() -> _dus_licm6(a, 16)),
        _dus_icl(() -> _dus_licm7(nothing, 0)), _dus_icl(() -> _dus_licm7(nothing, 1)), _dus_icl(() -> _dus_licm7(x, 0)),
        _dus_icl(() -> _dus_licm7(x, 1)), _dus_icl(() -> _dus_licm7(a, 0)), _dus_icl(() -> _dus_licm7(a, 16)),
        _dus_icl(() -> _dus_licm8(nothing, 0)), _dus_icl(() -> _dus_licm8(nothing, 1)), _dus_icl(() -> _dus_licm8(x, 0)),
        _dus_icl(() -> _dus_licm8(x, 1)), _dus_icl(() -> _dus_licm8(a, 0)), _dus_icl(() -> _dus_licm8(a, 16))])
    return r
end
function _dus_licm_c(n::Int64)::Vector{Int64}
    local xa = _dus_icl_arrays(n)
    local x, a = xa[1], xa[2]
    _dus_cse2(a, n)
    local r = Int64[_dus_icl(() -> _dus_licm9(nothing)), _dus_icl(() -> _dus_licm9(x)), _dus_icl(() -> _dus_licm9(a)),
        _dus_icl(() -> _dus_licm10(nothing, false)), _dus_icl(() -> _dus_licm10(nothing, true)),
        _dus_icl(() -> _dus_licm10(x, false)), _dus_icl(() -> _dus_licm10(x, true)),
        _dus_icl(() -> _dus_licm10(a, false)), _dus_icl(() -> _dus_licm10(a, true)),
        _dus_icl(() -> _dus_licm10_brk(nothing, true)), _dus_icl(() -> _dus_licm10_brk(nothing, false)),
        _dus_icl(() -> _dus_licm10_brk(x, true)), _dus_icl(() -> _dus_licm10_brk(x, false)),
        _dus_icl(() -> _dus_licm10_brk(a, true)), _dus_icl(() -> _dus_licm10_brk(a, false)),
        _dus_icl(() -> _dus_licm11(nothing)), _dus_icl(() -> _dus_licm11(x)), _dus_icl(() -> _dus_licm11(a))]
    _DUS_ICL_GLOBAL[1] = 0
    push!(r, _dus_icl(() -> _dus_licm12(nothing))); push!(r, _DUS_ICL_GLOBAL[1])
    push!(r, _dus_icl(() -> _dus_licm12(x))); push!(r, _DUS_ICL_GLOBAL[1])
    _DUS_ICL_GLOBAL[1] = 16
    push!(r, _dus_icl(() -> _dus_licm12(nothing))); push!(r, _DUS_ICL_GLOBAL[1])
    push!(r, _dus_icl(() -> _dus_licm12(x))); push!(r, _DUS_ICL_GLOBAL[1])
    push!(r, _dus_icl(() -> _dus_licm12(a))); push!(r, _DUS_ICL_GLOBAL[1])
    return r
end

# js_properties_test.dart: classes named after JavaScript's Object properties, each a Hello whose hello() is 42
abstract type _DusHello end
_dus_hello(h::_DusHello) = 42
struct __defineGetter__ <: _DusHello end
struct __defineSetter__ <: _DusHello end
struct __lookupGetter__ <: _DusHello end
struct __lookupSetter__ <: _DusHello end
struct constructor <: _DusHello end
struct hasOwnProperty <: _DusHello end
struct isPrototypeOf <: _DusHello end
struct propertyIsEnumerable <: _DusHello end
struct toLocaleString <: _DusHello end
struct toString <: _DusHello end
struct valueOf <: _DusHello end
_dus_js_properties(n::Int64)::Int64 = _dus_bits(Bool[_dus_hello(__defineGetter__()) == 42 + n,
    _dus_hello(__defineSetter__()) == 42 + n, _dus_hello(__lookupGetter__()) == 42 + n,
    _dus_hello(__lookupSetter__()) == 42 + n, _dus_hello(constructor()) == 42 + n, _dus_hello(hasOwnProperty()) == 42 + n,
    _dus_hello(isPrototypeOf()) == 42 + n, _dus_hello(propertyIsEnumerable()) == 42 + n,
    _dus_hello(toLocaleString()) == 42 + n, _dus_hello(toString()) == 42 + n, _dus_hello(valueOf()) == 42 + n])

# liveness_test.dart: a parameter copied before a loop increments it
_dus_liveness(x::Int64)::Int64 = (local y = x; for i in 0:9; x += 1; end; y)

# load_indexed_constant_test.dart: a code unit of a string literal and an element of a constant list
_dus_load_indexed_constant(n::Int64)::Int64 = Int64(codeunit("Hello", n)) * 1000 + Int64[101, 102, 103][n]

# many_calls_test.dart: 38 methods called on each element of a list of A's and B's (B extends A), seven times
abstract type _DusMcA end
struct _DusMcA0 <: _DusMcA end
struct _DusMcB <: _DusMcA end
_dus_mc_f1(::_DusMcA) = 1
_dus_mc_f2(::_DusMcA) = 2
_dus_mc_f3(::_DusMcA) = 3
_dus_mc_f4(::_DusMcA) = 4
_dus_mc_f5(::_DusMcA) = 5
_dus_mc_f6(::_DusMcA) = 6
_dus_mc_f7(::_DusMcA) = 7
_dus_mc_f8(::_DusMcA) = 8
_dus_mc_f9(::_DusMcA) = 9
_dus_mc_f11(::_DusMcA) = 11
_dus_mc_f12(::_DusMcA) = 12
_dus_mc_f13(::_DusMcA) = 13
_dus_mc_f14(::_DusMcA) = 14
_dus_mc_f15(::_DusMcA) = 15
_dus_mc_f16(::_DusMcA) = 16
_dus_mc_f17(::_DusMcA) = 17
_dus_mc_f18(::_DusMcA) = 18
_dus_mc_f19(::_DusMcA) = 19
_dus_mc_f20(::_DusMcA) = 20
_dus_mc_f21(::_DusMcA) = 21
_dus_mc_f22(::_DusMcA) = 22
_dus_mc_f23(::_DusMcA) = 23
_dus_mc_f24(::_DusMcA) = 24
_dus_mc_f25(::_DusMcA) = 25
_dus_mc_f26(::_DusMcA) = 26
_dus_mc_f27(::_DusMcA) = 27
_dus_mc_f28(::_DusMcA) = 28
_dus_mc_f29(::_DusMcA) = 29
_dus_mc_f30(::_DusMcA) = 30
_dus_mc_f31(::_DusMcA) = 31
_dus_mc_f32(::_DusMcA) = 32
_dus_mc_f33(::_DusMcA) = 33
_dus_mc_f34(::_DusMcA) = 34
_dus_mc_f35(::_DusMcA) = 35
_dus_mc_f36(::_DusMcA) = 36
_dus_mc_f37(::_DusMcA) = 37
_dus_mc_f38(::_DusMcA) = 38
_dus_mc_f39(::_DusMcA) = 39
function _dus_many_calls(n::Int64)::Int64
    local list = Vector{_DusMcA}(undef, n)
    for i in 0:div(n, 2)-1
        list[i+1] = _DusMcA0()
    end
    for i in div(n, 2):n-1
        list[i+1] = _DusMcB()
    end
    local ok = 0
    for loop in 0:6
        for i in 0:n-1
            local o = list[i+1]
            ok += Int64(_dus_mc_f1(o) == 1)
            ok += Int64(_dus_mc_f2(o) == 2)
            ok += Int64(_dus_mc_f3(o) == 3)
            ok += Int64(_dus_mc_f4(o) == 4)
            ok += Int64(_dus_mc_f5(o) == 5)
            ok += Int64(_dus_mc_f6(o) == 6)
            ok += Int64(_dus_mc_f7(o) == 7)
            ok += Int64(_dus_mc_f8(o) == 8)
            ok += Int64(_dus_mc_f9(o) == 9)
            ok += Int64(_dus_mc_f11(o) == 11)
            ok += Int64(_dus_mc_f12(o) == 12)
            ok += Int64(_dus_mc_f13(o) == 13)
            ok += Int64(_dus_mc_f14(o) == 14)
            ok += Int64(_dus_mc_f15(o) == 15)
            ok += Int64(_dus_mc_f16(o) == 16)
            ok += Int64(_dus_mc_f17(o) == 17)
            ok += Int64(_dus_mc_f18(o) == 18)
            ok += Int64(_dus_mc_f19(o) == 19)
            ok += Int64(_dus_mc_f20(o) == 20)
            ok += Int64(_dus_mc_f21(o) == 21)
            ok += Int64(_dus_mc_f22(o) == 22)
            ok += Int64(_dus_mc_f23(o) == 23)
            ok += Int64(_dus_mc_f24(o) == 24)
            ok += Int64(_dus_mc_f25(o) == 25)
            ok += Int64(_dus_mc_f26(o) == 26)
            ok += Int64(_dus_mc_f27(o) == 27)
            ok += Int64(_dus_mc_f28(o) == 28)
            ok += Int64(_dus_mc_f29(o) == 29)
            ok += Int64(_dus_mc_f30(o) == 30)
            ok += Int64(_dus_mc_f31(o) == 31)
            ok += Int64(_dus_mc_f32(o) == 32)
            ok += Int64(_dus_mc_f33(o) == 33)
            ok += Int64(_dus_mc_f34(o) == 34)
            ok += Int64(_dus_mc_f35(o) == 35)
            ok += Int64(_dus_mc_f36(o) == 36)
            ok += Int64(_dus_mc_f37(o) == 37)
            ok += Int64(_dus_mc_f38(o) == 38)
            ok += Int64(_dus_mc_f39(o) == 39)
        end
    end
    return ok
end

# many_named_arguments_test.dart (its string built in four interpolations joined by *): a method of 26 named arguments with defaults, called with one given (dart's
# Function.apply with a Symbol-keyed map) and with all 26
_dus_fisk_method(; a = "a", b = "b", c = "c", d = "d", e = "e", f = "f", g = "g", h = "h", i = "i", j = "j", k = "k", l = "l", m = "m", n = "n", o = "o", p = "p", q = "q", r = "r", s = "s", t = "t", u = "u", v = "v", w = "w", x = "x", y = "y", z = "z") =
    "a: $a, b: $b, c: $c, d: $d, e: $e, f: $f, g: $g, " *
    "h: $h, i: $i, j: $j, k: $k, l: $l, m: $m, n: $n, " *
    "o: $o, p: $p, q: $q, r: $r, s: $s, t: $t, " *
    "u: $u, v: $v, w: $w, x: $x, y: $y, z: $z"
const _DUS_EXPECTED_RESULT = "a: a, b: b, c: c, d: d, e: e, f: f, g: g, h: h, i: i, j: j, k: k, l: l, m: m, n: n, o: o, p: p, q: q, r: r, s: s, t: t, u: u, v: v, w: w, x: x, y: y, z: z"
_dus_many_named_arguments(n::Int64)::Int64 = _dus_bits(Bool[_dus_fisk_method(a = string(Char(n))) == _DUS_EXPECTED_RESULT,
    _dus_fisk_method(a = "a", b = "b", c = "c", d = "d", e = "e", f = "f", g = "g", h = "h", i = "i", j = "j", k = "k", l = "l", m = "m", n = "n", o = "o", p = "p", q = "q", r = "r", s = "s", t = "t", u = "u", v = "v", w = "w", x = "x", y = "y", z = "z") == _DUS_EXPECTED_RESULT])

# mega_load_test.dart: a field load on each of 22 classes sharing a base, each storing its index
abstract type _DusMlBase end
mutable struct _DusMlA <: _DusMlBase
    f::Int64
end
_DusMlA() = _DusMlA(0)
mutable struct _DusMlB <: _DusMlBase
    f::Int64
end
_DusMlB() = _DusMlB(1)
mutable struct _DusMlC <: _DusMlBase
    f::Int64
end
_DusMlC() = _DusMlC(2)
mutable struct _DusMlD <: _DusMlBase
    f::Int64
end
_DusMlD() = _DusMlD(3)
mutable struct _DusMlE <: _DusMlBase
    f::Int64
end
_DusMlE() = _DusMlE(4)
mutable struct _DusMlF <: _DusMlBase
    f::Int64
end
_DusMlF() = _DusMlF(5)
mutable struct _DusMlG <: _DusMlBase
    f::Int64
end
_DusMlG() = _DusMlG(6)
mutable struct _DusMlH <: _DusMlBase
    f::Int64
end
_DusMlH() = _DusMlH(7)
mutable struct _DusMlI <: _DusMlBase
    f::Int64
end
_DusMlI() = _DusMlI(8)
mutable struct _DusMlJ <: _DusMlBase
    f::Int64
end
_DusMlJ() = _DusMlJ(9)
mutable struct _DusMlK <: _DusMlBase
    f::Int64
end
_DusMlK() = _DusMlK(10)
mutable struct _DusMlL <: _DusMlBase
    f::Int64
end
_DusMlL() = _DusMlL(11)
mutable struct _DusMlM <: _DusMlBase
    f::Int64
end
_DusMlM() = _DusMlM(12)
mutable struct _DusMlN <: _DusMlBase
    f::Int64
end
_DusMlN() = _DusMlN(13)
mutable struct _DusMlO <: _DusMlBase
    f::Int64
end
_DusMlO() = _DusMlO(14)
mutable struct _DusMlP <: _DusMlBase
    f::Int64
end
_DusMlP() = _DusMlP(15)
mutable struct _DusMlQ <: _DusMlBase
    f::Int64
end
_DusMlQ() = _DusMlQ(16)
mutable struct _DusMlR <: _DusMlBase
    f::Int64
end
_DusMlR() = _DusMlR(17)
mutable struct _DusMlS <: _DusMlBase
    f::Int64
end
_DusMlS() = _DusMlS(18)
mutable struct _DusMlT <: _DusMlBase
    f::Int64
end
_DusMlT() = _DusMlT(19)
mutable struct _DusMlU <: _DusMlBase
    f::Int64
end
_DusMlU() = _DusMlU(20)
mutable struct _DusMlV <: _DusMlBase
    f::Int64
end
_DusMlV() = _DusMlV(21)
function _dus_mega_load(n::Int64)::Int64
    local list = _DusMlBase[]
    push!(list, _DusMlA())
    push!(list, _DusMlB())
    push!(list, _DusMlC())
    push!(list, _DusMlD())
    push!(list, _DusMlE())
    push!(list, _DusMlF())
    push!(list, _DusMlG())
    push!(list, _DusMlH())
    push!(list, _DusMlI())
    push!(list, _DusMlJ())
    push!(list, _DusMlK())
    push!(list, _DusMlL())
    push!(list, _DusMlM())
    push!(list, _DusMlN())
    push!(list, _DusMlO())
    push!(list, _DusMlP())
    push!(list, _DusMlQ())
    push!(list, _DusMlR())
    push!(list, _DusMlS())
    push!(list, _DusMlT())
    push!(list, _DusMlU())
    push!(list, _DusMlV())
    local ok = 0
    for k in 1:n
        for i in 0:length(list)-1
            ok += Int64(list[i+1].f == i)
        end
    end
    return ok
end

# mint_compares_test.dart: comparisons of 64-bit integers past 32 bits, inline, through comparison functions passed as
# arguments, and against zero
function _dus_mint_compare(n::Int64)::Int64
    local p, q, s = n << 32, (n << 32) - 1, 6n
    local mx, mn = typemax(Int64) - (n - 1), typemin(Int64) + (n - 1)
    return _dus_bits(Bool[p < s, p < p, p <= s, p <= p, p < q, -p < s, -p < p, -p <= s, -p <= p, -p < q,
        p < -s, p <= -s, p < -q, -p < -s, -p <= -s, -p < -q, p > s, p > p, p >= s, p >= p, p > q, -p > s, -p > p,
        -p >= s, -p >= p, -p > q, p > -s, p >= -s, p > -q, -p > -s, -p >= -s, -p > -q, p < mx, -p < mx, p < mn, -p < mn])
end
_dus_lt1(a, b) = a < b
_dus_lte1(a, b) = a <= b
_dus_gt1(a, b) = a > b
_dus_gte1(a, b) = a >= b
_dus_lt2(a, b) = a < b ? true : false
_dus_lte2(a, b) = a <= b ? true : false
_dus_gt2(a, b) = a > b ? true : false
_dus_gte2(a, b) = a >= b ? true : false
function _dus_compare_test2(lt, lte, gt, gte, p::Int64)::Int64
    return _dus_bits(Bool[lt(p, 6), lte(p, 6), gt(p, 6), gte(p, 6), lte(-1, -1), gte(-1, -1), lte(-2, -1), gte(-2, -1),
        lte(-p, -1), gte(-p, -1), lt(-2, -1), gt(-2, -1), lt(-p, -1), gt(-p, -1), lt(-1, -p), gt(-1, -p), lt(2, -2),
        gt(2, -2), lt(p, -1), gt(p, -1)])
end
_dus_mint_compare_fns(n::Int64)::Int64 =
    _dus_compare_test2(_dus_lt1, _dus_lte1, _dus_gt1, _dus_gte1, n << 32) |
    (_dus_compare_test2(_dus_lt2, _dus_lte2, _dus_gt2, _dus_gte2, n << 32) << 20)
_dus_int_lt1(a::Int64) = a < 0
_dus_int_lte1(a::Int64) = a <= 0
_dus_int_gt1(a::Int64) = a > 0
_dus_int_gte1(a::Int64) = a >= 0
_dus_int_eq1(a::Int64) = a == 0
_dus_int_ne1(a::Int64) = a != 0
_dus_int_lt2(a::Int64) = a < 0 ? true : false
_dus_int_lte2(a::Int64) = a <= 0 ? true : false
_dus_int_gt2(a::Int64) = a > 0 ? true : false
_dus_int_gte2(a::Int64) = a >= 0 ? true : false
_dus_int_eq2(a::Int64) = a == 0 ? true : false
_dus_int_ne2(a::Int64) = a != 0 ? true : false
function _dus_compare_with_zero(lt, lte, gt, gte, eq, ne, p::Int64)::Int64
    local r = Bool[]
    for v in Int64[p, -1, -2, -p, 0]
        append!(r, Bool[lt(v), lte(v), gt(v), gte(v), eq(v), ne(v)])
    end
    return _dus_bits(r)
end
_dus_mint_compare_zero(n::Int64)::Int64 =
    _dus_compare_with_zero(_dus_int_lt1, _dus_int_lte1, _dus_int_gt1, _dus_int_gte1, _dus_int_eq1, _dus_int_ne1, n << 32) |
    (_dus_compare_with_zero(_dus_int_lt2, _dus_int_lte2, _dus_int_gt2, _dus_int_gte2, _dus_int_eq2, _dus_int_ne2, n << 32) << 30)

# multi_pass_test.dart and multi_pass2_test.dart: B extends A extends Base, from two part files, each constructor
# passing its argument to its superclass's, which stores it
abstract type _DusMpBase end
abstract type _DusMpA <: _DusMpBase end
mutable struct _DusMpB <: _DusMpA
    value::Int64
end
_dus_mp_value(b::_DusMpBase) = b.value
_dus_multi_pass(n::Int64)::Int64 = _dus_mp_value(_DusMpB(n))

# namer2_test.dart: fields named `$isA`, `$eq` and `$builtinTypeInfo` of a generic class: its instances' type tests
# and identity ==
mutable struct _DusNm2A{T}
    var"$isA"::Any
    var"$eq"::Any
    var"$builtinTypeInfo"::Any
end
_DusNm2A{T}() where {T} = _DusNm2A{T}(nothing, nothing, nothing)
function _dus_namer2(n::Int64)::Int64
    local c = [_DusNm2A{Any}()]
    local r = Bool[c[1] isa _DusNm2A, c[1] == c[1]]
    local c2 = [_DusNm2A{Int64}()]
    setfield!(c2[1], 3, 42 + n)
    push!(r, !(c2[1] isa _DusNm2A{String}))
    push!(r, getfield(c2[1], 3) === 42 + n)
    return _dus_bits(r)
end

# namer_test.dart: top-level variables i, i0, i00, i2 (and j, k) beside a class's static i of the same name
global _dus_nm_i::String = "top level"
global _dus_nm_i0::String = "top level zero"
global _dus_nm_i00::String = "top level zero zero"
global _dus_nm_i2::String = "top level too"
global _dus_nm_a_i::String = "A"
global _dus_nm_j::String = "top level"
global _dus_nm_j0::String = "top level zero"
global _dus_nm_j00::String = "top level zero zero"
global _dus_nm_j2::String = "top level too"
global _dus_nm_b_j::String = "B"
global _dus_nm_k::String = "top level"
global _dus_nm_k0::String = "top level zero"
global _dus_nm_k00::String = "top level zero zero"
global _dus_nm_k2::String = "top level too"
global _dus_nm_c_k::String = "C"
function _dus_namer(n::Int64)::Int64
    local tl = string("top leve", Char(n))
    return _dus_bits(Bool[_dus_nm_i == tl, _dus_nm_a_i == "A", _dus_nm_i2 == "top level too",
        _dus_nm_i00 == "top level zero zero", _dus_nm_i0 == "top level zero", _dus_nm_j00 == "top level zero zero",
        _dus_nm_j == tl, _dus_nm_j2 == "top level too", _dus_nm_j0 == "top level zero", _dus_nm_b_j == "B",
        _dus_nm_k2 == "top level too", _dus_nm_k0 == "top level zero", _dus_nm_k == tl, _dus_nm_c_k == "C",
        _dus_nm_k00 == "top level zero zero"])
end

# native_test.dart: a static helper's result against a sum
_dus_nt_foo(i::Int64) = i + 10
_dus_native(n::Int64)::Int64 = (local i = n; local result = n + n + n; i = _dus_nt_foo(i + 10); Int64(i == result))

# parse_types_test.dart: functions returning bool, int, String and double values
_dus_pt_call_bool1()::Bool = true
_dus_pt_call_bool2()::Bool = false
_dus_pt_call_int()::Int64 = 2
_dus_pt_call_string()::String = "Hey"
_dus_pt_call_double()::Float64 = 4.0
_dus_parse_types(n::Int64)::Int64 = _dus_bits(Bool[_dus_pt_call_bool1() == (n > 0), _dus_pt_call_bool2() == (n < 0),
    _dus_pt_call_int() == 2n, _dus_pt_call_string() == string("He", Char(120 + n)), _dus_pt_call_double() == 4.0 * n])

# partial_min_test.dart: a num function testing `b is double` and `b != b`, called with two ints
function _dus_pm_foo(a::Real, b::Real)
    if a > b
        return b
    end
    if b isa Float64
        if true
            if true
                return (a + b) * a * b
            end
        end
        if a == 0 && b == 0 || b != b
            return b
        end
    end
    return -1
end
_dus_partial_min(n::Int64)::Int64 = Int64(_dus_pm_foo(n, 1))

# patch_test.dart: a top-level function named patch
_dus_patch() = 12

# property_field_override_test.dart: an abstract getter that a subclass's field implements, read by the superclass's
# method, and incremented by the subclass's
abstract type _DusPfoA end
mutable struct _DusPfoB <: _DusPfoA
    v::Int64
end
_DusPfoB() = _DusPfoB(3)
_dus_pfo_v(b::_DusPfoB) = b.v
_dus_pfo_a(a::_DusPfoA) = _dus_pfo_v(a) - 1
_dus_pfo_b(b::_DusPfoB) = (b.v += 1)
_dus_property_field_override(n::Int64)::Int64 = (local x = _DusPfoB(n);
    _dus_bits(Bool[x.v == 3, _dus_pfo_a(x) == 2, _dus_pfo_b(x) == 4]))

# range_analysis2_test.dart: a closure over a boxed index reading b[a--] + b[a], the second read out of range
function _dus_range_analysis2(n::Int64)::Int64
    local a = n
    local b = Int64[1]
    local foo = () -> (local t = a; a -= 1; b[t+1] + b[a+1])
    return Int64(_dus_throws_bounds(foo))
end

# range_analysis_test.dart: nested loops whose ranges depend on each other (their sum), a loop up to 2^30 - 1 whose
# overflow check must stay, and branches whose constraints cannot all hold
function _dus_ra_bar()::Int64
    local sum = 0
    for i in 0:9
        local j = i - 1
        while j >= 0
            for k in j:i-1
                sum += (i + j + k)
            end
            j -= 1
        end
    end
    return sum
end
function _dus_ra_foo(n::Int64, w::Int64)
    local x = 0
    local ok = true
    local i = n
    while i <= w
        ok &= i > 0
        x = i
        i += 1
    end
    return ok ? x : -1
end
_dus_ra_f(a, b) = a < b ? (a > b ? error("unreachable") : 2) : 3
_dus_ra_f1(a, b) = a < b ? (a > b - 1 ? error("unreachable") : 2) : 3
_dus_ra_f2(a, b) = a < b ? (a > b - 2 ? 2 : error("unreachable")) : 3
function _dus_ra_g()
    local i = 0
    while i < 10
        i < 0 && error("unreachable")
        i += 1
    end
    return i
end
function _dus_ra_h(n::Int64)
    local i = 0
    while i < n
        i < 0 && error("unreachable")
        local j = i - 1
        j >= n - 1 && error("unreachable")
        i += 1
    end
    return i
end
function _dus_ra_test_fun(fun, z::Int64)::Bool
    local ok = fun(z, 1) == 2 && fun(z, 0) == 3
    for i in 0:19
        fun(z, 1)
    end
    return ok && fun(z, 1) == 2 && fun(z, 0) == 3
end
function _dus_range_analysis(n::Int64)::Int64
    local width = n
    local z = n - width
    return _dus_ra_bar() * 1024 + _dus_bits(Bool[_dus_ra_foo(width - 5000, width - 1) == width - 1,
        _dus_ra_foo(width - 5000, width) == width, _dus_ra_test_fun(_dus_ra_f, z), _dus_ra_test_fun(_dus_ra_f1, z),
        _dus_ra_test_fun(_dus_ra_f2, z), _dus_ra_g() == 10, _dus_ra_h(10 + z) == 10])
end

# range_analysis3_test.dart: comparisons of values whose ranges an analysis would narrow, each reaching "good"
_dus_ra3_confuse(x::Int64, k::Int64)::Int64 = k == 0 ? _dus_ra3_confuse(x + 1, k) : x
function _dus_ra3_test1(k::Int64)
    local x = 0
    _dus_ra3_confuse(0, k) == 1 && (x = -1)
    local y = 0
    _dus_ra3_confuse(0, k) == 1 && (y = 1)
    local zero = 0
    local status = "bad"
    if x < zero
        error("unreachable")
    else
        if y <= zero
            status = "good"
        end
    end
    return status == "good"
end
function _dus_ra3_test2(k::Int64)
    local x = 0
    _dus_ra3_confuse(0, k) == 1 && (x = -1)
    local y = 0
    _dus_ra3_confuse(0, k) == 1 && (y = 1)
    _dus_ra3_confuse(1, k) == 2 && (y = -1)
    local status = "good"
    if x < y
        error("unreachable")
    else
        if y == -1
            status = "bad"
        end
    end
    return status == "good"
end
function _dus_ra3_lose(x::Int64, y::Int64, lo::Int64)
    local status = "good"
    if x <= lo - 1; status = "bad"; end
    if x >= lo + 1; status = "bad"; end
    if x < lo; status = "bad"; end
    if x > lo; status = "bad"; end
    if lo - 1 >= x; status = "bad"; end
    if lo + 1 <= x; status = "bad"; end
    if lo > x; status = "bad"; end
    if lo < x; status = "bad"; end
    if y <= -1; status = "bad"; end
    if y >= 1; status = "bad"; end
    if y < 0; status = "bad"; end
    if y > 0; status = "bad"; end
    if -1 >= y; status = "bad"; end
    if 1 <= y; status = "bad"; end
    if 0 > y; status = "bad"; end
    if 0 < y; status = "bad"; end
    return status
end
function _dus_ra3_test3(k::Int64, xlo::Int64, two::Bool)
    local x = 0
    _dus_ra3_confuse(0, k) == 1 && (x = xlo)
    two && _dus_ra3_confuse(1, k) == 2 && (x = 1)
    local y = 0
    _dus_ra3_confuse(0, k) == 1 && (y = 1)
    _dus_ra3_confuse(1, k) == 2 && (y = -1)
    if x < y
        error("unreachable")
    end
    return _dus_ra3_lose(x, y, 0) == "good"
end
function _dus_ra3_test4(k::Int64, xalt::Int64, two::Bool)
    local x = -1
    _dus_ra3_confuse(0, k) == 1 && (x = xalt)
    two && _dus_ra3_confuse(1, k) == 2 && (x = 0)
    local y = 0
    _dus_ra3_confuse(0, k) == 1 && (y = 1)
    _dus_ra3_confuse(1, k) == 2 && (y = -1)
    if x < y
        return _dus_ra3_lose(x, y, -1) == "good"
    end
    error("unreachable")
end
_dus_range_analysis3(k::Int64)::Int64 = _dus_bits(Bool[_dus_ra3_test1(k), _dus_ra3_test2(k), _dus_ra3_test3(k, -1, true),
    _dus_ra3_test3(k, -2, false), _dus_ra3_test4(k, 1, false), _dus_ra3_test4(k, -2, true)])

# recursive_calls_test.dart: two mutually recursive functions, started from an int parsed from a string
_dus_rc_bar(x::Int64)::Int64 = _dus_rc_foo(x + 1)
_dus_rc_foo(x::Int64)::Int64 = x > 9 ? x : _dus_rc_bar(x)
_dus_recursive_calls(n::Int64)::Int64 = _dus_rc_foo(parse(Int64, string(n)))

# recursive_loop_phis_test.dart: a loop variable a recursive call in the loop must not clobber
function _dus_rlp_foo(b::Bool)::Int64
    local x = 499
    for i in 0:2
        if i == 0 && b
            x = 42
        end
        if !b
            _dus_rlp_foo(true)
        end
    end
    return x
end

# refine_receiver_null_test.dart: a variable holding null, its toString (Julia's string, "nothing"), then + on it,
# which throws (Julia's MethodError)
function _dus_refine_receiver_null(n::Int64)::Int64
    local a = n > 0 ? nothing : 42
    local s = string(a)
    local f = () -> 42
    return _dus_bits(Bool[s == "nothing", _dus_throws_method(() -> a + 42), f() == 42])
end

# savannah_test.dart: a map keyed by Giraffes, whose hashCode is a counter they draw, and Zebras, whose is the identity
# hash; equality is identity for both
abstract type _DusSvBigGame end
mutable struct _DusSvGiraffe <: _DusSvBigGame
    name::String
    identity_hash_::Int64
end
const _DUS_SV_NEXT_ID = Int64[17]
_dus_sv_next_id() = (local t = _DUS_SV_NEXT_ID[1]; _DUS_SV_NEXT_ID[1] = t + 1; t)
_DusSvGiraffe(name::String) = _DusSvGiraffe(name, _dus_sv_next_id())
Base.hash(g::_DusSvGiraffe, h::UInt) = hash(g.identity_hash_, h)
mutable struct _DusSvZebra <: _DusSvBigGame
    name::String
end
function _dus_savannah(n::Int64)::Int64
    local savannah = Dict{_DusSvBigGame,String}()
    local giraffe1 = _DusSvGiraffe(string("Ton", Char(n)))
    local giraffe2 = _DusSvGiraffe("Rose")
    savannah[giraffe1] = giraffe1.name
    savannah[giraffe2] = giraffe2.name
    local r = Bool[length(savannah) == 2, savannah[giraffe1] == "Tony", savannah[giraffe2] == "Rose"]
    local zebra1 = _DusSvZebra("Paolo")
    local zebra2 = _DusSvZebra("Zeeta")
    savannah[zebra1] = zebra1.name
    savannah[zebra2] = zebra2.name
    append!(r, Bool[length(savannah) == 4, savannah[zebra1] == "Paolo", savannah[zebra2] == "Zeeta"])
    return _dus_bits(r)
end

# second_test.dart: an empty static method and one returning 42
_dus_second_empty() = nothing
_dus_second_foo() = 42
_dus_second(n::Int64)::Int64 = (_dus_second_empty(); _dus_second_foo() + n)

# shadow_parameter_and_local_test.dart: a local declared with a parameter's name in a function, a constructor, a
# method, methods with an optional and a named parameter, a setter and a catch clause (in Julia a let, since a body's
# local may not take an argument's name)
_dus_sp_foo(a) = let a = 123
    a
end
mutable struct _DusSpC
    x::Union{Nothing,Int64}
    y::Union{Nothing,Int64}
    localY::Union{Nothing,Int64}
    _value::Union{Nothing,Int64}
end
function _DusSpC(a)
    local c = _DusSpC(nothing, nothing, nothing, nothing)
    let a = 123
        c.x = a
    end
    return c
end
function _dus_sp_c_init_y(y::Int64)
    local c = _DusSpC(nothing, y, nothing, nothing)
    let y = 123
        c.localY = y
    end
    return c
end
_dus_sp_method(c::_DusSpC, a) = let a = 123
    a
end
_dus_sp_m_optional(c::_DusSpC, a = 0) = let a = 123
    a
end
_dus_sp_m_named(c::_DusSpC; a = 0) = let a = 123
    a
end
_dus_sp_accessor(c::_DusSpC) = c._value
_dus_sp_set_accessor!(c::_DusSpC, a) = let a = 123
    c._value = a
end
function _dus_sp_test_catch()
    try
        throw("oops")
    catch e
        let e = 123
            return e
        end
    end
end
function _dus_shadow_parameter_and_local(n::Int64)::Int64
    local c = _DusSpC(string("h", Char(n)))
    local r = Bool[_dus_sp_foo(42) == 123, c.x == 123, _dus_sp_method(c, 42) == 123]
    _dus_sp_set_accessor!(c, 42)
    push!(r, _dus_sp_accessor(c) == 123)
    local c2 = _dus_sp_c_init_y(42)
    append!(r, Bool[c2.y == 42, c2.localY == 123, _dus_sp_m_optional(c2) == 123, _dus_sp_m_optional(c2, 42) == 123,
        _dus_sp_m_named(c2) == 123, _dus_sp_m_named(c2; a = 42) == 123, _dus_sp_test_catch() == 123])
    return _dus_bits(r)
end

# side_effect_throw_test.dart: `(_m << 499) | (2 - n)` with n a string evaluates the shift, which records 499, before
# the subtraction throws
global _dus_set_b_x::Union{Nothing,Int64} = nothing
struct _DusSetB end
Base.:<<(b::_DusSetB, other::Int64) = (global _dus_set_b_x = other; 33)
struct _DusSetA end
_dus_set_m(a::_DusSetA) = _DusSetB()
_dus_set_opshl(a::_DusSetA, n) = (_dus_set_m(a) << 499) | (2 - n)
function _dus_side_effect_throw(k::Int64)::Int64
    global _dus_set_b_x = nothing
    local a = _DusSetA()
    local t = _dus_throws(() -> _dus_set_opshl(a, string(k)))
    return _dus_bits(Bool[t, _dus_set_b_x == 499])
end

# smaller_4_Interface_Types_A11_t01_test.dart and _t02_test.dart: a class 126 subclasses below C, a C and an Object;
# a generic of three such arguments against the generic of C (dart's generics are covariant, Julia's parameters
# invariant: dart's `is G<C, C, C>` is Julia's G{<:C, <:C, <:C}, and G{C, C, C} is checked too)
abstract type _DusS4C end
abstract type _DusS4C1 <: _DusS4C end
abstract type _DusS4C2 <: _DusS4C1 end
abstract type _DusS4C3 <: _DusS4C2 end
abstract type _DusS4C4 <: _DusS4C3 end
abstract type _DusS4C5 <: _DusS4C4 end
abstract type _DusS4C6 <: _DusS4C5 end
abstract type _DusS4C7 <: _DusS4C6 end
abstract type _DusS4C8 <: _DusS4C7 end
abstract type _DusS4C9 <: _DusS4C8 end
abstract type _DusS4C10 <: _DusS4C9 end
abstract type _DusS4C11 <: _DusS4C10 end
abstract type _DusS4C12 <: _DusS4C11 end
abstract type _DusS4C13 <: _DusS4C12 end
abstract type _DusS4C14 <: _DusS4C13 end
abstract type _DusS4C15 <: _DusS4C14 end
abstract type _DusS4C16 <: _DusS4C15 end
abstract type _DusS4C17 <: _DusS4C16 end
abstract type _DusS4C18 <: _DusS4C17 end
abstract type _DusS4C19 <: _DusS4C18 end
abstract type _DusS4C20 <: _DusS4C19 end
abstract type _DusS4C21 <: _DusS4C20 end
abstract type _DusS4C22 <: _DusS4C21 end
abstract type _DusS4C23 <: _DusS4C22 end
abstract type _DusS4C24 <: _DusS4C23 end
abstract type _DusS4C25 <: _DusS4C24 end
abstract type _DusS4C26 <: _DusS4C25 end
abstract type _DusS4C27 <: _DusS4C26 end
abstract type _DusS4C28 <: _DusS4C27 end
abstract type _DusS4C29 <: _DusS4C28 end
abstract type _DusS4C30 <: _DusS4C29 end
abstract type _DusS4C31 <: _DusS4C30 end
abstract type _DusS4C32 <: _DusS4C31 end
abstract type _DusS4C33 <: _DusS4C32 end
abstract type _DusS4C34 <: _DusS4C33 end
abstract type _DusS4C35 <: _DusS4C34 end
abstract type _DusS4C36 <: _DusS4C35 end
abstract type _DusS4C37 <: _DusS4C36 end
abstract type _DusS4C38 <: _DusS4C37 end
abstract type _DusS4C39 <: _DusS4C38 end
abstract type _DusS4C40 <: _DusS4C39 end
abstract type _DusS4C41 <: _DusS4C40 end
abstract type _DusS4C42 <: _DusS4C41 end
abstract type _DusS4C43 <: _DusS4C42 end
abstract type _DusS4C44 <: _DusS4C43 end
abstract type _DusS4C45 <: _DusS4C44 end
abstract type _DusS4C46 <: _DusS4C45 end
abstract type _DusS4C47 <: _DusS4C46 end
abstract type _DusS4C48 <: _DusS4C47 end
abstract type _DusS4C49 <: _DusS4C48 end
abstract type _DusS4C50 <: _DusS4C49 end
abstract type _DusS4C51 <: _DusS4C50 end
abstract type _DusS4C52 <: _DusS4C51 end
abstract type _DusS4C53 <: _DusS4C52 end
abstract type _DusS4C54 <: _DusS4C53 end
abstract type _DusS4C55 <: _DusS4C54 end
abstract type _DusS4C56 <: _DusS4C55 end
abstract type _DusS4C57 <: _DusS4C56 end
abstract type _DusS4C58 <: _DusS4C57 end
abstract type _DusS4C59 <: _DusS4C58 end
abstract type _DusS4C60 <: _DusS4C59 end
abstract type _DusS4C61 <: _DusS4C60 end
abstract type _DusS4C62 <: _DusS4C61 end
abstract type _DusS4C63 <: _DusS4C62 end
abstract type _DusS4C64 <: _DusS4C63 end
abstract type _DusS4C65 <: _DusS4C64 end
abstract type _DusS4C66 <: _DusS4C65 end
abstract type _DusS4C67 <: _DusS4C66 end
abstract type _DusS4C68 <: _DusS4C67 end
abstract type _DusS4C69 <: _DusS4C68 end
abstract type _DusS4C70 <: _DusS4C69 end
abstract type _DusS4C71 <: _DusS4C70 end
abstract type _DusS4C72 <: _DusS4C71 end
abstract type _DusS4C73 <: _DusS4C72 end
abstract type _DusS4C74 <: _DusS4C73 end
abstract type _DusS4C75 <: _DusS4C74 end
abstract type _DusS4C76 <: _DusS4C75 end
abstract type _DusS4C77 <: _DusS4C76 end
abstract type _DusS4C78 <: _DusS4C77 end
abstract type _DusS4C79 <: _DusS4C78 end
abstract type _DusS4C80 <: _DusS4C79 end
abstract type _DusS4C81 <: _DusS4C80 end
abstract type _DusS4C82 <: _DusS4C81 end
abstract type _DusS4C83 <: _DusS4C82 end
abstract type _DusS4C84 <: _DusS4C83 end
abstract type _DusS4C85 <: _DusS4C84 end
abstract type _DusS4C86 <: _DusS4C85 end
abstract type _DusS4C87 <: _DusS4C86 end
abstract type _DusS4C88 <: _DusS4C87 end
abstract type _DusS4C89 <: _DusS4C88 end
abstract type _DusS4C90 <: _DusS4C89 end
abstract type _DusS4C91 <: _DusS4C90 end
abstract type _DusS4C92 <: _DusS4C91 end
abstract type _DusS4C93 <: _DusS4C92 end
abstract type _DusS4C94 <: _DusS4C93 end
abstract type _DusS4C95 <: _DusS4C94 end
abstract type _DusS4C96 <: _DusS4C95 end
abstract type _DusS4C97 <: _DusS4C96 end
abstract type _DusS4C98 <: _DusS4C97 end
abstract type _DusS4C99 <: _DusS4C98 end
abstract type _DusS4C100 <: _DusS4C99 end
abstract type _DusS4C101 <: _DusS4C100 end
abstract type _DusS4C102 <: _DusS4C101 end
abstract type _DusS4C103 <: _DusS4C102 end
abstract type _DusS4C104 <: _DusS4C103 end
abstract type _DusS4C105 <: _DusS4C104 end
abstract type _DusS4C106 <: _DusS4C105 end
abstract type _DusS4C107 <: _DusS4C106 end
abstract type _DusS4C108 <: _DusS4C107 end
abstract type _DusS4C109 <: _DusS4C108 end
abstract type _DusS4C110 <: _DusS4C109 end
abstract type _DusS4C111 <: _DusS4C110 end
abstract type _DusS4C112 <: _DusS4C111 end
abstract type _DusS4C113 <: _DusS4C112 end
abstract type _DusS4C114 <: _DusS4C113 end
abstract type _DusS4C115 <: _DusS4C114 end
abstract type _DusS4C116 <: _DusS4C115 end
abstract type _DusS4C117 <: _DusS4C116 end
abstract type _DusS4C118 <: _DusS4C117 end
abstract type _DusS4C119 <: _DusS4C118 end
abstract type _DusS4C120 <: _DusS4C119 end
abstract type _DusS4C121 <: _DusS4C120 end
abstract type _DusS4C122 <: _DusS4C121 end
abstract type _DusS4C123 <: _DusS4C122 end
abstract type _DusS4C124 <: _DusS4C123 end
abstract type _DusS4C125 <: _DusS4C124 end
struct _DusS4C126 <: _DusS4C125 end
struct _DusS4G{T,S,U} end
_dus_s4_t01(n::Int64)::Int64 = (local c = n > 0 ? _DusS4C126() : nothing; _dus_bits(Bool[c isa _DusS4C, c isa Any]))
function _dus_s4_t02(n::Int64)::Int64
    local g = n > 0 ? _DusS4G{_DusS4C126,_DusS4C126,_DusS4C126}() : nothing
    return _dus_bits(Bool[g isa _DusS4G{<:_DusS4C,<:_DusS4C,<:_DusS4C}, g isa _DusS4G{_DusS4C,_DusS4C,_DusS4C}])
end

# state_mangling_test.dart, _2, _3 and _4: a parameter summed over by index twice, reassigned between the loops to
# itself through a function dart2js cannot see through; a list and a class with length and operator []
mutable struct _DusSmA
    length::Int64
end
Base.length(a::_DusSmA) = a.length
Base.getindex(a::_DusSmA, i::Int64) = 1
function _dus_sm_id(x)
    if x == 0
        return _dus_inscrutable(x)
    end
    return 3 == _dus_inscrutable(3) ? x : false
end
function _dus_sm_foo(state)
    state === nothing && return 0
    local sum = 0
    for i in 0:length(state)-1
        sum += state[i+1]::Int64
    end
    state = _dus_sm_id(state)
    for i in 0:length(state)-1
        sum += state[i+1]::Int64
    end
    return sum
end
function _dus_sm2_foo(state)
    state === nothing && return 0
    local sum = 0
    state = _dus_sm_id(state)
    for i in 0:length(state)-1
        sum += state[i+1]::Int64
    end
    state = _dus_sm_id(state)
    for i in 0:length(state)-1
        sum += state[i+1]::Int64
    end
    return sum
end
function _dus_sm4_foo(env1)
    env1 === nothing && return 0
    local env0 = 0
    for i in 0:length(env1)-1
        env0 += env1[i+1]::Int64
    end
    env1 = _dus_sm_id(_DusSmA(3))
    for i in 0:length(env1)-1
        env0 += env1[i+1]::Int64
    end
    return env0
end
_dus_state_mangling(n::Int64)::Int64 = _dus_sm_foo(Int64[n, 2, 3]) * 100 + (_dus_sm_id(n - 1) == 0 ? _dus_sm_foo(_DusSmA(3)) : -1)
_dus_state_mangling2(n::Int64)::Int64 = _dus_sm2_foo(Int64[n, 2, 3]) * 100 + (_dus_sm_id(n - 1) == 0 ? _dus_sm2_foo(_DusSmA(3)) : -1)
_dus_state_mangling4(n::Int64)::Int64 = _dus_sm4_foo(Int64[n, 2, 3]) * 100 + (_dus_sm_id(n - 1) == 0 ? _dus_sm4_foo(_DusSmA(3)) : -1)

# temp_mangling_test.dart: locals named t0, x and x_0 beside a block-local x holding a set
function _dus_temp_mangling(n::Int64)::Int64
    local t0 = []
    local r = Bool[length(t0) isa Int64, t0 isa Vector]
    local x = []
    local x_0 = Any[n]
    let x = Set()
        append!(r, Bool[length(x) == 0, isempty(x)])
    end
    append!(r, Bool[x isa Vector, x_0 isa Vector])
    return _dus_bits(r)
end

# third_test.dart: A extends B, each with a static s and a static foo, A's constructor calling B's, which increments
# the field it sets
abstract type _DusThB end
mutable struct _DusThB0 <: _DusThB
    b::Int64
end
mutable struct _DusThA <: _DusThB
    a::Int64
    b::Int64
end
const _DUS_TH_A_S = Int64[0]
const _DUS_TH_B_S = Int64[0]
_dus_th_a_foo() = _DUS_TH_A_S[1]
_dus_th_b_foo(x::Int64) = x + _DUS_TH_B_S[1]
_dus_th_new_b(x::Int64) = (local o = _DusThB0(x); o.b = o.b + 1; o)
_dus_th_new_a(x::Int64, y::Int64) = (local o = _DusThA(x, y); o.b = o.b + 1; o)
_dus_th_value(a::_DusThA) = a.a + a.b + _dus_th_a_foo()
_dus_th_value(b::_DusThB0) = b.b + _dus_th_b_foo(_DUS_TH_B_S[1]) + _dus_th_a_foo()
function _dus_third(n::Int64)::Int64
    local a = _dus_th_new_a(n, 2)
    local b = _dus_th_new_b(3)
    _DUS_TH_A_S[1] = 4
    _DUS_TH_B_S[1] = 5
    return _dus_th_value(a) + _dus_th_value(b)
end

# tree_shake_typed_selector_test.dart: a factory constructor of A returning a B that implements A, whose foo is 42
abstract type _DusTssA end
struct _DusTssB <: _DusTssA
    k::Int64
end
_DusTssA(k::Int64) = _DusTssB(k)
_dus_tss_foo(a::_DusTssA) = 0
_dus_tss_foo(b::_DusTssB) = 42 + b.k
_dus_tree_shake(n::Int64)::Int64 = (local a = _DusTssA(n); a isa _DusTssA ? _dus_tss_foo(a) : -1)

# typed_equality_test.dart: an object identical to itself cast to its interface
abstract type _DusTeD end
mutable struct _DusTeC <: _DusTeD
    k::Int64
end
_dus_te_foo(a, b) = a === b ? nothing : throw("broken")
_dus_typed_equality(n::Int64)::Int64 = (local c = _DusTeC(n); _dus_te_foo(c, c::_DusTeD); c.k + 1)

# typed_selector_test.dart: an element of a list of Object and C, tested `is B`, then its getter, which C has from its
# superclass A (C's interface B is its Julia supertype, A's getter a method of C, since a Julia type has one supertype)
abstract type _DusTySB end
struct _DusTySC <: _DusTySB end
struct _DusTyObject end
_dus_tys_document(c::_DusTySC) = 42
function _dus_typed_selector(n::Int64)::Int64
    local tab = Any[_DusTyObject(), _DusTySC()]
    local obj = tab[_dus_inscrutable(n)+1]
    local res = 0
    if obj isa _DusTySB
        res = _dus_tys_document(obj)
    end
    return res
end

# value_range_test.dart, value_range2_test.dart and value_range3_test.dart: an index whose range an analysis would
# narrow into the list's, out of range at run time (BoundsError)
function _dus_vr_foo(n::Int64)
    local x = 258
    _dus_inscrutable(x) == 0 && (x = 0)
    _dus_inscrutable(n) == n && (x = 16)
    x = x & 255
    local a = Int64[1, 2, 3]
    return a[x+1]
end
function _dus_vr2_foo(n::Int64)
    local x = 0
    _dus_inscrutable(n) == 0 && (x = -2)
    local y = 2
    _dus_inscrutable(n) == 0 && (y = 4)
    local i = y - x
    i -= 4
    local a = Int64[1]
    return a[i+1]
end
_dus_vr3_copy(array::Vector{Int64}, index1::Int64, index2::Int64) = index1 < index2 + index2 ? array[index1+1] : nothing

# var_init_test.dart: a loop body's variable is fresh in each iteration (Julia's: not yet assigned)
function _dus_var_init(n::Int64)::Int64
    local ok = 0
    for i in 0:n-1
        local x
        ok += Int64(!(@isdefined x))
        x = 1
    end
    return ok
end

_g("dart_unsorted", Any[
    ("ackermann", (x::Int64) -> _dus_ack(x, 5), Int64(3)),
    ("additional_interface_adds_optional_args", (n::Int64) -> Int64(_dus_ai_f(_DusAiC(), n) === nothing) + n, Int64(1)),
    ("allocate_large_object", (x::Int64) -> _dus_allocate_large_object(x), Int64(1)),
    ("allocate", (x::Int64) -> _dus_get_value(_DusMyAllocate(x)) + _dus_get_value(_DusMyAllocate()), Int64(900)),
    ("bind", (x::Int64) -> _dus_bind(x), Int64(0)),
    ("branch_canonicalization", (n::Int64) -> _dus_branch_canonicalization(n), Int64(1)),
    ("branches", (t::Int64) -> _dus_branches(t), Int64(1)),
    ("callable", (n::Int64) -> _dus_callable(n), Int64(0)),
    ("cast2", (n::Int64) -> _dus_cast2(n), Int64(0)),
    ("cast2_no_member", (n::Int64) -> _dus_cast2_no_member(n), Int64(0)),
    ("cast", (n::Int64) -> _dus_cast(n), Int64(1)),
    ("cast_errors", (n::Int64) -> _dus_cast_errors(n), Int64(1)),
    ("check_method_override", (n::Int64) -> _dus_check_method_override(n), Int64(1)),
    ("checked_method_error_order", (n::Int64) -> _dus_checked_method_error_order(n), Int64(1)),
    ("combiner_type_lookup_indexed", (n::Int64) -> _dus_combiner_indexed(n), Int64(0)),
    ("combiner_type_lookup_instance", (n::Int64) -> _dus_combiner_instance(n), Int64(1)),
    ("combiner_type_lookup_static", (n::Int64) -> _dus_combiner_static(n), Int64(1)),
    ("combiner_type_lookup_top_level", (n::Int64) -> _dus_combiner_top_level(n), Int64(1)),
    ("condition_bailout", (n::Int64) -> _dus_condition_bailout(n), Int64(1)),
    ("context2", (n::Int64) -> _dus_v_hoop(_DusV(), 5, n), Int64(3)),
    ("context_args_with_defaults", (n::Int64) -> _dus_bits(_dus_crasher(n, "foo")()), Int64(1)),
    ("context", (n::Int64) -> _dus_context(n), Int64(42)),
    ("cyclic_default_values", (x::Int64) -> _dus_cyclic_default_values(x), Int64(110)),
    ("cyclic_type", (n::Int64) -> _dus_cyclic_type(n), Int64(1)),
    ("default_implementation", (n::Int64) -> _dus_default_implementation(n), Int64(4)),
    ("default_init", (n::Int64) -> _dus_default_init(n), Int64(42)),
    ("efficient_length_warning", (n::Int64) -> _dus_efficient_length(n), Int64(1)),
    ("emit_const_fields", (n::Int64) -> _dus_emit_const_fields(n), Int64(42)),
    ("emit_const_fields_map", (n::Int64) -> _dus_emit_const_fields_map(n), Int64(2)),
    ("extract_type_arguments", (n::Int64) -> _dus_extract_type_arguments(n), Int64(1)),
    ("fannkuch", (n::Int64) -> _dus_fannkuch(n), Int64(6)),
    ("fast_method_extraction", (x::Int64) -> _dus_fast_method_extraction(x), Int64(2)),
    ("fauxverride", (n::Int64) -> _dus_fauxverride(n), Int64(1)),
    ("fibo", (n::Int64) -> _dus_fibo(n), Int64(40)),
    ("fixed_length", (n::Int64) -> _dus_fixed_length(n), Int64(1024)),
    ("guess_cid", (n::Int64) -> _dus_guess_cid(n), Int64(100)),
    ("gvn_field_access", (n::Int64) -> _dus_gf_foo(_DusGfA(0), n), Int64(3)),
    ("gvn_interceptor", (n::Int64) -> _dus_gi_foo(Int64[0], n), Int64(3)),
    ("gvn", (n::Int64) -> _dus_gvn(n), Int64(0)),
    ("hash_code_mangling", (n::Int64) -> _dus_hash_code_mangling(n), Int64(1)),
    ("hello_script", (n::Int64) -> _dus_hello_script(n), Int64(17)),
    ("implicit_scope", (n::Int64) -> _dus_implicit_scope(n), Int64(111)),
    ("indirect_const_null", (n::Int64) -> _dus_indirect_const_null(n), Int64(1)),
    ("inference_list_or_null", (n::Int64) -> _dus_inference_list_or_null(n), Int64(1)),
    ("intrinsified_methods", (n::Int64) -> _dus_intrinsified_methods(n), Int64(12)),
    ("inv_cse", (n::Int64) -> _dus_inv_cse(n), Int64(16)),
    ("inv_licm_a", (n::Int64) -> _dus_licm_a(n), Int64(16)),
    ("inv_licm_b", (n::Int64) -> _dus_licm_b(n), Int64(16)),
    ("inv_licm_c", (n::Int64) -> _dus_licm_c(n), Int64(16)),
    ("js_properties", (n::Int64) -> _dus_js_properties(n), Int64(0)),
    ("liveness", (x::Int64) -> _dus_liveness(x), Int64(499)),
    ("load_indexed_constant", (n::Int64) -> _dus_load_indexed_constant(n), Int64(2)),
    ("many_calls", (n::Int64) -> _dus_many_calls(n), Int64(10)),
    ("many_named_arguments", (n::Int64) -> _dus_many_named_arguments(n), Int64(97)),
    ("mega_load", (n::Int64) -> _dus_mega_load(n), Int64(20)),
    ("mint_compares", (n::Int64) -> _dus_mint_compare(n), Int64(1)),
    ("mint_compares_functions", (n::Int64) -> _dus_mint_compare_fns(n), Int64(1)),
    ("mint_compares_zero", (n::Int64) -> _dus_mint_compare_zero(n), Int64(1)),
    ("multi_pass", (n::Int64) -> _dus_multi_pass(n), Int64(5)),
    ("namer2", (n::Int64) -> _dus_namer2(n), Int64(0)),
    ("namer", (n::Int64) -> _dus_namer(n), Int64(108)),
    ("native", (n::Int64) -> _dus_native(n), Int64(10)),
    ("parse_types", (n::Int64) -> _dus_parse_types(n), Int64(1)),
    ("partial_min", (n::Int64) -> _dus_partial_min(n), Int64(2)),
    ("patch", (n::Int64) -> _dus_patch() + n, Int64(0)),
    ("property_field_override", (n::Int64) -> _dus_property_field_override(n), Int64(3)),
    ("range_analysis2", (n::Int64) -> _dus_range_analysis2(n), Int64(0)),
    ("range_analysis", (n::Int64) -> _dus_range_analysis(n), Int64(1073741823)),
    ("range_analysis3", (k::Int64) -> _dus_range_analysis3(k), Int64(1)),
    ("recursive_calls", (n::Int64) -> _dus_recursive_calls(n), Int64(1)),
    ("recursive_loop_phis", (n::Int64) -> _dus_rlp_foo(n > 0), Int64(0)),
    ("refine_receiver_null", (n::Int64) -> _dus_refine_receiver_null(n), Int64(1)),
    ("savannah", (n::Int64) -> _dus_savannah(n), Int64(121)),
    ("second", (n::Int64) -> _dus_second(n), Int64(0)),
    ("shadow_parameter_and_local", (n::Int64) -> _dus_shadow_parameter_and_local(n), Int64(105)),
    ("side_effect_throw", (k::Int64) -> _dus_side_effect_throw(k), Int64(7)),
    ("smaller_4_interface_types_a11_t01", (n::Int64) -> _dus_s4_t01(n), Int64(1)),
    ("smaller_4_interface_types_a11_t02", (n::Int64) -> _dus_s4_t02(n), Int64(1)),
    ("state_mangling", (n::Int64) -> _dus_state_mangling(n), Int64(1)),
    ("state_mangling2", (n::Int64) -> _dus_state_mangling2(n), Int64(1)),
    ("state_mangling4", (n::Int64) -> _dus_state_mangling4(n), Int64(1)),
    ("temp_mangling", (n::Int64) -> _dus_temp_mangling(n), Int64(0)),
    ("third", (n::Int64) -> _dus_third(n), Int64(1)),
    ("tree_shake_typed_selector", (n::Int64) -> _dus_tree_shake(n), Int64(0)),
    ("typed_equality", (n::Int64) -> _dus_typed_equality(n), Int64(0)),
    ("typed_selector", (n::Int64) -> _dus_typed_selector(n), Int64(1)),
    ("value_range", (n::Int64) -> Int64(_dus_throws_bounds(() -> _dus_vr_foo(n))), Int64(10)),
    ("value_range2", (n::Int64) -> Int64(_dus_throws_bounds(() -> _dus_vr2_foo(n))), Int64(0)),
    ("value_range3", (n::Int64) -> Int64(_dus_throws_bounds(() -> _dus_vr3_copy(Int64[], n, 1))), Int64(0)),
    ("var_init", (n::Int64) -> _dus_var_init(n), Int64(10)),
])
