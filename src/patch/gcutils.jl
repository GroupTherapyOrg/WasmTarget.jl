# A WeakRef's object, read and written through the host's reference to it (src/julia/runtime/gc.jl), where Base reads the field that
# its own collector clears. Base's equality, hash and WeakKeyDict of weak references read it by these.

@quarantine pin"julia/base/Base_compiler.jl:54 getproperty" "a WeakRef's one property is the object the host's reference answers" Base.getproperty @overlay METHOD_TABLE function Base.getproperty(w::WeakRef, s::Symbol)::Any
    s === :value || throw(FieldError(WeakRef, s))
    return jl_weakref_value(w)
end

@quarantine pin"julia/base/Base_compiler.jl:55 setproperty!" "a WeakRef is turned to another object by a new reference of the host's" Base.setproperty! @overlay METHOD_TABLE function Base.setproperty!(w::WeakRef, s::Symbol, @nospecialize(v))::Any
    s === :value || throw(FieldError(WeakRef, s))
    return jl_weakref_set!(w, v)
end

@quarantine pin"julia/base/show.jl:489 _show_default" "a WeakRef shows the object it refers to, in place of the host's reference" Base.show @overlay METHOD_TABLE function Base.show(io::IO, w::WeakRef)::Nothing
    print(io, "WeakRef(")
    show(io, w.value)
    print(io, ")")
    return nothing
end

@static if VERSION < v"1.14-"
# Base's finalizer of each key marks the table as holding a dead one, and the next use sweeps it. No finalizer runs when a host
# collects a key, so a table is swept once it has taken in an eighth of its slots since it was last swept: a sweep, which looks at every
# slot, then costs each insertion eight, and no more dead keys than that are held. How many keys the last sweep left lies in the table's
# own finalizer, which marks the table as Base's does.
@quarantine pin"julia/base/weakkeydict.jl:18 WeakKeyDict" "a WeakKeyDict's finalizer, with the number of keys its last sweep left" Base.WeakKeyDict struct SweptMark{T<:WeakKeyDict} <: Function
    table::T
    left::Int
end
@quarantine pin"julia/base/weakkeydict.jl:59 _cleanup_locked" "a key finalized marks its table, as the function Base makes with each table does" Core.Bool (mark::SweptMark)(@nospecialize(key))::Bool =
    (mark.table.dirty = true)
# Julia 1.13 types the field: its own finalizer, which writes `dirty` of what it holds, holds the mark
@static if VERSION < v"1.13-"
@quarantine pin"julia/base/weakkeydict.jl:59 _cleanup_locked" "the finalizer that holds a table's mark" Base.WeakKeyDict held_mark(mark::SweptMark{<:WeakKeyDict})::SweptMark = mark
@quarantine pin"julia/base/weakkeydict.jl:59 _cleanup_locked" "how many keys a table's last sweep left" Base.WeakKeyDict function keys_left(h::WeakKeyDict)::Int
    local mark = h.finalizer
    return mark isa SweptMark{typeof(h)} ? mark.left : 0
end
else
@quarantine pin"julia/base/weakkeydict.jl:59 _cleanup_locked" "a key finalized marks the table its finalizer's mark is of" Base.setproperty! Base.setproperty!(mark::SweptMark, name::Symbol, dirty::Bool)::Bool =
    (name === :dirty || error("a SweptMark has no field to write"); mark.table.dirty = dirty)
@quarantine pin"julia/base/weakkeydict.jl:59 _cleanup_locked" "the finalizer that holds a table's mark" Base.WeakKeyDictFinalizer held_mark(mark::SweptMark)::Base.WeakKeyDictFinalizer = Base.WeakKeyDictFinalizer(mark)
@quarantine pin"julia/base/weakkeydict.jl:59 _cleanup_locked" "how many keys a table's last sweep left" Base.WeakKeyDictFinalizer function keys_left(h::WeakKeyDict)::Int
    local mark = h.finalizer
    return mark isa Base.WeakKeyDictFinalizer{SweptMark{typeof(h)}} ? mark.d.left : 0
end
end

@quarantine pin"julia/base/weakkeydict.jl:59 _cleanup_locked" "a WeakKeyDict is swept of dead keys as it takes in new ones, no finalizer marking it" Base._cleanup_locked @overlay METHOD_TABLE function Base._cleanup_locked(h::WeakKeyDict{K,V})::WeakKeyDict{K,V} where {K,V}
    local ht = h.ht
    h.dirty || ht.count - keys_left(h) >= max(8, length(ht.keys) >> 3) || return h
    h.dirty = false
    local idx = Base.skip_deleted_floor!(ht)
    while idx != 0
        ht.keys[idx].value === nothing && Base._delete!(ht, idx)
        idx = Base.skip_deleted(ht, idx + 1)
    end
    h.finalizer = held_mark(SweptMark{WeakKeyDict{K,V}}(h, ht.count))
    return h
end
else
# Julia 1.14's table cannot hold another finalizer, whose one field is the mark, so nothing holds how many keys were left. The table's
# own count of its writes (`age`) tells when the eighth has been taken in, and a sweep counts as a write, so none is done twice
@quarantine pin"julia/base/weakkeydict.jl:59 _cleanup_locked" "a WeakKeyDict is swept of dead keys as it takes in new ones, no finalizer marking it" Base._cleanup_locked @overlay METHOD_TABLE function Base._cleanup_locked(h::WeakKeyDict{K,V})::WeakKeyDict{K,V} where {K,V}
    local ht = h.ht
    h.finalizer.dirty || ht.age % UInt(max(8, length(ht.keys) >> 3)) == 7 || return h
    h.finalizer.dirty = false
    local idx = Base.skip_deleted_floor!(ht)
    while idx != 0
        ht.keys[idx].value === nothing && Base._delete!(ht, idx)
        idx = Base.skip_deleted(ht, idx + 1)
    end
    ht.age += 1
    return h
end
end

# Base's own loop, whose state no closure shares: shared, it is a box of any type. The state is of no known type to the caller, as Base's is
@static if VERSION < v"1.13-"    # 1.13 writes the loop in place
@quarantine pin"julia/base/weakkeydict.jl:191 iterate" "Base's loop runs in a function given to `lock`, which boxes its state and hides the state's type" Base.iterate @overlay METHOD_TABLE function Base.iterate(t::WeakKeyDict{K,V}, state...)::Union{Nothing,Tuple{Pair,Any}} where {K,V}
    lock(t)
    try
        local y = iterate(t.ht, state...)
        while y !== nothing
            local wkv, next = y
            local k = wkv[1].value
            k === nothing || return (Pair{K,V}(k::K, wkv[2]), Core.compilerbarrier(:type, next))
            y = iterate(t.ht, next)
        end
        return nothing
    finally
        unlock(t)
    end
end
end
