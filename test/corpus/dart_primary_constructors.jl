# dart's tests/language/primary_constructors/, its behavior ported with native Julia as the answer
# (test/dart_tests.toml). dart's primary constructor, `class C(int x) {...}`, declares a field per declaring
# parameter and a constructor taking them: Julia's struct and its default constructor are that pair. Where the
# declaration also has an initialiser list or a body (`this : y = p`, `this { ... }`), the constructor is an inner
# constructor calling `new` with each field's value, so the default constructor is gone as dart's is. A `var`
# parameter's field is a mutable struct's, a `final` one an immutable struct's. A class with a subclass or an
# implementer is an abstract type, since Julia cannot subtype a concrete type, and the class itself a struct below it;
# a superclass's field a subclass hides is a field of its own in the subclass. A named or private constructor
# (`C.named`, `C._`) is Julia's constructor taking a tag type first, since Julia names constructors by their type
# alone; a factory is an outer constructor or a function. Named parameters are an outer keyword constructor calling
# the positional one: an inner keyword constructor lowers through a copyast, which the corpus loader refuses. Each
# case packs its checks into one Int64, a bit per check, every value made at run time from x.

_dpc_bits(v::Vector{Bool})::Int64 = (local r = 0; for k in 1:length(v); r |= Int64(v[k]) << (k - 1); end; r)

# the tag types standing for dart's constructor names: `C._` and `C.named`
struct _DpcPrivate end
struct _DpcNamed end

# ---- const/potentially_constant_test.dart: a const primary constructor's parameter read by a field's initialiser
# and by the body part's initialiser list. A's parameter is dart's dynamic; here a String, since a call on a value
# typed Any is outside the strict subset
struct _DpcPcA
    i::Int64
    _DpcPcA(d::String) = new(length(d))
end
struct _DpcPcC
    x::Int64
    y::Int64
    # `final int x = p;` and `this : y = p;`: both fields from the parameter
    _DpcPcC(p::Int64) = new(p, p)
end
function _dpc_potentially_constant(x::Int64)::Int64
    local a = _DpcPcA(x == 1 ? "" : "z")
    local c, c2 = _DpcPcC(x), _DpcPcC(2x)
    return _dpc_bits(Bool[a.i == 0, c.x == 1, c.y == 1, c2.x == 2, c2.y == 2])
end

# ---- const/super_initializer_test.dart: C's required named parameter passed to B's required named field
# parameter through `this : super(i: i)`. B has a subclass, so it is an abstract type and B0 its own instances
abstract type _DpcSiB end
struct _DpcSiB0 <: _DpcSiB
    i::Int64
end
_DpcSiB0(; i::Int64) = _DpcSiB0(i)
struct _DpcSiC <: _DpcSiB
    i::Int64     # B's field, set by C's super initialiser
end
_DpcSiC(; i::Int64) = _DpcSiC(i)
_dpc_si_i(b::_DpcSiB0) = b.i
_dpc_si_i(c::_DpcSiC) = c.i
function _dpc_super_initializer(x::Int64)::Int64
    local c0::_DpcSiB = _DpcSiC(i = x - 1)
    local c1::_DpcSiB = _DpcSiC(i = x)
    return _dpc_bits(Bool[_dpc_si_i(c0) == 0, _dpc_si_i(c1) == 1, _dpc_si_i(_DpcSiB0(i = 3x)) == 3])
end

# ---- feature_enabled_test.dart: `class Point(var int x, var int y);`, a mutable struct and its default constructor
mutable struct _DpcFePoint
    x::Int64
    y::Int64
end
_dpc_feature_enabled(x::Int64)::Int64 = (local p = _DpcFePoint(x, 2x); _dpc_bits(Bool[p.x == 1, p.y == 2]))

# ---- header/header_generative_constructor_test.dart: a header constructor beside a redirecting generative
# constructor and a factory. A redirecting constructor is a function calling the constructor it redirects to; C2's
# header constructor is named `C2.named`, Julia's constructor taking the tag
struct _DpcHgC1
    x::Int64
end
_dpc_hg_c1_redirecting(x::Int64) = _DpcHgC1(x)
struct _DpcHgC2
    x::Int64
    _DpcHgC2(::_DpcNamed, x::Int64) = new(x)
end
_dpc_hg_c2_redirecting(x::Int64) = _DpcHgC2(_DpcNamed(), x)
struct _DpcHgC3
    x::Int64
end
_dpc_hg_c3_from(value::Int64) = _DpcHgC3(value * 2)
_dpc_header_generative(x::Int64)::Int64 = _dpc_bits(Bool[_dpc_hg_c1_redirecting(x).x == 1,
    _dpc_hg_c2_redirecting(2x).x == 2, _dpc_hg_c3_from(3x).x == 6])

# ---- header/in_body_initializer_test.dart: a header constructor's initialiser list in the body part. C1 has
# subclasses, so it is an abstract type; C3's own field x hides C1's, and C4's own field y hides C1's
abstract type _DpcIbC1 end
mutable struct _DpcIbC1Impl <: _DpcIbC1
    const x::Int64
    y::Int64
    _DpcIbC1Impl(x::Int64) = new(x, x)              # this : y = x
end
struct _DpcIbC2
    x::Int64
    _DpcIbC2(x::Int64) = (@assert x > 0; new(x))    # this : assert(x > 0)
end
mutable struct _DpcIbC3 <: _DpcIbC1
    const x::Int64          # C3's own x
    const c1_x::Int64       # C1's x, hidden by C3's
    c1_y::Int64             # C1's y
    _DpcIbC3(x::Int64) = new(x, x + 1, x + 1)       # this : super(x + 1)
end
mutable struct _DpcIbC4 <: _DpcIbC1
    const x::Int64          # C1's x
    c1_y::Int64             # C1's y, hidden by C4's
    y::Int64                # C4's own y
    _DpcIbC4(z::Int64) = (@assert z > 0; new(z + 1, z + 1, z))   # this : y = z, assert(z > 0), super(z + 1)
end
function _dpc_in_body_initializer(x::Int64)::Int64
    local c1 = _DpcIbC1Impl(x)
    local c4 = _DpcIbC4(x)
    return _dpc_bits(Bool[c1.x == 1, c1.y == 1, _DpcIbC2(x).x == 1, _DpcIbC3(x).x == 1, c4.x == 2, c4.y == 1])
end

# ---- parameter_assignment_test.dart: a non-declaring parameter assigned in the primary constructor's body, and in
# a regular constructor's super and field initialisers. S1 has a subclass, so it is an abstract type; its
# constructor takes x and keeps nothing
mutable struct _DpcPaC0
    x::Union{Nothing,Int64}
    function _DpcPaC0(i::Union{Nothing,Int64})
        local c = new(nothing)
        i === nothing && (i = 0)                    # i ??= 0
        c.x = i
        return c
    end
end
abstract type _DpcPaS1 end
mutable struct _DpcPaC1 <: _DpcPaS1
    x::Union{Nothing,Int64}
    function _DpcPaC1(i::Union{Nothing,Int64})
        local s = (i = 0) == 0                      # super((i = 0) == 0): S1's argument, kept by no field
        local c = new(nothing)
        c.x = i
        return c
    end
end
mutable struct _DpcPaC2
    field::Bool
    x::Union{Nothing,Int64}
    function _DpcPaC2(i::Union{Nothing,Int64})
        local c = new((i = 0) == 0, nothing)        # field = (i = 0) == 0
        c.x = i
        return c
    end
end
function _dpc_parameter_assignment(x::Int64)::Int64
    local none = x == 1 ? nothing : x
    return _dpc_bits(Bool[_DpcPaC0(none).x == 0, _DpcPaC0(x).x == 1, _DpcPaC1(none).x == 0, _DpcPaC1(x).x == 0,
        _DpcPaC2(none).x == 0, _DpcPaC2(x).x == 0, _DpcPaC2(x).field])
end

# ---- scope/primary_initializer_scope_test.dart: a field's initialiser and the initialiser list read the
# parameter, even where a field of the same name follows; a `late` field's initialiser reads the field, or the
# top-level variable. Julia has no late field: it is a field the first read fills, by the getter, with what dart's
# late initialiser reads then (the field x, or the top-level t)
mutable struct _DpcPisInitializingExpression
    y::Int64
    z::Int64
    _DpcPisInitializingExpression(x::Int64) = new(x, x + 1)
end
struct _DpcPisInitializer
    x::Int64
    z::Int64
    _DpcPisInitializer(x::Int64, y::Int64) = new(x, x + y)
end
mutable struct _DpcPisShadow
    y::Int64
    x::Int64
    _DpcPisShadow(x::Int64) = new(x, 0)             # `int y = x;` reads the parameter; `int x = 0;`
end
mutable struct _DpcPisLate
    y::Union{Nothing,Int64}
    x::Int64
    _DpcPisLate(x::Int64) = new(nothing, 100)
end
_dpc_pis_late_y(l::_DpcPisLate)::Int64 = (l.y === nothing && (l.y = l.x); l.y::Int64)
# dart's top-level `String t`, never assigned by the test
const _DPC_PIS_T = "top level"
mutable struct _DpcPisTopLevel
    instance::String
    late_instance::Union{Nothing,String}
    _DpcPisTopLevel(t::String) = new(t, nothing)
end
_dpc_pis_late_instance(o::_DpcPisTopLevel)::String =
    (o.late_instance === nothing && (o.late_instance = _DPC_PIS_T); o.late_instance::String)
function _dpc_primary_initializer_scope(x::Int64)::Int64
    local ie = _DpcPisInitializingExpression(10x)
    local sh = _DpcPisShadow(20x)
    local tl = _DpcPisTopLevel(x == 1 ? "parameter" : "other")
    return _dpc_bits(Bool[ie.y == 10, ie.z == 11, _DpcPisInitializer(10x, 20x).z == 30, sh.y == 20, sh.x == 0,
        _dpc_pis_late_y(_DpcPisLate(40x)) == 100, tl.instance == "parameter", _dpc_pis_late_instance(tl) == "top level"])
end

# ---- scope/primary_parameter_scope_test.dart: the body reads and writes the field, not the declaring parameter;
# a closure in a field's initialiser or the initialiser list captures the parameter, one in the body the object.
# A closure is a struct holding what it captures and a call method: the parameter's String, or the object
mutable struct _DpcPpsC1
    x::Int64
    _DpcPpsC1(x::Int64) = (local c = new(x); c.x += 1; c)          # this { x++; }
end
struct _DpcPpsParamCapture
    s::String
end
(c::_DpcPpsParamCapture)() = c.s
struct _DpcPpsThisCapture{T}
    obj::T
end
mutable struct _DpcPpsC2
    x::String
    capture_at_declaration::_DpcPpsParamCapture
    capture_in_initializer::_DpcPpsParamCapture
    capture_in_body::Union{Nothing,_DpcPpsThisCapture{_DpcPpsC2}}
    function _DpcPpsC2(x::String)
        local c = new(x, _DpcPpsParamCapture(x), _DpcPpsParamCapture(x), nothing)
        c.capture_in_body = _DpcPpsThisCapture{_DpcPpsC2}(c)        # captureInBody = () => x;  (this.x)
        return c
    end
end
(c::_DpcPpsThisCapture{_DpcPpsC2})() = c.obj.x
function _dpc_primary_parameter_scope(x::Int64)::Int64
    local c1 = _DpcPpsC1(x)
    local c2 = _DpcPpsC2(x == 1 ? "old" : "other")
    local before = Bool[c2.capture_at_declaration() == "old", c2.capture_in_initializer() == "old",
        (c2.capture_in_body::_DpcPpsThisCapture{_DpcPpsC2})() == "old"]
    c2.x = x == 1 ? "new" : "other"
    return _dpc_bits(vcat(Bool[c1.x == 2], before, Bool[c2.capture_at_declaration() == "old",
        c2.capture_in_initializer() == "old", (c2.capture_in_body::_DpcPpsThisCapture{_DpcPpsC2})() == "new"]))
end

# ---- short_syntax/factory_named_test.dart: `factory named()` and `const factory named() = C2._;`, each
# constructor C.named of the tag; a redirecting factory calls the constructor it names
struct _DpcFnC1
    x::Int64
    _DpcFnC1(::_DpcPrivate, x::Int64) = new(x)
end
_DpcFnC1(::_DpcNamed) = _DpcFnC1(_DpcPrivate(), 1)
struct _DpcFnC2
    x::Int64
    _DpcFnC2(::_DpcPrivate) = new(1)
end
_DpcFnC2(::_DpcNamed) = _DpcFnC2(_DpcPrivate())
_dpc_factory_named(x::Int64)::Int64 = _dpc_bits(Bool[_DpcFnC1(_DpcNamed()).x == x, _DpcFnC2(_DpcNamed()).x == x])

# ---- short_syntax/factory_syntax_resolution_test.dart: `factory C(int x)` declares C's own constructor, an outer
# constructor calling C._; `int factory()` is a method
struct _DpcFsrC
    x::Int64
    _DpcFsrC(::_DpcPrivate, x::Int64) = new(x)
end
_DpcFsrC(x::Int64) = _DpcFsrC(_DpcPrivate(), x)
struct _DpcFsrD
    x::Int64
    _DpcFsrD(::_DpcPrivate, x::Int64) = new(x)
end
_DpcFsrD(x::Int64) = _DpcFsrD(_DpcPrivate(), x)
struct _DpcFsrMethods end
_dpc_fsr_factory(m::_DpcFsrMethods) = 1
_dpc_factory_syntax_resolution(x::Int64)::Int64 =
    _dpc_bits(Bool[_DpcFsrC(x).x == 1, _DpcFsrD(2x).x == 2, _dpc_fsr_factory(_DpcFsrMethods()) == x])

# ---- short_syntax/factory_test.dart: `factory()` and `const factory() = C2._;` are the class's own constructor
struct _DpcFtC1
    x::Int64
    _DpcFtC1(::_DpcPrivate, x::Int64) = new(x)
end
_DpcFtC1() = _DpcFtC1(_DpcPrivate(), 1)
struct _DpcFtC2
    x::Int64
    _DpcFtC2(::_DpcPrivate) = new(1)
end
_DpcFtC2() = _DpcFtC2(_DpcPrivate())
_dpc_factory(x::Int64)::Int64 = _dpc_bits(Bool[_DpcFtC1().x == x, _DpcFtC2().x == x])

# ---- short_syntax/new_test.dart: `new()` and `new named()` declare C() and C.named(), with an initialiser list,
# an empty body, or an initialising formal
mutable struct _DpcNtC1
    x::Int64
    _DpcNtC1() = new(1)
    _DpcNtC1(::_DpcNamed) = new(1)
end
mutable struct _DpcNtC2
    x::Int64
    _DpcNtC2() = (local c = new(1); c)
    _DpcNtC2(::_DpcNamed) = (local c = new(1); c)
end
struct _DpcNtC3
    x::Int64
    _DpcNtC3(x::Int64) = new(x)
    _DpcNtC3(::_DpcNamed, x::Int64) = new(x)
end
_dpc_new(x::Int64)::Int64 = _dpc_bits(Bool[_DpcNtC1().x == x, _DpcNtC1(_DpcNamed()).x == x, _DpcNtC2().x == x,
    _DpcNtC2(_DpcNamed()).x == x, _DpcNtC3(x).x == 1, _DpcNtC3(_DpcNamed(), x).x == 1])

# ---- syntax/class_header_test.dart: a header constructor with type parameters, extends, implements and with
# clauses. Base and Interface have subclasses, so they are abstract types; an empty mixin adds nothing and is left
# out (Julia has no mixins), and AllHeader, which extends Base and implements Interface, subtypes Interface alone,
# since a Julia type has one supertype and the test calls Interface's method
abstract type _DpcChBase end
abstract type _DpcChInterface end
struct _DpcChGenericsHeader{T}
    x::T
end
struct _DpcChExtendsHeader <: _DpcChBase
    x::Int64
end
struct _DpcChImplementsHeader <: _DpcChInterface
    x::Int64
end
_dpc_ch_method(h::_DpcChImplementsHeader) = h.x + 1
struct _DpcChWithHeader
    x::Int64
end
struct _DpcChAllHeader{T} <: _DpcChInterface
    x::T
end
_dpc_ch_method(h::_DpcChAllHeader) = 1
_dpc_class_header(x::Int64)::Int64 = _dpc_bits(Bool[_DpcChGenericsHeader{Int64}(x).x == 1,
    _DpcChExtendsHeader(x).x == 1, _dpc_ch_method(_DpcChImplementsHeader(x)) == 2, _DpcChImplementsHeader(x).x == 1,
    _DpcChWithHeader(x).x == 1, _dpc_ch_method(_DpcChAllHeader{Int64}(x)) == x, _DpcChAllHeader{Int64}(x).x == 1])

# ---- syntax/covariant_var_test.dart: `covariant var` declaring parameters, and implementers narrowing the field's
# type. A and the C classes D implements have implementers, so they are abstract types; covariant has no Julia
# counterpart, since a field's type is the struct's own. Instances of A and B have identity, so they are mutable
# structs, and dart's == on them is identity, as Julia's == falls back to ===
abstract type _DpcCvA end
mutable struct _DpcCvA0 <: _DpcCvA end
mutable struct _DpcCvB <: _DpcCvA end
abstract type _DpcCvC1 end
abstract type _DpcCvC2 end
mutable struct _DpcCvC1Impl <: _DpcCvC1
    x::_DpcCvA
end
mutable struct _DpcCvD1 <: _DpcCvC1
    x::_DpcCvB
end
mutable struct _DpcCvC2Impl <: _DpcCvC2
    x::Union{Nothing,_DpcCvA}
end
_DpcCvC2Impl(; x::Union{Nothing,_DpcCvA} = nothing) = _DpcCvC2Impl(x)
mutable struct _DpcCvD2 <: _DpcCvC2
    x::Union{Nothing,_DpcCvB}
end
_DpcCvD2(; x::Union{Nothing,_DpcCvB} = nothing) = _DpcCvD2(x)
mutable struct _DpcCvC3
    x::_DpcCvA
end
_DpcCvC3(; x::_DpcCvA) = _DpcCvC3(x)
mutable struct _DpcCvD3 <: _DpcCvC2
    x::_DpcCvB
end
_DpcCvD3(; x::_DpcCvB) = _DpcCvD3(x)
mutable struct _DpcCvC4
    x::Union{Nothing,_DpcCvA}
    _DpcCvC4(x::Union{Nothing,_DpcCvA} = nothing) = new(x)
end
mutable struct _DpcCvD4 <: _DpcCvC2
    x::Union{Nothing,_DpcCvB}
    _DpcCvD4(x::Union{Nothing,_DpcCvB} = nothing) = new(x)
end
function _dpc_covariant_var(x::Int64)::Int64
    local a::_DpcCvA = _DpcCvA0()
    local b = _DpcCvB()
    local other::_DpcCvA = x == 1 ? _DpcCvA0() : a
    return _dpc_bits(Bool[a == _DpcCvC1Impl(a).x, b == _DpcCvD1(b).x, a == _DpcCvC2Impl(x = a).x, b == _DpcCvD2(x = b).x,
        a == _DpcCvC3(x = a).x, b == _DpcCvD3(x = b).x, a == _DpcCvC4(a).x, b == _DpcCvD4(b).x,
        other == _DpcCvC1Impl(a).x])
end

# ---- syntax/header_syntax_test.dart: header constructors with var and final parameters, const, an initialising
# formal, a super parameter, named (default and required) and optional parameters. C1 has a subclass, so it is an
# abstract type; CSuperParameters holds C1's y. A `late` field an initialising formal sets is set at construction
mutable struct _DpcHsPoint
    x::Int64
    y::Int64
end
struct _DpcHsPointFinal
    x::Int64
    y::Int64
end
struct _DpcHsCConst
    x::Int64
end
mutable struct _DpcHsCInitParameters
    y::Int64
end
abstract type _DpcHsC1 end
struct _DpcHsC1Impl <: _DpcHsC1
    y::Int64
end
struct _DpcHsCSuperParameters <: _DpcHsC1
    x::Int64
    y::Int64        # C1's y, the super parameter
end
mutable struct _DpcHsCNamedParameters
    const x::Int64
    y::Int64
end
_DpcHsCNamedParameters(; x::Int64 = 1, y::Int64) = _DpcHsCNamedParameters(x, y)
mutable struct _DpcHsCOptionalParameters
    const x::Int64
    y::Int64
    _DpcHsCOptionalParameters(x::Int64 = 1, y::Int64 = 2) = new(x, y)
end
function _dpc_header_syntax(x::Int64)::Int64
    local p1 = _DpcHsPoint(x, 2x)
    local r = Bool[p1.x == 1, p1.y == 2]
    p1.x = 3x
    local p2 = _DpcHsPointFinal(3x, 4x)
    local sp = _DpcHsCSuperParameters(x, 2x)
    local np = _DpcHsCNamedParameters(y = 2x)
    local op = _DpcHsCOptionalParameters()
    return _dpc_bits(vcat(r, Bool[p1.x == 3, p2.x == 3, p2.y == 4, _DpcHsCConst(x).x == 1,
        _DpcHsCInitParameters(x).y == 1, sp.x == 1, sp.y == 2, np.x == 1, np.y == 2, op.x == x, op.y == 2x,
        _DpcHsC1Impl(x).y == 1]))
end

# ---- type_inference/optional_parameter_test.dart: optional parameters with no type take their default's, int;
# the initialiser list stores the pair in an Object field, here typed as the pair's own type (int, int), the static
# type the test checks of it
struct _DpcOpNamed
    x::Int64
    y::Int64
    o::Tuple{Int64,Int64}
    _DpcOpNamed(x::Int64, y::Int64) = new(x, y, (x, y))
end
_DpcOpNamed(; x::Int64 = 1, y::Int64 = 2) = _DpcOpNamed(x, y)
struct _DpcOpOptional
    x::Int64
    y::Int64
    o::Tuple{Int64,Int64}
    _DpcOpOptional(x::Int64 = 1, y::Int64 = 2) = new(x, y, (x, y))
end
function _dpc_optional_parameter(x::Int64)::Int64
    local named, optional = _DpcOpNamed(), _DpcOpOptional()
    local named2, optional2 = _DpcOpNamed(x = 3x), _DpcOpOptional(3x, 4x)
    return _dpc_bits(Bool[named.x == x, named.y == 2x, optional.x == x, optional.y == 2x, named.o == (x, 2x),
        named2.x == 3, named2.o == (3, 2), optional2.o == (3, 4)])
end

# ---- wildcard_declaring_parameters_test.dart: a declaring parameter named `_` declares the field `_`, and a
# non-declaring one binds nothing. A Julia argument named `_` cannot be read either, so the declaring parameter is
# named v and its field `_`; the body's Expect.equals(_, 1), which throws in dart when it fails, throws here too
mutable struct _DpcWdC
    _::Int64
    _DpcWdC(v::Int64) = (local c = new(v); getfield(c, :_) == 1 || error("Expect.equals(_, 1) fails"); c)
end
mutable struct _DpcWdC1
    _::Int64
    _DpcWdC1(v::Int64, _::Int64) = new(v)
end
mutable struct _DpcWdC2
    _::Int64
    _DpcWdC2(_::Int64, v::Int64) = new(v)
end
mutable struct _DpcWdC3
    _::Int64
    _DpcWdC3(_::Int64, v::Int64, _::Int64) = new(v)
end
struct _DpcWdD
    _::Int64
    _DpcWdD(v::Int64) = (local d = new(v); getfield(d, :_) == 1 || error("Expect.equals(_, 1) fails"); d)
end
struct _DpcWdD1
    _::Int64
    _DpcWdD1(v::Int64, _::Int64) = new(v)
end
struct _DpcWdD2
    _::Int64
    _DpcWdD2(_::Int64, v::Int64) = new(v)
end
struct _DpcWdD3
    _::Int64
    _DpcWdD3(_::Int64, v::Int64, _::Int64) = new(v)
end
struct _DpcWdE
    _DpcWdE(_::Int64, _::Int64) = new()
end
function _dpc_wildcard_declaring_parameters(x::Int64)::Int64
    local e = _DpcWdE(x, 2x)
    return _dpc_bits(Bool[getfield(_DpcWdC(x), :_) == 1, getfield(_DpcWdC1(x, 2x), :_) == 1,
        getfield(_DpcWdC2(x, 2x), :_) == 2, getfield(_DpcWdC3(x, 2x, 3x), :_) == 2, getfield(_DpcWdD(x), :_) == 1,
        getfield(_DpcWdD1(x, 2x), :_) == 1, getfield(_DpcWdD2(x, 2x), :_) == 2,
        getfield(_DpcWdD3(x, 2x, 3x), :_) == 2, e isa _DpcWdE])
end

_g("dart_primary_constructors", Any[
    ("potentially_constant", (x::Int64) -> _dpc_potentially_constant(x), Int64(1)),
    ("super_initializer", (x::Int64) -> _dpc_super_initializer(x), Int64(1)),
    ("feature_enabled", (x::Int64) -> _dpc_feature_enabled(x), Int64(1)),
    ("header_generative_constructor", (x::Int64) -> _dpc_header_generative(x), Int64(1)),
    ("in_body_initializer", (x::Int64) -> _dpc_in_body_initializer(x), Int64(1)),
    ("parameter_assignment", (x::Int64) -> _dpc_parameter_assignment(x), Int64(1)),
    ("primary_initializer_scope", (x::Int64) -> _dpc_primary_initializer_scope(x), Int64(1)),
    ("primary_parameter_scope", (x::Int64) -> _dpc_primary_parameter_scope(x), Int64(1)),
    ("factory_named", (x::Int64) -> _dpc_factory_named(x), Int64(1)),
    ("factory_syntax_resolution", (x::Int64) -> _dpc_factory_syntax_resolution(x), Int64(1)),
    ("factory", (x::Int64) -> _dpc_factory(x), Int64(1)),
    ("new", (x::Int64) -> _dpc_new(x), Int64(1)),
    ("class_header", (x::Int64) -> _dpc_class_header(x), Int64(1)),
    ("covariant_var", (x::Int64) -> _dpc_covariant_var(x), Int64(1)),
    ("header_syntax", (x::Int64) -> _dpc_header_syntax(x), Int64(1)),
    ("optional_parameter", (x::Int64) -> _dpc_optional_parameter(x), Int64(1)),
    ("wildcard_declaring_parameters", (x::Int64) -> _dpc_wildcard_declaring_parameters(x), Int64(1)),
])
