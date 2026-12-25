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

"""
    apply_segments(::Val{S}, ::Val{E}, ::Val{L}, f, given...) -> Any

`f` called with what `given` holds, all gathered into an array of `E`: `L` says of each in turn whether it is a segment,
whose values are the arguments, or an argument itself. `S` is the call's signature, a trailing Vararg in it.
"""
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a splat of run-time length gathers its arguments, then calls" Core.Memory function apply_segments(s::Val{S}, ::Val{E}, ::Val{L}, f::F, given::Vararg{Any,N})::Any where {S,E,L,F,N}
    local held = ntuple(i -> L[i] ? gather_segment(given[i]) : (given[i],), Val(N))
    local args = Memory{E}(undef, sum(map(length, held)))
    fill_segments!(args, 0, held...)
    return apply_args(s, f, args)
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
    local cases = Int[n for n in least:bound if Core.Compiler.findsup(signature_of_count(S, n), table)[1] !== nothing]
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
    return k === nothing ? nothing : found.matches[k]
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
    any(unbound, m.sparams) || return false
    local source = Core.Compiler.retrieve_code_info(Core.Compiler.specialize_method(m), world)
    source isa Core.CodeInfo || return true
    local reads(@nospecialize(x)) = Meta.isexpr(x, :static_parameter) ? unbound(m.sparams[x.args[1]]) : x isa Expr ? any(reads, x.args) :
        x isa Core.ReturnNode ? isdefined(x, :val) && reads(x.val) : x isa Core.GotoIfNot ? reads(x.cond) : x isa Core.EnterNode && isdefined(x, :scope) && reads(x.scope)
    return any(reads, source.code)
end

# the call of the gathered arguments and the entry of a varargs method with them, functions whose bodies the program's
# interpreter gives
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the call of the gathered arguments, by how many they are" Core.Memory function apply_args(s::Val{S}, f::F, args::Memory)::Any where {S,F}
    throw(MethodError(apply_args, (s, f, args)))
end
@quarantine pin"julia/src/gf.c:3586 jl_fptr_args" "a varargs method entered with its arguments in an array" Core.Memory function enter_varargs(s::Val{S}, f::F, args::Memory)::Any where {S,F}
    throw(MethodError(enter_varargs, (s, f, args)))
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
    local found = env[asked[2].parameters[1]]
    return met === Union{} || found isa TypeVar ? nothing : Some(found)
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
    local operands = Any[a === args[1] ? nothing : value(a) for a in body.args[2:end]]
    all(T -> T === nothing || T isa Core.Const, Any[bounds; operands]) || return nothing
    local v = TypeVar((b.val for b in bounds)...)
    local whole = UnionAll(v, Core.apply_type((T === nothing ? v : T.val for T in operands)...))
    return whole isa UnionAll ? whole : nothing
end

# A foreign call of a library a program links, for which no port is written: OpenBLAS and its LAPACK, whose few hundred
# routines all take pointers and numbers, dSFMT and utf8proc. The call's body copies what each pointer points into to the library's
# memory, calls the function the link puts there (src/julia/wasm_link.jl), and copies it back (src/julia/runtime/c_library.jl)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "a call of a linked library's function: the interpreter's body, which copies its operands" Core.throw function linked_call(f::Val{F}, r::Type{R}, declared::Type{A}, args::Vararg{Any,N})::R where {F,R,A,N}
    throw(MethodError(linked_call, (f, r, declared, args...)))
end
# the functions of the archives a program links from (src/lib) and the wasm type of each, a letter for each parameter and, after `>`,
# for the result, as the archives' builds read them (dev/clib/signatures.jl): wasm imports a function by its exact type, which C's
# declaration has and Julia's need not (a Cvoid for the int some of LAPACK's return)
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the functions the linked libraries have, by their C names" Base.include_dependency const LINKED_FUNCTIONS = let found = Dict{Symbol,String}()
    for archive in ("openblas.txt", "stdlib.txt")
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
# utf8proc is part of libjulia, whose functions Julia calls by their names alone
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "whether a foreign call is of a library a program links, and its function there" Base.replace function linked_function(name::Union{Symbol,String}, library::Union{Symbol,String,Nothing})::Union{Nothing,Symbol}
    local known = library === nothing ? startswith(String(name), "utf8proc_") :
        any(l -> occursin(l, String(library)), ("libblastrampoline", "libopenblas", "libdSFMT"))
    known || return nothing
    local f = Symbol(replace(String(name), r"64_$" => ""))
    return haskey(LINKED_FUNCTIONS, f) ? f : nothing
end
@quarantine pin"julia/src/ccall.cpp:1419 emit_ccall" "the body of a call of a linked library's function" Base.generated_body_to_codeinfo function linked_call_source(name::Symbol, R::Type, A::DataType, runtime::Module)::Core.CodeInfo
    local of_c(T::Type) = T <: Ptr || T <: Ref || T === Cstring ? UInt32 : T
    local letter(T::Type) = T === Float64 ? "d" : T === Float32 ? "f" : sizeof(T) == 8 ? "l" : "i"
    local body, after = Expr(:block), Expr(:block)
    local types, values = Any[], Any[]
    local takes, gives = split(LINKED_FUNCTIONS[name], '>')
    # Fortran, whose names end so, passes every argument by its address: a number beside them is the length of a text, which C's
    # LAPACK does not take
    local fortran = endswith(String(name), "_")
    push!(body.args, :(operands = $(GlobalRef(runtime, :COperands))($(length(A.parameters)))))
    for (k, T) in enumerate(A.parameters)
        if of_c(T) === T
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
            push!(body.args, :($a = $(GlobalRef(runtime, :c_operand))(operands, $k, args[$k])))
            push!(after.args, :($(GlobalRef(runtime, :c_result))(operands, $k, args[$k])))
            push!(values, a)
        end
        push!(types, of_c(T))
    end
    local result = R === Nothing ? (; d = Float64, f = Float32, l = Int64, i = Int32, var"" = Nothing)[Symbol(gives)] :
        letter(of_c(R)) == "l" && gives == "i" ? (R <: Unsigned ? UInt32 : Int32) : of_c(R)
    join(letter.(types)) == takes && (R === Nothing || letter(result) == gives) ||
        error("WasmTarget: $name called as a function of $(A.parameters...) giving $R, where the library's own takes and gives $takes>$gives")
    push!(body.args, :(answer = $(Expr(:call, :ccall, Expr(:tuple, QuoteNode(name), "julia_c"), result, Expr(:tuple, types...), values...))))
    append!(body.args, after.args)
    (fortran || startswith(String(name), "cblas_")) && push!(body.args, :($(GlobalRef(runtime, :c_blas_refusal))()))
    # a text of the library's is copied out, another address of its memory stays a number
    push!(body.args, :(return $(R === Nothing ? nothing : R in (Cstring, Ptr{UInt8}, Ptr{Int8}) ? :($R($(GlobalRef(runtime, :c_string_out))(answer))) :
        R <: Ptr ? :($R($UInt(answer))) : result === R ? :answer : :($R(answer)))))
    local source = Base.generated_body_to_codeinfo(Expr(:lambda, Any[:linked_call, :f, :r, :declared, :args], Expr(:var"scope-block", body)), @__MODULE__, true)
    # the call's types read, as Julia reads them in a body a generated function gives (julia/src/method.c:743)
    ccall(:jl_resolve_definition_effects_in_ir, Cvoid, (Any, Any, Any, Ptr{Cvoid}, Cint), source.code, @__MODULE__, Core.svec(), C_NULL, 1)
    return source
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

# the read of a static parameter the inliner left to run time, as that call; nothing where the arguments' types are all known,
# which the code generator answers (src/julia/nir.jl _nir_fold_compute_sparams!)
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:321 ir_prepare_inlining!" "the inliner's read of a method's static parameters by the arguments of the call it inlines" Core.Method function parameter_call(args::Vector{Any}, value::Function, made::Function)::Union{Expr,Nothing}
    local env, at = made(args[1]), value(args[2])
    Meta.isexpr(env, :call) && at isa Core.Const && at.val isa Int || return nothing
    local f, method = value(env.args[1]), value(env.args[2])
    f isa Core.Const && f.val === Core._compute_sparams && method isa Core.Const && method.val isa Method || return nothing
    local given = Core.Compiler.argtypes_to_type(Any[value(a) for a in env.args[3:end]])
    isdispatchtuple(given) && return nothing
    return Expr(:call, static_parameter, Val(at.val), QuoteNode(method.val.sig), env.args[3:end]...)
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
    return reduce(f, args)
end

# A program may need the number of a splat's arguments in a type: zip(xs...) is a Zip{NTuple{N,...}}, zeros(dims...) an
# Array{Float64,N}. Julia makes such a type, and compiles the code for it, as it runs. A module's code is made before, for
# each number up to this one past the arguments the call lists, the length Base writes ntuple out to; more end the program
@quarantine pin"julia/base/ntuple.jl:17 ntuple" "the number of arguments a call is written out for, Base's own for a tuple's length" Core.Int const COUNTED_ARGUMENTS = Core.Int(10)
@quarantine pin"julia/src/task.c:727 jl_no_exc_handler" "a splat of more arguments than the module has code for ends the program, seen by no catch: Julia would compile the code then" Base.C_NULL @noinline function past_counted_arguments()::Union{}
    ccall(:jl_no_exc_handler, Union{}, (Any, Ptr{Cvoid}), "WasmTarget: a call of more than 10 values whose types turn on their number, for which the module has no code", C_NULL)
end
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the body that calls by how many arguments there are, each number its own call" Base.generated_body_to_codeinfo function counted_args_source(S::Type, table::WasmMethodTable, apart::Bool)::Core.CodeInfo
    local least = length(S.parameters) - 2
    local arg(n::Int, i::Int) = :($(GlobalRef(Core, :typeassert))(args[$i], $(signature_of_count(S, n).parameters[i + 1])))
    local body = Expr(:block, :(n = length(args)))
    local none = Expr(:block)
    # Where the answers' type turns on the number, inference would make one body of a call that takes one, on the types' common
    # supertype: kept from it, the call is type flow's, a body for each
    local answer(call::Expr) = apart ? :($(GlobalRef(Core, :compilerbarrier))(:type, $call)) : call
    # a function of one value is that value, a builtin's call a statement of its own (Core.tuple)
    local called = Base.issingletontype(S.parameters[1]) ? QuoteNode(S.parameters[1].instance) : :f
    for n in least:least+COUNTED_ARGUMENTS
        if isempty(Core.Compiler.findall(signature_of_count(S, n), table; limit = typemax(Int32) % Int).matches)
            push!(none.args, :(n === $n && return throw(MethodError(f, $(GlobalRef(Core, :_apply_iterate))($(GlobalRef(Base, :iterate)), $(GlobalRef(Core, :tuple)), args), $(UInt(1))))))
        else
            push!(body.args, :(n === $n && return $(answer(:($called($((arg(n, i) for i in 1:n)...)))))))
        end
    end
    append!(body.args, none.args)
    push!(body.args, :(return past_counted_arguments()))
    return Base.generated_body_to_codeinfo(Expr(:lambda, Any[:apply_args, :s, :f, :args], Expr(:var"scope-block", body)), @__MODULE__, false)
end

@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "the body that calls by how many arguments there are" Base.generated_body_to_codeinfo function apply_args_source(S::Type, table::WasmMethodTable, counted::Union{Nothing,Bool})::Core.CodeInfo
    # Base joins an array of arrays as it joins as many arguments (abstractarray.jl:1772 reduce), and so without a tuple of a length
    # only run time knows
    joined_as_array(S) && return Base.generated_body_to_codeinfo(Expr(:lambda, Any[:apply_args, :s, :f, :args], Expr(:var"scope-block",
        Expr(:block, :(return join_arrays(f, args))))), @__MODULE__, false)
    local found = counted === nothing ? arity_cases(S, table) : nothing
    found === nothing && return counted_args_source(S, table, something(counted, true))
    local cases, longer = found
    local arg(n::Int, i::Int) = :($(GlobalRef(Core, :typeassert))(args[$i], $(signature_of_count(S, n).parameters[i + 1])))
    local body = Expr(:block, :(n = length(args)))
    for n in cases
        push!(body.args, :(n === $n && return f($((arg(n, i) for i in 1:n)...))))
    end
    for taken in longer
        local ps, given = taken.parameters, signature_of_count(S, length(taken.parameters) - 2).parameters
        local fits = Any[:(args[$i] isa $(ps[i + 1])) for i in 1:length(given)-1 if !(given[i + 1] <: ps[i + 1])]
        Base.unwrapva(S.parameters[end]) <: Base.unwrapva(ps[end]) || push!(fits, :(arguments_isa(args, $(length(given)), $(Val(Base.unwrapva(ps[end]))))))
        push!(body.args, :($(foldl((a, b) -> :($a && $b), fits; init = :(n >= $(length(given) - 1)))) && return enter_varargs($(signature_mark(taken)), f, args)))
    end
    push!(body.args, :(return throw(MethodError(f, $(GlobalRef(Core, :_apply_iterate))($(GlobalRef(Base, :iterate)), $(GlobalRef(Core, :tuple)), args), $(UInt(1))))))
    return Base.generated_body_to_codeinfo(Expr(:lambda, Any[:apply_args, :s, :f, :args], Expr(:var"scope-block", body)), @__MODULE__, false)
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
@quarantine pin"julia/src/gf.c:4207 jl_apply_generic" "an open call as the calls of each length" Core.Compiler.specialize_method function sized_call_of(args::Vector{Any}, S::Type, world::UInt)::Expr
    local K = Val(sized_operand(S)::Int)
    local sig = Tuple{typeof(sized_call),typeof(K),S.parameters...}
    return Expr(:invoke, Core.Compiler.specialize_method(Base._which(sig; world = world))::Core.MethodInstance, sized_call, K, args...)
end

# the arguments past the first `k`, the tuple a varargs method's body reads
@quarantine pin"julia/src/builtins.c:946 jl_f_tuple" "a varargs method's trailing arguments, one tuple" Core.tuple function trailing_arguments(args::Memory{E}, ::Val{K}, ::Type{B})::Tuple{Vararg{B}} where {E,K,B}
    K == 0 && E === B && return Core._apply_iterate(iterate, Core.tuple, args)
    local rest = Memory{B}(undef, length(args) - K)
    for i in 1:length(rest)
        rest[i] = args[K + i]::B
    end
    return Core._apply_iterate(iterate, Core.tuple, rest)
end

# the lowered code of the varargs method, its arguments read from the array first: its slots and statements follow the
# function's own, and so are renumbered
@quarantine pin"julia/base/meta.jl:325 partially_inline!" "a varargs method entered with its arguments in an array" Base.Meta.partially_inline! function enter_varargs_source(S::Type, table::WasmMethodTable)::Core.CodeInfo
    local match = varargs_match(S, table)::Core.MethodMatch
    local method = match.method
    local made = copy(Core.Compiler.retrieve_code_info(Core.Compiler.specialize_method(match), table.world)::Core.CodeInfo)
    local fixed = Int(method.nargs) - 2
    local code = Any[]
    local put!(@nospecialize(x)) = (push!(code, x); Core.SSAValue(length(code)))
    local own = 4   # this function's slots: itself, s, f and args
    put!(Expr(:(=), Core.SlotNumber(own + 1), Core.SlotNumber(3)))
    for i in 1:fixed
        local x = put!(Expr(:call, GlobalRef(Base, :getindex), Core.SlotNumber(4), i))
        put!(Expr(:(=), Core.SlotNumber(own + 1 + i), Expr(:call, GlobalRef(Core, :typeassert), x, signature_of_count(S, fixed).parameters[i + 1])))
    end
    local B = Union{(Base.unwrapva(p) for p in S.parameters[min(fixed + 2, end):end])...}
    put!(Expr(:(=), Core.SlotNumber(own + fixed + 2), Expr(:call, GlobalRef(@__MODULE__, :trailing_arguments), Core.SlotNumber(4), Val(fixed), B)))
    local before = length(code)
    # a static parameter still open is read nowhere (reads_open_parameter), and is given no value
    local known = Vector{Any}(undef, length(match.sparams))
    for i in eachindex(known)
        match.sparams[i] isa Union{TypeVar,Core.TypeofVararg} || (known[i] = match.sparams[i])
    end
    append!(code, Base.Meta.partially_inline!(made.code, Any[], method.sig, known, own, before, :propagate))
    made.code = code
    made.slotnames = Symbol[:enter_varargs; :s; :f; :args; made.slotnames]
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
        local known = all(T -> T === Core.TypeofBottom || Core.Compiler.isconstType(T), given)
        local join = constant_source(known ? Some(Base.invoke_in_world(interp.world, called, (T === Core.TypeofBottom ? Union{} : T.parameters[1] for T in given)...)) : nothing,
                                     mi.def.name === nameof(Base.typeinfo_implicit) ? Bool : Type, Any[Symbol(:t, k) for k in 1:mi.def.nargs-1], mi.def.isva)
        join.min_world = join.max_world = interp.world
        join.parent = mi
        return Core.Compiler.InferenceState(result, join, cache_mode, interp)
    end
    called === apply_args || called === enter_varargs || called === method_count || called === function_text || called === static_parameter || called === new_of_flag || called === linked_call ||
        return @invoke Core.Compiler.InferenceState(result::Core.Compiler.InferenceResult, cache_mode::UInt8, interp::Core.Compiler.AbstractInterpreter)
    # splat_call gives the call every type it needs; without them the method's own body, a throw, would stand for the call.
    # method_count or function_text of a value of unknown type is one of its answers, and the call one for type flow to resolve (_open_builtins!)
    local known = isdispatchtuple(mi.specTypes)
    known || called === method_count || called === function_text || called === static_parameter || error("WasmTarget: $(mi.specTypes) inferred without its types")
    # no call has arguments the signature does not take: the method's own body, a throw
    called === static_parameter && known && static_parameter_of(mi.specTypes.parameters) === nothing &&
        return @invoke Core.Compiler.InferenceState(result::Core.Compiler.InferenceResult, cache_mode::UInt8, interp::Core.Compiler.AbstractInterpreter)
    local asked = mi.specTypes.parameters[2]
    local table = WasmMethodTable(interp.world, interp.trim_patches)
    local source = called === linked_call ? linked_call_source(asked.parameters[1], (mi.specTypes.parameters[k].parameters[1] for k in 3:4)..., PACKAGE) :
        called === new_of_flag ? new_of_flag_source((mi.specTypes.parameters[k].parameters[1] for k in 3:4)..., length(mi.specTypes.parameters) - 4) :
        called === apply_args ? apply_args_source(marked_signature(asked), table, interp.answers === nothing ? nothing : get(interp.answers.counted, marked_signature(asked), nothing)) : called === enter_varargs ? enter_varargs_source(marked_signature(asked), table) :
        called === static_parameter ? constant_source(known ? static_parameter_of(mi.specTypes.parameters) : nothing, Any, Any[:at, :sig, :args], true) :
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
    T <: NamedTuple && (T = fieldtype(T, :names) === Union{} ? T : T.parameters[2])
    T <: Tuple && return Any[p isa Core.TypeofVararg ? Vararg{Base.unwrapva(p)} : p for p in T.parameters]
    local E = segment_eltype(T)
    return E === Union{} ? Any[] : Any[Vararg{E}]
end

# an operand beside a splat as the segment of itself, a splatted one as it is
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:691 rewrite_apply_exprargs!" "a splatted operand is a segment as it is" Base.Val @inline function as_segment(kind::Val{true}, x::X)::Any where {X}
    return x
end
@quarantine pin"julia/Compiler/src/ssair/inlining.jl:691 rewrite_apply_exprargs!" "the inverse of the inliner's gathering of the plain arguments beside a splat" Core.tuple @inline function as_segment(::Val{false}, x::X)::Tuple where {X}
    return Core.tuple(x)
end

# a splat of a function or a segment inference left open: a method, so each type they may have gets its own body
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a splat Julia's runtime makes of values of unknown type" Core._apply_iterate function apply_open(kinds::K, f::F, segments::Vararg{Any,N})::Any where {K<:Tuple,F,N}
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
(inlining.jl:691 rewrite_apply_exprargs!), whose operands are they.
"""
@quarantine pin"julia/src/builtins.c:661 jl_f__apply_iterate" "a splat of run-time length is the call of its port" Core.svec function splat_call(args::Vector{Any}, value::Function, made::Function, world::UInt, tuples::Function)::Union{Expr,Nothing}
    value(args[1]) === Core.Const(Base.iterate) || Core.Compiler.singleton_type(value(args[1])) === Base.iterate || return nothing
    local given = value(args[2])
    local F = given isa Core.Const ? Core.Typeof(given.val) : Core.Compiler.widenconst(given)
    F isa DataType && F <: Core.Builtin && F !== typeof(Core.tuple) && isconcretetype(F) && return nothing
    local type_of(@nospecialize(a)) = (t = value(a); t isa Core.Const ? Core.Typeof(t.val) : Core.Compiler.widenconst(t))
    local listed_in(@nospecialize(a)) = (from = made(a); Meta.isexpr(from, :call) && length(from.args) > 1 && Core.Compiler.singleton_type(value(from.args[1])) === Core.svec ? from.args[2:end] : nothing)
    local opened() = begin
        local kinds, segments = Any[], Any[]
        for a in args[3:end]
            local plain = listed_in(a)
            append!(kinds, plain === nothing ? Any[Val(true)] : fill(Val(false), length(plain)))
            append!(segments, something(plain, Any[a]))
        end
        Expr(:call, apply_open, Tuple(kinds), args[2], segments...)
    end
    isconcretetype(F) || Base.isType(F) || return opened()
    local into_tuple = F === typeof(Core.tuple)
    local ps, open, layout, operands = Any[F], Any[], Bool[], Any[]
    for a in args[3:end]
        local plain = listed_in(a)
        local listed = plain !== nothing
        local of = listed ? Any[type_of(x) for x in plain] : segment_parameters(Core.Compiler.widenconst(value(a)))
        of === nothing && return into_tuple ? nothing : opened()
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
    into_tuple && !tuples(S) && return nothing
    local E = Union{ps[2:end]..., open...}
    local call = Any[apply_segments, signature_mark(S), Val(E), Val(Tuple(layout)), args[2], operands...]
    local sig = Tuple{typeof(apply_segments),typeof(call[2]),Val{E},typeof(call[4]),F,type_of.(call[6:end])...}
    # a segment may be a tuple of open length itself, or hold values of open type: the port's body is specialized on what
    # is known of it, and reads the rest as it runs
    return Expr(:invoke, Core.Compiler.specialize_method(Base._which(sig; world = world))::Core.MethodInstance, call...)
end
