# ---- tests/language/regress: dart's regression tests whose checks Julia decides, native Julia the answer ----
# Each case ports the run-time checks of one file of dart's tests/language/regress at the pin. A dart class that has
# subclasses is an abstract type, since Julia cannot subtype a concrete type; a member is a function whose first
# argument is the receiver, so a call reaches the subclass's method by dispatch, and a mixin's members are methods on
# the type its user declares. A dart global a case changes is a Vector or a Ref the case makes, and a value dart reads
# through `dynamic` is held as Any where the check is about that, so Julia's isa, typeassert and === decide it at run
# time. A check's value is Julia's: `null` interpolates as `nothing`, an integer shift past the width is Julia's, and a
# throw is Julia's exception (MethodError for a call dart answers with NoSuchMethodError). Several checks are packed in
# one tuple or one Int64 bit by bit.

# r24720: B extends A<int>, its constructor redirecting to B.foo
abstract type _RgR24720A{T} end
struct _RgR24720B <: _RgR24720A{Int64} end
_rg_r24720_b_foo() = _RgR24720B()
_rg_r24720_b() = _rg_r24720_b_foo()
function _rg_r24720(n::Int64)
    x = n > 0 ? _rg_r24720_b() : nothing
    return _dw_facts(x isa _RgR24720B, x isa _RgR24720A{Int64}, x isa _RgR24720A{String})
end

# regress10204: a field read through a getter answering this or a new A, refined with the null selector twice
struct _Rg10204Tupe end
struct _Rg10204A end
struct _Rg10204Node
    selector::Nothing
    inputs::Dict{String,_Rg10204Tupe}
    is_call_on_interceptor::Bool
end
_rg10204_node() = _Rg10204Node(nothing, Dict{String,_Rg10204Tupe}("a" => _Rg10204Tupe(), "b" => _Rg10204Tupe()), false)
_rg10204_instruction_type(t::_Rg10204Tupe, a::Int64) = a == 2 ? t : _Rg10204A()
_rg10204_refine(t::_Rg10204Tupe, a, b) = string(a, b)
_rg10204_dart_receiver(nd::_Rg10204Node) = nd.is_call_on_interceptor ? nd.inputs["a"] : nd.inputs["b"]
_rg10204_visit(::_Rg10204A, node::_Rg10204Node, a::Int64) =
    _rg10204_refine(_rg10204_instruction_type(_rg10204_dart_receiver(node), a), node.selector, node.selector)
_rg10204(n::Int64) = _rg10204_visit(last(_Rg10204A[_Rg10204A()]), _rg10204_node(), n + 1)

# regress10321: a local computed from fields before they are reassigned
mutable struct _Rg10321A
    a::Int64
    b::Int64
    c::Int64
end
_rg10321_new(g::Int64) = _Rg10321A(0, 42, g)
function _rg10321_foo(x::_Rg10321A)
    start = x.a - 1
    x.a = 54
    x.b = x.b == 42 ? 32 : 42
    return start
end
function _rg10321_bar(x::_Rg10321A)
    start = x.a - x.c - 1
    x.a = 42
    x.b = x.b == 42 ? 32 : 42
    return start
end
_rg10321(n::Int64) = _dw_facts(_rg10321_foo(_rg10321_new(53 + n)), _rg10321_bar(_rg10321_new(53 + n)))

# regress10581: a local of the abstract type set in a switch (an if chain in Julia) or an if, then updated
abstract type _Rg10581AxesObject end
struct _Rg10581Point2DObject <: _Rg10581AxesObject end
struct _Rg10581BestFitObject <: _Rg10581AxesObject end
_rg10581_update(::_Rg10581Point2DObject, r::Base.RefValue{String}) = (r[] *= "P"; nothing)
_rg10581_update(::_Rg10581BestFitObject, r::Base.RefValue{String}) = (r[] *= "B"; nothing)
function _rg10581_add(type::Int64, r::Base.RefValue{String})
    a = nothing
    if type == 100
        a = _Rg10581Point2DObject()
    elseif type == 200
        a = _Rg10581BestFitObject()
    end
    a !== nothing && _rg10581_update(a, r)
    return nothing
end
function _rg10581_add2(type::Int64, r::Base.RefValue{String})
    a = nothing
    if type == 100
        a = _Rg10581Point2DObject()
    elseif type == 200
        a = _Rg10581BestFitObject()
    end
    if a !== nothing
        _rg10581_update(a, r)
    end
    return nothing
end
function _rg10581(n::Int64)
    r = Ref("")
    _rg10581_add(99 + n, r)
    _rg10581_add(199 + n, r)
    _rg10581_add2(99 + n, r)
    _rg10581_add2(199 + n, r)
    return r[]
end

# regress10721: a parameter used in a closure where it is no Map, and a parameter a closure updates
function _rg10721_use(arg1; arg2::Union{Nothing,Int64} = nothing)
    if arg1 isa AbstractDict
        return first(map(key -> arg1[key], collect(keys(arg1))))
    else
        return ""
    end
end
function _rg10721_update(arg0::Int64)
    local arg1::Int64 = arg0
    if arg1 isa AbstractDict
        return () -> (arg1 = 42)
    else
        return () -> (arg1 = arg1 + 42)
    end
end
_rg10721(n::Int64) = _dw_facts(_rg10721_use(n), _rg10721_update(n)())

# regress10747: a field cast to the class's type variable and to B<T>
struct _Rg10747B{T} end
struct _Rg10747A{T}
    field::Any
end
_rg10747_as_t(a::_Rg10747A{T}) where {T} = a.field::T
_rg10747_as_b(a::_Rg10747A{T}) where {T} = a.field::_Rg10747B{T}
_rg10747_type_error(f) = try
    f()
    Int64(0)
catch e
    e isa TypeError ? Int64(1) : Int64(2)
end
function _rg10747(n::Int64)
    v = 41 + n
    b = _Rg10747B{Int64}()
    return _dw_facts(_rg10747_as_t(_Rg10747A{Int64}(v)), _rg10747_type_error(() -> _rg10747_as_t(_Rg10747A{String}(v))),
                     _rg10747_as_b(_Rg10747A{Int64}(b)) === b, _rg10747_type_error(() -> _rg10747_as_b(_Rg10747A{String}(b))))
end

# regress10783: a method called on a local left null by a false branch
struct _Rg10783C end
_rg10783_foo(::_Rg10783C, y::Int64) = y
function _rg10783(n::Int64)
    r = Int64(0)
    for b in [(n > 5, "pig")]
        c = nothing
        if b[1]
            c = _Rg10783C()
        end
        r += try
            _rg10783_foo(c, b[2])
            Int64(0)
        catch e
            e isa MethodError ? Int64(1) : Int64(2)
        end
    end
    return r
end

# regress10996: optional and named parameters named as a prefixed library's variables
const _RG10996_LIB_A = 3
const _RG10996_LIB_B = 4
const _RG10996_LIB_C = 5
const _RG10996_LIB_D = 6
_rg10996_foo(a, b = nothing) = a + b + _RG10996_LIB_A + _RG10996_LIB_B
_rg10996_bar(c; d = nothing) = c + d + _RG10996_LIB_C + _RG10996_LIB_D
_rg10996(n::Int64) = _dw_facts(_rg10996_foo(n, 2n), _rg10996_foo(7n, 8n), _rg10996_bar(3n; d = 4n), _rg10996_bar(7n; d = 8n))

# regress11010: a top-level object with a call method, called
struct _Rg11010Caller end
(c::_Rg11010Caller)(a, b) = a + b
_rg11010_caller() = _Rg11010Caller()
function _rg11010(n::Int64)
    c = _rg11010_caller()
    c(42n, 87n) != 42n + 87n && error("unexpected result")
    return c(42n, 87n)
end

# regress11800: an element stored at an index, the list made filled with null
_rg11800_test(a::Vector{Any}, v::Int64) = (a[v + 1] = v; nothing)
function _rg11800(n::Int64)
    list = Any[nothing, nothing]
    for i in 0:19
        _rg11800_test(list, n)
    end
    return _dw_facts(list[1] === nothing, list[2] === n)
end

# regress12023: a switch on a list element reading the next element as an int
function _rg12023(n::Int64)
    test = String["f", string(4 + n), "s", string(5 + n)]
    len = length(test)
    i = 0
    out = Tuple{Bool,Int64}[]
    while i < len
        action = test[i + 1]
        i += 1
        if action == "f" || action == "s"
            action = test[i]
            value = parse(Int64, test[i + 1])
            i += 1
            push!(out, (action == "f", value))
        end
    end
    return out
end

# regress12118: a subclass's implicit constructor reaching the superclass's named parameter default, a constant
const _RG12118_X = 42
abstract type _Rg12118A end
struct _Rg12118B <: _Rg12118A
    x::Int64
end
_rg12118_a_x(; x = _RG12118_X) = x
_rg12118_b() = _Rg12118B(_rg12118_a_x())
function _rg12118(n::Int64)
    b = n > 0 ? _rg12118_b() : _Rg12118B(_rg12118_a_x(; x = n))
    b.x != 42 && error("Test failed")
    return b.x
end

# regress12284: a constructor holding a closure, and its redirection passing a String to param + 42
mutable struct _Rg12284A
    field::Int64
end
function _rg12284_new(param)
    a = _Rg12284A(-1)
    bar = () -> 42
    a.field = param + 42
    return a
end
_rg12284_redirect() = _rg12284_new("foo")
function _rg12284(n::Int64)
    t = try
        _rg12284_redirect()
        Int64(0)
    catch e
        e isa ArgumentError || e isa TypeError || e isa MethodError ? Int64(1) : Int64(2)
    end
    return _dw_facts(_rg12284_new(42n).field, t)
end

# regress12288: a getter recursing through the parent chain and adding to the list it returns
struct _Rg12288Element
    parent::Union{Nothing,_Rg12288Element}
end
function _rg12288_path0(e::_Rg12288Element)::Vector{_Rg12288Element}
    p = e.parent
    if p === nothing
        return _Rg12288Element[e]
    else
        list = _rg12288_path0(p)
        push!(list, e)
        return list
    end
end
function _rg12288(n::Int64)
    parent = _Rg12288Element(nothing)
    child = _Rg12288Element(parent)
    for k in 2:n
        child = _Rg12288Element(child)
    end
    return length(_rg12288_path0(child))
end

# regress12336: a parameter reassigned inside an is check, the list it was saved in
function _rg12336_foo(a, b)
    () -> 42
    if a isa AbstractVector
        saved = a
        a = length(a)
        b = saved
    end
    return Any[a, b]
end
function _rg12336(n::Int64)
    r1 = _rg12336_foo(n, 2n)
    r2 = _rg12336_foo(Any[], 2n)
    return _dw_facts(r1[1]::Int64, r1[2]::Int64, r2[1]::Int64, length(r2[2]::Vector{Any}))
end

# regress13179: a parameter whose default is the function itself, called with null
function _rg13179_f(count::Vector{Int64}, f = _rg13179_f)
    count[1] += 1
    if f !== nothing
        f(count, nothing)
    end
    return nothing
end
function _rg13179(n::Int64)
    count = Int64[n - 1]
    _rg13179_f(count)
    return count[1]
end

# regress13673: a Type stored in a field and read back
struct _Rg13673Bar
    field::Type
end
_rg13673_foo(b::_Rg13673Bar) = b.field
_rg13673(n::Int64) = _rg13673_foo(_Rg13673Bar(n > 0 ? String : Int64)) isa Type

# regress14242: a type literal used as a map key in a cascade
mutable struct _Rg14242A
    bar::Union{Nothing,Int64}
    foo::Dict{Type,Int64}
end
function _rg14242(n::Int64)
    a = _Rg14242A(nothing, Dict{Type,Int64}())
    a.foo[Any] = 53 + n
    a.bar = 41 + n
    return first(keys(a.foo)) isa Type
end

# regress15702: a num field multiplied and truncated to an int
mutable struct _Rg15702Amount
    value::Union{Int64,Float64}
end
_rg15702(n::Int64) = trunc(Int64, _Rg15702Amount(2.5 * n).value * 10)

# regress179942377: null is T, T bound to int? through B<T> extends A<T?>
abstract type _Rg179942377A{T} end
struct _Rg179942377B{T} <: _Rg179942377A{Union{Nothing,T}} end
_rg179942377_test(::_Rg179942377A{T}) where {T} = nothing isa T
_rg179942377(n::Int64) = _rg179942377_test(n > 0 ? _Rg179942377B{Int64}() : _Rg179942377B{String}())

# regress18435: local functions whose optional parameters default to a local constant and to a literal
function _rg18435(n::Int64)
    missing_value = "MISSING_VALUE"
    foo(p1 = missing_value, p2 = missing_value) = (p1, p2)
    bar(p1 = "MISSING_VALUE", p2 = "MISSING_VALUE") = (p1, p2)
    return (foo("P$n", "P$(n + 1)"), bar("P$n", "P$(n + 1)"), foo())
end

# regress18713 and its legacy twin: a mixin application's getters returning its own and its superclass's type variable
abstract type _Rg18713T{X} end
struct _Rg18713TS{A,B} <: _Rg18713T{A} end
_rg18713_t_type(::_Rg18713T{X}) where {X} = X
_rg18713_get_t_type(::_Rg18713T{X}) where {X} = X
_rg18713_s_type(::_Rg18713TS{A,B}) where {A,B} = B
_rg18713_get_s_type(::_Rg18713TS{A,B}) where {A,B} = B
_rg18713_dyn(x) = x
function _rg18713(n::Int64)
    ts = n > 0 ? _Rg18713TS{Int64,String}() : _Rg18713TS{String,Int64}()
    return _dw_facts(_rg18713_s_type(ts) === String, _rg18713_t_type(ts) === Int64, _rg18713_get_s_type(ts) === String,
                     _rg18713_get_t_type(ts) === Int64, _rg18713_s_type(_rg18713_dyn(ts)) === String,
                     _rg18713_t_type(_rg18713_dyn(ts)) === Int64, _rg18713_get_s_type(_rg18713_dyn(ts)) === String,
                     _rg18713_get_t_type(_rg18713_dyn(ts)) === Int64)
end

# regress20476: returns in nested finally blocks, the outermost's answering
function _rg20476_foo(n::Int64)
    try
        try
            return n
        catch e1
        finally
            return n + 2
        end
    catch e2
    finally
        return n + 4
    end
end
_rg20476(n::Int64) = _rg20476_foo(n)

# regress20840: a constructor calling a method from a forEach closure before setting the field it reads
mutable struct _Rg20840SomeClass
    some_field::Any
end
struct _Rg20840Object end
function _rg20840_some_method(s::_Rg20840SomeClass)
    s.some_field !== nothing && error("FAIL")
    return nothing
end
function _rg20840_new(n::Int64)
    s = _Rg20840SomeClass(nothing)
    foreach(o -> _rg20840_some_method(s), Int64[n])
    s.some_field = _Rg20840Object()
    return s
end
_rg20840(n::Int64) = _rg20840_new(n).some_field isa _Rg20840Object

# regress21998_1 to _4: a method named max shadowing dart:math's max, and the libraries' own max functions
struct _Rg21998C end
_rg21998_max(::_Rg21998C, a) = a
_rg21998_lib1_max(a::String, b::String, c::String) = string(a, b, c)
_rg21998_lib2_max(a, b) = max(a, b)
_rg21998_lib3_max(a, b) = max(a, b)
_rg21998_1(n::Int64) = _rg21998_max(_Rg21998C(), max(2n, 4n))
_rg21998_2(n::Int64) = _rg21998_max(_Rg21998C(), max(2n, length(_rg21998_lib1_max("a", "b", "cd"))))
_rg21998_3(n::Int64) = _rg21998_max(_Rg21998C(), max(_rg21998_lib2_max(n, 2n), length(_rg21998_lib1_max("a", "b", "cd"))))
_rg21998_4(n::Int64) = _rg21998_max(_Rg21998C(),
                                    max(_rg21998_lib3_max(0, _rg21998_lib2_max(n, 2n)), length(_rg21998_lib1_max("a", "b", "cd"))))

# regress22700: a factory reading its class's type variable through WrapT<T>.type and directly
struct _Rg22700WrapT{T} end
_rg22700_type(::_Rg22700WrapT{T}) where {T} = T
struct _Rg22700MyClass{T} end
_rg22700_works(::Type{T}) where {T} = (_rg22700_type(_Rg22700WrapT{T}()) === String, _Rg22700MyClass{T}())
_rg22700_works2(::Type{T}) where {T} = (T === String, _Rg22700MyClass{T}())
_rg22700(n::Int64) = n > 0 ? _dw_facts(_rg22700_works(String)[1], _rg22700_works2(String)[1]) :
                     _dw_facts(_rg22700_works(Int64)[1], _rg22700_works2(Int64)[1])

# regress22719: a class iterable through IterableMixin's iterator getter, iterated by a for-in loop: Base's
# iteration protocol, methods on the abstract type the iterator getter is declared on
abstract type _Rg22719A end
abstract type _Rg22719C <: _Rg22719A end
struct _Rg22719D <: _Rg22719C
    list::Vector{Int64}
end
_rg22719_iterator(d::_Rg22719D) = d.list
Base.iterate(c::_Rg22719C) = iterate(_rg22719_iterator(c))
Base.iterate(c::_Rg22719C, s) = iterate(_rg22719_iterator(c), s)
function _rg22719(n::Int64)
    d = _Rg22719D(collect(n:(n + 4)))
    expected = 1
    ok = true
    for i in d
        ok &= expected == i
        expected += 1
    end
    return _dw_facts(ok, expected)
end

# regress22777: a do-while whose body continues to a condition that throws (testSync)
function _rg22777_test_sync(a::Vector{Int64})
    while true
        throw("Error") || break
    end
    a[1] = 100
    return nothing
end
function _rg22777(n::Int64)
    a = Int64[n - 1]
    e1 = try
        _rg22777_test_sync(a)
        false
    catch e
        e == "Error"
    end
    return _dw_facts(e1, a[1])
end

# regress22822: a closure returned from inside a for loop in a try whose finally assigns the captured parameter
function _rg22822_test(b0::Int64)
    local b::Int64 = b0
    try
        for i in 0:9
            return () -> i + b
        end
    finally
        b = 10
    end
    return () -> -1
end
_rg22822(n::Int64) = _rg22822_test(n - 1)()

# regress22858: local functions in nested blocks and a do-while body, the outer local read in each
function _rg22858(n::Int64)
    good = n > 0 ? "good" : "bad"
    function f1()
        begin
            bad = "bad"
            f2() = bad
        end
        r1 = good == "good"
        r2 = false
        while true
            r2 = good == "good"
            ugly = 0
            f3() = ugly
            break
        end
        return (r1, r2)
    end
    return f1()
end

# regress23046: a constant string interpolating a later one before a double quote, both keys of a const map
const _RG23046_Y = "foo"
_rg23046_x() = "$(_RG23046_Y)\""
function _rg23046(n::Int64)
    x = _rg23046_x()
    m = Dict{String,Int64}(x => n - 1, _RG23046_Y => n)
    return _dw_facts(x == "foo\"", length(m))
end

# regress23537: closures made in try and finally blocks capturing a parameter and locals the finally blocks assign
function _rg23537_test(a0::Int64, d::Vector{Any})
    local a::Int64 = a0
    while true
        try
            local b::Union{Nothing,Int64} = nothing
            try
                for i in 0:9
                    return () -> i + a + b
                end
            finally
                b = 10
                while true
                    c = 5
                    d[1] = () -> a + b + c
                    break
                end
            end
        finally
            a = 1
        end
        break
    end
    return () -> -1
end
_rg23537(n::Int64) = _rg23537_test(n - 1, Any[nothing])()
function _rg23537_d(n::Int64)
    d = Any[nothing]
    _rg23537_test(n - 1, d)
    return d[1]()
end

# regress23650: a factory returning C<T>.foo() from a try with a finally
struct _Rg23650C{T} end
_rg23650_foo(::Type{T}) where {T} = _Rg23650C{T}()
function _rg23650_new(::Type{T}) where {T}
    try
        return _rg23650_foo(T)
    finally
    end
end
function _rg23650(n::Int64)
    c = n > 0 ? _rg23650_new(Int64) : _rg23650_new(String)
    return _dw_facts(c isa _Rg23650C{Int64}, c isa _Rg23650C{String})
end

# regress23746: B<int> made directly and by A<int, String>'s getter have one runtime type
struct _Rg23746A{T,U} end
struct _Rg23746B{T} end
_rg23746_b(::_Rg23746A{T,U}) where {T,U} = _Rg23746B{T}()
_rg23746_test(a, b) = typeof(a) === typeof(b)
_rg23746(n::Int64) = _rg23746_test(_Rg23746B{Int64}(), n > 0 ? _rg23746_b(_Rg23746A{Int64,String}()) : _rg23746_b(_Rg23746A{String,Int64}()))

# regress24283: arithmetic right shifts by more than the value's width
function _rg24283(n::Int64)
    i = n << 30
    j = -i
    r1 = (i >> 37, j >> 37)
    i = n << 50
    j = -i
    return (r1, (i >> 67, j >> 67))
end

# regress26453: a local function interpolating two local constants and two captured locals
function _rg26453_foo(n::Int64)
    a = 1
    b = 2
    c = 2 + n
    d = 3 + n
    function bar()
        r = Int64(0)
        "$(a)" != "1" && (r |= 1)
        "$(b)" != "2" && (r |= 2)
        "$(c)" != "3" && (r |= 4)
        "$(d)" != "4" && (r |= 8)
        return r
    end
    return bar()
end
function _rg26453(n::Int64)
    r = Int64(0)
    for i in 1:(50 * n)
        r |= _rg26453_foo(n)
    end
    return r
end

# regress26530: a trace through a thrown int caught by type, a rethrow from a try with a finally, and the outer catch
function _rg26530(n::Int64)
    trace = ""
    x = n - 1
    try
        try
            x0 = x
            x += 1
            throw(x0)
        catch e
            if e isa Int64
                trace *= "$e"
                trace *= "-$x"
                x += 1
                try
                    x += 1
                    rethrow()
                finally
                    trace *= "-f"
                    x += 1
                end
            else
                rethrow()
            end
        end
    catch e
        trace *= "-c"
        trace *= e isa Int64 ? "-$e" : "-?"
        trace *= "-$x"
    end
    return trace
end

# regress27164: a const constructor storing a top-level function in a field, called through it
_rg27164_simple_echo(arg::String) = arg
struct _Rg27164Echo{F}
    echo::F
end
_rg27164_echo() = _Rg27164Echo(_rg27164_simple_echo)
_rg27164(n::Int64) = _rg27164_echo().echo("hello"^n)

# regress27957 and its legacy twin: two libraries' classes named Superclass, each with an empty mixin applied
abstract type _Rg27957S1Superclass end
abstract type _Rg27957S2Superclass end
_rg27957_m(::_Rg27957S1Superclass) = 1
_rg27957_m(::_Rg27957S2Superclass) = 2
struct _Rg27957C1 <: _Rg27957S1Superclass end
struct _Rg27957C2 <: _Rg27957S2Superclass end
_rg27957(n::Int64) = _dw_facts(_rg27957_m(n > 0 ? _Rg27957C1() : _Rg27957C2()), _rg27957_m(n > 0 ? _Rg27957C2() : _Rg27957C1()))

# regress28268: static, instance and top-level getters and setters sharing names, each Julia function of its own name;
# the compile-time-error sections removed as the multitest's none section does
_rg28268_printx(actual::Vector{String}, x) = (push!(actual, string(x)); nothing)
struct _Rg28268E
    d::String
    e::String
end
_rg28268_e_new() = _Rg28268E("get d", "get e")
_rg28268_e_a() = "get a"
_rg28268_e_a!(actual, o) = _rg28268_printx(actual, "set a: $o")
const _RG28268_E_B = "get b"
_rg28268_e_b!(actual, o) = _rg28268_printx(actual, "set b: $o")
_rg28268_e_c!(actual, o) = _rg28268_printx(actual, "set c: $o")
_rg28268_d!(actual, ::_Rg28268E, o) = _rg28268_printx(actual, "set d: $o")
const _RG28268_E_F = "get f"
_rg28268_g!(actual, ::_Rg28268E, v) = _rg28268_printx(actual, "set g: $v")
_rg28268_h!(actual, ::_Rg28268E, v) = _rg28268_printx(actual, "set h: $v")
function _rg28268_foo(actual, s::_Rg28268E)
    _rg28268_printx(actual, s.e)
    _rg28268_printx(actual, s.e)
    _rg28268_printx(actual, _RG28268_E_F)
    _rg28268_printx(actual, _RG28268_E_F)
    _rg28268_g!(actual, s, "set g")
    _rg28268_h!(actual, s, "set h")
    return nothing
end
_rg28268_top_e!(actual, v) = _rg28268_printx(actual, "Setting top-level e: $v")
_rg28268_top_f!(actual, v) = _rg28268_printx(actual, "Setting top-level f: $v")
const _RG28268_G = "get g"
const _RG28268_H = "get h"
const _RG28268_X = 42
const _RG28268_Y = 42
_rg28268_top_x!(actual, v) = _rg28268_printx(actual, "Setting top-level x: $v")
_rg28268_top_y!(actual, v) = _rg28268_printx(actual, "Setting top-level y: $v")
function _rg28268(n::Int64)
    actual = String[]
    set = "set E"^n
    _rg28268_printx(actual, _rg28268_e_a())
    _rg28268_e_a!(actual, set)
    _rg28268_printx(actual, _rg28268_e_a())
    _rg28268_printx(actual, _RG28268_E_B)
    _rg28268_e_b!(actual, set)
    _rg28268_printx(actual, _RG28268_E_B)
    _rg28268_e_c!(actual, set)
    e_instance = _rg28268_e_new()
    _rg28268_printx(actual, e_instance.d)
    _rg28268_d!(actual, e_instance, "set eInstance")
    _rg28268_printx(actual, e_instance.d)
    _rg28268_foo(actual, e_instance)
    _rg28268_top_e!(actual, "set e")
    _rg28268_top_f!(actual, "set f")
    _rg28268_printx(actual, _RG28268_G)
    _rg28268_printx(actual, _RG28268_G)
    _rg28268_printx(actual, _RG28268_H)
    _rg28268_printx(actual, _RG28268_H)
    _rg28268_printx(actual, _RG28268_X)
    _rg28268_top_x!(actual, "Hello world!")
    _rg28268_printx(actual, _RG28268_X)
    _rg28268_printx(actual, _RG28268_Y)
    _rg28268_top_y!(actual, "Hello world!")
    _rg28268_printx(actual, _RG28268_Y)
    return actual
end

# regress28610: a field and a local named Function
struct _Rg28610A
    Function::Int64
end
_rg28610_a() = _Rg28610A(0)
function _rg28610(n::Int64)
    Function = n - 1
    return Function == _rg28610_a().Function
end

# regress29243: function-typed top-level variables and a list of them, the list's element passed to a function calling it;
# the list is a tuple of the two closures, whose element types Julia keeps (a Vector{Function} element is a dynamic call)
_rg29243_x() = () -> 42
function _rg29243(n::Int64)
    y = x -> x()
    l = (() -> 41 + n, _rg29243_x())
    return y(l[2])
end

# regress30669 and its legacy twin: compareTo of M reached through classes extending M, mixing it in and applying it
abstract type _Rg30669M end
struct _Rg30669C <: _Rg30669M end
struct _Rg30669D <: _Rg30669M end
struct _Rg30669E <: _Rg30669M end
_rg30669_compare_to(::_Rg30669M, x::Int64) = iseven(x) ? 1 : -1
_rg30669l_compare_to(::_Rg30669M, x::Int64) = iseven(x) ? 37 : -37
function _rg30669_check(c::_Rg30669M, n::Int64)
    t = try
        _rg30669_compare_to(c, "42")
        Int64(0)
    catch e
        e isa MethodError ? Int64(1) : Int64(2)
    end
    return (_rg30669_compare_to(c, 41 + n), _rg30669_compare_to(c, 40 + n), t)
end
_rg30669(n::Int64) = (_rg30669_check(_Rg30669C(), n), _rg30669_check(_Rg30669D(), n), _rg30669_check(_Rg30669E(), n))
_rg30669l_check(c::_Rg30669M, n::Int64) = (_rg30669l_compare_to(c, 41 + n), _rg30669l_compare_to(c, 40 + n))
_rg30669l(n::Int64) = (_rg30669l_check(_Rg30669C(), n), _rg30669l_check(_Rg30669D(), n), _rg30669l_check(_Rg30669E(), n))

# regress30927: D's m(Object) reached for a String, not B's m(int); C's abstract m(Object) is no method
abstract type _Rg30927B end
abstract type _Rg30927C <: _Rg30927B end
struct _Rg30927D <: _Rg30927C end
_rg30927_m(::_Rg30927B, v::Int64) = v + 42
_rg30927_m(::_Rg30927D, v) = "hi $(v)!"
_rg30927(n::Int64) = _rg30927_m(_Rg30927D(), "world"^n)

# regress31057: generic local functions nested three deep returning their type variables and the class's
struct _Rg31057Foo{T} end
function _rg31057_a(::_Rg31057Foo{T}, ::Type{A}) where {T,A}
    function b(::Type{B}) where {B}
        c(::Type{C}) where {C} = (T, A, B, C)
        return c
    end
    return b
end
function _rg31057(n::Int64)
    r = n > 0 ? _rg31057_a(_Rg31057Foo{Bool}(), Int64)(Float64)(String) : _rg31057_a(_Rg31057Foo{Int64}(), Bool)(Float64)(String)
    return _dw_facts(r[1] === Bool, r[2] === Int64, r[3] === Float64, r[4] === String)
end

# regress31066: a constructor's function field defaulting to a top-level function through ??
_rg31066_default_bar(value::Int64) = value + 1
struct _Rg31066Foo{F}
    bar::F
end
_rg31066_foo_private(bar) = _Rg31066Foo(bar === nothing ? _rg31066_default_bar : bar)
_rg31066_baz(; bar = nothing) = _rg31066_foo_private(bar)
_rg31066(n::Int64) = _rg31066_baz().bar(n)

# regress31106: a schema's decode function field, a static method passed by its subclass's const constructor
struct _Rg31106User
    first::String
end
abstract type _Rg31106Schema{T} end
struct _Rg31106UserSchema{F} <: _Rg31106Schema{_Rg31106User}
    name::String
    decode::F
end
_rg31106_decode(user::_Rg31106User) = Dict{String,Any}("first" => user.first)
_rg31106_user_schema() = _Rg31106UserSchema("users", _rg31106_decode)
function _rg31106(n::Int64)
    schema = _rg31106_user_schema()
    user = _Rg31106User("firstname"^n)
    map = schema.decode(user)
    return (schema.name, map["first"]::String)
end

# regress32012: a generic local function whose local generic function calls the bound's method, then an identity
mutable struct _Rg32012C
    x::Int64
end
_rg32012_bar(::_Rg32012C) = 19
function _rg32012(n::Int64)
    function foo(a::A) where {A<:_Rg32012C}
        bar(b::_Rg32012C) = 23 + _rg32012_bar(b)
        a.x = bar(a)
        return a
    end
    x = a -> a
    return x(foo(_Rg32012C(-n))).x
end

# regress34147: null as a condition: of ?:, ||, &&, if, for, while, do-while and !, each check one bit pair
function _rg34147_bit(f)
    try
        f()
        return Int64(0)
    catch e
        return e isa TypeError ? Int64(1) : Int64(2)
    end
end
function _rg34147(n::Int64)
    x = n > 100 ? true : nothing
    r = Int64(0)
    r |= _rg34147_bit(() -> x ? 1 : 0) << 0
    r |= _rg34147_bit(() -> x || x) << 2
    r |= _rg34147_bit(() -> x || false) << 4
    r |= _rg34147_bit(() -> x || true) << 6
    r |= _rg34147_bit(() -> false || x) << 8
    r |= Int64(true || x) << 10
    r |= _rg34147_bit(() -> x && x) << 12
    r |= _rg34147_bit(() -> x && false) << 14
    r |= _rg34147_bit(() -> x && true) << 16
    r |= Int64(!(false && x)) << 18
    r |= _rg34147_bit(() -> true && x) << 20
    r |= _rg34147_bit(() -> (if x; end)) << 22
    r |= _rg34147_bit(() -> (while x; end)) << 24
    r |= _rg34147_bit(() -> (while true; x || break; end)) << 26
    r |= _rg34147_bit(() -> !x) << 28
    return r
end

# regress35542: identical of the same int, large int and double stored in a FutureOr<dynamic> and a dynamic variable
function _rg35542(n::Int64)
    x = Any["abc"]
    y = Any["abc"]
    x[1] = 41 + n
    y[1] = 41 + n
    r1 = x[1] === y[1]
    x[1] = 0x7fffffff00000000 + (n - 1)
    y[1] = 0x7fffffff00000000 + (n - 1)
    r2 = x[1] === y[1]
    x[1] = Float64(n)
    y[1] = Float64(n)
    r3 = x[1] === y[1]
    return _dw_facts(r1, r2, r3)
end

# regress41983: a list of 20000 ints added one by one (dart's cascade of 20000 adds is a loop of push!)
function _rg41983(n::Int64)
    ints = Int64[]
    for k in 0:(20000 * n - 1)
        push!(ints, k)
    end
    ok = 0
    for i in 0:(length(ints) - 1)
        ok += ints[i + 1] == i
    end
    return _dw_facts(length(ints), ok)
end

# regress42954: B and the type variable B binds in A<B>, read through a getter, are one Type with one hash
abstract type _Rg42954A{T} end
struct _Rg42954B <: _Rg42954A{_Rg42954B} end
struct _Rg42954Other <: _Rg42954A{Int64} end
_rg42954_type(::_Rg42954A{T}) where {T} = T
function _rg42954(n::Int64)
    first = _Rg42954B
    second = _rg42954_type(n > 0 ? _Rg42954B() : _Rg42954Other())
    return _dw_facts(first == second, second == first)
end
function _rg42954_hash(n::Int64)
    second = _rg42954_type(n > 0 ? _Rg42954B() : _Rg42954Other())
    return hash(_Rg42954B) == hash(second)
end

# regress43366: an is String? test promoting a dynamic value to a nullable String parameter
_rg43366_upcase(s::Union{Nothing,String}) = s === nothing ? "" : uppercase(s)
function _rg43366_format(thing)
    thing isa Union{Nothing,String} && return _rg43366_upcase(thing)
    thing isa Number && return "$thing"
    return "?"
end
function _rg43366(n::Int64)
    trace = ""
    for t in (nothing, "hello"^n, Any[])
        trace *= "[$(_rg43366_format(t))]"
    end
    trace != "[][HELLO][?]" && error("Unexpected: \"$trace\"")
    return trace
end

# regress45060: CommandHandler<T> with T bound through an F-bounded supertype's cast of this, compared with
# CommandHandler<Command1>
abstract type _Rg45060Command end
abstract type _Rg45060CommandBase{TSelf} <: _Rg45060Command end
struct _Rg45060Command1 <: _Rg45060CommandBase{_Rg45060Command1} end
struct _Rg45060Command2 <: _Rg45060CommandBase{_Rg45060Command2} end
abstract type _Rg45060CommandHandler{T<:_Rg45060Command} end
struct _Rg45060Executor end
_rg45060_execute(::_Rg45060Executor, action::T) where {T<:_Rg45060Command} = _rg45060_type_equality(_Rg45060CommandHandler{T}, _Rg45060CommandHandler{_Rg45060Command1})
_rg45060_type_equality(::Type{T1}, ::Type{T2}) where {T1,T2} = T1 == T2
_rg45060_execute(c::_Rg45060CommandBase{TSelf}, e::_Rg45060Executor) where {TSelf} = _rg45060_execute(e, c::TSelf)
function _rg45060(n::Int64)
    executor = _Rg45060Executor()
    c = n > 0 ? _Rg45060Command1() : _Rg45060Command2()
    return _dw_facts(_rg45060_execute(c, executor), _rg45060_execute(executor, c))
end

# regress4515170: a static method's optional parameter defaulting to a static constant
const _RG4515170_VAL = 3
_rg4515170_default_val(a::Int64 = _RG4515170_VAL) = a
_rg4515170(n::Int64) = _dw_facts(_rg4515170_default_val(), _rg4515170_default_val(n))

# regress45529: a field initialized in the superclass Quux<Bar<T>> to Baz<T?>(null): Baz<Bar<Null>?> for Foo<Null>
struct _Rg45529Bar{T} end
abstract type _Rg45529Quux{T} end
mutable struct _Rg45529Baz{T}
    v::T
end
struct _Rg45529Foo{T} <: _Rg45529Quux{_Rg45529Bar{T}}
    baz::_Rg45529Baz{Union{Nothing,_Rg45529Bar{T}}}
end
_rg45529_quux_baz(::Type{_Rg45529Foo{T}}) where {T} = _Rg45529Baz{Union{Nothing,_Rg45529Bar{T}}}(nothing)
_rg45529_foo(::Type{T}) where {T} = _Rg45529Foo{T}(_rg45529_quux_baz(_Rg45529Foo{T}))
function _rg45529(n::Int64)
    baz = n > 0 ? _rg45529_foo(Nothing).baz : _rg45529_foo(Int64).baz
    r = typeof(baz) === _Rg45529Baz{Union{Nothing,_Rg45529Bar{Nothing}}}
    baz.v = baz.v
    return r
end

# regress46867: a mixin implementing an interface's field adds no member, so the superclass's getter and setter run
abstract type _Rg46867BaseClass end
struct _Rg46867SubClass <: _Rg46867BaseClass end
_rg46867_x(::_Rg46867BaseClass, counts::Vector{Int64}) = (c = counts[1]; counts[1] += 1; c)
_rg46867_x!(::_Rg46867BaseClass, counts::Vector{Int64}, value) = (c = counts[2]; counts[2] += 1; c)
function _rg46867(n::Int64)
    counts = Int64[n - 1, n - 1]
    r0 = counts[1]
    _rg46867_x(_Rg46867SubClass(), counts)
    r1 = counts[1]
    r2 = counts[2]
    _rg46867_x!(_Rg46867SubClass(), counts, 42)
    return _dw_facts(r0, r1, r2, counts[2])
end

# regress47166: a local assigned in a try, read in the catch and after, then captured by a closure; the closure is
# returned beside the value (dart's global g)
_rg47166_maybe_throw(do_throw::Bool) = do_throw ? throw(ErrorException("omg!")) : nothing
function _rg47166_trigger(do_throw::Bool, log::Vector{Int64})
    local x::Int64 = 1
    try
        x = 100
        _rg47166_maybe_throw(do_throw)
        x = 1
        log[1] = x
    catch e
        log[2] = x
    end
    log[3] = x
    g = () -> x
    log[4] = x
    return (x, g)
end
function _rg47166_run(do_throw::Bool)
    log = zeros(Int64, 6)
    r, g = _rg47166_trigger(do_throw, log)
    log[5] = r
    log[6] = g()
    return log
end
_rg47166(n::Int64) = (_rg47166_run(n > 0), _rg47166_run(n < 0))

# regress51910: a record is and as a record type, its nullable type, and a list of them as List of each
_rg51910_is(::Type{T}, x) where {T} = (x isa T, !(x isa T))
function _rg51910_as(::Type{T}, x) where {T}
    try
        return (x::T) === x ? Int64(1) : Int64(3)
    catch e
        return e isa TypeError ? Int64(2) : Int64(3)
    end
end
function _rg51910(n::Int64)
    record = (n, n > 0)
    list = Tuple{Int64,Bool}[record]
    return ((_rg51910_is(Tuple{Int64,Bool}, record), _rg51910_as(Tuple{Int64,Bool}, record)),
            (_rg51910_is(Union{Nothing,Tuple{Int64,Bool}}, record), _rg51910_as(Union{Nothing,Tuple{Int64,Bool}}, record)),
            (_rg51910_is(Vector{Tuple{Int64,Bool}}, list), _rg51910_as(Vector{Tuple{Int64,Bool}}, list)),
            (_rg51910_is(Vector{Union{Nothing,Tuple{Int64,Bool}}}, list), _rg51910_as(Vector{Union{Nothing,Tuple{Int64,Bool}}}, list)))
end

# regress52243: is and as with a type variable bounded by num, int, double, String or bool, nullable or not, at
# Never, Null and the bounds, on dynamic values (dart's num is Julia's Real, Never is Union{}, Null is Nothing)
_rg52243_values(n::Int64) = Any[n, 1.2 * n, n > 100 ? n : nothing, "hello"^n, n > 0]
_rg52243_bit(acc::Int64, k::Int64, b::Bool) = acc | (Int64(b) << k)
_rg52243_is_num(::Type{T}, x) where {T<:Real} = x isa T
_rg52243_as_num(::Type{T}, x) where {T<:Real} = x::T
_rg52243_is_nullable_num(::Type{T}, x) where {T<:Union{Nothing,Real}} = x isa T
_rg52243_as_nullable_num(::Type{T}, x) where {T<:Union{Nothing,Real}} = x::T
_rg52243_is_int(::Type{T}, x) where {T<:Int64} = x isa T
_rg52243_as_int(::Type{T}, x) where {T<:Int64} = x::T
_rg52243_is_nullable_int(::Type{T}, x) where {T<:Union{Nothing,Int64}} = x isa T
_rg52243_as_nullable_int(::Type{T}, x) where {T<:Union{Nothing,Int64}} = x::T
_rg52243_is_double(::Type{T}, x) where {T<:Float64} = x isa T
_rg52243_as_double(::Type{T}, x) where {T<:Float64} = x::T
_rg52243_is_nullable_double(::Type{T}, x) where {T<:Union{Nothing,Float64}} = x isa T
_rg52243_as_nullable_double(::Type{T}, x) where {T<:Union{Nothing,Float64}} = x::T
_rg52243_is_string(::Type{T}, x) where {T<:String} = x isa T
_rg52243_as_string(::Type{T}, x) where {T<:String} = x::T
_rg52243_is_nullable_string(::Type{T}, x) where {T<:Union{Nothing,String}} = x isa T
_rg52243_as_nullable_string(::Type{T}, x) where {T<:Union{Nothing,String}} = x::T
_rg52243_is_bool(::Type{T}, x) where {T<:Bool} = x isa T
_rg52243_as_bool(::Type{T}, x) where {T<:Bool} = x::T
_rg52243_is_nullable_bool(::Type{T}, x) where {T<:Union{Nothing,Bool}} = x isa T
_rg52243_as_nullable_bool(::Type{T}, x) where {T<:Union{Nothing,Bool}} = x::T

# num: 29 is-checks (a bit each) and its as-checks but those at Never (two bits each) of WithNumBound, WithNullableNumBound
function _rg52243_num(n::Int64)
    x = _rg52243_values(n)
    bi = Int64(0)
    ba = Int64(0)
    bi = _rg52243_bit(bi, 0, _rg52243_is_num(Real, x[1]))
    bi = _rg52243_bit(bi, 1, _rg52243_is_num(Int64, x[1]))
    bi = _rg52243_bit(bi, 2, _rg52243_is_num(Union{}, x[1]))
    bi = _rg52243_bit(bi, 3, _rg52243_is_num(Real, x[2]))
    bi = _rg52243_bit(bi, 4, _rg52243_is_num(Int64, x[2]))
    bi = _rg52243_bit(bi, 5, _rg52243_is_num(Float64, x[2]))
    bi = _rg52243_bit(bi, 6, _rg52243_is_num(Union{}, x[2]))
    r = try
        _rg52243_as_num(Real, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 0
    r = try
        _rg52243_as_num(Int64, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 2
    r = try
        _rg52243_as_num(Real, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 4
    r = try
        _rg52243_as_num(Float64, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 6
    r = try
        _rg52243_as_num(Int64, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 8
    bi = _rg52243_bit(bi, 7, _rg52243_is_nullable_num(Real, x[1]))
    bi = _rg52243_bit(bi, 8, _rg52243_is_nullable_num(Int64, x[1]))
    bi = _rg52243_bit(bi, 9, _rg52243_is_nullable_num(Union{}, x[1]))
    bi = _rg52243_bit(bi, 10, _rg52243_is_nullable_num(Union{Nothing,Real}, x[1]))
    bi = _rg52243_bit(bi, 11, _rg52243_is_nullable_num(Union{Nothing,Int64}, x[1]))
    bi = _rg52243_bit(bi, 12, _rg52243_is_nullable_num(Nothing, x[1]))
    bi = _rg52243_bit(bi, 13, _rg52243_is_nullable_num(Real, x[2]))
    bi = _rg52243_bit(bi, 14, _rg52243_is_nullable_num(Int64, x[2]))
    bi = _rg52243_bit(bi, 15, _rg52243_is_nullable_num(Float64, x[2]))
    bi = _rg52243_bit(bi, 16, _rg52243_is_nullable_num(Union{}, x[2]))
    bi = _rg52243_bit(bi, 17, _rg52243_is_nullable_num(Union{Nothing,Real}, x[2]))
    bi = _rg52243_bit(bi, 18, _rg52243_is_nullable_num(Union{Nothing,Int64}, x[2]))
    bi = _rg52243_bit(bi, 19, _rg52243_is_nullable_num(Union{Nothing,Float64}, x[2]))
    bi = _rg52243_bit(bi, 20, _rg52243_is_nullable_num(Nothing, x[2]))
    bi = _rg52243_bit(bi, 21, _rg52243_is_nullable_num(Real, x[3]))
    bi = _rg52243_bit(bi, 22, _rg52243_is_nullable_num(Int64, x[3]))
    bi = _rg52243_bit(bi, 23, _rg52243_is_nullable_num(Float64, x[3]))
    bi = _rg52243_bit(bi, 24, _rg52243_is_nullable_num(Union{}, x[3]))
    bi = _rg52243_bit(bi, 25, _rg52243_is_nullable_num(Union{Nothing,Real}, x[3]))
    bi = _rg52243_bit(bi, 26, _rg52243_is_nullable_num(Union{Nothing,Int64}, x[3]))
    bi = _rg52243_bit(bi, 27, _rg52243_is_nullable_num(Union{Nothing,Float64}, x[3]))
    bi = _rg52243_bit(bi, 28, _rg52243_is_nullable_num(Nothing, x[3]))
    r = try
        _rg52243_as_nullable_num(Real, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 10
    r = try
        _rg52243_as_nullable_num(Int64, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 12
    r = try
        _rg52243_as_nullable_num(Union{Nothing,Real}, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 14
    r = try
        _rg52243_as_nullable_num(Union{Nothing,Int64}, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 16
    r = try
        _rg52243_as_nullable_num(Real, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 18
    r = try
        _rg52243_as_nullable_num(Float64, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 20
    r = try
        _rg52243_as_nullable_num(Union{Nothing,Real}, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 22
    r = try
        _rg52243_as_nullable_num(Union{Nothing,Float64}, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 24
    r = try
        _rg52243_as_nullable_num(Union{Nothing,Real}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 26
    r = try
        _rg52243_as_nullable_num(Union{Nothing,Int64}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 28
    r = try
        _rg52243_as_nullable_num(Union{Nothing,Float64}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 30
    r = try
        _rg52243_as_nullable_num(Nothing, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 32
    r = try
        _rg52243_as_nullable_num(Nothing, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 34
    r = try
        _rg52243_as_nullable_num(Int64, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 36
    r = try
        _rg52243_as_nullable_num(Union{Nothing,Int64}, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 38
    r = try
        _rg52243_as_nullable_num(Nothing, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 40
    r = try
        _rg52243_as_nullable_num(Real, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 42
    r = try
        _rg52243_as_nullable_num(Int64, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 44
    r = try
        _rg52243_as_nullable_num(Float64, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 46
    return (bi, ba)
end
# int: 16 is-checks (a bit each) and its as-checks but those at Never (two bits each) of WithIntBound, WithNullableIntBound
function _rg52243_int(n::Int64)
    x = _rg52243_values(n)
    bi = Int64(0)
    ba = Int64(0)
    bi = _rg52243_bit(bi, 0, _rg52243_is_int(Int64, x[1]))
    bi = _rg52243_bit(bi, 1, _rg52243_is_int(Union{}, x[1]))
    bi = _rg52243_bit(bi, 2, _rg52243_is_int(Int64, x[2]))
    bi = _rg52243_bit(bi, 3, _rg52243_is_int(Union{}, x[2]))
    r = try
        _rg52243_as_int(Int64, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 0
    r = try
        _rg52243_as_int(Int64, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 2
    bi = _rg52243_bit(bi, 4, _rg52243_is_nullable_int(Int64, x[1]))
    bi = _rg52243_bit(bi, 5, _rg52243_is_nullable_int(Union{}, x[1]))
    bi = _rg52243_bit(bi, 6, _rg52243_is_nullable_int(Union{Nothing,Int64}, x[1]))
    bi = _rg52243_bit(bi, 7, _rg52243_is_nullable_int(Nothing, x[1]))
    bi = _rg52243_bit(bi, 8, _rg52243_is_nullable_int(Int64, x[2]))
    bi = _rg52243_bit(bi, 9, _rg52243_is_nullable_int(Union{}, x[2]))
    bi = _rg52243_bit(bi, 10, _rg52243_is_nullable_int(Union{Nothing,Int64}, x[2]))
    bi = _rg52243_bit(bi, 11, _rg52243_is_nullable_int(Nothing, x[2]))
    bi = _rg52243_bit(bi, 12, _rg52243_is_nullable_int(Int64, x[3]))
    bi = _rg52243_bit(bi, 13, _rg52243_is_nullable_int(Union{}, x[3]))
    bi = _rg52243_bit(bi, 14, _rg52243_is_nullable_int(Union{Nothing,Int64}, x[3]))
    bi = _rg52243_bit(bi, 15, _rg52243_is_nullable_int(Nothing, x[3]))
    r = try
        _rg52243_as_nullable_int(Int64, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 4
    r = try
        _rg52243_as_nullable_int(Union{Nothing,Int64}, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 6
    r = try
        _rg52243_as_nullable_int(Union{Nothing,Int64}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 8
    r = try
        _rg52243_as_nullable_int(Nothing, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 10
    r = try
        _rg52243_as_nullable_int(Nothing, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 12
    r = try
        _rg52243_as_nullable_int(Int64, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 14
    r = try
        _rg52243_as_nullable_int(Union{Nothing,Int64}, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 16
    r = try
        _rg52243_as_nullable_int(Nothing, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 18
    r = try
        _rg52243_as_nullable_int(Int64, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 20
    return (bi, ba)
end
# double: 13 is-checks (a bit each) and its as-checks but those at Never (two bits each) of WithDoubleBound, WithNullableDoubleBound
function _rg52243_double(n::Int64)
    x = _rg52243_values(n)
    bi = Int64(0)
    ba = Int64(0)
    bi = _rg52243_bit(bi, 0, _rg52243_is_double(Union{}, x[1]))
    bi = _rg52243_bit(bi, 1, _rg52243_is_double(Float64, x[2]))
    bi = _rg52243_bit(bi, 2, _rg52243_is_double(Union{}, x[2]))
    r = try
        _rg52243_as_double(Float64, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 0
    bi = _rg52243_bit(bi, 3, _rg52243_is_nullable_double(Union{}, x[1]))
    bi = _rg52243_bit(bi, 4, _rg52243_is_nullable_double(Nothing, x[1]))
    bi = _rg52243_bit(bi, 5, _rg52243_is_nullable_double(Float64, x[2]))
    bi = _rg52243_bit(bi, 6, _rg52243_is_nullable_double(Union{}, x[2]))
    bi = _rg52243_bit(bi, 7, _rg52243_is_nullable_double(Union{Nothing,Float64}, x[2]))
    bi = _rg52243_bit(bi, 8, _rg52243_is_nullable_double(Nothing, x[2]))
    bi = _rg52243_bit(bi, 9, _rg52243_is_nullable_double(Float64, x[3]))
    bi = _rg52243_bit(bi, 10, _rg52243_is_nullable_double(Union{}, x[3]))
    bi = _rg52243_bit(bi, 11, _rg52243_is_nullable_double(Union{Nothing,Float64}, x[3]))
    bi = _rg52243_bit(bi, 12, _rg52243_is_nullable_double(Nothing, x[3]))
    r = try
        _rg52243_as_nullable_double(Float64, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 2
    r = try
        _rg52243_as_nullable_double(Union{Nothing,Float64}, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 4
    r = try
        _rg52243_as_nullable_double(Union{Nothing,Float64}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 6
    r = try
        _rg52243_as_nullable_double(Nothing, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 8
    r = try
        _rg52243_as_nullable_double(Nothing, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 10
    r = try
        _rg52243_as_nullable_double(Nothing, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 12
    r = try
        _rg52243_as_nullable_double(Float64, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 14
    return (bi, ba)
end
# string_bool: 20 is-checks (a bit each) and its as-checks but those at Never (two bits each) of WithStringBound, WithNullableStringBound, WithBoolBound, WithNullableBoolBound
function _rg52243_string_bool(n::Int64)
    x = _rg52243_values(n)
    bi = Int64(0)
    ba = Int64(0)
    bi = _rg52243_bit(bi, 0, _rg52243_is_string(String, x[4]))
    bi = _rg52243_bit(bi, 1, _rg52243_is_string(Union{}, x[4]))
    r = try
        _rg52243_as_string(String, x[4]) === x[4] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 0
    bi = _rg52243_bit(bi, 2, _rg52243_is_nullable_string(String, x[4]))
    bi = _rg52243_bit(bi, 3, _rg52243_is_nullable_string(Union{}, x[4]))
    bi = _rg52243_bit(bi, 4, _rg52243_is_nullable_string(Union{Nothing,String}, x[4]))
    bi = _rg52243_bit(bi, 5, _rg52243_is_nullable_string(Nothing, x[4]))
    bi = _rg52243_bit(bi, 6, _rg52243_is_nullable_string(String, x[3]))
    bi = _rg52243_bit(bi, 7, _rg52243_is_nullable_string(Union{}, x[3]))
    bi = _rg52243_bit(bi, 8, _rg52243_is_nullable_string(Union{Nothing,String}, x[3]))
    bi = _rg52243_bit(bi, 9, _rg52243_is_nullable_string(Nothing, x[3]))
    r = try
        _rg52243_as_nullable_string(String, x[4]) === x[4] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 2
    r = try
        _rg52243_as_nullable_string(Union{Nothing,String}, x[4]) === x[4] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 4
    r = try
        _rg52243_as_nullable_string(Union{Nothing,String}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 6
    r = try
        _rg52243_as_nullable_string(Nothing, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 8
    r = try
        _rg52243_as_nullable_string(Nothing, x[4]) === x[4] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 10
    r = try
        _rg52243_as_nullable_string(String, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 12
    bi = _rg52243_bit(bi, 10, _rg52243_is_bool(Bool, x[5]))
    bi = _rg52243_bit(bi, 11, _rg52243_is_bool(Union{}, x[5]))
    r = try
        _rg52243_as_bool(Bool, x[5]) === x[5] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 14
    bi = _rg52243_bit(bi, 12, _rg52243_is_nullable_bool(Bool, x[5]))
    bi = _rg52243_bit(bi, 13, _rg52243_is_nullable_bool(Union{}, x[5]))
    bi = _rg52243_bit(bi, 14, _rg52243_is_nullable_bool(Union{Nothing,Bool}, x[5]))
    bi = _rg52243_bit(bi, 15, _rg52243_is_nullable_bool(Nothing, x[5]))
    bi = _rg52243_bit(bi, 16, _rg52243_is_nullable_bool(Bool, x[3]))
    bi = _rg52243_bit(bi, 17, _rg52243_is_nullable_bool(Union{}, x[3]))
    bi = _rg52243_bit(bi, 18, _rg52243_is_nullable_bool(Union{Nothing,Bool}, x[3]))
    bi = _rg52243_bit(bi, 19, _rg52243_is_nullable_bool(Nothing, x[3]))
    r = try
        _rg52243_as_nullable_bool(Bool, x[5]) === x[5] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 16
    r = try
        _rg52243_as_nullable_bool(Union{Nothing,Bool}, x[5]) === x[5] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 18
    r = try
        _rg52243_as_nullable_bool(Union{Nothing,Bool}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 20
    r = try
        _rg52243_as_nullable_bool(Nothing, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 22
    r = try
        _rg52243_as_nullable_bool(Nothing, x[5]) === x[5] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 24
    r = try
        _rg52243_as_nullable_bool(Bool, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 26
    return (bi, ba)
end

# never: the as-checks at Never, each a typeassert to Union{} Julia proves throws (two bits each)
function _rg52243_never(n::Int64)
    x = _rg52243_values(n)
    ba = Int64(0)
    r = try
        _rg52243_as_num(Union{}, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 0
    r = try
        _rg52243_as_num(Union{}, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 2
    r = try
        _rg52243_as_nullable_num(Union{}, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 4
    r = try
        _rg52243_as_nullable_num(Union{}, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 6
    r = try
        _rg52243_as_nullable_num(Union{}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 8
    r = try
        _rg52243_as_int(Union{}, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 10
    r = try
        _rg52243_as_int(Union{}, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 12
    r = try
        _rg52243_as_nullable_int(Union{}, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 14
    r = try
        _rg52243_as_nullable_int(Union{}, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 16
    r = try
        _rg52243_as_nullable_int(Union{}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 18
    r = try
        _rg52243_as_double(Union{}, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 20
    r = try
        _rg52243_as_double(Union{}, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 22
    r = try
        _rg52243_as_nullable_double(Union{}, x[1]) === x[1] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 24
    r = try
        _rg52243_as_nullable_double(Union{}, x[2]) === x[2] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 26
    r = try
        _rg52243_as_nullable_double(Union{}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 28
    r = try
        _rg52243_as_string(Union{}, x[4]) === x[4] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 30
    r = try
        _rg52243_as_nullable_string(Union{}, x[4]) === x[4] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 32
    r = try
        _rg52243_as_nullable_string(Union{}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 34
    r = try
        _rg52243_as_bool(Union{}, x[5]) === x[5] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 36
    r = try
        _rg52243_as_nullable_bool(Union{}, x[5]) === x[5] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 38
    r = try
        _rg52243_as_nullable_bool(Union{}, x[3]) === x[3] ? Int64(1) : Int64(3)
    catch e
        e isa TypeError ? Int64(2) : Int64(3)
    end
    ba |= r << 40
    return ba
end

# regress56314: overrides replacing optional and named parameters' defaults with null, a num default, and a negative
# default, each check through the base type's parameter
abstract type _Rg56314B1T end
struct _Rg56314B1 <: _Rg56314B1T end
struct _Rg56314D1 <: _Rg56314B1T end
_rg56314_foo1(::_Rg56314B1, a::Int64 = 100, b::Int64 = 200) = "$a, $b"
_rg56314_foo1(::_Rg56314D1, a::Union{Nothing,Int64} = nothing, b::Union{Nothing,Int64} = nothing) =
    "$(a === nothing ? 100 : a), $(b === nothing ? 200 : b)"
abstract type _Rg56314B2T end
struct _Rg56314B2 <: _Rg56314B2T end
struct _Rg56314D2 <: _Rg56314B2T end
_rg56314_foo2(::_Rg56314B2; a::Int64 = 100, b::Int64 = 200) = "$a, $b"
_rg56314_foo2(::_Rg56314D2; a::Union{Nothing,Int64} = nothing, b::Union{Nothing,Int64} = nothing) =
    "$(a === nothing ? 100 : a), $(b === nothing ? 200 : b)"
abstract type _Rg56314B3T end
struct _Rg56314B3 <: _Rg56314B3T end
struct _Rg56314D3 <: _Rg56314B3T end
_rg56314_foo3(::_Rg56314B3; a::Int64 = 100, b::Int64 = 200) = "$a, $b"
_rg56314_foo3(::_Rg56314D3; a::Union{Int64,Float64} = 1.5, b::Union{Int64,Float64} = 2.5) =
    "$a, $b, $(a isa Int64 ? "int" : "double"), $(b isa Int64 ? "int" : "double")"
abstract type _Rg56314B4T end
struct _Rg56314B4 <: _Rg56314B4T end
struct _Rg56314D4 <: _Rg56314B4T end
_rg56314_foo4(::_Rg56314B4, a::Int64 = 0) = a | 1
_rg56314_foo4(::_Rg56314D4, a::Int64 = -16) = a | 1
_rg56314_check1(b::_Rg56314B1T, n::Int64) = (_rg56314_foo1(b), _rg56314_foo1(b, 665 + n), _rg56314_foo1(b, 665 + n, 776 + n))
_rg56314_check2(b::_Rg56314B2T, n::Int64) = (_rg56314_foo2(b), _rg56314_foo2(b; a = 665 + n), _rg56314_foo2(b; a = 665 + n, b = 776 + n))
_rg56314_check3(b::_Rg56314B3T, n::Int64) = (_rg56314_foo3(b), _rg56314_foo3(b; a = 665 + n), _rg56314_foo3(b; a = 665 + n, b = 776 + n))
_rg56314_check4(b::_Rg56314B4T, n::Int64) = (_rg56314_foo4(b), _rg56314_foo4(b, 1 + n))
_rg56314(n::Int64) = (_rg56314_check1(_Rg56314B1(), n), _rg56314_check1(_Rg56314D1(), n), _rg56314_check2(_Rg56314B2(), n),
                      _rg56314_check2(_Rg56314D2(), n), _rg56314_check3(_Rg56314B3(), n), _rg56314_check3(_Rg56314D3(), n),
                      _rg56314_check4(_Rg56314B4(), n), _rg56314_check4(_Rg56314D4(), n))

# regress60148: overrides adding a named parameter each, called with and without it, and through List<A<int>>
abstract type _Rg60148A{T} end
struct _Rg60148B{T} <: _Rg60148A{T} end
struct _Rg60148C{T} <: _Rg60148A{T} end
_rg60148_foo(::_Rg60148B{T}, a::T; first::Int64 = 1) where {T} = "B.foo($a, first=$first)"
_rg60148_foo(::_Rg60148C{T}, a::T; second::Bool = true) where {T} = "C.foo($a, second=$second)"
_rg60148(n::Int64) = (_rg60148_foo(_Rg60148B{Int64}(), 2n + 1; first = 2n), _rg60148_foo(_Rg60148C{Int64}(), 4n; second = n < 0))
function _rg60148_list(n::Int64)
    l = _Rg60148A{Int64}[_Rg60148B{Int64}(), _Rg60148C{Int64}()]
    return (_rg60148_foo(l[1], n), _rg60148_foo(l[2], 2n))
end

# regress60409: for loops in list literals whose element closure logs and advances the loop variable, in a field's
# initializer, a final field's and the constructor's initializer list; the late and static fields are not ported
function _rg60409_list(log::Vector{String})
    out = Int64[]
    local i::Int64 = 0
    while i < 9
        push!(out, (() -> (push!(log, string(i)); i += 2; i))())
        i += 1
    end
    return out
end
struct _Rg60409A
    field::Vector{Int64}
    final_field::Vector{Int64}
    constructor_initialized_field::Vector{Int64}
    version::Int64
end
function _rg60409_join(v::Vector)
    s = ""
    for k in 1:length(v)
        k > 1 && (s *= ",")
        s *= string(v[k])
    end
    return s
end
function _rg60409_new(logs::NTuple{3,Vector{String}}, version::Vector{Int64})
    field = _rg60409_list(logs[1])
    final_field = _rg60409_list(logs[2])
    version[1] += 1
    v = version[1]
    a = _Rg60409A(field, final_field, _rg60409_list(logs[3]), v)
    for l in logs
        push!(l, "c")
    end
    return a
end
function _rg60409(n::Int64)
    logs = (String[], String[], String[])
    version = Int64[n - 1]
    a1 = _rg60409_new(logs, version)
    for l in logs
        push!(l, "x")
    end
    a2 = _rg60409_new(logs, version)
    return (_rg60409_join(a2.field), _rg60409_join(a2.final_field), _rg60409_join(a2.constructor_initialized_field),
            _rg60409_join(logs[1]), _rg60409_join(logs[2]), _rg60409_join(logs[3]), a1.version, a2.version)
end

# regress60816: constructor tear-offs, uninstantiated and instantiated, binding the class's type variables (a tear-off
# of a generic class is the type itself, applied to its parameter where dart instantiates it)
abstract type _Rg60816AT{T} end
struct _Rg60816A{T} <: _Rg60816AT{T}
    f1::T
end
struct _Rg60816B{S} <: _Rg60816AT{_Rg60816A{S}}
    f1::_Rg60816A{S}
    f2::S
end
_rg60816_b(::Type{S}, f2) where {S} = _Rg60816B{S}(_Rg60816A{S}(f2), f2)
struct _Rg60816C <: _Rg60816AT{String}
    f1::String
    f3::String
end
_rg60816_c(f3::String) = _Rg60816C(f3, f3)
_rg60816_get_t(::_Rg60816AT{T}) where {T} = T
_rg60816_get_s(::_Rg60816B{S}) where {S} = S
const _RG60816_NEW_A = _Rg60816A
const _RG60816_NEW_A_OF_INT = _Rg60816A{Int64}
const _RG60816_NEW_A_OF_DYN = _Rg60816A{Any}
function _rg60816(n::Int64)
    v = 41 + n
    a1 = _RG60816_NEW_A{Float64}(v)
    a2 = _RG60816_NEW_A(v)
    a3 = _RG60816_NEW_A_OF_INT(v)
    a4 = _RG60816_NEW_A_OF_DYN(v)
    b1 = _rg60816_b(Real, v)
    b3 = _rg60816_b(Int64, v)
    b4 = _rg60816_b(Any, v)
    c1 = _rg60816_c(string(v))
    return ((a1 isa _Rg60816A{Float64}, _rg60816_get_t(a1) === Float64), (a2 isa _Rg60816A{Int64}, _rg60816_get_t(a2) === Int64),
            (a3 isa _Rg60816A{Int64}, _rg60816_get_t(a3) === Int64), (a4 isa _Rg60816A{Any}, _rg60816_get_t(a4) === Any),
            (b1 isa _Rg60816B{Real}, b1 isa _Rg60816AT{_Rg60816A{Real}}, _rg60816_get_s(b1) === Real, _rg60816_get_t(b1) === _Rg60816A{Real}),
            (b3 isa _Rg60816B{Int64}, b3 isa _Rg60816AT{_Rg60816A{Int64}}, _rg60816_get_s(b3) === Int64, _rg60816_get_t(b3) === _Rg60816A{Int64}),
            (b4 isa _Rg60816B{Any}, b4 isa _Rg60816AT{_Rg60816A{Any}}, _rg60816_get_s(b4) === Any, _rg60816_get_t(b4) === _Rg60816A{Any}),
            (c1 isa _Rg60816C, c1 isa _Rg60816AT{String}, _rg60816_get_t(c1) === String))
end

# regress7513: a double stored into a list then multiplied, repeatedly
_rg7513_foo(a::Float64, b::Vector{Float64}) = (b[1] = 0.1; a * b[1])
function _rg7513(n::Int64)
    a = 0.1 * n
    b = Float64[0.1]
    for i in 0:19
        _rg7513_foo(a, b)
    end
    return _rg7513_foo(a, b)
end

# regress7525: a list cast to List<int> and indexed, twice
function _rg7525_foo(n::Int64)
    ol = Int64[n + 1]
    (ol::Vector{Int64})[1]
    x::Int64 = (ol::Vector{Int64})[1]
    return x
end
function _rg7525(n::Int64)
    for i in 0:19
        _rg7525_foo(n)
    end
    return _rg7525_foo(n)
end

# regress9687: final fields read twice as arguments, compared in methods called on an element of a list
struct _Rg9687A
    final_field::Int64
    other_final_field::Int64
end
_rg9687_a(n::Int64) = _Rg9687A(41 + n, 53 + n)
_rg9687_expect_final_field(a::_Rg9687A, arg1, arg2) = (arg1 == arg2, a.final_field == arg1)
_rg9687_expect_other_final_field(a::_Rg9687A, _, arg1, arg2) = (arg1 == arg2, a.other_final_field == arg1)
function _rg9687(n::Int64)
    array = _Rg9687A[_rg9687_a(n)]
    untyped_receiver = array[1]
    typed_receiver = _rg9687_a(n)
    a = _rg9687_expect_final_field(untyped_receiver, typed_receiver.final_field, typed_receiver.final_field)
    b = _rg9687_expect_other_final_field(untyped_receiver, a, typed_receiver.other_final_field, typed_receiver.other_final_field)
    return (a, b)
end

# regress9939: a constructor looping over a field with a try whose catch rethrows; the field is still the list it was
# given (print(field2) is output, left out)
struct _Rg9939A{F1,F2}
    field1::F1
    field2::F2
end
function _rg9939_new(f1, f2)
    a = _Rg9939A(f1, f2)
    entered = false
    for x in a.field1
        try
            entered = true
            a.field2
        catch e
            throw(e)
        end
    end
    return (a, entered)
end
function _rg9939(n::Int64)
    global_var = Int64[n, n + 1]
    a, entered = _rg9939_new(global_var, nothing)
    return _dw_facts(entered, global_var === a.field1)
end

# regress32425: a map keyed by A<T>'s runtime type read for T bound twice to String, and B<T> and B<U> of one type
struct _Rg32425A{T} end
struct _Rg32425B{T} end
struct _Rg32425C{T,U} end
_rg32425_foo(::_Rg32425B{T}, map::Dict{Type,Int64}) where {T} = map[typeof(_Rg32425A{T}())]
_rg32425_build(::_Rg32425C{T,U}, map::Dict{Type,Int64}) where {T,U} =
    (_rg32425_foo(_Rg32425B{T}(), map), _rg32425_foo(_Rg32425B{U}(), map), typeof(_Rg32425B{T}()) === typeof(_Rg32425B{U}()))
function _rg32425(n::Int64)
    map = Dict{Type,Int64}()
    map[typeof(_Rg32425A{String}())] = 41 + n
    return _rg32425_build(_Rg32425C{String,String}(), map)
end

_g("dart_regress", Any[
    ("r24720", (n::Int64) -> _rg_r24720(n), Int64(1)),
    ("regress10204", (n::Int64) -> _rg10204(n), Int64(1)),
    ("regress10321", (n::Int64) -> _rg10321(n), Int64(1)),
    ("regress10581", (n::Int64) -> _rg10581(n), Int64(1)),
    ("regress10721", (n::Int64) -> _rg10721(n), Int64(1)),
    ("regress10747", (n::Int64) -> _rg10747(n), Int64(1)),
    ("regress10783", (n::Int64) -> _rg10783(n), Int64(1)),
    ("regress10996", (n::Int64) -> _rg10996(n), Int64(1)),
    ("regress11010", (n::Int64) -> _rg11010(n), Int64(1)),
    ("regress11800", (n::Int64) -> _rg11800(n), Int64(1)),
    ("regress12023", (n::Int64) -> _rg12023(n), Int64(1)),
    ("regress12118", (n::Int64) -> _rg12118(n), Int64(1)),
    ("regress12284", (n::Int64) -> _rg12284(n), Int64(1)),
    ("regress12288", (n::Int64) -> _rg12288(n), Int64(1)),
    ("regress12336", (n::Int64) -> _rg12336(n), Int64(1)),
    ("regress13179", (n::Int64) -> _rg13179(n), Int64(1)),
    ("regress13673", (n::Int64) -> _rg13673(n), Int64(1)),
    ("regress14242", (n::Int64) -> _rg14242(n), Int64(1)),
    ("regress15702", (n::Int64) -> _rg15702(n), Int64(1)),
    ("regress179942377", (n::Int64) -> _rg179942377(n), Int64(1)),
    ("regress18435", (n::Int64) -> _rg18435(n), Int64(1)),
    ("regress18713", (n::Int64) -> _rg18713(n), Int64(1)),
    ("regress18713_legacy", (n::Int64) -> _rg18713(n), Int64(1)),
    ("regress20476", (n::Int64) -> _rg20476(n), Int64(1)),
    ("regress20840", (n::Int64) -> _rg20840(n), Int64(1)),
    ("regress21998_1", (n::Int64) -> _rg21998_1(n), Int64(1)),
    ("regress21998_2", (n::Int64) -> _rg21998_2(n), Int64(1)),
    ("regress21998_3", (n::Int64) -> _rg21998_3(n), Int64(1)),
    ("regress21998_4", (n::Int64) -> _rg21998_4(n), Int64(1)),
    ("regress22700", (n::Int64) -> _rg22700(n), Int64(1)),
    ("regress22719", (n::Int64) -> _rg22719(n), Int64(1)),
    ("regress22777", (n::Int64) -> _rg22777(n), Int64(1)),
    ("regress22822", (n::Int64) -> _rg22822(n), Int64(1)),
    ("regress22858", (n::Int64) -> _rg22858(n), Int64(1)),
    ("regress23046", (n::Int64) -> _rg23046(n), Int64(1)),
    ("regress23537", (n::Int64) -> _rg23537(n), Int64(1)),
    ("regress23537_d", (n::Int64) -> _rg23537_d(n), Int64(1)),
    ("regress23650", (n::Int64) -> _rg23650(n), Int64(1)),
    ("regress23746", (n::Int64) -> _rg23746(n), Int64(1)),
    ("regress24283", (n::Int64) -> _rg24283(n), Int64(1)),
    ("regress26453", (n::Int64) -> _rg26453(n), Int64(1)),
    ("regress26530", (n::Int64) -> _rg26530(n), Int64(1)),
    ("regress27164", (n::Int64) -> _rg27164(n), Int64(1)),
    ("regress27957", (n::Int64) -> _rg27957(n), Int64(1)),
    ("regress27957_legacy", (n::Int64) -> _rg27957(n), Int64(1)),
    ("regress28268", (n::Int64) -> _rg28268(n), Int64(1)),
    ("regress28610", (n::Int64) -> _rg28610(n), Int64(1)),
    ("regress29243", (n::Int64) -> _rg29243(n), Int64(1)),
    ("regress30669", (n::Int64) -> _rg30669(n), Int64(1)),
    ("regress30669_legacy", (n::Int64) -> _rg30669l(n), Int64(1)),
    ("regress30927", (n::Int64) -> _rg30927(n), Int64(1)),
    ("regress31057", (n::Int64) -> _rg31057(n), Int64(1)),
    ("regress31066", (n::Int64) -> _rg31066(n), Int64(1)),
    ("regress31106", (n::Int64) -> _rg31106(n), Int64(1)),
    ("regress32012", (n::Int64) -> _rg32012(n), Int64(1)),
    ("regress32425", (n::Int64) -> _rg32425(n), Int64(1)),
    ("regress34147", (n::Int64) -> _rg34147(n), Int64(1)),
    ("regress35542", (n::Int64) -> _rg35542(n), Int64(1)),
    ("regress41983", (n::Int64) -> _rg41983(n), Int64(1)),
    ("regress42954", (n::Int64) -> _rg42954(n), Int64(1)),
    ("regress42954_hash", (n::Int64) -> _rg42954_hash(n), Int64(1)),
    ("regress43366", (n::Int64) -> _rg43366(n), Int64(1)),
    ("regress45060", (n::Int64) -> _rg45060(n), Int64(1)),
    ("regress4515170", (n::Int64) -> _rg4515170(n), Int64(1)),
    ("regress45529", (n::Int64) -> _rg45529(n), Int64(1)),
    ("regress46867", (n::Int64) -> _rg46867(n), Int64(1)),
    ("regress47166", (n::Int64) -> _rg47166(n), Int64(1)),
    ("regress51910", (n::Int64) -> _rg51910(n), Int64(1)),
    ("regress52243_num", (n::Int64) -> _rg52243_num(n), Int64(1)),
    ("regress52243_int", (n::Int64) -> _rg52243_int(n), Int64(1)),
    ("regress52243_double", (n::Int64) -> _rg52243_double(n), Int64(1)),
    ("regress52243_string_bool", (n::Int64) -> _rg52243_string_bool(n), Int64(1)),
    ("regress52243_never", (n::Int64) -> _rg52243_never(n), Int64(1)),
    ("regress56314", (n::Int64) -> _rg56314(n), Int64(1)),
    ("regress60148", (n::Int64) -> _rg60148(n), Int64(1)),
    ("regress60148_list", (n::Int64) -> _rg60148_list(n), Int64(1)),
    ("regress60409", (n::Int64) -> _rg60409(n), Int64(1)),
    ("regress60816", (n::Int64) -> _rg60816(n), Int64(1)),
    ("regress7513", (n::Int64) -> _rg7513(n), Int64(1)),
    ("regress7525", (n::Int64) -> _rg7525(n), Int64(1)),
    ("regress9687", (n::Int64) -> _rg9687(n), Int64(1)),
    ("regress9939", (n::Int64) -> _rg9939(n), Int64(1)),
])
