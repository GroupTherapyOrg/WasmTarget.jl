# dart's tests/language/control_flow_collections/, its behavior ported with native Julia as the answer
# (test/dart_tests.toml). dart's collection elements are Julia's collection forms: a `for` element a typed
# comprehension (`Int64[i for i in v]`, its `if` a filter, two `for`s two generator clauses), an `if` element a
# conditional splice (`vcat(Int64[1], t ? Int64[2] : Int64[], Int64[3])`), a spread the splice of the spread
# collection, a map literal's entries a merge of Dicts (a later entry's value wins, as dart's), a set's a union
# (union! over each), and dart's C-style `for (init; cond; step)` a range or a while loop. dart's true and false
# literals are made at run time (t, f) so Julia does not fold a case away. Each case packs its checks into one
# Int64, a bit per check.

_dcf_bits(v::Vector{Bool})::Int64 = (local r = 0; for k in 1:length(v); r |= Int64(v[k]) << (k - 1); end; r)
_dcf_e() = Int64[]
_dcf_m(ps::Pair{Int64,Int64}...) = Dict{Int64,Int64}(ps...)
_dcf_me() = Dict{Int64,Int64}()
_dcf_s(xs::Int64...) = Set{Int64}(xs)
_dcf_se() = Set{Int64}()
_dcf_id(v::Vector{Int64}) = Dict{Int64,Int64}(i => i for i in v)
# a union of sets as union! over each (Base's union of three or more sets splats them, a call Julia's verifier
# leaves unresolved), and a vcat of vectors only (Base's vcat of scalars and vectors splats the same way)
_dcf_u(sets::Set{T}...) where {T} = (local r = Set{T}(); for s in sets; union!(r, s); end; r)

# for_test.dart testList: for elements before, between and after other elements, empty ones, a C-style for,
# a spread, a filter, an if-else, two nested fors, and collections as elements
function _dcf_for_list(x::Int64)::Int64
    local list = Int64[1, 2, 3, 4x]
    local none = x < 0
    return _dcf_bits(Bool[
        list == Int64[i for i in list],
        list == vcat(Int64[i for i in Int64[1, 2]], Int64[3], Int64[4]),
        list == vcat(Int64[1], Int64[i for i in Int64[2, 3]], Int64[4]),
        list == vcat(Int64[1], Int64[2], Int64[i for i in Int64[3, 4]]),
        list == vcat(Int64[1], Int64[i for i in _dcf_e()], Int64[2], Int64[3], Int64[9 for _ in 1:(none ? 1 : 0)], Int64[4]),
        list == vcat(Int64[i for i in Int64[1]], Int64[2], Int64[i for i in 3:4x]),
        list == Int64[k for i in Int64[0, 2] for k in Int64[1 + i, 2 + i]],
        list == Int64[i for i in Int64[1, 9, 2, 3, 9, 4] if i != 9],
        list == Int64[(i < 0 ? -i : i) for i in Int64[1, -2, 3, -4]],
        list == Int64[i + j for i in Int64[0, 2] for j in 1:2x],
        Int64[1] == Vector{Int64}[Int64[i] for i in 1:x][1],
        _dcf_m(1 => 1) == Dict{Int64,Int64}[_dcf_m(i => i) for i in 1:x][1],
        _dcf_s(1) == Set{Int64}[_dcf_s(i) for i in 1:x][1],
        Int64[1] == Int64[i for i in 1:x if (i < 2)::Bool]])
end

# for_test.dart testMap: the same element shapes in a map literal
function _dcf_for_map(x::Int64)::Int64
    local map = _dcf_id(Int64[1, 2, 3, 4x])
    local none = x < 0
    return _dcf_bits(Bool[
        map == Dict{Int64,Int64}(i => i for i in Int64[1, 2, 3, 4]),
        map == merge(Dict{Int64,Int64}(i => i for i in Int64[1, 2]), _dcf_m(3 => 3, 4 => 4)),
        map == merge(_dcf_m(1 => 1), Dict{Int64,Int64}(i => i for i in Int64[2, 3]), _dcf_m(4 => 4)),
        map == merge(_dcf_m(1 => 1, 2 => 2), Dict{Int64,Int64}(i => i for i in Int64[3, 4])),
        map == merge(_dcf_m(1 => 1), Dict{Int64,Int64}(i => i for i in _dcf_e()), _dcf_m(2 => 2, 3 => 3),
            Dict{Int64,Int64}(9 => 9 for _ in 1:(none ? 1 : 0)), _dcf_m(4 => 4)),
        map == merge(Dict{Int64,Int64}(i => i for i in Int64[1]), _dcf_m(2 => 2), Dict{Int64,Int64}(i => i for i in 3:4x)),
        map == Dict{Int64,Int64}(p for i in Int64[0, 2] for p in (1 + i => 1 + i, 2 + i => 2 + i)),
        map == Dict{Int64,Int64}(i => i for i in Int64[1, 9, 2, 3, 9, 4] if i != 9),
        map == Dict{Int64,Int64}((i < 0 ? -i => -i : i => i) for i in Int64[1, -2, 3, -4]),
        map == Dict{Int64,Int64}(i + j => i + j for i in Int64[0, 2] for j in 1:2x),
        _dcf_m(1 => 1) == Dict{Int64,Int64}(i => i for i in 1:x if (i < 2)::Bool)])
end

# for_test.dart testSet: the same element shapes in a set literal
function _dcf_for_set(x::Int64)::Int64
    local set = _dcf_s(1, 2, 3, 4x)
    local none = x < 0
    return _dcf_bits(Bool[
        set == Set{Int64}(i for i in Int64[1, 2, 3, 4]),
        set == _dcf_u(Set{Int64}(i for i in Int64[1, 2]), _dcf_s(3, 4)),
        set == _dcf_u(_dcf_s(1), Set{Int64}(i for i in Int64[2, 3]), _dcf_s(4)),
        set == _dcf_u(_dcf_s(1, 2), Set{Int64}(i for i in Int64[3, 4])),
        set == _dcf_u(_dcf_s(1), Set{Int64}(i for i in _dcf_e()), _dcf_s(2, 3), Set{Int64}(9 for _ in 1:(none ? 1 : 0)), _dcf_s(4)),
        set == _dcf_u(Set{Int64}(i for i in Int64[1]), _dcf_s(2), Set{Int64}(i for i in 3:4x)),
        set == Set{Int64}(k for i in Int64[0, 2] for k in Int64[1 + i, 2 + i]),
        set == Set{Int64}(i for i in Int64[1, 9, 2, 3, 9, 4] if i != 9),
        set == Set{Int64}((i < 0 ? -i : i) for i in Int64[1, -2, 3, -4]),
        set == Set{Int64}(i + j for i in Int64[0, 2] for j in 1:2x),
        Int64[1] == first(Vector{Int64}[Int64[i] for i in 1:x]),
        _dcf_s(1) == Set{Int64}(i for i in 1:x if (i < 2)::Bool)])
end

# for_test.dart and if_test.dart testDuplicateKeys: an entry or element repeated by a for or an if is one entry
function _dcf_duplicate_keys(x::Int64)::Int64
    local f = x < 0
    return _dcf_bits(Bool[
        _dcf_id(Int64[1, 2, 3, 4]) == merge(_dcf_m(1 => 1), Dict{Int64,Int64}(i => i for i in Int64[1, 2, 3]),
            Dict{Int64,Int64}(i => i for i in 2:3x), _dcf_m(3 => 3, 4 => 4)),
        _dcf_s(1, 2, 3, 4) == _dcf_u(_dcf_s(1), Set{Int64}(i for i in Int64[1, 2, 3]), Set{Int64}(i for i in 2:3x), _dcf_s(3, 4)),
        _dcf_id(Int64[1, 2, 3]) == merge(_dcf_m(1 => 1), f ? _dcf_m(9 => 9) : _dcf_m(2 => 2), _dcf_m(2 => 2, 3 => 3x)),
        _dcf_s(1, 2, 3) == _dcf_u(_dcf_s(1), f ? _dcf_s(9) : _dcf_s(2), _dcf_s(2, 3x))])
end

# for_test.dart and if_test.dart testKeyOrder: keys equal by id, a map's and a set's keys joined (dart's
# LinkedHashMap keeps the first of two equal keys, in insertion order; Julia's Dict and Set keep the later key and order
# by hash, the answer native)
struct _DcfEquality
    id::Int64
    name::String
end
Base.hash(e::_DcfEquality, h::UInt) = hash(e.id, h)
Base.:(==)(a::_DcfEquality, b::_DcfEquality) = a.id == b.id
_dcf_str(e::_DcfEquality)::String = string(e.id, ':', e.name)
function _dcf_join(xs)::String
    local s, first_ = "", true
    for e in xs
        s = first_ ? _dcf_str(e) : string(s, ',', _dcf_str(e)); first_ = false
    end
    return s
end
function _dcf_key_order(x::Int64)::Int64
    local e1a, e1b, e2a, e2b = _DcfEquality(x, "a"), _DcfEquality(x, "b"), _DcfEquality(2x, "a"), _DcfEquality(2x, "b")
    local ks, vals = _DcfEquality[e1b, e2a, e2b], Int64[2, 3, 4]
    local map = merge(Dict{_DcfEquality,Int64}(e1a => 1), Dict{_DcfEquality,Int64}(ks[i] => vals[i] for i in 1:length(ks)))
    local set = _dcf_u(Set{_DcfEquality}((e1a,)), Set{_DcfEquality}(ks[i] for i in 1:length(ks)))
    local t = x > 0
    local set2 = _dcf_u(Set{_DcfEquality}((e1a,)), t ? Set{_DcfEquality}((e1b,)) : Set{_DcfEquality}(),
        t ? Set{_DcfEquality}((e2a,)) : Set{_DcfEquality}(), t ? Set{_DcfEquality}((e2b,)) : Set{_DcfEquality}())
    local vs = sort!(collect(values(map)))
    return _dcf_bits(Bool[length(map) == 2, vs == Int64[2, 4], length(set) == 2, length(set2) == 2,
        _dcf_join(sort!(collect(keys(map)), by = e -> e.id)) == "1:a,2:a", _dcf_join(sort!(collect(set), by = e -> e.id)) == "1:a,2:a"])
end

# if_test.dart testList: if elements before, between and after other elements, an else, an if inside an if, a
# spread, a for inside an if, and collections as elements
function _dcf_if_list(x::Int64)::Int64
    local t, f = x > 0, x < 0
    local list = Int64[1, 2, 3x]
    return _dcf_bits(Bool[
        list == vcat(Int64[1], t ? Int64[2] : _dcf_e(), Int64[3]),
        list == vcat(Int64[1], f ? Int64[9] : _dcf_e(), Int64[2], Int64[3]),
        list == vcat(Int64[1], Int64[f ? 9 : 2], Int64[3]),
        Int64[1] == (t ? Int64[1] : _dcf_e()),
        list == vcat(t ? Int64[1] : _dcf_e(), Int64[2], Int64[3]),
        list == vcat(Int64[1], Int64[2], t ? Int64[3] : _dcf_e()),
        list == vcat(t ? Int64[1] : _dcf_e(), f ? Int64[9] : _dcf_e(), Int64[2], t ? Int64[3] : _dcf_e()),
        Int64[1] == (t ? Vector{Int64}[Int64[1]] : Vector{Int64}[])[1],
        _dcf_m(1 => 1) == (t ? Dict{Int64,Int64}[_dcf_m(1 => 1)] : Dict{Int64,Int64}[])[1],
        _dcf_s(1) == (t ? Set{Int64}[_dcf_s(1)] : Set{Int64}[])[1],
        list == vcat(t ? Int64[1, 2] : _dcf_e(), f ? Int64[9] : Int64[3]),
        Int64[1] == vcat(t ? (t ? Int64[1] : _dcf_e()) : _dcf_e(), t ? (f ? Int64[9] : _dcf_e()) : _dcf_e()),
        Int64[1] == (f ? Int64[9] : (t ? Int64[1] : _dcf_e())),
        list == (t ? Int64[i for i in list] : _dcf_e()),
        list == (f ? Int64[9] : Int64[i for i in list])])
end

# if_test.dart testMap and testSet: the same element shapes in map and set literals
function _dcf_if_map_set(x::Int64)::Int64
    local t, f = x > 0, x < 0
    local map, set = _dcf_id(Int64[1, 2, 3x]), _dcf_s(1, 2, 3x)
    return _dcf_bits(Bool[
        map == merge(_dcf_m(1 => 1), t ? _dcf_m(2 => 2) : _dcf_me(), _dcf_m(3 => 3)),
        map == merge(_dcf_m(1 => 1), f ? _dcf_m(9 => 9) : _dcf_me(), _dcf_m(2 => 2, 3 => 3)),
        map == merge(_dcf_m(1 => 1), f ? _dcf_m(9 => 9) : _dcf_m(2 => 2), _dcf_m(3 => 3)),
        _dcf_m(1 => 1) == (t ? _dcf_m(1 => 1) : _dcf_me()),
        map == merge(t ? _dcf_m(1 => 1) : _dcf_me(), f ? _dcf_m(9 => 9) : _dcf_me(), _dcf_m(2 => 2), t ? _dcf_m(3 => 3) : _dcf_me()),
        map == merge(t ? _dcf_m(1 => 1, 2 => 2) : _dcf_me(), f ? _dcf_m(9 => 9) : _dcf_m(3 => 3)),
        _dcf_m(1 => 1) == merge(t ? (t ? _dcf_m(1 => 1) : _dcf_me()) : _dcf_me(), t ? (f ? _dcf_m(9 => 9) : _dcf_me()) : _dcf_me()),
        _dcf_m(1 => 1) == (f ? _dcf_m(9 => 9) : (t ? _dcf_m(1 => 1) : _dcf_me())),
        map == (t ? Dict{Int64,Int64}(i => i for i in Int64[1, 2, 3]) : _dcf_me()),
        map == (f ? _dcf_m(9 => 9) : Dict{Int64,Int64}(i => i for i in Int64[1, 2, 3])),
        set == _dcf_u(_dcf_s(1), t ? _dcf_s(2) : _dcf_se(), _dcf_s(3)),
        set == _dcf_u(_dcf_s(1), f ? _dcf_s(9) : _dcf_se(), _dcf_s(2, 3)),
        set == _dcf_u(_dcf_s(1), f ? _dcf_s(9) : _dcf_s(2), _dcf_s(3)),
        _dcf_s(1) == (t ? _dcf_s(1) : _dcf_se()),
        set == _dcf_u(t ? _dcf_s(1) : _dcf_se(), f ? _dcf_s(9) : _dcf_se(), _dcf_s(2), t ? _dcf_s(3) : _dcf_se()),
        set == _dcf_u(t ? _dcf_s(1, 2) : _dcf_se(), f ? _dcf_s(9) : _dcf_s(3)),
        _dcf_s(1) == _dcf_u(t ? (t ? _dcf_s(1) : _dcf_se()) : _dcf_se(), t ? (f ? _dcf_s(9) : _dcf_se()) : _dcf_se()),
        _dcf_s(1) == (f ? _dcf_s(9) : (t ? _dcf_s(1) : _dcf_se())),
        set == (t ? Set{Int64}(i for i in Int64[1, 2, 3]) : _dcf_se()),
        set == (f ? _dcf_s(9) : Set{Int64}(i for i in Int64[1, 2, 3]))])
end

# if_test.dart testShortCircuit: an if element's untaken branch is never evaluated
function _dcf_short_circuit(x::Int64)::Int64
    local transcript = String[]
    local lg = (v::Int64) -> (push!(transcript, string(v)); v)
    local t, f = x > 0, x < 0
    local l1 = vcat(t ? Int64[lg(1)] : _dcf_e(), f ? Int64[lg(2)] : _dcf_e())
    local r1 = l1 == Int64[1] && transcript == String["1"]
    empty!(transcript)
    local l2 = vcat(Int64[t ? lg(1) : lg(2)], Int64[f ? lg(3) : lg(4)])
    return _dcf_bits(Bool[r1, l2 == Int64[1, 4] && transcript == String["1", "4"]])
end

# for_variable_test.dart testClosure: a closure made in a for element captures that iteration's variable
function _dcf_for_closures(x::Int64)::Int64
    # a tuple of the closures (a Vector of them would be typed by inference's return_type of the generator)
    local list = map(i -> (() -> i), (Int64(0), x))
    local list2 = map(i -> (() -> i), (x - 1, x))
    return _dcf_bits(Bool[list[1]() == 0, list[2]() == 1, list2[1]() == 0, list2[2]() == 1])
end

# for_variable_test.dart shadowing: a for element's variable shadows a global, a field and a local of its name
const _DCF_GLOBAL = String["global"]
function _dcf_for_shadowing(x::Int64)::Int64
    local s = x > 0 ? "for" : "no"
    local local_ = "local"
    local l1 = String[global_ for global_ in String[s]]
    local l2 = String[local_ for local_ in String[s]]
    local l3 = String[outer for outer in String["outer"] for outer in String[s]]
    return _dcf_bits(Bool[l1 == String["for"], l2 == String["for"], local_ == "local", l3 == String["for"],
        _DCF_GLOBAL[1] == "global"])
end

# syntax_test.dart: if and for elements in each collection, nested ifs with their else, and an element that is
# a conditional or an assignment
function _dcf_syntax(x::Int64)::Int64
    local t, f = x > 0, x < 0
    local a = 0
    local v = Bool[
        Int64[1] == (t ? Int64[1] : _dcf_e()), _dcf_m(1 => 1) == (t ? _dcf_m(1 => 1) : _dcf_me()), _dcf_s(1) == (t ? _dcf_s(1) : _dcf_se()),
        Int64[1] == Int64[t ? 1 : 2], _dcf_m(1 => 1) == (t ? _dcf_m(1 => 1) : _dcf_m(2 => 2)), _dcf_s(1) == (t ? _dcf_s(1) : _dcf_s(2)),
        Int64[1] == vcat(Int64[1], Int64[2 for _ in 1:(f ? 1 : 0)]), _dcf_m(1 => 1) == merge(_dcf_m(1 => 1), Dict{Int64,Int64}(2 => 2 for _ in 1:(f ? 1 : 0))),
        _dcf_s(1) == _dcf_u(_dcf_s(1), Set{Int64}(2 for _ in 1:(f ? 1 : 0))),
        Int64[1] == (t ? Int64[f ? 0 : 1] : _dcf_e()),
        Int64[1] == Int64[t ? (f ? 0 : 1) : 2],
        Int64[2] == Int64[f ? (f ? 0 : 1) : 2],
        Int64[1, 2, 3] == vcat(Int64[1], t ? Int64[t ? 2 : 0] : _dcf_e(), Int64[3])]
    push!(v, Int64[1, 2, 3] == vcat(Int64[1], t ? Int64[(a = 2; a)] : _dcf_e(), Int64[3]))
    push!(v, Int64[1, 2, 3] == vcat(Int64[1], Int64[f ? 0 : (t ? 2 : 0)], Int64[3]))
    a = 0
    push!(v, Int64[1, 2, 3] == vcat(Int64[1], Int64[f ? 0 : (a = 2; a)], Int64[3]))
    push!(v, Int64[1, 2, 3] == vcat(Int64[1], Int64[(t ? 2 : 0) for i in 0:x-1], Int64[3]))
    a = 0
    push!(v, Int64[1, 2, 3] == vcat(Int64[1], Int64[(a = 2; a) for i in 0:x-1], Int64[3]) && a == 2)
    return _dcf_bits(v)
end

# if_runtime_error_test.dart, for_non_bool_condition_test.dart, if_dynamic_null_strong_test.dart,
# for_dynamic_null_strong_test.dart, for_runtime_error_test.dart: a condition that is no Bool, or null, throws
# Julia's TypeError; a loop variable or element of the wrong type throws its conversion's error; an int as the
# iterable does not throw, since a Julia number iterates as itself (the answer native)
function _dcf_throws(g::F)::Bool where {F}
    try
        g()
    catch
        return true
    end
    return false
end
function _dcf_runtime_errors(x::Int64)::Int64
    local non_bool::Union{Bool,Int64} = 3x
    local null_bool::Union{Bool,Nothing} = x > 0 ? nothing : true
    local non_int::Union{Int64,String} = x > 0 ? "string" : x
    local non_iterable::Union{Int64,Vector{Int64}} = x > 0 ? 3 : Int64[]
    local null_iterable::Union{Nothing,Vector{Int64}} = x > 0 ? nothing : Int64[]
    return _dcf_bits(Bool[
        _dcf_throws(() -> Int64[1 for _ in 1:1 if non_bool]),
        _dcf_throws(() -> Dict{Int64,Int64}(1 => 1 for _ in 1:1 if non_bool)),
        _dcf_throws(() -> Set{Int64}(1 for _ in 1:1 if non_bool)),
        _dcf_throws(() -> Int64[1 for _ in 1:1 if null_bool]),
        _dcf_throws(() -> (local l = Int64[]; while non_bool; push!(l, 1); end; l)),
        _dcf_throws(() -> (local l = Int64[]; while null_bool; push!(l, 1); end; l)),
        _dcf_throws(() -> Int64[1 for i in null_iterable]),
        _dcf_throws(() -> Int64[1 for i in non_iterable]),
        _dcf_throws(() -> Int64[non_int for i in 0:0]),
        _dcf_throws(() -> Dict{Int64,Int64}(non_int => 1 for i in 0:0)),
        _dcf_throws(() -> Dict{Int64,Int64}(1 => non_int for i in 0:0)),
        _dcf_throws(() -> Set{Int64}(non_int for i in 0:0)),
        _dcf_throws(() -> (local i::Int64 = non_int; Int64[1])),
    ])
end

_g("dart_control_flow_collections", Any[
    ("for_list", (x::Int64) -> _dcf_for_list(x), Int64(1)),
    ("for_map", (x::Int64) -> _dcf_for_map(x), Int64(1)),
    ("for_set", (x::Int64) -> _dcf_for_set(x), Int64(1)),
    ("duplicate_keys", (x::Int64) -> _dcf_duplicate_keys(x), Int64(1)),
    ("key_order", (x::Int64) -> _dcf_key_order(x), Int64(1)),
    ("if_list", (x::Int64) -> _dcf_if_list(x), Int64(1)),
    ("if_map_set", (x::Int64) -> _dcf_if_map_set(x), Int64(1)),
    ("if_short_circuit", (x::Int64) -> _dcf_short_circuit(x), Int64(1)),
    ("for_closures", (x::Int64) -> _dcf_for_closures(x), Int64(1)),
    ("for_shadowing", (x::Int64) -> _dcf_for_shadowing(x), Int64(1)),
    ("syntax", (x::Int64) -> _dcf_syntax(x), Int64(1)),
    ("runtime_errors", (x::Int64) -> _dcf_runtime_errors(x), Int64(1)),
])
