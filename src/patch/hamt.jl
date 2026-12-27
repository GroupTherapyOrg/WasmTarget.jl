# The trie under PersistentDict and each scope of ScopedValues, by overlay. Base iterates it by a state that is a named tuple holding the state
# before it, so each level of the trie gives the state a type of its own, and the types it may have never end. Here the field that holds the
# state before is of one type at every level, Any, and the loop is Base's own.

@quarantine pin"julia/base/hamt.jl:254 iterate" "Base's depth-first iteration of a trie, its state of one type at any depth; Julia differs: the type of the state, where a program prints it, says Any of its `parent`" Base.iterate @overlay METHOD_TABLE function Base.iterate(trie::Base.HashArrayMappedTries.HAMT{K,V}, state=nothing)::Union{Nothing,Tuple{Pair,NamedTuple{(:parent, :trie, :i),<:Tuple{Any,Any,Any}}}} where {K,V}
    local State = @NamedTuple{parent::Any, trie::Base.HashArrayMappedTries.HAMT{K,V}, i::Int}
    if state === nothing
        state = State((nothing, trie, 1))
    end
    while state !== nothing
        s = state::State
        i = s.i
        if i > Base.length(s.trie.data)
            state = s.parent
            continue
        end
        trie = s.trie.data[i]
        s = State((s.parent, s.trie, i + 1))
        if trie isa Base.HashArrayMappedTries.Leaf
            # as Base's own body is inferred, which knows the state's names alone
            return Base.compilerbarrier(:type, (trie.key => trie.val, s))
        else
            # we found a new level
            state = State((s, trie, 1))
            continue
        end
    end
    return nothing
end
