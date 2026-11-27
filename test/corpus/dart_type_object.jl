# dart's tests/language/type_object/, its behavior ported with native Julia as the answer (test/dart_tests.toml):
# dart's runtimeType is Julia's typeof, a type literal Julia's type value, and dart's identical and == on Type objects
# Julia's === and ==. Each case packs its checks into one Int64, a bit per check, every value made at run time from x.

struct _DtoC{T} end
struct _DtoD end
struct _DtoA end
struct _DtoB end
struct _DtoFoo end
struct _DtoBox{T} end
_dto_type_arg(::_DtoBox{T}) where {T} = T
struct _DtoBound{T<:Number} end
_dto_type_of(::Type{T}) where {T} = T
struct _DtoHolder{T}
    t::T
end

_dto_bits(v::Vector{Bool})::Int64 = (local r = 0; for k in 1:length(v); r |= Int64(v[k]) << (k - 1); end; r)

# first_class_types_test.dart: two instances of one generic instantiation share a type, of two do not; literals of
# one primitive share it; an untyped list and map literal's types; typed lists of two element types differ
function _dto_first_class(x::Int64)::Int64
    local v1, v2, v3 = _DtoC{Int64}(), _DtoC{Int64}(), _DtoC{Number}()
    local i, s, d, b = x, string('s', x), Float64(x) + 0.14, x > 0
    local l = Any[1, 2, x]
    return _dto_bits(Bool[typeof(v1) == typeof(v2), typeof(v1) != typeof(v3), typeof(2) == typeof(i),
        typeof("hest") == typeof(s), typeof(1.2) == typeof(d), typeof(false) == typeof(b),
        typeof(Any[]) == typeof(l),
        typeof(Int64[]) == typeof(Int64[x]), typeof(Int64[]) != typeof(Number[]), typeof(Int64[]) != typeof(Any[])])
end

# first_class_types_test.dart: an untyped map literal's type, Dict{Any,Any}'s (its Any-keyed hashing a call Julia's
# verifier leaves unresolved)
_dto_untyped_map(x::Int64)::Int64 = Int64(typeof(Dict{Any,Any}()) == typeof(Dict{Any,Any}("a" => 1, "b" => x)))

# runtime_type_test.dart: an instance's type is its class, a function's type no class's, a type value's type a kind,
# nothing's type Nothing
function _dto_runtime_type(x::Int64)::Int64
    local a, b = _DtoA(), _DtoB()
    local f = () -> x
    local classA, classB = x > 0 ? _DtoA : _DtoB, x > 0 ? _DtoB : _DtoA
    return _dto_bits(Bool[typeof(a) isa Type, _DtoA == typeof(a), _DtoB != typeof(a), _DtoA != typeof(b),
        typeof(f) isa Type, typeof(f) != typeof(a), typeof(classA) isa Type, typeof(classA) == typeof(classB),
        typeof(classA) != typeof(a), typeof(classA) != typeof(f), typeof(nothing) isa Type, Nothing == typeof(nothing)])
end

# literal_canonicalization_test.dart: a type literal is one object, a generic one's type argument too
function _dto_canonical(x::Int64)::Int64
    local t1, t2 = _dto_type_arg(_DtoBox{_DtoFoo}()), _dto_type_arg(_DtoBox{_DtoFoo}())
    return _dto_bits(Bool[(x > 0 ? _DtoFoo : _DtoA) === _DtoFoo, (x > 0 ? _DtoBox : _DtoC) === _DtoBox, t1 === t2])
end

# reify_type_variable_test.dart: a generic instance's type argument, read back, is the type it was made with
_dto_reify(x::Int64)::Int64 = _dto_bits(Bool[_dto_type_arg(x > 0 ? _DtoBox{Int64}() : _DtoBox{Float64}()) == Int64])

# first_class_types_constants_test.dart: a type literal, a struct holding it, and a struct holding another
function _dto_constants(x::Int64)::Int64
    local c0 = x > 0 ? _DtoC : _DtoD
    local c1 = _DtoHolder{Type}(_DtoC)
    local c2 = x > 0 ? _DtoFoo : _DtoD
    local c3 = _DtoHolder{Type}(_DtoFoo)
    return _dto_bits(Bool[_DtoC === c0, c1 === c1, c0 != c1, c1 != c2, c1.t === c0, _DtoC != _DtoFoo,
        _DtoFoo === c2, c3.t === c2])
end

# explicit_instantiated_type_literal_test.dart: an instantiated type literal is one object, and a type argument read
# back through a generic function is it
function _dto_instantiated(x::Int64)::Int64
    local t = x > 0 ? _DtoBound{Int64} : _DtoBound{Float64}
    return _dto_bits(Bool[t === _DtoBound{Int64}, _DtoBound{Int64} == _dto_type_of(t), _DtoBound{Number} === _DtoBound{Number},
        _DtoBound{Number} == _dto_type_of(x > 0 ? _DtoBound{Number} : _DtoBound{Int64}), _DtoBound{Number} !== _DtoBound])
end

# first_class_types_literals_runtime*_test.dart: type literals compared, a literal's type a kind, a value's type its
# class, a kind's type its own, a type's printed name
function _dto_literals(x::Int64)::Int64
    local t = x > 0 ? _DtoD : _DtoA
    return _dto_bits(Bool[Int64 == Int64, Int64 != Number, _DtoFoo == _DtoFoo, Any == Any, typeof(t) isa Type,
        typeof(Any) isa Type, Int64 == typeof(x), String == typeof(string(x)), Float64 == typeof(Float64(x) / 2),
        Bool == typeof(x > 0), typeof(t) == typeof(typeof(t)),
        _DtoC == (x > 0 ? _DtoC : _DtoD), _DtoD == typeof(_DtoD())])
end
# first_class_types_literals*_test.dart: a type's printed name (dart's (dynamic).toString(), Julia's string of Any)
_dto_literals_printed(x::Int64)::Int64 = Int64(string(x > 0 ? Any : Int64) == "Any")

_g("dart_type_object", Any[
    ("first_class_types", (x::Int64) -> _dto_first_class(x), Int64(3)),
    ("first_class_types_untyped_map", (x::Int64) -> _dto_untyped_map(x), Int64(3)),
    ("runtime_type", (x::Int64) -> _dto_runtime_type(x), Int64(1)),
    ("literal_canonicalization", (x::Int64) -> _dto_canonical(x), Int64(1)),
    ("reify_type_variable", (x::Int64) -> _dto_reify(x), Int64(1)),
    ("first_class_types_constants", (x::Int64) -> _dto_constants(x), Int64(1)),
    ("explicit_instantiated_type_literal", (x::Int64) -> _dto_instantiated(x), Int64(1)),
    ("first_class_types_literals", (x::Int64) -> _dto_literals(x), Int64(1)),
    ("first_class_types_literals_printed", (x::Int64) -> _dto_literals_printed(x), Int64(1)),
])
