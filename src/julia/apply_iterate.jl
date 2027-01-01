# A splat whose length only run time knows, f(xs...): Julia's runtime function for it (jl_f__apply_iterate,
# julia/src/builtins.c:661) written in Julia. It gathers the arguments into one array, as the C function does, and calls f
# with them. The call is Julia's own dispatch (jl_apply_generic), whose answer for a given f and argument types turns on
# the number of arguments alone: each length a method of a fixed number of arguments could take is a call of its own,
# and a longer one enters the varargs method that takes it, whose body reads its trailing arguments as one tuple
# (jl_fptr_args, the C ABI that passes a method its arguments as an array and their count). The bodies of the two functions that
# call turn on the program's method tables, so the interpreter that infers a program gives them (InferenceState below),
# as CassetteOverlay.jl's gives its; entering a method with its arguments in hand is Base.Meta.partially_inline! of its
# lowered code, as IRTools.jl and Cassette.jl enter one.

@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a segment whose elements are read in place, or every value an iterator gives, in order" Core.SimpleVector gather_segment(x::Union{Tuple,Core.SimpleVector,Array,GenericMemory})::Union{Tuple,Core.SimpleVector,Array,GenericMemory} = x
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a named tuple's segment, its values" Base.values gather_segment(x::NamedTuple)::Tuple = values(x)
# the type of the values an iterator of type `X` gives, as collect finds it
@quarantine pin"julia/base/array.jl:783 collect" "the type of an iterator's values" Base.promote_typejoin_union segment_eltype(@nospecialize(X))::Type =
    X <: Union{Array,GenericMemory} ? eltype(X) : Base.promote_typejoin_union(Base._return_type(Base._iterator_upper_bound, Tuple{X}))
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "an iterator's segment, the values iterate gives" Base.push! function gather_segment(x::X)::Vector where {X}
    local out = Vector{segment_eltype(X)}(undef, 0)
    for y in x
        push!(out, y)
    end
    return out
end

@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "each segment's values after those before it, in the argument array" Core.GenericMemory fill_segments!(::GenericMemory, ::Int)::Nothing = nothing
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "each segment's values after those before it, in the argument array" Core.memoryrefset! function fill_segments!(args::Memory{E}, at::Int, x, rest::Vararg{Any,N})::Nothing where {E,N}
    for y in x
        at += 1
        Core.memoryrefset!(Core.memoryrefnew(Core.memoryrefnew(args), at, false), y::E, :not_atomic, false)
    end
    return fill_segments!(args, at, rest...)
end

# the signature a splat's port is specialized on, as a value: its fixed parameters and its last one's type, apart, since a
# module has no value for a type with a Vararg in it (src/julia/classes.jl type_value_unmade)
@quarantine pin"julia/base/essentials.jl:1040 Val" "a signature as a value a method is specialized on" Base.Val signature_mark(S::Type)::Val =
    Val(Tuple{Tuple{S.parameters[1:end-1]...},Base.unwrapva(S.parameters[end])})
@quarantine pin"julia/base/essentials.jl:1040 Val" "the signature a mark holds" Base.Val marked_signature(M::Type{<:Val})::Type =
    Tuple{M.parameters[1].parameters[1].parameters...,Vararg{M.parameters[1].parameters[2]}}

# the arguments a splat's call keeps apart, those `L` says nothing of, and the segments of the others
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the arguments before the first segment, a tuple" Core.tuple kept_arguments(::Val{()})::Tuple{} = Core.tuple()
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the arguments before the first segment, a tuple" Base.tail function kept_arguments(::Val{L}, x, rest::Vararg{Any,N})::Tuple where {L,N}
    return first(L) === nothing ? (x, kept_arguments(Val(Base.tail(L)), rest...)...) : Core.tuple()
end
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the segments of a splat's call, each argument beside them one of its own" Core.tuple gathered_segments(::Val{()})::Tuple{} = Core.tuple()
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the segments of a splat's call, each argument beside them one of its own" Base.tail function gathered_segments(::Val{L}, x, rest::Vararg{Any,N})::Tuple where {L,N}
    first(L) === nothing && return gathered_segments(Val(Base.tail(L)), rest...)
    return (first(L) ? gather_segment(x) : (x,), gathered_segments(Val(Base.tail(L)), rest...)...)
end

"""
    apply_segments(::Val{S}, ::Val{E}, ::Val{L}, f, given...) -> Any

`f` called with what `given` holds, gathered into an array of `E`. `L` says of each in turn whether it is a segment, whose values
are the arguments, or an argument itself; or nothing of the first few, arguments whose types are known, kept apart from the array.
`S` is the call's signature, a trailing Vararg in it.
"""
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a splat of run-time length gathers its arguments, then calls" Core.Memory function apply_segments(s::Val{S}, ::Val{E}, kinds::Val{L}, f::F, given::Vararg{Any,N})::Any where {S,E,L,F,N}
    local before = kept_arguments(kinds, given...)
    local held = gathered_segments(kinds, given...)
    local args = Memory{E}(undef, sum(map(length, held)))
    fill_segments!(args, 0, held...)
    return apply_args(s, f, before, args)
end

# the signature of a call of `n` arguments among those `S` stands for, its last parameter the Vararg
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the signature of a call of a known number of arguments" Core.Tuple function signature_of_count(S::Type, n::Int)::Type
    local ps = S.parameters
    local fixed = length(ps) - 2
    return Tuple{ps[1:min(n, fixed) + 1]..., (Base.unwrapva(ps[end]) for _ in fixed+1:n)...}
end

"""
    arity_cases(S, table) -> Union{Nothing,Tuple{Vector{Int},Vector{Any}}}

The numbers of arguments a call of signature `S` (a trailing Vararg) dispatches to a method of its own, and the signatures
of the longer calls, most specific first, each entering the varargs method that takes it; a longer call that fits none
has no method. Nothing where a longer call's method cannot be told from its arguments' own types.
"""
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "how a call's method turns on the number of its arguments" Core.Compiler.findall function arity_cases(S::Type, table::WasmMethodTable)::Union{Nothing,Tuple{Vector{Int},Vector{Any}}}
    local found = Core.Compiler.findall(S, table; limit = typemax(Int32) % Int)
    found === nothing && return nothing
    local counts(m::Core.MethodMatch) = length(Base.unwrap_unionall(m.spec_types).parameters) - 1
    local least = length(S.parameters) - 2
    local open = Core.MethodMatch[m for m in found.matches if Base.isvatuple(m.spec_types)]
    local fixed = Int[counts(m) for m in found.matches if !Base.isvatuple(m.spec_types)]
    # past `bound` arguments only the varargs methods remain, each by then taking any number more
    local bound = maximum(fixed; init = max(least - 1, 0))
    for m in open
        bound = max(bound, Int(m.method.nargs) - 3)
    end
    # (a method that takes some of the calls of a number: which one takes this call is found as it is made, by the arguments' own types)
    local cases = Int[n for n in least:bound if !isempty(Core.Compiler.findall(signature_of_count(S, n), table; limit = typemax(Int32) % Int).matches)]
    local every = Tuple{signature_of_count(S, bound + 1).parameters..., S.parameters[end]}
    local longer = Any[]
    for m in open
        # a method that takes some of the longer calls is asked for by the types of the arguments it takes
        local spec = m.spec_types
        local taken = every <: m.method.sig ? every : spec isa DataType ? Tuple{signature_of_count(spec, bound + 1).parameters..., spec.parameters[end]} : nothing
        taken === nothing && return nothing
        local match = varargs_match(taken, table)
        match === nothing || reads_open_parameter(match, table.world) ? (return nothing) : push!(longer, taken)
        taken === every && return (cases, longer)
    end
    return found.ambig ? nothing : (cases, longer)
end

# the varargs method every call of signature `S` enters, the most specific that takes them all
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the method of the calls of some number of arguments or more" Core.Compiler.findall function varargs_match(S::Type, table::WasmMethodTable)::Union{Nothing,Core.MethodMatch}
    local found = Core.Compiler.findall(S, table; limit = typemax(Int32) % Int)
    found === nothing && return nothing
    local k = findfirst(m -> S <: m.method.sig, found.matches)
    # Where another method takes some of these calls and neither is the more specific, Julia throws a MethodError: which calls those are, the
    # types of the arguments decide. (Julia's lookup leaves such a method out of its answer and says that there is one)
    return k === nothing || found.ambig ? nothing : found.matches[k]
end

# whether every argument from the `k`th on is a `T`
@quarantine pin"julia/src/subtype.c:2511 jl_isa" "whether gathered arguments are of the type a varargs method takes" Core.isa function arguments_isa(args::Memory, k::Int, ::Val{T})::Bool where {T}
    for i in k:length(args)
        args[i] isa T || return false
    end
    return true
end

# whether a static parameter is open that the method's code reads: `N` of a `Vararg{Any,N}` written to have a method
# specialized on each length, and seldom read, is the number of arguments, which only run time knows
@quarantine pin"julia/base/meta.jl:325 partially_inline!" "a static parameter with no value yet, which the lowered code names by its position" Core.TypeVar function reads_open_parameter(m::Core.MethodMatch, world::UInt)::Bool
    # the number of arguments left open is bound to a bare Vararg, which is no value of the program's either
    local unbound(@nospecialize(t)) = t isa Union{TypeVar,Core.TypeofVararg}
    # (a generated method has no code before the number of its arguments is known, but where it gives some for that case)
    any(unbound, m.sparams) || return isdefined(m.method, :generator) && Core.Compiler.retrieve_code_info(Core.Compiler.specialize_method(m), world) === nothing
    local source = Core.Compiler.retrieve_code_info(Core.Compiler.specialize_method(m), world)
    source isa Core.CodeInfo || return true
    local reads(@nospecialize(x)) = Meta.isexpr(x, :static_parameter) ? unbound(m.sparams[x.args[1]]) : x isa Expr ? any(reads, x.args) :
        x isa Core.ReturnNode ? isdefined(x, :val) && reads(x.val) : x isa Core.GotoIfNot ? reads(x.cond) : x isa Core.EnterNode && isdefined(x, :scope) && reads(x.scope)
    return any(reads, source.code)
end

# the call of the arguments, the first few in a tuple and the rest gathered, and the entry of a varargs method with them, functions
# whose bodies the program's interpreter gives
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the call of the gathered arguments, by how many they are" Core.Memory function apply_args(s::Val{S}, f::F, before::B, args::Memory)::Any where {S,F,B<:Tuple}
    throw(MethodError(apply_args, (s, f, before, args)))
end
@quarantine pin"julia/src/gf.c:3586 jl_fptr_args" "a varargs method entered with its arguments in an array" Core.Memory function enter_varargs(s::Val{S}, f::F, before::B, args::Memory)::Any where {S,F,B<:Tuple}
    throw(MethodError(enter_varargs, (s, f, before, args)))
end

# the offset of each field of a type: the interpreter's answer, a constant of the type. Asked of Julia one field at a time, a type nested
# past the depth its inference carries constants to would ask as the program runs, of a layout no module holds
@quarantine pin"julia/src/datatype.c:2313 jl_get_field_offset" "the offsets of a type's fields, which its layout says when the program is compiled" Base.fieldoffset function field_offsets(::Type{T})::Tuple{Vararg{Int}} where {T}
    return ntuple(k -> Int(fieldoffset(T, k)), fieldcount(T))
end
# the size Julia's runtime gives a type with a parameter left open, such as Vector, whose layout no parameter bears on: asked when the program
# is compiled, as its fields' offsets are. -1 of one with none (Julia 1.12 ends the process when it is asked of a Memory's)
@quarantine pin"julia/src/builtins.c:530 jl_f_sizeof" "the size of a type whose layout does not turn on its open parameters, which its layout says when the program is compiled" Core.sizeof function open_size(::Type{T})::Int where {T}
    Base.unwrap_unionall(T) isa DataType && !(T <: GenericMemory) || return -1
    try
        return Core.sizeof(T)
    catch
        return -1
    end
end

# how many methods can call an `F`, `length(methods(f))`: the interpreter's answer, a constant of the program, Julia's own
# method tables' when it is compiled
@quarantine pin"julia/base/runtime_internals.jl:1363 methods" "how many methods an object has, which the session's method tables say when the program is compiled" Core.throw function method_count(f::F)::Int where {F}
    throw(MethodError(method_count, (f,)))
end

# how `show` writes a function by its name, qualified as seen from Main; nothing where no constant global holds it, which
# `show` writes as any other value: the interpreter's answer too, Base's own text when the program is compiled
@quarantine pin"julia/base/show.jl:537 show_function" "a function's name and where it is visible, which the session's modules say when the program is compiled" Core.throw function function_text(f::F)::Union{Nothing,String} where {F}
    throw(MethodError(function_text, (f,)))
end

@quarantine pin"julia/base/show.jl:537 show_function" "Base's own text of a function, where it writes one by its name" Base.show_function function function_text_of(F::Type, world::UInt)::Union{Nothing,String}
    F isa DataType && isdefined(F, :instance) || return nothing
    local fallback(io::IO, @nospecialize(f)) = throw(ArgumentError("no name"))
    return try
        Base.invoke_in_world(world, sprint, Base.show_function, F.instance, false, fallback)::String
    catch e
        e isa ArgumentError ? nothing : rethrow()
    end
end

# the `I`th static parameter of the method of signature `S` for the arguments of a call (the function first), where inlining left the
# method's body reading a parameter that only the arguments' run-time types give: Julia asks its type system as the program runs
# (Core._compute_sparams). Here it is a constant for each types the arguments may have, the interpreter's answer
@quarantine pin"julia/src/builtins.c:2087 jl_f__compute_sparams" "a static parameter of a method, by the types of a call's arguments, which its signature gives when the program is compiled" Core.throw function static_parameter(at::Val{I}, sig::Type{S}, args::Vararg{Any,N})::Any where {I,S,N}
    throw(MethodError(static_parameter, (at, sig, args...)))
end
@quarantine pin"julia/src/builtins.c:2087 jl_f__compute_sparams" "the environment of a method's signature met with the arguments' types" Core.SimpleVector function static_parameter_of(asked::Core.SimpleVector)::Union{Some,Nothing}
    local met, env = ccall(:jl_type_intersection_with_env, Any, (Any, Any), Tuple{asked[4:end]...}, asked[3].parameters[1])::Core.SimpleVector
    # arguments the signature takes none of have no environment
    met === Union{} && return nothing
    local found = env[asked[2].parameters[1]]
    return found isa TypeVar ? nothing : Some(found)
end
# A parameter that is a value, a tuple's length, which the arguments' types give though they are not all known: `NTuple{2,Any}` is of
# length 2 whatever it holds. Julia's inference takes one for a constant so. Not a type, which a value of a narrower type may change
@quarantine pin"julia/Compiler/src/inferencestate.jl:689 sptypes_from_meth_instance" "a parameter of a method that the types of its arguments give, some of them not known" Core.SimpleVector function settled_parameter(asked::Core.SimpleVector)::Union{Some,Nothing}
    # (a signature known by its kind alone, one of many a call may have, names no parameter)
    length(asked) > 3 && Base.isconcretetype(asked[2]) && Base.isType(asked[3]) && !(asked[3].parameters[1] isa TypeVar) && !any(Base.isvarargtype, asked) || return nothing
    local found = static_parameter_of(asked)
    return found === nothing || something(found) isa Type ? nothing : found
end

# a type applied to a Bool only run time knows, `Wrapper{flag,T}`, is one of two types, each made when the program is compiled
@quarantine pin"julia/src/builtins.c:1547 jl_f_apply_type" "a type of a parameter that is true or false" Core.ifelse function flag_type_call(args::Vector{Any}, value::Function)::Union{Expr,Nothing}
    local types = Any[value(a) for a in args]
    local flag = findall(T -> Core.Compiler.widenconst(T) === Bool && !(T isa Core.Const), types)
    length(flag) == 1 && all(T -> T isa Core.Const || Core.Compiler.isconstType(T), types[setdiff(eachindex(types), flag)]) || return nothing
    local made(given::Bool) = Core.apply_type((k in flag ? given : types[k] isa Core.Const ? types[k].val : types[k].parameters[1] for k in eachindex(types))...)
    return Expr(:call, Core.ifelse, args[only(flag)], QuoteNode(made(true)), QuoteNode(made(false)))
end

# a type written with `where` or `<:`, from its variable and its body, where all it is made of is known (`AbstractArray{<:T,ndims(x)}`,
# `T` and `x`'s type known): a constant, which Julia still makes from a new variable each time
@quarantine pin"julia/src/jltypes.c:907 jl_type_unionall" "a UnionAll of constants, made when the program is compiled" Core.UnionAll function whole_type(args::Vector{Any}, value::Function, made::Function)::Union{UnionAll,Nothing}
    local variable, body = made(args[1]), made(args[2])
    all(e -> Meta.isexpr(e, :call), (variable, body)) && value(variable.args[1]) === Core.Const(Core._typevar) && value(body.args[1]) === Core.Const(Core.apply_type) || return nothing
    local bounds = Any[value(a) for a in variable.args[2:end]]
    all(T -> T isa Core.Const, bounds) || return nothing
    local v = TypeVar((b.val for b in bounds)...)
    # an operand's value, one made of the variable among them (Vararg{T}); nothing where it is not known
    local function part(@nospecialize(a))::Union{Some{Any},Nothing}
        a === args[1] && return Some{Any}(v)
        local known, call = value(a), made(a)
        known isa Core.Const && return Some{Any}(known.val)
        Meta.isexpr(call, :call) && value(call.args[1]) === Core.Const(Core.apply_type) || return nothing
        local parts = Any[part(x) for x in call.args[2:end]]
        return any(isnothing, parts) ? nothing : Some{Any}(Core.apply_type((something(x) for x in parts)...))
    end
    local applied = part(args[2])
    local whole = applied === nothing ? nothing : UnionAll(v, something(applied))
    return whole isa UnionAll ? whole : nothing
end

# A foreign call of a library a program links, for which no port is written: OpenBLAS and its LAPACK, whose few hundred
# routines all take pointers and numbers, dSFMT, utf8proc, zlib, openlibm and openspecfun. The call's body copies what each pointer points into to the library's
# memory, calls the function the link puts there (src/julia/wasm_link.jl), and copies it back (src/julia/runtime/c_library.jl)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a call of a linked library's function: the interpreter's body, which copies its operands" Core.throw function linked_call(f::Val{F}, r::Type{R}, declared::Type{A}, args::Vararg{Any,N})::R where {F,R,A,N}
    throw(MethodError(linked_call, (f, r, declared, args...)))
end
# the functions of the archives a program links from (src/lib) and the wasm type of each, a letter for each parameter and, after `>`,
# for the result, as the archives' builds read them (dev/clib/signatures.jl): wasm imports a function by its exact type, which C's
# declaration has and Julia's need not (a Cvoid for the int some of LAPACK's return)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the functions the linked libraries have, by their C names" Base.include_dependency const LINKED_FUNCTIONS = let found = Dict{Symbol,String}()
    for archive in ("openblas.txt", "stdlib.txt", "special.txt")
        local path = joinpath(@__DIR__, "..", "lib", archive)
        include_dependency(path; track_content = true)
        for line in eachline(path)
            local name, type = split(line)
            found[Symbol(name)] = type
        end
    end
    found
end
# a function Julia calls in such a library, by its C name: without the suffix the build of 64-bit integers has (`dgemm_64_`).
# utf8proc is part of libjulia, whose functions Julia calls by their names alone; openlibm's are named apart from those of the C
# library a program also links (dev/clib/special.sh)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "whether a foreign call is of a library a program links, and its function there" Base.replace function linked_function(name::Union{Symbol,String}, library::Union{Symbol,String,Nothing})::Union{Nothing,Symbol}
    local known = library === nothing ? startswith(String(name), "utf8proc_") :
        any(l -> occursin(l, String(library)), ("libblastrampoline", "libopenblas", "libdSFMT", "libz.", "libopenspecfun", "libopenlibm"))
    known || return nothing
    local f = library !== nothing && occursin("libopenlibm", String(library)) ? Symbol("openlibm_", name) : Symbol(replace(String(name), r"64_$" => ""))
    return haskey(LINKED_FUNCTIONS, f) ? f : nothing
end
# the name or the library a foreign call names, a Symbol or a String; nothing where it is neither. Julia computes a library that is no
# constant once, when the call is first made (`lib_expr`): a binary package's is a global its `__init__` gives a value, read here
# as every global a module starts with is, and `Base.MPFR.libmpfr` is a call of getproperty
# the name operand of a foreign call, in the one form the readers here take: a quoted name, or a call of Core.tuple on the name and
# its library. Julia 1.13 writes both as the tuple's syntax, `(:name,)` and `(:name, library)`. Nothing for a call through a pointer
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "a foreign call names its function in two forms, by Julia's version" Core.QuoteNode function foreign_target(e::Expr)::Union{Nothing,Expr,QuoteNode}
    local x = e.args[1]
    Meta.isexpr(x, :tuple, 1) && (x = x.args[1])
    Meta.isexpr(x, :tuple, 2) && return Expr(:call, GlobalRef(Core, :tuple), x.args...)
    # (both written as literals are one constant)
    local pair = x isa QuoteNode ? x.value : x
    pair isa Tuple{Any,Any} && return Expr(:call, GlobalRef(Core, :tuple), QuoteNode(pair[1]), QuoteNode(pair[2]))
    return x isa Union{Expr,QuoteNode} ? x : x isa Tuple ? QuoteNode(x) : nothing
end
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "the name of a foreign call of Julia's own runtime, nothing for any other" Core.QuoteNode function foreign_name(e::Expr)::Union{Nothing,Symbol}
    local x = foreign_target(e)
    return x isa QuoteNode && x.value isa Symbol ? x.value : nothing
end
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "the library of a foreign call Julia computes when the call is first made" Core.Symbol function named_library(@nospecialize(x))::Union{Nothing,Symbol,String}
    local v = library_operand(x)
    return v isa Union{Symbol,String} ? v : nothing
end
@quarantine pin"julia/src/ccall.cpp:571 interpret_symbol_arg" "a module, or a name in one, that an expression for a library names" Core.getglobal function library_operand(@nospecialize(x))::Union{Nothing,Symbol,String,Module,Function}
    x isa QuoteNode && (x = x.value)
    x isa GlobalRef && (x = Base.invokelatest(isdefinedglobal, x.mod, x.name) ? Base.invokelatest(getglobal, x.mod, x.name) : nothing)
    if Meta.isexpr(x, :call, 3) && library_operand(x.args[1]) in (getproperty, getglobal, getfield)
        local m, name = library_operand(x.args[2]), library_operand(x.args[3])
        x = m isa Module && name isa Symbol && Base.invokelatest(isdefinedglobal, m, name) ? Base.invokelatest(getglobal, m, name) : nothing
    end
    return x isa Union{Symbol,String,Module,Function} ? x : nothing
end
# whether an operand of a foreign call is a `@cfunction`, through what Julia writes around it
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a function of Julia's that a foreign call is given, found where the code shows it" Base.unsafe_convert function is_cfunction(@nospecialize(x), src::Core.CodeInfo)::Bool
    for _ in 1:20
        if x isa Core.SlotNumber                              # (a variable, by the one place that sets it)
            local at = findall(s -> Meta.isexpr(s, :(=)) && s.args[1] == x, src.code)
            length(at) == 1 || return false
            x = src.code[only(at)].args[2]
        elseif x isa Core.SSAValue
            x = src.code[x.id]
            Meta.isexpr(x, :(=)) && (x = x.args[2])
        elseif Meta.isexpr(x, :call, 3) && library_operand(x.args[1]) in (Base.cconvert, Base.unsafe_convert)
            x = x.args[3]
        else
            return Meta.isexpr(x, :cfunction)
        end
    end
    return false
end
@quarantine pin"julia/src/method.c:695 jl_code_for_staged" "an expression over linked_call's arguments, as its body" Base.generated_body_to_codeinfo function linked_body(body::Expr)::Core.CodeInfo
    local source = Base.generated_body_to_codeinfo(Expr(:lambda, Any[:linked_call, :f, :r, :declared, :args], Expr(:var"scope-block", body)), @__MODULE__, true)
    # the call's types read, as Julia reads them in a body a generated function gives (julia/src/method.c:743)
    ccall(:jl_resolve_definition_effects_in_ir, Cvoid, (Any, Any, Any, Ptr{Cvoid}, Cint), source.code, @__MODULE__, Core.svec(), C_NULL, 1)
    return source
end
# what a pointer given to a library may be to: numbers, characters and the library's own addresses, each of one size on both sides. A
# struct's fields lie elsewhere in 32-bit C where one is a pointer or a long, and no declaration of Julia's says which are
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the values that are the same bytes in Julia's memory and a 32-bit library's" Base.isprimitivetype function check_crosses(T::Type, P::Type, name::Symbol)::Nothing
    T in (Cstring, Cwstring) && error("WasmTarget: $name takes a $P, whose texts' addresses are 4 bytes in a C library's memory and 8 in Julia's. Declare it a Ptr{Ptr{UInt8}}")
    T === Nothing || T === Cvoid || T <: Ptr || T <: Complex{<:Union{Float32,Float64}} || isprimitivetype(T) && sizeof(T) in (1, 2, 4, 8) ||
        error("WasmTarget: $name takes a $P, and only numbers, text and the library's own addresses cross to a C library's memory")
    return nothing
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the body of a call of a linked library's function" Core.GlobalRef function linked_call_source(linked::Union{Symbol,Tuple{Symbol,Symbol}}, R::Type, A::DataType, runtime::Module)::Core.CodeInfo
    local given = linked isa Tuple
    local name = given ? linked[1] : linked
    # a function of zlib's that takes a stream has a port of its own (src/julia/runtime/zlib.jl)
    !given && name in runtime.ZLIB_STREAM_FUNCTIONS && return linked_body(Expr(:block, Expr(:return,
        Expr(:call, GlobalRef(runtime, :zlib_port), Val(name), (T <: Ref{<:Any} && !(T <: Ptr{UInt8}) ? :(Ptr{Cvoid}(args[$k])) : T === Cstring ? :(Ptr{UInt8}(args[$k])) : :(args[$k]) for (k, T) in enumerate(A.parameters))...))))
    local of_c(T::Type) = T <: Ptr || T <: Ref || T === Cstring ? UInt32 : T
    # a struct is passed and returned by its address in the library's memory, as clang does for wasm32
    local by_address(T::Type) = T <: Complex{<:Union{Float32,Float64}}
    local letter(T::Type) = by_address(T) ? "i" : T === Float64 ? "d" : T === Float32 ? "f" : sizeof(T) == 8 ? "l" : "i"
    local body, after = Expr(:block), Expr(:block)
    local types, values = Any[], Any[]
    local takes, gives = split(given ? String(linked[2]) : LINKED_FUNCTIONS[name], '>')
    # Fortran, whose names end so, passes every argument by its address: a number beside them is the length of a text, which C's
    # LAPACK does not take
    local fortran = !given && endswith(String(name), "_")
    given && foreach(T -> T <: Union{Ptr,Ref} && check_crosses(eltype(T), T, name), A.parameters)
    any(T -> of_c(T) !== T, A.parameters) && push!(body.args, :(operands = $(GlobalRef(runtime, :COperands))($(length(A.parameters)))))
    if by_address(R)
        push!(body.args, :(given = $(GlobalRef(runtime, :c_struct))($(GlobalRef(Base, :zero))($R))))
        push!(types, UInt32)
        push!(values, :given)
    end
    for (k, T) in enumerate(A.parameters)
        if by_address(T)
            local a = Symbol(:a, k)
            push!(body.args, :($a = $(GlobalRef(runtime, :c_struct))(args[$k])))
            push!(after.args, :($(GlobalRef(runtime, :c_free))($a)))
            push!(types, UInt32)
            push!(values, a)
            continue
        elseif of_c(T) === T
            fortran && continue
            # C's int, long and size_t are 32 bits here, where Julia declares some of them 64
            if letter(T) == "l" && get(takes, length(values) + 1, ' ') == 'i'
                T = T <: Unsigned ? UInt32 : Int32
                push!(values, :($T(args[$k])))
            else
                push!(values, :(args[$k]))
            end
        else
            local a = Symbol(:a, k)
            # a library's own data never lies so low, where the numbers of a program's `@cfunction`s are
            given && T <: Ptr{Nothing} && push!(body.args, :($(GlobalRef(runtime, :wasm_pointer_based))(args[$k]) ||
                $(GlobalRef(Base, :(-)))($(GlobalRef(runtime, :wasm_pointer_offset))(args[$k]), 1) % UInt < 0x3ff &&
                $(GlobalRef(Core, :throw))($(ArgumentError("$name was given a function of Julia's (`@cfunction`), which a library cannot call back yet")))))
            push!(body.args, :($a = $(GlobalRef(runtime, :c_operand))(operands, $k, args[$k])))
            push!(after.args, :($(GlobalRef(runtime, :c_result))(operands, $k, args[$k])))
            push!(values, a)
        end
        push!(types, of_c(T))
    end
    local result = by_address(R) ? Nothing : R === Nothing ? (; d = Float64, f = Float32, l = Int64, i = Int32, var"" = Nothing)[Symbol(gives)] :
        letter(of_c(R)) == "l" && gives == "i" ? (R <: Unsigned ? UInt32 : Int32) : of_c(R)
    join(letter.(types)) == takes && (R === Nothing || (by_address(R) ? "" : letter(result)) == gives) ||
        error("WasmTarget: $name called as a function of $(A.parameters...) giving $R, where the library's own takes and gives $takes>$gives")
    push!(body.args, :(answer = $(Expr(:call, :ccall, Expr(:tuple, QuoteNode(name), "julia_c"), result, Expr(:tuple, types...), values...))))
    local gives_address = given && (R === Cstring || R <: Ptr)
    if gives_address
        push!(body.args, :(place = $(GlobalRef(Core, :bitcast))(Ptr{Cvoid}, $(UInt(0)))))
        for (k, T) in enumerate(A.parameters)
            (T <: Ptr || T <: Ref && !by_address(T) || T === Cstring) && push!(body.args, :(place = $(GlobalRef(runtime, :c_given))(operands, $k, args[$k], answer, place)))
        end
    end
    append!(body.args, after.args)
    gives_address && push!(body.args, Expr(:if, :($(GlobalRef(runtime, :wasm_pointer_based))(place)), :(return $R(place))))
    (fortran || !given && startswith(String(name), "cblas_")) && push!(body.args, :($(GlobalRef(runtime, :c_blas_refusal))()))
    by_address(R) && push!(body.args, :(answer = $(GlobalRef(runtime, :c_struct_out))(Ptr{$R}(0), given)))
    # a text of the library's is copied out, another address of its memory stays a number
    push!(body.args, :(return $(R === Nothing ? nothing : R in (Cstring, Ptr{UInt8}, Ptr{Int8}) ? :($R($(GlobalRef(runtime, :c_string_out))(answer))) :
        R <: Ptr ? :($R($UInt(answer))) : result === R || by_address(R) ? :answer : :($R(answer)))))
    return linked_body(body)
end

# an object of one of two types, by a flag, of the fields given: the interpreter's body, one `new` of each
@quarantine pin"julia/src/datatype.c:1627 jl_new_structv" "an object of a type a Bool of the running program chooses" Core.throw function new_of_flag(flag::Bool, on::Type{A}, off::Type{B}, fields::Vararg{Any,N})::Union{A,B} where {A,B,N}
    throw(MethodError(new_of_flag, (flag, on, off, fields...)))
end
@quarantine pin"julia/src/datatype.c:1627 jl_new_structv" "one `new` of each of two types" Base.generated_body_to_codeinfo function new_of_flag_source(A::Type, B::Type, count::Int)::Core.CodeInfo
    local made(T::Type) = Expr(:new, T, (:(fields[$k]) for k in 1:count)...)
    local body = Expr(:block, Expr(:if, :flag, Expr(:return, made(A)), Expr(:return, made(B))))
    return Base.generated_body_to_codeinfo(Expr(:lambda, Any[:new_of_flag, :flag, :on, :off, :fields], Expr(:var"scope-block", body)), @__MODULE__, true)
end

# `(; a, b)` and `NamedTuple{names}(values)` of values whose types only run time knows: a call, so that each type has its body
@quarantine pin"julia/src/datatype.c:1627 jl_new_structv" "a named tuple of the values given" Core.NamedTuple function named_tuple_of(::Val{names}, values::Vararg{Any,N})::NamedTuple where {names,N}
    return NamedTuple{names}(values)
end
@quarantine pin"julia/src/datatype.c:1627 jl_new_structv" "a named tuple of a tuple's values" Core.NamedTuple function named_tuple_from(::Val{names}, values::Tuple)::NamedTuple where {names}
    return NamedTuple{names}(values)
end
# A type applied to constants it does not take, `NamedTuple{(:p, :q), Tuple{Int}}`: the error Julia raises at that statement each
# time it runs, found by applying it here. Nothing where an operand is not constant or the type is made
@quarantine pin"julia/src/builtins.c:1547 jl_f_apply_type" "the error of a type application that always raises" Core.apply_type function error_of_applied(operands::Vector{Any})::Union{Nothing,Some{Exception}}
    all(a -> a isa Core.Const || Core.Compiler.isconstType(a), operands) || return nothing
    try
        Core.apply_type(Any[a isa Core.Const ? a.val : a.parameters[1] for a in operands]...)
        return nothing
    catch e
        return e isa Union{TypeError,ErrorException} ? Some{Exception}(e) : nothing
    end
end
# the names of the NamedTuple type a statement makes of a tuple type run time knows, nothing where it makes no such type
@quarantine pin"julia/src/builtins.c:1547 jl_f_apply_type" "the constant names a NamedTuple type is applied to" Core.NamedTuple function names_of_named_tuple(@nospecialize(made), value::Function)::Union{Nothing,Tuple{Vararg{Symbol}}}
    Meta.isexpr(made, :call, 4) && Core.Compiler.singleton_type(value(made.args[1])) === Core.apply_type || return nothing
    local (applied, names, T) = map(value, made.args[2:4])
    applied isa Core.Const && applied.val === NamedTuple && names isa Core.Const && names.val isa Tuple{Vararg{Symbol}} || return nothing
    return T isa Core.Const || Core.Compiler.isconstType(Core.Compiler.widenconst(T)) ? nothing : names.val
end

# the read of a static parameter the inliner left to run time, as that call; nothing where the arguments' types are all known,
# which the code generator answers (src/julia/nir.jl _nir_fold_compute_sparams!)
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:321 ir_prepare_inlining!" "the inliner's read of a method's static parameters by the arguments of the call it inlines" Core.Method function parameter_call(args::Vector{Any}, value::Function, made::Function)::Union{Expr,Nothing}
    local env, at = made(args[1]), value(args[2])
    Meta.isexpr(env, :call) && at isa Core.Const && at.val isa Int || return nothing
    local f, method = value(env.args[1]), value(env.args[2])
    f isa Core.Const && f.val === Core._compute_sparams && method isa Core.Const && method.val isa Method || return nothing
    local given = Core.Compiler.argtypes_to_type(Any[value(a) for a in env.args[3:end]])
    isdispatchtuple(given) && return nothing
    # an argument of a type the signature writes out says nothing of its parameters: without it, the call is not told apart by its types
    local sig = Base.unwrap_unionall(method.val.sig)::DataType
    local given_of = env.args[3:end]
    local v = unionall_variable(method.val.sig, at.val)
    any(Base.isvarargtype, sig.parameters) || length(sig.parameters) != length(given_of) || v === nothing ||
        return parameter_of_told(method.val.sig, v, sig, given_of)
    return Expr(:call, static_parameter, Val(at.val), QuoteNode(method.val.sig), given_of...)
end
# the `n`th variable of a signature, from the outermost, as a method's environment lists them
@quarantine pin"julia/base/essentials.jl:533 rewrap_unionall" "the variables of a UnionAll, outermost first" Core.UnionAll function unionall_variable(@nospecialize(sig), n::Int)::Union{TypeVar,Nothing}
    for _ in 2:n
        sig isa UnionAll || return nothing
        sig = sig.body
    end
    return sig isa UnionAll ? sig.var : nothing
end
@quarantine pin"julia/base/essentials.jl:533 rewrap_unionall" "a parameter asked of the arguments whose types have a variable" Base.rewrap_unionall function parameter_of_told(whole::Type, v::TypeVar, sig::DataType, given::Vector{Any})::Expr
    local told = findall(Base.has_free_typevars, collect(Any, sig.parameters))
    local part = Base.rewrap_unionall(Tuple{sig.parameters[told]...}, whole)
    local at = 1
    while (unionall_variable(part, at)::TypeVar) !== v
        at += 1
    end
    return Expr(:call, static_parameter, Val(at), QuoteNode(part), given[told]...)
end

# the body of a function whose answer the interpreter gives: the constant, or for an object of unknown type one inference
# sees only `T` in
@quarantine pin"julia/base/runtime_internals.jl:1363 methods" "a constant's body, or one of its type alone" Base.generated_body_to_codeinfo function constant_source(answer::Union{Some,Nothing}, T::Type, args::Vector{Any} = Any[:f], isva::Bool = false)::Core.CodeInfo
    local body = answer === nothing ? :($(GlobalRef(Base, :inferencebarrier))($(T === Int ? 0 : T === Bool ? false : nothing))::$T) : QuoteNode(answer.value)
    local made = Base.generated_body_to_codeinfo(Expr(:lambda, Any[:answer; args], Expr(:var"scope-block", Expr(:block, Expr(:return, body)))), @__MODULE__, isva)
    answer === nothing && (made.inlining = 0x02)
    return made
end

# whether a splat's call is `hcat` or `vcat` of arrays, every one of them
@quarantine pin"julia/base/abstractarray.jl:1772 reduce" "a call Base also makes of an array of arrays" Base.hcat joined_as_array(S::Type)::Bool =
    S.parameters[1] in (typeof(Base.hcat), typeof(Base.vcat)) && all(P -> Base.unwrapva(P) <: VecOrMat, S.parameters[2:end])
# the join itself: Base's of an array of arrays, whose answer is that of the join of as many arguments. Its check of their sizes writes
# them as an array where the other writes a tuple, so arrays that do not fit are refused here, in the other's words
@quarantine pin"julia/base/abstractarray.jl:1772 reduce" "Base's join of an array of arrays, the answer of the join of as many arguments" Base.reduce function join_arrays(f::F, args::Memory{E})::Array where {F<:Union{typeof(hcat),typeof(vcat)},E}
    length(args) == 0 && return f()
    local across = f isa typeof(hcat)
    if across || !(E <: Vector)
        for i in 2:length(args)
            size(args[i], across ? 1 : 2) == size(args[1], across ? 1 : 2) && continue
            across && E <: Vector && throw(DimensionMismatch(isconcretetype(E) ? "vectors must have same lengths" :
                string("mismatch in dimension 1 (expected ", length(args[1]), " got ", length(args[i]), ")")))
            local sizes = join([string(size(x, across ? 1 : 2)) for x in args], ", ")
            throw(DimensionMismatch(string("number of ", across ? "rows" : "columns", " of each array must match (got (", sizes, "))")))
        end
    end
    local joined = reduce(f, args)
    # Base's of an array of arrays goes by its element type: vectors in one that could hold a matrix come out as a matrix of one column
    return !across && joined isa Matrix && all(x -> x isa Vector, args) ? vec(joined) : joined
end

# Any[xs...]: a copy of the gathered arguments past the type, its elements of any types, so no tuple of them is made
@quarantine pin"julia/base/array.jl:420 getindex" "whether a splat's call is a list of elements of any type" Base.getindex listed_as_any(S::Type)::Bool =
    S.parameters[1] === typeof(Base.getindex) && length(S.parameters) > 2 && S.parameters[2] === Type{Any}
@quarantine pin"julia/base/array.jl:420 getindex" "a list of elements of any type, from the arguments gathered for it" Core.Memory function list_arguments(before::Tuple, args::Memory)::Vector{Any}
    local out = Vector{Any}(undef, length(before) + length(args) - 1)
    local elements = Base.tail(before)
    fill_segments!(out.ref.mem, 0, elements)
    for i in 1:length(args)
        out[length(elements) + i] = args[i]
    end
    return out
end

# Expr(head, xs...): the same, the list its own
@quarantine pin"julia/src/builtins.c:1670 jl_f__expr" "whether a splat's call makes an Expr" Core.Symbol listed_in_expr(S::Type, P::Int)::Bool = P > 0 && S.parameters[1] === Type{Expr} && S.parameters[2] === Symbol
@quarantine pin"julia/src/builtins.c:1670 jl_f__expr" "an Expr, its arguments gathered for it" Core.Expr function expr_of_arguments(before::Tuple, args::Memory)::Expr
    local made = Expr(before[1]::Symbol)
    made.args = list_arguments(before, args)
    return made
end

# the `i`th argument of a call in the body that makes it, the first `P` of them in a tuple
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "an argument of the call, among the first or the gathered" Core.GlobalRef argument_at(i::Int, P::Int)::Expr =
    i <= P ? :($(GlobalRef(Core, :getfield))(before, $i)) : :(args[$(i - P)])
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the MethodError of a call by its arguments, all in one tuple" Core.GlobalRef no_method_call()::Expr =
    :(return throw(MethodError(f, $(GlobalRef(Core, :_apply_iterate))($(GlobalRef(Base, :iterate)), $(GlobalRef(Core, :tuple)), before, args), $(UInt(1)))))

# A program may need the number of a splat's arguments in a type: zip(xs...) is a Zip{NTuple{N,...}}, zeros(dims...) an
# Array{Float64,N}. Julia makes such a type, and compiles the code for it, as it runs. A module's code is made before, for
# each number up to this one past the arguments the call lists, the length Base writes ntuple out to; more end the program
@quarantine pin"julia/base/ntuple.jl:17 ntuple" "the number of arguments a call is written out for, Base's own for a tuple's length" Core.Int const COUNTED_ARGUMENTS = Core.Int(10)
@quarantine pin"julia/src/task.c:727 jl_no_exc_handler" "a splat of more arguments than the module has code for ends the program, seen by no catch: Julia would compile the code then" Base.C_NULL @noinline function past_counted_arguments()::Union{}
    ccall(:jl_no_exc_handler, Union{}, (Any, Ptr{Cvoid}), "WasmTarget: a call of more than 10 values whose types turn on their number, for which the module has no code", C_NULL)
end
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the body that calls by how many arguments there are, each number its own call" Base.generated_body_to_codeinfo function counted_args_source(S::Type, table::WasmMethodTable, apart::Bool, P::Int)::Core.CodeInfo
    local least = length(S.parameters) - 2
    local arg(n::Int, i::Int) = :($(GlobalRef(Core, :typeassert))($(argument_at(i, P)), $(signature_of_count(S, n).parameters[i + 1])))
    local body = Expr(:block, :(n = length(args) + $P))
    local none = Expr(:block)
    # Where the answers' type turns on the number, inference would make one body of a call that takes one, on the types' common
    # supertype: kept from it, the call is type flow's, a body for each
    local answer(call::Expr) = apart ? :($(GlobalRef(Core, :compilerbarrier))(:type, $call)) : call
    # a function of one value is that value, a builtin's call a statement of its own (Core.tuple)
    local called = Base.issingletontype(S.parameters[1]) ? QuoteNode(S.parameters[1].instance) : :f
    for n in least:least+COUNTED_ARGUMENTS
        if isempty(Core.Compiler.findall(signature_of_count(S, n), table; limit = typemax(Int32) % Int).matches)
            push!(none.args, :(n === $n && $(no_method_call())))
        else
            push!(body.args, :(n === $n && return $(answer(:($called($((arg(n, i) for i in 1:n)...)))))))
        end
    end
    append!(body.args, none.args)
    push!(body.args, :(return past_counted_arguments()))
    return Base.generated_body_to_codeinfo(Expr(:lambda, Any[:apply_args, :s, :f, :before, :args], Expr(:var"scope-block", body)), @__MODULE__, false)
end

@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the body that calls by how many arguments there are" Base.generated_body_to_codeinfo function apply_args_source(S::Type, table::WasmMethodTable, counted::Union{Nothing,Bool}, P::Int)::Core.CodeInfo
    # Base joins an array of arrays as it joins as many arguments (abstractarray.jl:1772 reduce), and so without a tuple of a length
    # only run time knows
    joined_as_array(S) && return Base.generated_body_to_codeinfo(Expr(:lambda, Any[:apply_args, :s, :f, :before, :args], Expr(:var"scope-block",
        Expr(:block, :(return join_arrays(f, args))))), @__MODULE__, false)
    listed_as_any(S) && return Base.generated_body_to_codeinfo(Expr(:lambda, Any[:apply_args, :s, :f, :before, :args], Expr(:var"scope-block",
        Expr(:block, :(return list_arguments(before, args))))), @__MODULE__, false)
    listed_in_expr(S, P) && return Base.generated_body_to_codeinfo(Expr(:lambda, Any[:apply_args, :s, :f, :before, :args], Expr(:var"scope-block",
        Expr(:block, :(return expr_of_arguments(before, args))))), @__MODULE__, false)
    local found = counted === nothing ? arity_cases(S, table) : nothing
    found === nothing && return counted_args_source(S, table, something(counted, true), P)
    local cases, longer = found
    local arg(n::Int, i::Int) = :($(GlobalRef(Core, :typeassert))($(argument_at(i, P)), $(signature_of_count(S, n).parameters[i + 1])))
    local body = Expr(:block, :(n = length(args) + $P))
    for n in cases
        push!(body.args, :(n === $n && return f($((arg(n, i) for i in 1:n)...))))
    end
    for taken in longer
        local ps, given = taken.parameters, signature_of_count(S, length(taken.parameters) - 2).parameters
        local fits = Any[:($(argument_at(i, P)) isa $(ps[i + 1])) for i in 1:length(given)-1 if !(given[i + 1] <: ps[i + 1])]
        for i in length(given):P
            S.parameters[i + 1] <: Base.unwrapva(ps[end]) || push!(fits, :($(argument_at(i, P)) isa $(Base.unwrapva(ps[end]))))
        end
        Base.unwrapva(S.parameters[end]) <: Base.unwrapva(ps[end]) || push!(fits, :(arguments_isa(args, $(max(length(given) - P, 1)), $(Val(Base.unwrapva(ps[end]))))))
        push!(body.args, :($(foldl((a, b) -> :($a && $b), fits; init = :(n >= $(length(given) - 1)))) && return enter_varargs($(signature_mark(taken)), f, before, args)))
    end
    push!(body.args, no_method_call())
    return Base.generated_body_to_codeinfo(Expr(:lambda, Any[:apply_args, :s, :f, :before, :args], Expr(:var"scope-block", body)), @__MODULE__, false)
end

# a call given a tuple of a length only run time knows, whose method turns on it: a call for each length, of the tuple that long
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the values of a tuple of a known length" Base.ntuple function sized_tuple(t::Tuple, ::Val{N})::Tuple where {N}
    return ntuple(i -> t[i], Val(N))
end
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the call Julia dispatches on a tuple's own type, its length among it" Base.Cartesian.var"@nexprs" function sized_call(at::Val{K}, f::F, given::Vararg{Any,N})::Any where {K,F,N}
    local before, after = ntuple(i -> given[i], Val(K - 1)), ntuple(i -> given[K + i], Val(N - K))
    local t = given[K]::Tuple
    local n = length(t)
    Base.Cartesian.@nexprs 11 i -> (n === i - 1 && return f(before..., sized_tuple(t, Val(i - 1)), after...))
    return past_counted_arguments()
end
# which operand of a call of signature `S` is a tuple of open length, the first of them
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the argument a call's method turns on the length of" Base.isvatuple function sized_operand(S::Type)::Union{Nothing,Int}
    S isa DataType || return nothing
    local k = findfirst(T -> T isa DataType && T <: Tuple && Base.isvatuple(T), collect(Any, S.parameters)[2:end])
    return k
end
# Whether the call of signature `S` is made for each length: one of its own signature is, or one of the same function, of as many arguments, open
# in the same place. The types found for a tuple's elements grow as more of a program is reached, and each call counted has the program analysed
# anew, so a method that turns on the length is counted once and not again for each type wider than the last
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the calls made for each length of a tuple" Base.haskey function is_counted(counted::IdDict{Type,Bool}, S::Type)::Bool
    haskey(counted, S) && return true
    local k = sized_operand(S)
    k === nothing && return false
    return any(T -> T isa DataType && T.parameters[1] === S.parameters[1] && length(T.parameters) == length(S.parameters) && sized_operand(T) === k, keys(counted))
end
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "an open call as the calls of each length" Core.Compiler.specialize_method function sized_call_of(args::Vector{Any}, S::Type, world::UInt)::Expr
    local K = Val(sized_operand(S)::Int)
    local sig = Tuple{typeof(sized_call),typeof(K),S.parameters...}
    return Expr(:invoke, Core.Compiler.specialize_method(Base._which(sig; world = world))::Core.MethodInstance, sized_call, K, args...)
end

# An open call that answers a type, given numbers the program writes (DataAPI's `defaultarray(T, 1)`, an `Array{T,N}`): the type may be made of
# them, and the method's own body, one for every number, does not know them. Julia infers the method again for the constants of a call; so this
# one is called with them written in, `C` at each place the program has one and `nothing` at every other
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1036 maybe_get_const_prop_profitable" "a method inferred for the constants a call gives it" Base.ntuple function constant_call(::Val{C}, f::F, given::Vararg{Any,N})::Type where {C,F,N}
    return f(ntuple(k -> C[k] === nothing ? given[k] : C[k], Val(N))...)
end
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1036 maybe_get_const_prop_profitable" "the body of a call given constants" Core.Compiler.specialize_method function constant_call_of(written::Vector{Any}, S::Type, world::UInt)::Core.MethodInstance
    local C = Tuple(c !== nothing && something(c) isa Union{Int,Bool} ? something(c) : nothing for c in written)
    return Core.Compiler.specialize_method(Base._which(Tuple{typeof(constant_call),Val{C},S.parameters...}; world = world))::Core.MethodInstance
end

# the arguments past the first `k`, the tuple a varargs method's body reads
@quarantine pin"julia/src/builtins.c:946 jl_f_tuple" "a varargs method's trailing arguments, one tuple" Core.tuple function trailing_arguments(before::Tuple{Vararg{Any,P}}, args::Memory{E}, ::Val{K}, ::Type{B})::Tuple{Vararg{B}} where {P,E,K,B}
    K == P && E === B && return Core._apply_iterate(iterate, Core.tuple, args)
    local rest = Memory{B}(undef, P + length(args) - K)
    local listed = ntuple(i -> before[K + i], Val(max(P - K, 0)))
    fill_segments!(rest, 0, listed)
    for i in length(listed)+1:length(rest)
        rest[i] = args[K + i - P]::B
    end
    return Core._apply_iterate(iterate, Core.tuple, rest)
end

# the lowered code of the varargs method, its arguments read from the array first: its slots and statements follow the
# function's own, and so are renumbered
@quarantine pin"julia/base/meta.jl:325 partially_inline!" "a varargs method entered with its arguments in an array" Base.Meta.partially_inline! function enter_varargs_source(S::Type, table::WasmMethodTable, P::Int)::Core.CodeInfo
    local match = varargs_match(S, table)::Core.MethodMatch
    local method = match.method
    local made = copy(Core.Compiler.retrieve_code_info(Core.Compiler.specialize_method(match), table.world)::Core.CodeInfo)
    local fixed = Int(method.nargs) - 2
    local code = Any[]
    local put!(@nospecialize(x)) = (push!(code, x); Core.SSAValue(length(code)))
    local own = 5   # this function's slots: itself, s, f, before and args
    put!(Expr(:(=), Core.SlotNumber(own + 1), Core.SlotNumber(3)))
    for i in 1:fixed
        local x = put!(i <= P ? Expr(:call, GlobalRef(Core, :getfield), Core.SlotNumber(4), i) : Expr(:call, GlobalRef(Base, :getindex), Core.SlotNumber(5), i - P))
        put!(Expr(:(=), Core.SlotNumber(own + 1 + i), Expr(:call, GlobalRef(Core, :typeassert), x, signature_of_count(S, fixed).parameters[i + 1])))
    end
    local B = Union{(Base.unwrapva(p) for p in S.parameters[min(fixed + 2, end):end])...}
    put!(Expr(:(=), Core.SlotNumber(own + fixed + 2), Expr(:call, GlobalRef(@__MODULE__, :trailing_arguments), Core.SlotNumber(4), Core.SlotNumber(5), Val(fixed), B)))
    local before = length(code)
    # a static parameter still open is read nowhere (reads_open_parameter), and is given no value
    local known = Vector{Any}(undef, length(match.sparams))
    for i in eachindex(known)
        match.sparams[i] isa Union{TypeVar,Core.TypeofVararg} || (known[i] = match.sparams[i])
    end
    local inlined(body::Vector{Any}) = Base.Meta.partially_inline!(body, Any[], method.sig, known, own, before, :propagate)
    # the scope a try region enters is a value of the body too: Julia 1.12's partially_inline! moves the region's catch alone, later ones both
    local scopes = Pair{Int,Any}[before + i => only(inlined(Any[st.scope])) for (i, st) in enumerate(made.code) if st isa Core.EnterNode && isdefined(st, :scope)]
    append!(code, inlined(made.code))
    for (i, scope) in scopes
        code[i] = Core.EnterNode((code[i]::Core.EnterNode).catch_dest, scope)
    end
    made.code = code
    made.slotnames = Symbol[:enter_varargs; :s; :f; :before; :args; made.slotnames]
    made.slotflags = UInt8[zeros(UInt8, own); made.slotflags]
    made.ssavaluetypes = length(code)
    made.ssaflags = UInt32[zeros(UInt32, before); made.ssaflags]
    made.debuginfo = Core.DebugInfo(method.file, nothing, Core.svec(), ccall(:jl_compress_codelocs, Any, (Int32, Any, Csize_t), method.line, zeros(Int32, 3 * length(code)), length(code)))
    made.nargs = own
    made.isva = false
    made.method_for_inference_limit_heuristics = method
    return made
end

# the interpreter reads these functions' bodies here and every other's from its method. Each body holds in the one world
# its methods were found in
@quarantine pin"julia/Compiler/src/inferencestate.jl:598 InferenceState" "Julia's inference reads a body from its method; these turn on the program's method tables" Core.Compiler.InferenceState function Core.Compiler.InferenceState(result::Core.Compiler.InferenceResult, cache_mode::UInt8, interp::WasmInterpreter)::Union{Nothing,Core.Compiler.InferenceState}
    local mi = result.linfo
    local called = mi.def isa Method ? Core.Compiler.singleton_type((Base.unwrap_unionall(mi.specTypes)::DataType).parameters[1]) : nothing
    if mi.def isa Method && joins_types(mi.def)
        local given = (Base.unwrap_unionall(mi.specTypes)::DataType).parameters[2:end]
        # of types only run time knows, one inference sees only that a type comes of: the call is type flow's to resolve
        # (a Union's Type{T} has more than one representation of T, each with the same answer)
        local known = all(T -> T === Core.TypeofBottom || Base.isType(T) && !Base.has_free_typevars(T), given)
        local join = constant_source(known ? Some(Base.invoke_in_world(interp.world, called, (T === Core.TypeofBottom ? Union{} : T.parameters[1] for T in given)...)) : nothing,
                                     mi.def.name === nameof(Base.typeinfo_implicit) ? Bool : mi.def.module === Base ? Type : Any, Any[Symbol(:t, k) for k in 1:mi.def.nargs-1], mi.def.isva)
        join.min_world = join.max_world = interp.world
        join.parent = mi
        return Core.Compiler.InferenceState(result, join, cache_mode, interp)
    end
    called === apply_args || called === enter_varargs || called === method_count || called === function_text || called === static_parameter || called === field_offsets || called === open_size || called === new_of_flag || called === linked_call ||
        return @invoke Core.Compiler.InferenceState(result::Core.Compiler.InferenceResult, cache_mode::UInt8, interp::Core.Compiler.AbstractInterpreter)
    # splat_call gives the call every type it needs; without them the method's own body, a throw, would stand for the call.
    # method_count or function_text of a value of unknown type is one of its answers, and the call one for type flow to resolve (_open_builtins!)
    # A type with more than one representation (AbstractVector) is a Type in the arguments' tuple, as Julia's inference has it; the signature
    # beside it says which
    local known = isdispatchtuple(mi.specTypes) || (called === apply_args || called === enter_varargs) && Base.isvarargtype(last(mi.specTypes.parameters)) === false &&
        isdispatchtuple(Tuple{mi.specTypes.parameters[1:3]...,Tuple{(T === Type ? DataType : T for T in fieldtypes(mi.specTypes.parameters[4]))...},mi.specTypes.parameters[5:end]...})
    # a body for any type, which no program enters: the method's own
    (called === field_offsets || called === open_size) && !known &&
        return @invoke Core.Compiler.InferenceState(result::Core.Compiler.InferenceResult, cache_mode::UInt8, interp::Core.Compiler.AbstractInterpreter)
    local settled = called !== static_parameter ? nothing : known ? static_parameter_of(mi.specTypes.parameters) : settled_parameter(mi.specTypes.parameters)
    known || called === method_count || called === function_text || called === static_parameter || error("WasmTarget: $(mi.specTypes) inferred without its types")
    # no call has arguments the signature does not take: the method's own body, a throw
    called === static_parameter && known && settled === nothing &&
        return @invoke Core.Compiler.InferenceState(result::Core.Compiler.InferenceResult, cache_mode::UInt8, interp::Core.Compiler.AbstractInterpreter)
    local asked = mi.specTypes.parameters[2]
    local first_few = called === apply_args || called === enter_varargs ? fieldcount(mi.specTypes.parameters[4]) : 0
    local table = WasmMethodTable(interp.world, interp.trim_patches)
    local source = called === linked_call ? linked_call_source(asked.parameters[1], (mi.specTypes.parameters[k].parameters[1] for k in 3:4)..., PACKAGE) :
        called === new_of_flag ? new_of_flag_source((mi.specTypes.parameters[k].parameters[1] for k in 3:4)..., length(mi.specTypes.parameters) - 4) :
        called === apply_args ? apply_args_source(marked_signature(asked), table, interp.answers === nothing ? nothing : get(interp.answers.counted, marked_signature(asked), nothing), first_few) :
        called === enter_varargs ? enter_varargs_source(marked_signature(asked), table, first_few) :
        called === static_parameter ? constant_source(settled, Any, Any[:at, :sig, :args], true) :
        called === open_size ? constant_source(Some(open_size(asked.parameters[1])), Int) :
        called === field_offsets ? constant_source(Some(field_offsets(asked.parameters[1])), Tuple{Vararg{Int}}) :
        called === function_text ? constant_source(known ? Some(function_text_of(asked, interp.world)) : nothing, Union{Nothing,String}) :
        constant_source(known ? Some(length(Base._methods_by_ftype(Tuple{asked,Vararg{Any}}, nothing, -1, interp.world)::Vector)) : nothing, Int)
    source.min_world = source.max_world = interp.world
    source.parent = mi
    return Core.Compiler.InferenceState(result, source, cache_mode, interp)
end

# the values a segment of static type `T` gives, as signature parameters; the last a Vararg where their number is open
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1497 precise_container_type" "the types of the arguments a segment gives" Core.TypeofVararg function segment_parameters(@nospecialize(T))::Union{Nothing,Vector{Any}}
    T isa DataType && isconcretetype(T) || T isa DataType && T <: Tuple || return nothing
    T === Core.SimpleVector && return Any[Vararg{Any}]
    T <: NamedTuple && (T = T.parameters[2])
    T <: Tuple && return Any[p isa Core.TypeofVararg ? Vararg{Base.unwrapva(p)} : p for p in T.parameters]
    local E = Base.invokelatest(segment_eltype, T)::Type
    # an array with no elements to give; or a value there is no iterating, whose error is raised where it is gathered
    return E !== Union{} ? Any[Vararg{E}] : T <: Union{Array,GenericMemory} ? Any[] : Any[Vararg{Any}]
end

# those of a segment inference knows as it does: a tuple that is a constant names each value it holds, a type among them, which the
# tuple's own type calls a DataType
@quarantine pin"julia/Compiler/src/abstractinterpretation.jl:1497 precise_container_type" "the types of the arguments a segment gives, a constant's own" Core.Typeof segment_types(@nospecialize(t))::Union{Nothing,Vector{Any}} =
    t isa Core.Const && t.val isa Tuple ? Any[Core.Typeof(x) for x in t.val] : segment_parameters(Core.Compiler.widenconst(t))

# an operand beside a splat as the segment of itself, a splatted one as it is
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:691 rewrite_apply_exprargs!" "a splatted operand is a segment as it is" Base.Val @inline function as_segment(kind::Val{true}, x::X)::Any where {X}
    return x
end
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:691 rewrite_apply_exprargs!" "the inverse of the inliner's gathering of the plain arguments beside a splat" Core.tuple @inline function as_segment(::Val{false}, x::X)::Tuple where {X}
    return Core.tuple(x)
end

# into a tuple, the values of what is no array or tuple are gathered into one first, as jl_f__apply_iterate gathers them by `iterate`, and
# those of a tuple are copied to an array: one here is of a length only run time knows, which the array holds and the tuple's type does not
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:691 rewrite_apply_exprargs!" "the inverse of the inliner's gathering of the plain arguments beside a splat" Core.tuple @inline function tuple_segment(::Val{false}, x::X)::Tuple where {X}
    return Core.tuple(x)
end
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "the values a splat gives a tuple, in an array or a tuple" Core.SimpleVector @inline function tuple_segment(::Val{true}, x::X)::Union{Tuple,Array,GenericMemory,Core.SimpleVector} where {X}
    return gather_segment(x)
end
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a tuple's values, in the array the splat reads" Core.Memory @inline function tuple_segment(::Val{true}, x::Tuple)::Memory{Any}
    local values = Memory{Any}(undef, length(x))
    fill_segments!(values, 0, x)
    return values
end

# a splat of a function or a segment inference left open: a method, so each type they may have gets its own body
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a splat Julia's runtime makes of values of unknown type" Core._apply_iterate function apply_open(kinds::K, f::F, segments::Vararg{Any,N})::Any where {K<:Tuple,F,N}
    F === typeof(Core.tuple) && return Core._apply_iterate(iterate, Core._apply_iterate, (iterate, f), map(tuple_segment, kinds, segments))
    return Core._apply_iterate(iterate, Core._apply_iterate, (iterate, f), map(as_segment, kinds, segments))
end

# a splat of segments whose lengths their types give, which Julia's inliner left because its inference knew the types only later
# (a captured variable's, found by type flow): the call of its listed arguments. `L` says which of the operands are segments
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:691 rewrite_apply_exprargs!" "the arguments of a splat of known lengths, each segment's values in its place" Core.tuple listed_arguments(::Val{()})::Tuple{} = Core.tuple()
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:691 rewrite_apply_exprargs!" "the arguments of a splat of known lengths, each segment's values in its place" Base.tail function listed_arguments(::Val{L}, x, rest::Vararg{Any,N})::Tuple where {L,N}
    return first(L) ? (x..., listed_arguments(Val(Base.tail(L)), rest...)...) : (x, listed_arguments(Val(Base.tail(L)), rest...)...)
end
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:691 rewrite_apply_exprargs!" "a splat of known lengths is the call of its arguments" Core._apply_iterate function apply_listed(layout::L, f::F, operands::Vararg{Any,N})::Any where {L,F,N}
    return Core._apply_iterate(iterate, f, listed_arguments(layout, operands...))
end

"""
    splat_call(args, value, made, world, tuples) -> Union{Expr,Nothing}

A splat of run-time length as the call of its port, from `Core._apply_iterate`'s arguments; where the function's type or a
segment's is open, the call of `apply_open`, resolved by type flow. A splat into a tuple is a statement of its own, but for
those whose signature `tuples` answers yes to, made for each length (counted_splats). `made` gives the
statement an argument is the result of: Julia's inliner gathers the arguments beside a splat as a `Core.svec`
(inlining.jl:691 rewrite_apply_exprargs!), whose operands are they, and lowering as a tuple.
"""
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a splat of run-time length is the call of its port" Core.svec function splat_call(args::Vector{Any}, value::Function, made::Function, world::UInt, tuples::Function)::Union{Expr,Nothing}
    value(args[1]) === Core.Const(Base.iterate) || Core.Compiler.singleton_type(value(args[1])) === Base.iterate || return nothing
    local given = value(args[2])
    local F = given isa Core.Const ? Core.Typeof(given.val) : Core.Compiler.widenconst(given)
    F isa DataType && F <: Core.Builtin && F !== typeof(Core.tuple) && isconcretetype(F) && return nothing
    local type_of(@nospecialize(a)) = (t = value(a); t isa Core.Const ? Core.Typeof(t.val) : Core.Compiler.widenconst(t))
    local gathers(@nospecialize(g)) = (f = Core.Compiler.singleton_type(value(g)); f === Core.svec || f === Core.tuple)
    # an element the inliner reads out of a constant tuple, `getfield((Any,), 1)`, is that constant: its type says only DataType
    local constant_of(@nospecialize(a)) = begin
        local from = made(a)
        Meta.isexpr(from, :call) && length(from.args) == 3 && Core.Compiler.singleton_type(value(from.args[1])) === Core.getfield || return a
        local whole, at = value(from.args[2]), value(from.args[3])
        whole isa Core.Const && whole.val isa Tuple && at isa Core.Const && at.val isa Int && at.val in eachindex(whole.val) || return a
        return QuoteNode(whole.val[at.val])
    end
    local listed_in(@nospecialize(a)) = (from = made(a); t = value(a);
        Meta.isexpr(from, :call) && length(from.args) > 1 && gathers(from.args[1]) ? Any[constant_of(x) for x in from.args[2:end]] :
        t isa Core.Const && t.val isa Tuple && !isempty(t.val) ? Any[QuoteNode(x) for x in t.val] : nothing)
    local opened() = begin
        local kinds, segments = Any[], Any[]
        for a in args[3:end]
            local plain = listed_in(a)
            append!(kinds, plain === nothing ? Any[Val(true)] : fill(Val(false), length(plain)))
            append!(segments, something(plain, Any[a]))
        end
        Expr(:call, apply_open, Tuple(kinds), args[2], segments...)
    end
    # (a type picked as the program runs is a DataType or a UnionAll, whose values are each a constructor of its own)
    isconcretetype(F) && !(F <: Type) || Base.isType(F) || return opened()
    local into_tuple = F === typeof(Core.tuple)
    local ps, open, layout, operands = Any[F], Any[], Bool[], Any[]
    for a in args[3:end]
        local plain = listed_in(a)
        local listed = plain !== nothing
        local of = listed ? Any[type_of(x) for x in plain] : segment_types(value(a))
        of === nothing && return opened()
        append!(operands, listed ? plain : Any[a])
        append!(layout, listed ? fill(false, length(of)) : [true])
        for p in of
            isempty(open) && !(p isa Core.TypeofVararg) ? push!(ps, p) : push!(open, Base.unwrapva(p))
        end
    end
    if isempty(open)
        into_tuple && return nothing
        local listed = Any[apply_listed, Val(Tuple(layout)), args[2], operands...]
        local listed_sig = Tuple{typeof(apply_listed),typeof(listed[2]),F,type_of.(listed[4:end])...}
        return Expr(:invoke, Core.Compiler.specialize_method(Base._which(listed_sig; world = world))::Core.MethodInstance, listed...)
    end
    local S = Tuple{ps..., Vararg{Union{open...}}}
    if into_tuple && !tuples(S)
        # a segment that is iterated to be read, a text, is gathered first, and so is a tuple of open length
        local read(@nospecialize(T)) = T <: Union{Array,GenericMemory,Core.SimpleVector} || T <: Tuple && !Base.isvatuple(Base.unwrap_unionall(T))
        return all(a -> listed_in(a) !== nothing || read(Core.Compiler.widenconst(value(a))), args[3:end]) ? nothing : opened()
    end
    # the first arguments of known types stay apart from the array, whose elements' types they would join
    local P = joined_as_array(S) ? 0 : something(findfirst(k -> layout[k] || !Base.isdispatchelem(ps[k + 1]), eachindex(layout)), length(layout) + 1) - 1
    local E = Union{ps[P+2:end]..., open...}
    local call = Any[apply_segments, signature_mark(S), Val(E), Val((ntuple(_ -> nothing, P)..., layout[P+1:end]...)), args[2], operands...]
    local sig = Tuple{typeof(apply_segments),typeof(call[2]),Val{E},typeof(call[4]),F,type_of.(call[6:end])...}
    # a segment may be a tuple of open length itself, or hold values of open type: the port's body is specialized on what
    # is known of it, and reads the rest as it runs
    return Expr(:invoke, Core.Compiler.specialize_method(Base._which(sig; world = world))::Core.MethodInstance, call...)
end
