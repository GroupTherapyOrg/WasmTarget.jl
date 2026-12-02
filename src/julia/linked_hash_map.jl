# A map and a set iterated in insertion order: dart's default Map and Set, which the ported
# wasm_builder and dart2wasm iterate where the order reaches the module bytes (field and local
# names, custom sections, rec groups).
#
# precedent(dart: dart:collection LinkedHashMap and LinkedHashSet; python: dict since 3.7). Julia's
# differs: Base's Dict and Set iterate in hash order.

"""
    LinkedHashMap{K,V}()

A map from `K` to `V` iterated, as `key => value` pairs, in the order the keys were first inserted.
Assigning an existing key keeps its position; deleting a key removes it from the order.
"""
@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:336 _Map" "dart's default Map, the insertion-ordered _Map whose order reaches the bytes; Julia differs: Base's Dict iterates in hash order, so the keys and values are vectors in insertion order beside a Dict of positions" Base.AbstractDict struct LinkedHashMap{K,V} <: AbstractDict{K,V}
    _keys::Vector{K}
    _values::Vector{V}
    # each key's position, one Dict type for every K: Base's Dict{Any,Int} is compiled once (in Julia's
    # system image), where a Dict{K,Int} per key type compiles its hashing and probing again; keys
    # compare by isequal and hash as in any Dict, and are converted to K before they are stored
    _slots::Dict{Any,Int}
    LinkedHashMap{K,V}() where {K,V} = new{K,V}(K[], V[], Dict{Any,Int}())
end

@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:452 _LinkedHashMapMixin.length" "the map's length, dart's _LinkedHashMapMixin.length; Julia differs: Base.length of the key vector" Base.length Base.length(m::LinkedHashMap)::Int = length(m._keys)

@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:695 _LinkedHashMapMixin.containsKey" "the map's containsKey; Julia differs: Base.haskey of the positions' Dict" Base.haskey (Base.haskey(m::LinkedHashMap{K}, k)::Bool) where {K} = haskey(m._slots, k)

@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:697 _LinkedHashMapMixin.[]" "the map's operator []; Julia differs: Base.getindex, a missing key a KeyError where dart gives null" Base.getindex function Base.getindex(m::LinkedHashMap{K,V}, k)::V where {K,V}
    m._values[m._slots[k]]
end

@quarantine pin"precedent(julia: base/dict.jl:502 get)" "the map's lookup with a default, Julia's get of a Dict; Julia differs: the default is returned where the positions' Dict has no key" Base.get function Base.get(m::LinkedHashMap{K,V}, k, default)::Union{V,typeof(default)} where {K,V}
    slot = get(m._slots, k, 0)
    slot == 0 ? default : m._values[slot]
end

@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:591 _LinkedHashMapMixin.[]=" "the map's operator []=, an existing key keeping its place; Julia differs: Base.setindex!, the key converted to K" Base.setindex! function Base.setindex!(m::LinkedHashMap{K,V}, v, k)::LinkedHashMap{K,V} where {K,V}
    k = convert(K, k)
    slot = get(m._slots, k, 0)
    if slot == 0
        push!(m._keys, k)
        push!(m._values, v)
        m._slots[k] = length(m._keys)
    else
        m._values[slot] = v
    end
    m
end

@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:641 _LinkedHashMapMixin.remove" "the map's remove, the order of the rest kept; Julia differs: Base.delete!, the vectors closed up and the later positions renumbered where dart leaves a deleted marker" Base.delete! function Base.delete!(m::LinkedHashMap{K,V}, k)::LinkedHashMap{K,V} where {K,V}
    slot = get(m._slots, k, 0)
    slot == 0 && return m
    deleteat!(m._keys, slot)
    deleteat!(m._values, slot)
    delete!(m._slots, k)
    for i in slot:length(m._keys)
        m._slots[m._keys[i]] = i
    end
    m
end

@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:752 _LinkedHashMapMixin.entries" "the map's entries in insertion order; Julia differs: Base.iterate over the vectors, each a Pair" Base.iterate function Base.iterate(m::LinkedHashMap{K,V}, i::Int=1)::Union{Nothing,Tuple{Pair{K,V},Int}} where {K,V}
    i > length(m._keys) && return nothing
    (m._keys[i] => m._values[i], i + 1)
end

"""
    LinkedHashSet{T}()

A set iterated in the order its elements were first added: dart's default Set (`{}` of elements,
`<T>{}`), a LinkedHashSet, whose order the ported code reaches through `toList` and iteration.
"""
@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:1146 _Set" "dart's default Set, the insertion-ordered _Set whose order reaches the bytes; Julia differs: Base's Set iterates in hash order, so the set is a LinkedHashMap of its elements" Base.AbstractSet struct LinkedHashSet{T} <: AbstractSet{T}
    _map::LinkedHashMap{T,Nothing}
    LinkedHashSet{T}() where {T} = new{T}(LinkedHashMap{T,Nothing}())
end

@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:974 _LinkedHashSetMixin.length" "the set's length; Julia differs: Base.length of its map" Base.length Base.length(s::LinkedHashSet)::Int = length(s._map)

@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:1101 _LinkedHashSetMixin.contains" "the set's contains; Julia differs: Base.in, haskey of its map" Base.in Base.in(x, s::LinkedHashSet)::Bool = haskey(s._map, x)

@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:1034 _LinkedHashSetMixin.add" "the set's add; Julia differs: Base.push!, its map's setindex!" Base.push! function Base.push!(s::LinkedHashSet{T}, x)::LinkedHashSet{T} where {T}
    s._map[x] = nothing
    s
end

@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:1103 _LinkedHashSetMixin.remove" "the set's remove, the order of the rest kept; Julia differs: Base.delete!, its map's delete!" Base.delete! function Base.delete!(s::LinkedHashSet{T}, x)::LinkedHashSet{T} where {T}
    delete!(s._map, x)
    s
end

@quarantine pin"sdk/lib/_internal/vm_shared/lib/compact_hash.dart:1128 _LinkedHashSetMixin.iterator" "the set's elements in insertion order; Julia differs: Base.iterate over its map's keys" Base.iterate function Base.iterate(s::LinkedHashSet{T}, i::Int=1)::Union{Nothing,Tuple{T,Int}} where {T}
    i > length(s._map._keys) && return nothing
    (s._map._keys[i], i + 1)
end
