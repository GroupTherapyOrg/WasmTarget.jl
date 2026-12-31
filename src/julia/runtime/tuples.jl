# Tuples whose own type only run time knows, compared and hashed. Base has two ways: a tuple of up to 31 elements takes itself apart, one element at a
# time, a method compiled for each length and type; a longer one is read by a loop. A tuple of an open type enters the loop whatever its length, by
# one body for all (src/julia/type_flow.jl flow_looped); the two answer the same. These are Base's loops, of any length

@quarantine pin"julia/base/tuple.jl:535 _isequal" "Base's loop for a long tuple, for one of a length only run time knows" Base.isequal function tuple_isequal(t1::Tuple, t2::Tuple)::Bool
    length(t1) == length(t2) || return false
    for i in 1:length(t1)
        isequal(t1[i], t2[i]) || return false
    end
    return true
end
@quarantine pin"julia/base/tuple.jl:565 _eq" "Base's loop for a long tuple, for one of a length only run time knows" Base.ismissing function tuple_equal(t1::Tuple, t2::Tuple)::Union{Bool,Missing}
    length(t1) == length(t2) || return false
    local anymissing = false
    for i in 1:length(t1)
        local eq = t1[i] == t2[i]
        if ismissing(eq)
            anymissing = true
        elseif !eq
            return false
        end
    end
    return anymissing ? missing : true
end
@quarantine pin"julia/base/tuple.jl:581 hash" "Base's loop for a long tuple, for one of a length only run time knows" Base.hash function tuple_hash(t::Tuple, h::UInt)::UInt
    local out = hash((), h)     # (Julia 1.12 adds the seed, 1.13 xors it)
    for i in length(t):-1:1
        out = hash(t[i], out)
    end
    return out
end
@quarantine pin"julia/base/tuple.jl:629 isless" "Base's loop of `<` for a long tuple, 27 lines above that of isless, for one of a length only run time knows" Base.min function tuple_less(t1::Tuple, t2::Tuple)::Union{Bool,Missing}
    local n1, n2 = length(t1), length(t2)
    for i in 1:min(n1, n2)
        local a, b = t1[i], t2[i]
        local eq = a == b
        if ismissing(eq)
            return missing
        elseif !eq
            return a < b
        end
    end
    return n1 < n2
end
@quarantine pin"julia/base/tuple.jl:629 isless" "Base's loop for a long tuple, for one of a length only run time knows" Base.isless function tuple_isless(t1::Tuple, t2::Tuple)::Bool
    local n1, n2 = length(t1), length(t2)
    for i in 1:min(n1, n2)
        local a, b = t1[i], t2[i]
        isequal(a, b) || return isless(a, b)
    end
    return n1 < n2
end
