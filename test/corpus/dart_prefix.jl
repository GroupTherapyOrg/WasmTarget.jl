# dart's tests/language/prefix/, its behavior ported with native Julia as the answer (test/dart_tests.toml). Each
# test imports libraries under a prefix (`import "../library10.dart" as lib10`) and checks computations over their
# classes and functions. A unit is one module and holds no `module` or `import`, so each imported library's
# definitions are written here under fresh `_Dpx` names and the prefix is dropped: the prefix and the library
# boundary are not represented (Julia's form would be a module bound by `import ... as`). Where two libraries define
# one name (test1.dart's and test2.dart's Prefix, prefix21's good and bad getValue), each has its own name. A dart
# class that has subclasses is an abstract type, its constructed instances a concrete subtype; a member is a function
# whose first argument is the receiver; a static member is a function or a constant of the unit; a field dart
# declares `var` holds an Int64, the one type the tests store in it. dart's `var o`, reassigned to values of several
# classes, is one local per value, so no call is on a value typed Any. Each Expect is one Bool pushed in order, and
# a case packs them into one Int64, a bit per check; every value is made at run time from the argument.

_dpx_bits(v::Vector{Bool})::Int64 = (local r = 0; for k in 1:length(v); r |= Int64(v[k]) << (k - 1); end; r)
_dpx_eq!(ck::Vector{Bool}, expected, actual) = (push!(ck, expected == actual); nothing)

# library11.dart: Library11 with a named constructor, the generic Library111, a constant and a function
mutable struct _DpxLibrary11
    fld::Int64
end
_dpx_library11_named_constructor(fld::Int64) = _DpxLibrary11(fld)
_dpx_func(::_DpxLibrary11)::Int64 = 3
_dpx_library11_static_func()::Int64 = 2
const _DPX_LIBRARY11_STATIC_FLD = 1
mutable struct _DpxLibrary111{T}
    fld::T
end
_dpx_library111_named_constructor(::Type{T}, fld::T) where {T} = _DpxLibrary111{T}(fld)
const _DPX_TOP_LEVEL11 = 100
_dpx_top_level_func11()::Int64 = 200

# library10.dart: Library10, whose static_func checks library11 (imported as lib11) and returns 3
mutable struct _DpxLibrary10
    fld::Int64
end
_dpx_func(::_DpxLibrary10)::Int64 = 2
function _dpx_library10_static_func(ck::Vector{Bool})::Int64
    local result = 0
    local obj = _DpxLibrary11(4)
    result = obj.fld
    _dpx_eq!(ck, 4, result)
    result += _dpx_func(obj)
    _dpx_eq!(ck, 7, result)
    result += _dpx_library11_static_func()
    _dpx_eq!(ck, 9, result)
    result += _DPX_LIBRARY11_STATIC_FLD
    _dpx_eq!(ck, 10, result)
    _dpx_eq!(ck, 100, _DPX_TOP_LEVEL11)
    _dpx_eq!(ck, 200, _dpx_top_level_func11())
    return 3
end
const _DPX_LIBRARY10_STATIC_FLD = 4
const _DPX_TOP_LEVEL10 = 10
_dpx_top_level_func10()::Int64 = 20

# library12.dart: Library12, which prefix14's myClass extends (so an abstract type and its exact instances),
# and the abstract Library12Interface
abstract type _DpxLibrary12 end
mutable struct _DpxLibrary12Exact <: _DpxLibrary12
    fld::Int64
end
_dpx_library12(fld::Int64) = _DpxLibrary12Exact(fld)
_dpx_func(::_DpxLibrary12)::Int64 = 2
abstract type _DpxLibrary12Interface end
# Library12's field fld, which its subclass inherits: a getter and a setter on each concrete class, since an
# abstract type has no fields
_dpx_fld(o::_DpxLibrary12Exact)::Int64 = o.fld
_dpx_set_fld!(o::_DpxLibrary12Exact, v::Int64) = (o.fld = v; nothing)

# prefix10_test, prefix101_test and prefix11_test: Test1 to Test4 over library10 and library11, the libraries
# under two prefixes, under one shared prefix, and library10 unprefixed
function _dpx_test1(ck::Vector{Bool}, n::Int64)
    local result = 0
    local obj = _DpxLibrary10(n)
    result = obj.fld
    _dpx_eq!(ck, 1, result)
    result += _dpx_func(obj)
    _dpx_eq!(ck, 3, result)
    result += _dpx_library10_static_func(ck)
    _dpx_eq!(ck, 6, result)
    result += _DPX_LIBRARY10_STATIC_FLD
    _dpx_eq!(ck, 10, result)
    return nothing
end
function _dpx_test2(ck::Vector{Bool}, n::Int64)
    local result = 0
    local obj = _DpxLibrary11(4n)
    result = obj.fld
    _dpx_eq!(ck, 4, result)
    result += _dpx_func(obj)
    _dpx_eq!(ck, 7, result)
    result += _dpx_library11_static_func()
    _dpx_eq!(ck, 9, result)
    result += _DPX_LIBRARY11_STATIC_FLD
    _dpx_eq!(ck, 10, result)
    return nothing
end
_dpx_test3(ck::Vector{Bool}, n::Int64) = (_dpx_eq!(ck, 10n, _DPX_TOP_LEVEL10); _dpx_eq!(ck, 20n, _dpx_top_level_func10()))
_dpx_test4(ck::Vector{Bool}, n::Int64) = (_dpx_eq!(ck, 100n, _DPX_TOP_LEVEL11); _dpx_eq!(ck, 200n, _dpx_top_level_func11()))
function _dpx_prefix10(n::Int64)::Int64
    local ck = Bool[]
    _dpx_test1(ck, n)
    _dpx_test2(ck, n)
    _dpx_test3(ck, n)
    _dpx_test4(ck, n)
    return _dpx_bits(ck)
end

# prefix12_test: Library11's named constructor and Library111<int>'s
function _dpx_prefix12(n::Int64)::Int64
    local ck = Bool[]
    local obj = _dpx_library11_named_constructor(10n)
    _dpx_eq!(ck, 10, obj.fld)
    local result::Int64 = 0
    local obj2 = _dpx_library111_named_constructor(Int64, 10n)
    result = obj2.fld
    _dpx_eq!(ck, 10, result)
    push!(ck, obj2 isa _DpxLibrary111{Int64})
    return _dpx_bits(ck)
end

# prefix14_test: library12's types in a typedef (a function value), an implemented interface, a superclass, static
# methods' signatures and fields
mutable struct _DpxP14MyInterface <: _DpxLibrary12Interface
    myfld::_DpxLibrary12
end
function _dpx_add_objects(o::_DpxP14MyInterface, value1::_DpxLibrary12, value2::_DpxLibrary12)::_DpxLibrary12
    _dpx_set_fld!(o.myfld, _dpx_fld(value1) + _dpx_fld(value2) + _dpx_fld(o.myfld))
    return o.myfld
end
mutable struct _DpxP14MyClass <: _DpxLibrary12
    fld::Int64
end
_dpx_fld(o::_DpxP14MyClass)::Int64 = o.fld
_dpx_set_fld!(o::_DpxP14MyClass, v::Int64) = (o.fld = v; nothing)
_dpx_p14_my_class_func1()::_DpxLibrary12 = _dpx_library12(10)
_dpx_p14_my_class_func2(param::_DpxLibrary12)::_DpxLibrary12 = param
struct _DpxP14MyClass1
    fld1::_DpxLibrary12
end
_dpx_p14_my_class1(value::Int64) = _DpxP14MyClass1(_dpx_library12(value))
struct _DpxP14MyClass2
    fld2::_DpxLibrary12
end
function _dpx_prefix14(n::Int64)::Int64
    local ck = Bool[]
    local o1 = _dpx_p14_my_class_func1()
    _dpx_eq!(ck, 2, _dpx_func(o1))
    local o2 = _DpxP14MyClass(10n)
    _dpx_eq!(ck, 10, o2.fld)
    local func = _dpx_p14_my_class_func2
    _dpx_eq!(ck, 2, _dpx_func(func(_dpx_library12(10n))))
    _dpx_eq!(ck, 10, _dpx_fld(func(_dpx_library12(10n))))
    local o3 = _dpx_p14_my_class1(100n)
    _dpx_eq!(ck, 2, _dpx_func(o3.fld1))
    _dpx_eq!(ck, 100, _dpx_fld(o3.fld1))
    local o4 = _DpxP14MyClass2(_dpx_library12(200n))
    _dpx_eq!(ck, 2, _dpx_func(o4.fld2))
    _dpx_eq!(ck, 200, _dpx_fld(o4.fld2))
    local o5 = _DpxP14MyInterface(_dpx_library12(100n))
    _dpx_eq!(ck, 2, _dpx_func(o5.myfld))
    _dpx_eq!(ck, 100, _dpx_fld(o5.myfld))
    local o6 = _dpx_add_objects(o5, _dpx_library12(200n), _dpx_library12(300n))
    _dpx_eq!(ck, 2, _dpx_func(o6))
    _dpx_eq!(ck, 600, _dpx_fld(o6))
    return _dpx_bits(ck)
end

# prefix15_test: library12's types as type arguments of a generic interface and class, and a generic method's
# tear-off (a closure over its receiver) as a function value
mutable struct _DpxP15MyInterface{T<:_DpxLibrary12} <: _DpxLibrary12Interface
    myfld::T
end
function _dpx_add_objects(o::_DpxP15MyInterface{T}, value1::T, value2::T)::T where {T}
    _dpx_set_fld!(o.myfld, _dpx_fld(value1) + _dpx_fld(value2) + _dpx_fld(o.myfld))
    return o.myfld
end
struct _DpxP15MyClass2{T}
    fld2::T
end
_dpx_p15_func(::_DpxP15MyClass2{T}, val::T) where {T} = val
function _dpx_prefix15(n::Int64)::Int64
    local ck = Bool[]
    local o1 = _DpxP15MyClass2{_DpxLibrary12}(_dpx_library12(100n))
    local func = (param::_DpxLibrary12) -> _dpx_p15_func(o1, param)
    _dpx_eq!(ck, 2, _dpx_func(func(_dpx_library12(10n))))
    _dpx_eq!(ck, 10, _dpx_fld(func(_dpx_library12(10n))))
    local o2 = _DpxP15MyClass2{_DpxLibrary12}(_dpx_library12(200n))
    _dpx_eq!(ck, 2, _dpx_func(o2.fld2))
    _dpx_eq!(ck, 200, _dpx_fld(o2.fld2))
    local o3 = _DpxP15MyInterface{_DpxLibrary12}(_dpx_library12(100n))
    _dpx_eq!(ck, 2, _dpx_func(o3.myfld))
    _dpx_eq!(ck, 100, _dpx_fld(o3.myfld))
    local o4 = _dpx_add_objects(o3, _dpx_library12(200n), _dpx_library12(300n))
    _dpx_eq!(ck, 2, _dpx_func(o4))
    _dpx_eq!(ck, 600, _dpx_fld(o4))
    return _dpx_bits(ck)
end

# test1.dart and test2.dart (prefix_test), new_test1.dart and new_test2.dart (new_test): two classes named Prefix,
# the first reading the second's constant foo through its prefix
const _DPX_TEST1_PREFIX_FOO = 43
const _DPX_TEST2_PREFIX_FOO = 42
_dpx_test1_prefix_get_source()::Int64 = _DPX_TEST1_PREFIX_FOO
_dpx_test1_prefix_get_import()::Int64 = _DPX_TEST2_PREFIX_FOO
const _DPX_NEW_TEST1_PREFIX_FOO = 43
const _DPX_NEW_TEST2_PREFIX_FOO = 42
_dpx_new_test1_prefix_get_source()::Int64 = _DPX_NEW_TEST1_PREFIX_FOO
_dpx_new_test1_prefix_get_import()::Int64 = _DPX_NEW_TEST2_PREFIX_FOO
_dpx_prefix_test(n::Int64)::Int64 = Int64(_dpx_test1_prefix_get_source() == _dpx_test1_prefix_get_import() + n)
_dpx_new_test(n::Int64)::Int64 = Int64(_dpx_new_test1_prefix_get_source() == _dpx_new_test1_prefix_get_import() + n)

# prefix21_good_lib.dart and prefix21_bad_lib.dart: a getter getValue in each, returning its library's function
_dpx_p21_good_function(x::Int64)::Int64 = x
_dpx_p21_good_get_value() = _dpx_p21_good_function
_dpx_p21_bad_function(x::Int64)::Int64 = x << 1
_dpx_p21_bad_get_value() = _dpx_p21_bad_function
function _dpx_prefix21(n::Int64)::Int64
    local ck = Bool[]
    _dpx_eq!(ck, _dpx_p21_good_get_value()(n), 42)
    _dpx_eq!(ck, _dpx_p21_bad_get_value()(n), 84)
    return _dpx_bits(ck)
end

# prefix24_lib1.dart (lib1_foo, calling prefix24_lib2.dart's bar through its prefix X) and prefix24_lib3.dart
# (class X and its static bar)
_dpx_p24_lib2_bar() = "prefix24_lib2_bar"
_dpx_p24_lib1_foo() = _dpx_p24_lib2_bar()
_dpx_p24_x_bar() = "static method bar of class X"
function _dpx_prefix24(n::Int64)::Int64
    local ck = Bool[]
    _dpx_eq!(ck, "static method bar of class X", n > 0 ? _dpx_p24_x_bar() : _dpx_p24_lib1_foo())
    _dpx_eq!(ck, "prefix24_lib2_bar", n > 0 ? _dpx_p24_lib1_foo() : _dpx_p24_x_bar())
    return _dpx_bits(ck)
end

# shadow_runtime_test: P<int>().test(), a read of library10's static field and a local named as the prefix
struct _DpxShadowP{T} end
_dpx_shadow_test(::_DpxShadowP) = nothing
function _dpx_shadow(n::Int64)::Int64
    local ck = Bool[]
    _dpx_shadow_test(_DpxShadowP{Int64}())
    let result = 0
        result = _DPX_LIBRARY10_STATIC_FLD * n
        _dpx_eq!(ck, 4, result)
    end
    let lib10 = n
        _dpx_eq!(ck, 2, lib10 + 1)
    end
    return _dpx_bits(ck)
end

_g("dart_prefix", Any[
    ("new", (x::Int64) -> _dpx_new_test(x), Int64(1)),
    ("prefix101", (x::Int64) -> _dpx_prefix10(x), Int64(1)),
    ("prefix10", (x::Int64) -> _dpx_prefix10(x), Int64(1)),
    ("prefix11", (x::Int64) -> _dpx_prefix10(x), Int64(1)),
    ("prefix12", (x::Int64) -> _dpx_prefix12(x), Int64(1)),
    ("prefix14", (x::Int64) -> _dpx_prefix14(x), Int64(1)),
    ("prefix15", (x::Int64) -> _dpx_prefix15(x), Int64(1)),
    ("prefix21", (x::Int64) -> _dpx_prefix21(x), Int64(42)),
    ("prefix24", (x::Int64) -> _dpx_prefix24(x), Int64(1)),
    ("prefix", (x::Int64) -> _dpx_prefix_test(x), Int64(1)),
    ("shadow_runtime", (x::Int64) -> _dpx_shadow(x), Int64(1)),
])
