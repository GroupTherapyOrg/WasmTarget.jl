# dart's tests/language/nonfunction_type_aliases/, its behavior ported with native Julia as the answer
# (test/dart_tests.toml): dart's `typedef T<Y, X> = C<X, Y>` is Julia's `const T{Y,X} = C{X,Y}`, a UnionAll whose
# instantiation is the aliased type. dart infers an alias's type arguments from the declared type of the variable it
# initialises (`T<num> x1 = T(num)`); Julia has no such context, so each instantiation names them (`T{Number}(t)`),
# and an alias Julia infers from an argument (`T(1, int)`, a constructor's `where X`) is called bare. A parameter the
# aliased type does not use is dropped by Julia (`C where X` is C), so such an alias has none. dart's num is Julia's
# Number, String a bound of AbstractString, Iterable<num> AbstractVector{<:Number}. Each case packs its checks into
# one Int64, a bit per check, every type value made at run time from x.

_dna_bits(v::Vector{Bool})::Int64 = (local r = 0; for k in 1:length(v); r |= Int64(v[k]) << (k - 1); end; r)

# infer_aliased_instance_creation_NN_test.dart: a generic class whose constructor checks its type argument against
# the type it is given (dart's Expect.equals(t, X), here the field ok)
struct _DnaC1{X}
    ok::Bool
    _DnaC1{X}(t::Type) where {X} = new{X}(t == X)
end
struct _DnaC0 end
struct _DnaC5{X,Y}
    ok::Bool
    _DnaC5{X,Y}(tx::Type, ty::Type) where {X,Y} = new{X,Y}(tx == X && ty == Y)
end
struct _DnaC6{X}
    ok::Bool
    _DnaC6{X}(x::X, t::Type) where {X} = new{X}(t == X)
end
_DnaC6(x::X, t::Type) where {X} = _DnaC6{X}(x, t)
struct _DnaC8{X<:Number}
    ok::Bool
    _DnaC8{X}(t::Type) where {X<:Number} = new{X}(t == X)
end
struct _DnaC11{X<:AbstractVector{<:Number}}
    ok::Bool
    _DnaC11{X}(t::Type) where {X<:AbstractVector{<:Number}} = new{X}(t == X)
end
struct _DnaC12{X<:AbstractString,Y<:Number}
    ok::Bool
    _DnaC12{X,Y}(tx::Type, ty::Type) where {X<:AbstractString,Y<:Number} = new{X,Y}(tx == X && ty == Y)
end
const _DnaT1{X} = _DnaC1{X}
const _DnaT2 = _DnaC0
const _DnaT3 = _DnaC1{Number}
const _DnaT4{X} = _DnaC1{Vector{X}}
const _DnaT5{Y,X} = _DnaC5{X,Y}
const _DnaT6{X} = _DnaC6{X}
const _DnaT7{X} = _DnaC6{Vector{X}}
const _DnaT8{X<:Int64} = _DnaC8{X}
const _DnaT10 = _DnaC8{Number}
const _DnaT11{X<:Int64} = _DnaC11{Vector{X}}
const _DnaT12{Y<:Int64,X<:AbstractString} = _DnaC12{X,Y}

function _dna_instance(x::Int64)::Int64
    local num, int, str = x > 0 ? Number : Int64, x > 0 ? Int64 : Number, x > 0 ? String : Int64
    local lnum, lint = x > 0 ? Vector{Number} : Vector{Int64}, x > 0 ? Vector{Int64} : Vector{Number}
    local a1, b1 = _DnaT1{Number}(num), _DnaC1{Number}(num)
    local a3, b3 = _DnaT3(num), _DnaC1{Number}(num)
    local a4, b4 = _DnaT4{Number}(lnum), _DnaC1{Vector{Number}}(lnum)
    local a5, b5 = _DnaT5{Int64,String}(str, int), _DnaC5{String,Int64}(str, int)
    local a6 = _DnaT6(x, int)
    local a7 = _DnaT7{Number}(Number[x], lnum)
    local a8, b8 = _DnaT8{Int64}(int), _DnaC8{Int64}(int)
    local a10, b10 = _DnaT10(num), _DnaC8{Number}(num)
    local a11, b11 = _DnaT11{Int64}(lint), _DnaC11{Vector{Int64}}(lint)
    local a12, b12 = _DnaT12{Int64,String}(str, int), _DnaC12{String,Int64}(str, int)
    return _dna_bits(Bool[a1.ok && a1 isa _DnaC1{Number}, b1.ok, _DnaT2() isa _DnaC0, _DnaC0() isa _DnaT2,
        a3.ok && a3 isa _DnaC1{Number}, b3.ok, a4.ok && a4 isa _DnaC1{Vector{Number}}, b4.ok,
        a5.ok && a5 isa _DnaC5{String,Int64}, b5.ok, a6.ok && a6 isa _DnaC6{Int64}, a7.ok && a7 isa _DnaC6{Vector{Number}},
        a8.ok && a8 isa _DnaC8{Int64}, b8.ok, _DnaT2() isa _DnaT2, _DnaC0() isa _DnaC0,
        a10.ok && a10 isa _DnaC8{Number}, b10.ok, a11.ok && a11 isa _DnaC11{Vector{Int64}}, b11.ok,
        a12.ok && a12 isa _DnaC12{String,Int64}, b12.ok])
end

# infer_aliased_factory_invocation_NN_test.dart and infer_aliased_redirecting_factory_invocation_NN_test.dart: the
# same through a factory, `factory C(Type t) => D<X>(t)` (or the redirection `= D<X>`), which Julia writes as a
# constructor of the abstract type C{X} returning a D{X}, its subtype
abstract type _DnaF1{X} end
struct _DnaD1{X} <: _DnaF1{X}
    ok::Bool
    _DnaD1{X}(t::Type) where {X} = new{X}(t == X)
end
_DnaF1{X}(t::Type) where {X} = _DnaD1{X}(t)
abstract type _DnaF0 end
struct _DnaD0 <: _DnaF0 end
_DnaF0() = _DnaD0()
abstract type _DnaF5{X,Y} end
struct _DnaD5{X,Y} <: _DnaF5{X,Y}
    ok::Bool
    _DnaD5{X,Y}(tx::Type, ty::Type) where {X,Y} = new{X,Y}(tx == X && ty == Y)
end
_DnaF5{X,Y}(tx::Type, ty::Type) where {X,Y} = _DnaD5{X,Y}(tx, ty)
abstract type _DnaF6{X} end
struct _DnaD6{X} <: _DnaF6{X}
    ok::Bool
    _DnaD6{X}(x::X, t::Type) where {X} = new{X}(t == X)
end
_DnaF6{X}(x::X, t::Type) where {X} = _DnaD6{X}(x, t)
_DnaF6(x::X, t::Type) where {X} = _DnaD6{X}(x, t)
abstract type _DnaF8{X<:Number} end
struct _DnaD8{X<:Number} <: _DnaF8{X}
    ok::Bool
    _DnaD8{X}(t::Type) where {X<:Number} = new{X}(t == X)
end
_DnaF8{X}(t::Type) where {X<:Number} = _DnaD8{X}(t)
abstract type _DnaF11{X<:AbstractVector{<:Number}} end
struct _DnaD11{X<:AbstractVector{<:Number}} <: _DnaF11{X}
    ok::Bool
    _DnaD11{X}(t::Type) where {X<:AbstractVector{<:Number}} = new{X}(t == X)
end
_DnaF11{X}(t::Type) where {X<:AbstractVector{<:Number}} = _DnaD11{X}(t)
abstract type _DnaF12{X<:AbstractString,Y<:Number} end
struct _DnaD12{X<:AbstractString,Y<:Number} <: _DnaF12{X,Y}
    ok::Bool
    _DnaD12{X,Y}(tx::Type, ty::Type) where {X<:AbstractString,Y<:Number} = new{X,Y}(tx == X && ty == Y)
end
_DnaF12{X,Y}(tx::Type, ty::Type) where {X<:AbstractString,Y<:Number} = _DnaD12{X,Y}(tx, ty)
const _DnaFT1{X} = _DnaF1{X}
const _DnaFT2 = _DnaF0
const _DnaFT3 = _DnaF1{Number}
const _DnaFT4{X} = _DnaF1{Vector{X}}
const _DnaFT5{Y,X} = _DnaF5{X,Y}
const _DnaFT6{X} = _DnaF6{X}
const _DnaFT7{X} = _DnaF6{Vector{X}}
const _DnaFT8{X<:Int64} = _DnaF8{X}
const _DnaFT10 = _DnaF8{Number}
const _DnaFT11{X<:Int64} = _DnaF11{Vector{X}}
const _DnaFT12{Y<:Int64,X<:AbstractString} = _DnaF12{X,Y}

function _dna_factory(x::Int64)::Int64
    local num, int, str = x > 0 ? Number : Int64, x > 0 ? Int64 : Number, x > 0 ? String : Int64
    local lnum, lint = x > 0 ? Vector{Number} : Vector{Int64}, x > 0 ? Vector{Int64} : Vector{Number}
    local a1, b1 = _DnaFT1{Number}(num), _DnaF1{Number}(num)
    local a3, b3 = _DnaFT3(num), _DnaF1{Number}(num)
    local a4, b4 = _DnaFT4{Number}(lnum), _DnaF1{Vector{Number}}(lnum)
    local a5, b5 = _DnaFT5{Int64,String}(str, int), _DnaF5{String,Int64}(str, int)
    local a6 = _DnaFT6(x, int)
    local a7 = _DnaFT7{Number}(Number[x], lnum)
    local a8, b8 = _DnaFT8{Int64}(int), _DnaF8{Int64}(int)
    local a10, b10 = _DnaFT10(num), _DnaF8{Number}(num)
    local a11, b11 = _DnaFT11{Int64}(lint), _DnaF11{Vector{Int64}}(lint)
    local a12, b12 = _DnaFT12{Int64,String}(str, int), _DnaF12{String,Int64}(str, int)
    return _dna_bits(Bool[a1.ok && a1 isa _DnaD1{Number}, b1.ok, _DnaFT2() isa _DnaF0, _DnaF0() isa _DnaFT2,
        a3.ok && a3 isa _DnaF1{Number}, b3.ok, a4.ok && a4 isa _DnaF1{Vector{Number}}, b4.ok,
        a5.ok && a5 isa _DnaF5{String,Int64}, b5.ok, a6.ok && a6 isa _DnaF6{Int64}, a7.ok && a7 isa _DnaF6{Vector{Number}},
        a8.ok && a8 isa _DnaF8{Int64}, b8.ok, _DnaFT2() isa _DnaD0, _DnaF0() isa _DnaD0,
        a10.ok && a10 isa _DnaF8{Number}, b10.ok, a11.ok && a11 isa _DnaF11{Vector{Int64}}, b11.ok,
        a12.ok && a12 isa _DnaF12{String,Int64}, b12.ok])
end

# generic_aliased_supertype_test.dart: a class whose supertype is written through a chain of generic aliases is a
# subtype of the expanded type (dart's A2<U, Z> drops its unused U in Julia, so A3 passes A2 one argument)
abstract type _DnaA{X} end
const _DnaA1{Y} = _DnaA{Y}
const _DnaA2{Z} = _DnaA1{_DnaA{Z}}
const _DnaA3{W} = _DnaA2{_DnaA{W}}
struct _DnaB <: _DnaA3{_DnaB} end
struct _DnaNotB end
_dna_f(a::_DnaA{_DnaA{_DnaA{_DnaB}}})::Int64 = 1
_dna_f(a::_DnaNotB)::Int64 = 0
function _dna_supertype(x::Int64)::Int64
    local v = x > 0 ? _DnaB() : _DnaNotB()
    return _dna_bits(Bool[_dna_f(v) == 1, v isa _DnaA3{_DnaB}, _DnaB <: _DnaA{_DnaA{_DnaA{_DnaB}}}])
end

# near_expand_to_type_variable_test.dart: an alias of a class constructs the class. Not ported: AEC and AIC, the alias
# TB<T extends C> = T instantiated with C and to its bound (Julia makes TB `T where T<:C`, a UnionAll whose body is
# its variable, and refuses to instantiate it), and dart's static members read through the aliases (Julia has none)
struct _DnaNC
    y::Int64
end
const _DnaAC = _DnaNC
_dna_near_expand(x::Int64)::Int64 = _dna_bits(Bool[_DnaAC(x).y == x, _DnaAC(x) isa _DnaNC, _DnaAC === _DnaNC])

# private_names/private_name_creation_test.dart and private_name_types_test.dart, with private_name_library.dart:
# dart's library-private class, constructed and typed through public aliases (Julia's names are not library
# private; the aliases are the same chain)
struct _DnaPrivateClass
    x::Int64
end
_DnaPrivateClass() = _DnaPrivateClass(-1)
_dna_instance_method(o::_DnaPrivateClass)::Int64 = -1
const _DnaPublicClass = _DnaPrivateClass
const _DnaPrivateTypeDef = _DnaPrivateClass
const _DnaAlsoPublicClass = _DnaPrivateTypeDef
_dna_mk_public() = _DnaPublicClass()
_dna_mk_also_public() = _DnaAlsoPublicClass()
struct _DnaPrivateGenericClass{T} end
const _DnaPublicGenericClass{T} = _DnaPrivateGenericClass{T}
const _DnaPublicGenericClassOfInt = _DnaPrivateGenericClass{Int64}
_dna_capture(::_DnaPublicGenericClass{T}) where {T} = T
function _dna_private_creation(x::Int64)::Int64
    local p, q = _DnaPublicClass(), _DnaAlsoPublicClass(x)
    return _dna_bits(Bool[p.x == -1, _dna_instance_method(p) == -1, q.x == x, _dna_instance_method(q) == -1,
        _DnaPublicClass() === _DnaAlsoPublicClass()])
end
function _dna_private_types(x::Int64)::Int64
    local p0, p1 = _dna_mk_public(), _dna_mk_also_public()
    local g = x > 0 ? _DnaPublicGenericClassOfInt() : _DnaPrivateGenericClass{Float64}()
    return _dna_bits(Bool[p0 isa _DnaAlsoPublicClass, p1 isa _DnaPublicClass, _dna_capture(g) == Int64,
        _DnaPublicGenericClass{Int64} === _DnaPublicGenericClassOfInt])
end

_g("dart_nonfunction_type_aliases", Any[
    ("infer_aliased_instance_creation", (x::Int64) -> _dna_instance(x), Int64(1)),
    ("infer_aliased_factory_invocation", (x::Int64) -> _dna_factory(x), Int64(1)),
    ("generic_aliased_supertype", (x::Int64) -> _dna_supertype(x), Int64(1)),
    ("near_expand_to_type_variable", (x::Int64) -> _dna_near_expand(x), Int64(3)),
    ("private_name_creation", (x::Int64) -> _dna_private_creation(x), Int64(1)),
    ("private_name_types", (x::Int64) -> _dna_private_types(x), Int64(1)),
])
