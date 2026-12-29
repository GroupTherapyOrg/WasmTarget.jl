# Julia's optimized code. Native Julia runs Base as its system image holds it, inferred, inlined and optimized; this is that code for the
# calls the image was trained on, run by the interpreter as julia/src/interpreter.c runs it. What it was optimized by may change: a new
# method can take a call it settled. The signatures it counted on are in the image (`Core.CodeInstance.edges`), and a method that meets
# one drops the code of whoever counted on it, as julia/src/gf.c jl_method_table_activate does; the method's own code then answers.

fill_code(l::Lazy, ::PSpec) = err(:ErrorException, "code of no image")
function spec_code(s::PSpec)::PCode
    local c = s.code
    c isa PCode && return c
    return s.code = fill_code(c::Lazy, s)::PCode
end
fill_specs(l::Lazy) = Any[]
specs_of(m::PMethod)::Vector{Any} = (local s = m.specs; s === nothing ? NO_SPECS : s isa Lazy ? (m.specs = fill_specs(s)) : s)::Vector{Any}
callers_of(s::PSpec)::Vector{Any} = (local c = s.callers; c === nothing ? NO_SPECS : c isa Lazy ? (s.callers = fill_specs(c)) : c)::Vector{Any}
const NO_SPECS = Any[]
"The optimized code of a method that a call with arguments of these types may run."
function find_spec(m::PMethod, ts::Vector{Any})::Union{Nothing,PSpec}
    local specs = specs_of(m)
    isempty(specs) && return nothing
    for s in specs
        s = s::PSpec
        s.valid && s.code !== nothing && s.types isa PData && same_types((s.types::PData).params, ts) && return s
    end
    local tt = tuple_type(copy(ts))
    for s in specs
        s = s::PSpec
        s.valid && s.code !== nothing && subtype(tt, s.types) && return s
    end
    return nothing
end
"A call whose method Julia's optimizer settled."
function run_spec(s::PSpec, a::Vector{Any})
    local m = s.method::PMethod
    s.valid && s.code !== nothing && return run_code(m, spec_code(s), a, s.sparams)
    for p in s.sparams
        p isa PVar || continue
        local _, e = subtype_env(tuple_type(Any[call_type(x) for x in a]), m.sig)
        return run_method(m, a, e)
    end
    return run_method(m, a, s.sparams)
end

"The values the `phi`s at `to` take, coming from the statement `from` (`eval_phi`); where the code goes on."
function take_phis!(fr::Frame, from::Int, to::Int)::Int
    local ops = fr.code.ops
    local ip, final = to, to - 1
    while ip <= length(ops)
        local c = ops[ip].code
        c == O_PHI ? (final = ip) : c == O_CONST || c == O_GLOBAL || break
        ip += 1
    end
    local n = final - to + 1
    local start = to - 1                                     # the statement before the first of them
    local vals = Vector{Any}(undef, n)
    local i = 0
    while i < n
        local o = ops[start+i+1]
        if o.code != O_PHI
            vals[i+=1] = value(o, fr)
            continue
        end
        local edge, closest = 0, start
        for j in eachindex(o.args)
            local e = o.args[j].b
            if e == from
                edge == 0 && (edge = j)
            elseif closest < e < start + i + 1
                edge = j; closest = e                        # a branch fallen through since, which is nearer
            end
        end
        local k = closest - start
        if k > 0                                             # a block that begins among them: those before it are done
            for j in 1:k; vals[j] isa Undef || (fr.ssa[start+j] = vals[j]); end
            for j in k+1:i; vals[j-k] = vals[j]; end
            from = closest; i -= k; start += k; n -= k
        end
        local v = edge == 0 ? NOTHING_OP : o.args[edge]
        # (one never set is passed on so: another value says whether it may be read)
        vals[i+=1] = edge == 0 || v.code == O_REFUSED || v.code == O_SSA && !isassigned(fr.ssa, v.a) ? UNDEF : value(v, fr)
    end
    for j in 1:n; vals[j] isa Undef || (fr.ssa[start+j] = vals[j]); end
    return final + 1
end
function phi_values(edges::Vector{Any}, values::Vector{Any})::Vector{Op}
    local out = Op[]
    for i in eachindex(edges)
        local v = values[i] isa Undef ? op(O_REFUSED) : operand(values[i])
        push!(out, Op(v.code, v.a, Int(edges[i]::Int32), v.x, v.args))
    end
    return out
end

# ---- when a method is added -----------------------------------------------------------------------------------------------------

"For each function's name, by its number, the signatures that code was optimized by."
const WATCHED = Dict{UInt,Any}()
function watched(n::PName)::Vector{Any}
    local w = get(WATCHED, n.id, nothing)
    w === nothing && return NO_SPECS
    return (w isa Lazy ? (WATCHED[n.id] = fill_specs(w)) : w)::Vector{Any}
end
function drop!(s::PSpec)::Nothing
    s.valid || return nothing
    s.valid = false
    s.code = nothing
    for c in callers_of(s); drop!(c::PSpec); end
    return nothing
end
"Drop the code that counted on calls which a new method of this signature may take."
function drop_specs!(@nospecialize(f), @nospecialize(sig))::Nothing
    isempty(WATCHED) && return nothing
    local n = f isa PData ? f.name : f isa PTypeOf && unwrap_all(f.T) isa PData ? (unwrap_all(f.T)::PData).name : nothing
    if n === nothing || n.abstract && f isa PData            # a method of many functions
        for k in collect(keys(WATCHED)); drop_met!(WATCHED[k] isa Lazy ? (WATCHED[k] = fill_specs(WATCHED[k])) : WATCHED[k], sig); end
    else
        drop_met!(watched(n), sig)
        drop_met!(watched(NAMES.any.name), sig)              # (calls of what no name says)
    end
    return nothing
end
function drop_met!(watch, @nospecialize(sig))::Nothing
    for s in watch::Vector{Any}
        s = s::PSpec
        meet(s.types, sig) === BOTTOM && continue
        for c in callers_of(s); drop!(c::PSpec); end
    end
    return nothing
end
